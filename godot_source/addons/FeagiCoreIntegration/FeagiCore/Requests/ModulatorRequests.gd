extends FEAGIRequestGroup
class_name ModulatorRequests
## Modulators: areas whose firing changes how others learn.


signal modulators_changed() ## One was created, changed or renamed here


func list_modulators() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_modulator_modulators)
	return await _call_feagi(FEAGI_request)


func create_modulator(modulator_id: String, definition: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(str(FeagiCore.network.http_API.address_list.POST_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode())
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(address, definition)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create modulator %s" % modulator_id)
	else:
		var made: Variant = await ModulatorSnapshot.take(modulator_id) if FeagiCore.requests.changes.active else null
		_report_whole(GenomeChangeLog.MODULATOR_CREATED, modulator_id, "creation of modulator %s" % modulator_id, null, made, made != null)
		modulators_changed.emit()
	return FEAGI_response_data


## Replaces a modulator's settings. The body matches [method create_modulator]; FEAGI rejects a type change while subscribers exist.
func update_modulator(modulator_id: String, definition: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(str(FeagiCore.network.http_API.address_list.PUT_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode())
	var before: Variant = await read_modulator(modulator_id)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(address, definition)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update modulator %s" % modulator_id)
	else:
		_report_whole(GenomeChangeLog.MODULATOR, modulator_id, "change of modulator %s" % modulator_id, before, definition)
		modulators_changed.emit()
	return FEAGI_response_data


## Renames a modulator instance; FEAGI rewrites every subscriber reference. Errors with a conflict when [param new_id] exists.
func rename_modulator(old_id: String, new_id: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var body := {"old_modulator_id": old_id, "new_modulator_id": new_id}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_modulator_rename, body)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to rename modulator %s to %s" % [old_id, new_id])
	else:
		FeagiCore.requests.changes.report("rename of modulator %s" % old_id, {"kind": GenomeChangeLog.MODULATOR_NAME, "id": &"", "before": old_id, "after": new_id})
		await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi() # connections name the modulators they use
		modulators_changed.emit()
	return FEAGI_response_data


## Deletes a modulator, takes it out of everything that uses it, and deletes the trigger area that was made for it.
func delete_modulator(modulator_id: String, driver_id: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var before: Variant = await ModulatorSnapshot.take(modulator_id) if FeagiCore.requests.changes.active else null
	var address := StringName(str(FeagiCore.network.http_API.address_list.DELETE_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode() + "&force=true")
	var output: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_DELETE_call(address, {}))
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to delete modulator %s" % modulator_id)
		return output
	_report_whole(GenomeChangeLog.MODULATOR_CREATED, modulator_id, "deletion of modulator %s" % modulator_id, before, null)
	var driver: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(driver_id))
	if driver is CustomCorticalArea or (driver != null and driver.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR):
		FeagiCore.feagi_local_cache.expect_gone([driver])
	await FeagiCore.requests.areas.synchronize_cache_after_cortical_delete()
	modulators_changed.emit()
	return output


## The modulators that the given areas trigger, as id to definition. FEAGI can't open a file with a modulator whose trigger area is gone.
func modulators_triggered_by(area_ids: Array) -> Dictionary:
	var output: FeagiRequestOutput = await list_modulators()
	var all: Dictionary = output.decode_response_as_dict() if output != null and output.success else {}
	var found: Dictionary = {}
	for id in all:
		if all[id] is Dictionary and StringName(str(all[id].get("driver_cortical_id", ""))) in area_ids:
			found[id] = all[id]
	return found


## Areas and mappings subscribed to a modulator. Response: {"areas": [cortical id], "mappings": [{"src": id, "dst": id}]}.
func get_modulator_usage(modulator_id: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(str(FeagiCore.network.http_API.address_list.GET_modulator_usage) + "/" + modulator_id.uri_encode())
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(address)
	return await _call_feagi(FEAGI_request)


const _MODULATOR_FIELDS: Array[String] = ["type", "magnitude_percent", "effect_duration_bursts", "rest_bursts", "graded", "full_scale_potential", "recency_window_bursts"]


func read_modulator(modulator_id: String) -> Variant:
	if not FeagiCore.requests.changes.active:
		return null
	var output: FeagiRequestOutput = await list_modulators()
	var record: Variant = output.decode_response_as_dict().get(modulator_id) if output.success else null
	if not (record is Dictionary):
		return null
	var definition: Dictionary = {}
	for field in _MODULATOR_FIELDS:
		if (record as Dictionary).get(field) != null:
			definition[field] = record[field]
	return definition
