extends FEAGIRequestGroup
class_name ClassifierRequests
## Classifiers: an area that names what it sees, with the memories and modulators behind it.


func get_classifiers() -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var classifiers_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_genome_classifiers)
	var classifiers_data: FeagiRequestOutput = await _call_feagi(classifiers_request)
	_return_if_HTTP_failed_and_automatically_handle(classifiers_data)
	return classifiers_data


## Creates a classifier assembly: sample memory, class memory, error and correct areas, and the associative edge.
## Sample and class inputs are added later with classifier_sample and classifier_class mappings.
func add_classifier_assembly(classifier_name: String, coordinates_3D: Vector3i, parent_region: BrainRegion) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !(parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys()):
		push_error("FEAGI Requests: Cannot create classifier inside missing region %s!" % parent_region.region_ID)
		return FeagiRequestOutput.requirement_fail("REGION_NOT_EXISTS")
	var dict_to_send: Dictionary = {
		"name": classifier_name,
		"brain_region_id": parent_region.region_ID,
		"coordinates_3d": FEAGIUtils.vector3i_to_array(coordinates_3D),
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_classifier, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create classifier %s!" % classifier_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	# The new circuit region is the parent of these areas. Load it before fetching them.
	var regions_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_brain_regions_from_feagi()
	if regions_refresh == null or regions_refresh.has_errored or not regions_refresh.success:
		push_warning("FEAGI REQUEST: Classifier created, but BV could not synchronize region membership / I/O.")
	for response_key in ["sample_memory_id", "class_memory_id", "error_area_id", "correct_area_id"]:
		if not response.has(response_key):
			continue
		var created_id: StringName = StringName(str(response[response_key]))
		if created_id == &"":
			continue
		await FeagiCore.requests.areas.get_cortical_area(created_id)
	# Class outputs are created later, when a classifier_class mapping lands.
	var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
	if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
		push_warning("FEAGI REQUEST: Classifier created, but BV could not synchronize the stamp.")
	else:
		var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
		if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
			push_warning("FEAGI REQUEST: Classifier areas synchronized, but BV could not synchronize mappings.")
	await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
	var created_id: StringName = StringName(str(response.get("classifier_id", "")))
	var created_classifier: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(created_id, null)
	if created_classifier != null:
		var host_region: BrainRegion = created_classifier.current_parent_region
		if host_region == null:
			host_region = parent_region
		_refresh_classifier_brain_monitor_visuals(created_classifier, host_region)
		_refresh_classifier_circuit_builder_visuals(created_classifier, host_region)
		if host_region != null:
			var cb: CircuitBuilder = BV.UI.views.get_circuit_builder_for_region(host_region)
			if cb != null and cb.has_method("focus_on_classifier"):
				cb.focus_on_classifier(created_classifier)
	FeagiCore.requests.changes.report("creation of classifier %s" % classifier_name, {"kind": GenomeChangeLog.CLASSIFIER_CREATED, "id": created_id, "before": null,
		"after": {"name": classifier_name, "coordinates_3d": FEAGIUtils.vector3i_to_array(coordinates_3D), "parent_region_id": String(parent_region.region_ID)},
		"made": ids_of_classifier(created_classifier)})
	return FEAGI_response_data


## Everything that FEAGI makes for a classifier, by what it is for. Made again it all has other ids.
static func ids_of_classifier(classifier: GenomeClassifier) -> Dictionary:
	if classifier == null:
		return {}
	return {"classifier": String(classifier.classifier_id), "circuit": String(classifier.own_circuit().region_ID) if classifier.own_circuit() != null else "",
		"sample": String(classifier.sample_memory_id), "class": String(classifier.class_memory_id),
		"error": String(classifier.error_area_id), "correct": String(classifier.correct_area_id)}


## FEAGI copies the circuit of a classifier with its inputs and twins in it, and can't delete the result again. So this makes
## a new classifier with the same settings and inputs. It has learned nothing yet.
func duplicate_classifier(original: GenomeClassifier, new_name: String, place: Vector3i, parent: BrainRegion, wiring: String) -> FeagiRequestOutput:
	FeagiCore.requests.changes.begin("copy of classifier %s" % original.friendly_name)
	var made: FeagiRequestOutput = await add_classifier_assembly(new_name, place, parent)
	var copy: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(StringName(str(made.decode_response_as_dict().get("classifier_id", "")))) if made.success else null
	if copy == null:
		FeagiCore.requests.changes.end()
		return made
	var refused := 0
	for ids: Array in [[original.sample_memory_id, copy.sample_memory_id], [original.class_memory_id, copy.class_memory_id]]:
		var read: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(ids[0], false)
		var read_new: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(ids[1], false)
		var settings: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read.decode_response_as_dict())) if read.success else {}
		var settings_new: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read_new.decode_response_as_dict())) if read_new.success else {}
		for key: String in settings.keys():
			if key.begins_with("memory_twin") or key == "upstream_cortical_areas" or not settings_new.has(key) or GenomeChangeLog.same_value(settings[key], settings_new[key]):
				settings.erase(key)
		if not settings.is_empty() and not (await FeagiCore.requests.areas.update_cortical_area(ids[1], settings)).success:
			refused += 1
	var inputs: Array = original.sample_area_ids().map(func(id: StringName) -> Array: return [id, GenomeClassifier.SAMPLE_INPUT_MORPHOLOGY])
	for binding in original.class_bindings():
		inputs.append([binding.get("class_area_id", &""), GenomeClassifier.CLASS_INPUT_MORPHOLOGY])
	for input: Array in inputs:
		var source: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(input[0]))
		if source == null or wiring == "none" or (wiring == "system" and not CircuitCopy.is_system(source)):
			continue
		if not (await map_classifier_input(copy, source, input[1], false)).success:
			refused += 1
	if original.reward_training:
		var reward: FeagiRequestOutput = await edit_classifier_reward(copy, true, original.answer_feedback_area_id, original.answer_latency_bursts, original.learn_area_id, original.confidence_area_id, [] as Array[String])
		refused += 0 if reward.success else 1
	FeagiCore.requests.changes.end()
	BV.NOTIF.add_notification("%s is a copy of %s. It has not learned anything yet.%s" % [new_name, original.friendly_name, "" if refused == 0 else " Not all of its settings and inputs could be copied."])
	return made


## Stamp is the sample-memory body. Class outputs and the error area are separate volumes.
func _refresh_classifier_brain_monitor_visuals(classifier: GenomeClassifier, parent_region: BrainRegion) -> void:
	if classifier == null or parent_region == null or BV == null or BV.UI == null:
		return
	var stamp: AbstractCorticalArea = classifier.get_stamp_area()
	if stamp != null and stamp.current_parent_region != parent_region:
		stamp.FEAGI_change_parent_brain_region(parent_region)
	for twin in classifier.get_visible_output_areas():
		if twin != null and twin.current_parent_region != parent_region:
			twin.FEAGI_change_parent_brain_region(parent_region)
	var bm: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(parent_region)
	if bm == null:
		return
	bm.upkeep.strip_classifier_internal_memory_visuals()
	if stamp != null:
		FeagiCore.requests.new_areas.call_add_cortical_area(bm, stamp)
		bm.framing.focus_on_cortical_area(stamp)
	for twin in classifier.get_visible_output_areas():
		if twin != null:
			FeagiCore.requests.new_areas.call_add_cortical_area(bm, twin)


func _refresh_classifier_circuit_builder_visuals(classifier: GenomeClassifier, parent_region: BrainRegion) -> void:
	if classifier == null or parent_region == null or BV == null or BV.UI == null:
		return
	var cb: CircuitBuilder = BV.UI.views.get_circuit_builder_for_region(parent_region)
	if cb == null:
		return
	if cb.has_method("ensure_classifier_twin_visuals"):
		cb.ensure_classifier_twin_visuals(classifier)


## DELETE /v1/cortical_area/classifier/{classifier_id} — removes the record and owned internals.
func delete_classifier(deleting_classifier: GenomeClassifier) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if deleting_classifier == null:
		push_error("FEAGI Requests: Cannot delete a null classifier!")
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER")
	if deleting_classifier.classifier_id == &"":
		push_error("FEAGI Requests: Cannot delete a classifier with an empty ID!")
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER_ID")
	if not deleting_classifier.classifier_id in FeagiCore.feagi_local_cache.classifiers:
		push_error("FEAGI Requests: No such classifier ID %s to delete!" % deleting_classifier.classifier_id)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	var delete_address: StringName = StringName(String(FeagiCore.network.http_API.address_list.DELETE_genome_classifier).replace("{classifier_id}", str(deleting_classifier.classifier_id)))
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(delete_address, {})
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete classifier %s!" % deleting_classifier.friendly_name)
		return FEAGI_response_data
	var gone: Array[AbstractCorticalArea] = []
	gone.assign(deleting_classifier.owned_area_ids().map(func(id: StringName) -> AbstractCorticalArea: return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id)).filter(func(area: AbstractCorticalArea) -> bool: return area != null))
	FeagiCore.feagi_local_cache.expect_gone(gone)
	await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
	await FeagiCore.requests.areas.synchronize_cache_after_cortical_delete()
	var regions_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_brain_regions_from_feagi()
	if regions_refresh == null or regions_refresh.has_errored or not regions_refresh.success:
		push_warning("FEAGI REQUEST: Classifier deleted, but BV could not synchronize region membership.")
	FeagiCore.requests.changes.report_permanent("deletion of classifier %s" % deleting_classifier.friendly_name)
	return FEAGI_response_data


## PUT /v1/cortical_area/classifier/{classifier_id} — name, position, and parent circuit.
## [param refresh_cache] false lets a caller that sends several saves refresh once afterwards with [method refresh_after_classifier_edit].
func edit_classifier(editing_classifier: GenomeClassifier, classifier_name: String, coordinates_3d: Vector3i, parent_region_id: StringName, refresh_cache: bool = true) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if editing_classifier == null:
		push_error("FEAGI Requests: Cannot edit a null classifier!")
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER")
	var trimmed_name: String = classifier_name.strip_edges()
	if trimmed_name.is_empty():
		push_error("FEAGI Requests: Classifier name cannot be blank!")
		return FeagiRequestOutput.requirement_fail("BLANK_NAME")
	if String(parent_region_id).strip_edges().is_empty():
		push_error("FEAGI Requests: Classifier parent circuit cannot be blank!")
		return FeagiRequestOutput.requirement_fail("BLANK_PARENT")
	if not editing_classifier.classifier_id in FeagiCore.feagi_local_cache.classifiers:
		push_error("FEAGI Requests: No such classifier ID %s to edit!" % editing_classifier.classifier_id)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	if editing_classifier.own_circuit() != null:
		return await _edit_classifier_circuit(editing_classifier, trimmed_name, coordinates_3d, parent_region_id)
	var edit_address: StringName = StringName(String(FeagiCore.network.http_API.address_list.PUT_genome_classifier).replace("{classifier_id}", str(editing_classifier.classifier_id)))
	var dict_to_send: Dictionary = editing_classifier.identity_put_fields(
		trimmed_name,
		FEAGIUtils.vector3i_to_array(coordinates_3d),
		String(parent_region_id)
	)
	var before: Dictionary = classifier_fields(editing_classifier)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(edit_address, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to edit classifier %s!" % editing_classifier.friendly_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	editing_classifier.apply_feagi_dict(response)
	FeagiCore.requests.changes.report_values(GenomeChangeLog.CLASSIFIER, editing_classifier.classifier_id, String(before["name"]), before, dict_to_send)
	if refresh_cache:
		await refresh_after_classifier_edit(editing_classifier)
	return FEAGI_response_data


## Changes the circuit around the classifier and leaves the classifier alone, so that it keeps what it has learned.
func _edit_classifier_circuit(classifier: GenomeClassifier, new_name: String, place: Vector3i, parent_id: StringName) -> FeagiRequestOutput:
	var circuit: BrainRegion = classifier.own_circuit()
	var output := FeagiRequestOutput.generic_success()
	FeagiCore.requests.changes.begin("change of classifier %s" % classifier.friendly_name)
	if new_name != String(circuit.friendly_name) or place != circuit.coordinates_3D:
		output = await FeagiCore.requests.circuits.edit_region_object(circuit, circuit.current_parent_region, new_name, circuit.description, circuit.coordinates_2D, place)
	var parent: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(parent_id)
	if output.success and parent != null and parent != circuit and parent != circuit.current_parent_region:
		output = await FeagiCore.requests.circuits.move_objects_to_region(parent, [circuit] as Array[GenomeObject])
	FeagiCore.requests.changes.end()
	classifier.follow_circuit()
	return output


## PUT reward training and the optional correct-answer area. Other classifier fields stay as they are.
## Makes sure the classifier's "correct answer" and "error" Reward modulators exist (idempotent).
## Response: {correct_answer, error, correct_area_id}. When a correct area was just created for an
## older classifier, syncs the cache and redraws the classifier like a freshly created one.
func ensure_classifier_answer_modulators(classifier: GenomeClassifier) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if classifier == null or classifier.classifier_id == &"":
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER")
	var address: StringName = StringName(String(FeagiCore.network.http_API.address_list.POST_genome_classifier_answer_modulators).replace("{classifier_id}", str(classifier.classifier_id)))
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(address, {})
	var output: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to prepare answer modulators for classifier %s!" % classifier.friendly_name)
		return output
	var created: Dictionary = output.decode_response_as_dict()
	var correct_area_id: StringName = StringName(str(created.get("correct_area_id", "")))
	if correct_area_id != &"" and correct_area_id != classifier.correct_area_id:
		# Classifier first, so the new area is recognized as its output when it lands in the cache.
		await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
		await FeagiCore.requests.areas.get_cortical_area(correct_area_id)
		await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
		var refreshed: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(classifier.classifier_id, classifier)
		_refresh_classifier_brain_monitor_visuals(refreshed, refreshed.current_parent_region)
		_refresh_classifier_circuit_builder_visuals(refreshed, refreshed.current_parent_region)
	return output


## [param reward_modulator_ids]: the Reward modulators the classifier learns from. Empty with reward
## training on selects the classifier's correct-answer and error modulators.
## [param refresh_cache] false lets a caller that sends several saves refresh once afterwards with [method refresh_after_classifier_edit].
func edit_classifier_reward(editing_classifier: GenomeClassifier, reward_training: bool, answer_feedback_area_id: String, answer_latency_bursts: int, learn_area_id: String, confidence_area_id: String, reward_modulator_ids: Array[String], refresh_cache: bool = true) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if editing_classifier == null or editing_classifier.classifier_id == &"":
		push_error("FEAGI Requests: Cannot edit reward settings on a null classifier!")
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER")
	var edit_address: StringName = StringName(String(FeagiCore.network.http_API.address_list.PUT_genome_classifier).replace("{classifier_id}", str(editing_classifier.classifier_id)))
	var dict_to_send: Dictionary = {
		"reward_training": reward_training,
		"answer_feedback_area_id": answer_feedback_area_id.strip_edges(),
		"answer_latency_bursts": maxi(answer_latency_bursts, 0),
		"learn_area_id": learn_area_id.strip_edges(),
		"confidence_area_id": confidence_area_id.strip_edges(),
		"reward_modulator_ids": reward_modulator_ids,
	}
	var before: Dictionary = classifier_fields(editing_classifier)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(edit_address, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update classifier reward settings for %s!" % editing_classifier.friendly_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	editing_classifier.apply_feagi_dict(response)
	FeagiCore.requests.changes.report_values(GenomeChangeLog.CLASSIFIER, editing_classifier.classifier_id, String(before["name"]), before, dict_to_send)
	if refresh_cache:
		await refresh_after_classifier_edit(editing_classifier)
	return FEAGI_response_data


## Maps [param source_area] onto the classifier with classifier_sample or classifier_class.
## A class mapping creates the matching class output on the server.
func map_classifier_input(classifier: GenomeClassifier, source_area: AbstractCorticalArea, morphology_name: StringName, say_if_refused: bool = true) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if classifier == null or source_area == null:
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER_INPUT")
	var destination_id: StringName = classifier.memory_id_for_input_rule(morphology_name)
	if destination_id == &"":
		push_error("FEAGI Requests: %s is not a classifier input rule!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("INVALID_CLASSIFIER_RULE")
	var destination_area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(destination_id, null)
	if destination_area == null:
		await FeagiCore.requests.areas.get_cortical_area(destination_id)
		destination_area = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(destination_id, null)
	if destination_area == null:
		push_error("FEAGI Requests: Classifier memory %s is not in cache!" % destination_id)
		return FeagiRequestOutput.requirement_fail("DESTINATION_NOT_FOUND")
	var morphology: BaseMorphology = GenomeClassifier.input_rule_morphology(morphology_name)
	var mapped: FeagiRequestOutput = await FeagiCore.requests.mappings.append_default_mapping_between_corticals(source_area, destination_area, morphology, say_if_refused)
	if mapped == null or not mapped.success:
		return mapped
	await _refresh_after_classifier_field_change(classifier)
	await store_class_outputs(destination_area)
	return mapped


## FEAGI makes a class output inside the circuit of its classifier, but writes that into the genome only when the area is
## moved there. Without it the area stands outside of the classifier once the genome is opened again.
func store_class_outputs(class_memory: AbstractCorticalArea) -> void:
	var classifier := GenomeClassifier.classifier_for_mapping_destination(class_memory, FeagiCore.feagi_local_cache.classifiers)
	if classifier == null or classifier.own_circuit() == null or class_memory.cortical_ID != classifier.class_memory_id:
		return
	var body: Dictionary = {}
	for area in classifier.get_visible_output_areas():
		if classifier.is_class_output_id(area.cortical_ID) and area.current_parent_region == classifier.own_circuit():
			var made_with: String = classifier.name_in_feagi + " "
			if classifier.name_in_feagi != classifier.friendly_name and String(area.friendly_name).begins_with(made_with):
				await FeagiCore.requests.areas.update_cortical_area(area.cortical_ID, {"cortical_name": "%s %s" % [classifier.friendly_name, String(area.friendly_name).trim_prefix(made_with)]})
			body[area.cortical_ID] = {"parent_region_id": classifier.own_circuit().region_ID, "coordinate_2d": FEAGIUtils.vector2i_to_array(area.coordinates_2D)}
	if not body.is_empty():
		await _call_feagi(APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_region_relocateMembers, body))


## One cache refresh (cortical areas, classifiers, mappings) plus the Brain Monitor / Circuit Builder redraw
## that follows a classifier edit. Reload signals only fire for what actually changed.
func refresh_after_classifier_edit(classifier: GenomeClassifier) -> void:
	await _refresh_after_classifier_field_change(classifier)
	if classifier != null:
		classifier.sync_layout_from_stamp()


func _refresh_after_classifier_field_change(classifier: GenomeClassifier) -> void:
	var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
	if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
		push_warning("FEAGI REQUEST: Classifier field changed, but BV could not synchronize cortical areas.")
	await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
	var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
	if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
		push_warning("FEAGI REQUEST: Classifier field changed, but BV could not synchronize mappings.")
	var current: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(classifier.classifier_id, classifier)
	var parent_region: BrainRegion = current.current_parent_region if current != null else null
	_refresh_classifier_brain_monitor_visuals(current, parent_region)
	_refresh_classifier_circuit_builder_visuals(current, parent_region)


## An empty classifier_class mapping deletes the paired class output. Pull that area out of the views.
func refresh_classifier_after_input_unmap(destination_area: AbstractCorticalArea) -> void:
	if destination_area == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return
	for item in FeagiCore.feagi_local_cache.classifiers.values():
		if not item is GenomeClassifier:
			continue
		var classifier: GenomeClassifier = item as GenomeClassifier
		if classifier.sample_memory_id != destination_area.cortical_ID and classifier.class_memory_id != destination_area.cortical_ID:
			continue
		await _refresh_after_classifier_field_change(classifier)
		return


static func classifier_fields(classifier: GenomeClassifier) -> Dictionary:
	var parent: BrainRegion = classifier.current_parent_region
	return classifier.identity_put_fields(String(classifier.friendly_name), FEAGIUtils.vector3i_to_array(classifier.coordinates_3D), String(parent.region_ID) if parent != null else "")


## Writes [param fields] over what the classifier has now.
func write_classifier_fields(classifier: GenomeClassifier, fields: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(String(FeagiCore.network.http_API.address_list.PUT_genome_classifier).replace("{classifier_id}", str(classifier.classifier_id)))
	var output: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_PUT_call(address, classifier_fields(classifier).merged(fields, true)))
	if not _return_if_HTTP_failed_and_automatically_handle(output):
		classifier.apply_feagi_dict(output.decode_response_as_dict())
		await refresh_after_classifier_edit(classifier)
	return output
