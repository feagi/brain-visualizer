extends FEAGIRequestGroup
class_name AgentRequests
## Programs connected to FEAGI, such as robots and cameras, and the inputs and outputs they own.


## What each program and robot connected to FEAGI can do, by ID.
func get_agent_capabilities() -> FeagiRequestOutput:
	if not FeagiCore.network or not FeagiCore.network.http_API or not FeagiCore.network.http_API.address_list:
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	return await _call_feagi(APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_agent_capabilities_all))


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
	var agent_caps_data: FeagiRequestOutput = await _call_feagi(agent_caps_request)
	# Current FEAGI builds may not expose the legacy bulk capabilities endpoint.
	# Treat 404 as "feature unavailable" and keep running with an empty cache.
	if agent_caps_data.response_code == 404:
		push_warning("FEAGI Requests: Agent capabilities endpoint unavailable (404); skipping cache refresh.")
		FeagiCore.feagi_local_cache.set_agent_capabilities_schema_errors({})
		FeagiCore.feagi_local_cache.set_agent_capabilities_map({})
		return FeagiRequestOutput.generic_success()
	if _return_if_HTTP_failed_and_automatically_handle(agent_caps_data):
		push_error("FEAGI Requests: Unable to grab FEAGI agent capability data!")
		return agent_caps_data
	var agent_caps_map: Dictionary = {}
	var raw_json := agent_caps_data.decode_response_as_string()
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
	var list_out: FeagiRequestOutput = await _call_feagi(list_def)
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
		var reg_out: FeagiRequestOutput = await _call_feagi(get_def)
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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to import device registrations for agent %s!" % agent_id)
	return FEAGI_response_data


## GET /v1/connectome/io_plates: per-agent IO plate membership. A failed call (for example 404 on a
## FEAGI without the feature) is returned to the caller without a log line or notification.
func get_io_plates() -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_connectome_ioPlates)
	return await _call_feagi(FEAGI_request)


## POST /v1/connectome/io_plates/unlock: moves one agent's IO areas to Unassigned and removes their wiring.
func unlock_io_plates(owner_agent_uuid: String) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_connectome_ioPlates_unlock, {"owner_agent_uuid": owner_agent_uuid})
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to unlock IO plates for %s" % owner_agent_uuid)
	return FEAGI_response_data


## PUT /v1/connectome/io_plates/move: relocates one agent's IO plates (its areas move with them).
func move_io_plates(owner_agent_uuid: String, anchor: Vector3i) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var payload: Dictionary = {"owner_agent_uuid": owner_agent_uuid, "anchor": FEAGIUtils.vector3i_to_array(anchor)}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_connectome_ioPlates_move, payload)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to move IO plates for %s" % owner_agent_uuid)
	return FEAGI_response_data
