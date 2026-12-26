extends RefCounted
class_name FEAGIRequests

## Global flag to prevent region frame refresh during active clone operations
static var _clone_operation_in_progress: bool = false

## IO preset that puts one area in both designated_inputs and designated_outputs of its region.
const IO_PRESET_INPUT_AND_OUTPUT: StringName = &"Input & output"

#region Genome and FEAGI general

## A genome save waits until edits have paused this long.
const GENOME_SAVE_PAUSE_MSEC: int = 1500

var _genome_save_due_msec: int = 0
var _genome_save_waiting: bool = false

## Every accepted edit is reported here together with the values from before it.
var changes: GenomeChangeLog = GenomeChangeLog.new()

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
	var health_check_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(health_check_request)
	
	await health_check_worker.worker_done
	
	var response_data: FeagiRequestOutput = health_check_worker.retrieve_output_and_close()
	if response_data.success and update_cache_with_result:
		FeagiCore.feagi_local_cache.update_health_from_FEAGI_dict(response_data.decode_response_as_dict())
	return response_data


## Ledger page of genome changes with sequence greater than [param since_sequence].
func get_genome_changes(since_sequence: int) -> FeagiRequestOutput:
	if not FeagiCore.network or not FeagiCore.network.http_API or not FeagiCore.network.http_API.address_list:
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	var address := "%s?since=%d" % [str(FeagiCore.network.http_API.address_list.GET_genome_changes), since_sequence]
	var request := APIRequestWorkerDefinition.define_single_GET_call(StringName(address))
	var worker := FeagiCore.network.http_API.make_HTTP_call(request)
	await worker.worker_done
	return worker.retrieve_output_and_close()


## What each program and robot connected to FEAGI can do, by ID.
func get_agent_capabilities() -> FeagiRequestOutput:
	if not FeagiCore.network or not FeagiCore.network.http_API or not FeagiCore.network.http_API.address_list:
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	var worker := FeagiCore.network.http_API.make_HTTP_call(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_agent_capabilities_all))
	await worker.worker_done
	return worker.retrieve_output_and_close()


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
	
	# Create FAST health check - manual settings to bypass global defaults
	var health_url: StringName = FeagiCore.network.http_API.address_list.GET_system_healthCheck
	var fast_health_check_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.new()
	fast_health_check_request.full_address = health_url
	fast_health_check_request.method = HTTPClient.Method.METHOD_GET
	fast_health_check_request.call_type = APIRequestWorker.CALL_PROCESS_TYPE.SINGLE
	fast_health_check_request.data_to_send_to_FEAGI = null
	
	# FAST settings for startup (but with increased timeout for large injections)
	# Increased from 2.0 to 15.0 to tolerate large sensory injections that may block burst loop
	# Large NIfTI frames can take 5-10 seconds to inject, causing temporary API unresponsiveness
	fast_health_check_request.http_timeout = 15.0  # Increased timeout: 15 seconds to handle large injections
	fast_health_check_request.number_of_retries_allowed = 1
	
	var health_check_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(fast_health_check_request)
	await health_check_worker.worker_done
	
	var response_data: FeagiRequestOutput = health_check_worker.retrieve_output_and_close()
	return response_data


#WARNING: You probably dont want to call this directly. Use FeagiCore.request_reload_genome() instead!
## Reloads the genome, returns if sucessful
func save_genome(file_path: String = "") -> FeagiRequestOutput:
	print("FEAGI REQUEST: Saving genome to disk...")
	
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
	var save_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(save_request)
	await save_worker.worker_done
	var save_output: FeagiRequestOutput = save_worker.retrieve_output_and_close()
	
	if save_output.has_errored:
		push_error("FEAGI REQUEST: Failed to save genome!")
		print("FEAGI REQUEST: ❌ Genome save failed")
		return save_output
	
	print("FEAGI REQUEST: ✅ Genome saved successfully")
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
			"Save failed", "FEAGI has your changes, but could not save the genome.\n\n%s\n%s" % [details[0], details[1]]))


## True while the user is in a run of edits that is not saved yet.
func is_editing() -> bool:
	return _genome_save_waiting


## Moves areas in 3D with one call. [param moves]: AbstractCorticalArea -> Vector3i. They move here at once.
## Areas FEAGI did not move go back. Returns the ids of those.
func move_cortical_areas_3D(moves: Dictionary) -> Array[StringName]:
	var areas: Array[AbstractCorticalArea] = []
	areas.assign(moves.keys())
	var before: Dictionary = {}
	var request: Dictionary = {"cortical_id_list": AbstractCorticalArea.cortical_area_array_to_ID_array(areas)}
	for area in areas:
		before[area] = area.coordinates_3D
		request[area.cortical_ID] = {"coordinates_3d": FEAGIUtils.vector3i_to_array(moves[area])}
		area.moved_at = AbstractCorticalArea.MOVING
		area.FEAGI_change_coordinates_3D(moves[area])

	var not_ready: FeagiRequestOutput = _check_network_components_ready()
	var result: FeagiRequestOutput = not_ready
	if not_ready == null:
		var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(APIRequestWorkerDefinition.define_single_PUT_call(
			FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, request))
		await worker.worker_done
		result = worker.retrieve_output_and_close()
	for area in areas:
		area.moved_at = Time.get_ticks_usec()
	var refused: Array[StringName] = []
	if result.success:
		return refused

	# FEAGI stops at the first area it refuses, so some may have moved. Go back, then read where they really are.
	for area in areas:
		if area.coordinates_3D == moves[area]: # not moved again meanwhile
			area.FEAGI_change_coordinates_3D(before[area])
	if not_ready == null:
		await get_cortical_areas(areas)
	for area in areas:
		if area.coordinates_3D != moves[area]:
			refused.append(area.cortical_ID)
	return refused


## Upload a genome file to create a pending amalgamation.
func request_amalgamation_by_upload(genome_path: String) -> FeagiRequestOutput:
	print("FEAGI REQUEST: Uploading genome for amalgamation...")
	
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	if genome_path == "":
		push_error("FEAGI REQUEST: Genome path is empty")
		return FeagiRequestOutput.requirement_fail("GENOME_PATH_EMPTY")
	if genome_path.get_extension().to_lower() != "genome":
		push_error("FEAGI REQUEST: Genome files must use the .genome extension")
		return FeagiRequestOutput.requirement_fail("GENOME_FILE_EXTENSION_INVALID")
	if not FileAccess.file_exists(genome_path):
		push_error("FEAGI REQUEST: Genome file not found at %s" % genome_path)
		return FeagiRequestOutput.requirement_fail("GENOME_FILE_NOT_FOUND")
	
	var file := FileAccess.open(genome_path, FileAccess.READ)
	if file == null:
		push_error("FEAGI REQUEST: Unable to open genome file at %s" % genome_path)
		return FeagiRequestOutput.requirement_fail("GENOME_FILE_OPEN_FAILED")
	var file_bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	
	var boundary: String = "----FeagiBoundary" + str(Time.get_unix_time_from_system()) + str(randi())
	var filename: String = genome_path.get_file()
	
	var header_text := "--%s\r\n" % boundary
	header_text += "Content-Disposition: form-data; name=\"file\"; filename=\"%s\"\r\n" % filename
	header_text += "Content-Type: application/vnd.feagi.genome+json\r\n\r\n"
	var footer_text := "\r\n--%s--\r\n" % boundary
	
	var body := PackedByteArray()
	body.append_array(header_text.to_utf8_buffer())
	body.append_array(file_bytes)
	body.append_array(footer_text.to_utf8_buffer())
	
	var request := HTTPRequest.new()
	FeagiCore.network.http_API.add_child(request)
	
	var headers := FeagiCore.network.http_API.get_headers()
	var filtered_headers := PackedStringArray()
	for header in headers:
		if not String(header).to_lower().begins_with("content-type:"):
			filtered_headers.append(header)
	filtered_headers.append("Content-Type: multipart/form-data; boundary=%s" % boundary)
	
	var endpoint: StringName = FeagiCore.network.http_API.address_list.POST_genome_amalgamationByUpload
	var err := request.request_raw(endpoint, filtered_headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		request.queue_free()
		push_error("FEAGI REQUEST: HTTPRequest failed to start (code %d)" % err)
		return FeagiRequestOutput.requirement_fail("GENOME_UPLOAD_REQUEST_FAILED")
	
	var response = await request.request_completed
	request.queue_free()
	var response_code: int = response[1]
	var response_body: PackedByteArray = response[3]
	
	if response_code == 0:
		return FeagiRequestOutput.response_no_response(false)
	if response_code != 200:
		return FeagiRequestOutput.response_error_response(response_body, false, response_code)
	
	return FeagiRequestOutput.response_success(response_body, false, response_code)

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
	var health_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_healthCheck))
	await health_worker.worker_done
	var health_before: FeagiRequestOutput = health_worker.retrieve_output_and_close()

	# Get Cortical Area Data
	var cortical_data: FeagiRequestOutput = await _request_with_retry_for_reload_step1(cortical_area_request)
	if _return_if_HTTP_failed_and_automatically_handle(cortical_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 1: Cortical area data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI cortical summary data!")
		return cortical_data

	# Get Morphologies
	var morphologies_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(morphologies_request)
	await morphologies_worker.worker_done
	var morphologies_data: FeagiRequestOutput = morphologies_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(morphologies_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 2: Morphology data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI morphology summary data!")
		return morphologies_data

	# Get Mapping Data
	var mapping_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(mappings_request)
	await mapping_worker.worker_done
	var mapping_data: FeagiRequestOutput = mapping_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(mapping_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 3: Mapping data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI mapping summary data!")
		return mapping_data
	
	# Get Region Data
	var region_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(region_request)
	await region_worker.worker_done
	var region_data: FeagiRequestOutput = region_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(region_data):
		print("FEAGI REQUEST: [3D_SCENE_DEBUG] ❌ FAILED at Step 4: Region data request failed!")
		push_error("FEAGI Requests: Unable to grab FEAGI region data!")
		return region_data
	
	FeagiCore.feagi_local_cache.replace_whole_genome(
		cortical_data.decode_response_as_dict(),
		morphologies_data.decode_response_as_dict(),
		mapping_data.decode_response_as_dict(),
		region_data.decode_response_as_dict()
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
	await refresh_agent_capabilities_cache(true)
	
	return FeagiRequestOutput.generic_success() # use generic success since we made multiple calls
	

## Retrieves FEAGIs Burst Rate
func get_burst_delay() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_burstEngine_simulationTimestep)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI Burst rate delay!")
		return FEAGI_response_data
	var response: String = FEAGI_response_data.decode_response_as_string()
	FeagiCore.feagi_retrieved_burst_rate(response.to_float())
	return FEAGI_response_data

## Helper to extract device entries from device_grouping, including device_properties (resolution, etc).
## Uses channel_index_override when present so feagi_index matches FDP decode channel for hover lookup.
func _resolve_channel_index_override(override_val: Variant, loop_index: int) -> int:
	if override_val == null:
		return loop_index
	if override_val is int or override_val is float:
		return int(override_val)
	if override_val is String:
		var parsed_override := str(override_val).strip_edges()
		if parsed_override != "":
			if parsed_override.is_valid_int():
				return parsed_override.to_int()
			if parsed_override.is_valid_float():
				return int(parsed_override.to_float())
	return loop_index

func _extract_devices_from_device_grouping(device_grouping: Array) -> Dictionary:
	var devices: Dictionary = {}
	var loop_index: int = 0
	for channel in device_grouping:
		if channel is not Dictionary:
			continue
		var override_val: Variant = channel.get("channel_index_override")
		var feagi_index: int = _resolve_channel_index_override(override_val, loop_index)
		var custom_name: String = str(channel.get("friendly_name", "ch_%d" % loop_index))
		var device_entry: Dictionary = {"custom_name": custom_name, "feagi_index": feagi_index}
		var channel_props = channel.get("device_properties", {})
		if channel_props is Dictionary:
			for prop_key in channel_props:
				var prop_val = channel_props[prop_key]
				if prop_val is Dictionary and prop_val.has("value"):
					device_entry[prop_key] = prop_val["value"]
				else:
					device_entry[prop_key] = prop_val
		devices[str(feagi_index)] = device_entry
		loop_index += 1
	return devices

func _make_unit_scoped_capability_config(
	agent_id: String,
	agent_name: String,
	section_key: String,
	capability_key: String,
	unit_index: int,
	devices: Dictionary
) -> Dictionary:
	var result: Dictionary = {"agent_ID": agent_id}
	if not agent_name.is_empty():
		result["agent_name"] = agent_name
	result[section_key] = {capability_key: devices}
	result[section_key + "_unit_indices"] = {capability_key: unit_index}
	return result

## Convert device_registrations (output_units_and_decoder_properties, input_units_and_encoder_properties)
## into per-unit capabilities-like configs so multi-unit MuJoCo models retain all channel groups.
## Keys normalized to snake_case (positional_servo, rotary_motor, camera, etc).
func _device_registrations_to_capabilities_configs(device_registrations: Dictionary, agent_id: String, agent_name: String = "") -> Array[Dictionary]:
	var configs: Array[Dictionary] = []
	var output_units = device_registrations.get("output_units_and_decoder_properties", {})
	if output_units is Dictionary and not output_units.is_empty():
		for unit_key in output_units.keys():
			var snake_key: String = str(unit_key).to_lower().replace(" ", "_")
			if "positional" in snake_key and "servo" in snake_key:
				snake_key = "positional_servo"
			elif "rotary" in snake_key and "motor" in snake_key:
				snake_key = "rotary_motor"
			var entries = output_units[unit_key]
			if entries is not Array:
				continue
			for entry in entries:
				if entry is not Array or entry.is_empty():
					continue
				var unit_def = entry[0]
				if unit_def is not Dictionary:
					continue
				var device_grouping = unit_def.get("device_grouping", [])
				if device_grouping is not Array:
					continue
				var devices: Dictionary = _extract_devices_from_device_grouping(device_grouping)
				if devices.is_empty():
					continue
				var unit_index: int = int(unit_def.get("cortical_unit_index", -1))
				configs.append(_make_unit_scoped_capability_config(
					agent_id,
					agent_name,
					"output",
					snake_key,
					unit_index,
					devices
				))
	var input_units = device_registrations.get("input_units_and_encoder_properties", {})
	if input_units is Dictionary and not input_units.is_empty():
		const INPUT_UNIT_TO_CAPABILITY_KEY: Dictionary = {
			"vision": "camera",
			"infrared": "infrared",
			"proximity": "proximity",
			"accelerometer": "accelerometer",
			"gyro": "gyro",
			"battery": "battery",
			"camera": "camera",
			"miscellaneous": "miscellaneous",
			"gpio_digital": "gpio_digital",
			"gpio_analog": "gpio_analog",
			"pressure": "pressure",
			"lidar": "lidar",
			"audio": "audio",
			"servo_motion": "servo_motion",
			"servo_position": "servo_position",
		}
		for unit_key in input_units.keys():
			var snake_key: String = str(unit_key).to_lower().replace(" ", "_")
			var capability_key: String = INPUT_UNIT_TO_CAPABILITY_KEY.get(snake_key, snake_key)
			var entries = input_units[unit_key]
			if entries is not Array:
				continue
			for entry in entries:
				if entry is not Array or entry.is_empty():
					continue
				var unit_def = entry[0]
				if unit_def is not Dictionary:
					continue
				var device_grouping = unit_def.get("device_grouping", [])
				if device_grouping is not Array:
					continue
				var devices: Dictionary = _extract_devices_from_device_grouping(device_grouping)
				if devices.is_empty():
					continue
				var unit_index: int = int(unit_def.get("cortical_unit_index", -1))
				configs.append(_make_unit_scoped_capability_config(
					agent_id,
					agent_name,
					"input",
					capability_key,
					unit_index,
					devices
				))
	return configs

## Refreshes cached agent capabilities and device registrations using the bulk endpoint.
func refresh_agent_capabilities_cache(include_device_registrations: bool = true) -> FeagiRequestOutput:
	FeagiCore.feagi_local_cache.clear_configuration_jsons()
	FeagiCore.feagi_local_cache.clear_agent_capabilities_map()
	if FeagiCore.network != null and not FeagiCore.network.supports_feature(FEAGINetworking.FEAGI_FEATURE.AGENT_REGISTRY):
		# This FEAGI has no agent registry; the cache stays empty instead of logging a failed request.
		return FeagiRequestOutput.requirement_fail("FEAGI_FEATURE_UNSUPPORTED")
	var query_suffix: StringName = "?include_device_registrations=true" if include_device_registrations else ""
	var agent_caps_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(
		FeagiCore.network.http_API.address_list.GET_agent_capabilities_all + query_suffix
	)
	var agent_caps_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(agent_caps_request)
	await agent_caps_worker.worker_done
	var agent_caps_data: FeagiRequestOutput = agent_caps_worker.retrieve_output_and_close()
	# Current FEAGI builds may not expose the legacy bulk capabilities endpoint.
	# Treat 404 as "feature unavailable" and keep running with an empty cache.
	if agent_caps_data.response_code == 404:
		push_warning("FEAGI Requests: Agent capabilities endpoint unavailable (404); skipping cache refresh.")
		FeagiCore.feagi_local_cache.set_agent_capabilities_raw_json("{}")
		FeagiCore.feagi_local_cache.set_agent_capabilities_schema_errors({})
		FeagiCore.feagi_local_cache.set_agent_capabilities_map({})
		return FeagiRequestOutput.generic_success()
	if _return_if_HTTP_failed_and_automatically_handle(agent_caps_data):
		push_error("FEAGI Requests: Unable to grab FEAGI agent capability data!")
		return agent_caps_data
	var agent_caps_map: Dictionary = {}
	var raw_json := agent_caps_data.decode_response_as_string()
	FeagiCore.feagi_local_cache.set_agent_capabilities_raw_json(raw_json)
	FeagiCore.feagi_local_cache.set_agent_capabilities_schema_errors({})
	if ClassDB.class_exists("FeagiSensorimotorSchema"):
		var schema := FeagiSensorimotorSchema.new()
		var parsed = schema.parse_agent_capabilities(raw_json)
		if parsed is Dictionary and not parsed.is_empty():
			agent_caps_map = parsed
		else:
			agent_caps_map = agent_caps_data.decode_response_as_dict()
		var schema_errors = schema.validate_agent_capabilities(raw_json)
		if schema_errors is Dictionary:
			FeagiCore.feagi_local_cache.set_agent_capabilities_schema_errors(schema_errors)
	else:
		agent_caps_map = agent_caps_data.decode_response_as_dict()
	var filtered_caps_map: Dictionary = {}
	for agent_id in agent_caps_map.keys():
		if str(agent_id).begins_with("bv_"):
			continue
		var agent_entry = agent_caps_map[agent_id]
		if agent_entry is Dictionary:
			filtered_caps_map[agent_id] = agent_entry
			if agent_entry.has("capabilities") and agent_entry["capabilities"] is Dictionary:
				var capabilities: Dictionary = agent_entry["capabilities"]
				capabilities["agent_ID"] = str(agent_id)
				capabilities["agent_name"] = str(agent_entry.get("agent_name", agent_id))
				FeagiCore.feagi_local_cache.append_configuration_json(capabilities)
			if agent_entry.has("device_registrations") and agent_entry["device_registrations"] is Dictionary:
				var converted_configs := _device_registrations_to_capabilities_configs(
					agent_entry["device_registrations"],
					str(agent_id),
					str(agent_entry.get("agent_name", agent_id))
				)
				for converted in converted_configs:
					if not converted.is_empty():
						FeagiCore.feagi_local_cache.append_configuration_json(converted)
	FeagiCore.feagi_local_cache.set_agent_capabilities_map(filtered_caps_map)
	return agent_caps_data


## Refreshes agent capabilities from FEAGI when the delete flow involves IPU/OPU so device registrations are present for the IO delete guard.
func ensure_agent_capabilities_cached_for_delete_guard(objects_to_delete: Array[GenomeObject] = []) -> FeagiRequestOutput:
	if FeagiCore == null or not FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var need_refresh := objects_to_delete.is_empty()
	if not need_refresh:
		for o in objects_to_delete:
			if o is AbstractCorticalArea:
				var t: AbstractCorticalArea.CORTICAL_AREA_TYPE = (o as AbstractCorticalArea).cortical_type
				if t == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU or t == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
					need_refresh = true
					break
	if not need_refresh:
		return FeagiRequestOutput.generic_success()
	var refresh_out: FeagiRequestOutput = await refresh_agent_capabilities_cache(true)
	await supplement_agent_capabilities_device_registrations_from_http()
	return refresh_out


## Fills missing [code]device_registrations[/code] on cached agents via GET [code]/v1/agent/{agent_id}/device_registrations[/code] (capabilities/all often returns null there).
func supplement_agent_capabilities_device_registrations_from_http() -> void:
	if FeagiCore == null or not FeagiCore.can_interact_with_feagi() or FeagiCore.network == null or FeagiCore.network.http_API == null:
		return
	if not FeagiCore.network.supports_feature(FEAGINetworking.FEAGI_FEATURE.DEVICE_REGISTRATIONS):
		return
	var list_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(
		FeagiCore.network.http_API.address_list.GET_agent_list
	)
	var list_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(list_def)
	await list_worker.worker_done
	var list_out: FeagiRequestOutput = list_worker.retrieve_output_and_close()
	if list_out.has_errored or not list_out.success:
		return
	var agent_id_set: Dictionary = {}
	var parsed_list: Variant = JSON.parse_string(list_out.decode_response_as_string())
	if parsed_list is Array:
		for x in parsed_list as Array:
			var sid: String = str(x).strip_edges()
			if not sid.is_empty():
				agent_id_set[sid] = true
	elif parsed_list is Dictionary:
		for k in (parsed_list as Dictionary).keys():
			var sk: String = str(k).strip_edges()
			if not sk.is_empty():
				agent_id_set[sk] = true
	for k in FeagiCore.feagi_local_cache.agent_capabilities_map.keys():
		var cap_key: String = str(k).strip_edges()
		if cap_key.is_empty() or cap_key.begins_with("bv_"):
			continue
		agent_id_set[cap_key] = true
	var base_reg_path: String = str(FeagiCore.network.http_API.address_list.GET_agent_device_registrations)
	for agent_id in agent_id_set.keys():
		if str(agent_id).begins_with("bv_"):
			continue
		var entry: Variant = FeagiCore.feagi_local_cache.agent_capabilities_map.get(agent_id)
		if entry is Dictionary:
			var dr: Variant = (entry as Dictionary).get("device_registrations", null)
			if dr is Dictionary and (dr as Dictionary).size() > 0:
				continue
		var full_url: StringName = StringName(base_reg_path.replace("{agent_id}", str(agent_id)))
		var get_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_url)
		var get_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(get_def)
		await get_worker.worker_done
		var reg_out: FeagiRequestOutput = get_worker.retrieve_output_and_close()
		if reg_out.has_errored or not reg_out.success:
			continue
		var dr_dict: Dictionary = reg_out.decode_response_as_dict()
		if dr_dict.is_empty():
			continue
		FeagiCore.feagi_local_cache.merge_device_registrations_for_agent(str(agent_id), dr_dict)


## Import device registrations for a specific agent.
func import_device_registrations(agent_id: StringName, device_registrations: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if FeagiCore.network != null and not FeagiCore.network.supports_feature(FEAGINetworking.FEAGI_FEATURE.DEVICE_REGISTRATIONS):
		push_warning("FEAGI Requests: This FEAGI does not accept device registrations.")
		return FeagiRequestOutput.requirement_fail("FEAGI_FEATURE_UNSUPPORTED")
	var base_url: StringName = FeagiCore.network.http_API.address_list.POST_agent_device_registrations
	var full_url: StringName = StringName(String(base_url).replace("{agent_id}", str(agent_id)))
	var dict_to_send: Dictionary = { "device_registrations": device_registrations }
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(full_url, dict_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to import device registrations for agent %s!" % agent_id)
	return FEAGI_response_data


var burst_delays_sent: Array[float] = [] ## To tell a change made here from one by another program

## Set the burst rate
func update_burst_delay(new_delay_between_bursts: float) -> FeagiRequestOutput:
	if not burst_delays_sent.has(new_delay_between_bursts):
		burst_delays_sent.append(new_delay_between_bursts)
	print("🔥 FEAGI REQUEST: update_burst_delay called with %s seconds" % new_delay_between_bursts)
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		print("🔥 FEAGI REQUEST: ERROR - can_interact_with_feagi() returned false!")
		print("🔥 FEAGI REQUEST: Current genome state: %s" % FeagiCore.GENOME_LOAD_STATE.keys()[FeagiCore.genome_load_state])
		print("🔥 FEAGI REQUEST: Required state: GENOME_READY")
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	print("🔥 FEAGI REQUEST: can_interact_with_feagi() check passed")
	
	# Check network components are ready
	var network_check_result = _check_network_components_ready()
	if network_check_result != null:
		print("🔥 FEAGI REQUEST: ERROR - network components not ready! Result: %s" % network_check_result)
		push_error("FEAGI Requests: Network components not ready for update_burst_delay!")
		return network_check_result
	print("🔥 FEAGI REQUEST: network components check passed")
	
	if new_delay_between_bursts <= 0.0:
		print("🔥 FEAGI REQUEST: ERROR - delay <= 0.0: %s" % new_delay_between_bursts)
		push_error("FEAGI Requests: Cannot set delay between bursts to 0 or less!")
		return FeagiRequestOutput.requirement_fail("IMPOSSIBLE_BURST_DELAY")
	print("🔥 FEAGI REQUEST: All checks passed, proceeding with API call...")
	print("FEAGI REQUEST: Request setting delay between bursts to %s" % new_delay_between_bursts)
	
	# Define Request
	var dict_to_send: Dictionary = 	{ "simulation_timestep": new_delay_between_bursts}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_feagi_burstEngine, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI burst rate delay!")
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated delay between bursts to %s" % new_delay_between_bursts)
	var delay_before := FeagiCore.delay_between_bursts
	FeagiCore.feagi_retrieved_burst_rate(new_delay_between_bursts)
	if delay_before > 0.0 and not is_equal_approx(delay_before, new_delay_between_bursts):
		changes.report("burst rate change", {"kind": GenomeChangeLog.BURST_RATE, "id": &"", "before": delay_before, "after": new_delay_between_bursts})
	return FEAGI_response_data

## Retrieves plasticity queue depth
func get_plasticity_queue_depth() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_neuroplasticity_plasticityQueueDepth)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI plasticity queue depth!")
		return FEAGI_response_data
	var response: String = FEAGI_response_data.decode_response_as_string()
	
	FeagiCore.feagi_local_cache.update_plasticity_queue_depth(response.to_int())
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
	print("FEAGI REQUEST: Request setting plasticity queue depth to to %s" % str(new_depth))
	
	# Define Request
	var dict_to_send: Dictionary = {} # We are doing this the dumb way again
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_neuroplasticity_plasticityQueueDepth + "?queue_depth=" + str(new_depth), dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI plasticity queue depth!")
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated plasticity queue depth to %d" % new_depth)
	FeagiCore.feagi_local_cache.update_plasticity_queue_depth(new_depth)
	return FEAGI_response_data

## Retrieves FEAGIs Skip Rate
func get_skip_rate() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_corticalAreaVisualizationSkipRate)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI skip rate!")
		return FEAGI_response_data
	var response: String = FEAGI_response_data.decode_response_as_string()
	FeagiCore.feagi_recieved_skip_rate(response.to_int())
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI skip rate!")
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated skip rate to %d" % new_skip_rate)
	FeagiCore.feagi_recieved_skip_rate(new_skip_rate)
	return FEAGI_response_data

## Retrieves FEAGIs Skip Rate
func get_supression_threshold() -> FeagiRequestOutput:
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_system_corticalAreaVisualizationSupressionThreshold)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab FEAGI supression threshold!")
		return FEAGI_response_data
	var response: String = FEAGI_response_data.decode_response_as_string()
	FeagiCore.feagi_recieved_supression_threshold(response.to_int())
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update FEAGI skip rate!")
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated supression threshold to %d" % new_skip_rate)
	FeagiCore.feagi_recieved_supression_threshold(new_skip_rate)
	return FEAGI_response_data

func retrieve_vision_tuning_parameters() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_input_vision)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	return FEAGI_response_data

func send_vision_tuning_parameters(parameters: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_input_vision, parameters)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	return FEAGI_response_data

#endregion
#region Regions summary (lightweight)

## Fetches the regions summary (members, inputs, outputs) without reloading the entire genome
func get_regions_summary() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var region_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_region_regionsMembers)
	var region_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(region_request)
	await region_worker.worker_done
	var region_data: FeagiRequestOutput = region_worker.retrieve_output_and_close()
	_return_if_HTTP_failed_and_automatically_handle(region_data)
	return region_data

#endregion

#region Cortical area geometry (lightweight)

## Fetches the cortical area geometry without reloading the entire genome
func get_cortical_area_geometry() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var cortical_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalArea_geometry)
	var cortical_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(cortical_request)
	await cortical_worker.worker_done
	var cortical_data: FeagiRequestOutput = cortical_worker.retrieve_output_and_close()
	_return_if_HTTP_failed_and_automatically_handle(cortical_data)
	return cortical_data

#endregion

#region Morphology summary (lightweight)

## Fetches morphology summary without reloading the entire genome
func get_morphologies_summary() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var morphologies_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_morphology_morphologies)
	var morphologies_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(morphologies_request)
	await morphologies_worker.worker_done
	var morphologies_data: FeagiRequestOutput = morphologies_worker.retrieve_output_and_close()
	_return_if_HTTP_failed_and_automatically_handle(morphologies_data)
	return morphologies_data

#endregion

#region Mapping summary (lightweight)

## Fetches the cortical mapping summary without reloading the entire genome
func get_mapping_summary() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var mappings_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalMapDetailed)
	var mapping_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(mappings_request)
	await mapping_worker.worker_done
	var mapping_data: FeagiRequestOutput = mapping_worker.retrieve_output_and_close()
	_return_if_HTTP_failed_and_automatically_handle(mapping_data)
	return mapping_data

func get_classifiers() -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var classifiers_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_genome_classifiers)
	var classifiers_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(classifiers_request)
	await classifiers_worker.worker_done
	var classifiers_data: FeagiRequestOutput = classifiers_worker.retrieve_output_and_close()
	_return_if_HTTP_failed_and_automatically_handle(classifiers_data)
	return classifiers_data

#endregion


## Mass move a bunch of genome objects at once (FIXED: Use correct API endpoints for each object type)
func mass_move_genome_objects_2D(genome_objects_mapped_to_new_locations_as_vector2is: Dictionary) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	for move in genome_objects_mapped_to_new_locations_as_vector2is.keys():
		if !genome_objects_mapped_to_new_locations_as_vector2is[move] is Vector2i:
			push_error("FEAGI Requests: Value does not seem to be a Vector2i!" % move)
			return FeagiRequestOutput.requirement_fail("INVALID_VALUE")
		#TODO ID check
	
	# CRITICAL FIX: Separate cortical areas from brain regions to use correct API endpoints
	var cortical_areas_to_move: Array[AbstractCorticalArea] = []
	var cortical_area_positions: Dictionary = {}
	var brain_regions_to_move: Dictionary = {}
	
	# Separate objects by type
	for genome_object in genome_objects_mapped_to_new_locations_as_vector2is.keys():
		var new_position = genome_objects_mapped_to_new_locations_as_vector2is[genome_object]
		
		if genome_object is AbstractCorticalArea:
			# Cortical areas: Use /v1/cortical_area/multi/cortical_area endpoint
			var cortical_area = genome_object as AbstractCorticalArea
			var cortical_id := String(cortical_area.cortical_ID).strip_edges()
			if cortical_id.is_empty():
				push_warning("FEAGI Requests: Skipping cortical area move with empty cortical_id")
				continue
			# Ignore stale UI objects that no longer exist in cache to avoid hard-failing the entire
			# multi-update request with a NotFound error for one obsolete cortical ID.
			if cortical_area.cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				push_warning("FEAGI Requests: Skipping stale cortical area move for missing cache id %s" % cortical_id)
				continue
			cortical_areas_to_move.append(cortical_area)
			cortical_area_positions[cortical_area] = new_position
			print("FEAGI REQUEST: Will update cortical area %s position using cortical_area API" % cortical_area.cortical_ID)
		elif genome_object is BrainRegion:
			# Brain regions: Use /v1/region/relocate_members endpoint  
			var brain_region = genome_object as BrainRegion
			brain_regions_to_move[brain_region] = new_position
			print("FEAGI REQUEST: Will update brain region %s position using region API" % brain_region.friendly_name)
		else:
			push_warning("FEAGI Requests: Unknown genome object type for movement: %s" % genome_object.get_class())
	
	var final_result: FeagiRequestOutput
	
	# Handle cortical areas (use cortical area properties API - CORRECT!)
	if cortical_areas_to_move.size() > 0:
		print("FEAGI REQUEST: Moving %d cortical areas using CORRECT /v1/cortical_area/multi/cortical_area API" % cortical_areas_to_move.size())
		
		# Build properties dictionary with coordinate_2d for each cortical area
		var properties = {}
		for cortical_area in cortical_areas_to_move:
			var new_coords = cortical_area_positions[cortical_area]
			properties[cortical_area.cortical_ID] = {"coordinate_2d": FEAGIUtils.vector2i_to_array(new_coords)}
		
		# Use the existing update_cortical_areas function logic but with coordinate updates
		properties["cortical_id_list"] = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas_to_move)
		var cortical_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, properties)
		
		var cortical_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(cortical_request)
		await cortical_worker.worker_done
		final_result = cortical_worker.retrieve_output_and_close()
		
		if _return_if_HTTP_failed_and_automatically_handle(final_result):
			push_error("FEAGI Requests: Unable to move %d cortical areas using cortical_area API!" % cortical_areas_to_move.size())
			return final_result
		
		print("FEAGI REQUEST: Successfully moved %d cortical areas using CORRECT cortical_area API!" % cortical_areas_to_move.size())
		
		# Update local cache for cortical areas
		for cortical_area in cortical_areas_to_move:
			var movement_dict = {cortical_area: cortical_area_positions[cortical_area]}
			FeagiCore.feagi_local_cache.FEAGI_mass_update_2D_positions(movement_dict)
	
	# Handle brain regions (use region relocate_members API - may be correct for regions)
	if brain_regions_to_move.size() > 0:
		print("FEAGI REQUEST: Moving %d brain regions using /v1/region/relocate_members API" % brain_regions_to_move.size())
		
		var region_dict_to_send: Dictionary = {}
		for brain_region in brain_regions_to_move.keys():
			region_dict_to_send[(brain_region as BrainRegion).region_ID] = {"coordinate_2d": FEAGIUtils.vector2i_to_array(brain_regions_to_move[brain_region])}
		
		var region_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_relocate_members, region_dict_to_send)
		
		var region_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(region_request)
		await region_worker.worker_done
		var region_result: FeagiRequestOutput = region_worker.retrieve_output_and_close()
		
		if _return_if_HTTP_failed_and_automatically_handle(region_result):
			push_error("FEAGI Requests: Unable to move %d brain regions!" % brain_regions_to_move.size())
			return region_result
			
		print("FEAGI REQUEST: Successfully moved %d brain regions!" % brain_regions_to_move.size())
		
		# Update local cache for brain regions
		FeagiCore.feagi_local_cache.FEAGI_mass_update_2D_positions(brain_regions_to_move)
		final_result = region_result
	
	return final_result


#region Brain Regions
## Used by the user to create regions
func create_region(parent_region: BrainRegion, region_internals: Array[GenomeObject], region_name: StringName, coords_2D: Vector2i, coords_3D: Vector3i, region_id: StringName = &"", open_tab: bool = true) -> FeagiRequestOutput:
	# Clean region creation without fallbacks
	print("🏗️ Creating region '%s' at coordinates 2D=%s, 3D=%s" % [region_name, coords_2D, coords_3D])
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such parent ID %s to create subregion under!" % parent_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_PARENT_ID")
	if region_name == "":
		push_error("FEAGI Requests: Region name cannot be blank!")
		return FeagiRequestOutput.requirement_fail("BLANK_NAME")
	for internal in region_internals:
		if internal is BrainRegion:
			if (internal as BrainRegion).is_root_region():
				push_error("FEAGI Requests: Cannot add root region as a subregion!")
				return FeagiRequestOutput.requirement_fail("CHILD_ROOT")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"title": region_name,
		"parent_region_id": parent_region.region_ID,
		"coordinates_2d": FEAGIUtils.vector2i_to_array(coords_2D),
		"coordinates_3d": FEAGIUtils.vector3i_to_array(coords_3D),
		"areas": AbstractCorticalArea.cortical_area_array_to_ID_array(GenomeObject.filter_cortical_areas(region_internals)),
		"regions": BrainRegion.object_array_to_ID_array(GenomeObject.filter_brain_regions(region_internals)),
	}
	if region_id != &"":
		dict_to_send["region_id"] = region_id
	changes.begin("creation of circuit %s" % region_name) # from here on Ctrl+Z means this circuit and waits for it
	var members_before: Dictionary = _parents_of(region_internals)
	var ports_before: Dictionary = await _read_ports()
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_region_region, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create region of name %s!" % region_name)
		changes.end()
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("region_id") is String:
		changes.end()
		return _unusable_answer("The new circuit %s" % region_name)
	
	# Use coordinates from FEAGI response if available, otherwise use input coordinates
	var feagi_coords_2d = coords_2D
	var feagi_coords_3d = coords_3D
	
	if response.has("coordinate_2d") and response["coordinate_2d"] is Array:
		feagi_coords_2d = FEAGIUtils.array_to_vector2i(response["coordinate_2d"])
	if response.has("coordinate_3d") and response["coordinate_3d"] is Array:
		feagi_coords_3d = FEAGIUtils.array_to_vector3i(response["coordinate_3d"])
	
	# Add region to cache (but don't emit signal yet)
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_add_region(response["region_id"], parent_region, region_name, feagi_coords_2d, feagi_coords_3d, region_internals)

	# Load I/O mapping data from POST response BEFORE emitting region_added signal  
	if response.has("inputs") or response.has("outputs"):
		var inputs = response.get("inputs", [])
		var outputs = response.get("outputs", [])
		
		
		var seed: Dictionary = {}
		seed[response["region_id"]] = {
			"inputs": inputs,
			"outputs": outputs
		}
		FeagiCore.feagi_local_cache.brain_regions.FEAGI_load_all_partial_mapping_sets(seed)
		print("🔄 REGION CREATION: Loaded I/O mappings for new region %s - inputs: %s, outputs: %s" % [response["region_id"], inputs.size(), outputs.size()])
	
	var new_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[response["region_id"]]
	if new_region:
		# Refresh the region cache to establish any synthetic I/O mappings
		FeagiCore.feagi_local_cache._refresh_single_brain_region_cache(new_region)
		
		# NOW emit the region_added signal after all cache data is loaded
		print("🚀 REGION CREATION: All cache data loaded, emitting region_added signal for: %s" % new_region.friendly_name)
		FeagiCore.feagi_local_cache.brain_regions.emit_region_added_signal(new_region)
		
	# Ask UI to open or refresh BM for the new region so areas appear immediately
	# Avoid static typing to prevent parser issues in plugin context
	var wm = null
	var main_loop := Engine.get_main_loop()
	if main_loop != null and main_loop is SceneTree:
		var root: SceneTree = main_loop as SceneTree
		if root.root != null:
			var wm_node = root.root.get_node_or_null("BrainVisualizer/UIManager/FloatingWindowsLayer/WindowManager")
			if wm_node != null and wm_node.has_method("spawn_3d_brain_monitor_tab"):
				wm = wm_node
	if wm != null and open_tab:
		wm.spawn_3d_brain_monitor_tab(new_region)
	
	print("✅ Region '%s' created at %s" % [region_name, feagi_coords_3d])
	await CircuitBuilder.place_new_members(parent_region, [new_region])
	changes.report("", {"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": StringName(response["region_id"]), "before": null, "after": _circuit_definition(new_region)})
	_report_membership(members_before, new_region)
	await _report_port_changes(ports_before)
	changes.end()
	return FEAGI_response_data
	
## Used to edit the metadata of the region
func edit_region_object(brain_region: BrainRegion, parent_region: BrainRegion, region_name: StringName, region_description: StringName, coords_2D: Vector2i, coords_3D: Vector3i) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !brain_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such region ID %s to edit!" % brain_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	if !parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such parent region ID %s to place subregion under!" % parent_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_PARENT_ID")
	if !brain_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such region ID %s to edit!" % brain_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	if brain_region.is_root_region():
		push_error("FEAGI Requests: Unable to edit root region!")
		return FeagiRequestOutput.requirement_fail("CANNOT_EDIT_ROOT")
	if region_name == "":
		push_error("FEAGI Requests: Region name cannot be blank!")
		return FeagiRequestOutput.requirement_fail("BLANK_NAME")
	
	# Define Request - Using correct FEAGI API key names
	var dict_to_send: Dictionary = {
		"region_id": brain_region.region_ID,
		"title": region_name,
		"description": String(region_description),
		"coordinate_2d": FEAGIUtils.vector2i_to_array(coords_2D),  # coordinates_2d → coordinate_2d
		"coordinate_3d": FEAGIUtils.vector3i_to_array(coords_3D),  # coordinates_3d → coordinate_3d
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_region_region, dict_to_send)
	
	var before: Dictionary = {
		"title": String(brain_region.friendly_name),
		"description": String(brain_region.description),
		"coordinates_2d": FEAGIUtils.vector2i_to_array(brain_region.coordinates_2D),
		"coordinates_3d": FEAGIUtils.vector3i_to_array(brain_region.coordinates_3D),
	}
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create region of name %s!" % brain_region.friendly_name)
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_edit_region(brain_region, region_name, region_description, parent_region, coords_2D, coords_3D)
	changes.report_values(GenomeChangeLog.CIRCUIT, brain_region.region_ID, before["title"], before, {
		"title": String(region_name),
		"description": String(region_description),
		"coordinates_2d": dict_to_send["coordinate_2d"],
		"coordinates_3d": dict_to_send["coordinate_3d"],
	})
	return FEAGI_response_data

## PUT designated_inputs / designated_outputs for a brain region (matches FEAGI region IO policy).
func update_region_designated_io(parent_region: BrainRegion, cortical_id: StringName, new_preset: StringName) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")

	var inputs: Array[StringName] = []
	var outputs: Array[StringName] = []
	for x in parent_region.designated_inputs:
		inputs.append(x)
	for x in parent_region.designated_outputs:
		outputs.append(x)

	var id_cmp := String(cortical_id)
	var filtered_in: Array[StringName] = []
	for x in inputs:
		if String(x) != id_cmp:
			filtered_in.append(x)
	inputs = filtered_in
	var filtered_out: Array[StringName] = []
	for x in outputs:
		if String(x) != id_cmp:
			filtered_out.append(x)
	outputs = filtered_out

	var preset_str := String(new_preset)
	if preset_str == "Input":
		inputs.append(cortical_id)
	elif preset_str == "Output":
		outputs.append(cortical_id)
	elif preset_str == String(IO_PRESET_INPUT_AND_OUTPUT):
		inputs.append(cortical_id)
		outputs.append(cortical_id)

	return await set_region_designated_io(parent_region, inputs, outputs)


## Replaces both port lists of a circuit.
func set_region_designated_io(parent_region: BrainRegion, inputs: Array, outputs: Array) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var payload_in: Array = inputs.map(func(id: Variant) -> String: return String(id))
	var payload_out: Array = outputs.map(func(id: Variant) -> String: return String(id))
	var before: Dictionary = {
		"designated_inputs": Array(parent_region.designated_inputs, TYPE_NIL, "", null),
		"designated_outputs": Array(parent_region.designated_outputs, TYPE_NIL, "", null),
	}

	var dict_to_send: Dictionary = {
		"region_id": parent_region.region_ID,
		"designated_inputs": payload_in,
		"designated_outputs": payload_out,
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_region_region, dict_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		return FEAGI_response_data
	parent_region.FEAGI_set_designated_io(payload_in, payload_out)
	changes.report_values(GenomeChangeLog.CIRCUIT, parent_region.region_ID, String(parent_region.friendly_name), before,
		{"designated_inputs": payload_in, "designated_outputs": payload_out})
	var regions_out: FeagiRequestOutput = await get_regions_summary()
	if not regions_out.has_errored and regions_out.success:
		var summary_dict: Dictionary = regions_out.decode_response_as_dict()
		if FeagiCore.feagi_local_cache.brain_regions.summary_has_root_region(summary_dict):
			FeagiCore.feagi_local_cache.refresh_partial_mappings_from_regions_summary_dict(summary_dict)
	call_deferred("_refresh_region_visualization", parent_region.region_ID)
	return FEAGI_response_data

func move_objects_to_region(target_region: BrainRegion, objects_to_move: Array[GenomeObject]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		BV.NOTIF.add_notification("Cannot move objects: Not connected to FEAGI", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !target_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		var error_msg = "Cannot move objects: Target region '%s' does not exist!" % target_region.friendly_name
		BV.NOTIF.add_notification(error_msg, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	for object in objects_to_move:
		if object is BrainRegion:
			if (object as BrainRegion).is_root_region():
				var error_msg = "Unable to make Root Region a child of %s!" % target_region.friendly_name
				BV.NOTIF.add_notification(error_msg, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
				return FeagiRequestOutput.requirement_fail("CANNOT_MOVE_ROOT")
			if (object as BrainRegion).region_ID == target_region.region_ID:
				var error_msg = "Cannot make region %s child of itself!" % target_region.friendly_name
				BV.NOTIF.add_notification(error_msg, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
				return FeagiRequestOutput.requirement_fail("CANNOT_RECURSE_REGION")
	
	# Define Request - FEAGI requires both parent_region_id AND coordinate_2d
	var dict_to_send: Dictionary = {}
	for object in objects_to_move:
		dict_to_send[object.genome_ID] = {
			"parent_region_id": target_region.region_ID,
			"coordinate_2d": FEAGIUtils.vector2i_to_array(object.coordinates_2D)
		}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_region_relocateMembers, dict_to_send)
	
	changes.begin("move out of its circuit" if target_region.is_root_region() else "move into circuit %s" % target_region.friendly_name)
	var opened: Array[Dictionary] = []
	for port in ports_to_leave(objects_to_move, target_region):
		opened.append({"region": port["region"], "inputs": port["region"].designated_inputs.duplicate(), "outputs": port["region"].designated_outputs.duplicate()})
		var port_output: FeagiRequestOutput = await set_region_designated_io(port["region"], port["inputs"], port["outputs"])
		if not port_output.success:
			opened.pop_back()
			await _close_ports(opened)
			_say_not_moved(target_region, port_output)
			changes.end()
			return port_output
	var members_before: Dictionary = _parents_of(objects_to_move)
	var ports_before: Dictionary = await _read_ports()
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		await _close_ports(opened)
		_say_not_moved(target_region, FEAGI_response_data)
		changes.end()
		return FEAGI_response_data
	
	# Parse the response to get updated region data
	var response_dict = FEAGI_response_data.decode_response_as_dict()
	print("MOVE API RESPONSE: ", response_dict.keys())
	
	# Update local cache for moved objects
	ConnectionChain.hold()
	for object in objects_to_move:
		object.FEAGI_change_parent_brain_region(target_region)
	ConnectionChain.release()
	
	# CRITICAL: Force I/O refresh for destination region
	print("FORCING I/O REFRESH for region: ", target_region.region_ID)
	call_deferred("_force_io_refresh", target_region.region_ID)
	var left_behind: Dictionary = {} # where they came from has other inputs and outputs now too
	for region_id in members_before.values():
		left_behind[StringName(region_id)] = true
	left_behind.erase(target_region.region_ID)
	for object in objects_to_move:
		if object is BrainRegion: # its plate now stands in another view
			left_behind[(object as BrainRegion).region_ID] = true
	for region_id in left_behind:
		call_deferred("_force_io_refresh", region_id)
	
	if changes.active: # undo and redo have a message of their own
		var what: String = String(objects_to_move[0].friendly_name) if objects_to_move.size() == 1 else "%d items" % objects_to_move.size()
		BV.NOTIF.add_notification("Moved %s out of its circuit." % what if target_region.is_root_region() else "Moved %s into %s." % [what, target_region.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
	_report_membership(members_before, target_region)
	await _report_port_changes(ports_before)
	changes.end()
	return FEAGI_response_data

## Force I/O refresh for a region after moving objects
func _force_io_refresh(region_id: StringName) -> void:
	print("IO REFRESH: Starting for region ", region_id)
	
	# Get the region from cache
	if not region_id in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		print("IO REFRESH: Region not found in cache")
		return
	
	var region = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[region_id]
	
	# Step 1: Refresh cache data
	FeagiCore.feagi_local_cache._refresh_single_brain_region_cache(region)
	
	# Step 2: Manual I/O detection based on connections
	_detect_io_areas_by_connections(region)
	
	# Step 3: Trigger visualization refresh
	_refresh_region_visualization(region_id)

## Detect I/O areas by analyzing external connections
func _detect_io_areas_by_connections(region: BrainRegion) -> void:
	print("IO DETECTION: Analyzing connections for region ", region.friendly_name)
	
	var new_partial_mappings: Array[PartialMappingSet] = []
	
	# Check each area for external connections
	for area in region.contained_cortical_areas:
		var is_input = false
		var is_output = false
		
		# Check incoming connections (afferent_mappings keys are source areas)
		if area.afferent_mappings:
			for source_area in area.afferent_mappings:
				var source_id = source_area.cortical_ID
				if not region.is_cortical_area_in_region_recursive(source_area): # one in a circuit within it is not outside
					print("IO DETECTION: ", area.cortical_ID, " has external input from ", source_id)
					is_input = true
		
		# Check outgoing connections (efferent_mappings keys are destination areas)
		if area.efferent_mappings:
			for dest_area in area.efferent_mappings:
				var dest_id = dest_area.cortical_ID
				if not region.is_cortical_area_in_region_recursive(dest_area):
					print("IO DETECTION: ", area.cortical_ID, " has external output to ", dest_id)
					is_output = true
		
		# Create partial mappings for I/O areas
		if is_input:
			var input_mapping = PartialMappingSet.new(true, [], area, region, "external_input")
			new_partial_mappings.append(input_mapping)
			print("IO DETECTION: Added INPUT mapping for ", area.cortical_ID)
		
		if is_output:
			var output_mapping = PartialMappingSet.new(false, [], area, region, "external_output")
			new_partial_mappings.append(output_mapping)
			print("IO DETECTION: Added OUTPUT mapping for ", area.cortical_ID)
	
	# What was found this way before may no longer be true, and what moved out takes its entries along.
	var kept: Array[PartialMappingSet] = region._partial_mappings.filter(func(entry: PartialMappingSet) -> bool:
		return entry.custom_label not in [&"external_input", &"external_output"] and region.is_cortical_area_in_region_recursive(entry.internal_target_cortical_area))
	for entry in region._partial_mappings:
		if entry not in kept:
			entry.let_go_of_chain()
	region._partial_mappings = kept
	# Add new mappings to existing ones
	region.partial_mappings.append_array(new_partial_mappings)
	print("IO DETECTION: Region now has ", region.partial_mappings.size(), " total partial mappings")

## Refresh region visualization
func _refresh_region_visualization(region_id: StringName) -> void:
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		return
	
	var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
	
	for scene in brain_monitor_scenes:
		if scene is UI_BrainMonitor_3DScene:
			var monitor_scene = scene as UI_BrainMonitor_3DScene
			for existing_id in monitor_scene._brain_region_visualizations_by_ID.keys(): # every open view that shows it
				var plate: Variant = monitor_scene._brain_region_visualizations_by_ID[existing_id]
				if str(existing_id) == str(region_id) and is_instance_valid(plate):
					plate._refresh_frame_contents()


func delete_regions_and_raise_internals(deleting_region: BrainRegion) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !deleting_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such region ID %s to edit!" % deleting_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	if deleting_region.is_root_region():
		push_error("FEAGI Requests: Unable to delete Root Region!")
		return FeagiRequestOutput.requirement_fail("CANNOT_DELETE_ROOT")

	# Define Request
	var dict_to_send: Dictionary = {
		"id": deleting_region.region_ID
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_region_region, dict_to_send)
	
	
	var members: Array[GenomeObject] = []
	members.append_array(deleting_region.contained_cortical_areas)
	members.append_array(deleting_region.contained_regions)
	var members_before: Dictionary = _parents_of(members)
	var definition: Dictionary = _circuit_definition(deleting_region)
	var parent_region: BrainRegion = deleting_region.current_parent_region
	changes.begin("deletion of circuit %s" % definition["title"])
	var ports_before: Dictionary = await _read_ports()
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete region of name %s!" % deleting_region.friendly_name)
		changes.end()
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_remove_region_and_raise_internals(deleting_region)
	_report_membership(members_before, parent_region)
	changes.report("", {"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": StringName(dict_to_send["id"]), "before": definition, "after": null})
	await _report_port_changes(ports_before)
	await _move_clear(GenomeObject.filter_cortical_areas(members), parent_region)
	changes.end()
	return FEAGI_response_data


## Areas that came out of a deleted circuit keep their places, unless they would stand in other areas of [param parent].
## Then they go to the right of those, all together. Undo and redo bring back the places from before by themselves.
func _move_clear(areas: Array[AbstractCorticalArea], parent: BrainRegion) -> void:
	if not changes.active or areas.is_empty() or parent == null:
		return
	var others: Array = parent.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return area not in areas)
	var steps := places_clear_of(areas.map(_box_of), others.map(_box_of))
	if steps == 0:
		return
	if BV != null and BV.UI != null:
		BV.UI.area_news_paused = true # one message, about the circuit, is enough
	for area in areas:
		await update_cortical_area(area.cortical_ID, {"coordinates_3d": FEAGIUtils.vector3i_to_array(area.coordinates_3D + Vector3i(steps, 0, 0))})
	if BV != null and BV.UI != null:
		BV.UI.area_news_paused = false
		BV.UI.show_new_areas(AbstractCorticalArea.cortical_area_array_to_ID_array(areas))


## FEAGI puts the replay twin beside its source, also when the twin of another memory stands there.
func _move_twin_clear(known_areas: Array) -> void:
	for id: StringName in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		if id in known_areas:
			continue
		var twin: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id]
		var others: Array = twin.current_parent_region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return area != twin) if twin.current_parent_region != null else []
		var steps := places_clear_of([_box_of(twin)], others.map(_box_of))
		if steps > 0:
			changes.pause() # part of connecting
			await update_cortical_area(id, {"coordinates_3d": FEAGIUtils.vector3i_to_array(twin.coordinates_3D + Vector3i(steps, 0, 0))})
			changes.resume()
		return


static func _box_of(area: AbstractCorticalArea) -> AABB:
	return AABB(Vector3(area.coordinates_3D), Vector3(area.dimensions_3D))


## How far to the right [param boxes] have to go together so that none stands in [param others]. 0 when none does now.
static func places_clear_of(boxes: Array, others: Array) -> int:
	if not boxes.any(func(box: AABB) -> bool: return others.any(func(other: AABB) -> bool: return box.intersects(other))):
		return 0
	var left: float = boxes.map(func(box: AABB) -> float: return box.position.x).min()
	var right: float = others.map(func(box: AABB) -> float: return box.end.x).max()
	return int(right - left) + 5


## DELETE /v1/region/region_and_members: deletes the region, all descendant regions and every cortical area inside them.
func delete_region_and_internals(deleting_region: BrainRegion) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !deleting_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		push_error("FEAGI Requests: No such region ID %s to edit!" % deleting_region.region_ID)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	if deleting_region.is_root_region():
		push_error("FEAGI Requests: Unable to delete Root Region!")
		return FeagiRequestOutput.requirement_fail("CANNOT_DELETE_ROOT")

	# Define Request
	var dict_to_send: Dictionary = {
		"id": deleting_region.region_ID
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_region_regionAndMembers, dict_to_send)

	# FEAGI goes through a list of the members. A memory or a source of one takes its replay twin along, and then FEAGI stops
	# because it does not find the twin, with half of the circuit gone. The next time the twin is not on the list.
	var regions_deepest_first: Array[BrainRegion] = []
	_collect_regions_deepest_first(deleting_region, regions_deepest_first)
	var tries := 0
	for region in regions_deepest_first:
		tries += region.contained_cortical_areas.size()
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	var stopped_at := ""
	while FEAGI_response_data.has_errored and not FEAGI_response_data.has_timed_out and tries > 0:
		var answer := FEAGI_response_data.decode_response_as_string()
		if answer == stopped_at:
			break # it is about something else
		stopped_at = answer
		tries -= 1
		FEAGI_response_data = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete region and internals of name %s!" % deleting_region.friendly_name)
		return FEAGI_response_data

	# Mirror the delete locally, deepest first: areas of a region (with their mappings), then the emptied region.
	var gone: Array[AbstractCorticalArea] = []
	for region in regions_deepest_first:
		gone.append_array(region.contained_cortical_areas)
	FeagiCore.feagi_local_cache.expect_gone(gone) # with the replay twins these areas had outside the circuit
	for region in regions_deepest_first:
		for area in region.contained_cortical_areas.duplicate():
			FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(area)
		FeagiCore.feagi_local_cache.brain_regions.FEAGI_remove_emptied_region(region)
	await _synchronize_cache_after_cortical_delete()
	return FEAGI_response_data

## Post-order walk: descendants are appended before their parent.
func _collect_regions_deepest_first(region: BrainRegion, out: Array[BrainRegion]) -> void:
	for child in region.contained_regions.duplicate():
		_collect_regions_deepest_first(child, out)
	out.append(region)

	
	
	
#endregion


#region Cortical Areas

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
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(req)
	await worker.worker_done
	return worker.retrieve_output_and_close()

## GET /v1/cortical_area/memory — memory area runtime stats and paginated memory neuron ids.
func get_memory_cortical_area(cortical_id: String, page: int = 0, page_size: int = 50) -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var cid_enc: String = String(cortical_id).uri_encode()
	var q: String = "cortical_id=%s&page=%d&page_size=%d" % [cid_enc, page, page_size]
	var full_path: StringName = StringName(str(FeagiCore.network.http_API.address_list.GET_corticalArea_memory) + "?" + q)
	var req: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_path)
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(req)
	await worker.worker_done
	return worker.retrieve_output_and_close()

## GET /v1/connectome/memory_neuron — plasticity + synapse detail for one memory neuron id.
func get_memory_neuron(neuron_id: int) -> FeagiRequestOutput:
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var q: String = "neuron_id=%d" % neuron_id
	var full_path: StringName = StringName(str(FeagiCore.network.http_API.address_list.GET_connectome_memoryNeuron) + "?" + q)
	var req: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(full_path)
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(req)
	await worker.worker_done
	return worker.retrieve_output_and_close()

## Flattens cortical-area API JSON: copies nested "properties" first, then overwrites with every
## top-level field (except the properties bag). Rust CorticalAreaInfo fields must win over stale
## duplicates still stored under properties (e.g. 1x1x1 per-device).
func _flatten_cortical_area_response_dict(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if raw.has("properties") and raw["properties"] is Dictionary:
		var nested: Dictionary = raw["properties"]
		for key in nested.keys():
			out[key] = nested[key]
	for key in raw.keys():
		if key == "properties":
			continue
		out[key] = raw[key]
	return out


## Requests an update of a cortical area's properties a single time
func get_cortical_area(checking_cortical_ID: StringName, is_news: bool = true) -> FeagiRequestOutput:
	# Fetching cortical area details
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Note: Removed the cache existence check to allow fetching missing cortical areas
	
	# Define Request
	var dict_to_send: Dictionary = {"cortical_id": checking_cortical_ID}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_corticalAreaProperties, dict_to_send)
	var asked_at: int = Time.get_ticks_usec()
	print("FEAGI REQUEST: Making POST request to %s for cortical area %s" % [FeagiCore.network.http_API.address_list.POST_corticalArea_corticalAreaProperties, checking_cortical_ID])
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		push_error("FEAGI Requests: Unable to grab cortical area details of %s! Error: %s - %s" % [checking_cortical_ID, error_details[0], error_details[1]])
		return FEAGI_response_data
	
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var response_cortical_id: StringName = checking_cortical_ID
	if response.has("cortical_id") and response["cortical_id"] != null:
		response_cortical_id = response["cortical_id"]
	
	# Log visualization_voxel_granularity if present (suppressed)
	
	# Flatten nested properties so top-level CorticalAreaInfo fields override stale duplicates in properties.
	var properties_dict: Dictionary = _flatten_cortical_area_response_dict(response)
	if "coding_options" in properties_dict:
		var coding_options = properties_dict["coding_options"]
		if coding_options is Dictionary:
			pass
		else:
			pass
	else:
		pass
	properties_dict["cortical_id"] = response_cortical_id  # Add the authoritative ID to the properties dict
	if response_cortical_id != checking_cortical_ID and checking_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		FeagiCore.feagi_local_cache.FEAGI_remap_cortical_id(checking_cortical_ID, response_cortical_id)
	
	# Check if cortical area exists in cache - if not, create it; if yes, update it
	if response_cortical_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		# Prevent incorrect reassignment to root if backend omits true parent region
		# If server reports parent_region_id as root but cache shows a non-root parent, trust cache
		var existing_area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[response_cortical_id]
		if properties_dict.has("parent_region_id"):
			var reported_parent: StringName = properties_dict["parent_region_id"]
			var current_parent: StringName = existing_area.current_parent_region.region_ID if existing_area != null and existing_area.current_parent_region != null else BrainRegion.ROOT_REGION_ID
			if reported_parent == BrainRegion.ROOT_REGION_ID and current_parent != BrainRegion.ROOT_REGION_ID:
				properties_dict["parent_region_id"] = current_parent
		var areas_cache: CorticalAreasCache = FeagiCore.feagi_local_cache.cortical_areas
		var were_suppressed: bool = areas_cache.suppress_update_notifications
		areas_cache.suppress_update_notifications = were_suppressed or not is_news
		areas_cache.FEAGI_update_cortical_area_from_dict(properties_dict, asked_at)
		areas_cache.suppress_update_notifications = were_suppressed
	else:
		# Need to create the cortical area - find the parent region first.
		# Missing parents join root only for core, IPU, and OPU.
		var incoming_parent: Variant = properties_dict.get("parent_region_id", null)
		var parent_region_id: StringName = &""
		if incoming_parent != null:
			parent_region_id = StringName(str(incoming_parent))
		
		if parent_region_id != &"" and parent_region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
			await FeagiCore.feagi_local_cache.refresh_brain_regions_from_feagi()
			if response_cortical_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				FeagiCore.feagi_local_cache.cortical_areas.FEAGI_update_cortical_area_from_dict(properties_dict)
				return FEAGI_response_data
		if parent_region_id == &"" or parent_region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
			if AbstractCorticalArea.summary_may_join_root(properties_dict):
				var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
				if root_region == null:
					push_error("FEAGI REQUEST: Root region unavailable for cortical area '%s'" % checking_cortical_ID)
					return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
				parent_region_id = root_region.region_ID
			else:
				push_error("FEAGI REQUEST: Cortical area '%s' has no parent region and cannot join root" % checking_cortical_ID)
				return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
		
		# Check if parent region exists in cache
		if not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.has(parent_region_id):
			push_error("FEAGI REQUEST: Parent region '%s' not found in cache, cannot create cortical area '%s'" % [parent_region_id, checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
		
		var parent_region_data = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[parent_region_id]
		if parent_region_data == null:
			push_error("FEAGI REQUEST: Parent region '%s' is null in cache, cannot create cortical area '%s'" % [parent_region_id, checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("PARENT_REGION_NULL")
		
		if not parent_region_data is BrainRegion:
			push_error("FEAGI REQUEST: Parent region '%s' is not a BrainRegion object (type: %s), cannot create cortical area '%s'" % [parent_region_id, type_string(typeof(parent_region_data)), checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("INVALID_PARENT_REGION")
		
		var parent_region: BrainRegion = parent_region_data as BrainRegion
		FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_cortical_area_from_dict(properties_dict, parent_region, response_cortical_id)
	return FEAGI_response_data

### Requests information on multiple cortical areas
## With [param update_cache] off, only returns the answer: updating the cache redraws the areas and tells the user.
## [param is_news]: false when BV only reads them again, so that nobody is told they changed.
func get_cortical_areas(checking_areas: Array[AbstractCorticalArea], update_cache: bool = true, is_news: bool = true) -> FeagiRequestOutput:
	# Basic FeagiCore checks first
	if !FeagiCore:
		push_error("FEAGI Requests: FeagiCore is null!")
		return FeagiRequestOutput.requirement_fail("FEAGICORE_NULL")
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Additional network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	# Define Request
	var asked_at: int = Time.get_ticks_usec()
	var IDs: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(checking_areas)
	var dict_to_send: Dictionary = {"cortical_id_list": IDs}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_multi_corticalAreaProperties, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab cortical area details of %d cortical areas!" % len(checking_areas))
		return FEAGI_response_data
	if not update_cache:
		return FEAGI_response_data
	
	# Response is a dictionary with cortical_id as keys: {"cortical_id": {...properties...}}
	var responses_dict: Dictionary = FEAGI_response_data.decode_response_as_dict()
	# print("FEAGI REQUEST: Successfully retrieved details of %d cortical areas!" % len(responses_dict.keys()))
	
	var areas_cache: CorticalAreasCache = FeagiCore.feagi_local_cache.cortical_areas
	var were_suppressed: bool = areas_cache.suppress_update_notifications
	areas_cache.suppress_update_notifications = were_suppressed or not is_news
	for cortical_id in responses_dict.keys():
		var area_data_raw: Dictionary = responses_dict[cortical_id]
		# Log visualization_voxel_granularity if present (suppressed)
		
		var area_data: Dictionary = _flatten_cortical_area_response_dict(area_data_raw)
		# Ensure cortical_id is in the dict (some responses omit it).
		# IMPORTANT: Cast to StringName so cache lookups using StringName keys work reliably.
		if not "cortical_id" in area_data:
			area_data["cortical_id"] = StringName(cortical_id)
		if "coding_options" in area_data:
			var coding_options = area_data["coding_options"]
			if coding_options is Dictionary:
				pass
			else:
				pass
		else:
			pass
		# print("🔵 FEAGI REQUEST: [MULTI] Updating cache for %s with visualization_voxel_granularity: %s" % [cortical_id, area_data.get("visualization_voxel_granularity", "NOT PRESENT")])
		areas_cache.FEAGI_update_cortical_area_from_dict(area_data, asked_at)
	areas_cache.suppress_update_notifications = were_suppressed
	
	return FEAGI_response_data
	

## Adds a custom cortical area
func add_custom_cortical_area(cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, parent_region: BrainRegion, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i = Vector2(0,0)) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if String(cortical_name).strip_edges().is_empty():
		return FeagiRequestOutput.requirement_fail("NAME_EMPTY")
	if cortical_name in FeagiCore.feagi_local_cache.cortical_areas.get_all_cortical_area_names():
		push_error("FEAGI Requests: Cannot create custom cortical area of name %s when a cortical area of this name already exists!" % cortical_name)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	if !(parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys()):
		push_error("FEAGI Requests: Cannot create custom cortical area of name %s inside non-existant region %s!" % [cortical_name, parent_region.region_ID])
		return FeagiRequestOutput.requirement_fail("REGION_NOT_EXISTS")
	
	if not has_room(dimensions.x * dimensions.y * dimensions.z):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	print("FEAGI REQUEST: Request creating custom cortical area by name %s" % cortical_name)
	
	# Define Request
	var dict_to_send: Dictionary = 	{
		"cortical_name": cortical_name,
		"coordinates_3d": FEAGIUtils.vector3i_to_array(coordinates_3D),
		"cortical_dimensions": FEAGIUtils.vector3i_to_array(dimensions),
		"cortical_group": AbstractCorticalArea.cortical_type_to_str(AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM),  # API field name (category: IPU/OPU/CORE/etc)
		"brain_region_id": parent_region.region_ID,
		"cortical_sub_group": "",
		"coordinates_2d": [null, null]
	}
	
	# NEW: Add cortical_type_info for CUSTOM areas
	var feagi_custom_type: FeagiCorticalType = FeagiCorticalTypeFactory.create_custom()
	dict_to_send["cortical_type_info"] = feagi_custom_type.to_api_dict()
	
	if is_coordinate_2D_defined:
		dict_to_send["coordinates_2d"] = FEAGIUtils.vector2i_to_array(coordinates_2D)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_customCorticalArea, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create custom cortical area by the name of %s!" % cortical_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("cortical_id") is String:
		return _unusable_answer("The new area %s" % cortical_name)
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_custom_cortical_area( response["cortical_id"], cortical_name, coordinates_3D, dimensions, is_coordinate_2D_defined, coordinates_2D, parent_region)
	print("FEAGI REQUEST: Successfully created custom cortical area by name %s with ID %s" % [cortical_name, response["cortical_id"]])
	
	# Automatically fetch detailed properties for the newly created cortical area
	await get_cortical_area(response["cortical_id"])
	await _settle_new_area(StringName(response["cortical_id"]), coordinates_3D)
	# Ensure the created area appears in the correct region's 3D view immediately
	if parent_region != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(parent_region)
		if bm != null:
			# Force-add if not present due to filter timing
			var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)
			if new_area_obj != null:
				_call_add_cortical_area(bm, new_area_obj)
	print("FEAGI REQUEST: Fetched detailed properties for newly created cortical area %s" % response["cortical_id"])
	await CircuitBuilder.place_new_members(parent_region, [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)])
	
	_report_areas_created(cortical_name, [response["cortical_id"]])
	return FEAGI_response_data


## FEAGI moves a new area aside when one of any circuit has the same coordinates, and it leaves PSP Max out of the genome, so
## that 0 comes back as 35 when the file is opened. Both are set right here, as part of the creation.
func _settle_new_area(id: StringName, wanted: Vector3i) -> void:
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id, null)
	if area == null:
		return
	var fields := {"cortical_id": id}
	fields["neuron_post_synaptic_potential_max"] = area.post_synaptic_potential_paramamters.neuron_post_synaptic_potential_max
	var in_the_way: bool = area.current_parent_region != null and area.current_parent_region.contained_cortical_areas.any(
		func(other: AbstractCorticalArea) -> bool: return other != area and other.coordinates_3D == wanted)
	if area.coordinates_3D != wanted and not in_the_way:
		fields["coordinates_3d"] = FEAGIUtils.vector3i_to_array(wanted)
	if fields.size() == 1:
		return
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(APIRequestWorkerDefinition.define_single_PUT_call(
		FeagiCore.network.http_API.address_list.PUT_genome_corticalArea, fields))
	await worker.worker_done
	if worker.retrieve_output_and_close().has_errored:
		push_warning("FEAGI Requests: could not settle the new area %s" % id)
	await get_cortical_area(id)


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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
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
		await get_cortical_area(created_id)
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
			var cb: CircuitBuilder = BV.UI.get_circuit_builder_for_region(host_region)
			if cb != null and cb.has_method("focus_on_classifier"):
				cb.focus_on_classifier(created_classifier)
	print("FEAGI REQUEST: Successfully created classifier %s" % classifier_name)
	changes.report("creation of classifier %s" % classifier_name, {"kind": GenomeChangeLog.CLASSIFIER_CREATED, "id": created_id, "before": null,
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
	changes.begin("copy of classifier %s" % original.friendly_name)
	var made: FeagiRequestOutput = await add_classifier_assembly(new_name, place, parent)
	var copy: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(StringName(str(made.decode_response_as_dict().get("classifier_id", "")))) if made.success else null
	if copy == null:
		changes.end()
		return made
	var refused := 0
	for ids: Array in [[original.sample_memory_id, copy.sample_memory_id], [original.class_memory_id, copy.class_memory_id]]:
		var read: FeagiRequestOutput = await get_cortical_area(ids[0], false)
		var read_new: FeagiRequestOutput = await get_cortical_area(ids[1], false)
		var settings: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read.decode_response_as_dict())) if read.success else {}
		var settings_new: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read_new.decode_response_as_dict())) if read_new.success else {}
		for key: String in settings.keys():
			if key.begins_with("memory_twin") or key == "upstream_cortical_areas" or not settings_new.has(key) or GenomeChangeLog.same_value(settings[key], settings_new[key]):
				settings.erase(key)
		if not settings.is_empty() and not (await update_cortical_area(ids[1], settings)).success:
			refused += 1
	var inputs: Array = original.sample_area_ids().map(func(id: StringName) -> Array: return [id, GenomeClassifier.SAMPLE_INPUT_MORPHOLOGY])
	for binding in original.class_bindings():
		inputs.append([binding.get("class_area_id", &""), GenomeClassifier.CLASS_INPUT_MORPHOLOGY])
	for input: Array in inputs:
		var source: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(input[0]))
		if source == null or wiring == "none" or (wiring == "system" and not CircuitCopy.is_system(source)):
			continue
		if not (await map_classifier_input(copy, source, input[1])).success:
			refused += 1
	if original.reward_training:
		var reward: FeagiRequestOutput = await edit_classifier_reward(copy, true, original.answer_feedback_area_id, original.answer_latency_bursts, original.learn_area_id, original.confidence_area_id, [] as Array[String])
		refused += 0 if reward.success else 1
	changes.end()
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
	var bm: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(parent_region)
	if bm == null:
		return
	if bm.has_method("strip_classifier_internal_memory_visuals"):
		bm.strip_classifier_internal_memory_visuals()
	if stamp != null:
		_call_add_cortical_area(bm, stamp)
		if bm.has_method("focus_on_cortical_area"):
			bm.focus_on_cortical_area(stamp)
	for twin in classifier.get_visible_output_areas():
		if twin != null:
			_call_add_cortical_area(bm, twin)


func _refresh_classifier_circuit_builder_visuals(classifier: GenomeClassifier, parent_region: BrainRegion) -> void:
	if classifier == null or parent_region == null or BV == null or BV.UI == null:
		return
	var cb: CircuitBuilder = BV.UI.get_circuit_builder_for_region(parent_region)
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete classifier %s!" % deleting_classifier.friendly_name)
		return FEAGI_response_data
	var gone: Array[AbstractCorticalArea] = []
	gone.assign(deleting_classifier.owned_area_ids().map(func(id: StringName) -> AbstractCorticalArea: return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id)).filter(func(area: AbstractCorticalArea) -> bool: return area != null))
	FeagiCore.feagi_local_cache.expect_gone(gone)
	await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
	await _synchronize_cache_after_cortical_delete()
	var regions_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_brain_regions_from_feagi()
	if regions_refresh == null or regions_refresh.has_errored or not regions_refresh.success:
		push_warning("FEAGI REQUEST: Classifier deleted, but BV could not synchronize region membership.")
	print("FEAGI REQUEST: Successfully deleted classifier %s" % deleting_classifier.classifier_id)
	changes.report_permanent("deletion of classifier %s" % deleting_classifier.friendly_name)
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to edit classifier %s!" % editing_classifier.friendly_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	editing_classifier.apply_feagi_dict(response)
	changes.report_values(GenomeChangeLog.CLASSIFIER, editing_classifier.classifier_id, String(before["name"]), before, dict_to_send)
	if refresh_cache:
		await refresh_after_classifier_edit(editing_classifier)
	print("FEAGI REQUEST: Successfully edited classifier %s" % editing_classifier.classifier_id)
	return FEAGI_response_data


## Changes the circuit around the classifier and leaves the classifier alone, so that it keeps what it has learned.
func _edit_classifier_circuit(classifier: GenomeClassifier, new_name: String, place: Vector3i, parent_id: StringName) -> FeagiRequestOutput:
	var circuit: BrainRegion = classifier.own_circuit()
	var output := FeagiRequestOutput.generic_success()
	changes.begin("change of classifier %s" % classifier.friendly_name)
	if new_name != String(circuit.friendly_name) or place != circuit.coordinates_3D:
		output = await edit_region_object(circuit, circuit.current_parent_region, new_name, circuit.description, circuit.coordinates_2D, place)
	var parent: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(parent_id)
	if output.success and parent != null and parent != circuit and parent != circuit.current_parent_region:
		output = await move_objects_to_region(parent, [circuit] as Array[GenomeObject])
	changes.end()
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
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await worker.worker_done
	var output: FeagiRequestOutput = worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to prepare answer modulators for classifier %s!" % classifier.friendly_name)
		return output
	var created: Dictionary = output.decode_response_as_dict()
	var correct_area_id: StringName = StringName(str(created.get("correct_area_id", "")))
	if correct_area_id != &"" and correct_area_id != classifier.correct_area_id:
		# Classifier first, so the new area is recognized as its output when it lands in the cache.
		await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
		await get_cortical_area(correct_area_id)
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update classifier reward settings for %s!" % editing_classifier.friendly_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	editing_classifier.apply_feagi_dict(response)
	changes.report_values(GenomeChangeLog.CLASSIFIER, editing_classifier.classifier_id, String(before["name"]), before, dict_to_send)
	if refresh_cache:
		await refresh_after_classifier_edit(editing_classifier)
	print("FEAGI REQUEST: Updated reward settings for classifier %s" % editing_classifier.classifier_id)
	return FEAGI_response_data


## Maps [param source_area] onto the classifier with classifier_sample or classifier_class.
## A class mapping creates the matching class output on the server.
func map_classifier_input(classifier: GenomeClassifier, source_area: AbstractCorticalArea, morphology_name: StringName) -> FeagiRequestOutput:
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
		await get_cortical_area(destination_id)
		destination_area = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(destination_id, null)
	if destination_area == null:
		push_error("FEAGI Requests: Classifier memory %s is not in cache!" % destination_id)
		return FeagiRequestOutput.requirement_fail("DESTINATION_NOT_FOUND")
	var morphology: BaseMorphology = GenomeClassifier.input_rule_morphology(morphology_name)
	var mapped: FeagiRequestOutput = await append_default_mapping_between_corticals(source_area, destination_area, morphology)
	if mapped == null or not mapped.success:
		return mapped
	await _refresh_after_classifier_field_change(classifier)
	await _store_class_outputs(destination_area)
	print("FEAGI REQUEST: Mapped %s onto classifier %s with %s" % [source_area.cortical_ID, classifier.classifier_id, morphology_name])
	return mapped


## FEAGI makes a class output inside the circuit of its classifier, but writes that into the genome only when the area is
## moved there. Without it the area stands outside of the classifier once the genome is opened again.
func _store_class_outputs(class_memory: AbstractCorticalArea) -> void:
	var classifier := GenomeClassifier.classifier_for_mapping_destination(class_memory, FeagiCore.feagi_local_cache.classifiers)
	if classifier == null or classifier.own_circuit() == null or class_memory.cortical_ID != classifier.class_memory_id:
		return
	var body: Dictionary = {}
	for area in classifier.get_visible_output_areas():
		if classifier.is_class_output_id(area.cortical_ID) and area.current_parent_region == classifier.own_circuit():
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


func add_custom_memory_cortical_area(cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, parent_region: BrainRegion, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i = Vector2(0,0)) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if String(cortical_name).strip_edges().is_empty():
		return FeagiRequestOutput.requirement_fail("NAME_EMPTY")
	if cortical_name in FeagiCore.feagi_local_cache.cortical_areas.get_all_cortical_area_names():
		push_error("FEAGI Requests: Cannot create custom cortical area of name %s when a cortical area of this name already exists!" % cortical_name)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	if !(parent_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys()):
		push_error("FEAGI Requests: Cannot create memory cortical area of name %s inside non-existant region %s!" % [cortical_name, parent_region.region_ID])
		return FeagiRequestOutput.requirement_fail("REGION_NOT_EXISTS")
	
	print("FEAGI REQUEST: Request creating custom memory cortical area by name %s" % cortical_name)
	# Define Request
	var dict_to_send: Dictionary = 	{
		"cortical_name": cortical_name,
		"coordinates_3d": FEAGIUtils.vector3i_to_array(coordinates_3D),
		"cortical_dimensions": FEAGIUtils.vector3i_to_array(dimensions),
		"cortical_group": AbstractCorticalArea.cortical_type_to_str(AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM),  # API field name (category: IPU/OPU/CORE/etc)
		"cortical_sub_group": "",
		"coordinates_2d": [null, null],
		"sub_group_id": "MEMORY",
		"brain_region_id": parent_region.region_ID,
	}
	if is_coordinate_2D_defined:
		dict_to_send["coordinates_2d"] = FEAGIUtils.vector2i_to_array(coordinates_2D)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_customCorticalArea, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create memory cortical area by the name of %s!" % cortical_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("cortical_id") is String:
		return _unusable_answer("The new area %s" % cortical_name)
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_memory_cortical_area( response["cortical_id"], cortical_name, coordinates_3D, dimensions, is_coordinate_2D_defined, coordinates_2D, parent_region)
	print("FEAGI REQUEST: Successfully created custom memory cortical area by name %s with ID %s" % [cortical_name, response["cortical_id"]])
	
	# Automatically fetch detailed properties for the newly created cortical area
	await get_cortical_area(response["cortical_id"])
	await _settle_new_area(StringName(response["cortical_id"]), coordinates_3D)
	# Ensure the created area appears in the correct region's 3D view immediately
	if parent_region != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(parent_region)
		if bm != null:
			var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)
			if new_area_obj != null:
				_call_add_cortical_area(bm, new_area_obj)
	print("FEAGI REQUEST: Fetched detailed properties for newly created memory cortical area %s" % response["cortical_id"])
	await CircuitBuilder.place_new_members(parent_region, [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)])
	
	_report_areas_created(cortical_name, [response["cortical_id"]])
	return FEAGI_response_data


## Adds a IPU / OPU cortical area (may create multiple cortical areas for multi-subunit templates).
## NOTE: IPUs/OPUs can ONLY be in the root region!
##
## BREAKING CHANGE (unreleased FEAGI API):
## `data_type_config` is now per-subunit: `data_type_configs_by_subunit` (Dictionary: subunit_idx -> config_value).
func add_IOPU_cortical_area(IOPU_template: CorticalTemplate, device_count: int, coordinates_3D: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i = Vector2(0,0), unit_id: int = 0, neurons_per_voxel: int = 1, data_type_configs_by_subunit: Dictionary = {}, per_device_dimensions_by_subunit: Dictionary = {}) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Additional network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	if IOPU_template.ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: I/OPU area of ID %s already exists!!" % IOPU_template.ID)
		return FeagiRequestOutput.requirement_fail("ID_EXISTS")
	if device_count < 1:
		push_error("FEAGI Requests: Channel count is too low!")
		return FeagiRequestOutput.requirement_fail("CHANNEL_TOO_LOW")
	if !(IOPU_template.cortical_type  in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]):
		push_error("FEAGI Requests: Unable to create non-IPU/OPU area using the request IPU/OPU call!, Skipping!")
		return FeagiRequestOutput.requirement_fail("NON_IOPU")
	
	print("FEAGI REQUEST: Request creating IOPU cortical area by name %s with unit_id %d, neurons_per_voxel %d, data_type_configs_by_subunit=%s, per_device_dimensions_by_subunit=%s" % [IOPU_template.cortical_name, unit_id, neurons_per_voxel, str(data_type_configs_by_subunit), str(per_device_dimensions_by_subunit)])
	# Define Request
	var dict_to_send: Dictionary = {
		"cortical_id": IOPU_template.ID,
		"coordinates_3d": FEAGIUtils.vector3i_to_array(coordinates_3D),
		"cortical_type": AbstractCorticalArea.cortical_type_to_str(IOPU_template.cortical_type),
		"device_count": device_count,
		"unit_id": unit_id,
		"neurons_per_voxel": neurons_per_voxel,
		"data_type_configs_by_subunit": data_type_configs_by_subunit,
		"coordinates_2d": [null, null]
	}
	if not per_device_dimensions_by_subunit.is_empty():
		dict_to_send["per_device_dimensions_by_subunit"] = per_device_dimensions_by_subunit
	
	# NEW: Add cortical_type_info if available
	if IOPU_template.feagi_cortical_type != null:
		dict_to_send["cortical_type_info"] = IOPU_template.feagi_cortical_type.to_api_dict()
	
	if is_coordinate_2D_defined:
		dict_to_send["coordinates_2d"] = FEAGIUtils.vector2i_to_array(coordinates_2D)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.PUT_genome_corticalArea, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create IPU/OPU cortical area!")
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	
	# For multi-unit cortical types (e.g., Segmented Vision with 9 units), 
	# multiple cortical areas are created and returned in the response
	var unit_count: int = int(response.get("unit_count", 1))
	
	print("FEAGI REQUEST: Successfully created %d cortical area(s) for %s (first ID: %s)" % [unit_count, IOPU_template.cortical_name, response.get("cortical_id", "")])
	
	# Add all created areas directly to cache using the full details returned in response
	var created_cortical_ids: Array[StringName] = []
	if "areas" in response and response["areas"] is Array:
		var areas: Array = response["areas"]
		print("FEAGI REQUEST: Adding %d cortical areas directly to cache from response" % areas.size())
		
		for area_dict in areas:
			if area_dict is Dictionary:
				var cortical_id: StringName = area_dict.get("cortical_id", "")
				if cortical_id == "":
					push_error("FEAGI REQUEST: Area in response missing cortical_id")
					continue
				
				print("FEAGI REQUEST: Adding cortical area %s to cache" % cortical_id)
				# Add to cache using FEAGI_add_cortical_area_from_dict which handles all types.
				# Root is only the default parent for core, IPU, and OPU.
				var reported_parent: Variant = area_dict.get("parent_region_id", null)
				var parent_region_id: StringName = &""
				if reported_parent != null:
					parent_region_id = StringName(str(reported_parent))
				var parent_region: BrainRegion = null
				if parent_region_id != &"":
					parent_region = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(parent_region_id)
				if parent_region == null and AbstractCorticalArea.summary_may_join_root(area_dict):
					parent_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
				if parent_region == null:
					push_error("FEAGI REQUEST: Cortical area '%s' has no parent region and cannot join root" % cortical_id)
					continue
				FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_cortical_area_from_dict(
					area_dict,
					parent_region,
					cortical_id
				)
				created_cortical_ids.append(cortical_id)
	else:
		push_warning("FEAGI REQUEST: Response missing 'areas' field - falling back to fetching properties")
		# Fallback: fetch properties if server doesn't return them
		if "cortical_ids" in response:
			var cortical_ids_str: String = response["cortical_ids"]
			var cortical_ids: PackedStringArray = cortical_ids_str.split(", ")
			for cortical_id in cortical_ids:
				if cortical_id != "":
					await get_cortical_area(cortical_id)
					created_cortical_ids.append(StringName(cortical_id))
		else:
			# Fallback for single unit (backward compatibility)
			await get_cortical_area(response["cortical_id"])
			created_cortical_ids.append(StringName(response["cortical_id"]))
	
	# Ensure all created areas appear in the correct region's 3D view immediately
	# This fixes timing issues with large areas where get_cortical_area takes longer
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(root_region)
		if bm != null:
			for cortical_id in created_cortical_ids:
				var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id, null)
				if new_area_obj != null:
					_call_add_cortical_area(bm, new_area_obj)
	
	print("FEAGI REQUEST: All newly created IOPU cortical areas for type %s, unit %d have been added to cache." % [IOPU_template.ID, unit_id])
	await CircuitBuilder.place_new_members(root_region, created_cortical_ids.map(func(id: StringName) -> AbstractCorticalArea:
		return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id, null)
	))
	
	_report_areas_created(IOPU_template.cortical_name, created_cortical_ids)
	return FEAGI_response_data

## Safely call add_cortical_area on a brain monitor without static member resolution.
func _call_add_cortical_area(brain_monitor: Object, area: AbstractCorticalArea) -> Variant:
	if brain_monitor == null or area == null:
		return null
	if brain_monitor.has_method("add_cortical_area"):
		return brain_monitor.call("add_cortical_area", area)
	return null


## Clone a given cortical area
func clone_cortical_area(cloning_area: AbstractCorticalArea, new_name: StringName, new_position_2D: Vector2i, new_position_3D: Vector3i, parent_region: BrainRegion, clone_cortical_mapping: bool = true) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !cloning_area.cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to clone cortical area %s that is not found in cache!!" % cloning_area.cortical_ID)
		return FeagiRequestOutput.requirement_fail("SOURCE_NOT_FOUND")
	if !cloning_area.user_can_clone_this_cortical_area:
		push_error("FEAGI Requests: Unable to clone cortical area %s as it is of type %s!" % [cloning_area.cortical_ID, cloning_area.type_as_string])
		return FeagiRequestOutput.requirement_fail("CLONE_NOT_ALLOWED")
	print("User requested cloning cortical area " + cloning_area.cortical_ID)
	if cloning_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return await _clone_memory(cloning_area, new_name, new_position_2D, new_position_3D, parent_region, clone_cortical_mapping)
	
	# New unified clone endpoint
	var dict_to_send: Dictionary = {
		"source_area_id": cloning_area.cortical_ID,
		"new_name": String(new_name),
		"clone_cortical_mapping": false, # FEAGI stops half way where a circuit needs a port. _connect_like does it
		"coordinates_3d": FEAGIUtils.vector3i_to_array(new_position_3D),
		"coordinates_2d": FEAGIUtils.vector2i_to_array(new_position_2D),
		"parent_region_id": parent_region.region_ID
	}
	print("FEAGI REQUEST: Clone cortical payload keys: %s" % [dict_to_send.keys()])
	print("FEAGI REQUEST: Clone cortical payload JSON: %s" % [JSON.stringify(dict_to_send)])
	# Double-check network components
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_clone, dict_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to clone cortical area %s!" % cloning_area.cortical_ID)
		return FEAGI_response_data

	# Success path: decode, refresh caches, and ensure placement under correct region
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var new_id: String = response.get("new_area_id", "")
	print("FEAGI REQUEST: Successfully cloned cortical area %s to new area %s" % [cloning_area.cortical_ID, new_id])
	
	# CRITICAL: Block all region frame refresh during clone operation to prevent visualization from being freed
	_clone_operation_in_progress = true
	
	# Refresh area details and region membership incrementally
	if new_id != "":
		# Match "Create cortical area" behavior: add a placeholder into local cache immediately,
		# then fetch authoritative details from FEAGI. This ensures the region BM tab renders
		# instantly instead of waiting for downstream refreshes.
		if !(StringName(new_id) in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas):
			if parent_region != null:
				match cloning_area.cortical_type:
					AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
						FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_memory_cortical_area(
							StringName(new_id),
							StringName(new_name),
							new_position_3D,
							cloning_area.dimensions_3D,
							true,
							new_position_2D,
							parent_region,
							{},
							cloning_area.cortical_visibility
						)
					_:
						FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_custom_cortical_area(
							StringName(new_id),
							StringName(new_name),
							new_position_3D,
							cloning_area.dimensions_3D,
							true,
							new_position_2D,
							parent_region,
							{},
							cloning_area.cortical_visibility
						)
		
		await get_cortical_area(new_id)
		await _settle_new_area(StringName(new_id), new_position_3D)
		
		# CRITICAL FIX: FEAGI backend bug - clone endpoint returns SOURCE area's coordinates
		# instead of the NEW area's coordinates. Force-correct them after fetching.
		var area_after_fetch: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(new_id)
		if area_after_fetch != null and area_after_fetch.coordinates_3D != new_position_3D:
			area_after_fetch.FEAGI_change_coordinates_3D(new_position_3D)
		
		# Immediate UI placement: do not rely on regions_summary timing.
		# We already know the expected parent region at clone-time (source area's parent),
		# and FEAGI is authoritative about the same membership.
		var final_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(new_id)
		
		if final_area_obj != null and parent_region != null:
			var current_parent_id = final_area_obj.current_parent_region.region_ID if final_area_obj.current_parent_region != null else &""
			if current_parent_id != parent_region.region_ID:
				print("FEAGI REQUEST: Force-correcting cloned area %s parent %s -> %s for immediate UI placement" % [new_id, current_parent_id, parent_region.region_ID])
				final_area_obj.FEAGI_change_parent_brain_region(parent_region)
		
		# If the region's Brain Monitor tab exists, ensure the visualization is added immediately.
		if BV.UI and final_area_obj != null and parent_region != null:
			var target_region_id: StringName = parent_region.region_ID
			var any_bm_found: bool = false
			var all_bms: Array[UI_BrainMonitor_3DScene] = BV.UI._find_all_brain_monitors_in_scene_tree()
			for bm: UI_BrainMonitor_3DScene in all_bms:
				if bm == null or bm.representing_region == null:
					continue
				if bm.representing_region.region_ID != target_region_id:
					continue
				any_bm_found = true
				print("FEAGI REQUEST: Manually injecting cloned area %s into BM for region %s" % [new_id, target_region_id])
				_call_add_cortical_area(bm, final_area_obj)
			if !any_bm_found:
				print("⚠️ FEAGI REQUEST: No Brain Monitor tab found for region %s to auto-add cloned area %s" % [target_region_id, new_id])
		
		var regions_summary: FeagiRequestOutput = await get_regions_summary()
		if regions_summary != null and regions_summary.success:
			var regions_dict: Dictionary = regions_summary.decode_response_as_dict()
			# Update partial mapping sets (inputs/outputs) for regions
			FeagiCore.feagi_local_cache.brain_regions.FEAGI_load_all_partial_mapping_sets(regions_dict)
			# Determine the correct parent region for the new area from the regions summary
			var target_region_id: StringName = &""
			for region_id in regions_dict.keys():
				var region_info: Dictionary = regions_dict[region_id]
				if region_info.has("areas"):
					var listed_areas: Array = []
					listed_areas.assign(region_info["areas"])
					if listed_areas.has(new_id):
						target_region_id = StringName(region_id)
						break
			# If we found a target region, move the area in local cache so 3D placement is correct
			if target_region_id != &"":
				if FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.has(target_region_id):
					var target_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[target_region_id]
					var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(new_id)
					if new_area_obj != null and new_area_obj.current_parent_region != target_region:
						print("FEAGI REQUEST: Moving cloned area %s under region %s" % [new_id, target_region.region_ID])
						new_area_obj.FEAGI_change_parent_brain_region(target_region)
						# If the region's Brain Monitor is open, ensure the visualization is added immediately
						if BV.UI:
							var bm_target: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(target_region)
							if bm_target != null:
								_call_add_cortical_area(bm_target, new_area_obj)
		# Refresh mapping cache so UI components (3D scene, Circuit Builder) see new connections
		var mapping_summary: FeagiRequestOutput = await get_mapping_summary()
		if mapping_summary != null and mapping_summary.success:
			var mapping_dict: Dictionary = mapping_summary.decode_response_as_dict()
			FeagiCore.feagi_local_cache.mapping_data.FEAGI_load_all_mappings(mapping_dict)
			# Proactively refresh any visible brain monitor connection visuals
			var scene_tree = Engine.get_main_loop() as SceneTree
			if scene_tree and scene_tree.root:
				var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
				for scene in brain_monitor_scenes:
					if scene is UI_BrainMonitor_3DScene:
						(scene as UI_BrainMonitor_3DScene).force_refresh_all_cortical_connections()
		
		# CRITICAL: Wait one frame for all queued signals to process while flag is still true
		await Engine.get_main_loop().process_frame
		
		# Wait ANOTHER frame to ensure ALL mapping signals are fully processed
		await Engine.get_main_loop().process_frame
		
		# Now that all data is loaded and signals processed, simply clear the flag
		# DO NOT force refresh - the visualization is already correctly positioned and functional
		_clone_operation_in_progress = false
		print("FEAGI REQUEST: Clone complete, refresh guard lifted")
	else:
		# Ensure flag is cleared even if clone failed
		_clone_operation_in_progress = false
	
	if new_id != "":
		if clone_cortical_mapping:
			await _connect_like(cloning_area, FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(new_id))
		_report_areas_created(new_name, [new_id])
	return FEAGI_response_data


## FEAGI's own copy of a memory still claims the replay twins of the original. It then refuses connections and cannot be deleted.
func _clone_memory(original: AbstractCorticalArea, new_name: StringName, position_2D: Vector2i, position_3D: Vector3i, circuit: BrainRegion, with_connections: bool) -> FeagiRequestOutput:
	var read: FeagiRequestOutput = await get_cortical_area(original.cortical_ID, false)
	if read.has_errored or not read.success:
		return read
	changes.begin("creation of %s" % new_name)
	var made: FeagiRequestOutput = await add_custom_memory_cortical_area(new_name, position_3D, original.dimensions_3D, circuit, true, position_2D)
	if made.success and not made.has_errored:
		var id := StringName(str(made.decode_response_as_dict().get("cortical_id", "")))
		changes.pause()
		await update_cortical_area(id, GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read.decode_response_as_dict())))
		changes.resume()
		if with_connections:
			await _connect_like(original, FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(id))
	changes.end()
	return made


## Gives [param copy] the connections of [param original]. Part of making the copy, so not an undo step of its own.
func _connect_like(original: AbstractCorticalArea, copy: AbstractCorticalArea) -> void:
	if copy == null:
		return
	changes.pause()
	var refused: int = await CircuitCopy.connect_missing({original: copy})
	changes.resume()
	if refused > 0:
		BV.NOTIF.add_notification("%d connections of %s could not be copied." % [refused, original.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)

## Initiate region clone as pending amalgamation (no finalize). Returns amalgamation_id and circuit_size.
func clone_brain_region_pending(source_region: BrainRegion, region_name: StringName, prefill_position_3D: Vector3i = Vector3i(0, 0, 0), prefill_position_2D: Vector2i = Vector2i(0, 0)) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if source_region == null:
		push_error("FEAGI Requests: clone_brain_region_pending called with null region")
		return FeagiRequestOutput.requirement_fail("INVALID_INPUT")

	# Defensive clear: if a pending amalgamation exists, cancel it before starting a new one
	var health: FeagiRequestOutput = await single_health_check_call(false)
	if health != null and health.success:
		var health_dict: Dictionary = health.decode_response_as_dict()
		if "amalgamation_pending" in health_dict and health_dict["amalgamation_pending"]:
			var amalgamation_id: String = str(health_dict.get("amalgamation_id", ""))
			print("⚠️ FEAGI REQUEST: Pending amalgamation detected (%s). Auto-cancelling before new clone..." % amalgamation_id)
			var cancel_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(
				FeagiCore.network.http_API.address_list.DELETE_GE_amalgamationCancellation + "?amalgamation_id=" + amalgamation_id, {}
			)
			var cancel_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(cancel_def)
			await cancel_worker.worker_done
			var cancel_out: FeagiRequestOutput = cancel_worker.retrieve_output_and_close()
			if cancel_out.has_errored:
				push_warning("FEAGI Requests: Auto-cancel of previous pending amalgamation reported an error; proceeding with new clone anyway.")
			else:
				print("FEAGI REQUEST: Previous pending amalgamation cancelled.")

	print("FEAGI REQUEST: Request region clone pending for %s" % source_region.genome_ID)
	var dict_to_send: Dictionary = {
		"source_region_id": source_region.genome_ID,
		"region_name": region_name,
		# Prefill coordinates for server-side availability if needed; finalize uses destination API
		"coordinates_3d": [prefill_position_3D.x, prefill_position_3D.y, prefill_position_3D.z],
		"coordinates_2d": [prefill_position_2D.x, prefill_position_2D.y]
	}
	var request_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_region_clone, dict_to_send)

	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(request_def)
	await worker.worker_done
	var output: FeagiRequestOutput = worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(output, request_def):
		push_error("FEAGI Requests: Unable to initiate region clone pending!")
		return output
	print("FEAGI REQUEST: Region clone pending initiated.")
	return output


## FEAGI answers "updated" to the name cortical_neuron_per_vox_count and leaves the density as it was.
static func _use_feagis_names(properties: Dictionary) -> void:
	if properties.erase("cortical_synaptic_attractivity"): # FEAGI accepts it and keeps its own
		BV.NOTIF.add_notification("FEAGI does not let the synaptic attractivity of an area be changed, so it stays as it was.")
	if properties.has("cortical_neuron_per_vox_count"):
		properties["neurons_per_voxel"] = properties["cortical_neuron_per_vox_count"]
		properties.erase("cortical_neuron_per_vox_count")
	if properties.has("unit_id"):
		properties["group_id"] = properties["unit_id"]
		properties.erase("unit_id")


## FEAGI accepts more neurons than it has room for, and then stops answering.
func has_room(more_neurons: int) -> bool:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	if more_neurons <= 0 or cache.neuron_count_max <= 0 or maxi(cache.neuron_count_current, 0) + more_neurons <= cache.neuron_count_max:
		return true
	BV.NOTIF.add_notification("Too large: FEAGI has room for %s more neurons." % _format_count_with_commas(maxi(cache.neuron_count_max - cache.neuron_count_current, 0)), NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return false


## A new size makes the connections grow along with the neurons. FEAGI does not keep to its own limit here and fills the memory of the PC.
func has_room_for_synapses(areas: Array, properties: Dictionary) -> bool:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var room := cache.synapse_count_max - maxi(cache.synapse_count_current, 0)
	if cache.synapse_count_max <= 0 or synapses_added(areas, properties) <= maxi(room, 0):
		return true
	BV.NOTIF.add_notification("Too large: with its connections it needs more synapses than FEAGI has room for.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return false


## About how many more synapses [param areas] have after a change of their size or density.
static func synapses_added(areas: Array, properties: Dictionary) -> int:
	var added := 0.0
	for area: AbstractCorticalArea in areas:
		var now := float(area.dimensions_3D.x) * area.dimensions_3D.y * area.dimensions_3D.z * area.cortical_neuron_per_vox_count
		if now > 0.0:
			added += (area.incoming_synapse_count + area.outgoing_synapse_count) * _neurons_added([area], properties) / now
	return int(added)


static func _neurons_added(areas: Array, properties: Dictionary) -> int:
	var added := 0
	for area: AbstractCorticalArea in areas:
		var size: Vector3i = area.dimensions_3D
		if properties.get("cortical_dimensions") is Array:
			size = FEAGIUtils.array_to_vector3i(properties["cortical_dimensions"])
		added += size.x * size.y * size.z * int(properties.get("cortical_neuron_per_vox_count", area.cortical_neuron_per_vox_count))
		added -= area.dimensions_3D.x * area.dimensions_3D.y * area.dimensions_3D.z * area.cortical_neuron_per_vox_count
	return added


## Attempts to update the property of a cortical area. Ensure your properties dict is properly formatted for FEAGI!
## When [param refresh_cache_from_server] is false, the caller applies the sent values locally and refetches once the gesture ends.
func update_cortical_area(editing_ID: StringName, properties: Dictionary, refresh_cache_from_server: bool = true) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !editing_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to clone cortical area %s that is not found in cache!!" % editing_ID)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	
	var edited := [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[editing_ID]]
	if not has_room(_neurons_added(edited, properties)) or not has_room_for_synapses(edited, properties):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	_use_feagis_names(properties)
	# Define Request
	properties["cortical_id"] = editing_ID  # ensure
	
	# Double-check network components right before use (race condition protection)
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	# Log what we're sending (suppressed)
	
	var records: Dictionary = await _read_area_records([editing_ID])
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_corticalArea, properties)
	# print("🔵 FEAGI REQUEST: Making PUT request to %s for cortical area %s" % [FeagiCore.network.http_API.address_list.PUT_genome_corticalArea, editing_ID])
	# print("🔵 FEAGI REQUEST: Full request body: %s" % properties)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	
	# print("🔵 FEAGI REQUEST: Response received - has_errored: %s, has_timed_out: %s" % [FEAGI_response_data.has_errored, FEAGI_response_data.has_timed_out])
	if FEAGI_response_data.has_errored:
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		push_error("FEAGI Requests: Unable to update cortical area of ID %s! Error: %s - %s" % [editing_ID, error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: ❌ PUT request failed for %s - Error code: %s, Description: %s" % [editing_ID, error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: ❌ Raw response body: %s" % raw_response)
		print("🔴 FEAGI REQUEST: ❌ Request data sent: %s" % properties)
		return FEAGI_response_data
	
	# Re-fetch the cortical area from FEAGI to ensure cache is synchronized with backend
	var response_dict: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var updated_id: StringName = response_dict.get("cortical_id", editing_ID)
	var previous_id: StringName = response_dict.get("previous_cortical_id", editing_ID)
	if updated_id != previous_id:
		print("BV [NEURAL-CODING]: FEAGI remapped cortical ID %s -> %s" % [previous_id, updated_id])
	if updated_id != previous_id:
		FeagiCore.feagi_local_cache.FEAGI_remap_cortical_id(previous_id, updated_id)
	_report_area_settings(updated_id, records.get(String(editing_ID), {}), properties)
	if refresh_cache_from_server:
		print("FEAGI REQUEST: PUT succeeded for %s, re-fetching from FEAGI to sync cache" % updated_id)
		await get_cortical_area(updated_id)
	else:
		print("FEAGI REQUEST: PUT succeeded for %s" % updated_id)
	print("FEAGI REQUEST: Successfully updated cortical area %s" % [ updated_id])
	return FEAGI_response_data

signal modulators_changed() ## One was created, changed or renamed here


func list_modulators() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_modulator_modulators)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	return HTTP_FEAGI_request_worker.retrieve_output_and_close()


func create_modulator(modulator_id: String, definition: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(str(FeagiCore.network.http_API.address_list.POST_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode())
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(address, definition)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create modulator %s" % modulator_id)
	else:
		var made: Variant = await ModulatorSnapshot.take(modulator_id) if changes.active else null
		_report_whole(GenomeChangeLog.MODULATOR_CREATED, modulator_id, "creation of modulator %s" % modulator_id, null, made, made != null)
		modulators_changed.emit()
	return FEAGI_response_data


## Replaces a modulator's settings. The body matches [method create_modulator]; FEAGI rejects a type change while subscribers exist.
func update_modulator(modulator_id: String, definition: Dictionary) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var address := StringName(str(FeagiCore.network.http_API.address_list.PUT_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode())
	var before: Variant = await _read_modulator(modulator_id)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(address, definition)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to rename modulator %s to %s" % [old_id, new_id])
	else:
		changes.report("rename of modulator %s" % old_id, {"kind": GenomeChangeLog.MODULATOR_NAME, "id": &"", "before": old_id, "after": new_id})
		await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi() # connections name the modulators they use
		modulators_changed.emit()
	return FEAGI_response_data


## Deletes a modulator, takes it out of everything that uses it, and deletes the trigger area that was made for it.
func delete_modulator(modulator_id: String, driver_id: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var before: Variant = await ModulatorSnapshot.take(modulator_id) if changes.active else null
	var address := StringName(str(FeagiCore.network.http_API.address_list.DELETE_modulator_modulator) + "?modulator_id=" + modulator_id.uri_encode() + "&force=true")
	var output: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_DELETE_call(address, {}))
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to delete modulator %s" % modulator_id)
		return output
	_report_whole(GenomeChangeLog.MODULATOR_CREATED, modulator_id, "deletion of modulator %s" % modulator_id, before, null)
	var driver: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(driver_id))
	if driver is CustomCorticalArea or (driver != null and driver.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR):
		FeagiCore.feagi_local_cache.expect_gone([driver])
	await _synchronize_cache_after_cortical_delete()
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	return HTTP_FEAGI_request_worker.retrieve_output_and_close()


func update_cortical_areas(editing_areas: Array[AbstractCorticalArea], properties: Dictionary) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")

	# Log what we're sending
	var cortical_ids = AbstractCorticalArea.cortical_area_array_to_ID_array(editing_areas)
	print("🔵 FEAGI REQUEST: update_cortical_areas called for %d areas: %s" % [len(editing_areas), cortical_ids])
	print("🔵 FEAGI REQUEST: Properties being sent: %s" % properties)
	if "visualization_voxel_granularity" in properties:
		print("🔵 FEAGI REQUEST: visualization_voxel_granularity value: %s (type: %s)" % [properties["visualization_voxel_granularity"], typeof(properties["visualization_voxel_granularity"])])
	
	if not has_room(_neurons_added(editing_areas, properties)) or not has_room_for_synapses(editing_areas, properties):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	_use_feagis_names(properties)
	# Define Request
	properties["cortical_id_list"] = cortical_ids
	var records: Dictionary = await _read_area_records(cortical_ids)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, properties)
	
	print("🔵 FEAGI REQUEST: Sending PUT request to: %s" % FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea)
	print("🔵 FEAGI REQUEST: Full request body: %s" % properties)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	
	print("🔵 FEAGI REQUEST: Response received - has_errored: %s, has_timed_out: %s" % [FEAGI_response_data.has_errored, FEAGI_response_data.has_timed_out])
	if FEAGI_response_data.has_errored:
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		print("🔴 FEAGI REQUEST: API Error - Code: %s, Description: %s" % [error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: Raw response: %s" % raw_response)
	
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update %d cortical area!" % len(editing_areas))
		return FEAGI_response_data
	
	var sent_settings: Array = properties.keys().filter(func(key: Variant) -> bool: return String(key) != "cortical_id_list")
	changes.begin("%s of %d areas" % [GenomeChangeLog.name_for_settings(sent_settings), cortical_ids.size()] if cortical_ids.size() > 1 else "")
	for id in cortical_ids:
		_report_area_settings(id, records.get(String(id), {}), properties)
	changes.end()
	# Re-fetch all updated cortical areas from FEAGI to ensure cache is synchronized with backend
	print("🔵 FEAGI REQUEST: Multi-PUT succeeded for %d areas, re-fetching from FEAGI to sync cache" % len(editing_areas))
	await get_cortical_areas(editing_areas)
	print("🔵 FEAGI REQUEST: Successfully updated %d cortical area!" % len(editing_areas))
	return FEAGI_response_data


## Attempts to delete a cortical area
func delete_cortical_area(deleting_area: AbstractCorticalArea) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !deleting_area.cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to delete cortical area %s that is not found in cache!" % deleting_area.cortical_ID)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	
	# Define Request
	var dict_to_send: Dictionary = {"cortical_id": deleting_area.cortical_ID}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_GE_corticalArea, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete cortical area of ID %s!" % deleting_area.cortical_ID)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully removed cortical area %s" % deleting_area.cortical_ID)
	FeagiCore.feagi_local_cache.expect_gone([deleting_area])
	FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(deleting_area)
	await _synchronize_cache_after_cortical_delete()
	return FEAGI_response_data

func mass_delete_cortical_areas(deleting_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var ID_list: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(deleting_areas)
	# Rust API expects DELETE payload as top-level JSON sequence (Vec<String>), not an object wrapper.
	var area_list_strings: Array[String] = []
	for id in ID_list:
		area_list_strings.append(String(id))
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_corticalArea_multi_corticalArea, area_list_strings)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete %d cortical areass!" % len(deleting_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully removed %s cortical areas" % len(deleting_areas))
	FeagiCore.feagi_local_cache.expect_gone(deleting_areas)
	for deleting in deleting_areas:
		FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(deleting)
	await _synchronize_cache_after_cortical_delete()
	return FEAGI_response_data

## Same FEAGI pull used after mapping-created memory twins: geometry then mappings.
func _synchronize_cache_after_cortical_delete() -> void:
	var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
	if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
		push_warning("FEAGI REQUEST: Delete succeeded, but BV could not synchronize cortical areas from FEAGI.")
	var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
	if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
		push_warning("FEAGI REQUEST: Delete succeeded, but BV could not synchronize cortical mappings from FEAGI.")

# Send Request to reset cortical areas
func mass_reset_cortical_areas(cortical_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var ID_list: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas)
	# JSON must serialize plain strings; StringName arrays can serialize incorrectly for some runtimes.
	var area_list_strings: Array[String] = []
	for id in ID_list:
		area_list_strings.append(String(id))
	var dict_to_send: Dictionary = {
		"area_list": area_list_strings
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_reset, dict_to_send)

	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset %d cortical areass!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully reset %s cortical areas" % len(cortical_areas))
	return FEAGI_response_data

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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset mapping weights!")
	return FEAGI_response_data

## GET /v1/connectome/io_plates: per-agent IO plate membership. A failed call (for example 404 on a
## FEAGI without the feature) is returned to the caller without a log line or notification.
func get_io_plates() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_connectome_ioPlates)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	return HTTP_FEAGI_request_worker.retrieve_output_and_close()

## POST /v1/connectome/io_plates/unlock: moves one agent's IO areas to Unassigned and removes their wiring.
func unlock_io_plates(owner_agent_uuid: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_connectome_ioPlates_unlock, {"owner_agent_uuid": owner_agent_uuid})
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to unlock IO plates for %s" % owner_agent_uuid)
	return FEAGI_response_data

## PUT /v1/connectome/io_plates/move: relocates one agent's IO plates (its areas move with them).
func move_io_plates(owner_agent_uuid: String, anchor: Vector3i) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var payload: Dictionary = {"owner_agent_uuid": owner_agent_uuid, "anchor": FEAGIUtils.vector3i_to_array(anchor)}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_connectome_ioPlates_move, payload)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to move IO plates for %s" % owner_agent_uuid)
	return FEAGI_response_data

## Reads which memory areas and which area-to-area mappings have learning turned off on the running brain,
## and refreshes the local cache. A failed read is logged and leaves the cache as it was.
func refresh_learning_frozen() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_connectome_learningFrozen)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset incoming weights for %d cortical areas!" % len(cortical_areas))
	return FEAGI_response_data

## Static runners so a confirm popup can outlive the window that opened it. Toast the outcome.
static func run_reset_area_weights(areas: Array[AbstractCorticalArea]) -> void:
	BV.NOTIF.add_notification("Resetting learned weights...")
	var result: FeagiRequestOutput = await FeagiCore.requests.reset_area_incoming_weights(areas)
	BV.NOTIF.add_notification(weight_reset_result_message(result, "1 area" if areas.size() == 1 else "%d areas" % areas.size()))

static func run_reset_mapping_weights(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> void:
	BV.NOTIF.add_notification("Resetting learned weights...")
	var result: FeagiRequestOutput = await FeagiCore.requests.reset_mapping_weights(src, dst)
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
	return "Weight reset failed: %s" % details[1]
	
	

## Refresh templates for IPU/OPU generation. Note that this is technically already done on genome load
func get_cortical_templates() -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Get IPU types
	var ipu_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_ipu_types)
	var ipu_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(ipu_request)
	await ipu_worker.worker_done
	var ipu_data: FeagiRequestOutput = ipu_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(ipu_data):
		push_error("FEAGI Requests: Unable to get IPU types!")
		return ipu_data
	
	# Get OPU types
	var opu_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_opu_types)
	var opu_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(opu_request)
	await opu_worker.worker_done
	var opu_data: FeagiRequestOutput = opu_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(opu_data):
		push_error("FEAGI Requests: Unable to get OPU types!")
		return opu_data
	
	# Transform and aggregate responses
	var ipu_types_dict: Dictionary = ipu_data.decode_response_as_dict()
	var opu_types_dict: Dictionary = opu_data.decode_response_as_dict()
	var built_mappings: Dictionary = FeagiCore.feagi_local_cache.build_iopu_name_to_id_mapping_from_genome()
	var aggregated: Dictionary = {
		"types": {
			"IPU": {
				"supported_devices": ipu_types_dict,
				"name_to_id_mapping": built_mappings.get("IPU", {})
			},
			"OPU": {
				"supported_devices": opu_types_dict,
				"name_to_id_mapping": built_mappings.get("OPU", {})
			}
		}
	}
	
	FeagiCore.feagi_local_cache.update_templates_from_FEAGI(aggregated)
	return ipu_data  # Return successful result

## Get cortical template metadata including supported data types and configurations
func get_cortical_template_metadata() -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_genome_corticalTemplate)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to get cortical template metadata!")
		return FEAGI_response_data
	return FEAGI_response_data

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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set synaptic monitoring on %d cortical areas!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully set synaptic monitoring on %d cortical areas!" % len(cortical_areas))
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
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set membrane monitoring on %d cortical areas!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully set membrane monitoring on %d cortical areas!" % len(cortical_areas))
	for cortical_area in cortical_areas:
		cortical_area.is_monitoring_membrane_potential = should_monitor
	return FEAGI_response_data

func set_cortical_areas_that_are_invisible(cortical_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var array_of_IDs = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_suppressCorticalVisibility, array_of_IDs)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set visibility for cortical areas!")
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully updated the visibility of cortical areas!")
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_set_invisible_cortical_areas(cortical_areas)
	return FEAGI_response_data


#endregion

#region Morphologies

## Refresh the information of a specific morphology
func get_morphology(morphology_name: StringName) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Unable to find morphology %s to refresh!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("NAME_NOT_FOUND")
	
	# Define Request
	var dict_to_send: Dictionary = {"morphology_name": morphology_name}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_morphology_morphologyProperties, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to get morphology details of name %s!" % morphology_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	FeagiCore.feagi_local_cache.morphologies.update_morphology_by_dict(response)
	return FEAGI_response_data


## Update the usage of a morphology in the genome
func get_morphology_usage(morphology_name: StringName) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Unable to find morphology %s to get the usage of!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("NAME_NOT_FOUND")
	
	# Define Request
	var dict_to_send: Dictionary = {"morphology_name": morphology_name}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_morphology_morphologyUsage, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to get morphology usage of name %s!" % morphology_name)
		return FEAGI_response_data
	var response: Array = FEAGI_response_data.decode_response_as_array()
	var output: Array[Array] = [] # Why can't godot figure out these types?
	output.assign(response)
	FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name].feagi_update_usage(output)
	return FEAGI_response_data


## Adds a Vector morphology
func add_vector_morphology(morphology_name: StringName, vectors: Array[Vector3i]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s already exists!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	if len(vectors) == 0:
		push_error("FEAGI Requests: Cannot create vector morphology of name %s with 0 vectors!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.VECTORS),
		"morphology_parameters": {
			"vectors": FEAGIUtils.vector3i_array_to_array_of_arrays(vectors)
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_morphology, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create vector morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully created morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.add_defined_vector_morphology(morphology_name, vectors, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "creation of rule %s" % morphology_name, null, _rule_as_sent(dict_to_send), true)
	return FEAGI_response_data
	
	
## Adds a Pattern morphology
func add_pattern_morphology(morphology_name: StringName, patterns: Array[PatternVector3Pairs]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s already exists!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	if len(patterns) == 0:
		push_error("FEAGI Requests: Cannot create pattern morphology of name %s with 0 vector pairs!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	for pair in patterns:
		if !pair.all_tokens_parse_valid():
			push_error("FEAGI Requests: Refusing to create pattern morphology %s: invalid token (empty or unrecognized). N..M is not coerced to 0." % morphology_name)
			return FeagiRequestOutput.requirement_fail(&"INVALID_PATTERN_TOKEN")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.PATTERNS),
		"morphology_parameters": {
			"patterns": FEAGIUtils.array_of_PatternVector3Pairs_to_array_of_array_of_array_of_array_of_elements(patterns)
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_morphology, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create pattern morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully created morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.add_defined_pattern_morphology(morphology_name, patterns, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "creation of rule %s" % morphology_name, null, _rule_as_sent(dict_to_send), true)
	return FEAGI_response_data


## Adds a Composite morphology
func add_composite_morphology(morphology_name: StringName, source_seed: Vector3i, source_pattern: Array[Vector2i], mapped_morphology_name: StringName ) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s already exists!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	if len(source_pattern) == 0:
		push_error("FEAGI Requests: Cannot create composite morphology of name %s with 0 vectors!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	if !mapped_morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Unable to find mapped morphology target by name of %s" % mapped_morphology_name)
		return FeagiRequestOutput.requirement_fail("MAPPED_NONEXISTANT")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.COMPOSITE),
		"morphology_parameters": {
			"composite": {
				"src_seed": FEAGIUtils.vector3i_to_array(source_seed),
				"src_pattern": FEAGIUtils.vector2i_array_to_array_of_arrays(source_pattern),
				"mapper_morphology": mapped_morphology_name
			}
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_genome_morphology, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create composite morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully added composite morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.add_defined_composite_morphology(morphology_name, source_seed, source_pattern, mapped_morphology_name, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "creation of rule %s" % morphology_name, null, _rule_as_sent(dict_to_send), true)
	return FEAGI_response_data


## Update Vector morphology
func update_vector_morphology(morphology_name: StringName, vectors: Array[Vector3i]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s doesn't exist to update!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("MORPHOLOGY_MISSING")
	if len(vectors) == 0:
		push_error("FEAGI Requests: Cannot update vector morphology of name %s with 0 vectors!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.VECTORS),
		"morphology_parameters": {
			"vectors": FEAGIUtils.vector3i_array_to_array_of_arrays(vectors)
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_morphology, dict_to_send)
	
	var before: Variant = await _read_rule(morphology_name)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update vector morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated vector morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name].feagi_confirmed_value_update(vectors)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "change of rule %s" % morphology_name, before, _rule_as_sent(dict_to_send))
	return FEAGI_response_data
	
	
## Update a vector morphology
func update_pattern_morphology(morphology_name: StringName, patterns: Array[PatternVector3Pairs]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s doesn't exist to update!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("MORPHOLOGY_MISSING")
	if len(patterns) == 0:
		push_error("FEAGI Requests: Cannot update pattern morphology of name %s with 0 vector pairs!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	for pair in patterns:
		if !pair.all_tokens_parse_valid():
			push_error("FEAGI Requests: Refusing to update pattern morphology %s: invalid token (empty or unrecognized). N..M is not coerced to 0." % morphology_name)
			return FeagiRequestOutput.requirement_fail(&"INVALID_PATTERN_TOKEN")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.PATTERNS),
		"morphology_parameters": {
			"patterns": FEAGIUtils.array_of_PatternVector3Pairs_to_array_of_array_of_array_of_array_of_elements(patterns)
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_morphology, dict_to_send)
	
	var before: Variant = await _read_rule(morphology_name)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update pattern morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated pattern morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name].feagi_confirmed_value_update(patterns)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "change of rule %s" % morphology_name, before, _rule_as_sent(dict_to_send))
	return FEAGI_response_data


## Update a Composite morphology
func update_composite_morphology(morphology_name: StringName, source_seed: Vector3i, source_pattern: Array[Vector2i], mapped_morphology_name: StringName ) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s doesn't exist to update!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("MORPHOLOGY_MISSING")
	if len(source_pattern) == 0:
		push_error("FEAGI Requests: Cannot update composite morphology of name %s with 0 vectors!" % morphology_name)
		return FeagiRequestOutput.requirement_fail("0_VECTORS")
	if !mapped_morphology_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Unable to find mapped morphology target by name of %s" % mapped_morphology_name)
		return FeagiRequestOutput.requirement_fail("MAPPED_NONEXISTANT")
	
	# Define Request
	var dict_to_send: Dictionary = {
		"morphology_name": morphology_name,
		"morphology_type": BaseMorphology.morphology_type_to_string(BaseMorphology.MORPHOLOGY_TYPE.COMPOSITE),
		"morphology_parameters": {
			"composite": {
				"src_seed": FEAGIUtils.vector3i_to_array(source_seed),
				"src_pattern": FEAGIUtils.vector2i_array_to_array_of_arrays(source_pattern),
				"mapper_morphology": mapped_morphology_name
			}
		}
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_morphology, dict_to_send)
	
	var before: Variant = await _read_rule(morphology_name)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update composite morphology of name %s!" % morphology_name)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully updated composite morphology of name %s" % morphology_name)
	FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name].feagi_confirmed_value_update(source_seed, source_pattern, mapped_morphology_name)
	_report_whole(GenomeChangeLog.RULE, morphology_name, "change of rule %s" % morphology_name, before, _rule_as_sent(dict_to_send))
	return FEAGI_response_data


## Rename a custom morphology. Core morphologies cannot be renamed.
func rename_morphology(old_morphology_id: StringName, new_morphology_id: StringName) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var morphology: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.try_get_morphology_object(old_morphology_id)
	if morphology == null:
		push_error("FEAGI Requests: Morphology %s doesn't exist to rename!" % old_morphology_id)
		return FeagiRequestOutput.requirement_fail("MORPHOLOGY_MISSING")
	var old_id_str: String = String(morphology.name)
	if morphology.internal_class == BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CORE:
		push_error("FEAGI Requests: Cannot rename core morphology %s!" % old_morphology_id)
		return FeagiRequestOutput.requirement_fail("CORE_MORPHOLOGY_NOT_RENAMEABLE")
	var new_trimmed: String = String(new_morphology_id).strip_edges()
	if new_trimmed.is_empty():
		push_error("FEAGI Requests: New morphology name cannot be empty!")
		return FeagiRequestOutput.requirement_fail("NEW_NAME_EMPTY")
	if new_trimmed == old_id_str:
		return FeagiRequestOutput.requirement_fail("SAME_NAME")
	if FeagiCore.feagi_local_cache.morphologies.try_get_morphology_object(new_trimmed) != null:
		push_error("FEAGI Requests: Morphology with name %s already exists!" % new_trimmed)
		return FeagiRequestOutput.requirement_fail("NAME_EXISTS")
	var dict_to_send: Dictionary = {
		"old_morphology_id": old_id_str,
		"new_morphology_id": new_trimmed
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_morphology_rename, dict_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to rename morphology from %s to %s!" % [old_morphology_id, new_trimmed])
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully renamed morphology from %s to %s" % [old_id_str, new_trimmed])
	FeagiCore.feagi_local_cache.morphologies.rename_morphology_in_cache(morphology.name, new_trimmed)
	await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
	await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
	changes.report("rename of rule %s" % old_id_str, {"kind": GenomeChangeLog.RULE_NAME, "id": &"", "before": old_id_str, "after": new_trimmed})
	return FEAGI_response_data


## Delete a morphology
func delete_morphology(morphology: BaseMorphology) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !morphology.name in FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys():
		push_error("FEAGI Requests: Morphology of name %s doesn't exist to delete!" % morphology.name)
		return FeagiRequestOutput.requirement_fail("MORPHOLOGY_MISSING")
	if morphology.get_latest_known_deletability() in [BaseMorphology.DELETABILITY.NOT_DELETABLE_USED, BaseMorphology.DELETABILITY.NOT_DELETABLE_UNKNOWN]:
		push_error("FEAGI Requests: Unable to delete morphology %s that is not allowed for deletion!" % morphology.name)
		return FeagiRequestOutput.requirement_fail("DELETE_DISALLOWED")
	
	# Define Request
	var dict_to_send: Dictionary = {"morphology_name": morphology.name}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_GE_morphology, dict_to_send)
	
	# Cache data
	var deleting_name: StringName = morphology.name
	
	var before: Variant = await _read_rule(morphology.name)
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete morphology of name %s!" % morphology.name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully deleted morphology of name %s" % deleting_name)
	FeagiCore.feagi_local_cache.morphologies.remove_morphology(deleting_name)
	_report_whole(GenomeChangeLog.RULE, deleting_name, "deletion of rule %s" % deleting_name, before, null)
	return FEAGI_response_data

#endregion

#region Connections

## The ports a connection needs: FEAGI refuses one that crosses a circuit's edge anywhere else. The source has to be an
## output of every circuit it leaves, the destination an input of every circuit it enters. Inner circuits come first,
## because a circuit can only have a port of its own or of a circuit directly inside it.
## [{region, inputs, outputs}], with both complete lists of each circuit that lacks the port.
static func ports_needed(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> Array[Dictionary]:
	var source_circuits := _circuits_around(src)
	var destination_circuits := _circuits_around(dst)
	var needed: Array[Dictionary] = []
	for region in source_circuits:
		if region not in destination_circuits and src.cortical_ID not in region.designated_outputs:
			needed.append({"region": region, "inputs": region.designated_inputs.duplicate(), "outputs": region.designated_outputs + [src.cortical_ID]})
	for region in destination_circuits:
		if region not in source_circuits and dst.cortical_ID not in region.designated_inputs:
			needed.append({"region": region, "inputs": region.designated_inputs + [dst.cortical_ID], "outputs": region.designated_outputs.duplicate()})
	return needed


## What must become an input or output before [param objects] move to [param target]: areas that stay behind and are
## connected to a moving one need a port of every circuit the move leaves. FEAGI opens those of the circuits it enters.
## Same result as [method ports_needed].
static func ports_to_leave(objects: Array[GenomeObject], target: BrainRegion) -> Array[Dictionary]:
	var stays_inside: Array[BrainRegion] = [] # circuits that hold the new place too
	var region := target
	while region != null and region not in stays_inside:
		stays_inside.append(region)
		region = region.current_parent_region
	var moves := func(area: AbstractCorticalArea) -> bool:
		return area in objects or _circuits_around(area).any(func(circuit: BrainRegion) -> bool: return circuit in objects)
	var needed: Array[Dictionary] = []
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if moves.call(area):
			continue
		var as_output: bool = area.efferent_mappings.keys().any(moves)
		var as_input: bool = area.afferent_mappings.keys().any(moves)
		if not as_output and not as_input:
			continue
		for circuit in _circuits_around(area):
			if circuit in stays_inside:
				break
			var at: int = needed.find_custom(func(entry: Dictionary) -> bool: return entry["region"] == circuit)
			var entry: Dictionary = needed[at] if at >= 0 else {"region": circuit, "inputs": Array(circuit.designated_inputs), "outputs": Array(circuit.designated_outputs)}
			var changed := false
			if as_output and area.cortical_ID not in entry["outputs"]:
				entry["outputs"] = entry["outputs"] + [area.cortical_ID]
				changed = true
			if as_input and area.cortical_ID not in entry["inputs"]:
				entry["inputs"] = entry["inputs"] + [area.cortical_ID]
				changed = true
			if changed and at < 0:
				needed.append(entry)
	var depth := func(circuit: BrainRegion) -> int:
		var steps := 0
		while circuit != null:
			steps += 1
			circuit = circuit.current_parent_region
		return steps
	needed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return depth.call(a["region"]) > depth.call(b["region"]))
	return needed


## The circuits an area is in, the innermost first.
static func _circuits_around(area: AbstractCorticalArea) -> Array[BrainRegion]:
	var circuits: Array[BrainRegion] = []
	var region: BrainRegion = area.current_parent_region
	while region != null and region not in circuits:
		circuits.append(region)
		region = region.current_parent_region
	return circuits


## Morphology id for dense cartesian connectivity (every source neuron to every destination neuron).
const ALL_TO_ALL_MORPHOLOGY_ID: StringName = &"all_to_all"


## Count mapping rules that use the all_to_all morphology.
func _count_all_to_all_mapping_rules(mappings: Array[SingleMappingDefinition]) -> int:
	var count: int = 0
	for mapping: SingleMappingDefinition in mappings:
		if mapping == null or mapping.morphology_used == null:
			continue
		if mapping.morphology_used.name == ALL_TO_ALL_MORPHOLOGY_ID:
			count += 1
	return count


## Estimate synapses created by all_to_all: source_neurons * destination_neurons per rule.
func _estimate_all_to_all_synapse_count(
	source_area: AbstractCorticalArea,
	destination_area: AbstractCorticalArea,
	all_to_all_rule_count: int,
) -> int:
	if all_to_all_rule_count <= 0:
		return 0
	var source_neurons: int = maxi(source_area.neuron_count, 0)
	var destination_neurons: int = maxi(destination_area.neuron_count, 0)
	return source_neurons * destination_neurons * all_to_all_rule_count


## Format a non-negative integer with thousands separators for warning dialogs.
func _format_count_with_commas(number: int) -> String:
	var number_str: String = str(maxi(number, 0))
	var formatted_str: String = ""
	var digit_count: int = 0
	for i in range(number_str.length() - 1, -1, -1):
		formatted_str = number_str[i] + formatted_str
		digit_count += 1
		if digit_count % 3 == 0 and i != 0:
			formatted_str = "," + formatted_str
	return formatted_str


## Describe an area's dimensions and neuron count for the all_to_all warning body.
func _format_area_neuron_summary(area: AbstractCorticalArea) -> String:
	var dims: Vector3i = area.dimensions_3D
	return "%s (%d×%d×%d = %s neurons)" % [
		String(area.friendly_name),
		dims.x,
		dims.y,
		dims.z,
		_format_count_with_commas(area.neuron_count),
	]


const DENSE_SYNAPSES: int = 100000 ## Fewer than this FEAGI makes without noticeable load, so there is nothing to ask

## Warn before applying all_to_all mappings. Returns true if the user confirms.
func _await_all_to_all_mapping_confirmation(
	source_area: AbstractCorticalArea,
	destination_area: AbstractCorticalArea,
	all_to_all_rule_count: int,
	estimated_synapses: int,
) -> bool:
	var rule_label: String = "rule" if all_to_all_rule_count == 1 else "rules"
	var msg: String = (
		"The rule \"all_to_all\" connects every neuron in the source area to every neuron in the destination area.\n\n"
		+ "Source: %s\n"
		+ "Destination: %s\n"
		+ "all_to_all %s: %d\n"
		+ "Estimated synapses that will be created: %s\n\n"
		+ "This can make FEAGI slow, unresponsive, or exhaust memory. Continue only if you intend this dense connectivity."
	) % [
		_format_area_neuron_summary(source_area),
		_format_area_neuron_summary(destination_area),
		rule_label,
		all_to_all_rule_count,
		_format_count_with_commas(estimated_synapses),
	]
	# Use a Dictionary so the lambda captures a reference type and can mutate shared state.
	# GDScript 4 captures bool/int/float by value, so plain `var done := false` would never
	# be updated by the lambda, causing the await loop to spin forever.
	var state := {"done": false, "accepted": false}
	var on_accept := func() -> void:
		state["accepted"] = true
		state["done"] = true
	var on_cancel := func() -> void:
		state["accepted"] = false
		state["done"] = true
	var b_ok: ConfigurablePopupButtonDefinition = ConfigurablePopupDefinition.create_action_button(
		on_accept,
		&"Create Mapping",
	)
	var b_cancel: ConfigurablePopupButtonDefinition = ConfigurablePopupDefinition.create_action_button(
		on_cancel,
		&"Cancel",
	)
	var def := ConfigurablePopupDefinition.new(
		&"Dense connectivity warning",
		StringName(msg),
		[b_cancel, b_ok],
		Vector2i(520, 0),
	)
	var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(def)
	# Prefer Cancel as the safe default for this footgun morphology.
	popup_window.call_deferred("focus_button_with_text", "Cancel")
	while not state["done"]:
		await Engine.get_main_loop().process_frame
	return state["accepted"]


## A connection that FEAGI refused leaves no ports behind.
func _close_ports(opened: Array[Dictionary]) -> void:
	opened.reverse()
	for port in opened:
		await set_region_designated_io(port["region"], port["inputs"], port["outputs"])


func _say_not_connected(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea, output: FeagiRequestOutput) -> void:
	BV.NOTIF.add_notification("%s is not connected to %s. %s" % [source_area.friendly_name, destination_area.friendly_name, _why_refused(output)], NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)


func _say_not_moved(target_region: BrainRegion, output: FeagiRequestOutput) -> void:
	BV.NOTIF.add_notification("Nothing was moved to %s. %s" % [target_region.friendly_name, _why_refused(output)], NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)


func _why_refused(output: FeagiRequestOutput) -> String:
	if output.has_timed_out:
		return "FEAGI didn't answer."
	var reason: String = output.decode_response_as_generic_error_code()[1]
	return "FEAGI gave no reason." if reason == "" or reason == "UNDECODABLE" else reason


## Get mappings between 2 cortical areas. Can also be used to get mappings froma  cortical area to itself
func get_mappings_between_2_cortical_areas(source_cortical_ID: StringName, destination_cortical_ID: StringName) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !source_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to get mappings from uncached cortical area %s that is not found in cache!!" % source_cortical_ID)
		return FeagiRequestOutput.requirement_fail("SOURCE_NOT_FOUND")
	if !destination_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to get mappings toward uncached cortical area %s that is not found in cache!!" % destination_cortical_ID)
		return FeagiRequestOutput.requirement_fail("DESTINATION_NOT_FOUND")
	if source_cortical_ID == destination_cortical_ID:
		return await _get_self_mappings_from_summary(source_cortical_ID)

	# Define Request
	var dict_to_send: Dictionary = {
		"src_cortical_area": source_cortical_ID,
		"dst_cortical_area": destination_cortical_ID
		}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalMappings_mappingProperties, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if FEAGI_response_data.has_errored and FEAGI_response_data.response_code == 404:
		print("FEAGI REQUEST: No mappings found for %s toward %s (404)" % [source_cortical_ID, destination_cortical_ID])
		var source_area_404: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[source_cortical_ID]
		var destination_area_404: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[destination_cortical_ID]
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area_404, destination_area_404, [])
		return FEAGI_response_data
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		return FEAGI_response_data
	# Unlikely not, but checking to make sure cortical areas still exist
	if source_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys() or destination_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Retrieved cortical mapping refers to a cortical area no longer in the cache!")
		return FeagiRequestOutput.requirement_fail("AREA_NO_LONGER_EXIST")
	var response: Array = FEAGI_response_data.decode_response_as_array()
	var source_area: AbstractCorticalArea =  FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[source_cortical_ID]
	var destination_area: AbstractCorticalArea =  FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[destination_cortical_ID]
	var raw_dicts: Array = []
	raw_dicts.assign(response)
	
	FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, raw_dicts)

	# CRITICAL NEW FEATURE: Process brain region I/O data from response if available (robust extraction)
	var full_response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var regions_map: Dictionary = _extract_brain_regions_io_from_mapping_response(full_response)
	if regions_map.size() > 0:
		print("🔗 MAPPING GET: Processing %d region(s) I/O data from FEAGI response" % regions_map.size())
		# Temporarily disable ALL competing refresh signals during update
		_disable_region_refresh_signals()
		_disable_local_cache_refresh_signals()
		_process_brain_region_io_updates(regions_map, true)
		# Re-enable signals after update is complete
		call_deferred("_enable_region_refresh_signals")
		call_deferred("_enable_local_cache_refresh_signals")
	
	return FEAGI_response_data

## Loads mappings for a cortical area mapped to itself from mapping summary.
func _get_self_mappings_from_summary(cortical_id: StringName) -> FeagiRequestOutput:
	var mapping_summary: FeagiRequestOutput = await get_mapping_summary()
	if mapping_summary == null or not mapping_summary.success:
		push_error("FEAGI Requests: Unable to retrieve mapping summary for self mapping of %s" % cortical_id)
		return mapping_summary
	var mapping_dict: Dictionary = mapping_summary.decode_response_as_dict()
	if not mapping_dict.has(cortical_id):
		print("FEAGI REQUEST: Mapping summary did not include %s; leaving cache unchanged" % cortical_id)
		return mapping_summary
	var targets: Dictionary = mapping_dict[cortical_id]
	var mapping_dictionaries: Array = []
	if targets.has(cortical_id):
		mapping_dictionaries.assign(targets[cortical_id])
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[cortical_id]
	FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(area, area, mapping_dictionaries)
	return mapping_summary


## Returns true when a mapping update creates a server-managed replay twin cortical area.
func _mapping_creates_memory_twin(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea, mappings: Array[SingleMappingDefinition]) -> bool:
	if source_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return false
	return destination_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and not mappings.is_empty()


## Writes mapping rules that were saved before a delete. Skips the confirmation dialogs used by new mappings.
var _many: int = 0
var _areas_to_refresh: Array[AbstractCorticalArea] = []

## Until [method end_many] the circuits' inputs and outputs are neither read again nor redrawn after every single request.
func begin_many() -> void:
	_many += 1
	UI_BrainMonitor_BrainRegion3D.hold_refreshes()


func end_many() -> void:
	_many = maxi(_many - 1, 0)
	if _many == 0 and not _areas_to_refresh.is_empty():
		var areas: Array[AbstractCorticalArea] = _areas_to_refresh.filter(func(area: Variant) -> bool: return is_instance_valid(area) and FeagiCore.feagi_local_cache.cortical_areas.has_live_instance(area))
		_areas_to_refresh = []
		await _refresh_regions_containing_areas(areas)
	UI_BrainMonitor_BrainRegion3D.release_refreshes()


## FEAGI is gone, and so are the windows that would have ended what they began.
func forget_many() -> void:
	_many = 0
	_areas_to_refresh = []
	UI_BrainMonitor_BrainRegion3D.release_all_refreshes()


func restore_mapping_rules(source_id: StringName, destination_id: StringName, rules: Array) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	if source_id not in areas or destination_id not in areas:
		push_error("FEAGI Requests: Cannot restore a mapping between %s and %s because an endpoint is missing" % [source_id, destination_id])
		return FeagiRequestOutput.requirement_fail("AREA_NOT_FOUND")
	var source_area: AbstractCorticalArea = areas[source_id]
	var destination_area: AbstractCorticalArea = areas[destination_id]
	var rules_now: Variant = await _read_mapping_rules(source_id, destination_id, false)
	rules = with_stored_numbers(await _with_modulators_that_exist(rules, source_area, destination_area), _rules_text)
	var dict_to_send: Dictionary = {
		"src_cortical_area": source_id,
		"dst_cortical_area": destination_id,
		"mapping_string": rules,
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_mappingProperties, dict_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to restore mappings of %s toward %s" % [source_id, destination_id])
		return FEAGI_response_data
	await _apply_modulator_change(source_area, destination_area, rules_now, rules, FEAGI_response_data)
	if source_id not in areas or destination_id not in areas:
		push_error("FEAGI Requests: Restored mapping refers to a cortical area no longer in the cache")
		return FeagiRequestOutput.requirement_fail("AREA_NO_LONGER_EXIST")
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var regions_map: Dictionary = _extract_brain_regions_io_from_mapping_response(response)
	if regions_map.size() > 0:
		_disable_region_refresh_signals()
		_disable_local_cache_refresh_signals()
		_process_brain_region_io_updates(regions_map, true)
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, rules)
		call_deferred("_enable_region_refresh_signals")
		call_deferred("_enable_local_cache_refresh_signals")
	else:
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, rules)
		await _refresh_regions_containing_areas([source_area, destination_area])
	if destination_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and source_area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY: # its replay twin comes or goes with the rules
		if rules.is_empty():
			FeagiCore.feagi_local_cache.expect_gone([destination_area])
		await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
		await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
		await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
		if not rules.is_empty():
			await _store_class_outputs(destination_area)
	return FEAGI_response_data


## FEAGI stores a changed list of modulators, but the synapses that exist already go on with the old one: a new gate
## does nothing and a removed one still shuts. Building the connection anew, by way of another delay, puts that right.
func _apply_modulator_change(source: AbstractCorticalArea, destination: AbstractCorticalArea, before: Variant, after: Array, answer: FeagiRequestOutput) -> void:
	if not before is Array or answer.decode_response_as_dict().get("apply_mode", "") != "in_place" or _modulators_of(before) == _modulators_of(after):
		return
	var other: Array = after.duplicate(true)
	for rule: Dictionary in other:
		rule["synaptic_delay_bursts"] = int(rule.get("synaptic_delay_bursts", 1)) + 1
	for rules: Array in [other, after]:
		var body: Dictionary = {"src_cortical_area": source.cortical_ID, "dst_cortical_area": destination.cortical_ID, "mapping_string": rules}
		var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(
			APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_mappingProperties, body))
		await worker.worker_done
		_return_if_HTTP_failed_and_automatically_handle(worker.retrieve_output_and_close())
	if after.any(func(rule: Variant) -> bool: return rule is Dictionary and rule.get("plasticity_flag", false) == true):
		BV.NOTIF.add_notification("%s to %s starts learning anew, because its modulators changed." % [source.friendly_name, destination.friendly_name])


## The modulators of each rule, sorted.
static func _modulators_of(rules: Array) -> Array:
	return rules.map(func(rule: Variant) -> Array:
		var ids: Variant = rule.get("modulators") if rule is Dictionary else null
		var out: Array = (ids as Array).map(func(id: Variant) -> String: return str(id)) if ids is Array else []
		out.sort()
		return out)


## Set (overwrite) the mappings between 2 areas
func set_mappings_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  mappings: Array[SingleMappingDefinition]) -> FeagiRequestOutput:
	var source_cortical_ID = source_area.cortical_ID
	var destination_cortical_ID = destination_area.cortical_ID
	var creates_memory_twin: bool = _mapping_creates_memory_twin(source_area, destination_area, mappings)
	var known_areas: Array = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys() if creates_memory_twin else []
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !source_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to get mappings from uncached cortical area %s that is not found in cache!" % source_cortical_ID)
		return FeagiRequestOutput.requirement_fail("SOURCE_NOT_FOUND")
	if !destination_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to get mappings toward uncached cortical area %s that is not found in cache!" % destination_cortical_ID)
		return FeagiRequestOutput.requirement_fail("DESTINATION_NOT_FOUND")

	# all_to_all is a dense cartesian product (src neurons × dst neurons). Confirm before any
	# side effects or FEAGI PUT so users can back out of accidental footgun mappings.
	var all_to_all_rule_count: int = _count_all_to_all_mapping_rules(mappings)
	if all_to_all_rule_count > 0:
		var estimated_synapses: int = _estimate_all_to_all_synapse_count(
			source_area,
			destination_area,
			all_to_all_rule_count,
		)
		var all_to_all_confirmed: bool = estimated_synapses < DENSE_SYNAPSES or await _await_all_to_all_mapping_confirmation(
			source_area,
			destination_area,
			all_to_all_rule_count,
			estimated_synapses,
		)
		if not all_to_all_confirmed:
			return FeagiRequestOutput.requirement_fail(&"USER_CANCELLED_ALL_TO_ALL")

	# The port change below belongs to the same edit as the connection.
	changes.begin("connection change from %s to %s" % [source_area.friendly_name, destination_area.friendly_name])
	var rules_before: Variant = await _read_mapping_rules(source_cortical_ID, destination_cortical_ID, false)
	var rules_text: String = _rules_text
	var twins: Array = await DeleteAreaApplier.twins_between(source_area, destination_area) if changes.active and mappings.is_empty() else []
	var opened: Array[Dictionary] = []
	for port in (ports_needed(source_area, destination_area) if mappings.size() > 0 else ([] as Array[Dictionary])):
		var region: BrainRegion = port["region"]
		opened.append({"region": region, "inputs": region.designated_inputs.duplicate(), "outputs": region.designated_outputs.duplicate()})
		var io_out: FeagiRequestOutput = await set_region_designated_io(region, port["inputs"], port["outputs"])
		if io_out.has_errored or not io_out.success or io_out.failed_requirement:
			opened.pop_back()
			await _close_ports(opened)
			_say_not_connected(source_area, destination_area, io_out)
			changes.end()
			return io_out
	
	# Define Request
	var mapping_payload: Array[Dictionary] = SingleMappingDefinition.to_FEAGI_JSON_array(mappings)
	for mapping_entry: Dictionary in mapping_payload:
		if mapping_entry.get("morphology_id", "") == "associative_memory":
			mapping_entry["plasticity_flag"] = true
			if !"plasticity_constant" in mapping_entry:
				mapping_entry["plasticity_constant"] = SingleMappingDefinition.DEFAULT_PLASTICITY_CONSTANT
			if !"ltp_multiplier" in mapping_entry:
				mapping_entry["ltp_multiplier"] = SingleMappingDefinition.DEFAULT_LTP_MULTIPLIER
			if !"ltd_multiplier" in mapping_entry:
				mapping_entry["ltd_multiplier"] = SingleMappingDefinition.DEFAULT_LTD_MULTIPLIER
			if !"plasticity_window" in mapping_entry:
				mapping_entry["plasticity_window"] = SingleMappingDefinition.DEFAULT_PLASTICITY_WINDOW
			mapping_entry["plasticity_window"] = int(mapping_entry["plasticity_window"])
			if !"synaptic_delay_bursts" in mapping_entry:
				mapping_entry["synaptic_delay_bursts"] = SingleMappingDefinition.DEFAULT_SYNAPTIC_DELAY_BURSTS
			mapping_entry["synaptic_delay_bursts"] = int(mapping_entry["synaptic_delay_bursts"])
	var possible: Array = await _with_modulators_that_exist(mapping_payload, source_area, destination_area)
	if possible != mapping_payload:
		mappings = SingleMappingDefinition.from_FEAGI_JSON_array(possible)
	mapping_payload.assign(with_stored_numbers(possible, rules_text))
	var dict_to_send: Dictionary = {
		"src_cortical_area": source_cortical_ID,
		"dst_cortical_area": destination_cortical_ID,
		"mapping_string": mapping_payload
		}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_mappingProperties, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		await _close_ports(opened)
		_say_not_connected(source_area, destination_area, FEAGI_response_data)
		push_error("FEAGI Requests: Unable to set mappings of %s toward %s" % [source_cortical_ID, destination_cortical_ID])
		changes.end()
		return FEAGI_response_data
	await _apply_modulator_change(source_area, destination_area, rules_before, mapping_payload, FEAGI_response_data)
	# Unlikely not, but checking to make sure cortical areas still exist
	if source_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys() or destination_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Retrieved cortical mapping refers to a cortical area no longer in the cache!")
		changes.end()
		return FeagiRequestOutput.requirement_fail("AREA_NO_LONGER_EXIST")
	_report_mapping(source_area, destination_area, rules_before, mapping_payload, twins)
	changes.end()
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	print("FEAGI REQUEST: Successfully set the mappings of %s toward %s with %d mappings!" % [source_cortical_ID, destination_cortical_ID, len(mappings)])
	if connects_nothing(mapping_payload, response) and BV.UI:
		BV.NOTIF.add_notification("%s and %s are connected, but the rule fits no neuron of them. There are no synapses." % [source_area.friendly_name, destination_area.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	
	if response.get("apply_mode", "") != "in_place": # the synapses stay, with what they have learned
		_say_when_too_weak(source_area, destination_area, mapping_payload, int(response.get("synapse_count", 0)))

	# CRITICAL NEW FEATURE: Process brain region I/O data from response for dynamic plate reconfiguration (robust extraction)
	var regions_map_put: Dictionary = _extract_brain_regions_io_from_mapping_response(response)
	if regions_map_put.size() > 0:
		print("🔗 MAPPING UPDATE: Processing %d region(s) I/O data from FEAGI response" % regions_map_put.size())
		# Temporarily disable ALL competing refresh signals during update
		_disable_region_refresh_signals()
		_disable_local_cache_refresh_signals()
		_process_brain_region_io_updates(regions_map_put, true)
		# Update local cache AFTER processing brain region updates to prevent conflicts
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping(source_area, destination_area, mappings)
		# Re-enable signals after update is complete
		call_deferred("_enable_region_refresh_signals") 
		call_deferred("_enable_local_cache_refresh_signals")
	else:
		print("⚠️  MAPPING UPDATE: No brain region data in response - using fallback refresh")
		# Update local cache first, then refresh
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping(source_area, destination_area, mappings)
		# Fallback: refresh regions containing the source and destination areas
		await _refresh_regions_containing_areas([source_area, destination_area])
	
	# FEAGI creates a replay twin and a memory-to-twin mapping as a side effect of a mapping into
	# memory. Synchronize in dependency order so the replay morphology and twin endpoint exist
	# before MappingsCache parses the generated edge.
	if creates_memory_twin:
		var morphology_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
		if morphology_refresh == null or morphology_refresh.has_errored or not morphology_refresh.success:
			push_warning("FEAGI REQUEST: Mapping succeeded, but BV could not synchronize the memory replay morphology.")
		var was_paused: bool = BV.UI.area_news_paused
		BV.UI.area_news_paused = true # the message below says it
		var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
		BV.UI.area_news_paused = was_paused
		if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
			push_warning("FEAGI REQUEST: Mapping succeeded, but BV could not synchronize its generated memory twin.")
		else:
			var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
			if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
				push_warning("FEAGI REQUEST: Memory twin was synchronized, but BV could not synchronize its replay mapping.")
			await _move_twin_clear(known_areas)
			for id: StringName in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				if id not in known_areas and changes.active: # not when it comes back with an undo
					BV.NOTIF.add_notification("Added %s: there %s replays what it recognizes." % [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id].friendly_name, destination_area.friendly_name])
	elif mappings.is_empty() and destination_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY: # FEAGI removed the replay twin along with the connection
		FeagiCore.feagi_local_cache.expect_gone([destination_area])
		await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()

	#var mapping_set: InterCorticalMappingSet = FeagiCore.feagi_local_cache.mapping_data.established_mappings[source_area.cortical_ID][destination_area.cortical_ID]
	#mapping_set.mappings_changed.emit(mapping_set)
	#mapping_set._connection_chain.FEAGI_updated_associated_mapping_set()
	#FeagiCore.feagi_local_cache.mapping_data.mapping_updated.emit(mapping_set)
	return FEAGI_response_data

## Processes brain region I/O updates from FEAGI API response and reconfigures plates
func _process_brain_region_io_updates(brain_regions_data, allow_clear: bool = true) -> void:
	print("🔄 BRAIN REGION I/O UPDATE: Processing %d region(s) from FEAGI response" % brain_regions_data.size())
	
	for region_id in brain_regions_data.keys():
		var region_data = brain_regions_data[region_id]
		print("  🧠 Processing region: %s" % region_id)
		print("    📋 Region data keys: %s" % [region_data.keys()])
		
		# Find the brain region in cache
		if region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys():
			print("    ⚠️  Region %s not found in cache, skipping" % region_id)
			continue
			
		var brain_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[region_id]
		print("    🏷️ Region friendly name: %s" % brain_region.friendly_name)
		
		# Log current state before update
		print("    📊 BEFORE UPDATE:")
		print("      📊 Current partial_mappings count: %d" % brain_region.partial_mappings.size())
		for i in range(brain_region.partial_mappings.size()):
			var mapping = brain_region.partial_mappings[i]
			print("        🔗 Mapping %d: %s (%s)" % [i, mapping.internal_target_cortical_area.cortical_ID, "INPUT" if mapping.is_region_input else "OUTPUT"])
		
		# Update the brain region's input/output arrays if provided (String -> StringName conversion)
		if region_data.has("inputs"):
			var inputs_raw = region_data["inputs"]
			var inputs: Array[StringName] = []
			for id in inputs_raw:
				inputs.append(StringName(id))
			print("    📥 Updating %d input areas: %s" % [inputs.size(), inputs])
			# Update the brain region's partial mappings to reflect new I/O status
			if not allow_clear and inputs.is_empty() and _region_has_partial_mappings_of_type(brain_region, true):
				print("    Skipping empty input update to preserve existing mappings")
			else:
				_update_brain_region_io_mappings(brain_region, inputs, true)  # true = input
			
		if region_data.has("outputs"):
			var outputs_raw = region_data["outputs"]
			var outputs: Array[StringName] = []
			for id2 in outputs_raw:
				outputs.append(StringName(id2))
			print("    📤 Updating %d output areas: %s" % [outputs.size(), outputs])
			# Update the brain region's partial mappings to reflect new I/O status
			if not allow_clear and outputs.is_empty() and _region_has_partial_mappings_of_type(brain_region, false):
				print("    Skipping empty output update to preserve existing mappings")
			else:
				_update_brain_region_io_mappings(brain_region, outputs, false)  # false = output
		
		# Log state after update
		print("    📊 AFTER UPDATE:")
		print("      📊 Updated partial_mappings count: %d" % brain_region.partial_mappings.size())
		for i in range(brain_region.partial_mappings.size()):
			var mapping = brain_region.partial_mappings[i]
			print("        🔗 Mapping %d: %s (%s)" % [i, mapping.internal_target_cortical_area.cortical_ID, "INPUT" if mapping.is_region_input else "OUTPUT"])
		
		# Trigger plate reconfiguration for this region
		print("    🔄 Triggering visualization refresh...")
		call_deferred("_refresh_region_visualization", region_id)
		print("    ✅ Region %s plate reconfiguration triggered" % region_id)

## Extracts a canonical map of region_id -> {"inputs": [], "outputs": []} from FEAGI mapping API responses
func _extract_brain_regions_io_from_mapping_response(response: Dictionary) -> Dictionary:
	var regions: Dictionary = {}
	if response.size() == 0:
		return regions

	# Case 1: { "brain_regions": { "region_id": { "inputs": [...], "outputs": [...] }, ... } }
	if response.has("brain_regions") and response["brain_regions"] is Dictionary:
		var br: Dictionary = response["brain_regions"]
		for region_id in br.keys():
			var region_data: Dictionary = br[region_id]
			regions[region_id] = {
				"inputs": region_data.get("inputs", []),
				"outputs": region_data.get("outputs", [])
			}
		return regions

	# Case 2: { "regions": [ {"region_id"|"id": "...", "inputs": [...], "outputs": [...]}, ... ] }
	if response.has("regions") and response["regions"] is Array:
		for entry in (response["regions"] as Array):
			if entry is Dictionary:
				var d: Dictionary = entry
				var rid = d.get("region_id", d.get("id", null))
				if rid != null:
					regions[rid] = {
						"inputs": d.get("inputs", []),
						"outputs": d.get("outputs", [])
					}
		return regions

	# Case 3: { "region" : { "region_id": "...", "inputs": [...], "outputs": [...] } }
	if response.has("region") and response["region"] is Dictionary:
		var r: Dictionary = response["region"]
		var rid2 = r.get("region_id", r.get("id", null))
		if rid2 != null:
			regions[rid2] = {
				"inputs": r.get("inputs", []),
				"outputs": r.get("outputs", [])
			}
		return regions

	# Case 4: { "source_region": {...}, "destination_region": {...} }
	if response.has("source_region") or response.has("destination_region") or response.has("src_region") or response.has("dst_region"):
		var region_keys: Array[String] = []
		region_keys.append("source_region")
		region_keys.append("destination_region")
		region_keys.append("src_region")
		region_keys.append("dst_region")
		for key in region_keys:
			if response.has(key) and response[key] is Dictionary:
				var rr: Dictionary = response[key]
				var rid3 = rr.get("region_id", rr.get("id", null))
				if rid3 != null:
					regions[rid3] = {
						"inputs": rr.get("inputs", []),
						"outputs": rr.get("outputs", [])
					}
		return regions

	# Nothing usable found
	return regions

## Updates brain region I/O mappings based on FEAGI response data
func _update_brain_region_io_mappings(brain_region: BrainRegion, area_ids: Array, is_input: bool) -> void:
	var mapping_type = "input" if is_input else "output"
	# These partials are rewritten outside the summary refresh, so its stored signature no longer describes them.
	FeagiCore.feagi_local_cache.invalidate_partial_mapping_signature(brain_region.region_ID)
	print("    🔧 Updating %s mappings for region %s with %d areas" % [mapping_type, brain_region.friendly_name, area_ids.size()])
	
	# Clear existing partial mappings of this type
	var mappings_to_remove = []
	for mapping in brain_region.partial_mappings:
		if mapping.is_region_input == is_input:
			mappings_to_remove.append(mapping)
	
	for mapping in mappings_to_remove:
		# Ensure the associated ConnectionChainLink(s) are deregistered cleanly.
		# Otherwise the 3D plate composition can remain stale (open links not removed).
		mapping.FEAGI_deleted_mapping_set()
	
	# Create new partial mappings based on FEAGI response
	for area_id_str in area_ids:
		var area_id = StringName(area_id_str)
		if area_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
			var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[area_id]
			# Create new partial mapping
			var partial_mapping = PartialMappingSet.new(
				is_input,          # is_input_of_region
				[],                # mappings_suggested (empty for now)
				area,              # internal_target
				brain_region,      # brain_region
				area_id           # label
			)
			brain_region.partial_mappings.append(partial_mapping)
			# Keep deletion handling consistent with FEAGI_establish_partial_mappings_from_JSONs().
			partial_mapping.mappings_about_to_be_deleted.connect(brain_region._FEAGI_partical_mapping_removed)
			print("      ✅ Added %s mapping for area: %s" % [mapping_type, area_id])
		else:
			print("      ⚠️  Area %s not found in cache, skipping" % area_id)

## Fallback: Refreshes brain regions that contain the specified areas
func _refresh_regions_containing_areas(areas: Array[AbstractCorticalArea]) -> void:
	if _many > 0:
		_areas_to_refresh.append_array(areas)
		return
	print("🔄 FALLBACK REFRESH: Finding regions containing %d areas" % areas.size())
	var regions_to_refresh: Array[StringName] = []
	
	for area in areas:
		print("  🔍 Finding regions containing area: %s" % area.cortical_ID)
		
		# Find all regions that contain this area
		for region_id in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys():
			var region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[region_id]
			if area in region.contained_cortical_areas:
				if region_id not in regions_to_refresh:
					regions_to_refresh.append(region_id)
	
	# Refresh all affected regions
	if regions_to_refresh.is_empty():
		print("  ⚠️  No regions found containing the specified areas")
		return

	# Pull authoritative I/O lists from FEAGI and update partial mappings (drives plate composition)
	var summary_out: FeagiRequestOutput = await get_regions_summary()
	if summary_out.has_errored:
		print("  ⚠️  Unable to refresh regions summary from FEAGI - leaving visualization unchanged")
		return
	var summary_dict: Dictionary = summary_out.decode_response_as_dict()

	var subset: Dictionary = {}
	for region_id in regions_to_refresh:
		if summary_dict.has(region_id):
			subset[region_id] = summary_dict[region_id]

	if subset.is_empty():
		print("  ⚠️  FEAGI region summary did not include any of the target regions")
		return

	print("  🔄 Applying refreshed I/O membership for %d region(s)" % subset.size())
	_process_brain_region_io_updates(subset, false)

## Reads the inputs and outputs of every circuit again. Unlike after a single request, a circuit can have lost its last one.
func refresh_ports() -> void:
	var summary: FeagiRequestOutput = await get_regions_summary()
	if summary.has_errored or summary.has_timed_out:
		return
	var circuits: Dictionary = {}
	var listed := summary.decode_response_as_dict()
	for id: StringName in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		if listed.has(String(id)) and not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[id].is_root_region():
			circuits[id] = listed[String(id)]
	_process_brain_region_io_updates(circuits, true)


func _region_has_partial_mappings_of_type(brain_region: BrainRegion, is_input: bool) -> bool:
	"""Return true when the region already has input/output partial mappings."""
	for mapping in brain_region.partial_mappings:
		if mapping.is_region_input == is_input:
			return true
	return false
	
	# Note: _process_brain_region_io_updates() will trigger per-region visualization refresh.

## CRITICAL: Disables recursive refresh signals to prevent infinite loops during FEAGI data updates
func _disable_region_refresh_signals() -> void:
	print("🔇 SIGNAL CONTROL: Disabling recursive refresh signals during update")
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		return
	
	var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
	
	for scene in brain_monitor_scenes:
		if scene is UI_BrainMonitor_3DScene:
			var monitor_scene = scene as UI_BrainMonitor_3DScene
			for region_id in monitor_scene._brain_region_visualizations_by_ID:
				var brain_region_3d = monitor_scene._brain_region_visualizations_by_ID[region_id]
				brain_region_3d._disable_connection_monitoring()

## CRITICAL: Re-enables recursive refresh signals after FEAGI data updates are complete
func _enable_region_refresh_signals() -> void:
	print("🔊 SIGNAL CONTROL: Re-enabling recursive refresh signals after update")
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		return
	
	var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
	
	for scene in brain_monitor_scenes:
		if scene is UI_BrainMonitor_3DScene:
			var monitor_scene = scene as UI_BrainMonitor_3DScene
			for region_id in monitor_scene._brain_region_visualizations_by_ID:
				var brain_region_3d = monitor_scene._brain_region_visualizations_by_ID[region_id]
				brain_region_3d._enable_connection_monitoring()

## CRITICAL: Temporarily disable local cache refresh signals to prevent conflicts during FEAGI updates
var _local_cache_signals_disabled: bool = false

func _disable_local_cache_refresh_signals() -> void:
	if _local_cache_signals_disabled:
		return  # Already disabled
		
	print("🔇 CACHE CONTROL: Disabling local cache refresh signals during FEAGI update")
	_local_cache_signals_disabled = true
	
	# Disconnect local cache mapping change signals that trigger competing refreshes
	if FeagiCore.feagi_local_cache.mapping_data.has_signal("mapping_updated"):
		var connections = FeagiCore.feagi_local_cache.mapping_data.mapping_updated.get_connections()
		for connection in connections:
			# Store connection info for re-enabling later
			if not _stored_mapping_connections:
				_stored_mapping_connections = []
			_stored_mapping_connections.append(connection)
			FeagiCore.feagi_local_cache.mapping_data.mapping_updated.disconnect(connection.callable)
			print("  🔇 Disconnected mapping_updated signal")

## CRITICAL: Re-enable local cache refresh signals after FEAGI updates complete
var _stored_mapping_connections: Array = []

func _enable_local_cache_refresh_signals() -> void:
	if not _local_cache_signals_disabled:
		return  # Already enabled
		
	print("🔊 CACHE CONTROL: Re-enabling local cache refresh signals after FEAGI update")
	_local_cache_signals_disabled = false
	
	# Reconnect local cache mapping change signals
	for connection in _stored_mapping_connections:
		FeagiCore.feagi_local_cache.mapping_data.mapping_updated.connect(connection.callable)
		print("  🔊 Reconnected mapping_updated signal")
	
	_stored_mapping_connections.clear()

	#if FeagiCore.feagi_local_cache.mapping_data.does_mappings_exist_between_areas(source_area, destination_area):
	#	FeagiCore.feagi_local_cache.mapping_data.established_mappings[source_area.cortical_ID][destination_area.cortical_ID].FEAGI_updated_mappings_JSON(temp_json_inbetween)
	#	return FEAGI_response_data
	# doesnt exist, create
	

## Immediately trigger visualization creation for new brain regions after successful cloning
func _trigger_immediate_region_visualization_update() -> void:
	print("🎯 IMMEDIATE UPDATE: Finding all 3D brain monitor scenes to update...")
	
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		print("❌ IMMEDIATE UPDATE: No scene tree available")
		return
	
	# Find all brain monitor 3D scenes
	var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
	
	for scene in brain_monitor_scenes:
		if scene is UI_BrainMonitor_3DScene:
			var monitor_scene = scene as UI_BrainMonitor_3DScene
			print("🎯 IMMEDIATE UPDATE: Updating brain monitor instance %d (represents: %s)" % [monitor_scene.get_instance_id(), monitor_scene._representing_region.friendly_name if monitor_scene._representing_region else "null"])
			monitor_scene._create_missing_brain_region_visualizations()
	
	print("✅ IMMEDIATE UPDATE: All brain monitor scenes updated")

## Manual test function - call this from Godot console to force region visualization update
func manual_force_region_update() -> void:
	print("🔧 MANUAL TEST: Forcing region visualization update...")
	_trigger_immediate_region_visualization_update()
	print("🔧 MANUAL TEST: Update completed")

## Stop all flashing previews across all amalgamation windows
func _stop_all_flashing_previews() -> void:
	print("🔄 FLASH: Searching for amalgamation windows to stop flashing previews...")
	
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		print("❌ FLASH: No scene tree available")
		return
	
	# Find all amalgamation request windows
	var amalgamation_windows = scene_tree.root.find_children("*", "WindowAmalgamationRequest", true, false)
	
	for window in amalgamation_windows:
		if window.has_method("_stop_flashing_preview"):
			print("🔄 FLASH: Stopping flashing preview in window: %s" % window.name)
			window._stop_flashing_preview()
	
	print("✅ FLASH: All flashing previews stopped")

## Append a mapping betwseen 2 cortical areas. Assumes the current mapping information is up to date
func append_mapping_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  mapping: SingleMappingDefinition) -> FeagiRequestOutput:
	var current_mappings: Array[SingleMappingDefinition] = source_area.get_mapping_array_toward_cortical_area(destination_area).duplicate() # not the cached list: FEAGI may refuse
	current_mappings.append(mapping)
	var return_data: FeagiRequestOutput = await set_mappings_between_corticals(source_area, destination_area, current_mappings)
	return return_data


## Append a default mapping betwseen 2 cortical areas, given the morphology to use. Assumes the current mapping information is up to date
func append_default_mapping_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  morphology: BaseMorphology) -> FeagiRequestOutput:
	var appending_mapping: SingleMappingDefinition = SingleMappingDefinition.create_default_mapping(morphology)
	var return_data: FeagiRequestOutput = await append_mapping_between_corticals(source_area, destination_area, appending_mapping)
	return return_data


## delete the mappings between 2 areas
func delete_mappings_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea) -> FeagiRequestOutput:
	var empty_mappings: Array[SingleMappingDefinition] = []
	var return_data: FeagiRequestOutput = await set_mappings_between_corticals(source_area, destination_area, empty_mappings)
	if return_data != null and return_data.success:
		await _refresh_classifier_after_input_unmap(destination_area)
	return return_data


## An empty classifier_class mapping deletes the paired class output. Pull that area out of the views.
func _refresh_classifier_after_input_unmap(destination_area: AbstractCorticalArea) -> void:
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



#endregion

#region Amalgamation
#TODO move wiring mode to enum!
## Confirm the import of a pending amalgamation at a specific coordinate
func request_import_amalgamation(position: Vector3i, amalgamation_ID: StringName, parent_region_ID: StringName, wiring_mode: StringName, copy_of: BrainRegion = null) -> FeagiRequestOutput:
	print("🚨 CRITICAL DEBUG: request_import_amalgamation() ENTRY - amalgamation_ID: %s" % amalgamation_ID)
	print("🚨 CRITICAL DEBUG: Parameters - position: %s, parent_region_ID: %s, wiring_mode: %s" % [position, parent_region_ID, wiring_mode])
	
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	print("FEAGI REQUEST: Request confirming amalgamation of ID %s" % amalgamation_ID)
	var known_circuits: Array = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys()
	# Map UI wiring_mode to server enum values
	var rewire_mode_param: String = "rewire_all"
	var wm: String = str(wiring_mode).to_lower()
	match wm:
		"all":
			rewire_mode_param = "rewire_all"
		"none":
			rewire_mode_param = "no_rewiring"
		"system":
			rewire_mode_param = "rewire_all"
		_:
			push_warning("FEAGI Requests: Unknown wiring_mode '%s', defaulting to 'rewire_all'" % wm)
			rewire_mode_param = "rewire_all"

	# Define Request #TODO why are the parameters in the URL
	var dict_to_send: Dictionary = 	{
		"brain_region_id": parent_region_ID
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_genome_amalgamationDestination + "?circuit_origin_x=" + str(position.x) + "&circuit_origin_y=" + str(position.y) + "&circuit_origin_z=" + str(position.z) + "&amalgamation_id=" + amalgamation_ID + "&rewire_mode=" + rewire_mode_param
		, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to confirm amalgamation %s!" % amalgamation_ID)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully confirmed amalgamation %s, awaiting completion on FEAGIs side..." % amalgamation_ID)
	
	# CRITICAL: Check if amalgamation is already complete before waiting
	print("FEAGI REQUEST: 🎯 Checking if amalgamation %s is already complete..." % amalgamation_ID)
	print("🚨 CRITICAL DEBUG: About to call single_health_check_call()")
	
	# Get current health status to check if amalgamation is still pending
	var health_check_result = await FeagiCore.requests.single_health_check_call()
	if not FeagiCore.requests._return_if_HTTP_failed_and_automatically_handle(health_check_result):
		var health_data = health_check_result.decode_response_as_dict()
		var amalgamation_pending = health_data.get("amalgamation_pending", null)
		
		if amalgamation_pending == null:
			print("FEAGI REQUEST: 🎯 Amalgamation %s already completed - proceeding directly to genome reload" % amalgamation_ID)
		else:
			print("FEAGI REQUEST: 🎯 Amalgamation %s still pending - setting up completion detection" % amalgamation_ID)
			
			# Set pending amalgamation for completion detection
			FeagiCore.feagi_local_cache._pending_amalgamation = amalgamation_ID
			print("FEAGI REQUEST: 🎯 Cache _pending_amalgamation set to: '%s'" % FeagiCore.feagi_local_cache._pending_amalgamation)
			
			print("FEAGI REQUEST: Waiting for amalgamation_no_longer_pending signal...")
			
			# Simple timeout approach
			var signal_received: Array[bool] = [false] # a lambda only gets a copy of a plain bool
			var start_time = Time.get_ticks_msec()
			var timeout_ms = 3000  # 3 second timeout
			
			var signal_handler = func(completed_id): 
				signal_received[0] = true
				print("FEAGI REQUEST: Amalgamation %s completion signal received!" % amalgamation_ID)
			
			FeagiCore.feagi_local_cache.amalgamation_no_longer_pending.connect(signal_handler, CONNECT_ONE_SHOT)
			
			# Poll for signal or timeout
			var scene_tree = Engine.get_main_loop() as SceneTree
			while not signal_received[0] and (Time.get_ticks_msec() - start_time) < timeout_ms:
				if scene_tree:
					await scene_tree.process_frame
			
			# Cleanup
			if not signal_received[0]:
				if FeagiCore.feagi_local_cache.amalgamation_no_longer_pending.is_connected(signal_handler):
					FeagiCore.feagi_local_cache.amalgamation_no_longer_pending.disconnect(signal_handler)
				print("FEAGI REQUEST: Timeout waiting for signal - assuming amalgamation %s completed" % amalgamation_ID)
	else:
		print("FEAGI REQUEST: ⚠️ Health check failed - assuming amalgamation %s completed" % amalgamation_ID)
	
	print("FEAGI REQUEST: Amalgamation %s addition confirmed by FEAGI! Adding new region visualization directly..." % amalgamation_ID)
	
	# Only what is new gets made. Reading everything again would replace every area, and open tabs would be left with the old ones.
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	await cache.refresh_brain_regions_from_feagi()
	await cache.refresh_mappings_from_feagi()
	await cache.refresh_classifiers_from_feagi()
	for monitor in BV.UI._find_all_brain_monitors_in_scene_tree() if BV.UI else []:
		monitor._create_missing_brain_region_visualizations()

	# CRITICAL: Stop any flashing previews - cloning completed successfully
	print("FEAGI REQUEST: 🔄 Stopping flashing previews - cloning completed successfully")
	print("FEAGI REQUEST: 🔍 About to call _stop_all_flashing_previews()...")
	_stop_all_flashing_previews()
	print("FEAGI REQUEST: ✅ _stop_all_flashing_previews() completed")
	
	await _finish_import(known_circuits, position, copy_of, wm)
	return FEAGI_response_data


## Undo takes the circuit away again. FEAGI's own copy has none of the connections to what is outside the original.
func _finish_import(known_circuits: Array, origin: Vector3i, copy_of: BrainRegion, wiring: String) -> void:
	var added: BrainRegion = CircuitCopy.new_circuit(known_circuits)
	if added == null:
		changes.report_permanent("import of a circuit")
		return
	var refused := 0
	changes.pause() # all of it is one step
	if BV.UI:
		BV.UI.area_news_paused = true
	await CircuitCopy.remove_double_twins(added)
	await CircuitCopy.take_off_origin(added, origin)
	if BV.UI:
		BV.UI.area_news_paused = false
	if copy_of != null and wiring != "none":
		copy_of = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(copy_of.region_ID, null)
		if copy_of != null:
			refused = await CircuitCopy.connect_outside(copy_of, added, wiring == "system")
			await CircuitCopy.remove_double_twins(added) # those of memories outside of it come with these connections
	var step: GenomeChangeEdit = await GenomeChangeApplier.capture_circuit_delete(added) if GenomeChangeApplier.can_restore_circuits([added]) else null
	changes.resume()
	if step == null:
		changes.report("adding of circuit %s" % added.friendly_name, {"kind": GenomeChangeLog.CIRCUIT_ADDED, "id": added.region_ID, "before": null, "after": {}})
	else:
		step = CircuitCopy.as_creation(step, "adding of circuit %s" % added.friendly_name)
		changes.edited.emit(step.label, step.parts)
	if refused > 0:
		BV.NOTIF.add_notification("%d connections of %s could not be copied." % [refused, copy_of.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	else:
		BV.NOTIF.add_notification("Added the circuit %s." % added.friendly_name)
	

## Cancel the import of a specific amalgamation
func cancel_pending_amalgamation(amalgamation_ID: StringName) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	print("FEAGI REQUEST: Request deletion of amalgamation request of ID %s" % amalgamation_ID)
	
	# Define Request #TODO why are the parameters in the URL
	var dict_to_send: Dictionary = 	{}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(
		FeagiCore.network.http_API.address_list.DELETE_GE_amalgamationCancellation + "?amalgamation_id=" + amalgamation_ID
		, dict_to_send)
	
	# Send request and await results
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	await HTTP_FEAGI_request_worker.worker_done
	var FEAGI_response_data: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete amalgamation request %s!" % amalgamation_ID)
		return FEAGI_response_data
	print("FEAGI REQUEST: Successfully deleted amalgamation request %s" % amalgamation_ID)
	return FEAGI_response_data



#endregion


## Check if network components are properly initialized
func _check_network_components_ready() -> FeagiRequestOutput:
	if !FeagiCore.network:
		push_error("FEAGI Requests: Network component is null!")
		return FeagiRequestOutput.requirement_fail("NETWORK_NULL")
	
	if !FeagiCore.network.http_API:
		push_error("FEAGI Requests: HTTP API component is null!")
		return FeagiRequestOutput.requirement_fail("HTTP_API_NULL")
	
	if !FeagiCore.network.http_API.address_list:
		push_error("FEAGI Requests: Address list is null!")
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	
	return null  # null means all checks passed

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

## Used for error automated error handling of HTTP requests, outputs booleans to set up easy early returns
func _return_if_HTTP_failed_and_automatically_handle(output: FeagiRequestOutput, optional_input_for_debugging: APIRequestWorkerDefinition = null) -> bool:
	if output.has_timed_out:
		print("FEAGI REQUEST: ⏰ Request timed out")
		return true
	if output.has_errored:
		var error_details = output.decode_response_as_generic_error_code()
		print("FEAGI REQUEST: ❌ HTTP error - Code: %s, Message: %s" % [error_details[0], error_details[1]])
		if OS.is_debug_build() and optional_input_for_debugging != null:
			push_error("FEAGI Requests: Error at endpoint %s - %s: %s" % [optional_input_for_debugging.full_address, error_details[0], error_details[1]])
			
		
		return true
	return false


#region Reports for undo

## Settings FEAGI reads under another name than it takes them.
const _RECORD_NAMES: Dictionary = {
	"cortical_visibility": "visible",
	"cortical_neuron_per_vox_count": "neurons_per_voxel",
	"coordinate_2d": "coordinates_2d",
}
## What a setting is while FEAGI's record leaves it out.
const _UNSET_VALUES: Dictionary = {
	"visualization_voxel_granularity": [1, 1, 1],
	"modulators": [],
}
## FEAGI knows this one as group_id, and that can be undone.
const _PERMANENT_SETTINGS: Array[String] = ["unit_id"]
const _MODULATOR_FIELDS: Array[String] = ["type", "magnitude_percent", "effect_duration_bursts", "rest_bursts", "graded", "full_scale_potential", "recency_window_bursts"]


## One call to FEAGI. Leaves BV's cache alone.
## How many bursts FEAGI has run since it started, or -1.
func get_burst_count() -> int:
	if not FeagiCore.can_interact_with_feagi():
		return -1
	var answer := await _call_feagi(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_burstEngine_burstCounter))
	return -1 if answer.has_errored or answer.has_timed_out else answer.decode_response_as_string().to_int()


func _call_feagi(definition: APIRequestWorkerDefinition) -> FeagiRequestOutput:
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(definition)
	await worker.worker_done
	return worker.retrieve_output_and_close()


## {area id: FEAGI's record}. Empty while nobody listens.
func _read_area_records(ids: Array) -> Dictionary:
	if not changes.active:
		return {}
	var asks := APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_corticalArea_multi_corticalAreaProperties, {"cortical_id_list": ids})
	asks.only_reads = true # without the old values the change could not be undone
	var output: FeagiRequestOutput = await _call_feagi(asks)
	return output.decode_response_as_dict() if output.success else {}


func _report_area_settings(id: StringName, record: Dictionary, sent: Dictionary) -> void:
	if not changes.active:
		return
	var after: Dictionary = {}
	for key in sent:
		if String(key) not in ["cortical_id", "cortical_id_list"]:
			after[String(key)] = sent[key]
	var known: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id)
	changes.report_values(GenomeChangeLog.AREA, id, String(record.get("cortical_name", known.friendly_name if known != null else id)), settings_before(record, after), after)


## What [param record] says about the settings in [param after]. A setting it does not know is left out.
static func settings_before(record: Dictionary, after: Dictionary) -> Dictionary:
	var before: Dictionary = {}
	if record.is_empty():
		return before
	var nested: Variant = record.get("properties", {})
	var places: Array = [record, nested if nested is Dictionary else {}]
	for key in after:
		if key in _PERMANENT_SETTINGS:
			continue
		if key == "new_cortical_id":
			before[key] = record.get("cortical_id")
			continue
		for place: Dictionary in places:
			for record_name in [key, _RECORD_NAMES.get(key, key)]:
				if not before.has(key) and place.get(record_name) != null:
					before[key] = place[record_name]
		if before.has(key):
			continue
		if key == "rate_modulated_leak" and after[key] is Dictionary:
			before[key] = (after[key] as Dictionary).merged({"enabled": false}, true)
		elif _UNSET_VALUES.has(key):
			before[key] = _UNSET_VALUES[key]
	return before


## FEAGI said yes, but without the id that BV needs.
func _unusable_answer(what: String) -> FeagiRequestOutput:
	push_error("FEAGI Requests: %s has no id in FEAGI's answer" % what)
	BV.NOTIF.add_notification("%s can't be shown: FEAGI's answer was not usable." % what, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return FeagiRequestOutput.requirement_fail("UNUSABLE_ANSWER")


func _report_areas_created(label_name: Variant, ids: Array) -> void:
	if ids.is_empty():
		return
	BV.UI.show_new_areas(ids)
	changes.report("creation of %s" % label_name, {"kind": GenomeChangeLog.AREA_CREATED, "id": StringName(ids[0]), "before": null,
		"after": ids.map(func(id: Variant) -> String: return String(id))})


## For things that are replaced as a whole. An unreadable [param before] cannot be taken back.
func _report_whole(kind: StringName, id: StringName, label: String, before: Variant, after: Variant, created: bool = false) -> void:
	if before == null and not created:
		changes.report_permanent(label)
		return
	before = GenomeChangeLog.whole_numbers(before)
	after = GenomeChangeLog.whole_numbers(after)
	if not GenomeChangeLog.same_value(before, after):
		changes.report(label, {"kind": kind, "id": id, "before": before, "after": after})


static func _parents_of(objects: Array[GenomeObject]) -> Dictionary:
	var parents: Dictionary = {}
	for object in objects:
		if object.current_parent_region != null:
			parents[String(object.genome_ID)] = String(object.current_parent_region.region_ID)
	return parents


func _report_membership(before: Dictionary, target: BrainRegion) -> void:
	var after: Dictionary = {}
	for id in before.keys():
		if before[id] == String(target.region_ID):
			before.erase(id)
		else:
			after[id] = String(target.region_ID)
	if not after.is_empty():
		changes.report("", {"kind": GenomeChangeLog.MEMBERSHIP, "id": target.region_ID, "before": before, "after": after})


static func _circuit_definition(region: BrainRegion) -> Dictionary:
	return {
		"title": String(region.friendly_name),
		"description": String(region.description),
		"parent_region_id": String(region.current_parent_region.region_ID),
		"coordinates_2d": FEAGIUtils.vector2i_to_array(region.coordinates_2D),
		"coordinates_3d": FEAGIUtils.vector3i_to_array(region.coordinates_3D),
	}


## {circuit id: its two port lists}. FEAGI marks ports again when areas change circuit, so they are compared before and after.
func _read_ports() -> Dictionary:
	if not changes.active:
		return {}
	var output: FeagiRequestOutput = await get_regions_summary()
	var summary: Dictionary = output.decode_response_as_dict() if output.success else {}
	var ports: Dictionary = {}
	for id in summary:
		ports[id] = {
			"title": summary[id].get("title", id),
			"designated_inputs": summary[id].get("designated_inputs", []),
			"designated_outputs": summary[id].get("designated_outputs", []),
		}
	return ports


func _report_port_changes(before: Dictionary) -> void:
	var after: Dictionary = await _read_ports()
	if before.is_empty() or after.is_empty():
		return
	var none: Dictionary = {"designated_inputs": [], "designated_outputs": []}
	for id in after.merged(before):
		var old_ports: Dictionary = before.get(id, none)
		var new_ports: Dictionary = (after.get(id, none) as Dictionary).duplicate()
		new_ports.erase("title")
		changes.report_values(GenomeChangeLog.CIRCUIT, StringName(id), String(old_ports.get("title", id)), old_ports, new_ports)


## What FEAGI answered to the last [method _read_mapping_rules], from the first rule on.
var _rules_text: String = ""

## FEAGI takes 1 and 1.0 for different values and then builds the connection anew, which throws away what it has learned.
## So each number goes out the way FEAGI has it, and a delay that FEAGI does not have stays out while it is the usual one.
## FEAGI takes a deleted modulator out of the connections, but refuses to make such a connection again, for example when
## the deletion of one of its areas is undone or its circuit is copied.
func _with_modulators_that_exist(rules: Array, source: AbstractCorticalArea, destination: AbstractCorticalArea) -> Array:
	if not rules.any(func(rule: Variant) -> bool: return rule is Dictionary and (rule.get("modulators", []) != [] or rule.get("plasticity_mode", "") == "rstdp")):
		return rules
	var listing: FeagiRequestOutput = await list_modulators()
	if listing.has_errored or not listing.success:
		return rules
	var left: Array = without_deleted_modulators(rules, listing.decode_response_as_dict())
	for i in rules.size():
		if rules[i].get("plasticity_flag", false) == true and left[i].get("plasticity_flag", false) == false:
			BV.NOTIF.add_notification("%s to %s no longer learns, because its reward was deleted." % [source.friendly_name, destination.friendly_name])
			break
	return left


## [param known] is what FEAGI lists: modulator id to definition. Reward learning without a reward never changes a weight,
## so such a rule becomes one that does not learn.
static func without_deleted_modulators(rules: Array, known: Dictionary) -> Array:
	var out: Array = rules.duplicate(true)
	for rule: Variant in out:
		if not rule is Dictionary:
			continue
		var ids: Array = (rule["modulators"] as Array).filter(func(id: Variant) -> bool: return known.has(str(id))) if rule.get("modulators") is Array else []
		if rule.has("modulators"):
			rule["modulators"] = ids
		if rule.get("plasticity_mode", "") != "rstdp" or ids.any(func(id: Variant) -> bool: return known[str(id)] is Dictionary and "synaptic.reward" in known[str(id)].values()):
			continue
		if rule.get("morphology_id", "") == "associative_memory": # FEAGI only has these with learning
			rule["plasticity_mode"] = "stdp"
			continue
		for key: String in ["plasticity_mode", "plasticity_constant", "ltp_multiplier", "ltd_multiplier", "plasticity_window", "eligibility_decay_bursts"]:
			rule.erase(key)
		rule["plasticity_flag"] = false
	return out


static func with_stored_numbers(rules: Array, stored: String) -> Array:
	var parts: PackedStringArray = stored.split("\"morphology_id\"")
	var out: Array = rules.duplicate(true)
	for i in out.size():
		if not out[i] is Dictionary:
			continue
		var rule: Dictionary = out[i]
		var part: String = parts[i + 1] if i + 1 < parts.size() else ""
		for key: String in ["morphology_scalar", "postSynapticCurrent_multiplier", "synaptic_delay_bursts"]:
			if not rule.has(key):
				continue
			var at: int = part.find("\"%s\":" % key)
			if at < 0:
				if key == "synaptic_delay_bursts" and part != "" and int(rule[key]) == 1:
					rule.erase(key)
				elif key != "postSynapticCurrent_multiplier":
					rule[key] = _as_number(rule[key], false)
				continue
			var from: int = at + key.length() + 3
			var text: String = part.substr(from, part.find("]" if part[from] == "[" else ",", from) - from) if key != "synaptic_delay_bursts" \
					else part.substr(from, 12).get_slice(",", 0).get_slice("}", 0)
			rule[key] = _as_number(rule[key], text.contains(".") or text.contains("e"))
	return out


static func _as_number(value: Variant, fraction: bool) -> Variant:
	if value is Array:
		return value.map(func(one: Variant) -> Variant: return _as_number(one, fraction))
	if not (value is float or value is int):
		return value
	return float(value) if fraction or float(value) != roundf(float(value)) else int(value)


## Null when it cannot be read.
func _read_mapping_rules(source_id: StringName, destination_id: StringName, only_for_undo: bool = true) -> Variant:
	if only_for_undo and not changes.active:
		return null
	_rules_text = ""
	var output: FeagiRequestOutput
	if source_id == destination_id: # FEAGI's single read refuses these
		output = await get_mapping_summary()
		if not output.success:
			return null
		var whole: String = output.decode_response_as_string()
		var own: int = whole.find("\"%s\":[" % destination_id, maxi(whole.find("\"%s\":{" % source_id), 0))
		_rules_text = whole.substr(own, whole.find("}]", own) + 2 - own) if own >= 0 else ""
		var targets: Variant = output.decode_response_as_dict().get(String(source_id), {})
		return targets.get(String(destination_id), []) if targets is Dictionary else []
	output = await _call_feagi(APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_corticalMappings_mappingProperties,
		{"src_cortical_area": source_id, "dst_cortical_area": destination_id}))
	if output.has_errored and output.response_code == 404:
		return []
	_rules_text = output.decode_response_as_string() if output.success else ""
	return output.decode_response_as_array() if output.success else null


const RULES_WITHOUT_SYNAPSES: Array[String] = ["episodic_memory", "episodic_scan", "associative_memory", "sequential_memory", "memory_replay", "classifier_sample", "classifier_class"]

## Whether FEAGI took rules that fit none of the neurons. Rules of memory areas never make synapses at this point.
static func connects_nothing(rules: Array[Dictionary], answer: Dictionary) -> bool:
	return not rules.is_empty() and int(answer.get("synapse_count", 1)) == 0 \
			and not rules.any(func(rule: Dictionary) -> bool: return String(rule.get("morphology_id", "")) in RULES_WITHOUT_SYNAPSES)


## Without PSP Uniformity a large area can get too little to fire even when all of [param source] fires.
func _say_when_too_weak(source: AbstractCorticalArea, destination: AbstractCorticalArea, rules: Array[Dictionary], synapses: int) -> void:
	if BV.UI == null or source is MemoryCorticalArea or not destination.has_neuron_firing_parameters or destination is MemoryCorticalArea or synapses <= 0:
		return
	var sent := source.post_synaptic_potential_paramamters
	var firing: CorticalPropertyNeuronFiringParameters = destination.neuron_firing_parameters
	if sent.neuron_psp_uniform_distribution or sent.neuron_mp_driven_psp or firing.neuron_mp_charge_accumulation:
		return
	var strongest := 0.0
	for rule in rules:
		strongest = maxf(strongest, float(rule.get("postSynapticCurrent_multiplier", 1.0)))
	var each := share(sent.neuron_post_synaptic_potential * strongest, _neurons_in_rules(source, rules, true), _neurons_in_rules(destination, rules, false), synapses)
	if each > 0.0 and each < firing.neuron_fire_threshold:
		BV.NOTIF.add_notification("%s alone can't fire %s: each neuron gets about %s, and the threshold is %s. PSP Uniformity on %s gives every synapse the full amount." % [
			source.friendly_name, destination.friendly_name, NeuronExplanation.number(each), NeuronExplanation.number(firing.neuron_fire_threshold), source.friendly_name],
			NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


## How many neurons of [param area] the rules can use at that end. All of them, unless every rule is a pattern that names positions.
static func _neurons_in_rules(area: AbstractCorticalArea, rules: Array[Dictionary], is_source: bool) -> int:
	var known: Dictionary = FeagiCore.feagi_local_cache.morphologies.available_morphologies
	var voxels := 0
	for rule in rules:
		var pattern := known.get(StringName(str(rule.get("morphology_id", ""))), null) as PatternMorphology
		if pattern == null:
			return _neurons_of(area)
		voxels += voxels_in_patterns(pattern.patterns, area.dimensions_3D, is_source)
	return clampi(voxels * maxi(area.cortical_neuron_per_vox_count, 1), 1, _neurons_of(area))


static func voxels_in_patterns(patterns: Array[PatternVector3Pairs], dimensions: Vector3i, is_source: bool) -> int:
	var single := {}
	var spread := 0
	for pair in patterns:
		var side: PatternVector3 = pair.incoming if is_source else pair.outgoing
		var tokens: Array[PatternVal] = [side.x, side.y, side.z]
		if tokens.all(func(token: PatternVal) -> bool: return token.isInt):
			single[Vector3i(tokens[0].data, tokens[1].data, tokens[2].data)] = true
			continue
		var count := 1
		for axis in 3:
			count *= 1 if tokens[axis].isInt else dimensions[axis]
		spread += count
	return mini(single.size() + spread, dimensions.x * dimensions.y * dimensions.z)


static func _neurons_of(area: AbstractCorticalArea) -> int:
	return area.dimensions_3D.x * area.dimensions_3D.y * area.dimensions_3D.z * maxi(area.cortical_neuron_per_vox_count, 1)


## What a neuron that is reached gets on average when all of [param sources] fire and each divides [param output] among its synapses.
static func share(output: float, sources: int, destinations: int, synapses: int) -> float:
	return output * mini(sources, synapses) / maxi(mini(destinations, synapses), 1)


func _report_mapping(source: AbstractCorticalArea, destination: AbstractCorticalArea, before: Variant, after: Array, twins: Array) -> void:
	var label := "connection change from %s to %s" % [source.friendly_name, destination.friendly_name]
	if before == null:
		changes.report_permanent(label)
		return
	var part: Dictionary = {
		"kind": GenomeChangeLog.MAPPING, "id": source.cortical_ID, "destination": destination.cortical_ID,
		"before": GenomeChangeLog.whole_numbers(before), "after": GenomeChangeLog.whole_numbers(after),
	}
	if not twins.is_empty():
		part["twins"] = twins
	if not GenomeChangeLog.same_value(part["before"], part["after"]):
		changes.report(label, part)


## FEAGI lists the areas of a brain without saying which are replay twins of which memory. Only the memory area itself says so.
func learn_memory_twins() -> void:
	var memories: Array[AbstractCorticalArea] = []
	memories.assign(FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values().filter(func(area: AbstractCorticalArea) -> bool: return area is MemoryCorticalArea))
	if memories.is_empty() or not FeagiCore.can_interact_with_feagi():
		return
	var answer: FeagiRequestOutput = await get_cortical_areas(memories, false)
	if not answer.success:
		return
	var told: Dictionary = answer.decode_response_as_dict()
	for memory in memories:
		if is_instance_valid(memory) and told.has(String(memory.cortical_ID)):
			memory.take_memory_twins(_flatten_cortical_area_response_dict(told[String(memory.cortical_ID)]).get("memory_twin_areas"))


## After opening a genome FEAGI's area list says 0, 0 for every place in the 2D view. The saved places are in the properties.
func learn_2d_places(areas: Array) -> void:
	var unplaced: Array[AbstractCorticalArea] = []
	unplaced.assign(areas.filter(func(area: AbstractCorticalArea) -> bool: return area.coordinates_2D == Vector2i.ZERO))
	if unplaced.is_empty() or not FeagiCore.can_interact_with_feagi():
		return
	var answer: FeagiRequestOutput = await get_cortical_areas(unplaced, false)
	if not answer.success:
		return
	var told: Dictionary = answer.decode_response_as_dict()
	for area in unplaced:
		if not is_instance_valid(area) or area.coordinates_2D != Vector2i.ZERO or not told.has(String(area.cortical_ID)):
			continue
		var details: Dictionary = _flatten_cortical_area_response_dict(told[String(area.cortical_ID)])
		var place: Variant = details.get("coordinate_2d", details.get("2d_coordinate")) # the first is there once it was moved
		if place is Array and place.size() == 2 and place[0] != null and place[1] != null:
			area.FEAGI_change_coordinates_2D(Vector2i(int(place[0]), int(place[1])))


static func _rule_as_sent(request: Dictionary) -> Dictionary:
	var parameters: Dictionary = request["morphology_parameters"]
	return {"type": String(request["morphology_type"]), "parameters": parameters.get("composite", parameters)}


## {type, parameters}, or null when it cannot be read.
func _read_rule(rule_name: StringName) -> Variant:
	if not changes.active:
		return null
	var output: FeagiRequestOutput = await _call_feagi(APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_morphology_morphologyProperties, {"morphology_name": rule_name}))
	var record: Dictionary = output.decode_response_as_dict() if output.success else {}
	if not record.has("parameters") or not record.has("type"):
		return null
	return {"type": record["type"], "parameters": record["parameters"]}


## Writes a rule as [method _read_rule] gave it.
func write_rule(rule_name: StringName, rule: Dictionary, is_new: bool) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var body: Dictionary = {"morphology_name": rule_name, "morphology_type": rule["type"], "morphology_parameters": rule["parameters"]}
	var addresses: FEAGIHTTPAddressList = FeagiCore.network.http_API.address_list
	var output: FeagiRequestOutput = await _call_feagi(
		APIRequestWorkerDefinition.define_single_POST_call(addresses.POST_genome_morphology, body) if is_new
		else APIRequestWorkerDefinition.define_single_PUT_call(addresses.PUT_genome_morphology, body))
	if not _return_if_HTTP_failed_and_automatically_handle(output):
		await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
	return output


func _read_modulator(modulator_id: String) -> Variant:
	if not changes.active:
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

#endregion
