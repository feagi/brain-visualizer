extends FEAGIRequestGroup
class_name ImportRequests
## Bringing a circuit in from a file, or as a copy of one that is here.

const SECONDS_TO_WAIT_FOR_A_CIRCUIT_ADD: float = 600.0


## Upload a genome file to create a pending amalgamation.
func request_amalgamation_by_upload(genome_path: String) -> FeagiRequestOutput:
	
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


## Initiate region clone as pending amalgamation (no finalize). Returns amalgamation_id and circuit_size.
func clone_brain_region_pending(source_region: BrainRegion, region_name: StringName, prefill_position_3D: Vector3i = Vector3i(0, 0, 0), prefill_position_2D: Vector2i = Vector2i(0, 0)) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if source_region == null:
		push_error("FEAGI Requests: clone_brain_region_pending called with null region")
		return FeagiRequestOutput.requirement_fail("INVALID_INPUT")

	# Defensive clear: if a pending amalgamation exists, cancel it before starting a new one
	var health: FeagiRequestOutput = await FeagiCore.requests.genome.single_health_check_call(false)
	if health != null and health.success:
		var health_dict: Dictionary = health.decode_response_as_dict()
		if "amalgamation_pending" in health_dict and health_dict["amalgamation_pending"]:
			var amalgamation_id: String = str(health_dict.get("amalgamation_id", ""))
			print("⚠️ FEAGI REQUEST: Pending amalgamation detected (%s). Auto-cancelling before new clone..." % amalgamation_id)
			var cancel_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(
				FeagiCore.network.http_API.address_list.DELETE_GE_amalgamationCancellation + "?amalgamation_id=" + amalgamation_id, {}
			)
			var cancel_out: FeagiRequestOutput = await _call_feagi(cancel_def)
			if cancel_out.has_errored:
				push_warning("FEAGI Requests: Auto-cancel of previous pending amalgamation reported an error; proceeding with new clone anyway.")

	var dict_to_send: Dictionary = {
		"source_region_id": source_region.genome_ID,
		"region_name": region_name,
		# Prefill coordinates for server-side availability if needed; finalize uses destination API
		"coordinates_3d": [prefill_position_3D.x, prefill_position_3D.y, prefill_position_3D.z],
		"coordinates_2d": [prefill_position_2D.x, prefill_position_2D.y]
	}
	var request_def: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_region_clone, dict_to_send)
	request_def.http_timeout = APIRequestWorkerDefinition.CIRCUIT_TIMEOUT_SECONDS

	var output: FeagiRequestOutput = await _call_feagi(request_def)
	if _return_if_HTTP_failed_and_automatically_handle(output, request_def):
		push_error("FEAGI Requests: Unable to initiate region clone pending!")
		return output
	return output


## Stop all flashing previews across all amalgamation windows
func _stop_all_flashing_previews() -> void:
	
	var scene_tree = Engine.get_main_loop() as SceneTree
	if not scene_tree or not scene_tree.root:
		print("❌ FLASH: No scene tree available")
		return
	
	# Find all amalgamation request windows
	var amalgamation_windows = scene_tree.root.find_children("*", "WindowAmalgamationRequest", true, false)
	
	for window in amalgamation_windows:
		if window.has_method("_stop_flashing_preview"):
			window._stop_flashing_preview()
	


#TODO move wiring mode to enum!
## Confirm the import of a pending amalgamation at a specific coordinate
func request_import_amalgamation(position: Vector3i, amalgamation_ID: StringName, parent_region_ID: StringName, wiring_mode: StringName = &"all", copy_of: BrainRegion = null) -> FeagiRequestOutput:
	
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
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
	if FeagiCore.is_adding_circuit:
		return FeagiRequestOutput.requirement_fail("CIRCUIT_ADD_RUNNING")
	# Never sent twice: FEAGI may still be adding the circuit from the first one. The limit is for a FEAGI that
	# never answers and keeps its connections open; a FEAGI that is gone is noticed before that.
	FEAGI_request.number_of_retries_allowed = 0
	FEAGI_request.http_timeout = SECONDS_TO_WAIT_FOR_A_CIRCUIT_ADD
	
	FeagiCore.set_adding_circuit(true)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	FeagiCore.set_adding_circuit(false)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to confirm amalgamation %s!" % amalgamation_ID)
		return FEAGI_response_data
	
	# CRITICAL: Check if amalgamation is already complete before waiting
	
	# Get current health status to check if amalgamation is still pending
	var health_check_result = await FeagiCore.requests.genome.single_health_check_call()
	if not FeagiCore.requests.imports._return_if_HTTP_failed_and_automatically_handle(health_check_result):
		var health_data = health_check_result.decode_response_as_dict()
		var amalgamation_pending = health_data.get("amalgamation_pending", null)
		
		if amalgamation_pending != null:
			
			# Set pending amalgamation for completion detection
			FeagiCore.feagi_local_cache._pending_amalgamation = amalgamation_ID
			
			
			# Simple timeout approach
			var signal_received: Array[bool] = [false] # a lambda only gets a copy of a plain bool
			var start_time = Time.get_ticks_msec()
			var timeout_ms = 3000  # 3 second timeout
			
			var signal_handler = func(completed_id): 
				signal_received[0] = true
			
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
	
	
	# Only what is new gets made. Reading everything again would replace every area, and open tabs would be left with the old ones.
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	for attempt in 20: # FEAGI can be too busy to answer right after a large one
		var read: FeagiRequestOutput = await cache.refresh_brain_regions_from_feagi()
		if read.success or not FeagiCore.can_interact_with_feagi():
			break
		await (Engine.get_main_loop() as SceneTree).create_timer(2.0).timeout
	# The new input and output areas need their records, which say their unit
	var geometry: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area_geometry()
	if geometry.success:
		FeagiCore.requests.areas._cache_cortical_area_records(await FeagiCore.requests.new_areas._load_io_area_records(geometry.decode_response_as_dict()))
	await cache.refresh_mappings_from_feagi()
	await cache.refresh_classifiers_from_feagi()
	for monitor in BV.UI.views.find_all_brain_monitors_in_scene_tree() if BV.UI else []:
		monitor.upkeep.create_missing_brain_region_visualizations()

	# CRITICAL: Stop any flashing previews - cloning completed successfully
	_stop_all_flashing_previews()
	
	await _finish_import(known_circuits, position, copy_of, wm)
	return FEAGI_response_data


## Undo takes the circuit away again. FEAGI's own copy has none of the connections to what is outside the original.
func _finish_import(known_circuits: Array, origin: Vector3i, copy_of: BrainRegion, wiring: String) -> void:
	var added: BrainRegion = CircuitCopy.new_circuit(known_circuits)
	if added == null:
		FeagiCore.requests.changes.report_permanent("import of a circuit")
		return
	var refused := 0
	FeagiCore.requests.changes.pause() # all of it is one step
	if BV.UI:
		BV.UI.news.area_news_paused = true
	await CircuitCopy.remove_double_twins(added)
	await CircuitCopy.take_off_origin(added, origin)
	var original: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(copy_of.region_ID, null) if copy_of != null else null
	if original != null:
		await CircuitCopy.take_places_of(original, added)
	if copy_of != null and wiring != "none":
		copy_of = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(copy_of.region_ID, null)
		if copy_of != null:
			refused = await CircuitCopy.connect_outside(copy_of, added, wiring == "system")
			await CircuitCopy.remove_double_twins(added) # those of memories outside of it come with these connections
	if BV.UI:
		BV.UI.news.area_news_paused = false
	var step: GenomeChangeEdit = await GenomeChangeApplier.capture_circuit_delete(added) if GenomeChangeApplier.can_restore_circuits([added]) else null
	FeagiCore.requests.changes.resume()
	if step == null:
		FeagiCore.requests.changes.report("adding of circuit %s" % added.friendly_name, {"kind": GenomeChangeLog.CIRCUIT_ADDED, "id": added.region_ID, "before": null, "after": {}})
	else:
		step = CircuitCopy.as_creation(step, "adding of circuit %s" % added.friendly_name)
		FeagiCore.requests.changes.edited.emit(step.label, step.parts)
	if refused > 0:
		BV.NOTIF.add_notification("%d connections of %s could not be copied." % [refused, copy_of.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	else:
		var holds_classifier: bool = GenomeClassifier.of_circuit(added) is GenomeClassifier or added.get_all_subregions_recursive().any(func(inner: BrainRegion) -> bool: return GenomeClassifier.of_circuit(inner) is GenomeClassifier)
		BV.NOTIF.add_notification("Added the circuit %s.%s" % [added.friendly_name, " Its classifiers have not learned anything yet." if copy_of != null and holds_classifier else ""])
	


## Cancel the import of a specific amalgamation
func cancel_pending_amalgamation(amalgamation_ID: StringName) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request #TODO why are the parameters in the URL
	var dict_to_send: Dictionary = 	{}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(
		FeagiCore.network.http_API.address_list.DELETE_GE_amalgamationCancellation + "?amalgamation_id=" + amalgamation_ID
		, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete amalgamation request %s!" % amalgamation_ID)
		return FEAGI_response_data
	return FEAGI_response_data
