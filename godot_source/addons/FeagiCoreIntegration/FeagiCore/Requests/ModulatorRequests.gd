extends FEAGIRequestGroup
class_name ModulatorRequests
## Modulators: areas whose firing changes how others learn.


signal modulators_changed() ## One was created, changed or renamed here


## Modulators that the user made on the way, while editing a connection or a classifier: id -> id of the trigger area.
var _made_on_the_way: Dictionary = {}


## A modulator is made at once, before the connection it is for. When that never comes, or goes again, so does the modulator.
func note_made_on_the_way(modulator_id: String) -> void:
	_made_on_the_way[modulator_id] = await _trigger_of(modulator_id)


func _trigger_of(modulator_id: String) -> String:
	var output: FeagiRequestOutput = await list_modulators()
	var record: Variant = output.decode_response_as_dict().get(modulator_id) if output != null and output.success else null
	return str(record.get("driver_cortical_id", "")) if record is Dictionary else ""


## The ones that [param before] uses and [param after] does not. Both are lists of rules as FEAGI has them.
func made_for_a_connection_and_dropped(before: Variant, after: Array) -> Array[String]:
	var used := func(rules: Array) -> Array:
		var ids: Array = []
		for rule: Variant in rules:
			if rule is Dictionary and rule.get("modulators") is Array:
				ids.append_array(rule["modulators"].map(func(id: Variant) -> String: return str(id)))
		return ids
	var dropped: Array[String] = []
	var kept: Array = used.call(after)
	for id: String in used.call(before if before is Array else []):
		if _made_on_the_way.has(id) and id not in kept and id not in dropped:
			dropped.append(id)
	return dropped


## Deletes those that the user made on the way and nothing uses. One with something wired to its trigger area stays.
func remove_left_over(modulator_ids: Array[String]) -> void:
	var removed: PackedStringArray = []
	for id in modulator_ids:
		if not _made_on_the_way.has(id) or not FeagiCore.can_interact_with_feagi():
			continue
		var trigger_id: String = _made_on_the_way[id]
		if trigger_id == "" or await _trigger_of(id) != trigger_id: # it is gone, or another one with the same name
			_made_on_the_way.erase(id)
			continue
		var usage: FeagiRequestOutput = await get_modulator_usage(id)
		if usage == null or not usage.success:
			continue
		var used: Dictionary = usage.decode_response_as_dict()
		if not used.get("areas", []).is_empty() or not used.get("mappings", []).is_empty() or _is_classifier_reward(id):
			continue
		var trigger: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(trigger_id))
		if trigger != null and not (trigger.afferent_mappings.is_empty() and trigger.efferent_mappings.is_empty()):
			continue
		var log: GenomeChangeLog = FeagiCore.requests.changes
		var untraced: bool = not log.is_open() and log.forget_creation.is_valid() and log.forget_creation.call(GenomeChangeLog.MODULATOR_CREATED, StringName(id))
		if untraced:
			log.pause()
		var was_paused: bool = BV.UI.news.area_news_paused
		BV.UI.news.area_news_paused = true # the message below says it
		var output: FeagiRequestOutput = await delete_modulator(id, trigger_id)
		BV.UI.news.area_news_paused = was_paused
		if untraced:
			log.resume()
		if output != null and output.success:
			_made_on_the_way.erase(id)
			removed.append(id)
	if not removed.is_empty() and BV.NOTIF != null:
		BV.NOTIF.add_notification("Removed %s, which was made for this and is not used." % ", ".join(removed))


func _is_classifier_reward(modulator_id: String) -> bool:
	for classifier: GenomeClassifier in FeagiCore.feagi_local_cache.classifiers.values():
		if modulator_id in classifier.reward_modulator_ids:
			return true
	return false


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


## A modulator is named after the area that drives it, so it takes over that area's new name.
func follow_area_name(area: AbstractCorticalArea, old_name: String) -> void:
	if area == null or area.friendly_name == old_name:
		return
	var output: FeagiRequestOutput = await list_modulators()
	var all: Dictionary = output.decode_response_as_dict() if output != null and output.success else {}
	var record: Variant = all.get(old_name)
	if record is Dictionary and str(record.get("driver_cortical_id", "")) == String(area.cortical_ID) and not all.has(String(area.friendly_name)):
		await rename_modulator(old_name, String(area.friendly_name))


## Deletes a modulator, takes it out of everything that uses it, and deletes the trigger area that was made for it.
func delete_modulator(modulator_id: String, driver_id: String = "") -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var before: Variant = await ModulatorSnapshot.take(modulator_id) if FeagiCore.requests.changes.active else null
	# FEAGI refuses to delete a modulator that something uses, so it comes off its users first
	var taken: Dictionary = await ModulatorSnapshot.take_off_users(modulator_id)
	if not taken["complete"]:
		await ModulatorSnapshot.put_back(modulator_id, taken)
		return FeagiRequestOutput.requirement_fail("MODULATOR_STILL_IN_USE")
	var address := StringName(str(FeagiCore.network.http_API.address_list.DELETE_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode() + "&force=true")
	var output: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_DELETE_call(address, {"modulator_id": modulator_id})) # the new core reads the body, the older one the query
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to delete modulator %s" % modulator_id)
		await ModulatorSnapshot.put_back(modulator_id, taken)
		return output
	_report_whole(GenomeChangeLog.MODULATOR_CREATED, modulator_id, "deletion of modulator %s" % modulator_id, before, null)
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	for entry: Dictionary in taken["mappings"]:
		if areas.has(entry["source"]) and areas.has(entry["destination"]):
			FeagiCore.requests.mappings.say_if_reward_gone(entry["rules"], entry["without"], areas[entry["source"]], areas[entry["destination"]])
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
