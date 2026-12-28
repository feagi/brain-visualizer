extends FEAGIRequestGroup
class_name GenomeRequests
## The brain as a whole: loading, saving, moving on after a change made elsewhere, and FEAGI's own settings.


## A genome save waits until edits have paused this long.
const GENOME_SAVE_PAUSE_MSEC: int = 1500
var _genome_save_due_msec: int = 0
var _genome_save_waiting: bool = false


# WARNING: You probably don't want to call this directly!
## Runs a single (non-polling) healthcheck update
func single_health_check_call(update_cache_with_result: bool = false) -> FeagiRequestOutput:
	# Check if network components are properly initialized
	if not FeagiCore.network:
		push_error("FEAGI Requests: FeagiCore.network is null")
		return FeagiRequestOutput.requirement_fail("NETWORK_NULL")
	
	if not FeagiCore.network.http_API:
		push_error("FEAGI Requests: FeagiCore.network.http_API is null")
		return FeagiRequestOutput.requirement_fail("HTTP_API_NULL")
	
	if not FeagiCore.network.http_API.address_list:
		push_error("FEAGI Requests: FeagiCore.network.http_API.address_list is null")
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	
	var health_check_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_healthCheck)
	var response_data: FeagiRequestOutput = await _call_feagi(health_check_request)
	if response_data.success and update_cache_with_result:
		FeagiCore.feagi_local_cache.update_health_from_FEAGI_dict(response_data.decode_response_as_dict())
	return response_data


## Ledger page of genome changes with sequence greater than [param since_sequence].
func get_genome_changes(since_sequence: int) -> FeagiRequestOutput:
	if not FeagiCore.network or not FeagiCore.network.http_API or not FeagiCore.network.http_API.address_list:
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	var address := "%s?since=%d" % [str(FeagiCore.network.http_API.address_list.GET_genome_changes), since_sequence]
	var request := APIRequestWorkerDefinition.define_single_GET_call(StringName(address))
	return await _call_feagi(request)


## FAST initial health check for startup - bypasses global timeout/retry settings for instant response
func fast_initial_health_check() -> FeagiRequestOutput:
	# Check if network components are properly initialized
	if not FeagiCore.network:
		push_error("FEAGI Requests: FeagiCore.network is null")
		return FeagiRequestOutput.requirement_fail("NETWORK_NULL")
	
	if not FeagiCore.network.http_API:
		push_error("FEAGI Requests: FeagiCore.network.http_API is null")
		return FeagiRequestOutput.requirement_fail("HTTP_API_NULL")
	
	if not FeagiCore.network.http_API.address_list:
		push_error("FEAGI Requests: FeagiCore.network.http_API.address_list is null")
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	
	# 15 s: a large sensory injection can keep FEAGI from answering for 5 to 10 s.
	var fast_health_check_request := APIRequestWorkerDefinition.define_health_check(FeagiCore.network.http_API.address_list.GET_system_healthCheck, 15.0)
	var response_data: FeagiRequestOutput = await _call_feagi(fast_health_check_request)
	return response_data


#WARNING: You probably dont want to call this directly. Use FeagiCore.request_reload_genome() instead!
## Reloads the genome, returns if sucessful
func save_genome(file_path: String = "") -> FeagiRequestOutput:
	
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	# Prepare request body
	var request_body = {}
	if file_path != "":
		request_body["file_path"] = file_path
	
	# Make POST request to save genome
	var save_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_genome_save,
		request_body
	)
	var save_output: FeagiRequestOutput = await _call_feagi(save_request)
	
	if save_output.has_errored:
		push_error("FEAGI REQUEST: Failed to save genome!")
		print("FEAGI REQUEST: ❌ Genome save failed")
		return save_output
	
	return save_output


## Saves the genome once edits have paused, so a run of edits costs one save. Nobody waits for it: a failure is reported.
func save_genome_soon() -> void:
	_genome_save_due_msec = Time.get_ticks_msec() + GENOME_SAVE_PAUSE_MSEC
	if _genome_save_waiting:
		return
	_genome_save_waiting = true
	var tree := Engine.get_main_loop() as SceneTree
	while Time.get_ticks_msec() < _genome_save_due_msec:
		await tree.process_frame
	_genome_save_waiting = false # an edit during the save asks for another one
	var result: FeagiRequestOutput = await save_genome()
	if result.has_errored:
		var details: PackedStringArray = result.decode_response_as_generic_error_code()
		push_error("FEAGI Requests: genome save failed -> %s" % details)
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed", "FEAGI has your FeagiCore.requests.changes, but could not save the genome.\n\n%s\n%s" % [details[0], details[1]]))


## True while the user is in a run of edits that is not saved yet.
func is_editing() -> bool:
	return _genome_save_waiting


func reload_genome() -> FeagiRequestOutput:
	
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var cortical_area_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalArea_geometry)
	var morphologies_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_morphology_morphologies)
	var mappings_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalMapDetailed)
	var region_request:APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_region_regionsMembers)
	# Use dedicated IPU/OPU type endpoints instead of generic cortical_types
	var ipu_types_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_ipu_types)
	var opu_types_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_opu_types)
	
	# What FEAGI's brain is like before it is read. A robot that connects meanwhile adds areas that are missing in what was read.
	var health_before: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_healthCheck))

	# Get Cortical Area Data
	var cortical_data: FeagiRequestOutput = await _request_with_retry_for_reload_step1(cortical_area_request)
	if _return_if_HTTP_failed_and_automatically_handle(cortical_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 1: Cortical area data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI cortical summary data!")
		return cortical_data

	# Get Morphologies
	var morphologies_data: FeagiRequestOutput = await _call_feagi(morphologies_request)
	if _return_if_HTTP_failed_and_automatically_handle(morphologies_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 2: Morphology data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI morphology summary data!")
		return morphologies_data

	# Get Mapping Data
	var mapping_data: FeagiRequestOutput = await _call_feagi(mappings_request)
	if _return_if_HTTP_failed_and_automatically_handle(mapping_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 3: Mapping data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI mapping summary data!")
		return mapping_data
	
	# Get Region Data
	var region_data: FeagiRequestOutput = await _call_feagi(region_request)
	if _return_if_HTTP_failed_and_automatically_handle(region_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 4: Region data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI region data!")
		return region_data
	
	# Geometry doesn't say which unit an input or output area belongs to; its record does
	var geometry: Dictionary = cortical_data.decode_response_as_dict()
	var io_records: Dictionary = await FeagiCore.requests.new_areas._load_io_area_records(geometry)
	
	FeagiCore.feagi_local_cache.replace_whole_genome(
		geometry,
		morphologies_data.decode_response_as_dict(),
		mapping_data.decode_response_as_dict(),
		region_data.decode_response_as_dict(),
		io_records
	)
	if health_before.success:
		FeagiCore.feagi_local_cache._remember_hashes(health_before.decode_response_as_dict())
	
	# Get Template Data from dedicated IPU/OPU endpoints
	var ipu_types_data: FeagiRequestOutput = await _request_with_retry_for_reload_stage(ipu_types_request, "Step 6a IPU types")
	if _return_if_HTTP_failed_and_automatically_handle(ipu_types_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 6a: IPU types request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI IPU types data!")
		return ipu_types_data
	
	var opu_types_data: FeagiRequestOutput = await _request_with_retry_for_reload_stage(opu_types_request, "Step 6b OPU types")
	if _return_if_HTTP_failed_and_automatically_handle(opu_types_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 6b: OPU types request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI OPU types data!")
		return opu_types_data
	
	# Transform responses into format expected by cache
	var ipu_types_dict: Dictionary = ipu_types_data.decode_response_as_dict()
	var opu_types_dict: Dictionary = opu_types_data.decode_response_as_dict()
	
	# name_to_id_mapping maps capability_key -> [cortical_instance_ids] from current genome
	# Built from cortical areas so get_custom_names can resolve joint/limb names from agent capabilities
	var built_mappings: Dictionary = FeagiCore.feagi_local_cache.build_iopu_name_to_id_mapping_from_genome()
	var ipu_name_mapping: Dictionary = built_mappings.get("IPU", {})
	var opu_name_mapping: Dictionary = built_mappings.get("OPU", {})
	
	# Aggregate into expected structure
	var aggregated_templates: Dictionary = {
		"types": {
			"IPU": {
				"supported_devices": ipu_types_dict,
				"name_to_id_mapping": ipu_name_mapping  # Empty for now - will be populated from genome
			},
			"OPU": {
				"supported_devices": opu_types_dict,
				"name_to_id_mapping": opu_name_mapping  # Empty for now - will be populated from genome
			}
		}
	}
	
	# Template data loaded successfully
	FeagiCore.feagi_local_cache.update_templates_from_FEAGI(aggregated_templates)
	
	# Other stuff (asyncronous)
	get_burst_delay()
	get_supression_threshold()
	get_skip_rate()
	get_plasticity_queue_depth()
	
	# Get agent list
	await FeagiCore.requests.agents.refresh_agent_capabilities_cache(true)
	
	return FeagiRequestOutput.generic_success() # use generic success since we made multiple calls
	


## Retrieves FEAGIs Burst Rate
func get_burst_delay() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_burstEngine_simulationTimestep)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI Burst rate delay!")
		return FEAGI_response_data
	var delay: float = FEAGI_response_data.decode_response_as_number("simulation_timestep")
	if is_nan(delay) or delay <= 0.0:
		push_error("FEAGI Requests: Unreadable FEAGI Burst rate delay: %s" % FEAGI_response_data.decode_response_as_string())
		return FEAGI_response_data
	FeagiCore.feagi_retrieved_burst_rate(delay)
	return FEAGI_response_data


var burst_delays_sent: Array[float] = [] ## To tell a change made here from one by another program


## Set the burst rate
func update_burst_delay(new_delay_between_bursts: float) -> FeagiRequestOutput:
	if not burst_delays_sent.has(new_delay_between_bursts):
		burst_delays_sent.append(new_delay_between_bursts)
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Check network components are ready
	var network_check_result = _check_network_components_ready()
	if network_check_result != null:
		push_error("FEAGI Requests: Network components not ready for update_burst_delay!")
		return network_check_result
	
	if new_delay_between_bursts <= 0.0:
		push_error("FEAGI Requests: Cannot set delay between bursts to 0 or less!")
		return FeagiRequestOutput.requirement_fail("IMPOSSIBLE_BURST_DELAY")
	
	# Define Request
	var dict_to_send: Dictionary = 	{ "simulation_timestep": new_delay_between_bursts}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_feagi_burstEngine, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI burst rate delay!")
		return FEAGI_response_data
	var delay_before := FeagiCore.delay_between_bursts
	FeagiCore.feagi_retrieved_burst_rate(new_delay_between_bursts)
	if delay_before > 0.0 and not is_equal_approx(delay_before, new_delay_between_bursts):
		FeagiCore.requests.changes.report("neural step rate change", {"kind": GenomeChangeLog.BURST_RATE, "id": &"", "before": delay_before, "after": new_delay_between_bursts})
	return FEAGI_response_data


## Retrieves plasticity queue depth
func get_plasticity_queue_depth() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_neuroplasticity_plasticityQueueDepth)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI plasticity queue depth!")
		return FEAGI_response_data
	var depth: float = FEAGI_response_data.decode_response_as_number("depth")
	if is_nan(depth):
		push_error("FEAGI Requests: Unreadable FEAGI plasticity queue depth: %s" % FEAGI_response_data.decode_response_as_string())
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.update_plasticity_queue_depth(int(depth))
	return FEAGI_response_data


## Set the plasticity queue depth
func update_plasticity_queue_depth(new_depth: int) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if new_depth <= 0:
		push_error("FEAGI Requests: Cannot set plasticity queue depth to 0 or less!")
		return FeagiRequestOutput.requirement_fail("IMPOSSIBLE_PLASTICITY_QUEUE_DEPTH")
	
	# Define Request
	var dict_to_send: Dictionary = {} # We are doing this the dumb way again
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_neuroplasticity_plasticityQueueDepth + "?queue_depth=" + str(new_depth), dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI plasticity queue depth!")
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.update_plasticity_queue_depth(new_depth)
	return FEAGI_response_data


## Retrieves FEAGIs Skip Rate
func get_skip_rate() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_corticalAreaVisualizationSkipRate)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI skip rate!")
		return FEAGI_response_data
	var skip_rate: float = FEAGI_response_data.decode_response_as_number("skip_rate")
	if is_nan(skip_rate):
		push_error("FEAGI Requests: Unreadable FEAGI skip rate: %s" % FEAGI_response_data.decode_response_as_string())
		return FEAGI_response_data
	FeagiCore.feagi_recieved_skip_rate(int(skip_rate))
	return FEAGI_response_data


## Sets the skip rate
func change_skip_rate(new_skip_rate: int) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var dict_to_send: Dictionary = 	{ "burst_duration": new_skip_rate}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_system_corticalAreaVisualizationSkipRate, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI skip rate!")
		return FEAGI_response_data
	FeagiCore.feagi_recieved_skip_rate(new_skip_rate)
	return FEAGI_response_data


## Retrieves FEAGIs Skip Rate
func get_supression_threshold() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_corticalAreaVisualizationSupressionThreshold)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI supression threshold!")
		return FEAGI_response_data
	var threshold: float = FEAGI_response_data.decode_response_as_number("threshold")
	if is_nan(threshold):
		push_error("FEAGI Requests: Unreadable FEAGI supression threshold: %s" % FEAGI_response_data.decode_response_as_string())
		return FEAGI_response_data
	FeagiCore.feagi_recieved_supression_threshold(int(threshold))
	return FEAGI_response_data


## Sets the skip rate
func change_supression_threshold(new_skip_rate: int) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var dict_to_send: Dictionary = 	{ "burst_duration": new_skip_rate}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_system_corticalAreaVisualizationSupressionThreshold, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI skip rate!")
		return FEAGI_response_data
	FeagiCore.feagi_recieved_supression_threshold(new_skip_rate)
	return FEAGI_response_data


func retrieve_vision_tuning_parameters() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_input_vision)
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	return FEAGI_response_data


func send_vision_tuning_parameters(parameters: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_input_vision, parameters)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	return FEAGI_response_data


## Safe wrapper for making HTTP calls with network component validation
func _make_safe_http_call(request_definition: APIRequestWorkerDefinition) -> APIRequestWorker:
	# Check network components right before making the call
	var network_check = _check_network_components_ready()
	if network_check != null:
		# Return a fake worker that immediately fails
		var fake_worker = APIRequestWorker.new()
		# We can't easily create a failed worker, so we'll let the caller handle the null check
		return null
	
	return FeagiCore.network.http_API.make_HTTP_call(request_definition)


## Bounded retry helper used only for reload_genome Step 1 cortical summary retrieval.
## Uses FEAGI settings for deterministic timing and retry count.
func _request_with_retry_for_reload_step1(request_definition: APIRequestWorkerDefinition) -> FeagiRequestOutput:
	return await _request_with_retry_for_reload_stage(request_definition, "Step 1 cortical summary")


## Bounded retry helper used for selected reload_genome stages that can race FEAGI readiness.
## Uses FEAGI settings for deterministic timing and retry count.
func _request_with_retry_for_reload_stage(request_definition: APIRequestWorkerDefinition, stage_label: String) -> FeagiRequestOutput:
	var max_attempts: int = 1
	var retry_spacing_seconds: float = 0.0
	if FeagiCore.feagi_settings != null:
		max_attempts = maxi(1, FeagiCore.feagi_settings.number_of_times_to_retry_HTTP_connections + 1)
		retry_spacing_seconds = maxf(0.0, FeagiCore.feagi_settings.seconds_between_healthcheck_pings)
	
	var output: FeagiRequestOutput = FeagiRequestOutput.requirement_fail("REQUEST_NOT_EXECUTED")
	for attempt_index in range(max_attempts):
		var worker: APIRequestWorker = _make_safe_http_call(request_definition)
		if worker == null:
			return FeagiRequestOutput.requirement_fail("HTTP_WORKER_NULL")
		await worker.worker_done
		output = worker.retrieve_output_and_close()
		if not _return_if_HTTP_failed_and_automatically_handle(output):
			return output
		if attempt_index < max_attempts - 1:
			if retry_spacing_seconds > 0.0:
				await FeagiCore.get_tree().create_timer(retry_spacing_seconds).timeout
	return output


## One call to FEAGI. Leaves BV's cache alone.
## How many bursts FEAGI has run since it started, or -1.
func get_burst_count() -> int:
	if not FeagiCore.can_interact_with_feagi():
		return -1
	var answer := await _call_feagi(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_burstEngine_burstCounter))
	var count: float = NAN if answer.has_errored or answer.has_timed_out else answer.decode_response_as_number("burst_count")
	return -1 if is_nan(count) else int(count)
