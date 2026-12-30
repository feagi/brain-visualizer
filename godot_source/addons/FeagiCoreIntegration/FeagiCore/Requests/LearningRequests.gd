extends FEAGIRequestGroup
class_name LearningRequests
## Freezing what connections and memories learned, and starting it over.


## Reset learned synapse weights of one source->destination mapping to the rule's initial weight.
## Neuron state and genome are untouched. Response: {src_cortical_area, dst_cortical_area, synapses_reset, weight}.
func reset_mapping_weights(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var dict_to_send: Dictionary = {
		"src_cortical_area": String(src.cortical_ID),
		"dst_cortical_area": String(dst.cortical_ID)
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalMapping_resetWeights, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset mapping weights!")
	return FEAGI_response_data


## Reads which memory areas and which area-to-area mappings have learning turned off on the running brain,
## and refreshes the local cache. A failed read is logged and leaves the cache as it was.
func refresh_learning_frozen() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_connectome_learningFrozen)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		_log_learning_call_failure("read learning state", FEAGI_response_data)
		return FEAGI_response_data
	var body: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var memory_ids: Array = body.get("memory_areas", []) if body.get("memory_areas", []) is Array else []
	var mapping_pairs: Array = body.get("mappings", []) if body.get("mappings", []) is Array else []
	FeagiCore.feagi_local_cache.update_learning_frozen(memory_ids, mapping_pairs)
	return FEAGI_response_data


## Turns learning off (frozen = true) or on for every plastic rule between two areas on the running brain,
## then refreshes the cache. Not stored in the genome or the mapping rules.
func set_mapping_plasticity_frozen(src: AbstractCorticalArea, dst: AbstractCorticalArea, frozen: bool) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var dict_to_send: Dictionary = {
		"src_cortical_area": String(src.cortical_ID),
		"dst_cortical_area": String(dst.cortical_ID),
		"frozen": frozen
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalMapping_plasticityFrozen, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		_log_learning_call_failure("set mapping learning", FEAGI_response_data)
		return FEAGI_response_data
	await refresh_learning_frozen()
	return FEAGI_response_data


## Turns learning off (frozen = true) or on for one memory area on the running brain, then refreshes the cache.
## FEAGI answers 400 for non-memory areas. Not stored in the genome.
func set_memory_area_learning_frozen(area: AbstractCorticalArea, frozen: bool) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var dict_to_send: Dictionary = {
		"cortical_area": String(area.cortical_ID),
		"frozen": frozen
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_learningFrozen, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		_log_learning_call_failure("set memory area learning", FEAGI_response_data)
		return FEAGI_response_data
	await refresh_learning_frozen()
	return FEAGI_response_data


## Logs a failed learning call (status + body) for developers; the UI shows only a plain message.
func _log_learning_call_failure(what: String, output: FeagiRequestOutput) -> void:
	push_error("FEAGI Requests: Unable to %s (HTTP %d, timed out: %s): %s" % [what, output.response_code, str(output.has_timed_out), output.decode_response_as_string()])


## Reset learned synapse weights of ALL incoming mappings of each given area.
## Response: {results: [{cortical_id, mappings_reset, synapses_reset}]}.
func reset_area_incoming_weights(cortical_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var area_list_strings: Array[String] = []
	for id in AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas):
		area_list_strings.append(String(id))
	var dict_to_send: Dictionary = {"area_list": area_list_strings}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_resetWeights, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset incoming weights for %d cortical areas!" % len(cortical_areas))
	return FEAGI_response_data


## Static runners so a confirm popup can outlive the window that opened it. Toast the outcome.
static func run_reset_area_weights(areas: Array[AbstractCorticalArea]) -> void:
	BV.NOTIF.add_notification("Resetting learned weights...")
	var result: FeagiRequestOutput = await FeagiCore.requests.learning.reset_area_incoming_weights(areas)
	BV.NOTIF.add_notification(weight_reset_result_message(result, "1 area" if areas.size() == 1 else "%d areas" % areas.size()))


static func run_reset_mapping_weights(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> void:
	BV.NOTIF.add_notification("Resetting learned weights...")
	var result: FeagiRequestOutput = await FeagiCore.requests.learning.reset_mapping_weights(src, dst)
	BV.NOTIF.add_notification(weight_reset_result_message(result, "mapping"))


## Toast text for a weight-reset response. A 404 means the route (or area/mapping) is missing.
static func weight_reset_result_message(output: FeagiRequestOutput, success_noun: String) -> String:
	if output.success:
		var body: Dictionary = output.decode_response_as_dict()
		var total: int = 0
		if body.has("results") and body["results"] is Array:
			for entry in body["results"]:
				if entry is Dictionary:
					total += int(entry.get("synapses_reset", 0))
		else:
			total = int(body.get("synapses_reset", 0))
		return "Reset learned weights: %d %s reset (%s)" % [total, "synapse" if total == 1 else "synapses", success_noun]
	if output.failed_requirement:
		return "Weight reset unavailable: FEAGI is not ready"
	if output.has_timed_out:
		return "Weight reset failed: FEAGI did not respond"
	if output.response_code == 404:
		return "Weight reset failed: this FEAGI does not support weight reset (or the area/mapping was not found)"
	var details: PackedStringArray = output.decode_response_as_generic_error_code()
	if details[1].contains("different initial weights"): # FEAGI's own text names the areas by id
		return "Weights not reset: the rules of a connection start with different PSP ×, and FEAGI can't tell which synapse belongs to which rule. Give the rules the same PSP × first."
	return "Weight reset failed: %s" % details[1]
	
	
