extends RefCounted
class_name CorticalAreasCache
## Stores all cortical areas available in the genome

## We need some generic signals since dropdown popups (and some others) cannot do individual reference processing
signal cortical_area_added(cortical_area: AbstractCorticalArea)
signal cortical_area_about_to_be_removed(cortical_area: AbstractCorticalArea)
signal cortical_area_mass_updated(cortical_area: AbstractCorticalArea)

## All stored cortical areas, key'd by ID string
var available_cortical_areas: Dictionary:
	get: return _available_cortical_areas

## True when [param area] is the live cache object for its ID.
## Region containment and partial mappings can keep a deleted IPU/OPU instance
## after [method remove_cortical_area]. Brain Monitor rebuild must skip those.
func has_live_instance(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	var live: Variant = _available_cortical_areas.get(area.cortical_ID)
	if live == null:
		var token := String(area.cortical_ID)
		for cache_id in _available_cortical_areas.keys():
			if String(cache_id) == token:
				live = _available_cortical_areas[cache_id]
				break
	return live != null and live == area

## When true, UI notifications for mass updates should be suppressed.
var suppress_update_notifications: bool = false

var _available_cortical_areas: Dictionary = {}

#region Add, Remove, and Edit Single Cortical Areas
## Adds a cortical area of type core by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_core_cortical_area(cortical_ID: StringName, cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, brain_region: BrainRegion, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var new_area: CoreCorticalArea = CoreCorticalArea.new(cortical_ID, cortical_name, dimensions, brain_region,  is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	_available_cortical_areas[cortical_ID] = new_area
	cortical_area_added.emit(new_area)

## Adds a cortical area of type custom by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_custom_cortical_area(cortical_ID: StringName, cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, brain_region: BrainRegion, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var classifier_role := str(FEAGI_details.get("classifier_role", ""))
	var leftover_auto_twin: bool = bool(FEAGI_details.get("scan_twin", false)) and classifier_role != "scan_twin"
	var defer_parent: bool = leftover_auto_twin
	var new_area: CustomCorticalArea = CustomCorticalArea.new(cortical_ID, cortical_name, dimensions, null if defer_parent else brain_region, is_visible)
	new_area.is_modulator_trigger = _dict_marks_modulator(FEAGI_details)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	if defer_parent:
		new_area.FEAGI_change_parent_brain_region(brain_region)
	_available_cortical_areas[cortical_ID] = new_area
	cortical_area_added.emit(new_area)

## Adds a cortical area of type IPU by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_input_cortical_area(cortical_ID: StringName, template: CorticalTemplate, device_count: int, coordinates_3D: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var new_area: IPUCorticalArea = IPUCorticalArea.create_from_template(cortical_ID, template, device_count, is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	_available_cortical_areas[cortical_ID] = new_area
	print("FEAGI CACHE: Added input cortical area %s" % cortical_ID)
	cortical_area_added.emit(new_area)

## Adds a cortical area of type IPU (without a template) by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_input_cortical_area_without_template(cortical_ID: StringName, cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var new_area: IPUCorticalArea = IPUCorticalArea.new(cortical_ID, cortical_name, dimensions, is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	_available_cortical_areas[cortical_ID] = new_area
	print("FEAGI CACHE: Added input cortical area %s" % cortical_ID)
	cortical_area_added.emit(new_area)

## Adds a cortical area of type OPU by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_output_cortical_area(cortical_ID: StringName, template: CorticalTemplate, device_count: int, coordinates_3D: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var new_area: OPUCorticalArea = OPUCorticalArea.create_from_template(cortical_ID, template, device_count, is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	_available_cortical_areas[cortical_ID] = new_area
	cortical_area_added.emit(new_area)

## Adds a cortical area of type OPU (without a template) by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_output_cortical_area_without_template(cortical_ID: StringName, cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	var new_area: OPUCorticalArea = OPUCorticalArea.new(cortical_ID, cortical_name, dimensions, is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	_available_cortical_areas[cortical_ID] = new_area
	cortical_area_added.emit(new_area)

## Adds a cortical area of type memory by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_add_memory_cortical_area(cortical_ID: StringName, cortical_name: StringName, coordinates_3D: Vector3i, dimensions: Vector3i, is_coordinate_2D_defined: bool, coordinates_2D: Vector2i, brain_region: BrainRegion, FEAGI_details: Dictionary = {}, is_visible: bool = true) -> void:
	# Apply details before region registration so classifier internals are marked before BM/CB spawn.
	var new_area: MemoryCorticalArea = MemoryCorticalArea.new(cortical_ID, cortical_name, dimensions, null, is_visible)
	new_area.FEAGI_change_coordinates_3D(coordinates_3D)
	if is_coordinate_2D_defined:
		new_area.FEAGI_change_coordinates_2D(coordinates_2D)
	new_area.FEAGI_apply_detail_dictionary(FEAGI_details)
	new_area.FEAGI_change_parent_brain_region(brain_region)
	_available_cortical_areas[cortical_ID] = new_area
	print("FEAGI CACHE: Added memory cortical area %s" % cortical_ID)
	cortical_area_added.emit(new_area)

## Helper function to safely convert dimensions data that might be Array or Dictionary
func _safe_convert_to_vector3i(data: Variant, field_name: String = "") -> Vector3i:
	if data is Array:
		return FEAGIUtils.array_to_vector3i(data)
	elif data is Dictionary:
		var dict_data: Dictionary = data as Dictionary
		# Handle common dictionary formats for 3D coordinates
		if dict_data.has("x") and dict_data.has("y") and dict_data.has("z"):
			return Vector3i(int(dict_data["x"]), int(dict_data["y"]), int(dict_data["z"]))
		elif dict_data.has("width") and dict_data.has("height") and dict_data.has("depth"):
			return Vector3i(int(dict_data["width"]), int(dict_data["height"]), int(dict_data["depth"]))
		else:
			push_error("FEAGI CACHE: Unsupported dictionary format for %s: %s" % [field_name, str(dict_data)])
			return Vector3i(1, 1, 1)  # Default fallback
	else:
		push_error("FEAGI CACHE: Unsupported data type for %s: %s" % [field_name, str(type_string(typeof(data)))])
		return Vector3i(1, 1, 1)  # Default fallback

## Helper function to safely convert 2D coordinate data that might be Array or Dictionary  
func _safe_convert_to_vector2i(data: Variant, field_name: String = "") -> Vector2i:
	if data is Array:
		return FEAGIUtils.array_to_vector2i(data)
	elif data is Dictionary:
		var dict_data: Dictionary = data as Dictionary
		# Handle common dictionary formats for 2D coordinates
		if dict_data.has("x") and dict_data.has("y"):
			return Vector2i(int(dict_data["x"]), int(dict_data["y"]))
		elif dict_data.has("width") and dict_data.has("height"):
			return Vector2i(int(dict_data["width"]), int(dict_data["height"]))
		else:
			push_error("FEAGI CACHE: Unsupported dictionary format for %s: %s" % [field_name, str(dict_data)])
			return Vector2i(0, 0)  # Default fallback
	else:
		push_error("FEAGI CACHE: Unsupported data type for %s: %s" % [field_name, str(type_string(typeof(data)))])
		return Vector2i(0, 0)  # Default fallback

## True when FEAGI labels the area a modulator trigger via cortical_group or area_type (case-insensitive).
static func _dict_marks_modulator(feagi_dictionary: Dictionary) -> bool:
	for key in ["cortical_group", "area_type"]:
		if feagi_dictionary.get(key) != null and String(feagi_dictionary[key]).strip_edges().to_upper() == "MODULATOR":
			return true
	return false

## Adds a cortical area as per the FEAGI dictionary. Skips over any templates for IPU and OPU and directly creates the object
func FEAGI_add_cortical_area_from_dict(feagi_dictionary: Dictionary, brain_region: BrainRegion, override_cortical_ID: StringName = "") -> void:
	if override_cortical_ID != &"":
		# Some dictionary responses do not include the ID. This allows adding it if that is the case
		feagi_dictionary["cortical_id"] = override_cortical_ID
	
	var debug_cortical_id = feagi_dictionary.get("cortical_id", "UNKNOWN_ID")
	# Parse cortical type
	# NEW: Use cortical_type field from Rust API if available (preferred)
	var type: AbstractCorticalArea.CORTICAL_AREA_TYPE
	if "cortical_type" in feagi_dictionary:
		# Use new explicit cortical_type field from Rust (normalize for safety)
		# NOTE: Some FEAGI versions may send "MEMORY"/"Memory" etc. BV expects stable types.
		var cortical_type_str := String(feagi_dictionary["cortical_type"]).strip_edges().to_lower()
		match cortical_type_str:
			"memory":
				type = AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY
			"sensory":
				type = AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
			"motor":
				type = AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
			"core":
				type = AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE
			_:
				# The group says input or output whatever the type word is ("sensory"/"motor", "ipu"/"opu")
				match str(feagi_dictionary.get("cortical_group", "")).strip_edges().to_upper():
					"IPU":
						type = AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
					"OPU":
						type = AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
					_:
						type = AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM
	else:
		# Fallback: Use cortical_group (API field name for category: IPU/OPU/CORE/etc)
		type = AbstractCorticalArea.cortical_type_str_to_type(feagi_dictionary["cortical_group"])
		var subtype: StringName = ""
		if "cortical_sub_group" in feagi_dictionary:
			subtype = feagi_dictionary["cortical_sub_group"]
		if type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM and subtype == "MEMORY":
			type = AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY

	# FEAGI sends modulator trigger areas with cortical_type "custom" but group/area_type "MODULATOR".
	if _dict_marks_modulator(feagi_dictionary):
		type = AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR
	
	var subtype: StringName = ""
	if "cortical_sub_group" in feagi_dictionary:
		subtype = feagi_dictionary["cortical_sub_group"]

	# NEW: Parse FeagiCorticalType from API if available
	var feagi_cortical_type: FeagiCorticalType = null
	if "cortical_type_info" in feagi_dictionary:
		feagi_cortical_type = FeagiCorticalTypeFactory.from_api_dict(feagi_dictionary["cortical_type_info"])
	# Store it in the dictionary for later use by the area
	if feagi_cortical_type != null:
		feagi_dictionary["_feagi_cortical_type"] = feagi_cortical_type
	
	var cortical_ID: StringName = feagi_dictionary["cortical_id"]
	var name: StringName = feagi_dictionary["cortical_name"]
	var visibility: bool = true
	if "visible" in feagi_dictionary.keys():
		visibility = feagi_dictionary["visible"]
	var dimensions: Vector3i = _safe_convert_to_vector3i(feagi_dictionary["cortical_dimensions"], "cortical_dimensions")
	# Memory cortical areas are represented as a special animated object and are invariant in FEAGI:
	# they should always be 1x1x1 in voxel-space.
	# Enforce this here so BV renderers and fast-path registration do not end up with zero dimensions.
	if type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		if dimensions != Vector3i(1, 1, 1):
			print("DEBUG [%s]: Overriding MEMORY dimensions %s -> (1,1,1)" % [debug_cortical_id, str(dimensions)])
		dimensions = Vector3i(1, 1, 1)
	var position_3D: Vector3i = _safe_convert_to_vector3i(feagi_dictionary["coordinates_3d"], "coordinates_3d")
	var position_2D: Vector2i = Vector2i(0,0)
	var position_2D_defined: bool = false
	if "coordinates_2d" in feagi_dictionary.keys():
		var coords_2d_data = feagi_dictionary["coordinates_2d"]
		# Handle both array and dictionary formats for checking if coordinates are defined
		if coords_2d_data is Array:
			position_2D_defined = coords_2d_data[0] != null
		elif coords_2d_data is Dictionary:
			# If it's a dictionary, assume coordinates are defined unless explicitly null
			position_2D_defined = coords_2d_data != null and coords_2d_data.size() > 0
		else:
			position_2D_defined = coords_2d_data != null
			
		if position_2D_defined:
			position_2D = _safe_convert_to_vector2i(coords_2d_data, "coordinates_2d")

	match type:
		AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE:
			FEAGI_add_core_cortical_area(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, brain_region, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM:
			FEAGI_add_custom_cortical_area(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, brain_region, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
			FEAGI_add_custom_cortical_area(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, brain_region, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.INTERCONNECT:
			FEAGI_add_custom_cortical_area(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, brain_region, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
			if !brain_region.is_root_region():
				push_warning("FEAGI CACHE: Cannot create an IPU in a non root region! This will be ignored and location be set as the root region!")
			FEAGI_add_input_cortical_area_without_template(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
			if !brain_region.is_root_region():
				push_warning("FEAGI CACHE: Cannot create an OPU in a non root region! This will be ignored and location be set as the root region!")
			FEAGI_add_output_cortical_area_without_template(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, feagi_dictionary, visibility)
		AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
			FEAGI_add_memory_cortical_area(cortical_ID, name, position_3D, dimensions, position_2D_defined, position_2D, brain_region, feagi_dictionary, visibility)
		_:
			push_error("FEAGI CACHE: Unable to spawn cortical area of unknown type %s! Skipping!" % type)

## Updates a cortical area by ID and emits a signal that this was done. Should only be called from FEAGI!
func FEAGI_update_cortical_area_from_dict(all_cortical_area_properties: Dictionary) -> void:
	if "cortical_id" not in all_cortical_area_properties.keys():
		push_error("No Cortical Area ID defined in input Dict to update! Skipping!")
		return
	
	if all_cortical_area_properties["cortical_id"] not in _available_cortical_areas.keys():
		push_error("No Cortical Area by ID of %s to update! Skipping!" % all_cortical_area_properties["cortical_id"])
		return
	
	var changing_ID: StringName = all_cortical_area_properties["cortical_id"]
	# print("FEAGI CACHE: Updating cortical area %s" % changing_ID)
	
	_available_cortical_areas[changing_ID].FEAGI_apply_full_dictionary(all_cortical_area_properties)
	cortical_area_mass_updated.emit(_available_cortical_areas[changing_ID])

## Remap a cortical area ID in cache (used when FEAGI changes cortical ID).
func FEAGI_update_cortical_area_id(old_id: StringName, new_id: StringName) -> void:
	if old_id == new_id:
		return
	if old_id not in _available_cortical_areas.keys():
		push_error("FEAGI CACHE: Unable to remap missing cortical area %s" % old_id)
		return
	if new_id in _available_cortical_areas.keys():
		push_error("FEAGI CACHE: Cannot remap cortical area to existing ID %s" % new_id)
		return
	var area: AbstractCorticalArea = _available_cortical_areas[old_id]
	_available_cortical_areas.erase(old_id)
	area.FEAGI_update_genome_id(new_id)
	_available_cortical_areas[new_id] = area

## Returns the memory area that lists [param area] as its replay twin, or null.
## FEAGI recreates a twin from the inbound mapping into its memory area, so the twin cannot be deleted alone.
func find_memory_area_for_twin(area: AbstractCorticalArea) -> AbstractCorticalArea:
	if area == null:
		return null
	for candidate: AbstractCorticalArea in _available_cortical_areas.values():
		if candidate != area and area.cortical_ID in candidate.memory_twin_ids():
			return candidate
	return null


## Removes a cortical area by ID and emits a signal that this was done. Should only be called from FEAGI!
func remove_cortical_area(removed_cortical_ID: StringName) -> void:
	if removed_cortical_ID not in _available_cortical_areas.keys():
		push_error("Attempted to remove cortical area " + removed_cortical_ID + " when already non existant in cache")
		return
	var removed_area: AbstractCorticalArea = _available_cortical_areas[removed_cortical_ID]
	removed_area.FEAGI_delete_cortical_area()
	cortical_area_about_to_be_removed.emit(removed_area)
	print("FEAGI CACHE: 🗑️ Removing individual cortical area %s (called from: %s)" % [removed_cortical_ID, get_stack()[1].source])
	_available_cortical_areas.erase(removed_cortical_ID)
	_disconnect_all_signals(removed_area)

## Drops every connection on every signal of a removed area, so a stale object (FEAGI may recreate the
## same ID as a new object) can never call back into subscribers. Call only after the last emit.
static func _disconnect_all_signals(area: Object) -> void:
	if area == null or not is_instance_valid(area):
		return
	for signal_info: Dictionary in area.get_signal_list():
		var signal_name: StringName = signal_info["name"]
		for connection: Dictionary in area.get_signal_connection_list(signal_name):
			var callable: Callable = connection["callable"]
			if area.is_connected(signal_name, callable):
				area.disconnect(signal_name, callable)
	
#endregion

#region Mass Operations

## Called by [FEAGICLocalCache] upon reloading genome
func FEAGI_load_all_cortical_areas(area_summary_data: Dictionary, area_ID_to_region_ID_mapping : Dictionary) -> void:
	for cortical_area_ID in area_summary_data.keys():
		var area_JSON_summary: Dictionary = area_summary_data[cortical_area_ID]
		
		var area_parent_region_ID: StringName
		
		# Modern: Get parent_region_id directly from cortical area JSON (UUID-based RegionIDs)
		if "parent_region_id" in area_JSON_summary and area_JSON_summary["parent_region_id"] != null:
			area_parent_region_ID = area_JSON_summary["parent_region_id"]
		# Legacy: Try mapping from brain regions (old FEAGI versions)
		elif cortical_area_ID in area_ID_to_region_ID_mapping.keys():
			area_parent_region_ID = area_ID_to_region_ID_mapping[cortical_area_ID]
		# Fallback: core, IPU, and OPU with no parent belong in root. Custom and memory do not.
		else:
			if not AbstractCorticalArea.summary_may_join_root(area_JSON_summary):
				push_error("CORE CACHE: Area %s has no parent region and cannot join root" % cortical_area_ID)
				continue
			var root_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
			if root_region == null:
				push_error("CORE CACHE: Cannot find root region for area %s! Skipping!" % cortical_area_ID)
				continue
			area_parent_region_ID = root_region.region_ID
		
		# Verify parent region exists
		if !(area_parent_region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions):
			push_error("CORE CACHE: Unknown parent region %s for area %s! Skipping creating this cortical area!" % [area_parent_region_ID, cortical_area_ID] )
			continue
		
		var area_parent_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[area_parent_region_ID]
		FEAGI_add_cortical_area_from_dict(area_JSON_summary, area_parent_region, cortical_area_ID)


## Applies mass update of 2d locations to cortical areas. Only call from FEAGI
func FEAGI_mass_update_2D_positions(IDs_to_locations: Dictionary) -> void:
	for cortical in IDs_to_locations.keys():
		if cortical == null:
			push_error("Unable to update position of %s null cortical area!")
			continue
		if !(cortical.cortical_ID in _available_cortical_areas.keys()):
			push_error("Unable to update position of %s due to this cortical area missing in cache" % cortical.cortical_ID)
			continue
		cortical.coordinates_2D = IDs_to_locations[cortical]

## Removes all cached cortical areas (and their connections). Should only be called during a reset
func FEAGI_hard_wipe_available_cortical_areas():
	var area_count = _available_cortical_areas.size()
	var area_names = _available_cortical_areas.keys()
	var wiped: Array = _available_cortical_areas.values()
	for area: AbstractCorticalArea in wiped:
		area.FEAGI_delete_cortical_area()
		cortical_area_about_to_be_removed.emit(area)
	_available_cortical_areas = {}
	for area: AbstractCorticalArea in wiped:
		_disconnect_all_signals(area)

## Sets all cortical areas in the list as visible, and all those not as not visible (in terms of activity rendering)
func FEAGI_set_invisible_cortical_areas(invisible_areas: Array[AbstractCorticalArea]) -> void:
	var cached_areas: Array[AbstractCorticalArea] = []
	cached_areas.assign(_available_cortical_areas.values())
	for area in cached_areas:
		area.FEAGI_set_cortical_visibility(!(area in invisible_areas))

	
#endregion

#region Queries

## Returns an array of cortical areas whose name contains a given substring
## WARNING: Do NOT use this for backend data operations, this is better suited for UI name filtering operations
func search_for_available_cortical_areas_by_name(search_term: StringName) -> Array[AbstractCorticalArea]:
	var lowercase_search: StringName = search_term.to_lower()
	var output: Array[AbstractCorticalArea] = []
	for cortical_area in _available_cortical_areas.values():
		if cortical_area.name.to_lower().contains(lowercase_search):
			output.append(cortical_area)
	return output

## Returns an array of cortical areas of given cortical type
func search_for_available_cortical_areas_by_type(searching_cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> Array[AbstractCorticalArea]:
	var output: Array[AbstractCorticalArea] = []
	for cortical_area in _available_cortical_areas.values():
		if cortical_area.cortical_type == searching_cortical_type:
			output.append(cortical_area)
	return output

## Returns an array of all the names of the cortical areas
func get_all_cortical_area_names() -> Array[StringName]:
	var output: Array[StringName] = []
	for cortical_area in _available_cortical_areas.values():
		output.append(cortical_area.cortical_ID)
	return output

## Returns true if a cortical area exists with a given name (NOT ID)
func exist_cortical_area_of_name(searching_name: StringName) -> bool:
	for cortical_area in _available_cortical_areas.values():
		if cortical_area.friendly_name.to_lower() == searching_name.to_lower():
			return true
	return false
#endregion

## Given an array of IDs, return the array of [AbstractCorticalArea] objects
func arr_of_IDs_to_arr_of_area(IDs: Array[StringName]) -> Array[AbstractCorticalArea]:
	var output: Array[AbstractCorticalArea] = []
	for ID in IDs:
		if !(ID in _available_cortical_areas.keys()):
			push_error("CORE CACHE: Unable to find cortical of ID %s! Skipping!" % ID)
			continue
		output.append(_available_cortical_areas[ID])
	return output

## Returns the [AbstractCorticalArea] if the given ID exists, otherwise returns null
func try_to_get_cortical_area_by_ID(ID: StringName) -> AbstractCorticalArea:
	if ID in _available_cortical_areas:
		return _available_cortical_areas[ID]
	else:
		return null

func invert_selection(selected: Array[AbstractCorticalArea]) -> Array[AbstractCorticalArea]:
	var output: Array[AbstractCorticalArea]
	output.assign(_available_cortical_areas.values())
	var search: int
	while len(selected) > 0:
		search = output.find(selected.pop_front())
		if search != -1:
			output.remove_at(search)
	return output

#region Internal




#endregion
