extends FEAGIRequestGroup
class_name MappingRequests
## Connections between areas.


## Fetches the cortical mapping summary without reloading the entire genome
func get_mapping_summary() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var mappings_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalMapDetailed)
	var mapping_data: FeagiRequestOutput = await _call_feagi(mappings_request)
	_return_if_HTTP_failed_and_automatically_handle(mapping_data)
	return mapping_data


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
		MappingRuleMath.format_area_neuron_summary(source_area),
		MappingRuleMath.format_area_neuron_summary(destination_area),
		rule_label,
		all_to_all_rule_count,
		MappingRuleMath.format_count_with_commas(estimated_synapses),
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


## FEAGI's own reply only goes to the log. Not [param say_if_refused] when the caller tells the user itself.
## [param sends_none] and [param was_connected] are of the change that was refused, see [method describe_refused_change].
func _say_refused_change(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea, output: FeagiRequestOutput, say_if_refused: bool, sends_none: bool, was_connected: bool) -> void:
	push_warning("FEAGI Requests: The change of the mapping from %s to %s failed. Status %d, reply: %s" % [source_area.friendly_name, destination_area.friendly_name, output.response_code, output.decode_response_as_string()])
	if say_if_refused:
		BV.NOTIF.add_notification(describe_refused_change(source_area.friendly_name, destination_area.friendly_name, sends_none, was_connected), NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)


## What to say of a refused change: [param sends_none] when it was to remove the connection, [param was_connected]
## when the two areas had one before, which then stays.
static func describe_refused_change(source_name: StringName, destination_name: StringName, sends_none: bool, was_connected: bool) -> String:
	if sends_none:
		return "Delete failed"
	if was_connected:
		return "FEAGI didn't save this connection."
	return "%s is not connected to %s." % [source_name, destination_name]


## What to tell the user when a connection wasn't saved. Empty if there is nothing to add: it was saved or the
## user cancelled. A reason without words of BV's own is given as FEAGI said it.
static func describe_unsaved_connection(output: FeagiRequestOutput) -> String:
	if output == null:
		return "FEAGI didn't save this connection. Your changes are still in this window."
	if output.success or output.failed_requirement_key == &"USER_CANCELLED_ALL_TO_ALL":
		return ""
	var reply: String = output.decode_response_as_string()
	for sign: String in REFUSAL_REASONS:
		if sign in reply:
			return "FEAGI didn't save this connection. " + REFUSAL_REASONS[sign]
	var message: Variant = output.decode_response_as_dict().get("message")
	if message is String and message != "":
		return "FEAGI didn't save this connection: %s. Your changes are still in this window." % message.trim_suffix(".")
	return "FEAGI didn't save this connection. Your changes are still in this window."


## Why FEAGI refuses a connection, by what its reply has in it: a name before FEAGI 3.0, a sentence since
const REFUSAL_REASONS: Dictionary = {
	"UnsupportedMorphologyScalar": "This version of FEAGI only supports a scalar of 1, 1, 1.",
	"morphology_scalar must be [1, 1, 1]": "This version of FEAGI only supports a scalar of 1, 1, 1.",
	"UnsupportedRewardGatedPlasticity": "This version of FEAGI doesn't support R-STDP yet.",
	"plasticity_mode must not be rstdp": "This version of FEAGI doesn't support R-STDP yet.",
	"UnsupportedModulators": "This version of FEAGI doesn't support modulators on connections yet.",
	"modulators has a name that no modulator": "FEAGI doesn't have one of its modulators any more. Choose others.",
}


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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if FEAGI_response_data.has_errored and FEAGI_response_data.response_code == 404:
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
	var rules: Variant = FEAGI_response_data.decode_response_as_value("rules")
	if not rules is Array:
		# Keep the rules we know. An unreadable answer is not an empty mapping
		push_error("FEAGI Requests: Unreadable mapping of %s toward %s!" % [source_cortical_ID, destination_cortical_ID])
		return FEAGI_response_data
	var source_area: AbstractCorticalArea =  FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[source_cortical_ID]
	var destination_area: AbstractCorticalArea =  FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[destination_cortical_ID]
	FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, rules)

	# CRITICAL NEW FEATURE: Process brain region I/O data from response if available (robust extraction)
	var full_response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var regions_map: Dictionary = FeagiCore.requests.ports.extract_brain_regions_io_from_mapping_response(full_response)
	if regions_map.size() > 0:
		_pause_refreshes()
		FeagiCore.requests.ports.process_brain_region_io_updates(regions_map, true)
	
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


## Writes rules as they were read. With a FEAGI older than 3.0, [param rebuild] builds the connection anew when only its
## modulators change, which forgets what it learned. FEAGI 3.0 never needs that.
func restore_mapping_rules(source_id: StringName, destination_id: StringName, rules: Array, rebuild: bool = true) -> FeagiRequestOutput:
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	if source_id not in areas or destination_id not in areas:
		push_error("FEAGI Requests: Cannot restore a mapping between %s and %s because an endpoint is missing" % [source_id, destination_id])
		return FeagiRequestOutput.requirement_fail("AREA_NOT_FOUND")
	var source_area: AbstractCorticalArea = areas[source_id]
	var destination_area: AbstractCorticalArea = areas[destination_id]
	var rules_now: Variant = await read_mapping_rules(source_id, destination_id, false)
	# Read replies hold every number as a float, and FEAGI takes a count only as a whole number
	rules = MappingRuleMath.with_stored_numbers(GenomeChangeLog.whole_numbers(await _with_modulators_that_exist(rules, source_area, destination_area)), _rules_text)
	# FEAGI takes an area off the edge of a circuit with its last connection there.
	var opened: Array[Dictionary] = []
	var refused: FeagiRequestOutput = await FeagiCore.requests.ports.open_ports(PortRequests.ports_needed(source_area, destination_area), opened) if not rules.is_empty() else null
	if refused != null:
		return refused
	var dict_to_send: Dictionary = {
		"src_cortical_area": source_id,
		"dst_cortical_area": destination_id,
		"mapping_string": rules,
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_mappingProperties, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		await FeagiCore.requests.ports.close_ports(opened)
		push_error("FEAGI Requests: Unable to restore mappings of %s toward %s" % [source_id, destination_id])
		return FEAGI_response_data
	if rebuild:
		await _apply_modulator_change(source_area, destination_area, rules_now, rules, FEAGI_response_data)
	if source_id not in areas or destination_id not in areas:
		push_error("FEAGI Requests: Restored mapping refers to a cortical area no longer in the cache")
		return FeagiRequestOutput.requirement_fail("AREA_NO_LONGER_EXIST")
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	FeagiCore.requests.ports.refresh_ports_soon()
	var regions_map: Dictionary = FeagiCore.requests.ports.extract_brain_regions_io_from_mapping_response(response)
	if regions_map.size() > 0:
		_pause_refreshes()
		FeagiCore.requests.ports.process_brain_region_io_updates(regions_map, true)
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, rules)
	else:
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping_JSON(source_area, destination_area, rules)
		await FeagiCore.requests.ports.refresh_regions_containing_areas([source_area, destination_area])
	if destination_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and source_area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY: # its replay twin comes or goes with the rules
		if rules.is_empty():
			FeagiCore.feagi_local_cache.expect_gone([destination_area])
		await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
		await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
		await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
		if not rules.is_empty():
			await FeagiCore.requests.classifiers.store_class_outputs(destination_area)
	return FEAGI_response_data


## FEAGI 3.0 or newer, the one spoken to over zenoh.
static func is_feagi_3() -> bool:
	return FeagiCore.network.feagi_protocol == FEAGINetworking.FEAGI_PROTOCOL.ZENOH


## A FEAGI older than 3.0 stores a changed list of modulators, but the synapses that exist already go on with the old one:
## a new gate does nothing and a removed one still shuts. Building the connection anew, by way of another delay, puts that
## right. FEAGI 3.0 sets modulators in place and keeps what was learned, while a changed delay would lose it.
func _apply_modulator_change(source: AbstractCorticalArea, destination: AbstractCorticalArea, before: Variant, after: Array, answer: FeagiRequestOutput) -> void:
	if is_feagi_3():
		return
	if not before is Array or answer.decode_response_as_dict().get("apply_mode", "") != "in_place" or MappingRuleMath.modulators_of(before) == MappingRuleMath.modulators_of(after):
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


## Set (overwrite) the mappings between 2 areas
func set_mappings_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  mappings: Array[SingleMappingDefinition], say_if_refused: bool = true) -> FeagiRequestOutput:
	var source_cortical_ID = source_area.cortical_ID
	var destination_cortical_ID = destination_area.cortical_ID
	var creates_memory_twin: bool = _mapping_creates_memory_twin(source_area, destination_area, mappings)
	var known_areas: Array = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys() if creates_memory_twin else []
	var was_connected: bool = not source_area.get_mapping_array_toward_cortical_area(destination_area).is_empty()
	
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
	var all_to_all_rule_count: int = MappingRuleMath.count_all_to_all_mapping_rules(mappings)
	if all_to_all_rule_count > 0:
		var estimated_synapses: int = MappingRuleMath.estimate_all_to_all_synapse_count(
			source_area,
			destination_area,
			all_to_all_rule_count,
		)
		var all_to_all_confirmed: bool = estimated_synapses < MappingRuleMath.DENSE_SYNAPSES or await _await_all_to_all_mapping_confirmation(
			source_area,
			destination_area,
			all_to_all_rule_count,
			estimated_synapses,
		)
		if not all_to_all_confirmed:
			return FeagiRequestOutput.requirement_fail(&"USER_CANCELLED_ALL_TO_ALL")

	# The port change below belongs to the same edit as the connection.
	FeagiCore.requests.changes.begin("connection change from %s to %s" % [source_area.friendly_name, destination_area.friendly_name])
	var rules_before: Variant = await read_mapping_rules(source_cortical_ID, destination_cortical_ID, false)
	var rules_text: String = _rules_text
	var twins: Array = await DeleteAreaApplier.twins_between(source_area, destination_area) if FeagiCore.requests.changes.active and mappings.is_empty() else []
	var opened: Array[Dictionary] = []
	var refused: FeagiRequestOutput = await FeagiCore.requests.ports.open_ports(PortRequests.ports_needed(source_area, destination_area), opened) if mappings.size() > 0 else null
	if refused != null:
		_say_refused_change(source_area, destination_area, refused, say_if_refused, mappings.is_empty(), was_connected)
		FeagiCore.requests.changes.end()
		return refused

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
	mapping_payload.assign(MappingRuleMath.with_stored_numbers(possible, rules_text))
	var dict_to_send: Dictionary = {
		"src_cortical_area": source_cortical_ID,
		"dst_cortical_area": destination_cortical_ID,
		"mapping_string": mapping_payload
		}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_mappingProperties, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		await FeagiCore.requests.ports.close_ports(opened)
		_say_refused_change(source_area, destination_area, FEAGI_response_data, say_if_refused, mappings.is_empty(), was_connected)
		push_error("FEAGI Requests: Unable to set mappings of %s toward %s" % [source_cortical_ID, destination_cortical_ID])
		FeagiCore.requests.changes.end()
		return FEAGI_response_data
	await _apply_modulator_change(source_area, destination_area, rules_before, mapping_payload, FEAGI_response_data)
	# Unlikely not, but checking to make sure cortical areas still exist
	if source_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys() or destination_cortical_ID not in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Retrieved cortical mapping refers to a cortical area no longer in the cache!")
		FeagiCore.requests.changes.end()
		return FeagiRequestOutput.requirement_fail("AREA_NO_LONGER_EXIST")
	_report_mapping(source_area, destination_area, rules_before, mapping_payload, twins)
	var dropped: Array[String] = FeagiCore.requests.modulators.made_for_a_connection_and_dropped(rules_before, mapping_payload)
	if not dropped.is_empty():
		FeagiCore.requests.changes.begin() # what was made for this connection goes with it, in the same step of undo
	FeagiCore.requests.changes.end()
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if MappingRuleMath.connects_nothing(mapping_payload, response) and BV.UI:
		BV.NOTIF.add_notification("%s and %s are connected, but the rule fits no neuron of them. There are no synapses." % [source_area.friendly_name, destination_area.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	
	if response.get("apply_mode", "") != "in_place": # the synapses stay, with what they have learned
		_say_when_too_weak(source_area, destination_area, mapping_payload, int(response.get("synapse_count", 0)))

	# CRITICAL NEW FEATURE: Process brain region I/O data from response for dynamic plate reconfiguration (robust extraction)
	FeagiCore.requests.ports.refresh_ports_soon()
	var regions_map_put: Dictionary = FeagiCore.requests.ports.extract_brain_regions_io_from_mapping_response(response)
	if regions_map_put.size() > 0:
		_pause_refreshes()
		FeagiCore.requests.ports.process_brain_region_io_updates(regions_map_put, true)
		# Update local cache AFTER processing brain region updates to prevent conflicts
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping(source_area, destination_area, mappings)
	else:
		print("⚠️  MAPPING UPDATE: No brain region data in response - using fallback refresh")
		# Update local cache first, then refresh
		FeagiCore.feagi_local_cache.mapping_data.FEAGI_set_mapping(source_area, destination_area, mappings)
		# Fallback: refresh regions containing the source and destination areas
		await FeagiCore.requests.ports.refresh_regions_containing_areas([source_area, destination_area])
	
	# FEAGI creates a replay twin and a memory-to-twin mapping as a side effect of a mapping into
	# memory. Synchronize in dependency order so the replay morphology and twin endpoint exist
	# before MappingsCache parses the generated edge.
	if creates_memory_twin:
		var morphology_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_morphologies_from_feagi()
		if morphology_refresh == null or morphology_refresh.has_errored or not morphology_refresh.success:
			push_warning("FEAGI REQUEST: Mapping succeeded, but BV could not synchronize the memory replay morphology.")
		var was_paused: bool = BV.UI.news.area_news_paused
		BV.UI.news.area_news_paused = true # the message below says it
		var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
		BV.UI.news.area_news_paused = was_paused
		if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
			push_warning("FEAGI REQUEST: Mapping succeeded, but BV could not synchronize its generated memory twin.")
		else:
			var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
			if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
				push_warning("FEAGI REQUEST: Memory twin was synchronized, but BV could not synchronize its replay mapping.")
			await FeagiCore.requests.circuits.move_twin_clear(known_areas)
			for id: StringName in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				if id not in known_areas and FeagiCore.requests.changes.active: # not when it comes back with an undo
					BV.NOTIF.add_notification("Added %s: there %s replays what it recognizes." % [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id].friendly_name, destination_area.friendly_name])
	elif mappings.is_empty() and destination_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY: # FEAGI removed the replay twin along with the connection
		FeagiCore.feagi_local_cache.expect_gone([destination_area])
		await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()

	if not dropped.is_empty():
		await FeagiCore.requests.modulators.remove_left_over(dropped)
		FeagiCore.requests.changes.end()

	#var mapping_set: InterCorticalMappingSet = FeagiCore.feagi_local_cache.mapping_data.established_mappings[source_area.cortical_ID][destination_area.cortical_ID]
	#mapping_set.mappings_changed.emit(mapping_set)
	#mapping_set._connection_chain.FEAGI_updated_associated_mapping_set()
	#FeagiCore.feagi_local_cache.mapping_data.mapping_updated.emit(mapping_set)
	return FEAGI_response_data


## Until the end of this frame the views do not react to each step of an update that belongs together. They would refresh again
## and again, and with values that are only half there.
func _pause_refreshes() -> void:
	if _refreshes_paused:
		return
	_refreshes_paused = true
	_watch_connections_in_views(false)
	var mapping_updated: Signal = FeagiCore.feagi_local_cache.mapping_data.mapping_updated
	_paused_connections = mapping_updated.get_connections()
	for connection: Dictionary in _paused_connections:
		mapping_updated.disconnect(connection["callable"])
	_resume_refreshes.call_deferred()


var _refreshes_paused: bool = false
var _paused_connections: Array = []


func _resume_refreshes() -> void:
	_refreshes_paused = false
	_watch_connections_in_views(true)
	for connection: Dictionary in _paused_connections:
		if (connection["callable"] as Callable).is_valid():
			FeagiCore.feagi_local_cache.mapping_data.mapping_updated.connect(connection["callable"], connection["flags"])
	_paused_connections = []


func _watch_connections_in_views(enabled: bool) -> void:
	for view: UI_BrainMonitor_3DScene in (Engine.get_main_loop() as SceneTree).get_nodes_in_group(UI_BrainMonitor_3DScene.GROUP):
		for frame: UI_BrainMonitor_BrainRegion3D in view._brain_region_visualizations_by_ID.values():
			if enabled:
				frame._enable_connection_monitoring()
			else:
				frame._disable_connection_monitoring()


## Append a mapping betwseen 2 cortical areas. Assumes the current mapping information is up to date
func append_mapping_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  mapping: SingleMappingDefinition, say_if_refused: bool = true) -> FeagiRequestOutput:
	var current_mappings: Array[SingleMappingDefinition] = source_area.get_mapping_array_toward_cortical_area(destination_area).duplicate() # not the cached list: FEAGI may refuse
	current_mappings.append(mapping)
	var return_data: FeagiRequestOutput = await set_mappings_between_corticals(source_area, destination_area, current_mappings, say_if_refused)
	return return_data


## Append a default mapping betwseen 2 cortical areas, given the morphology to use. Assumes the current mapping information is up to date
func append_default_mapping_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea,  morphology: BaseMorphology, say_if_refused: bool = true) -> FeagiRequestOutput:
	var appending_mapping: SingleMappingDefinition = SingleMappingDefinition.create_default_mapping(morphology)
	var return_data: FeagiRequestOutput = await append_mapping_between_corticals(source_area, destination_area, appending_mapping, say_if_refused)
	return return_data


## delete the mappings between 2 areas
func delete_mappings_between_corticals(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea) -> FeagiRequestOutput:
	var empty_mappings: Array[SingleMappingDefinition] = []
	var return_data: FeagiRequestOutput = await set_mappings_between_corticals(source_area, destination_area, empty_mappings)
	if return_data != null and return_data.success:
		await FeagiCore.requests.classifiers.refresh_classifier_after_input_unmap(destination_area)
	return return_data


## What FEAGI answered to the last [method read_mapping_rules], from the first rule on.
var _rules_text: String = ""


## FEAGI takes 1 and 1.0 for different values and then builds the connection anew, which throws away what it has learned.
## So each number goes out the way FEAGI has it, and a delay that FEAGI does not have stays out while it is the usual one.
## FEAGI takes a deleted modulator out of the connections, but refuses to make such a connection again, for example when
## the deletion of one of its areas is undone or its circuit is copied.
func _with_modulators_that_exist(rules: Array, source: AbstractCorticalArea, destination: AbstractCorticalArea) -> Array:
	if not rules.any(func(rule: Variant) -> bool: return rule is Dictionary and (rule.get("modulators", []) != [] or rule.get("plasticity_mode", "") == "rstdp")):
		return rules
	var listing: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
	if listing.has_errored or not listing.success:
		return rules
	var left: Array = MappingRuleMath.without_deleted_modulators(rules, listing.decode_response_as_dict())
	say_if_reward_gone(rules, left, source, destination)
	return left


## [param left] is [param rules] without the modulators that are gone.
func say_if_reward_gone(rules: Array, left: Array, source: AbstractCorticalArea, destination: AbstractCorticalArea) -> void:
	for i in rules.size():
		if rules[i].get("plasticity_flag", false) == true and left[i].get("plasticity_flag", false) == false:
			BV.NOTIF.add_notification("%s to %s no longer learns, because its reward was deleted." % [source.friendly_name, destination.friendly_name])
			return


## Null when it cannot be read.
func read_mapping_rules(source_id: StringName, destination_id: StringName, only_for_undo: bool = true) -> Variant:
	if only_for_undo and not FeagiCore.requests.changes.active:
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
	var rules: Variant = output.decode_response_as_value("rules") if output.success else null
	return rules if rules is Array else null


## Set while an area is duplicated: its copy takes a share of what the original got, so both can go silent. Said once.
var say_if_copy_is_too_weak: bool = false
var said_too_weak_at: Dictionary = {} ## {source id: when}. Says more than that its output is split.


## Without PSP Uniformity a large area can get too little to fire even when all of [param source] fires.
func _say_when_too_weak(source: AbstractCorticalArea, destination: AbstractCorticalArea, rules: Array[Dictionary], synapses: int) -> void:
	if not FeagiCore.requests.changes.active and not say_if_copy_is_too_weak: # copied or brought back, not connected by hand
		return
	if BV.UI == null or source is MemoryCorticalArea or not destination.has_neuron_firing_parameters or destination is MemoryCorticalArea or synapses <= 0:
		return
	var sent := source.post_synaptic_potential_paramamters
	var firing: CorticalPropertyNeuronFiringParameters = destination.neuron_firing_parameters
	if sent.neuron_psp_uniform_distribution or sent.neuron_mp_driven_psp or firing.neuron_mp_charge_accumulation:
		return
	var strongest := 0.0
	for rule in rules:
		if rule.get("plasticity_flag", false) == true: # may start weak and learn
			return
		strongest = maxf(strongest, float(rule.get("postSynapticCurrent_multiplier", 1.0)))
	var each := MappingRuleMath.share(sent.neuron_post_synaptic_potential * strongest, MappingRuleMath.neurons_in_rules(source, rules, true), MappingRuleMath.neurons_in_rules(destination, rules, false), synapses)
	await FeagiCore.requests.areas.get_cortical_area(source.cortical_ID, false) # its other targets take their share too
	if not is_instance_valid(source) or not is_instance_valid(destination):
		return
	var feeds_others: bool = source.outgoing_synapse_count > synapses
	each *= float(synapses) / maxi(source.outgoing_synapse_count, synapses)
	if each > 0.0 and each < firing.neuron_fire_threshold:
		say_if_copy_is_too_weak = false
		said_too_weak_at[source.cortical_ID] = Time.get_ticks_msec()
		var shared := each < sent.neuron_post_synaptic_potential * strongest * 0.99
		var advice := ("Its other targets get less now too. " if feeds_others else "") + "PSP Uniformity on %s gives every synapse the full amount." % source.friendly_name if shared else "Raise PSP × of the connection, or lower the threshold."
		BV.NOTIF.add_notification("%s alone can't fire %s: each neuron gets about %s, and the threshold is %s. %s" % [
			source.friendly_name, destination.friendly_name, NeuronExplanation.number(each), NeuronExplanation.number(firing.neuron_fire_threshold), advice],
			NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


func _report_mapping(source: AbstractCorticalArea, destination: AbstractCorticalArea, before: Variant, after: Array, twins: Array) -> void:
	var label := "connection change from %s to %s" % [source.friendly_name, destination.friendly_name]
	if before == null:
		FeagiCore.requests.changes.report_permanent(label)
		return
	var part: Dictionary = {
		"kind": GenomeChangeLog.MAPPING, "id": source.cortical_ID, "destination": destination.cortical_ID,
		"before": GenomeChangeLog.whole_numbers(before), "after": GenomeChangeLog.whole_numbers(after),
	}
	if not twins.is_empty():
		part["twins"] = twins
	if not GenomeChangeLog.same_value(part["before"], part["after"]):
		FeagiCore.requests.changes.report(label, part)
