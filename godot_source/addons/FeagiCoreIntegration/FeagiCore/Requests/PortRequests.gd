extends FEAGIRequestGroup
class_name PortRequests
## The inputs and outputs of circuits: which areas are ports, and keeping what BV shows of them current.


## IO preset that puts one area in both designated_inputs and designated_outputs of its region.
const IO_PRESET_INPUT_AND_OUTPUT: StringName = &"Input & output"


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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		return FEAGI_response_data
	parent_region.FEAGI_set_designated_io(payload_in, payload_out)
	FeagiCore.requests.changes.report_values(GenomeChangeLog.CIRCUIT, parent_region.region_ID, String(parent_region.friendly_name), before,
		{"designated_inputs": payload_in, "designated_outputs": payload_out})
	var regions_out: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
	if not regions_out.has_errored and regions_out.success:
		var summary_dict: Dictionary = regions_out.decode_response_as_dict()
		if FeagiCore.feagi_local_cache.brain_regions.summary_has_root_region(summary_dict):
			FeagiCore.feagi_local_cache.refresh_partial_mappings_from_regions_summary_dict(summary_dict)
	call_deferred("_refresh_region_visualization", parent_region.region_ID)
	return FEAGI_response_data


## Force I/O refresh for a region after moving objects
func force_io_refresh(region_id: StringName) -> void:
	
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
					is_input = true
		
		# Check outgoing connections (efferent_mappings keys are destination areas)
		if area.efferent_mappings:
			for dest_area in area.efferent_mappings:
				var dest_id = dest_area.cortical_ID
				if not region.is_cortical_area_in_region_recursive(dest_area):
					is_output = true
		
		# Create partial mappings for I/O areas
		if is_input:
			var input_mapping = PartialMappingSet.new(true, [], area, region, "external_input")
			new_partial_mappings.append(input_mapping)
		
		if is_output:
			var output_mapping = PartialMappingSet.new(false, [], area, region, "external_output")
			new_partial_mappings.append(output_mapping)
	
	# What was found this way before may no longer be true, and what moved out takes its entries along.
	var kept: Array[PartialMappingSet] = region._partial_mappings.filter(func(entry: PartialMappingSet) -> bool:
		return entry.custom_label not in [&"external_input", &"external_output"] and region.is_cortical_area_in_region_recursive(entry.internal_target_cortical_area))
	for entry in region._partial_mappings:
		if entry not in kept:
			entry.let_go_of_chain()
	region._partial_mappings = kept
	# Add new mappings to existing ones
	region.partial_mappings.append_array(new_partial_mappings)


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


## The ports a connection needs: FEAGI refuses one that crosses a circuit's edge anywhere else. The source has to be an
## output of every circuit it leaves, the destination an input of every circuit it enters. Inner circuits come first,
## because a circuit can only have a port of its own or of a circuit directly inside it.
## [{region, inputs, outputs}], with both complete lists of each circuit that lacks the port.
static func ports_needed(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> Array[Dictionary]:
	var source_circuits := circuits_around(src)
	var destination_circuits := circuits_around(dst)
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
		return area in objects or circuits_around(area).any(func(circuit: BrainRegion) -> bool: return circuit in objects)
	var needed: Array[Dictionary] = []
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if moves.call(area):
			continue
		var as_output: bool = area.efferent_mappings.keys().any(moves)
		var as_input: bool = area.afferent_mappings.keys().any(moves)
		if not as_output and not as_input:
			continue
		for circuit in circuits_around(area):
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
static func circuits_around(area: AbstractCorticalArea) -> Array[BrainRegion]:
	var circuits: Array[BrainRegion] = []
	var region: BrainRegion = area.current_parent_region
	while region != null and region not in circuits:
		circuits.append(region)
		region = region.current_parent_region
	return circuits


## Makes areas inputs or outputs of the circuits a connection crosses, see [method ports_needed]. FEAGI refuses the connection
## otherwise. Fills [param opened] for [method close_ports]. Returns null, or FEAGI's refusal after closing them again.
func open_ports(ports: Array[Dictionary], opened: Array[Dictionary]) -> FeagiRequestOutput:
	for port: Dictionary in ports:
		var region: BrainRegion = port["region"]
		var before: Dictionary = {"region": region, "inputs": region.designated_inputs.duplicate(), "outputs": region.designated_outputs.duplicate()}
		var answer: FeagiRequestOutput = await set_region_designated_io(region, port["inputs"], port["outputs"])
		if answer.has_errored or not answer.success or answer.failed_requirement:
			await close_ports(opened)
			return answer
		opened.append(before)
	return null


## A connection that FEAGI refused leaves no ports behind.
func close_ports(opened: Array[Dictionary]) -> void:
	opened.reverse()
	for port in opened:
		await set_region_designated_io(port["region"], port["inputs"], port["outputs"])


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
		await refresh_regions_containing_areas(areas)
	UI_BrainMonitor_BrainRegion3D.release_refreshes()


## FEAGI is gone, and so are the windows that would have ended what they began.
func forget_many() -> void:
	_many = 0
	_areas_to_refresh = []
	UI_BrainMonitor_BrainRegion3D.release_all_refreshes()


## Processes brain region I/O updates from FEAGI API response and reconfigures plates
func process_brain_region_io_updates(brain_regions_data, allow_clear: bool = true) -> void:
	
	for region_id in brain_regions_data.keys():
		var region_data = brain_regions_data[region_id]
		
		# Find the brain region in cache
		if region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.keys():
			print("    ⚠️  Region %s not found in cache, skipping" % region_id)
			continue
			
		var brain_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[region_id]
		
		
		# Update the brain region's input/output arrays if provided (String -> StringName conversion)
		if region_data.has("inputs"):
			var inputs_raw = region_data["inputs"]
			var inputs: Array[StringName] = []
			for id in inputs_raw:
				inputs.append(StringName(id))
			# Update the brain region's partial mappings to reflect new I/O status
			if allow_clear or not inputs.is_empty() or not _region_has_partial_mappings_of_type(brain_region, true): # an empty list may only clear when allowed
				_update_brain_region_io_mappings(brain_region, inputs, true)  # true = input
			
		if region_data.has("outputs"):
			var outputs_raw = region_data["outputs"]
			var outputs: Array[StringName] = []
			for id2 in outputs_raw:
				outputs.append(StringName(id2))
			# Update the brain region's partial mappings to reflect new I/O status
			if allow_clear or not outputs.is_empty() or not _region_has_partial_mappings_of_type(brain_region, false): # an empty list may only clear when allowed
				_update_brain_region_io_mappings(brain_region, outputs, false)  # false = output
		
		
		# Trigger plate reconfiguration for this region
		call_deferred("_refresh_region_visualization", region_id)


## Extracts a canonical map of region_id -> {"inputs": [], "outputs": []} from FEAGI mapping API responses
func extract_brain_regions_io_from_mapping_response(response: Dictionary) -> Dictionary:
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
		else:
			print("      ⚠️  Area %s not found in cache, skipping" % area_id)


## Fallback: Refreshes brain regions that contain the specified areas
func refresh_regions_containing_areas(areas: Array[AbstractCorticalArea]) -> void:
	if _many > 0:
		_areas_to_refresh.append_array(areas)
		return
	var regions_to_refresh: Array[StringName] = []
	
	for area in areas:
		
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
	var summary_out: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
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

	process_brain_region_io_updates(subset, false)


## Reads the inputs and outputs of every circuit again. Unlike after a single request, a circuit can have lost its last one.
func refresh_ports(only_changed: bool = false) -> void:
	var summary: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
	if summary.has_errored or summary.has_timed_out:
		return
	var circuits: Dictionary = {}
	var listed := summary.decode_response_as_dict()
	for id: StringName in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		if listed.has(String(id)) and not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[id].is_root_region():
			if not only_changed or _ports_differ(FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[id], listed[String(id)]):
				circuits[id] = listed[String(id)]
	process_brain_region_io_updates(circuits, true)


const REFRESH_AFTER_SEC: float = 0.3
var _refresh_waiting: bool = false


## After a connection changed FEAGI works out the inputs and outputs of all circuits again, but answers with those of two.
## Several changes in a row ask once.
func refresh_ports_soon() -> void:
	if _refresh_waiting:
		return
	_refresh_waiting = true
	while true:
		await (Engine.get_main_loop() as SceneTree).create_timer(REFRESH_AFTER_SEC).timeout
		if _many == 0:
			break
	_refresh_waiting = false
	if FeagiCore.can_interact_with_feagi():
		await refresh_ports(true)


func _ports_differ(circuit: BrainRegion, listed: Dictionary) -> bool:
	for side: Array in [["inputs", true], ["outputs", false]]:
		if not listed.has(side[0]):
			continue
		var known: Dictionary = {}
		for partial in circuit.partial_mappings:
			if partial.is_region_input == side[1] and partial.internal_target_cortical_area != null:
				known[String(partial.internal_target_cortical_area.cortical_ID)] = true
		var told: Dictionary = {}
		for id: Variant in listed[side[0]]:
			if StringName(str(id)) in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				told[str(id)] = true
		if known.size() != told.size() or not told.has_all(known.keys()):
			return true
	return false


func _region_has_partial_mappings_of_type(brain_region: BrainRegion, is_input: bool) -> bool:
	"""Return true when the region already has input/output partial mappings."""
	for mapping in brain_region.partial_mappings:
		if mapping.is_region_input == is_input:
			return true
	return false
	
	# Note: process_brain_region_io_updates() will trigger per-region visualization refresh.


## {circuit id: its two port lists}. FEAGI marks ports again when areas change circuit, so they are compared before and after.
func read_ports() -> Dictionary:
	if not FeagiCore.requests.changes.active:
		return {}
	var output: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
	var summary: Dictionary = output.decode_response_as_dict() if output.success else {}
	var ports: Dictionary = {}
	for id in summary:
		ports[id] = {
			"title": summary[id].get("title", id),
			"designated_inputs": summary[id].get("designated_inputs", []),
			"designated_outputs": summary[id].get("designated_outputs", []),
		}
	return ports


func report_port_changes(before: Dictionary) -> void:
	var after: Dictionary = await read_ports()
	if before.is_empty() or after.is_empty():
		return
	var none: Dictionary = {"designated_inputs": [], "designated_outputs": []}
	for id in after.merged(before):
		var old_ports: Dictionary = before.get(id, none)
		var new_ports: Dictionary = (after.get(id, none) as Dictionary).duplicate()
		new_ports.erase("title")
		FeagiCore.requests.changes.report_values(GenomeChangeLog.CIRCUIT, StringName(id), String(old_ports.get("title", id)), old_ports, new_ports)
