extends FEAGIRequestGroup
class_name NeuronRequests
## Looking at single neurons, and watching the activity of areas.


#NOTE: No way to request a core area, since we shouldn't be able to make those directly!

## GET /v1/cortical_area/voxel_neurons — neurons and synapse details for a voxel (paginated).
func get_voxel_neurons(cortical_id: String, x: int, y: int, z: int, synapse_page: int = 0) -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var cid_enc: String = String(cortical_id).uri_encode()
	var q: String = "cortical_id=%s&x=%d&y=%d&z=%d&synapse_page=%d" % [cid_enc, x, y, z, synapse_page]
	var full_path: StringName = StringName(str(FeagiCore.network.http_API.address_list.GET_corticalArea_voxelNeurons) + "?" + q)
	var req: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_path)
	return await _call_feagi(req)


## GET /v1/cortical_area/memory — memory area runtime stats and a page of its memories (at most 32).
func get_memory_cortical_area(cortical_id: String, page: int = 0, page_size: int = 32) -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var cid_enc: String = String(cortical_id).uri_encode()
	var q: String = "cortical_id=%s&page=%d&page_size=%d" % [cid_enc, page, page_size]
	var full_path: StringName = StringName(str(FeagiCore.network.http_API.address_list.GET_corticalArea_memory) + "?" + q)
	var req: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_path)
	return await _call_feagi(req)


## GET /v1/connectome/memory_neuron — one memory, named by its area and its number in that area.
func get_memory_neuron(cortical_id: String, number: int) -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var q: String = "cortical_id=%s&number=%d" % [cortical_id.uri_encode(), number]
	var full_path: StringName = StringName(str(FeagiCore.network.http_API.address_list.GET_connectome_memoryNeuron) + "?" + q)
	var req: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_path)
	return await _call_feagi(req)


## Toggle the synaptic activity monitoring of cortical areas
func toggle_synaptic_monitoring(cortical_areas: Array[AbstractCorticalArea], should_monitor: bool) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !FeagiCore.feagi_local_cache.influxdb_availability:
		push_error("FEAGI Requests: InfluxDB is not available for toggling synaptic monitoring!")
		return FeagiRequestOutput.requirement_fail("NO_INFLUXDB")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"cortical_id_list" : AbstractCorticalArea.array_of_cortical_areas_to_array_of_cortical_IDs(cortical_areas)
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_monitoring_neuron_synapticPotential_set, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set synaptic monitoring on %d cortical areas!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	for cortical_area in cortical_areas:
		cortical_area.is_monitoring_synaptic_potential = should_monitor
	return FEAGI_response_data


## Toggle the membrane activity monitoring of cortical areas
func toggle_membrane_monitoring(cortical_areas: Array[AbstractCorticalArea], should_monitor: bool) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")

		return FeagiRequestOutput.requirement_fail("SOURCE_NOT_FOUND")
	if !FeagiCore.feagi_local_cache.influxdb_availability:
		push_error("FEAGI Requests: InfluxDB is not available for toggling membrane monitoring!")
		return FeagiRequestOutput.requirement_fail("NO_INFLUXDB")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"cortical_id_list" : AbstractCorticalArea.array_of_cortical_areas_to_array_of_cortical_IDs(cortical_areas)
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_monitoring_neuron_membranePotential_set, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set membrane monitoring on %d cortical areas!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	for cortical_area in cortical_areas:
		cortical_area.is_monitoring_membrane_potential = should_monitor
	return FEAGI_response_data
