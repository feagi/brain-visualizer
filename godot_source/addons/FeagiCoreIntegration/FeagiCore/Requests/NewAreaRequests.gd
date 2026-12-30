extends FEAGIRequestGroup
class_name NewAreaRequests
## Making areas: custom, memory, input and output ones, and copies.


## Global flag to prevent region frame refresh during active clone operations
static var clone_operation_in_progress: bool = false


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
	
	if not FeagiCore.requests.areas.has_room(dimensions.x * dimensions.y * dimensions.z):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	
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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create custom cortical area by the name of %s!" % cortical_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("cortical_id") is String:
		return _unusable_answer("The new area %s" % cortical_name)
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_custom_cortical_area( response["cortical_id"], cortical_name, coordinates_3D, dimensions, is_coordinate_2D_defined, coordinates_2D, parent_region)
	
	# Automatically fetch detailed properties for the newly created cortical area
	await FeagiCore.requests.areas.get_cortical_area(response["cortical_id"])
	await _settle_new_area(StringName(response["cortical_id"]), coordinates_3D)
	# Ensure the created area appears in the correct region's 3D view immediately
	if parent_region != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(parent_region)
		if bm != null:
			# Force-add if not present due to filter timing
			var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)
			if new_area_obj != null:
				call_add_cortical_area(bm, new_area_obj)
	await CircuitBuilder.place_new_members(parent_region, [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)])
	
	_report_areas_created(cortical_name, [response["cortical_id"]])
	return FEAGI_response_data


## FEAGI moves a new area aside when one of any circuit has the same coordinates, and it leaves PSP Max out of the genome, so
## that 0 comes back as 35 when the file is opened. Both are set right here, as part of the creation.
func _settle_new_area(id: StringName, wanted: Vector3i, first_values: Dictionary = {}) -> void:
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id, null)
	if area == null:
		return
	var fields := {"cortical_id": id}
	fields.merge(first_values)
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
	await FeagiCore.requests.areas.get_cortical_area(id)


## With these a pattern stays for good after it came back twice, as the guide says, when each return is within 100 bursts.
## FEAGI compares the threshold with the lifespan that is left, which shrinks between the returns. So the growth has to be
## larger than two waits: 100 + 2 * 250 - 200 = 400, while one return gives 350 at most.
## The window that creates a memory area starts with the same numbers.
const FIRST_MEMORY_VALUES: Dictionary = {
	"neuron_init_lifespan": 100,
	"neuron_lifespan_growth_rate": 250,
	"neuron_longterm_mem_threshold": 400,
}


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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create memory cortical area by the name of %s!" % cortical_name)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	if not response.get("cortical_id") is String:
		return _unusable_answer("The new area %s" % cortical_name)
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_memory_cortical_area( response["cortical_id"], cortical_name, coordinates_3D, dimensions, is_coordinate_2D_defined, coordinates_2D, parent_region)
	
	# Automatically fetch detailed properties for the newly created cortical area
	await FeagiCore.requests.areas.get_cortical_area(response["cortical_id"])
	await _settle_new_area(StringName(response["cortical_id"]), coordinates_3D, FIRST_MEMORY_VALUES)
	# Ensure the created area appears in the correct region's 3D view immediately
	if parent_region != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(parent_region)
		if bm != null:
			var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(response["cortical_id"], null)
			if new_area_obj != null:
				call_add_cortical_area(bm, new_area_obj)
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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to create IPU/OPU cortical area!")
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	
	# For multi-unit cortical types (e.g., Segmented Vision with 9 units), 
	# multiple cortical areas are created and returned in the response
	var unit_count: int = int(response.get("unit_count", 1))
	
	
	# Add all created areas directly to cache using the full details returned in response
	var created_cortical_ids: Array[StringName] = []
	if "areas" in response and response["areas"] is Array:
		var areas: Array = response["areas"]
		
		for area_dict in areas:
			if area_dict is Dictionary:
				var cortical_id: StringName = area_dict.get("cortical_id", "")
				if cortical_id == "":
					push_error("FEAGI REQUEST: Area in response missing cortical_id")
					continue
				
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
					await FeagiCore.requests.areas.get_cortical_area(cortical_id)
					created_cortical_ids.append(StringName(cortical_id))
		else:
			# Fallback for single unit (backward compatibility)
			await FeagiCore.requests.areas.get_cortical_area(response["cortical_id"])
			created_cortical_ids.append(StringName(response["cortical_id"]))
	
	# Ensure all created areas appear in the correct region's 3D view immediately
	# This fixes timing issues with large areas where get_cortical_area takes longer
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region != null and BV.UI != null:
		var bm: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(root_region)
		if bm != null:
			for cortical_id in created_cortical_ids:
				var new_area_obj: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id, null)
				if new_area_obj != null:
					call_add_cortical_area(bm, new_area_obj)
	
	await CircuitBuilder.place_new_members(root_region, created_cortical_ids.map(func(id: StringName) -> AbstractCorticalArea:
		return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id, null)
	))
	
	_report_areas_created(IOPU_template.cortical_name, created_cortical_ids)
	return FEAGI_response_data


## The full records of the input and output areas in [param geometry], where their unit kind and
## number are. Empty when the request fails: an unknown area counts as needed by any connected agent.
func _load_io_area_records(geometry: Dictionary) -> Dictionary:
	var ids: Array[StringName] = []
	for cortical_id in geometry.keys():
		if str((geometry[cortical_id] as Dictionary).get("cortical_group", "")).to_upper() in ["IPU", "OPU"]:
			ids.append(StringName(cortical_id))
	if ids.is_empty():
		return {}
	return await FeagiCore.requests.areas.get_cortical_area_records(ids)


## Safely call add_cortical_area on a brain monitor without static member resolution.
func call_add_cortical_area(brain_monitor: Object, area: AbstractCorticalArea) -> Variant:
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
	# Double-check network components
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_clone, dict_to_send)
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to clone cortical area %s!" % cloning_area.cortical_ID)
		return FEAGI_response_data

	# Success path: decode, refresh caches, and ensure placement under correct region
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var new_id: String = response.get("new_area_id", "")
	
	# CRITICAL: Block all region frame refresh during clone operation to prevent visualization from being freed
	clone_operation_in_progress = true
	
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
		
		await FeagiCore.requests.areas.get_cortical_area(new_id)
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
				final_area_obj.FEAGI_change_parent_brain_region(parent_region)
		
		# If the region's Brain Monitor tab exists, ensure the visualization is added immediately.
		if BV.UI and final_area_obj != null and parent_region != null:
			var target_region_id: StringName = parent_region.region_ID
			var any_bm_found: bool = false
			var all_bms: Array[UI_BrainMonitor_3DScene] = BV.UI.views.find_all_brain_monitors_in_scene_tree()
			for bm: UI_BrainMonitor_3DScene in all_bms:
				if bm == null or bm.representing_region == null:
					continue
				if bm.representing_region.region_ID != target_region_id:
					continue
				any_bm_found = true
				call_add_cortical_area(bm, final_area_obj)
			if !any_bm_found:
				print("⚠️ FEAGI REQUEST: No Brain Monitor tab found for region %s to auto-add cloned area %s" % [target_region_id, new_id])
		
		var regions_summary: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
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
						new_area_obj.FEAGI_change_parent_brain_region(target_region)
						# If the region's Brain Monitor is open, ensure the visualization is added immediately
						if BV.UI:
							var bm_target: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(target_region)
							if bm_target != null:
								call_add_cortical_area(bm_target, new_area_obj)
		# Refresh mapping cache so UI components (3D scene, Circuit Builder) see new connections
		var mapping_summary: FeagiRequestOutput = await FeagiCore.requests.mappings.get_mapping_summary()
		if mapping_summary != null and mapping_summary.success:
			var mapping_dict: Dictionary = mapping_summary.decode_response_as_dict()
			FeagiCore.feagi_local_cache.mapping_data.FEAGI_load_all_mappings(mapping_dict)
			# Proactively refresh any visible brain monitor connection visuals
			var scene_tree = Engine.get_main_loop() as SceneTree
			if scene_tree and scene_tree.root:
				var brain_monitor_scenes = scene_tree.root.find_children("*", "UI_BrainMonitor_3DScene", true, false)
				for scene in brain_monitor_scenes:
					if scene is UI_BrainMonitor_3DScene:
						(scene as UI_BrainMonitor_3DScene).lines.force_refresh_all_cortical_connections()
		
		# CRITICAL: Wait one frame for all queued signals to process while flag is still true
		await Engine.get_main_loop().process_frame
		
		# Wait ANOTHER frame to ensure ALL mapping signals are fully processed
		await Engine.get_main_loop().process_frame
		
		# Now that all data is loaded and signals processed, simply clear the flag
		# DO NOT force refresh - the visualization is already correctly positioned and functional
		clone_operation_in_progress = false
	else:
		# Ensure flag is cleared even if clone failed
		clone_operation_in_progress = false
	
	if new_id != "":
		if clone_cortical_mapping:
			await _connect_like(cloning_area, FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(new_id))
		_report_areas_created(new_name, [new_id])
	return FEAGI_response_data


## FEAGI's own copy of a memory still claims the replay twins of the original. It then refuses connections and cannot be deleted.
func _clone_memory(original: AbstractCorticalArea, new_name: StringName, position_2D: Vector2i, position_3D: Vector3i, circuit: BrainRegion, with_connections: bool) -> FeagiRequestOutput:
	var read: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(original.cortical_ID, false)
	if read.has_errored or not read.success:
		return read
	FeagiCore.requests.changes.begin("creation of %s" % new_name)
	var made: FeagiRequestOutput = await add_custom_memory_cortical_area(new_name, position_3D, original.dimensions_3D, circuit, true, position_2D)
	if made.success and not made.has_errored:
		var id := StringName(str(made.decode_response_as_dict().get("cortical_id", "")))
		FeagiCore.requests.changes.pause()
		await FeagiCore.requests.areas.update_cortical_area(id, GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(read.decode_response_as_dict())))
		FeagiCore.requests.changes.resume()
		if with_connections:
			await _connect_like(original, FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(id))
	FeagiCore.requests.changes.end()
	return made


## Gives [param copy] the connections of [param original]. Part of making the copy, so not an undo step of its own.
func _connect_like(original: AbstractCorticalArea, copy: AbstractCorticalArea) -> void:
	if copy == null:
		return
	FeagiCore.requests.changes.pause()
	FeagiCore.requests.mappings.say_if_copy_is_too_weak = true
	var refused: int = await CircuitCopy.connect_missing({original: copy})
	FeagiCore.requests.mappings.say_if_copy_is_too_weak = false
	FeagiCore.requests.changes.resume()
	if refused > 0:
		BV.NOTIF.add_notification("%d connections of %s could not be copied." % [refused, original.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


## Refresh templates for IPU/OPU generation. Note that this is technically already done on genome load
func get_cortical_templates() -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Get IPU types
	var ipu_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_ipu_types)
	var ipu_data: FeagiRequestOutput = await _call_feagi(ipu_request)
	if _return_if_HTTP_failed_and_automatically_handle(ipu_data):
		push_error("FEAGI Requests: Unable to get IPU types!")
		return ipu_data
	
	# Get OPU types
	var opu_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalAreas_opu_types)
	var opu_data: FeagiRequestOutput = await _call_feagi(opu_request)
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
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to get cortical template metadata!")
		return FEAGI_response_data
	return FEAGI_response_data


func _report_areas_created(label_name: Variant, ids: Array) -> void:
	if ids.is_empty():
		return
	BV.UI.news.show_new_areas(ids)
	FeagiCore.requests.changes.report("creation of %s" % label_name, {"kind": GenomeChangeLog.AREA_CREATED, "id": StringName(ids[0]), "before": null,
		"after": ids.map(func(id: Variant) -> String: return String(id))})
