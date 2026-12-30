extends FEAGIRequestGroup
class_name CircuitRequests
## Making, changing, moving and deleting circuits.


## Fetches the regions summary (members, inputs, outputs) without reloading the entire genome
func get_regions_summary() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var region_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_region_regionsMembers)
	var region_data: FeagiRequestOutput = await _call_feagi(region_request)
	_return_if_HTTP_failed_and_automatically_handle(region_data)
	return region_data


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
		elif genome_object is BrainRegion:
			# Brain regions: Use /v1/region/relocate_members endpoint  
			var brain_region = genome_object as BrainRegion
			brain_regions_to_move[brain_region] = new_position
		else:
			push_warning("FEAGI Requests: Unknown genome object type for movement: %s" % genome_object.get_class())
	
	var final_result: FeagiRequestOutput
	
	# Handle cortical areas (use cortical area properties API - CORRECT!)
	if cortical_areas_to_move.size() > 0:
		
		# Build properties dictionary with coordinate_2d for each cortical area
		var properties = {}
		for cortical_area in cortical_areas_to_move:
			var new_coords = cortical_area_positions[cortical_area]
			properties[cortical_area.cortical_ID] = {"coordinate_2d": FEAGIUtils.vector2i_to_array(new_coords)}
		
		# Use the existing update_cortical_areas function logic but with coordinate updates
		properties["cortical_id_list"] = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas_to_move)
		var cortical_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, properties)
		
		final_result = await _call_feagi(cortical_request)
		
		if _return_if_HTTP_failed_and_automatically_handle(final_result):
			push_error("FEAGI Requests: Unable to move %d cortical areas using cortical_area API!" % cortical_areas_to_move.size())
			return final_result
		
		
		# Update local cache for cortical areas
		for cortical_area in cortical_areas_to_move:
			var movement_dict = {cortical_area: cortical_area_positions[cortical_area]}
			FeagiCore.feagi_local_cache.FEAGI_mass_update_2D_positions(movement_dict)
	
	# Handle brain regions (use region relocate_members API - may be correct for regions)
	if brain_regions_to_move.size() > 0:
		
		var region_dict_to_send: Dictionary = {}
		for brain_region in brain_regions_to_move.keys():
			region_dict_to_send[(brain_region as BrainRegion).region_ID] = {"coordinate_2d": FEAGIUtils.vector2i_to_array(brain_regions_to_move[brain_region])}
		
		if FeagiCore.network.feagi_protocol == FEAGINetworking.FEAGI_PROTOCOL.ZENOH:
			# The new core takes the regions in a named field, the older one takes them bare
			region_dict_to_send = {"regions": region_dict_to_send}
		
		var region_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_relocate_members, region_dict_to_send)
		
		var region_result: FeagiRequestOutput = await _call_feagi(region_request)
		
		if _return_if_HTTP_failed_and_automatically_handle(region_result):
			push_error("FEAGI Requests: Unable to move %d brain regions!" % brain_regions_to_move.size())
			return region_result
			
		
		# Update local cache for brain regions
		FeagiCore.feagi_local_cache.FEAGI_mass_update_2D_positions(brain_regions_to_move)
		final_result = region_result
	
	return final_result


## Used by the user to create regions
func create_region(parent_region: BrainRegion, region_internals: Array[GenomeObject], region_name: StringName, coords_2D: Vector2i, coords_3D: Vector3i, region_id: StringName = &"", open_tab: bool = true) -> FeagiRequestOutput:
	# Clean region creation without fallbacks
	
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
	FeagiCore.requests.changes.begin("creation of circuit %s" % region_name) # from here on Ctrl+Z means this circuit and waits for it
	var members_before: Dictionary = _parents_of(region_internals)
	var ports_before: Dictionary = await FeagiCore.requests.ports.read_ports()
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_region_region, dict_to_send)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create region of name %s!" % region_name)
		FeagiCore.requests.changes.end()
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("region_id") is String:
		FeagiCore.requests.changes.end()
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
	
	var new_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[response["region_id"]]
	if new_region:
		# Refresh the region cache to establish any synthetic I/O mappings
		FeagiCore.feagi_local_cache._refresh_single_brain_region_cache(new_region)
		
		# NOW emit the region_added signal after all cache data is loaded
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
	
	await CircuitBuilder.place_new_members(parent_region, [new_region])
	FeagiCore.requests.changes.report("", {"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": StringName(response["region_id"]), "before": null, "after": circuit_definition(new_region)})
	if not region_internals.is_empty(): # the circuits they came from have other inputs and outputs now
		await FeagiCore.requests.ports.refresh_ports()
	_report_membership(members_before, new_region)
	await FeagiCore.requests.ports.report_port_changes(ports_before)
	FeagiCore.requests.changes.end()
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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create region of name %s!" % brain_region.friendly_name)
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_edit_region(brain_region, region_name, region_description, parent_region, coords_2D, coords_3D)
	var renames: bool = before["title"] != String(region_name) and brain_region.is_classifier_circuit and not BV.UI.undo.position_history_busy # undo has the parts itself
	if renames:
		FeagiCore.requests.changes.begin("change of classifier %s" % before["title"])
	FeagiCore.requests.changes.report_values(GenomeChangeLog.CIRCUIT, brain_region.region_ID, before["title"], before, {
		"title": String(region_name),
		"description": String(region_description),
		"coordinates_2d": dict_to_send["coordinate_2d"],
		"coordinates_3d": dict_to_send["coordinate_3d"],
	})
	if renames:
		await _rename_classifier_parts(brain_region, before["title"], String(region_name))
		FeagiCore.requests.changes.end()
	return FEAGI_response_data


## The areas and modulators FEAGI made for a classifier have its name in theirs: "sorter error". A new name alone does not make them forget anything.
func _rename_classifier_parts(circuit: BrainRegion, old_name: String, new_name: String) -> void:
	var was_paused: bool = BV.UI.news.area_news_paused
	BV.UI.news.area_news_paused = true # the message about the classifier says it
	var modulators: Dictionary = await FeagiCore.requests.modulators.modulators_triggered_by(circuit.contained_cortical_areas.map(func(area: AbstractCorticalArea) -> StringName: return area.cortical_ID))
	for id: String in modulators:
		if id.begins_with(old_name + " "):
			await FeagiCore.requests.modulators.rename_modulator(id, new_name + id.trim_prefix(old_name))
	for area: AbstractCorticalArea in circuit.contained_cortical_areas.duplicate():
		var part_name := String(area.friendly_name)
		if part_name.begins_with(old_name + " ") or part_name.begins_with(old_name + "_"):
			await FeagiCore.requests.areas.update_cortical_area(area.cortical_ID, {"cortical_name": new_name + part_name.trim_prefix(old_name)})
	BV.UI.news.area_news_paused = was_paused


func move_objects_to_region(target_region: BrainRegion, objects_to_move: Array[GenomeObject]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		BV.NOTIF.add_notification("Cannot move objects: Not connected to FEAGI", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !target_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		var error_msg = "Cannot move objects: Target region '%s' does not exist!" % target_region.friendly_name
		BV.NOTIF.add_notification(error_msg, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return FeagiRequestOutput.requirement_fail("INVALID_REGION_ID")
	if FeagiCore.requests.changes.active:
		var inside: Array[GenomeObject] = objects_to_move
		objects_to_move = []
		objects_to_move.assign(inside.filter(func(object: GenomeObject) -> bool: return object.current_parent_region != target_region))
		if objects_to_move.is_empty() and not inside.is_empty():
			var where: String = "not in a circuit" if target_region.is_root_region() else "already in %s" % target_region.friendly_name
			BV.NOTIF.add_notification("%s is %s." % [inside[0].friendly_name, where] if inside.size() == 1 else "These %d are %s." % [inside.size(), where])
			return FeagiRequestOutput.requirement_fail("ALREADY_THERE")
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
	
	FeagiCore.requests.changes.begin("move out of its circuit" if target_region.is_root_region() else "move into circuit %s" % target_region.friendly_name)
	var opened: Array[Dictionary] = []
	var refused: FeagiRequestOutput = await FeagiCore.requests.ports.open_ports(PortRequests.ports_to_leave(objects_to_move, target_region), opened)
	if refused != null:
		_say_not_moved(target_region, refused)
		FeagiCore.requests.changes.end()
		return refused
	var members_before: Dictionary = _parents_of(objects_to_move)
	var ports_before: Dictionary = await FeagiCore.requests.ports.read_ports()
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		await FeagiCore.requests.ports.close_ports(opened)
		_say_not_moved(target_region, FEAGI_response_data)
		FeagiCore.requests.changes.end()
		return FEAGI_response_data
	
	# Parse the response to get updated region data
	var response_dict = FEAGI_response_data.decode_response_as_dict()
	
	# Update local cache for moved objects
	ConnectionChain.hold()
	for object in objects_to_move:
		object.FEAGI_change_parent_brain_region(target_region)
	ConnectionChain.release()
	
	# CRITICAL: Force I/O refresh for destination region
	FeagiCore.requests.ports.force_io_refresh.call_deferred(target_region.region_ID)
	var left_behind: Dictionary = {} # where they came from has other inputs and outputs now too
	for region_id in members_before.values():
		left_behind[StringName(region_id)] = true
	left_behind.erase(target_region.region_ID)
	for object in objects_to_move:
		if object is BrainRegion: # its plate now stands in another view
			left_behind[(object as BrainRegion).region_ID] = true
	for region_id in left_behind:
		FeagiCore.requests.ports.force_io_refresh.call_deferred(region_id)
	
	if FeagiCore.requests.changes.active: # undo and redo have a message of their own
		var what: String = String(objects_to_move[0].friendly_name) if objects_to_move.size() == 1 else "%d items" % objects_to_move.size()
		BV.NOTIF.add_notification("Moved %s out of its circuit." % what if target_region.is_root_region() else "Moved %s into %s." % [what, target_region.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
	_report_membership(members_before, target_region)
	await FeagiCore.requests.ports.report_port_changes(ports_before)
	FeagiCore.requests.changes.end()
	return FEAGI_response_data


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
	var definition: Dictionary = circuit_definition(deleting_region)
	var parent_region: BrainRegion = deleting_region.current_parent_region
	FeagiCore.requests.changes.begin("deletion of circuit %s" % definition["title"])
	var ports_before: Dictionary = await FeagiCore.requests.ports.read_ports()
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete region of name %s!" % deleting_region.friendly_name)
		FeagiCore.requests.changes.end()
		return FEAGI_response_data
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_remove_region_and_raise_internals(deleting_region)
	_report_membership(members_before, parent_region)
	FeagiCore.requests.changes.report("", {"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": StringName(dict_to_send["id"]), "before": definition, "after": null})
	await FeagiCore.requests.ports.report_port_changes(ports_before)
	await _move_clear(GenomeObject.filter_cortical_areas(members), parent_region)
	FeagiCore.requests.changes.end()
	return FEAGI_response_data


## Areas that came out of a deleted circuit keep their places, unless they would stand in other areas of [param parent].
## Then they go to the right of those, all together. Undo and redo bring back the places from before by themselves.
func _move_clear(areas: Array[AbstractCorticalArea], parent: BrainRegion) -> void:
	if not FeagiCore.requests.changes.active or areas.is_empty() or parent == null:
		return
	var others: Array = parent.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return area not in areas)
	var steps := places_clear_of(areas.map(_box_of), others.map(_box_of))
	if steps == 0:
		return
	if BV != null and BV.UI != null:
		BV.UI.news.area_news_paused = true # one message, about the circuit, is enough
	for area in areas:
		await FeagiCore.requests.areas.update_cortical_area(area.cortical_ID, {"coordinates_3d": FEAGIUtils.vector3i_to_array(area.coordinates_3D + Vector3i(steps, 0, 0))})
	if BV != null and BV.UI != null:
		BV.UI.news.area_news_paused = false
		BV.UI.news.show_new_areas(AbstractCorticalArea.cortical_area_array_to_ID_array(areas))


## FEAGI puts the replay twin beside its source, also when the twin of another memory stands there.
func move_twin_clear(known_areas: Array) -> void:
	for id: StringName in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		if id in known_areas:
			continue
		var twin: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id]
		var others: Array = twin.current_parent_region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return area != twin) if twin.current_parent_region != null else []
		var steps := places_clear_of([_box_of(twin)], others.map(_box_of))
		if steps > 0:
			FeagiCore.requests.changes.pause() # part of connecting
			await FeagiCore.requests.areas.update_cortical_area(id, {"coordinates_3d": FEAGIUtils.vector3i_to_array(twin.coordinates_3D + Vector3i(steps, 0, 0))})
			FeagiCore.requests.changes.resume()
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
	FEAGI_request.http_timeout = APIRequestWorkerDefinition.CIRCUIT_TIMEOUT_SECONDS

	# FEAGI goes through a list of the members. A memory or a source of one takes its replay twin along, and then FEAGI stops
	# because it does not find the twin, with half of the circuit gone. The next time the twin is not on the list.
	var regions_deepest_first: Array[BrainRegion] = []
	collect_regions_deepest_first(deleting_region, regions_deepest_first)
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
	var removes_classifiers: bool = regions_deepest_first.any(func(region: BrainRegion) -> bool: return not region.contained_classifiers.is_empty())
	for region in regions_deepest_first:
		for area in region.contained_cortical_areas.duplicate():
			FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(area)
		FeagiCore.feagi_local_cache.brain_regions.FEAGI_remove_emptied_region(region)
	await FeagiCore.requests.areas.synchronize_cache_after_cortical_delete()
	if removes_classifiers: # FEAGI removed them with their circuit
		await FeagiCore.feagi_local_cache.refresh_classifiers_from_feagi()
	return FEAGI_response_data


## Post-order walk: descendants are appended before their parent.
func collect_regions_deepest_first(region: BrainRegion, out: Array[BrainRegion]) -> void:
	for child in region.contained_regions.duplicate():
		collect_regions_deepest_first(child, out)
	out.append(region)

	
	
	


func _say_not_moved(target_region: BrainRegion, output: FeagiRequestOutput) -> void:
	BV.NOTIF.add_notification("Nothing was moved to %s. %s" % [target_region.friendly_name, _why_refused(output)], NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)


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
		FeagiCore.requests.changes.report("", {"kind": GenomeChangeLog.MEMBERSHIP, "id": target.region_ID, "before": before, "after": after})


static func circuit_definition(region: BrainRegion) -> Dictionary:
	return {
		"title": String(region.friendly_name),
		"description": String(region.description),
		"parent_region_id": String(region.current_parent_region.region_ID),
		"coordinates_2d": FEAGIUtils.vector2i_to_array(region.coordinates_2D),
		"coordinates_3d": FEAGIUtils.vector3i_to_array(region.coordinates_3D),
	}
