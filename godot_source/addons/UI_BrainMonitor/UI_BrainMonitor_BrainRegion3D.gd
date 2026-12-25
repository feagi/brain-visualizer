extends Node3D
class_name UI_BrainMonitor_BrainRegion3D
## 3D visualization component for brain regions
## Creates a 3D frame with input areas on left, output areas on right

signal region_double_clicked(brain_region: BrainRegion)
signal region_hover_changed(brain_region: BrainRegion, is_hovered: bool)
## The space the circuit takes up in the scene has a new size.
signal circuit_box_changed()
signal moved() ## The circuit stands somewhere else now

const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const ExternalRegionIOLib = preload("res://addons/UI_BrainMonitor/ExternalRegionIO.gd")
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const GenomeClassifierLib = preload("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/Classifiers/GenomeClassifier.gd")
const FRAME_THICKNESS: float = 0.2
const FRAME_PADDING: Vector3 = Vector3(1.0, 1.0, 0.5)
const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
## The base each circuit stands on: how far it reaches past the plates, and how thick it is.
const CIRCUIT_BASE_MARGIN: float = 8.0
const CIRCUIT_BASE_HEIGHT: float = 8.0
const CIRCUIT_SHADOW_REACH: float = 45.0
const FULL_BASE_SIDE: float = 200.0 ## A circuit with a footprint this wide has the base and the shadow above. Smaller ones have less.
const IO_BASE_HEIGHT: float = 4.0 ## Devices and Unused: their plates are at one height, so their bases are as thick as each other
const INPUT_OUTPUT_SPACING: float = 2.0
const CORTICAL_AREA_SPACING: float = 1.5

# IO Plate Configuration Variables - easily tunable
const AREA_BUFFER_DISTANCE: float = 8.0      # Distance between cortical areas on same plate
const PLATE_SIDE_MARGIN: float = 2.0         # Margin on left/right sides of plate  
const PLATE_FRONT_BACK_MARGIN: float = 2.0   # Margin on front/back of plate
const PLATE_HEIGHT: float = 1.0              # Constant height of all plates
const PLATE_GAP: float = 1.0                 # Gap between input and output plates
const AREA_ABOVE_PLATE_GAP: float = 3.0      # Gap between plate top and area bottom
const PLACEHOLDER_PLATE_SIZE: Vector3 = Vector3(5.0, 1.0, 5.0)  # Size for empty plate placeholders
const PLATE_COLOR_INPUT: Color = SceneStyle.INPUT_COLOR
const PLATE_COLOR_OUTPUT: Color = SceneStyle.OUTPUT_COLOR
const PLATE_COLOR_BASE: Color = SceneStyle.BASE_COLOR
const PLATE_LABEL_Y_OFFSET: float = 0.6
const PLATE_LABEL_Z_OFFSET: float = 0.6
const PLATE_BORDER_THICKNESS: float = 0.12
const PLATE_BORDER_HEIGHT: float = 0.14
## Region title (RegionNameLabel) sits this far below the mother/bezel center on Y, plus an extra drop (matches preview gizmo math).
const REGION_NAME_LABEL_OFFSET_BELOW_BEZEL_CENTER: float = 2.0
const REGION_NAME_LABEL_EXTRA_LOWER_Y: float = 5.0
## Extra pixels around the on-screen title so clicks match the visible fixed-size text.
const REGION_TITLE_SCREEN_HIT_PAD_PX: float = 8.0
## View-depth of the title pick volume. X/Y stay on the glyph box, not the billboard cube.
const REGION_TITLE_CLICK_DEPTH: float = 0.2
## The line with the input and output counts, against the size of the name.
const TITLE_COUNT_SCALE: float = 0.62
const TITLE_GAP_FONT_PX: float = 6.0
const DESCRIPTION_HOVER_DELAY_SEC: float = 0.45
const EXTERNAL_IO_LABEL_TEXT: String = "External Connections"

var representing_region: BrainRegion:
	get: return _representing_region

var _representing_region: BrainRegion
var _frame_container: Node3D
var _frame_collision: StaticBody3D
var _input_areas_container: Node3D
var _enable_large_box_logging: bool = false # Debug toggle to avoid log spam
var _output_areas_container: Node3D
var _region_name_label: Label3D
var _description_hover_label: Label3D
var _description_hover_timer: Timer
var _description_hover_pending: String = ""
var _cortical_area_visualizations: Dictionary[StringName, UI_BrainMonitor_CorticalArea] = {}
## Outputs-plate copy of each both-way area. The 3D scene owns these nodes (it creates and frees them).
## Untyped so a freed node cannot throw on read.
var _cortical_area_twin_visualizations: Dictionary = {}
var _title_nudge_px: float = 0.0
var _title_nudge_font_px: float = 0.0
var _title_counts: Array[Label3D] = []
var _generated_io_coordinates: Dictionary = {}  # Stores the generated I/O coordinates
var _refresh_in_progress: bool = false
var _refresh_pending: bool = false
var _input_plate_click_area: StaticBody3D
var _output_plate_click_area: StaticBody3D
var _mother_plate_click_area: StaticBody3D
var _region_label_click_area: StaticBody3D
var _stored_collision_state: Dictionary = {}  # int (instance_id) -> {layer: int, mask: int}
## Fixed input and output plates for areas outside this view. No base plate and no region title.
var _external_io_anchor: bool = false
## What is inside the circuit, drawn behind its plates. Null on plates that are not a circuit's.
var _inside: UI_BrainMonitor_CircuitInside = null
var _show_inside: bool = false
var _inside_refresh_pending: bool = false
## Added to the circuit's genome position for display only, so circuits shown with their insides do not run into each other.
var _display_offset: Vector3i = Vector3i.ZERO
var _circuit_box: AABB = AABB()
## Non-empty on a root-scene agent or Unassigned IO pair. See IOPlates.parse_response for the keys.
var _io_pair_spec: Dictionary = {}

func _region_reload_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_REGION_RELOAD_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"

## Disable collision so gizmo raycasts can reach arrows when region is hidden during manipulation.
func set_collision_enabled(enabled: bool) -> void:
	if enabled:
		for id in _stored_collision_state:
			var node = instance_from_id(id) as CollisionObject3D
			if node != null and is_instance_valid(node):
				var state: Dictionary = _stored_collision_state[id]
				node.collision_layer = state.layer
				node.collision_mask = state.mask
		_stored_collision_state.clear()
	else:
		_store_and_disable_collision_recursive(self)

func _store_and_disable_collision_recursive(node: Node) -> void:
	if node is CollisionObject3D:
		var co: CollisionObject3D = node as CollisionObject3D
		_stored_collision_state[co.get_instance_id()] = {"layer": co.collision_layer, "mask": co.collision_mask}
		co.collision_layer = 0
		co.collision_mask = 0
	for child in node.get_children():
		_store_and_disable_collision_recursive(child)

## Logs dimensions of all I/O cortical areas for plate sizing calculations
func _log_io_area_dimensions(brain_region: BrainRegion) -> void:
	var input_areas = _get_input_cortical_areas_for_logging(brain_region)
	var output_areas = _get_output_cortical_areas_for_logging(brain_region)
	
	# Detailed area dimensions logged only if needed for debugging:
	# for area in input_areas: print("      🔵 %s: dims %s, coords %s" % [area.cortical_ID, area.dimensions_3D, area.coordinates_3D])
	# for area in output_areas: print("      🔴 %s: dims %s, coords %s" % [area.cortical_ID, area.dimensions_3D, area.coordinates_3D])

## Helper methods for logging (using same logic as visualization methods)
func _get_input_cortical_areas_for_logging(brain_region: BrainRegion) -> Array[AbstractCorticalArea]:
	var input_areas: Array[AbstractCorticalArea] = []
	
	# Use same logic as main methods but without verbose logging  
	for link: ConnectionChainLink in brain_region.input_open_chain_links:
		if link.destination and link.destination is AbstractCorticalArea:
			var area = link.destination as AbstractCorticalArea
			if area not in input_areas:
				input_areas.append(area)
	
	# Fallback to IPU types and naming heuristics if no chain links
	if brain_region.input_open_chain_links.size() == 0:
		for area: AbstractCorticalArea in brain_region.contained_cortical_areas:
			if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU and area not in input_areas:
				input_areas.append(area)
		
		if input_areas.size() == 0 and brain_region.contained_cortical_areas.size() == 2:
			for area in brain_region.contained_cortical_areas:
				var area_id = area.cortical_ID.to_lower()
				if "rig" in area_id or "right" in area_id or "input" in area_id or "in" in area_id:
					input_areas.append(area)
					break
			if input_areas.size() == 0:
				input_areas.append(brain_region.contained_cortical_areas[0])
	
	return input_areas

func _get_output_cortical_areas_for_logging(brain_region: BrainRegion) -> Array[AbstractCorticalArea]:
	var output_areas: Array[AbstractCorticalArea] = []
	
	# Use same logic as main methods but without verbose logging
	for link: ConnectionChainLink in brain_region.output_open_chain_links:
		if link.source and link.source is AbstractCorticalArea:
			var area = link.source as AbstractCorticalArea
			if area not in output_areas:
				output_areas.append(area)
	
	# Fallback to OPU types and naming heuristics if no chain links
	if brain_region.output_open_chain_links.size() == 0:
		for area: AbstractCorticalArea in brain_region.contained_cortical_areas:
			if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU and area not in output_areas:
				output_areas.append(area)
		
		if output_areas.size() == 0 and brain_region.contained_cortical_areas.size() == 2:
			for area in brain_region.contained_cortical_areas:
				var area_id = area.cortical_ID.to_lower()
				if "lef" in area_id or "left" in area_id or "output" in area_id or "out" in area_id:
					output_areas.append(area)
					break
	
	return output_areas

## Generates new coordinates for input/output areas relative to brain region position
## Areas are positioned ABOVE the plates using front-left corner positioning internally, 
## but converted to CENTER coordinates for Godot renderers:
## - Front-left corners calculated with proper margins and buffers from plates  
## - CENTER coordinates passed to renderers: (front-left + X/2, front-left + Y/2, front-left - Z/2)
## - X,Y: Standard center calculation (front-left + dimension/2.0)
## - Z: Subtract dimension/2.0 because Godot Z-axis is opposite to FEAGI Z-axis
## Size an area is drawn at. Plates rest every area's bottom on the plate by this size, so a
## volume drawn larger than its genome dimensions (a classifier stamp) stays level with the rest.
func _plate_area_drawn_size(area: AbstractCorticalArea) -> Vector3:
	var size := Vector3(area.dimensions_3D)
	var viz = _cortical_area_visualizations.get(area.cortical_ID)
	if viz != null and is_instance_valid(viz):
		for renderer in [viz._directpoints_renderer, viz._dda_renderer]:
			if renderer != null and renderer._static_body != null and renderer._dimensions != Vector3i.ZERO:
				size = Vector3(renderer._dimensions)
				break
	_plate_drawn_sizes[area.cortical_ID] = size
	return size


## A classifier stamp is redrawn larger as it stores memories. Re-level the plate when any
## drawn size differs from the one its position was computed with.
func _on_memory_stats_for_plate(_stats: Dictionary) -> void:
	call_deferred("_relevel_if_drawn_size_changed")


func _relevel_if_drawn_size_changed() -> void:
	if _dimension_recalc_pending or is_queued_for_deletion() or not is_inside_tree():
		return
	for cortical_id in _plate_drawn_sizes.keys():
		var viz = _cortical_area_visualizations.get(cortical_id)
		if viz == null or not is_instance_valid(viz):
			continue
		for renderer in [viz._directpoints_renderer, viz._dda_renderer]:
			if renderer != null and renderer._static_body != null and renderer._dimensions != Vector3i.ZERO:
				if Vector3(renderer._dimensions) != _plate_drawn_sizes[cortical_id]:
					_dimension_recalc_pending = true
					call_deferred("_recalculate_plates_and_positioning_after_dimension_change")
					return
				break


## "new_coordinates" are float area centers, so an odd-sized area keeps its half voxel and
## its bottom sits exactly on the plate.
func generate_io_coordinates_for_brain_region(brain_region: BrainRegion) -> Dictionary:
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas()
	
	# FEAGI coordinates = front-left corner (lowest x,y,z) - NO extra offsets
	
	var result = {
		"region_id": brain_region.region_ID,
		"region_coordinates": _plate_anchor_feagi(),
		"inputs": [],
		"outputs": []
	}
	
	# Calculate base positioning - anchor coordinates are the LOWEST corner (minimum x,y,z)
	var region_origin = Vector3(_plate_anchor_feagi())  # Starting point, not center
	
	# FRONT-LEFT CORNER POSITIONING - Everything uses lowest x,y,z coordinates
	# Calculate plate sizes for positioning
	var input_plate_size = _calculate_plate_size_for_areas(input_areas, "INPUT")
	var output_plate_size = _calculate_plate_size_for_areas(output_areas, "OUTPUT")
	
	# INPUT PLATE: Areas start at plate FRONT edge (viewer side), extend inward (toward +Z in FEAGI, which is -Z in Godot)
	var input_start_x = PLATE_SIDE_MARGIN  # Margin from left edge
	var input_start_y = AREA_ABOVE_PLATE_GAP  # Margin from bottom edge  
	var input_start_z = PLATE_FRONT_BACK_MARGIN  # Positive margin inside the front edge
	
	# OUTPUT PLATE: Areas start at plate FRONT edge, extend inward
	var output_plate_x = input_plate_size.x + PLATE_GAP
	var output_start_x = output_plate_x + PLATE_SIDE_MARGIN
	var output_start_y = AREA_ABOVE_PLATE_GAP
	var output_start_z = PLATE_FRONT_BACK_MARGIN  # Start just behind the front edge
	
	if _uses_blocks():
		_append_io_block_positions(result.inputs, input_areas, region_origin, 0.0)
		_append_io_block_positions(result.outputs, output_areas, region_origin, output_plate_x)
		return result
	
	var current_input_x = input_start_x  # Start at plate front-left + margin
	for i in input_areas.size():
		var area = input_areas[i]
		var area_size = _plate_area_drawn_size(area)
		
		# Position area: FRONT-LEFT CORNER positioning (lowest x,y,z)
		var area_front_left_x = current_input_x
		var area_front_left_y = input_start_y
		var area_front_left_z = input_start_z
		
		# Convert front-left corner to CENTER coordinates in FEAGI (Godot flip happens later)
		var area_center_x = area_front_left_x + area_size.x / 2.0
		var area_center_y = area_front_left_y + area_size.y / 2.0  
		var area_center_z = area_front_left_z + area_size.z / 2.0
		
		var new_position = region_origin + Vector3(area_center_x, area_center_y, area_center_z)
		
		# Move to next area position: current_x + area_width + buffer
		current_input_x += area_size.x + AREA_BUFFER_DISTANCE
		
		var input_data = {
			"area_id": area.cortical_ID,
			"area_type": area.type_as_string,
			"original_coordinates": area.coordinates_3D,
			"new_coordinates": new_position
		}
		result.inputs.append(input_data)
		
	
	var current_output_x = output_start_x  # Start at output plate front-left + margin
	for i in output_areas.size():
		var area = output_areas[i]
		var area_size = _plate_area_drawn_size(area)
		
		# Position area: FRONT-LEFT CORNER positioning (lowest x,y,z)
		var area_front_left_x = current_output_x
		var area_front_left_y = output_start_y
		var area_front_left_z = output_start_z
		
		# Convert front-left corner to CENTER coordinates in FEAGI (Godot flip happens later)
		var area_center_x = area_front_left_x + area_size.x / 2.0
		var area_center_y = area_front_left_y + area_size.y / 2.0
		var area_center_z = area_front_left_z + area_size.z / 2.0
		
		var new_position = region_origin + Vector3(area_center_x, area_center_y, area_center_z)
		
		# Move to next area position: current_x + area_width + buffer
		current_output_x += area_size.x + AREA_BUFFER_DISTANCE
		
		var output_data = {
			"area_id": area.cortical_ID,
			"area_type": area.type_as_string, 
			"original_coordinates": area.coordinates_3D,
			"new_coordinates": new_position
		}
		result.outputs.append(output_data)
		
	
	
	return result

## Plates with inputs and outputs of the brain keep the areas of one unit together, in the shape of its template.
func _uses_blocks() -> bool:
	return _external_io_anchor or not _io_pair_spec.is_empty()


## Fills [param out] with center coordinates from the cortical-group block layout.
## [param plate_x] is the plate's left edge relative to the pair anchor.
func _append_io_block_positions(out: Array, areas: Array, region_origin: Vector3, plate_x: float) -> void:
	var block: Dictionary = _io_block_layout(areas)
	for area in areas:
		var corner: Variant = block["corners"].get(String(area.cortical_ID))
		if corner == null:
			continue
		var size: Vector3 = _plate_area_drawn_size(area)
		out.append({
			"area_id": area.cortical_ID,
			"area_type": area.type_as_string,
			"original_coordinates": area.coordinates_3D,
			"new_coordinates": region_origin + Vector3(plate_x, 0.0, 0.0) + (corner as Vector3) + size / 2.0,
		})


## Force refresh of all existing brain regions to apply new positioning logic
static func refresh_all_brain_regions_positioning() -> void:
	# print("🔄 REFRESHING all existing brain region positioning with new plate alignment...")
	var scene_tree = Engine.get_main_loop() as SceneTree
	if scene_tree:
		var all_nodes = scene_tree.get_nodes_in_group("brain_regions")
		if all_nodes.is_empty():
			# Fallback: search the entire scene tree
			all_nodes = _find_all_brain_region_nodes(scene_tree.current_scene)
		
		# print("  📊 Found %d brain region nodes to refresh" % all_nodes.size())
		for node in all_nodes:
			if node.has_method("_recalculate_plates_and_positioning_after_dimension_change") and node.get_script() and node.get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
				var brain_region_3d = node
				# print("  🔧 Refreshing positioning for region: %s" % brain_region_3d.name)
				brain_region_3d._recalculate_plates_and_positioning_after_dimension_change()

## Helper to find all brain region nodes in scene tree
static func _find_all_brain_region_nodes(node: Node) -> Array:
	var brain_regions = []
	if node.has_method("_recalculate_plates_and_positioning_after_dimension_change") and node.get_script() and node.get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
		brain_regions.append(node)
	for child in node.get_children():
		brain_regions.append_array(_find_all_brain_region_nodes(child))
	return brain_regions

## DEBUG: Manually check label positions
func debug_label_positions() -> void:
	# Label debugging disabled to reduce log spam
	pass

## Returns the generated I/O coordinates for this brain region
func get_generated_io_coordinates() -> Dictionary:
	return _generated_io_coordinates

## Setup the 3D brain region visualization
func setup(brain_region: BrainRegion) -> void:
	_log_io_area_dimensions(brain_region)
	
	# 🚨 CRITICAL FIX: Set _representing_region BEFORE coordinate generation 
	# because I/O detection functions depend on it!
	_representing_region = brain_region
	if _region_reload_debug_enabled():
		print("[REGION-DBG][Plate] setup region_id=%s parent=%s contained=%d input_links=%d output_links=%d partials=%d" % [
			String(brain_region.region_ID),
			String(brain_region.current_parent_region.region_ID) if brain_region.current_parent_region != null else "none",
			brain_region.contained_cortical_areas.size(),
			brain_region.input_open_chain_links.size(),
			brain_region.output_open_chain_links.size(),
			brain_region.partial_mappings.size(),
		])
	
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(brain_region)
	name = "BrainRegion3D_" + brain_region.region_ID
	
	# Create frame structure
	_create_3d_plate()
	_create_containers()
	
	# Populate with cortical areas
	_populate_cortical_areas()

	# Deferred hydration check: ensure I/O areas are properly detected and displayed
	call_deferred("_deferred_io_verification_and_hydration")
	
	# Connect to region signals for dynamic updates
	_representing_region.cortical_area_added_to_region.connect(_on_cortical_area_added)
	_representing_region.cortical_area_removed_from_region.connect(_on_cortical_area_removed)
	_representing_region.coordinates_3D_updated.connect(_on_genome_position_changed)
	_representing_region.friendly_name_updated.connect(_update_frame_label)
	_representing_region.UI_highlighted_state_updated.connect(_show_if_selected)
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		FeagiCore.feagi_local_cache.memory_area_stats_updated.connect(_on_memory_stats_for_plate)
	
	# Connect to connection monitoring for dynamic I/O status changes
	_start_connection_monitoring()
	
	# Set initial position using FEAGI coordinates
	_update_position(_plate_anchor_feagi())

	# Defer a post-build sync to ensure all child renderers and plates are fully in tree
	call_deferred("_post_initial_build_sync")


## Input and output plates for cortical areas outside [param host_region].
## The assembly stays at [constant ExternalRegionIOLib.ANCHOR_FEAGI] and is not a movable region.
func setup_external_io(host_region: BrainRegion) -> void:
	_external_io_anchor = true
	_representing_region = host_region
	name = "ExternalIOPlates_" + host_region.region_ID
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(host_region)
	_create_3d_plate()
	_create_containers()
	_populate_cortical_areas()
	_start_connection_monitoring()
	_update_position(ExternalRegionIOLib.ANCHOR_FEAGI)
	_show_if_connected()
	call_deferred("_post_initial_build_sync")


## External Connections shows once something outside connects. An empty box is only in the way in a new circuit.
func _show_if_connected() -> void:
	if not _external_io_anchor or not _io_pair_spec.is_empty():
		return
	var connected: bool = not _get_input_cortical_areas().is_empty() or not _get_output_cortical_areas().is_empty()
	if visible != connected:
		visible = connected
		circuit_box_changed.emit()
	process_mode = Node.PROCESS_MODE_INHERIT if connected else Node.PROCESS_MODE_DISABLED # clicks go through it


func is_external_io_anchor() -> bool:
	return _external_io_anchor


## One root-scene IO plate pair (an agent's, or the Unassigned one). Same builders and look as
## the external plates; areas, anchor and title come from [param spec].
func setup_io_pair(host_region: BrainRegion, spec: Dictionary) -> void:
	_io_pair_spec = spec
	_external_io_anchor = true
	_representing_region = host_region
	var suffix: String = String(spec.get("uuid", "")) if spec.get("kind") == IOPlatesLib.KIND_AGENT else String(spec.get("circuit", "Unassigned"))
	name = "IOPlates_" + suffix
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(host_region)
	_create_3d_plate()
	_create_containers()
	_populate_cortical_areas()
	_start_connection_monitoring()
	_update_position(_plate_anchor_feagi())
	call_deferred("_post_initial_build_sync")


## Live relocation of an IO plate pair: plate and its areas are laid out from the spec anchor,
## so setting the anchor moves them together.
func move_io_pair_anchor(new_anchor: Vector3i) -> void:
	if _io_pair_spec.is_empty():
		return
	_io_pair_spec["anchor"] = new_anchor
	_update_position(new_anchor)


## Moves the External Connections plates of a circuit's own view. Display only.
func move_external_anchor(anchor: Vector3i) -> void:
	if anchor != _external_anchor and _io_pair_spec.is_empty():
		_external_anchor = anchor
		_update_position(anchor)


func external_anchor() -> Vector3i:
	return _external_anchor


var _external_anchor: Vector3i = ExternalRegionIOLib.ANCHOR_FEAGI


## Total width of this pair's input plate, gap and output plate (placeholder width for an empty side).
func io_pair_total_width() -> float:
	var input_areas: Array[AbstractCorticalArea] = _get_input_cortical_areas()
	var output_areas: Array[AbstractCorticalArea] = _get_output_cortical_areas()
	var in_w: float = _calculate_plate_size_for_areas(input_areas, "INPUT").x
	var out_w: float = _calculate_plate_size_for_areas(output_areas, "OUTPUT").x
	return in_w + PLATE_GAP + out_w


func has_io_pair_spec() -> bool:
	return not _io_pair_spec.is_empty()


func is_agent_io() -> bool:
	return _io_pair_spec.get("kind") == IOPlatesLib.KIND_AGENT


## Inputs and outputs on the base of the circuit they are connected to. They have no base and no name of their own.
func is_circuit_io() -> bool:
	return _io_pair_spec.get("kind") == IOPlatesLib.KIND_CIRCUIT


## The space the areas of this pair take up on a base, from its front left corner. An empty side takes none.
func io_extent() -> AABB:
	var inputs := _get_input_cortical_areas()
	var outputs := _get_output_cortical_areas()
	var in_size: Vector3 = _calculate_plate_size_for_areas(inputs, "INPUT")
	var out_size: Vector3 = _calculate_plate_size_for_areas(outputs, "OUTPUT")
	var extent := AABB()
	for side: Array in [[inputs, in_size, 0.0], [outputs, out_size, in_size.x + PLATE_GAP]]:
		if side[0].is_empty():
			continue
		var corners: Dictionary = _io_block_layout(side[0])["corners"]
		var height: float = PLATE_HEIGHT
		for area: AbstractCorticalArea in side[0]:
			height = maxf(height, corners[String(area.cortical_ID)].y + _plate_area_drawn_size(area).y)
		var box := AABB(Vector3(side[2], 0.0, -side[1].z), Vector3(side[1].x, height, side[1].z))
		extent = box if extent.size == Vector3.ZERO else extent.merge(box)
	return extent


## Room on this circuit's base, left of its own plates, for inputs and outputs that belong here. Zero for none.
func set_io_room(size: Vector3) -> void:
	if size.is_equal_approx(_io_room) or _external_io_anchor:
		return
	_io_room = size
	_box_with_inside = AABB()
	_fit_circuit_base(_plates_size("INPUT"), _plates_size("OUTPUT"))


## Front left corner of that room, in the world.
func io_room_corner() -> Vector3:
	return global_position + Vector3(_io_room_x, 0.0, 0.0)


var _io_room: Vector3 = Vector3.ZERO
var _io_room_x: float = 0.0


func is_unused_io() -> bool:
	return _io_pair_spec.get("kind") == IOPlatesLib.KIND_UNASSIGNED


func all_io_pair_areas() -> Array[AbstractCorticalArea]:
	return _io_pair_areas(_io_pair_spec["input_ids"] + _io_pair_spec["output_ids"])


## The unused inputs and outputs are named smaller than circuits.
func _title_scale() -> float:
	return IOPlatesLib.UNASSIGNED_TITLE_SCALE if is_unused_io() else 1.0


func io_pair_spec() -> Dictionary:
	return _io_pair_spec


## Spec area ids of this plate pair that have a drawn volume right now, by side.
func io_pair_drawn_ids() -> Dictionary:
	var drawn: Dictionary = {"input": [], "output": []}
	if _io_pair_spec.is_empty():
		return drawn
	for id in _io_pair_spec.get("input_ids", []):
		if _cortical_area_visualizations.has(StringName(id)):
			drawn["input"].append(String(id))
	for id in _io_pair_spec.get("output_ids", []):
		if _cortical_area_visualizations.has(StringName(id)):
			drawn["output"].append(String(id))
	return drawn


## The volume this pair currently hosts for [param cortical_id], or null.
func io_pair_volume(cortical_id: StringName) -> Variant:
	var viz: Variant = _cortical_area_visualizations.get(cortical_id)
	if viz != null and is_instance_valid(viz):
		return viz
	return null


## Region id, title and the ids of the areas drawn in this frame (for the scene summary).
func region_summary() -> Dictionary:
	var ids: Array = []
	for id in _cortical_area_visualizations.keys():
		ids.append(String(id))
	var region_id: String = ""
	var title: String = ""
	if _representing_region != null:
		region_id = String(_representing_region.region_ID)
		title = String(_representing_region.friendly_name)
	return {"region_id": region_id, "title": title, "area_ids": ids}


## Hover text for [param plate_kind] ("Input plate" / "Output plate"); "" for any other part.
func io_pair_hover_text(plate_kind: String) -> String:
	if _io_pair_spec.is_empty():
		return ""
	match plate_kind:
		"Input plate": return IOPlatesLib.hover_text(_io_pair_spec, IOPlatesLib.TAG_INPUT)
		"Output plate": return IOPlatesLib.hover_text(_io_pair_spec, IOPlatesLib.TAG_OUTPUT)
	return ""


func _io_pair_areas(ids: Array) -> Array[AbstractCorticalArea]:
	var areas: Array[AbstractCorticalArea] = []
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.cortical_areas == null:
		return areas
	var available: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	for cortical_id in ids:
		var area: Variant = available.get(StringName(cortical_id))
		if area is AbstractCorticalArea:
			areas.append(area as AbstractCorticalArea)
	return areas


## FEAGI front-left of the input plate. Region plates follow the region. External plates do not.
func _plate_anchor_feagi() -> Vector3i:
	if not _io_pair_spec.is_empty():
		return _io_pair_spec["anchor"]
	if _external_io_anchor:
		return _external_anchor
	if _representing_region == null:
		return Vector3i.ZERO
	return _representing_region.coordinates_3D + _display_offset


## Shows the circuit this far from its genome position. The genome is not changed.
func set_display_offset(offset: Vector3i) -> void:
	if offset == _display_offset or _external_io_anchor:
		return
	_display_offset = offset
	_on_genome_position_changed()


func display_offset() -> Vector3i:
	return _display_offset


func _on_genome_position_changed(_new_coordinates: Vector3i = Vector3i.ZERO) -> void:
	_update_position(_plate_anchor_feagi())


## Areas inside that were swapped for real ones belong to the scene, not to this circuit.
func _release_inside_areas() -> void:
	var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	if _inside != null and brain_monitor != null:
		brain_monitor.circuit_boxes.swap_out_all(_inside)


## Shows or hides the areas that are not on the plates.
func set_inside_shown(shown: bool) -> void:
	if shown == _show_inside or _external_io_anchor:
		return
	_show_inside = shown
	_fit_circuit_base(_plates_size("INPUT"), _plates_size("OUTPUT"))


func inside() -> UI_BrainMonitor_CircuitInside:
	return _inside if _show_inside else null


## Space the circuit takes up, relative to the front left corner of its plates.
func circuit_box() -> AABB:
	if _show_inside:
		_box_with_inside = _circuit_box
	return _circuit_box if _box_with_inside.size == Vector3.ZERO else _box_with_inside


var _box_with_inside: AABB = AABB() # so that hiding the contents does not move the circuits

func _plates_size(side: String) -> Vector3:
	return _calculate_plate_size_for_areas(_get_input_cortical_areas() if side == "INPUT" else _get_output_cortical_areas(), side)


## An area inside the circuit was added, removed, moved or resized. Several changes in one frame cause one update.
func _request_inside_refresh() -> void:
	if not _show_inside or _inside_refresh_pending:
		return
	_inside_refresh_pending = true
	_refresh_inside_now.call_deferred()


func _refresh_inside_now() -> void:
	_inside_refresh_pending = false
	if is_inside_tree() and not is_queued_for_deletion() and _frame_container != null:
		_fit_circuit_base(_plates_size("INPUT"), _plates_size("OUTPUT"))


func holds_external_area(area: AbstractCorticalArea) -> bool:
	return _external_io_anchor and area != null and area.cortical_ID in _cortical_area_visualizations


## Outside areas that synapse with this region. Inside areas, including nested regions, are excluded.
## A both-way area is in both lists.
func _classify_external_partners() -> Dictionary:
	var empty: Dictionary = {
		"inputs": [] as Array[AbstractCorticalArea],
		"outputs": [] as Array[AbstractCorticalArea],
	}
	if _representing_region == null:
		return empty
	var inside: Array[AbstractCorticalArea] = []
	_collect_region_areas(_representing_region, inside)
	var inside_ids: Array = []
	var by_id: Dictionary = {}
	var afferent: Dictionary = {}
	var efferent: Dictionary = {}
	for area in inside:
		inside_ids.append(area.cortical_ID)
		by_id[area.cortical_ID] = area
		afferent[area.cortical_ID] = _mapping_partner_ids(area.afferent_mappings, by_id)
		efferent[area.cortical_ID] = _mapping_partner_ids(area.efferent_mappings, by_id)
	var partitioned: Dictionary = ExternalRegionIOLib.partition_partner_ids(inside_ids, afferent, efferent)
	for side: String in ["inputs", "outputs"]: # segmented vision keeps its shape, also when only some of its nine areas are connected
		var partners: Array[AbstractCorticalArea] = _areas_for_ids(partitioned[side], by_id)
		for area: AbstractCorticalArea in IOPlatesLib.rest_of_units(partners, FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()):
			if area.cortical_ID not in partitioned["inputs"] and area.cortical_ID not in partitioned["outputs"]:
				by_id[area.cortical_ID] = area
				partitioned[side].append(area.cortical_ID)
	for area in IOPlatesLib.areas_standing_in(_representing_region.region_ID):
		var side: Array = partitioned["outputs" if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU else "inputs"]
		if area.cortical_ID not in partitioned["inputs"] and area.cortical_ID not in partitioned["outputs"]:
			by_id[area.cortical_ID] = area
			side.append(area.cortical_ID)
	return {
		"inputs": _areas_for_ids(partitioned["inputs"], by_id),
		"outputs": _areas_for_ids(partitioned["outputs"], by_id),
	}


func _collect_region_areas(region: BrainRegion, into: Array[AbstractCorticalArea]) -> void:
	for area in region.contained_cortical_areas:
		if area not in into:
			into.append(area)
	for child in region.contained_regions:
		_collect_region_areas(child, into)


func _mapping_partner_ids(mappings: Dictionary, by_id: Dictionary) -> Array:
	var ids: Array = []
	for key in mappings.keys():
		if key is AbstractCorticalArea:
			var partner: AbstractCorticalArea = key as AbstractCorticalArea
			ids.append(partner.cortical_ID)
			if not by_id.has(partner.cortical_ID):
				by_id[partner.cortical_ID] = partner
	return ids


func _areas_for_ids(ids: Array, by_id: Dictionary) -> Array[AbstractCorticalArea]:
	var areas: Array[AbstractCorticalArea] = []
	for cortical_id in ids:
		var area: Variant = by_id.get(cortical_id)
		if area is AbstractCorticalArea:
			areas.append(area as AbstractCorticalArea)
	return areas


## Deferred I/O verification and hydration: ensures areas are properly displayed after setup
func _deferred_io_verification_and_hydration() -> void:
	await get_tree().process_frame
	await get_tree().process_frame  # Wait for all initial setup to complete
	
	if not _representing_region or _representing_region.contained_cortical_areas.size() == 0:
		# print("  ⏭️ HYDRATION: No contained areas in region, skipping hydration")
		return
	
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas()
	var has_no_io_areas = (input_areas.size() == 0 and output_areas.size() == 0)
	var has_missing_visualizations = false
	if _region_reload_debug_enabled():
		print("[REGION-DBG][Plate] hydrate start region_id=%s inputs=%d outputs=%d existing_plate_viz=%d has_no_io=%s" % [
			String(_representing_region.region_ID),
			input_areas.size(),
			output_areas.size(),
			_cortical_area_visualizations.size(),
			str(has_no_io_areas),
		])
	
	# Check if we have I/O areas but missing visualizations on plates
	for area in input_areas:
		if area.cortical_ID not in _cortical_area_visualizations:
			has_missing_visualizations = true
			break
	
	if not has_missing_visualizations:
		for area in output_areas:
			if area.cortical_ID not in _cortical_area_visualizations:
				has_missing_visualizations = true
				break
	
	# Trigger hydration if no I/O areas found OR missing visualizations
	if has_no_io_areas or has_missing_visualizations:
		if _region_reload_debug_enabled():
			print("[REGION-DBG][Plate] hydrate trigger region_id=%s missing_viz=%s -> refresh_single_brain_region_cache" % [
				String(_representing_region.region_ID),
				str(has_missing_visualizations),
			])
		# print("  🔄 HYDRATION: Region %s needs I/O refresh - no_io: %s, missing_viz: %s" % [_representing_region.region_ID, has_no_io_areas, has_missing_visualizations])
		# print("    - Found %d inputs, %d outputs" % [input_areas.size(), output_areas.size()])
		# print("    - Have %d visualizations on plates" % _cortical_area_visualizations.size())
		
		# Use local cache refresh instead of network request for better reliability
		FeagiCore.feagi_local_cache._refresh_single_brain_region_cache(_representing_region)
		
		# Regenerate coordinates and repopulate
		_generated_io_coordinates = generate_io_coordinates_for_brain_region(_representing_region)
		
		# Get current I/O areas after cache refresh to determine what should be kept
		var updated_input_areas = _get_input_cortical_areas()
		var updated_output_areas = _get_output_cortical_areas()
		if _region_reload_debug_enabled():
			print("[REGION-DBG][Plate] hydrate refreshed region_id=%s inputs=%d outputs=%d partials=%d input_links=%d output_links=%d" % [
				String(_representing_region.region_ID),
				updated_input_areas.size(),
				updated_output_areas.size(),
				_representing_region.partial_mappings.size(),
				_representing_region.input_open_chain_links.size(),
				_representing_region.output_open_chain_links.size(),
			])
		var updated_io_ids: Array[String] = []
		
		for area in updated_input_areas:
			updated_io_ids.append(area.cortical_ID)
		for area in updated_output_areas:
			updated_io_ids.append(area.cortical_ID)
		
		# Only clear visualizations that are no longer I/O areas.
		# Volumes stay alive; the 3D scene owns them.
		var scene_root: Node = get_parent()
		for child in _input_areas_container.get_children():
			var area_id = child.name.replace("CA_", "")  # Extract cortical ID from node name
			if area_id not in updated_io_ids:
				# print("    🧹 HYDRATION: Removing outdated input visualization: %s" % area_id)
				if scene_root != null and child is UI_BrainMonitor_CorticalArea:
					_return_cortical_visualization_to_scene_root(child as UI_BrainMonitor_CorticalArea, scene_root)
				_cortical_area_visualizations.erase(area_id)
				_cortical_area_twin_visualizations.erase(StringName(area_id))
		
		for child in _output_areas_container.get_children():
			var area_id = child.name.replace("CA_", "")  # Extract cortical ID from node name  
			if area_id not in updated_io_ids:
				# print("    🧹 HYDRATION: Removing outdated output visualization: %s" % area_id)
				if scene_root != null and child is UI_BrainMonitor_CorticalArea:
					_return_cortical_visualization_to_scene_root(child as UI_BrainMonitor_CorticalArea, scene_root)
				_cortical_area_visualizations.erase(area_id)
				_cortical_area_twin_visualizations.erase(StringName(area_id))
		
		# print("    🔄 HYDRATION: Selective cleanup complete - keeping valid I/O visualizations")
		
		await get_tree().process_frame
		_populate_cortical_areas()
		if _region_reload_debug_enabled():
			print("[REGION-DBG][Plate] hydrate populated region_id=%s plate_viz=%d" % [
				String(_representing_region.region_ID),
				_cortical_area_visualizations.size(),
			])
		
		# Force a comprehensive update
		_recalculate_plates_and_positioning_after_dimension_change()
	# print("  ✅ HYDRATION: Completed I/O refresh for region %s" % _representing_region.region_ID)
	else:
		# Still do the post-initial build sync for consistency
		_post_initial_build_sync()

## Deferred one-time sync to eliminate startup race between plates and area renderers
func _post_initial_build_sync() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	# Regenerate and apply to ensure consistency with dynamic path
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(_representing_region)
	_recalculate_plates_and_positioning_after_dimension_change()

func _io_dimensions_callback(cortical_id: StringName) -> Callable:
	return _on_io_cortical_area_dimensions_changed.bind(cortical_id)


## Drop the plate dimension subscription. Scene-root volumes keep their own renderer handlers.
func _disconnect_plate_dimension_handler(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
	if area.dimensions_3D_updated.is_connected(dimensions_cb):
		area.dimensions_3D_updated.disconnect(dimensions_cb)


func _disconnect_plate_dimension_handler_by_id(cortical_id: StringName) -> void:
	if cortical_id == &"":
		return
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.cortical_areas == null:
		return
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	if cortical_id not in areas:
		return
	var area: Variant = areas[cortical_id]
	if area is AbstractCorticalArea:
		_disconnect_plate_dimension_handler(area as AbstractCorticalArea)


## Plate dictionary, then the live input and output containers.
## A refresh can clear the dictionary while the volume node is still parented here.
func _hosted_io_visualization(cortical_id: StringName) -> UI_BrainMonitor_CorticalArea:
	var viz_any: Variant = _cortical_area_visualizations.get(cortical_id)
	if viz_any != null and is_instance_valid(viz_any) and viz_any is UI_BrainMonitor_CorticalArea:
		return viz_any as UI_BrainMonitor_CorticalArea
	if _cortical_area_visualizations.has(cortical_id):
		_cortical_area_visualizations.erase(cortical_id)
	var node_name := "CA_%s" % String(cortical_id)
	for container in [_input_areas_container, _output_areas_container]:
		if container == null or not is_instance_valid(container):
			continue
		var node: Node = container.get_node_or_null(node_name)
		if is_instance_valid(node) and node is UI_BrainMonitor_CorticalArea:
			var hosted := node as UI_BrainMonitor_CorticalArea
			_cortical_area_visualizations[cortical_id] = hosted
			return hosted
	return null


## Custom dimension update handler for I/O cortical areas on brain region plates
## Updates dimensions without overriding brain region positioning
func _on_io_cortical_area_dimensions_changed(new_dimensions: Vector3i, cortical_id: String) -> void:
	# print("🔧 Brain region handling dimension update for I/O area %s: %s" % [cortical_id, new_dimensions])
	var cortical_key := StringName(cortical_id)
	var cortical_viz := _hosted_io_visualization(cortical_key)
	if cortical_viz == null:
		# This plate subscribed while hosting the volume, then dropped it without unsubscribing.
		_disconnect_plate_dimension_handler_by_id(cortical_key)
		return
	if _dimension_recalc_in_progress:
		# print("⏳ Dimension recalc already in progress; skipping duplicate update for %s" % cortical_id)
		return
	_dimension_recalc_in_progress = true
	
	var twin_viz: UI_BrainMonitor_CorticalArea = _hosted_output_twin(cortical_key)
	if twin_viz != null:
		_apply_io_dimensions_to_twin(twin_viz, new_dimensions)
	
	# Update DDA renderer dimensions (but preserve positioning)
	if cortical_viz._dda_renderer != null:
		# Update scale and shader parameters but NOT position
		cortical_viz._dda_renderer._dimensions = new_dimensions
		if cortical_viz._dda_renderer._static_body != null:
			cortical_viz._dda_renderer._static_body.scale = new_dimensions
			# print("      📏 Updated DDA renderer scale: %s" % new_dimensions)  # Suppressed - too frequent
		
		# Update shader parameters
		if cortical_viz._dda_renderer._DDA_mat != null:
			cortical_viz._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_x", new_dimensions.x)
			cortical_viz._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_y", new_dimensions.y)
			cortical_viz._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_z", new_dimensions.z)
			var max_dim_size: int = max(new_dimensions.x, new_dimensions.y, new_dimensions.z)
			var calculated_depth: int = ceili(log(float(max_dim_size)) / log(2.0))
			calculated_depth = maxi(calculated_depth, 1)
			cortical_viz._dda_renderer._DDA_mat.set_shader_parameter("shared_SVO_depth", calculated_depth)
			# print("      🎨 Updated DDA shader parameters")
		
	# Update DirectPoints renderer dimensions (but preserve positioning)
	# Use update_dimensions() method to ensure all properties are updated correctly
	# Position is preserved because update_dimensions() uses existing _position_godot_space
	if cortical_viz._directpoints_renderer != null:
		# Store current position to ensure it's preserved
		var current_position = cortical_viz._directpoints_renderer._position_godot_space
		cortical_viz._directpoints_renderer.update_dimensions(new_dimensions)
		# Restore position if it was changed (shouldn't be, but safety check)
		if cortical_viz._directpoints_renderer._position_godot_space != current_position:
			cortical_viz._directpoints_renderer._static_body.position = current_position
			cortical_viz._directpoints_renderer._position_godot_space = current_position
	
	# print("    ✅ Brain region dimension update completed (positioning preserved)")
	
	# COMPREHENSIVE PLATE UPDATE: Recalculate sizes and reposition all I/O areas
	# print("    🔄 Comprehensive plate update after dimension change...")
	_recalculate_plates_and_positioning_after_dimension_change()
	_dimension_recalc_in_progress = false

## Comprehensive plate and positioning update after cortical area dimension changes
func _recalculate_plates_and_positioning_after_dimension_change() -> void:
	_dimension_recalc_pending = false
	if not _representing_region:
		return
	# This method is async (awaits frames) and can race with teardown/refresh.
	# Guard against operating on freed nodes or a node that is leaving the scene tree.
	if is_queued_for_deletion() or not is_inside_tree():
		return
		
	
	# 1. Regenerate I/O coordinates with new dimensions (includes new plate size calculations)
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(_representing_region)
	
	# 2. Remove entire existing RegionAssembly containers to avoid duplicates lingering
	if _frame_container:
		_frame_container.queue_free()
		_frame_container = null
	# Also remove any stray 'RegionAssembly' children left behind
	for direct_child in get_children():
		if direct_child is Node3D and direct_child.name == "RegionAssembly":
			direct_child.queue_free()
	_plates_build += 1
	var build: int = _plates_build
	await get_tree().process_frame
	if build != _plates_build: # a newer call builds them; both would leave two walls
		return
	if is_queued_for_deletion() or not is_inside_tree() or not _representing_region:
		return

	# 3. Recreate plates with new sizes
	# Recreate the main frame container before adding plates
	_frame_container = Node3D.new()
	_frame_container.name = "RegionAssembly"
	add_child(_frame_container)
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas()
	var input_plate_size = _calculate_plate_size_for_areas(input_areas, "INPUT")
	var output_plate_size = _calculate_plate_size_for_areas(output_areas, "OUTPUT")
	
	# Create new plates with updated sizes (20% opacity to match user setting)
	var input_color = PLATE_COLOR_INPUT
	var input_plate
	if input_areas.size() > 0:
		input_plate = _create_single_plate(input_plate_size, "InputPlate", input_color)
	else:
		input_plate = _create_wireframe_placeholder_plate(PLACEHOLDER_PLATE_SIZE, "InputPlate", input_color)
	input_plate.position.x = input_plate_size.x / 2.0
	input_plate.position.y = PLATE_HEIGHT / 2.0  
	_frame_container.add_child(input_plate)
	
	var output_color = PLATE_COLOR_OUTPUT
	var output_plate
	if output_areas.size() > 0:
		output_plate = _create_single_plate(output_plate_size, "OutputPlate", output_color)
	else:
		output_plate = _create_wireframe_placeholder_plate(PLACEHOLDER_PLATE_SIZE, "OutputPlate", output_color)
	var output_front_left_x = input_plate_size.x + PLATE_GAP
	output_plate.position.x = output_front_left_x + output_plate_size.x / 2.0
	output_plate.position.y = PLATE_HEIGHT / 2.0
	_frame_container.add_child(output_plate)

	# Align plate local Z to match front-edge at region origin
	if input_plate:
		input_plate.position.z = -input_plate_size.z / 2.0
		var input_tag_size = input_plate_size if input_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE
		_add_plate_tag(input_plate, input_tag_size, "INPUT")
		_add_plate_border(input_plate, input_tag_size, input_color)
	if output_plate:
		output_plate.position.z = -output_plate_size.z / 2.0
		var output_tag_size = output_plate_size if output_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE
		_add_plate_tag(output_plate, output_tag_size, "OUTPUT")
		_add_plate_border(output_plate, output_tag_size, output_color)
	
	# Region plates include a base plate. External plates are input and output only.
	if not _external_io_anchor:
		var actual_input_width = input_plate_size.x if input_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE.x
		var actual_output_width = output_plate_size.x if output_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE.x
		var mother_total_width = actual_input_width + PLATE_GAP + actual_output_width
		var mother_size = Vector3(mother_total_width, PLATE_HEIGHT, 1.0)
		var mustard = PLATE_COLOR_BASE
		var mother_plate: MeshInstance3D = _frame_container.get_node_or_null("MotherPlate")
		if mother_plate == null:
			mother_plate = _create_mother_plate(mother_size, "MotherPlate", mustard)
			_frame_container.add_child(mother_plate)
		else:
			var existing_mesh := mother_plate.mesh
			if existing_mesh is BoxMesh:
				(existing_mesh as BoxMesh).size = mother_size
			if mother_plate.material_override is StandardMaterial3D:
				(mother_plate.material_override as StandardMaterial3D).albedo_color = mustard
		mother_plate.position.x = mother_total_width / 2.0
		mother_plate.position.y = PLATE_HEIGHT / 2.0 - 2.0
		mother_plate.position.z = -0.5
		_add_plate_border(mother_plate, mother_size, PLATE_COLOR_BASE)
	
	# Update clickable collision areas to match new plate sizes/positions
	_add_collision_bodies_for_clicking(input_plate_size, output_plate_size, PLATE_GAP)
	_fit_circuit_base(input_plate_size, output_plate_size)

	if not _external_io_anchor:
		call_deferred("_update_label_position_after_refresh")

	# 4. Reposition all I/O cortical areas using new coordinates
	# IMPORTANT: this function can resume after awaits while a refresh/removal has queued frees.
	# Never pass potentially freed nodes into typed methods; validate instances before calling.
	var cortical_ids := _cortical_area_visualizations.keys()
	for cortical_id in cortical_ids:
		var viz_any = _cortical_area_visualizations.get(cortical_id)
		if viz_any == null or not is_instance_valid(viz_any):
			# Freed volume is no longer on this plate. Drop the dimension subscription with it.
			_disconnect_plate_dimension_handler_by_id(StringName(cortical_id))
			_cortical_area_visualizations.erase(cortical_id)
			continue
		var cortical_viz := viz_any as UI_BrainMonitor_CorticalArea
		if cortical_viz == null:
			continue
		
		# Find new position for this cortical area
		var found_new_position = false
		
		# Check inputs first
		for area_data in _generated_io_coordinates.inputs:
			if area_data.area_id == cortical_id:
				var absolute_feagi_coords = Vector3(area_data.new_coordinates)
				var brain_region_coords = Vector3(_plate_anchor_feagi())
				var relative_position = absolute_feagi_coords - brain_region_coords
				_reposition_cortical_area_on_plate(cortical_viz, relative_position, true)  # true = input
				found_new_position = true
				break
		
		# Check outputs if not found in inputs
		if not found_new_position:
			for area_data in _generated_io_coordinates.outputs:
				if area_data.area_id == cortical_id:
					var absolute_feagi_coords = Vector3(area_data.new_coordinates)
					var brain_region_coords = Vector3(_plate_anchor_feagi())
					var relative_position = absolute_feagi_coords - brain_region_coords
					_reposition_cortical_area_on_plate(cortical_viz, relative_position, false)  # false = output
					found_new_position = true
					break

		
	
	# The Outputs-plate copy of each both-way area sits at its outputs slot.
	for twin_id in _cortical_area_twin_visualizations.keys():
		var twin_viz: UI_BrainMonitor_CorticalArea = _hosted_output_twin(twin_id)
		if twin_viz == null:
			continue
		for area_data in _generated_io_coordinates.outputs:
			if area_data.area_id == twin_id:
				var twin_relative_position = Vector3(area_data.new_coordinates) - Vector3(_plate_anchor_feagi())
				_reposition_cortical_area_on_plate(twin_viz, twin_relative_position, false)
				break
	
	# 5. Ensure region label exists and update position
	if _external_io_anchor:
		_place_external_io_label()
		return
	if not _region_name_label:
		_region_name_label = _make_region_name_label()
		_frame_container.add_child(_region_name_label)
	
	_place_title()
	

## Repositions a single cortical area on its plate using new relative coordinates
func _reposition_cortical_area_on_plate(cortical_viz: UI_BrainMonitor_CorticalArea, new_position: Vector3, is_input: bool) -> void:
	# Convert plate-anchor FEAGI coordinates to Godot world position
	var brain_region_coords = _plate_anchor_feagi()
	var brain_region_world_pos = Vector3(brain_region_coords.x, brain_region_coords.y, -brain_region_coords.z)
	
	# Calculate desired world position; new_position is FEAGI-relative
	# FEAGI -> Godot conversion: (x, y, -z)
	var desired_world_pos = brain_region_world_pos + Vector3(new_position.x, new_position.y, -new_position.z)

	# Ensure cortical area's CENTER matches generated coordinate (relative FEAGI new_position)
	# We already converted FEAGI new_position with Z flip above; do not override with a second rule
	
	# Position the renderers at the new location (now snapped to plate Z)
	if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
		cortical_viz._dda_renderer._static_body.global_position = desired_world_pos
	
	if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
		cortical_viz._directpoints_renderer._static_body.global_position = desired_world_pos
	
	# Keep labels below the cortical area, but ensure they sit at the camera-facing edge of the cortical depth.
	cortical_viz.bv_update_friendly_name_label_positions()

func _get_plate_global_z(is_input: bool) -> float:
	# Fetch the exact Z from the plate nodes to avoid drift
	if _frame_container == null:
		return 0.0
	var plate_name = "InputPlate" if is_input else "OutputPlate"
	var plate_node = _frame_container.get_node_or_null(plate_name)
	if plate_node == null:
		return 0.0
	return (plate_node as Node3D).global_position.z

	# Debug: ensure plate and cortical area Z match exactly
	# var which = "INPUT" if is_input else "OUTPUT"
	# print("    🔧 Snapped %s cortical area Z to plate Z=%.2f" % [which, desired_world_pos.z])

## Creates the 3D plate structure underneath I/O cortical areas
func _create_3d_plate() -> void:
	_plates_build += 1
	# Get input/output areas for sizing
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas()
	# print("🧪 PLATE [%s] INPUT AREAS: %d ids=%s" % [_representing_region.region_ID, input_areas.size(), input_areas.map(func(a): return a.cortical_ID)])
	# print("🧪 PLATE [%s] OUTPUT AREAS: %d ids=%s" % [_representing_region.region_ID, output_areas.size(), output_areas.map(func(a): return a.cortical_ID)])
	
	# FEAGI FRONT-LEFT CORNER positioning - no extra offsets
	# Plates positioned directly at brain region coordinates (front-left corner)
	
	# Calculate maximum depth for reference (not used for positioning)
	var max_input_depth = 0.0
	for area in input_areas:
		max_input_depth = max(max_input_depth, area.dimensions_3D.z)
	var max_output_depth = 0.0
	for area in output_areas:
		max_output_depth = max(max_output_depth, area.dimensions_3D.z)
	
	# Calculate sizes for each plate independently - CREATE ALL PLATES
	var input_plate_size = _calculate_plate_size_for_areas(input_areas, "INPUT")
	var output_plate_size = _calculate_plate_size_for_areas(output_areas, "OUTPUT")
	
	var plate_spacing = 1.0  # Gap between input and output plates
	
	# Work directly with front-edge positioning (no center calculations)
	# Godot requires center positioning, so we'll apply the offset when setting position
	
	
	# Create the main frame container
	_frame_container = Node3D.new()
	_frame_container.name = "RegionAssembly"
	add_child(_frame_container)
	
	# INPUT PLATE: Front-left corner at brain region coordinates (0,0,0 relative)
	var input_color = PLATE_COLOR_INPUT
	var input_plate
	if input_areas.size() > 0:
		input_plate = _create_single_plate(input_plate_size, "InputPlate", input_color)
	else:
		input_plate = _create_wireframe_placeholder_plate(PLACEHOLDER_PLATE_SIZE, "InputPlate", input_color)
	# FRONT-LEFT CORNER positioning - Godot centers meshes, so adjust by half-size
	input_plate.position.x = input_plate_size.x / 2.0  # Half-width to align front-left corner at origin
	input_plate.position.y = PLATE_HEIGHT / 2.0  # Half-height to align bottom at origin
	# Use global Z set through transform later to allow querying exact plate Z
	_frame_container.add_child(input_plate)

	# OUTPUT PLATE: Positioned at input_width + gap from brain region front-left corner
	var output_color = PLATE_COLOR_OUTPUT
	var output_plate
	if output_areas.size() > 0:
		output_plate = _create_single_plate(output_plate_size, "OutputPlate", output_color)
	else:
		output_plate = _create_wireframe_placeholder_plate(PLACEHOLDER_PLATE_SIZE, "OutputPlate", output_color)
	# FRONT-LEFT CORNER positioning - Output plate starts at input_width + gap
	var output_front_left_x = input_plate_size.x + PLATE_GAP
	output_plate.position.x = output_front_left_x + output_plate_size.x / 2.0  # Godot center adjustment
	output_plate.position.y = PLATE_HEIGHT / 2.0  # Same Y as input plate (Godot center)
	# Use global Z set through transform later to allow querying exact plate Z
	_frame_container.add_child(output_plate)
	
	# After adding plates, set their local Z so front edges align at region origin
	if input_plate:
		input_plate.position.z = -input_plate_size.z / 2.0
		var input_tag_size = input_plate_size if input_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE
		_add_plate_tag(input_plate, input_tag_size, "INPUT")
		_add_plate_border(input_plate, input_tag_size, input_color)
	if output_plate:
		output_plate.position.z = -output_plate_size.z / 2.0
		var output_tag_size = output_plate_size if output_areas.size() > 0 else PLACEHOLDER_PLATE_SIZE
		_add_plate_tag(output_plate, output_tag_size, "OUTPUT")
		_add_plate_border(output_plate, output_tag_size, output_color)

	# Region plates include a base plate and title. External plates get a fixed label only.
	if _external_io_anchor:
		_place_external_io_label()
	else:
		_create_region_base_and_title(input_plate_size, output_plate_size, input_areas.size(), output_areas.size())
	
	# Add collision bodies for click detection (as direct children for proper detection)
	_add_collision_bodies_for_clicking(input_plate_size, output_plate_size, PLATE_GAP)
	_fit_circuit_base(input_plate_size, output_plate_size)
	
	debug_label_positions()


func _create_region_base_and_title(input_plate_size: Vector3, output_plate_size: Vector3, input_count: int, output_count: int) -> void:
	var actual_input_width_ = input_plate_size.x if input_count > 0 else PLACEHOLDER_PLATE_SIZE.x
	var actual_output_width_ = output_plate_size.x if output_count > 0 else PLACEHOLDER_PLATE_SIZE.x
	var mother_total_width_ = actual_input_width_ + PLATE_GAP + actual_output_width_
	var mother_size_ = Vector3(mother_total_width_, PLATE_HEIGHT, 1.0)
	var mustard_ = PLATE_COLOR_BASE
	var mother_plate_ : MeshInstance3D = _frame_container.get_node_or_null("MotherPlate")
	if mother_plate_ == null:
		mother_plate_ = _create_mother_plate(mother_size_, "MotherPlate", mustard_)
		_frame_container.add_child(mother_plate_)
	else:
		var existing_mesh_ := mother_plate_.mesh
		if existing_mesh_ is BoxMesh:
			(existing_mesh_ as BoxMesh).size = mother_size_
		if mother_plate_.material_override is StandardMaterial3D:
			(mother_plate_.material_override as StandardMaterial3D).albedo_color = mustard_
	mother_plate_.position.x = mother_total_width_ / 2.0
	mother_plate_.position.y = PLATE_HEIGHT / 2.0 - 2.0
	mother_plate_.position.z = -0.5
	_add_plate_border(mother_plate_, mother_size_, PLATE_COLOR_BASE)
	_add_plate_border(mother_plate_, mother_size_, PLATE_COLOR_BASE)
	# print("🧪 PLATE DEBUG: MotherPlate local_pos=%s size=%s" % [mother_plate_.position, mother_size_])

	# Create region name label and place it below the bezel
	_region_name_label = _make_region_name_label()
	
	_place_title()
	# Report any oversized BoxMesh nodes in this region
	_log_large_box_meshes("create_3d_plate")
	_region_name_label.visible = true


## How much of the full base and shadow suits this [param footprint]: 1 for a big circuit, next to nothing for a single voxel.
static func base_share(footprint: Vector2) -> float:
	return clampf(sqrt(footprint.x * footprint.y) / FULL_BASE_SIDE, 0.04, 1.0)


## The box a circuit stands in: a base under its plates and its insides, a wall behind them and a soft shadow on the floor.
func _fit_circuit_base(input_plate_size: Vector3, output_plate_size: Vector3) -> void:
	if _frame_container == null:
		return
	var width: float = input_plate_size.x + PLATE_GAP + output_plate_size.x
	var depth: float = maxf(input_plate_size.z, output_plate_size.z)
	_refresh_inside(width, depth)
	var case: AABB = _inside.bounds if inside() != null else AABB()
	var footprint := AABB(Vector3(0.0, 0.0, -depth), Vector3(width, 0.0, depth))
	if case.size != Vector3.ZERO:
		footprint = footprint.merge(AABB(Vector3(case.position.x, 0.0, case.position.z), Vector3(case.size.x, 0.0, 0.0)))
	footprint.size += Vector3(_io_room.x, 0.0, maxf(_io_room.z - footprint.size.z, 0.0))
	var share: float = base_share(Vector2(footprint.size.x, footprint.size.z))
	var margin: float = maxf(CIRCUIT_BASE_MARGIN * share, 1.5)
	var thickness: float = IO_BASE_HEIGHT if is_agent_io() or is_unused_io() else maxf(roundf(CIRCUIT_BASE_HEIGHT * share), 2.0)
	var box := AABB(Vector3(-margin, -thickness, -depth - margin), Vector3(width + margin * 2.0, thickness, depth + margin * 2.0))
	var has_wall: bool = case.size != Vector3.ZERO
	if has_wall:
		box = box.merge(AABB(Vector3(case.position.x - margin, box.position.y, case.position.z - margin), Vector3(case.size.x + margin * 2.0, thickness, 1.0)))
	var room := AABB()
	if _io_room != Vector3.ZERO:
		_io_room_x = floorf(box.position.x - _io_room.x)
		room = AABB(Vector3(_io_room_x, 0.0, -_io_room.z), _io_room)
		box = box.merge(AABB(Vector3(_io_room_x - margin, box.position.y, -_io_room.z - margin), Vector3(_io_room.x, thickness, _io_room.z + margin * 2.0)))

	var base := _base_part("CircuitBase", func() -> Mesh: return BoxMesh.new())
	(base.mesh as BoxMesh).size = box.size
	base.position = box.get_center()
	if base.material_override == null:
		base.material_override = SceneStyle.make_solid_material(PLATE_COLOR_BASE)

	var wall := _base_part("CircuitWall", func() -> Mesh: return QuadMesh.new())
	wall.visible = has_wall
	if has_wall:
		(wall.mesh as QuadMesh).size = Vector2(box.size.x, case.end.y)
		wall.position = Vector3(box.get_center().x, case.end.y * 0.5, box.position.z)
		if wall.material_override == null:
			wall.material_override = SceneStyle.make_circuit_wall_material()

	var shadow := _base_part("CircuitShadow", func() -> Mesh: return PlaneMesh.new())
	var reach: float = CIRCUIT_SHADOW_REACH * share
	(shadow.mesh as PlaneMesh).size = Vector2(box.size.x, box.size.z) + Vector2.ONE * reach * 2.0
	shadow.material_override = SceneStyle.make_circuit_shadow_material(Vector2(box.size.x, box.size.z), reach, lerpf(0.2, 0.5, share))
	shadow.position = Vector3(box.get_center().x, box.position.y + 0.1, box.get_center().z)
	shadow.set_meta("bv_exclude_from_scene_aabb", true)

	var outline := _base_part("CircuitOutline", func() -> Mesh: return null)
	outline.mesh = SceneStyle.box_outline(box)
	if outline.material_override == null:
		outline.material_override = SceneStyle.make_outline_material()
	outline.set_meta("bv_exclude_from_scene_aabb", true)
	outline.visible = _representing_region != null and _representing_region.UI_is_highlighted

	_fit_base_click_shapes(box, wall if has_wall else null)
	_place_title()
	var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	if brain_monitor != null:
		brain_monitor.refresh_connection_lines() # areas on the plates have moved
	if is_circuit_io():
		for part: MeshInstance3D in [base, wall, shadow]:
			part.visible = false
		for side: Array in [["InputPlate", _get_input_cortical_areas(), _input_plate_click_area], ["OutputPlate", _get_output_cortical_areas(), _output_plate_click_area]]:
			var plate := _frame_container.get_node_or_null(side[0]) as Node3D
			if plate != null:
				plate.visible = not side[1].is_empty()
			if is_instance_valid(side[2]):
				side[2].collision_layer = 0 if side[1].is_empty() else 1
	var new_box: AABB = box.merge(case) if has_wall else box
	if room.size != Vector3.ZERO:
		new_box = new_box.merge(room)
	if new_box != _circuit_box:
		_circuit_box = new_box
		circuit_box_changed.emit()


## The name stands at the front left corner of the base, with the number of inputs and outputs under it.
func _place_title() -> void:
	if _region_name_label == null or not is_instance_valid(_region_name_label) or _frame_container == null:
		return
	var holder: Node = _region_name_label.get_parent()
	if holder != _frame_container:
		if holder != null:
			holder.remove_child(_region_name_label)
		_frame_container.add_child(_region_name_label)
	var base := _frame_container.get_node_or_null("CircuitBase") as MeshInstance3D
	if base != null:
		var half: Vector3 = (base.mesh as BoxMesh).size * 0.5
		_region_name_label.position = base.position + Vector3(-half.x, -half.y, half.z)
	var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	if brain_monitor != null and brain_monitor.area_names.region_title_pixel_size() > 0.0:
		_region_name_label.pixel_size = brain_monitor.area_names.region_title_pixel_size() * _title_scale()
	_title_counts.clear()
	for side in [["InputCount", _get_input_cortical_areas().size(), "input", SceneStyle.INPUT_TEXT_COLOR], ["OutputCount", _get_output_cortical_areas().size(), "output", SceneStyle.OUTPUT_TEXT_COLOR]]:
		var count := _region_name_label.get_node_or_null(side[0]) as Label3D
		if count == null:
			count = SceneLabel3D.create(SceneLabel3D.ROLE.REGION_TITLE, StringName(side[0]))
			count.modulate = side[3]
			_region_name_label.add_child(count)
		count.visible = side[1] > 0 and not is_unused_io()
		count.text = "%d %s%s" % [side[1], side[2], "" if side[1] == 1 else "s"]
		if count.visible:
			_title_counts.append(count)
	_lay_out_title()
	_sync_region_label_click_area()


## Labels are centred on their point. These offsets, in font pixels, put them to the right of it and below.
func _lay_out_title() -> void:
	if _region_name_label == null or not is_instance_valid(_region_name_label) or _region_name_label.pixel_size <= 0.0:
		return
	var name_size: Vector2 = _title_text_size(_region_name_label)
	var top: float = _title_nudge_font_px + TITLE_GAP_FONT_PX
	_set_label_offset(_region_name_label, Vector2(name_size.x * 0.5, -top - name_size.y * 0.5))
	var x: float = 0.0
	for count in _title_counts:
		count.pixel_size = _region_name_label.pixel_size * TITLE_COUNT_SCALE
		var size: Vector2 = _title_text_size(count)
		_set_label_offset(count, Vector2(x + size.x * 0.5, -(top + name_size.y * 0.92) / TITLE_COUNT_SCALE - size.y * 0.5))
		x += size.x + size.y * 0.6


static func _set_label_offset(label: Label3D, offset: Vector2) -> void:
	if not label.offset.is_equal_approx(offset):
		label.offset = offset


static func _title_text_size(label: Label3D) -> Vector2:
	return label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)


## Size of the name and the line under it, in the name's font pixels.
func _title_block_size() -> Vector2:
	var block: Vector2 = _title_text_size(_region_name_label)
	var x: float = 0.0
	for count in _title_counts:
		var size: Vector2 = _title_text_size(count) * TITLE_COUNT_SCALE
		x += size.x + size.y * 0.6
	if x > 0.0:
		block = Vector2(maxf(block.x, x), block.y * 0.92 + _title_text_size(_title_counts[0]).y * TITLE_COUNT_SCALE)
	return block


func _base_part(part_name: String, make_mesh: Callable) -> MeshInstance3D:
	var part := _frame_container.get_node_or_null(part_name) as MeshInstance3D
	if part == null:
		part = MeshInstance3D.new()
		part.name = part_name
		part.mesh = make_mesh.call()
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_frame_container.add_child(part)
	return part


## A selected circuit has a white outline, like a selected area.
func _show_if_selected(selected: bool) -> void:
	var outline: Node3D = _frame_container.get_node_or_null("CircuitOutline") if _frame_container != null else null
	if outline != null:
		outline.visible = selected and not _external_io_anchor


## The wall behind this circuit's insides, in the world. Empty when there is none.
func back_wall() -> AABB:
	var wall: MeshInstance3D = _frame_container.get_node_or_null("CircuitWall") if _frame_container != null else null
	return wall.global_transform * wall.get_aabb() if wall != null and wall.is_visible_in_tree() else AABB()


## Clicking the base or the wall is clicking the circuit, like its bottom plate.
func _fit_base_click_shapes(box: AABB, wall: MeshInstance3D) -> void:
	if _external_io_anchor or _mother_plate_click_area == null or not is_instance_valid(_mother_plate_click_area):
		return
	var home: Vector3 = _mother_plate_click_area.position
	_set_click_shape(_mother_plate_click_area, "BaseShape", AABB(box.position - home, box.size))
	if wall != null:
		var size: Vector2 = (wall.mesh as QuadMesh).size
		_set_click_shape(_mother_plate_click_area, "WallShape", AABB(wall.position - home - Vector3(size.x, size.y, 1.0) * 0.5, Vector3(size.x, size.y, 1.0)))
	else:
		_set_click_shape(_mother_plate_click_area, "WallShape", AABB())


## An empty [param box] turns the shape off.
func _set_click_shape(body: StaticBody3D, shape_name: String, box: AABB) -> void:
	var shape := body.get_node_or_null(shape_name) as CollisionShape3D
	if shape == null:
		if box.size == Vector3.ZERO:
			return
		shape = CollisionShape3D.new()
		shape.name = shape_name
		shape.shape = BoxShape3D.new()
		body.add_child(shape)
	shape.disabled = box.size == Vector3.ZERO
	if not shape.disabled:
		(shape.shape as BoxShape3D).size = box.size
		shape.position = box.get_center()


func _refresh_inside(plates_width: float, plates_depth: float) -> void:
	if _external_io_anchor:
		return
	if not _show_inside:
		if _inside != null:
			_inside.visible = false
			_inside.set_pickable(false)
		return
	if _inside == null:
		_inside = UI_BrainMonitor_CircuitInside.new()
		_inside.genome_changed.connect(_request_inside_refresh)
		add_child(_inside)
	_inside.visible = true
	_inside.set_pickable(true)
	var on_plates: Dictionary = {}
	for area in _get_input_cortical_areas() + _get_output_cortical_areas():
		on_plates[area.cortical_ID] = true
	_inside.tidy = _brain_monitor_tidies()
	_inside.refresh(_representing_region, on_plates, plates_width, plates_depth)


func _brain_monitor_tidies() -> bool:
	var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	return brain_monitor != null and brain_monitor.circuit_boxes.tidy


## The scene switched between the genome's layout and the tidy one.
func refresh_inside() -> void:
	_request_inside_refresh()


func get_circuit_base_world_aabb() -> AABB:
	var base := _frame_container.get_node_or_null("CircuitBase") as MeshInstance3D if is_instance_valid(_frame_container) else null
	return base.global_transform * base.get_aabb() if base != null else AABB()


## Creates a single plate mesh for inputs or outputs
func _create_single_plate(plate_size: Vector3, plate_name: String, plate_color: Color) -> MeshInstance3D:
	# Create plate mesh instance
	var plate_mesh_instance = MeshInstance3D.new()
	plate_mesh_instance.name = plate_name
	
	# Create box mesh with 1 unit thickness for better visibility
	var box_mesh = BoxMesh.new()
	box_mesh.size = Vector3(plate_size.x, 1.0, plate_size.z)  # 1 unit thickness in Y
	plate_mesh_instance.mesh = box_mesh
	
	# The floor is gray. Its front edge and arrows say whether inputs or outputs stand on it.
	plate_mesh_instance.material_override = SceneStyle.make_plate_material(plate_color)
	plate_mesh_instance.add_child(SceneStyle.make_plate_edge(box_mesh.size, plate_color, plate_name == "InputPlate"))
	
	# Note: StaticBody3D will be added separately as direct child of BrainRegion3D for proper click detection
	
	return plate_mesh_instance

func _add_plate_border(plate_node: MeshInstance3D, plate_size: Vector3, plate_color: Color) -> void:
	var existing = plate_node.get_node_or_null("PlateBorder") as Node3D
	if existing != null:
		existing.queue_free()
	var border_root = Node3D.new()
	border_root.name = "PlateBorder"
	plate_node.add_child(border_root)
	var border_material: StandardMaterial3D = SceneStyle.make_solid_material(SceneStyle.PLATE_COLOR.lightened(0.18))

	var half_x = plate_size.x / 2.0
	var half_z = plate_size.z / 2.0
	var y = PLATE_HEIGHT / 2.0 + PLATE_BORDER_HEIGHT / 2.0

	var front = MeshInstance3D.new()
	front.name = "BorderFront"
	var front_mesh = BoxMesh.new()
	front_mesh.size = Vector3(plate_size.x, PLATE_BORDER_HEIGHT, PLATE_BORDER_THICKNESS)
	front.mesh = front_mesh
	front.position = Vector3(0.0, y, -half_z + PLATE_BORDER_THICKNESS / 2.0)
	front.material_override = border_material
	front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	border_root.add_child(front)

	var back = MeshInstance3D.new()
	back.name = "BorderBack"
	var back_mesh = BoxMesh.new()
	back_mesh.size = Vector3(plate_size.x, PLATE_BORDER_HEIGHT, PLATE_BORDER_THICKNESS)
	back.mesh = back_mesh
	back.position = Vector3(0.0, y, half_z - PLATE_BORDER_THICKNESS / 2.0)
	back.material_override = border_material
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	border_root.add_child(back)

	var left = MeshInstance3D.new()
	left.name = "BorderLeft"
	var left_mesh = BoxMesh.new()
	left_mesh.size = Vector3(PLATE_BORDER_THICKNESS, PLATE_BORDER_HEIGHT, plate_size.z)
	left.mesh = left_mesh
	left.position = Vector3(-half_x + PLATE_BORDER_THICKNESS / 2.0, y, 0.0)
	left.material_override = border_material
	left.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	border_root.add_child(left)

	var right = MeshInstance3D.new()
	right.name = "BorderRight"
	var right_mesh = BoxMesh.new()
	right_mesh.size = Vector3(PLATE_BORDER_THICKNESS, PLATE_BORDER_HEIGHT, plate_size.z)
	right.mesh = right_mesh
	right.position = Vector3(half_x - PLATE_BORDER_THICKNESS / 2.0, y, 0.0)
	right.material_override = border_material
	right.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	border_root.add_child(right)

## Matches the region title's on-screen em to the top-bar header. Does not change visibility.
func apply_region_title_pixel_size(pixel_size: float, tolerance: float = 0.02) -> void:
	pixel_size *= _title_scale()
	if pixel_size <= 0.0 or _region_name_label == null or not is_instance_valid(_region_name_label):
		return
	var current_pixel_size: float = _region_name_label.pixel_size
	if current_pixel_size > 0.0 and absf(current_pixel_size - pixel_size) / current_pixel_size <= tolerance:
		return
	_region_name_label.pixel_size = pixel_size
	_lay_out_title()
	if _description_hover_label != null and is_instance_valid(_description_hover_label) and _description_hover_label.visible:
		_place_description_hover_label()


## Shared region-title Label3D. Callers parent and position it.
func _make_region_name_label() -> Label3D:
	var label := SceneLabel3D.create(
		SceneLabel3D.ROLE.REGION_TITLE,
		&"RegionNameLabel"
	)
	if _representing_region != null:
		label.text = _representing_region.friendly_name
	label.visible = true
	return label


func _add_plate_tag(plate_node: MeshInstance3D, plate_size: Vector3, label_text: String) -> void:
	var existing = plate_node.get_node_or_null("PlateTag") as Label3D
	if existing != null:
		SceneLabel3D.apply(existing, SceneLabel3D.ROLE.PLATE_TAG)
		existing.text = label_text
		return
	var label := SceneLabel3D.create(
		SceneLabel3D.ROLE.PLATE_TAG,
		&"PlateTag"
	)
	label.text = label_text
	label.position = Vector3(0.0, PLATE_LABEL_Y_OFFSET, -plate_size.z / 2.0 + PLATE_LABEL_Z_OFFSET)
	plate_node.add_child(label)

## Creates a visible placeholder using 12 thick edge rods for empty input/output plates
func _create_wireframe_placeholder_plate(plate_size: Vector3, plate_name: String, plate_color: Color) -> MeshInstance3D:
	# Container node; children will form the edges
	var plate_mesh_instance = MeshInstance3D.new()
	plate_mesh_instance.name = plate_name + "_Wireframe"
	plate_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	
	# Half dimensions for positioning
	var half_x = plate_size.x / 2.0
	var half_y = plate_size.y / 2.0
	var half_z = plate_size.z / 2.0
	
	# Unshaded emissive edge material for high visibility
	var edge_material = StandardMaterial3D.new()
	edge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge_material.albedo_color = Color(plate_color.r, plate_color.g, plate_color.b, 1.0)
	edge_material.flags_unshaded = true
	edge_material.flags_transparent = false
	edge_material.flags_do_not_receive_shadows = true
	edge_material.flags_disable_ambient_light = true
	edge_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	edge_material.emission_enabled = true
	edge_material.emission = Color(plate_color.r * 0.6, plate_color.g * 0.6, plate_color.b * 0.6)
	
	# Edge thickness
	var edge_thickness: float = 0.25
	
	# 4 edges along X (front/back, top/bottom)
	for y_index in 2:
		var y: float = -half_y if y_index == 0 else half_y
		for z_index in 2:
			var z: float = -half_z if z_index == 0 else half_z
			var rod_x = MeshInstance3D.new()
			rod_x.name = "Edge_X_%s_%s" % [str(y), str(z)]
			var bm_x = BoxMesh.new()
			bm_x.size = Vector3(plate_size.x, edge_thickness, edge_thickness)
			rod_x.mesh = bm_x
			rod_x.position = Vector3(0.0, y, z)
			rod_x.material_override = edge_material
			rod_x.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			plate_mesh_instance.add_child(rod_x)
	# 4 edges along Y (front/back, left/right)
	for z_index in 2:
		var z: float = -half_z if z_index == 0 else half_z
		for x_index in 2:
			var x: float = -half_x if x_index == 0 else half_x
			var rod_y = MeshInstance3D.new()
			rod_y.name = "Edge_Y_%s_%s" % [str(x), str(z)]
			var bm_y = BoxMesh.new()
			bm_y.size = Vector3(edge_thickness, plate_size.y, edge_thickness)
			rod_y.mesh = bm_y
			rod_y.position = Vector3(x, 0.0, z)
			rod_y.material_override = edge_material
			rod_y.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			plate_mesh_instance.add_child(rod_y)
	# 4 edges along Z (left/right, top/bottom)
	for y_index in 2:
		var y: float = -half_y if y_index == 0 else half_y
		for x_index in 2:
			var x: float = -half_x if x_index == 0 else half_x
			var rod_z = MeshInstance3D.new()
			rod_z.name = "Edge_Z_%s_%s" % [str(x), str(y)]
			var bm_z = BoxMesh.new()
			bm_z.size = Vector3(edge_thickness, edge_thickness, plate_size.z)
			rod_z.mesh = bm_z
			rod_z.position = Vector3(x, y, 0.0)
			rod_z.material_override = edge_material
			rod_z.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			plate_mesh_instance.add_child(rod_z)
	
	return plate_mesh_instance

## Creates a solid "mother" plate used as a binder under all region plates
func _create_mother_plate(size: Vector3, plate_name: String, plate_color: Color) -> MeshInstance3D:
	var plate_mesh_instance = MeshInstance3D.new()
	plate_mesh_instance.name = plate_name
	
	var box_mesh = BoxMesh.new()
	box_mesh.size = size
	plate_mesh_instance.mesh = box_mesh
	
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = plate_color
	material.emission_enabled = true
	material.emission = Color(plate_color.r * 0.2, plate_color.g * 0.2, plate_color.b * 0.2, plate_color.a)
	material.emission_energy = 0.2
	material.flags_unshaded = true
	material.flags_transparent = false
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	material.flags_do_not_receive_shadows = true
	material.flags_disable_ambient_light = true
	plate_mesh_instance.material_override = material
	plate_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	
	return plate_mesh_instance

## Logs oversized BoxMesh instances to isolate large green boxes
func _log_large_box_meshes(context: String) -> void:
	if not _enable_large_box_logging:
		return
	# Only report unusually large boxes to avoid log spam.
	var size_threshold = Vector3(200.0, 20.0, 2.0)
	for node in get_children():
		_log_large_box_meshes_recursive(node, context, size_threshold)

func _log_large_box_meshes_recursive(node: Node, context: String, size_threshold: Vector3) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var box_mesh := mesh_instance.mesh as BoxMesh
		if box_mesh != null:
			var size = box_mesh.size
			var scale = mesh_instance.global_transform.basis.get_scale()
			var effective_size = Vector3(abs(scale.x) * size.x, abs(scale.y) * size.y, abs(scale.z) * size.z)
			if effective_size.x >= size_threshold.x or effective_size.y >= size_threshold.y or effective_size.z >= size_threshold.z:
				var color = "none"
				if mesh_instance.material_override is StandardMaterial3D:
					color = str((mesh_instance.material_override as StandardMaterial3D).albedo_color)
				print("LARGE BOX [%s]: node=%s path=%s size=%s scale=%s effective=%s local_pos=%s color=%s" % [
					context,
					node.name,
					mesh_instance.get_path(),
					size,
					scale,
					effective_size,
					mesh_instance.position,
					color
				])
	if node is CollisionShape3D:
		var collision := node as CollisionShape3D
		var box_shape := collision.shape as BoxShape3D
		if box_shape != null:
			var size_shape = box_shape.size
			var shape_scale = collision.global_transform.basis.get_scale()
			var effective_shape_size = Vector3(abs(shape_scale.x) * size_shape.x, abs(shape_scale.y) * size_shape.y, abs(shape_scale.z) * size_shape.z)
			if effective_shape_size.x >= size_threshold.x or effective_shape_size.y >= size_threshold.y or effective_shape_size.z >= size_threshold.z:
				print("🧪 LARGE COLLISION [%s]: node=%s path=%s size=%s scale=%s effective=%s local_pos=%s" % [
					context,
					node.name,
					collision.get_path(),
					size_shape,
					shape_scale,
					effective_shape_size,
					collision.position
				])
	for child in node.get_children():
		_log_large_box_meshes_recursive(child, context, size_threshold)

## Returns a click area, reusing existing nodes when possible
func _get_or_create_click_area(name: String, existing: StaticBody3D) -> StaticBody3D:
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		existing.input_ray_pickable = true
		return existing
	var found := get_node_or_null(name) as StaticBody3D
	if found != null and not found.is_queued_for_deletion():
		found.input_ray_pickable = true
		return found
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = 1
	body.collision_mask = 1
	body.input_ray_pickable = true
	add_child(body)
	return body

## Ensures a click area has a BoxShape3D of the desired size
func _update_click_area_shape(click_area: StaticBody3D, size: Vector3) -> void:
	var collision_shape := click_area.get_node_or_null("CollisionShape") as CollisionShape3D
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape"
		click_area.add_child(collision_shape)
	var box_shape := collision_shape.shape as BoxShape3D
	if box_shape == null:
		box_shape = BoxShape3D.new()
	box_shape.size = size
	collision_shape.shape = box_shape

## Returns the hover warning label for a plate if present
func _get_plate_hover_warning(plate_name: String) -> Label3D:
	if _frame_container == null:
		return null
	var plate := _frame_container.get_node_or_null(plate_name) as MeshInstance3D
	if plate == null:
		return null
	return plate.get_node_or_null("HoverWarning") as Label3D

## Shows the UI hover overlay for a plate
func _show_plate_hover(plate_label: String) -> void:
	if _representing_region == null:
		return
	if not _io_pair_spec.is_empty():
		var io_text: String = io_pair_hover_text(plate_label)
		var io_bm: UI_BrainMonitor_3DScene = BV.UI.get_active_brain_monitor()
		if io_text != "" and io_bm and io_bm._UI_layer_for_BM:
			io_bm._UI_layer_for_BM.show_io_plate_hover(io_text)
		return
	var bm: UI_BrainMonitor_3DScene = BV.UI.get_active_brain_monitor()
	if bm and bm._UI_layer_for_BM:
		bm._UI_layer_for_BM.show_plate_hover(_representing_region.friendly_name, plate_label)

## Clears the UI hover overlay
func _clear_plate_hover() -> void:
	var bm: UI_BrainMonitor_3DScene = BV.UI.get_active_brain_monitor()
	if bm and bm._UI_layer_for_BM:
		bm._UI_layer_for_BM.clear_plate_hover()

## Handles input plate hover enter
func _on_input_plate_mouse_entered() -> void:
	var warn := _get_plate_hover_warning("InputPlate")
	if warn:
		warn.visible = true
	_show_plate_hover("Input plate")
	hide_region_description_tooltip()

## Handles input plate hover exit
func _on_input_plate_mouse_exited() -> void:
	var warn := _get_plate_hover_warning("InputPlate")
	if warn:
		warn.visible = false
	_clear_plate_hover()

## Handles output plate hover enter
func _on_output_plate_mouse_entered() -> void:
	var warn := _get_plate_hover_warning("OutputPlate")
	if warn:
		warn.visible = true
	_show_plate_hover("Output plate")
	hide_region_description_tooltip()

## Handles output plate hover exit
func _on_output_plate_mouse_exited() -> void:
	var warn := _get_plate_hover_warning("OutputPlate")
	if warn:
		warn.visible = false
	_clear_plate_hover()

## Handles mother plate hover enter
func _on_mother_plate_mouse_entered() -> void:
	_show_plate_hover("")
	show_region_description_tooltip()

## Handles mother plate hover exit
func _on_mother_plate_mouse_exited() -> void:
	_clear_plate_hover()


func _on_region_label_mouse_entered() -> void:
	_show_plate_hover("")
	show_region_description_tooltip()


func _on_region_label_mouse_exited() -> void:
	_clear_plate_hover()


## 3D scene equivalent of the Circuit Builder description tooltip: a Label3D under the title.
func show_region_description_tooltip() -> void:
	if _representing_region == null:
		return
	var text: String = FEAGIUtils.brain_region_description_tooltip_text(_representing_region.description)
	if text.is_empty():
		hide_region_description_tooltip()
		return
	_description_hover_pending = text
	_present_description_hover_label()


func hide_region_description_tooltip() -> void:
	_description_hover_pending = ""
	if _description_hover_timer != null:
		_description_hover_timer.stop()
	if _description_hover_label != null and is_instance_valid(_description_hover_label):
		_description_hover_label.visible = false


func _ensure_description_hover_timer() -> void:
	if _description_hover_timer != null and is_instance_valid(_description_hover_timer):
		return
	_description_hover_timer = Timer.new()
	_description_hover_timer.name = "RegionDescriptionHoverDelay"
	_description_hover_timer.one_shot = true
	_description_hover_timer.wait_time = DESCRIPTION_HOVER_DELAY_SEC
	add_child(_description_hover_timer)
	_description_hover_timer.timeout.connect(_on_description_hover_delay_timeout)


func _on_description_hover_delay_timeout() -> void:
	if _description_hover_pending.is_empty():
		return
	_present_description_hover_label()


func _ensure_description_hover_label() -> void:
	if _description_hover_label != null and is_instance_valid(_description_hover_label):
		_reparent_description_under_title()
		return
	_description_hover_label = SceneLabel3D.create(
		SceneLabel3D.ROLE.REGION_DESCRIPTION,
		&"RegionDescriptionLabel"
	)
	_description_hover_label.visible = false
	_reparent_description_under_title()


func _reparent_description_under_title() -> void:
	if _description_hover_label == null or not is_instance_valid(_description_hover_label):
		return
	var parent_3d: Node3D = _region_name_label
	if parent_3d == null:
		parent_3d = _frame_container
	if parent_3d == null:
		parent_3d = self
	if _description_hover_label.get_parent() == parent_3d:
		return
	var prev: Node = _description_hover_label.get_parent()
	if prev != null:
		prev.remove_child(_description_hover_label)
	parent_3d.add_child(_description_hover_label)


func _present_description_hover_label() -> void:
	_ensure_description_hover_label()
	if _description_hover_label == null:
		return
	_description_hover_label.text = shortened(_description_hover_pending, SceneLabel3D.REGION_DESCRIPTION_LONGEST)
	_place_description_hover_label()
	_description_hover_label.visible = true


## The start of a long text, cut between two words.
static func shortened(text: String, longest: int) -> String:
	text = " ".join(text.split("\n", false))
	if text.length() <= longest:
		return text
	var cut: int = text.rfind(" ", longest)
	return text.left(cut if cut > longest / 2 else longest).rstrip(" ,.;:") + "…"


func _place_description_hover_label() -> void:
	if _description_hover_label == null or not is_instance_valid(_description_hover_label):
		return
	_reparent_description_under_title()
	if _region_name_label == null or not is_instance_valid(_region_name_label):
		return
	var font: Font = _region_name_label.font
	var font_size: int = _region_name_label.font_size
	var title_px: Vector2 = font.get_string_size(
		_region_name_label.text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size
	)
	_description_hover_label.pixel_size = _region_name_label.pixel_size * TITLE_COUNT_SCALE # as small as the counts under the name
	_description_hover_label.width = SceneLabel3D.REGION_DESCRIPTION_WRAP_WIDTH_PX
	_description_hover_label.position = Vector3.ZERO
	_description_hover_label.offset = FEAGIUtils.region_title_description_pixel_offset(
		title_px,
		font.get_height(font_size),
		_region_name_label.pixel_size,
		_description_hover_label.pixel_size
	) + _region_name_label.offset * (_region_name_label.pixel_size / _description_hover_label.pixel_size)


## On-screen hit rect of the region title. Titles are fixed-size billboards drawn without depth.
## The rect is the glyph line. Label3D.get_aabb() is a billboard cube as tall as the name is wide,
## and that cube was stealing clicks from cortical areas on the plates above the title.
func get_region_title_screen_rect(camera: Camera3D) -> Rect2:
	var rect: Rect2 = get_region_title_home_screen_rect(camera)
	if rect.size != Vector2.ZERO:
		rect.position.y += _title_nudge_px
	return rect


func title_corner() -> Vector3:
	return _region_name_label.global_position if _region_name_label != null and is_instance_valid(_region_name_label) else global_position


## A name seen through a wall would look like it belongs to the circuit in front.
func set_title_behind_wall(behind: bool) -> void:
	if _region_name_label != null and is_instance_valid(_region_name_label) and _region_name_label.visible == behind:
		_region_name_label.visible = not behind
		_sync_region_label_click_area()


## Zoomed far out, a circuit is a speck under a name that is many times wider. The name then fades away.
const TITLE_GONE_SHARE: float = 0.20 ## of the name's width
const TITLE_FULL_SHARE: float = 0.45

## Returns false when nothing of the name is left.
func fade_title_with_distance(camera: Camera3D) -> bool:
	if _region_name_label == null or not is_instance_valid(_region_name_label) or _region_name_label.pixel_size <= 0.0 or _circuit_box.size == Vector3.ZERO:
		return true
	var depth: float = maxf(-camera.to_local(global_transform * _circuit_box.get_center()).z, 0.01)
	var share: float = _circuit_box.size.length() / depth / maxf(_title_text_size(_region_name_label).x * _region_name_label.pixel_size, 1e-9)
	var alpha: float = snappedf(smoothstep(TITLE_GONE_SHARE, TITLE_FULL_SHARE, share), 0.05)
	for label: Label3D in [_region_name_label] + _title_counts:
		if not is_equal_approx(label.modulate.a, alpha):
			label.modulate.a = alpha
			label.outline_modulate.a = alpha
	return alpha > 0.0


## Moves the title down the screen by this many pixels, to clear another circuit's title.
func set_region_title_nudge_px(nudge_px: float, camera: Camera3D) -> void:
	_title_nudge_px = nudge_px
	if _region_name_label == null or not is_instance_valid(_region_name_label) or _region_name_label.pixel_size <= 0.0:
		return
	# A fixed-size label is drawn at pixel_size per unit of depth.
	var ahead: Vector3 = camera.global_position - camera.global_transform.basis.z
	var unit_px: float = camera.unproject_position(ahead).distance_to(camera.unproject_position(ahead + camera.global_transform.basis.y))
	_title_nudge_font_px = nudge_px / maxf(unit_px * _region_name_label.pixel_size, 1e-9)
	_lay_out_title()


## The title's screen rect before [method set_region_title_nudge_px].
func get_region_title_home_screen_rect(camera: Camera3D) -> Rect2:
	if camera == null or _region_name_label == null or not is_instance_valid(_region_name_label):
		return Rect2()
	if not _region_name_label.visible:
		return Rect2()
	if camera.is_position_behind(_region_name_label.global_position):
		return Rect2()
	var ahead: Vector3 = camera.global_position - camera.global_transform.basis.z
	var unit_px: float = camera.unproject_position(ahead).distance_to(camera.unproject_position(ahead + camera.global_transform.basis.y))
	var font_px: float = unit_px * _region_name_label.pixel_size
	var corner: Vector2 = camera.unproject_position(_region_name_label.global_position) + Vector2(0.0, TITLE_GAP_FONT_PX * font_px)
	return Rect2(corner, _title_block_size() * font_px).grow(REGION_TITLE_SCREEN_HIT_PAD_PX)


func _project_description_hover_screen_rect(camera: Camera3D) -> Rect2:
	var points: PackedVector2Array = PackedVector2Array()
	points = _append_projected_aabb_corners(camera, _get_mother_plate_world_aabb(), points)
	points = _append_projected_aabb_corners(camera, _get_region_label_world_aabb(), points)
	return FEAGIUtils.axis_aligned_rect_from_points(points)


func _get_mother_plate_world_aabb() -> AABB:
	var mother: MeshInstance3D = get_node_or_null("RegionAssembly/MotherPlate") as MeshInstance3D
	if mother == null or not is_instance_valid(mother):
		return AABB()
	return mother.global_transform * mother.get_aabb()


func _get_region_label_world_aabb() -> AABB:
	if _region_name_label == null or not is_instance_valid(_region_name_label):
		return AABB()
	return _region_name_label.global_transform * _region_name_label.get_aabb()


func _append_projected_aabb_corners(camera: Camera3D, aabb: AABB, points: PackedVector2Array) -> PackedVector2Array:
	if aabb.size == Vector3.ZERO:
		return points
	for i in range(8):
		var corner: Vector3 = aabb.get_endpoint(i)
		if camera.is_position_behind(corner):
			continue
		points.append(camera.unproject_position(corner))
	return points


## Glyph box in label-local units. Ignores the billboard cube from [method Label3D.get_aabb].
func _region_title_glyph_mesh_xy() -> Vector2:
	if _region_name_label == null or not is_instance_valid(_region_name_label):
		return Vector2.ZERO
	var font: Font = _region_name_label.font
	if font == null:
		font = ThemeDB.fallback_font
	if font == null:
		return Vector2.ZERO
	var text_px: Vector2 = font.get_string_size(
		_region_name_label.text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		_region_name_label.font_size
	)
	return FEAGIUtils.fixed_size_label_glyph_mesh_xy(
		text_px,
		_region_name_label.pixel_size,
		float(_region_name_label.outline_size)
	)


func _sync_region_label_click_area() -> void:
	if _region_label_click_area == null or not is_instance_valid(_region_label_click_area):
		return
	if _region_name_label == null or not is_instance_valid(_region_name_label):
		return
	var mesh_xy: Vector2 = _region_title_glyph_mesh_xy()
	if mesh_xy.x <= 0.0 or mesh_xy.y <= 0.0:
		_region_label_click_area.input_ray_pickable = false
		return
	_update_click_area_shape(_region_label_click_area, Vector3(mesh_xy.x, mesh_xy.y, REGION_TITLE_CLICK_DEPTH))
	if _region_name_label.is_inside_tree() and _region_label_click_area.is_inside_tree():
		_region_label_click_area.global_position = _region_name_label.global_position
	_region_label_click_area.input_ray_pickable = true
	if not _region_label_click_area.mouse_entered.is_connected(_on_region_label_mouse_entered):
		_region_label_click_area.mouse_entered.connect(_on_region_label_mouse_entered)
	if not _region_label_click_area.mouse_exited.is_connected(_on_region_label_mouse_exited):
		_region_label_click_area.mouse_exited.connect(_on_region_label_mouse_exited)

## Adds collision bodies for clicking detection (plates and label)
func _add_collision_bodies_for_clicking(input_plate_size: Vector3, output_plate_size: Vector3, plate_gap: float) -> void:
	# Create collision body for INPUT PLATE - Front-left corner positioning
	_input_plate_click_area = _get_or_create_click_area("InputPlateClickArea", _input_plate_click_area)
	var input_collision = _input_plate_click_area
	input_collision.position.x = input_plate_size.x / 2.0  # Same as plate center position
	input_collision.position.y = PLATE_HEIGHT / 2.0  # Same as plate center position
	input_collision.position.z = -input_plate_size.z / 2.0  # Same as plate center position
	
	# Slightly thicker to guarantee hits
	_update_click_area_shape(input_collision, Vector3(input_plate_size.x, 2.0, input_plate_size.z))
	# Snap collider center to the actual plate's global center (ensures exact Z match)
	var input_plate_node: Node3D = get_node_or_null("RegionAssembly/InputPlate") as Node3D
	if input_plate_node == null:
		input_plate_node = get_node_or_null("RegionAssembly/InputPlate_Wireframe") as Node3D
	if input_plate_node != null:
		if input_plate_node.is_inside_tree():
			input_collision.global_position = input_plate_node.global_position
		else:
			input_collision.position = input_plate_node.position
	# Hover wiring for input plate
	if has_node("RegionAssembly/InputPlate"):
		if not input_collision.mouse_entered.is_connected(_on_input_plate_mouse_entered):
			input_collision.mouse_entered.connect(_on_input_plate_mouse_entered)
		if not input_collision.mouse_exited.is_connected(_on_input_plate_mouse_exited):
			input_collision.mouse_exited.connect(_on_input_plate_mouse_exited)
	
	# Create collision body for OUTPUT PLATE - Front-left corner positioning
	_output_plate_click_area = _get_or_create_click_area("OutputPlateClickArea", _output_plate_click_area)
	var output_collision = _output_plate_click_area
	var output_front_left_x = input_plate_size.x + plate_gap
	output_collision.position.x = output_front_left_x + output_plate_size.x / 2.0  # Same as plate position
	output_collision.position.y = PLATE_HEIGHT / 2.0  # Same as plate position
	output_collision.position.z = -output_plate_size.z / 2.0  # Same as plate position
	
	_update_click_area_shape(output_collision, Vector3(output_plate_size.x, 2.0, output_plate_size.z))
	# Snap collider center to the actual plate's global center (ensures exact Z match)
	var output_plate_node: Node3D = get_node_or_null("RegionAssembly/OutputPlate") as Node3D
	if output_plate_node == null:
		output_plate_node = get_node_or_null("RegionAssembly/OutputPlate_Wireframe") as Node3D
	if output_plate_node != null:
		if output_plate_node.is_inside_tree():
			output_collision.global_position = output_plate_node.global_position
		else:
			output_collision.position = output_plate_node.position
	# Hover wiring for output plate
	if has_node("RegionAssembly/OutputPlate"):
		if not output_collision.mouse_entered.is_connected(_on_output_plate_mouse_entered):
			output_collision.mouse_entered.connect(_on_output_plate_mouse_entered)
		if not output_collision.mouse_exited.is_connected(_on_output_plate_mouse_exited):
			output_collision.mouse_exited.connect(_on_output_plate_mouse_exited)
	
	# Create collision body for MOTHER PLATE (bottom binder under all plates)
	# This improves hover/click picking when the user is targeting the lower plate surface.
	var mother_plate_node: MeshInstance3D = get_node_or_null("RegionAssembly/MotherPlate") as MeshInstance3D
	if mother_plate_node != null and mother_plate_node.mesh is BoxMesh:
		_mother_plate_click_area = _get_or_create_click_area("MotherPlateClickArea", _mother_plate_click_area)
		var mother_collision = _mother_plate_click_area
		mother_collision.collision_layer = 1
		mother_collision.collision_mask = 1
		var mother_size: Vector3 = (mother_plate_node.mesh as BoxMesh).size
		# Slightly thicker to guarantee hits from above/below.
		_update_click_area_shape(mother_collision, Vector3(mother_size.x, 2.0, mother_size.z))

		# Snap collider to the actual MotherPlate center.
		if mother_plate_node.is_inside_tree():
			mother_collision.global_position = mother_plate_node.global_position
		else:
			mother_collision.position = mother_plate_node.position

		if not mother_collision.mouse_entered.is_connected(_on_mother_plate_mouse_entered):
			mother_collision.mouse_entered.connect(_on_mother_plate_mouse_entered)
		if not mother_collision.mouse_exited.is_connected(_on_mother_plate_mouse_exited):
			mother_collision.mouse_exited.connect(_on_mother_plate_mouse_exited)
	
	if _external_io_anchor:
		if _region_label_click_area != null and is_instance_valid(_region_label_click_area):
			_region_label_click_area.collision_layer = 0
			_region_label_click_area.collision_mask = 0
			_region_label_click_area.visible = false
		return

	# Create collision body for REGION LABEL
	_region_label_click_area = _get_or_create_click_area("RegionLabelClickArea", _region_label_click_area)
	var label_collision = _region_label_click_area
	# Position collision same as label (centered across all plates)  
	var collision_total_width = input_plate_size.x + PLATE_GAP + output_plate_size.x
	var collision_center_x = collision_total_width / 2.0
	label_collision.position = Vector3(collision_center_x, -3.0, 2.0)  # Centered horizontally, 2 units closer to viewer
	
	label_collision.input_ray_pickable = false
	_sync_region_label_click_area()
	

## Creates a connecting bridge between input and output plates  
func _create_connecting_bridge(input_size: Vector3, output_size: Vector3, spacing: float) -> void:
	var bridge = MeshInstance3D.new()
	bridge.name = "ConnectingBridge"
	
	# Create a thin bridge mesh
	var bridge_mesh = BoxMesh.new()
	bridge_mesh.size = Vector3(spacing, 0.2, 1.0)  # Thin bridge
	bridge.mesh = bridge_mesh
	
	# Bridge material (darker, more subtle)
	var bridge_material = StandardMaterial3D.new()
	bridge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bridge_material.albedo_color = Color(0.3, 0.3, 0.3, 0.6)  # Dark gray, semi-transparent
	bridge_material.flags_unshaded = true
	bridge_material.flags_transparent = true
	bridge.material_override = bridge_material
	
	# Position bridge between plates
	bridge.position.x = 0.0  # Centered between plates
	bridge.position.y = -1.0  # Same level as plates
	bridge.position.z = 0.0
	
	_frame_container.add_child(bridge)
	# print("  🌉 ConnectingBridge: Created bridge between input and output plates")

## Template relative position of [param area] within its cortical group, or null when the cached
## template (types endpoint, key = the area's subtype) has none for its subunit index.
func _template_rel_for_area(area: AbstractCorticalArea) -> Variant:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	var cache = FeagiCore.feagi_local_cache
	var pool: Dictionary = cache.IPU_templates if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU else cache.OPU_templates
	var template: Variant = pool.get(StringName(area.cortical_subtype), null)
	if not (template is CorticalTemplate):
		return null
	return IOPlatesLib.template_relative_position((template as CorticalTemplate).unit_default_topology, area.subunit_id)


## Template default size of [param area]'s subunit, or null.
func _template_dim_for_area(area: AbstractCorticalArea) -> Variant:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	var cache = FeagiCore.feagi_local_cache
	var pool: Dictionary = cache.IPU_templates if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU else cache.OPU_templates
	var template: Variant = pool.get(StringName(area.cortical_subtype), null)
	if not (template is CorticalTemplate):
		return null
	return IOPlatesLib.template_dimensions((template as CorticalTemplate).unit_default_topology, area.subunit_id)


## Cortical-group block layout for the areas of one IO plate (see IOPlates.block_layout).
func _io_block_layout(areas: Array) -> Dictionary:
	var entries: Array = []
	for area in areas:
		var ca: AbstractCorticalArea = area
		ca.ensure_unit_subunit_ids_from_cortical_id()
		entries.append({
			"id": String(ca.cortical_ID),
			"subtype": ca.normalized_subtype(),
			"unit": ca.unit_id,
			"subunit": ca.subunit_id,
			"size": _plate_area_drawn_size(ca),
			"rel": _template_rel_for_area(ca),
			"tdim": _template_dim_for_area(ca),
		})
	return IOPlatesLib.block_layout(entries, IOPlatesLib.UNASSIGNED_AREA_GAP if is_unused_io() else AREA_BUFFER_DISTANCE, PLATE_SIDE_MARGIN, PLATE_FRONT_BACK_MARGIN, AREA_ABOVE_PLATE_GAP)


## Calculates plate size for specific areas using new precise specifications
func _calculate_plate_size_for_areas(areas: Array[AbstractCorticalArea], plate_type: String) -> Vector3:
	
	# If no areas, create yellow placeholder
	if areas.size() == 0:
	# print("🧪 PLATE SIZE [%s]: 0 areas -> placeholder=%s" % [plate_type, PLACEHOLDER_PLATE_SIZE])
		return PLACEHOLDER_PLATE_SIZE
	
	if _uses_blocks():
		var block: Dictionary = _io_block_layout(areas)
		return Vector3(block["plate_width"], PLATE_HEIGHT, block["plate_depth"])
	
	# Calculate width: sum of all area widths + buffers + margins
	var total_width = 0.0
	var max_depth = 0.0
	
	for area in areas:
		total_width += area.dimensions_3D.x  # Sum all widths
		max_depth = max(max_depth, area.dimensions_3D.z)  # Find max depth
	
	# Width calculation: sum_of_widths + (count-1)*BUFFER + SIDE_MARGINS
	var plate_width = total_width + (areas.size() - 1) * AREA_BUFFER_DISTANCE + (PLATE_SIDE_MARGIN * 2.0)
	
	# Depth calculation: max_depth + FRONT_BACK_MARGINS  
	var plate_depth = max_depth + (PLATE_FRONT_BACK_MARGIN * 2.0)
	
	# Height is always constant
	var plate_height = PLATE_HEIGHT
	var size = Vector3(plate_width, plate_height, plate_depth)
	# print("🧪 PLATE SIZE [%s]: areas=%d total_width=%.2f max_depth=%.2f size=%s" % [plate_type, areas.size(), total_width, max_depth, size])
	return size

## Creates a custom wireframe cube mesh using line topology (DEPRECATED - replaced by plate)
func _create_wireframe_cube_mesh(size: Vector3) -> ArrayMesh:
	var array_mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var half = size / 2.0
	
	# Define 8 vertices of the cube
	var vertices = PackedVector3Array()
	vertices.append(Vector3(-half.x, -half.y, -half.z))  # 0: bottom-back-left
	vertices.append(Vector3(half.x, -half.y, -half.z))   # 1: bottom-back-right
	vertices.append(Vector3(half.x, -half.y, half.z))    # 2: bottom-front-right
	vertices.append(Vector3(-half.x, -half.y, half.z))   # 3: bottom-front-left
	vertices.append(Vector3(-half.x, half.y, -half.z))   # 4: top-back-left
	vertices.append(Vector3(half.x, half.y, -half.z))    # 5: top-back-right
	vertices.append(Vector3(half.x, half.y, half.z))     # 6: top-front-right
	vertices.append(Vector3(-half.x, half.y, half.z))    # 7: top-front-left
	
	# Define 12 edges (lines) connecting the vertices
	var indices = PackedInt32Array()
	# Bottom face edges
	indices.append_array([0, 1, 1, 2, 2, 3, 3, 0])
	# Top face edges  
	indices.append_array([4, 5, 5, 6, 6, 7, 7, 4])
	# Vertical edges connecting bottom to top
	indices.append_array([0, 4, 1, 5, 2, 6, 3, 7])
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	
	# Create the mesh surface with LINE primitive
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	
	return array_mesh

## Creates containers for input and output areas
func _create_containers() -> void:
	_input_areas_container = Node3D.new()
	_input_areas_container.name = "InputAreas"
	add_child(_input_areas_container)
	
	_output_areas_container = Node3D.new()
	_output_areas_container.name = "OutputAreas"
	add_child(_output_areas_container)
	
	# Position containers (input on left, output in middle)
	_input_areas_container.position = Vector3(-INPUT_OUTPUT_SPACING, 0, 0)
	_output_areas_container.position = Vector3(0, 0, 0)  # Center position

func _ensure_plate_cortical_visualization(brain_monitor_3d: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> UI_BrainMonitor_CorticalArea:
	if _external_io_anchor:
		return brain_monitor_3d.add_external_io_cortical_area(area)
	return brain_monitor_3d.add_cortical_area(area)


## Populates the plate with cortical areas based on I/O classification
func _populate_cortical_areas() -> void:
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas()
	var debug_regions := _region_reload_debug_enabled()
	if debug_regions:
		print("[REGION-DBG][Plate] populate region_id=%s inputs=%d outputs=%d partials=%d" % [
			String(_representing_region.region_ID) if _representing_region != null else "none",
			input_areas.size(),
			output_areas.size(),
			_representing_region.partial_mappings.size() if _representing_region != null else -1,
		])
	
	
	# Get reference to the 3D scene that manages all cortical area visualizations
	# print("  🔍 Searching for UI_BrainMonitor_3DScene parent...")
	# print("    - Current parent: %s" % get_parent())
	# print("    - Grandparent: %s" % (get_parent().get_parent() if get_parent() else "none"))
	
	var brain_monitor_3d: UI_BrainMonitor_3DScene = get_parent().get_parent() as UI_BrainMonitor_3DScene
	if not brain_monitor_3d:
		# Try different parent paths
		var current_node = self
		var search_depth = 0
		while current_node and search_depth < 5:
			current_node = current_node.get_parent()
			search_depth += 1
			# print("    - Checking parent level %d: %s (type: %s)" % [search_depth, current_node, current_node.get_class() if current_node else "none"])
			if current_node is UI_BrainMonitor_3DScene:
				brain_monitor_3d = current_node as UI_BrainMonitor_3DScene
				# print("    ✅ Found UI_BrainMonitor_3DScene at level %d!" % search_depth)
				break
		
		if not brain_monitor_3d:
			# print("  ❌ Could not find UI_BrainMonitor_3DScene parent anywhere!")
			return
	
	# A both-way area keeps its primary copy on the Inputs plate and gets a twin on the Outputs plate.
	var both_way_ids: Array[StringName] = []
	for both_way_area in _get_both_way_cortical_areas():
		both_way_ids.append(both_way_area.cortical_ID)
	
	# Move input area visualizations from main scene to our plate
	for i in input_areas.size():
		var area = input_areas[i]
		var existing_viz = brain_monitor_3d.get_cortical_area_visualization(area.cortical_ID)
		
		if not existing_viz:
			# CRITICAL FIX: Create the cortical area visualization if it doesn't exist
			# print("    🏗️ Creating missing visualization for input area %s" % area.cortical_ID)
			existing_viz = _ensure_plate_cortical_visualization(brain_monitor_3d, area)
			if not existing_viz:
				# print("      ❌ Failed to create visualization for input area %s" % area.cortical_ID)
				continue
		
		# Check if visualization is already correctly positioned on input plate
		if existing_viz.get_parent() == _input_areas_container:
			# Re-enforce signal disconnections even when already parented correctly.
			# Cache/agent reload paths can reconnect these and cause root-relative drift.
			if area.coordinates_3D_updated.is_connected(existing_viz.set_new_position):
				area.coordinates_3D_updated.disconnect(existing_viz.set_new_position)
			if existing_viz._dda_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.disconnect(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate)
			if existing_viz._directpoints_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.disconnect(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate)
			# print("    ✅ Input area %s already correctly positioned on input plate, skipping repositioning" % area.cortical_ID)
			_cortical_area_visualizations[area.cortical_ID] = existing_viz
			var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
			if not area.dimensions_3D_updated.is_connected(dimensions_cb):
				area.dimensions_3D_updated.connect(dimensions_cb)
			continue
		
		var old_parent = existing_viz.get_parent()
		
		# CRITICAL: Disconnect coordinate update signals to prevent fighting parent-child movement
		if area.coordinates_3D_updated.is_connected(existing_viz.set_new_position):
			area.coordinates_3D_updated.disconnect(existing_viz.set_new_position)
		
		# Also disconnect renderer coordinate updates
		if existing_viz._dda_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate)
			
		if existing_viz._directpoints_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate)
		
		# CRITICAL: Also disconnect dimension update signals to prevent position conflicts
		if existing_viz._dda_renderer != null and area.dimensions_3D_updated.is_connected(existing_viz._dda_renderer.update_dimensions):
			area.dimensions_3D_updated.disconnect(existing_viz._dda_renderer.update_dimensions)
			
		if existing_viz._directpoints_renderer != null and area.dimensions_3D_updated.is_connected(existing_viz._directpoints_renderer.update_dimensions):
			area.dimensions_3D_updated.disconnect(existing_viz._directpoints_renderer.update_dimensions)
		
		existing_viz.get_parent().remove_child(existing_viz)
		_input_areas_container.add_child(existing_viz)
		# Register before subscribing so a dimension signal emitted during placement can resolve the volume.
		_cortical_area_visualizations[area.cortical_ID] = existing_viz
		# Connect to our custom dimension update handler that preserves brain region positioning
		var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
		if not area.dimensions_3D_updated.is_connected(dimensions_cb):
			area.dimensions_3D_updated.connect(dimensions_cb)
		# _scale_cortical_area_visualization(existing_viz, 0.8)  # Removed - preserve original cortical area dimensions
		_position_cortical_area_on_plate(existing_viz, i, input_areas.size(), true)  # true = is_input
	
	# Move output area visualizations from main scene to our plate
	for i in output_areas.size():
		var area = output_areas[i]
		if area.cortical_ID in both_way_ids:
			# Its primary copy is on the Inputs plate. The twin is mounted below.
			continue
		var existing_viz = brain_monitor_3d.get_cortical_area_visualization(area.cortical_ID)
		
		if not existing_viz:
			# CRITICAL FIX: Create the cortical area visualization if it doesn't exist
			# print("    🏗️ Creating missing visualization for output area %s" % area.cortical_ID)
			existing_viz = _ensure_plate_cortical_visualization(brain_monitor_3d, area)
			if not existing_viz:
				# print("      ❌ Failed to create visualization for output area %s" % area.cortical_ID)
				continue
		
		# Check if visualization is already correctly positioned on output plate
		if existing_viz.get_parent() == _output_areas_container:
			# Re-enforce signal disconnections even when already parented correctly.
			# Cache/agent reload paths can reconnect these and cause root-relative drift.
			if area.coordinates_3D_updated.is_connected(existing_viz.set_new_position):
				area.coordinates_3D_updated.disconnect(existing_viz.set_new_position)
			if existing_viz._dda_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.disconnect(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate)
			if existing_viz._directpoints_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.disconnect(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate)
			# print("    ✅ Output area %s already correctly positioned on output plate, skipping repositioning" % area.cortical_ID)
			_cortical_area_visualizations[area.cortical_ID] = existing_viz
			var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
			if not area.dimensions_3D_updated.is_connected(dimensions_cb):
				area.dimensions_3D_updated.connect(dimensions_cb)
			continue
		
		var old_parent = existing_viz.get_parent()
		
		# CRITICAL: Disconnect coordinate update signals to prevent fighting parent-child movement
		if area.coordinates_3D_updated.is_connected(existing_viz.set_new_position):
			area.coordinates_3D_updated.disconnect(existing_viz.set_new_position)
		
		# Also disconnect renderer coordinate updates
		if existing_viz._dda_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(existing_viz._dda_renderer.update_position_with_new_FEAGI_coordinate)
			
		if existing_viz._directpoints_renderer != null and area.coordinates_3D_updated.is_connected(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(existing_viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate)
		
		# CRITICAL: Also disconnect dimension update signals to prevent position conflicts
		if existing_viz._dda_renderer != null and area.dimensions_3D_updated.is_connected(existing_viz._dda_renderer.update_dimensions):
			area.dimensions_3D_updated.disconnect(existing_viz._dda_renderer.update_dimensions)
			
		if existing_viz._directpoints_renderer != null and area.dimensions_3D_updated.is_connected(existing_viz._directpoints_renderer.update_dimensions):
			area.dimensions_3D_updated.disconnect(existing_viz._directpoints_renderer.update_dimensions)
		
		existing_viz.get_parent().remove_child(existing_viz)
		_output_areas_container.add_child(existing_viz)
		# Register before subscribing so a dimension signal emitted during placement can resolve the volume.
		_cortical_area_visualizations[area.cortical_ID] = existing_viz
		# Connect to our custom dimension update handler that preserves brain region positioning
		var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
		if not area.dimensions_3D_updated.is_connected(dimensions_cb):
			area.dimensions_3D_updated.connect(dimensions_cb)
		# _scale_cortical_area_visualization(existing_viz, 0.8)  # Removed - preserve original cortical area dimensions
		_position_cortical_area_on_plate(existing_viz, i, output_areas.size(), false)  # false = is_output
	
	# A both-way area also gets its Outputs-plate copy. The primary copy stays on the Inputs plate.
	for i in output_areas.size():
		var twin_area: AbstractCorticalArea = output_areas[i]
		if twin_area.cortical_ID in both_way_ids:
			_mount_output_twin(brain_monitor_3d, twin_area, i, output_areas.size())
	for twin_id in _cortical_area_twin_visualizations.keys():
		if twin_id not in both_way_ids:
			brain_monitor_3d.release_output_twin_visualization(twin_id)
			_cortical_area_twin_visualizations.erase(twin_id)
	
	if debug_regions:
		print("[REGION-DBG][Plate] populate done region_id=%s input_nodes=%d output_nodes=%d total_plate_viz=%d" % [
			String(_representing_region.region_ID) if _representing_region != null else "none",
			_input_areas_container.get_child_count() if _input_areas_container != null else -1,
			_output_areas_container.get_child_count() if _output_areas_container != null else -1,
			_cortical_area_visualizations.size(),
		])
	
	# Adjust frame size based on content
	_adjust_frame_size(input_areas.size(), output_areas.size())
	
	# Final verification of parenting
	# print("🔍 FINAL PARENTING CHECK:")
	# print("  📥 Input container children: %d" % _input_areas_container.get_child_count())
	# print("  📤 Output container children: %d" % _output_areas_container.get_child_count())
	# print("  🏗️ Brain region total children: %d" % get_child_count())
	# print("  ✅ Cortical areas should now move WITH brain region (signals disconnected)")

## Mounts the Outputs-plate copy of a both-way area. The scene creates the node; this plate positions it.
func _mount_output_twin(brain_monitor_3d: UI_BrainMonitor_3DScene, area: AbstractCorticalArea, index: int, total_count: int) -> void:
	if brain_monitor_3d.get_cortical_area_visualization(area.cortical_ID) == null:
		return
	var twin: UI_BrainMonitor_CorticalArea = brain_monitor_3d.ensure_output_twin_visualization(area)
	if twin == null:
		return
	_detach_feagi_driven_placement(area, twin)
	_cortical_area_twin_visualizations[area.cortical_ID] = twin
	var dimensions_cb := _io_dimensions_callback(area.cortical_ID)
	if not area.dimensions_3D_updated.is_connected(dimensions_cb):
		area.dimensions_3D_updated.connect(dimensions_cb)
	if twin.get_parent() == _output_areas_container:
		return
	var old_parent: Node = twin.get_parent()
	if old_parent != null:
		old_parent.remove_child(twin)
	_output_areas_container.add_child(twin)
	_position_cortical_area_on_plate(twin, index, total_count, false)


## A plate-mounted volume moves only with its plate. Drop the FEAGI coordinate and size subscriptions.
func _detach_feagi_driven_placement(area: AbstractCorticalArea, viz: UI_BrainMonitor_CorticalArea) -> void:
	if area.coordinates_3D_updated.is_connected(viz.set_new_position):
		area.coordinates_3D_updated.disconnect(viz.set_new_position)
	for renderer in [viz._dda_renderer, viz._directpoints_renderer]:
		if renderer == null or not is_instance_valid(renderer):
			continue
		if area.coordinates_3D_updated.is_connected(renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(renderer.update_position_with_new_FEAGI_coordinate)
		if area.dimensions_3D_updated.is_connected(renderer.update_dimensions):
			area.dimensions_3D_updated.disconnect(renderer.update_dimensions)


## Outputs-plate copy of a both-way area, or null.
func _hosted_output_twin(cortical_id: StringName) -> UI_BrainMonitor_CorticalArea:
	var twin_any: Variant = _cortical_area_twin_visualizations.get(cortical_id)
	if twin_any == null or not is_instance_valid(twin_any):
		if _cortical_area_twin_visualizations.has(cortical_id):
			_cortical_area_twin_visualizations.erase(cortical_id)
		return null
	return twin_any as UI_BrainMonitor_CorticalArea


## Applies a new size to the Outputs-plate copy without moving it. Mirrors the primary copy's handling.
func _apply_io_dimensions_to_twin(twin: UI_BrainMonitor_CorticalArea, new_dimensions: Vector3i) -> void:
	if twin._dda_renderer != null:
		twin._dda_renderer._dimensions = new_dimensions
		if twin._dda_renderer._static_body != null:
			twin._dda_renderer._static_body.scale = new_dimensions
		if twin._dda_renderer._DDA_mat != null:
			twin._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_x", new_dimensions.x)
			twin._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_y", new_dimensions.y)
			twin._dda_renderer._DDA_mat.set_shader_parameter("voxel_count_z", new_dimensions.z)
			var max_dim_size: int = max(new_dimensions.x, new_dimensions.y, new_dimensions.z)
			var calculated_depth: int = maxi(ceili(log(float(max_dim_size)) / log(2.0)), 1)
			twin._dda_renderer._DDA_mat.set_shader_parameter("shared_SVO_depth", calculated_depth)
	if twin._directpoints_renderer != null:
		var current_position = twin._directpoints_renderer._position_godot_space
		twin._directpoints_renderer.update_dimensions(new_dimensions)
		if twin._directpoints_renderer._position_godot_space != current_position:
			twin._directpoints_renderer._static_body.position = current_position
			twin._directpoints_renderer._position_godot_space = current_position


## Puts both renderers of a volume (and their labels) at a world position.
func _place_visualization_at_world(viz: UI_BrainMonitor_CorticalArea, desired_world_pos: Vector3) -> void:
	for renderer in [viz._dda_renderer, viz._directpoints_renderer]:
		if renderer == null or not is_instance_valid(renderer) or renderer._static_body == null:
			continue
		renderer._static_body.global_position = desired_world_pos
		if renderer._friendly_name_label != null:
			var label_y_offset = -(renderer._static_body.scale.y / 2.0 + 2.0)
			renderer._friendly_name_label.global_position = desired_world_pos + Vector3(0, label_y_offset, 0)


## Scales a cortical area visualization by scaling the 3D bodies within the renderers
func _scale_cortical_area_visualization(cortical_viz: UI_BrainMonitor_CorticalArea, scale_factor: float) -> void:
	# Scale the DDA renderer's static body if it exists
	if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
		cortical_viz._dda_renderer._static_body.scale = Vector3.ONE * scale_factor
		# Also scale the label if it exists
		if cortical_viz._dda_renderer._friendly_name_label != null:
			cortical_viz._dda_renderer._friendly_name_label.scale = Vector3.ONE * scale_factor
	
	# Scale the DirectPoints renderer's static body if it exists  
	if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
		cortical_viz._directpoints_renderer._static_body.scale = Vector3.ONE * scale_factor
		# Also scale the label if it exists
		if cortical_viz._directpoints_renderer._friendly_name_label != null:
			cortical_viz._directpoints_renderer._friendly_name_label.scale = Vector3.ONE * scale_factor
	
	# print("    📏 Scaled cortical area %s renderer bodies to %s" % [cortical_viz.cortical_area.cortical_ID, scale_factor])  # Suppressed to reduce log overflow

## Positions a cortical area on the plate using generated absolute coordinates
func _position_cortical_area_on_plate(cortical_viz: UI_BrainMonitor_CorticalArea, index: int, total_count: int, area_type) -> void:
	# Use generated coordinates instead of hardcoded positioning
	var cortical_id = cortical_viz.cortical_area.cortical_ID
	var new_position = Vector3(0, 0, 0)  # fallback
	var found_generated_coords = false
	
	# Look for cortical area in generated coordinates
	
	# Determine area type and search location
	var is_input = false
	var is_output = false 
	
	if area_type is bool:
		is_input = (area_type == true)
		is_output = (area_type == false)
	elif area_type is String:
		if area_type == "input":
			is_input = true
		elif area_type == "output":
			is_output = true
	
	# Look for this cortical area in the generated coordinates
	var areas_to_search: Array
	if is_input:
		areas_to_search = _generated_io_coordinates.inputs
	elif is_output:
		areas_to_search = _generated_io_coordinates.outputs
	else:
		push_error("BrainRegion3D: Invalid area_type %s for cortical area %s" % [area_type, cortical_id])
		return
	
	for area_data in areas_to_search:
		if area_data.area_id == cortical_id:
			# Convert generated absolute FEAGI coordinates to relative position within brain region
			var absolute_feagi_coords = Vector3(area_data.new_coordinates)
			var brain_region_coords = Vector3(_plate_anchor_feagi())
			var relative_position = absolute_feagi_coords - brain_region_coords
			new_position = Vector3(relative_position.x, relative_position.y, relative_position.z)  # Use generated Y coordinate
			found_generated_coords = true
			break
	
	if not found_generated_coords:
		push_error("BrainRegion3D: No generated coordinates found for cortical area %s - this should not happen!" % cortical_id)
		return
	
	var side_label = ""
	if is_input:
		side_label = "INPUT (left, light green)"
	elif is_output:
		side_label = "OUTPUT (middle, darker green)"
	
	
	# Calculate position relative to the appropriate container (InputAreas or OutputAreas)
	var container: Node3D
	if is_input:
		container = _input_areas_container
	elif is_output:
		container = _output_areas_container
	
	# Convert plate-anchor FEAGI coordinates to Godot world position (same logic as _update_position)
	var brain_region_coords = _plate_anchor_feagi()
	var brain_region_world_pos = Vector3(brain_region_coords.x, brain_region_coords.y, -brain_region_coords.z)
	
	# Calculate desired world position: apply FEAGI→Godot transform
	# X, Y add normally; Z must be inverted so areas sit INSIDE the plate (behind the front edge)
	var desired_world_pos = brain_region_world_pos + Vector3(new_position.x, new_position.y, -new_position.z)
	
	# Container position relative to brain region (from _create_containers)
	var container_offset: Vector3
	if is_input:
		container_offset = Vector3(-INPUT_OUTPUT_SPACING, 0, 0)
	elif is_output:
		container_offset = Vector3(0, 0, 0)  # Center position
	
	var container_world_pos = brain_region_world_pos + container_offset
	
	# Calculate position relative to container: desired_world - container_world.
	# This is used to keep renderer-local state coherent after reparenting onto plate containers.
	var position_relative_to_container = desired_world_pos - container_world_pos
	
	# Keep FEAGI-space cache in sync for dimension updates/rebuilds, but apply transform in world space.
	# When these visualizations are parented under region plate containers, feeding FEAGI coordinates through
	# update_position_with_new_FEAGI_coordinate() places them in root-space instead of above the plate.
	# So we compute LFF FEAGI once, then set world transform explicitly.
	# Compute lower-left-front FEAGI coordinate from absolute center FEAGI (area_data.new_coordinates)
	var dims_feagi: Vector3i = cortical_viz.cortical_area.dimensions_3D
	# absolute_feagi_coords is available earlier; re-derive center from brain region + relative new_position
	var center_feagi: Vector3i = Vector3i(Vector3(_plate_anchor_feagi()) + new_position)
	var lff_feagi: Vector3i = Vector3i(
		center_feagi.x - int(dims_feagi.x / 2),
		center_feagi.y - int(dims_feagi.y / 2),
		center_feagi.z - int(dims_feagi.z / 2)
	)
	
	# Position DDA renderer (structure + labels)
	if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
		cortical_viz._dda_renderer._position_FEAGI_space = lff_feagi
		cortical_viz._dda_renderer._position_godot_space = position_relative_to_container
		cortical_viz._dda_renderer._static_body.global_position = desired_world_pos
		cortical_viz._dda_renderer.bv_update_friendly_name_label_position()
	
	# Position DirectPoints renderer (points + labels)
	if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
		cortical_viz._directpoints_renderer._position_FEAGI_space = lff_feagi
		cortical_viz._directpoints_renderer._position_godot_space = position_relative_to_container
		cortical_viz._directpoints_renderer._static_body.global_position = desired_world_pos
		cortical_viz._directpoints_renderer.bv_update_friendly_name_label_position()

	# Rebuild lines that are on screen so a Shift hold follows the moved area.
	if cortical_viz.has_method("refresh_neural_connections_if_shown"):
		cortical_viz.refresh_neural_connections_if_shown()
	
	
	# print("    📍 Positioned %s on plate %s at Z-offset %.1f" % [cortical_viz.cortical_area.cortical_ID, side_label, z_offset])  # Suppressed to reduce log overflow

## Gets RAW input cortical areas (before filtering) - used internally
func _get_input_cortical_areas_raw() -> Array[AbstractCorticalArea]:
	return _get_input_cortical_areas_internal()

## Gets input cortical areas based on connection chain links or direct areas (INTERNAL)
func _get_input_cortical_areas_internal() -> Array[AbstractCorticalArea]:
	if not _io_pair_spec.is_empty():
		return _io_pair_areas(_io_pair_spec["input_ids"])
	if _external_io_anchor:
		var classified: Dictionary = _classify_external_partners()
		var external_inputs: Array[AbstractCorticalArea] = []
		external_inputs.append_array(classified["inputs"])
		return external_inputs
	var input_areas: Array[AbstractCorticalArea] = []
	
	
	# Method 1: Check input_open_chain_links for areas that receive input
	for i in range(_representing_region.input_open_chain_links.size()):
		var link: ConnectionChainLink = _representing_region.input_open_chain_links[i]
		
		if link.destination and link.destination is AbstractCorticalArea:
			var area = link.destination as AbstractCorticalArea
			if area not in input_areas:
				input_areas.append(area)
	
	# Method 2: Check partial mappings (from FEAGI direct inputs/outputs arrays) - CRITICAL FIX!
	for i in range(_representing_region.partial_mappings.size()):
		var partial_mapping = _representing_region.partial_mappings[i]
		if partial_mapping.is_region_input:
			var area = partial_mapping.internal_target_cortical_area
			if area not in input_areas:
				input_areas.append(area)
	for area in GenomeClassifierLib.classifier_plate_input_areas(_representing_region):
		if area not in input_areas:
			input_areas.append(area)
	
	return input_areas

## Gets input cortical areas. A both-way area is listed here and on the output list.
func _get_input_cortical_areas() -> Array[AbstractCorticalArea]:
	return _get_input_cortical_areas_internal()

## Gets RAW output cortical areas (before filtering) - used internally
func _get_output_cortical_areas_raw() -> Array[AbstractCorticalArea]:
	return _get_output_cortical_areas_internal()

## Gets output cortical areas based on connection chain links or direct areas (INTERNAL)
func _get_output_cortical_areas_internal() -> Array[AbstractCorticalArea]:
	if not _io_pair_spec.is_empty():
		return _io_pair_areas(_io_pair_spec["output_ids"])
	if _external_io_anchor:
		var classified: Dictionary = _classify_external_partners()
		var external_outputs: Array[AbstractCorticalArea] = []
		external_outputs.append_array(classified["outputs"])
		return external_outputs
	var output_areas: Array[AbstractCorticalArea] = []
	
	
	# Method 1: Check output_open_chain_links for areas that provide output
	for i in range(_representing_region.output_open_chain_links.size()):
		var link: ConnectionChainLink = _representing_region.output_open_chain_links[i]
		
		if link.source and link.source is AbstractCorticalArea:
			var area = link.source as AbstractCorticalArea
			if area not in output_areas:
				output_areas.append(area)
	
	# Method 2: Check partial mappings (from FEAGI direct inputs/outputs arrays) - CRITICAL FIX!
	for i in range(_representing_region.partial_mappings.size()):
		var partial_mapping = _representing_region.partial_mappings[i]
		if not partial_mapping.is_region_input:  # Output mapping
			var area = partial_mapping.internal_target_cortical_area
			if area not in output_areas:
				output_areas.append(area)
	for area in GenomeClassifierLib.classifier_plate_output_areas(_representing_region):
		if area not in output_areas:
			output_areas.append(area)
	
	return output_areas

## Gets output cortical areas. A both-way area is listed here and on the input list.
func _get_output_cortical_areas() -> Array[AbstractCorticalArea]:
	return _get_output_cortical_areas_internal()

## Areas that are both an input and an output. Each is drawn once on the Inputs plate and once on the Outputs plate.
func _get_both_way_cortical_areas() -> Array[AbstractCorticalArea]:
	var input_areas = _get_input_cortical_areas_internal()
	var output_areas = _get_output_cortical_areas_internal()
	var both_way_areas: Array[AbstractCorticalArea] = []
	for input_area in input_areas:
		for output_area in output_areas:
			if input_area.cortical_ID == output_area.cortical_ID:
				if input_area not in both_way_areas:
					both_way_areas.append(input_area)
	return both_way_areas

## Adjusts frame size based on contained cortical areas
func _adjust_frame_size(input_count: int, output_count: int) -> void:
	var max_count = max(input_count, output_count)
	var required_height = max(3.0, max_count * CORTICAL_AREA_SPACING + FRAME_PADDING.y)
	var required_width = INPUT_OUTPUT_SPACING * 2 + FRAME_PADDING.x * 2
	var required_depth = FRAME_PADDING.z * 2
	
	var new_size = Vector3(required_width, required_height, required_depth)
	
	# Update plate size (plates don't need dynamic resizing like wireframes did)
	# Plates are sized based on I/O area dimensions, not container content
	# print("  📏 Frame size adjustment requested, but plates auto-size based on I/O areas")
	
	# Update collision shape (if collision exists)
	if _frame_collision != null and _frame_collision.get_child_count() > 0 and _frame_collision.get_child(0).shape is BoxShape3D:
		(_frame_collision.get_child(0).shape as BoxShape3D).size = new_size
	
	# Note: Position is already set correctly in setup() - no need to update here

## Updates the plate size (DEPRECATED - plates auto-size based on I/O areas)
## This method is deprecated - plates are sized automatically based on I/O cortical areas
## Keeping method for compatibility but no longer recreating wireframe mesh
func _update_wireframe_size(new_size: Vector3) -> void:
	return

## Updates position based on brain region coordinates (moves brain region AND all I/O cortical areas)
## IMPORTANT: This moves ONLY the visual representation - does NOT update underlying FEAGI cortical area coordinates
func _update_position(new_coordinates: Vector3i) -> void:
	# Convert FEAGI coordinates to Godot 3D space
	# Brain region coordinates represent the LOWEST corner (minimum x,y,z) of the plate
	# Z-axis needs to be flipped for proper orientation
	
	# FEAGI coordinates = front-left corner of INPUT plate
	var godot_position = Vector3(new_coordinates.x, new_coordinates.y, -new_coordinates.z)
	global_position = godot_position
	
	# DEBUG: Check label positions after positioning
	debug_label_positions()
	
	# Update I/O cortical area positions to maintain relative positioning
	_update_io_area_global_positions()
	moved.emit()

## Logs the current positions of all I/O cortical areas
func _log_io_area_current_positions() -> void:
	if _input_areas_container:
		# print("  📥 INPUT AREA POSITIONS:")
		for child in _input_areas_container.get_children():
			var cortical_viz = child as UI_BrainMonitor_CorticalArea
			if cortical_viz:
				_log_single_cortical_area_position(cortical_viz, "INPUT")
	
	if _output_areas_container:
		# print("  📤 OUTPUT AREA POSITIONS:")
		for child in _output_areas_container.get_children():
			var cortical_viz = child as UI_BrainMonitor_CorticalArea
			if cortical_viz:
				_log_single_cortical_area_position(cortical_viz, "OUTPUT")
	

## Logs the position details for a single cortical area
func _log_single_cortical_area_position(cortical_viz: UI_BrainMonitor_CorticalArea, type_label: String) -> void:
	var area = cortical_viz._representing_cortial_area
	var area_id = area.cortical_ID if area else "unknown"
	
	# print("    🔵 %s %s:" % [type_label, area_id])
	
	# Log positions from both renderers
	if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
		var local_pos = cortical_viz._dda_renderer._static_body.position
		var global_pos = cortical_viz._dda_renderer._static_body.global_position
		# print("      📍 DDA renderer - Local: %s, Global: %s" % [local_pos, global_pos])  # Suppressed - debug spam
	
	if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
		var local_pos = cortical_viz._directpoints_renderer._static_body.position
		var global_pos = cortical_viz._directpoints_renderer._static_body.global_position
		# print("      📍 DirectPoints renderer - Local: %s, Global: %s" % [local_pos, global_pos])  # Suppressed - debug spam
	
	# Note: UI_BrainMonitor_CorticalArea is a Node (not Node3D), so it has no position property
	# The actual positioning is handled by its child renderers (_dda_renderer and _directpoints_renderer)

## Updates global positions of all I/O cortical areas when brain region moves
func _update_io_area_global_positions() -> void:
	# print("    🔄 Recalculating I/O area positions for moved brain region...")
	
	# CRITICAL FIX: Regenerate I/O coordinates based on current brain region position
	# The old stored coordinates were based on the previous brain region position
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(_representing_region)
	
	# Convert new brain region FEAGI coordinates to Godot world position
	var brain_region_coords = _plate_anchor_feagi()
	var brain_region_world_pos = Vector3(brain_region_coords.x, brain_region_coords.y, -brain_region_coords.z)
	
	# Update each cortical area to its new position
	for cortical_id in _cortical_area_visualizations.keys():
		var cortical_viz = _cortical_area_visualizations[cortical_id]
		if not is_instance_valid(cortical_viz): # deleted a moment ago
			continue
		
		# Find the NEW absolute coordinates for this cortical area
		var found_coords = false
		var desired_world_pos = Vector3.ZERO
		
		# Check inputs
		for area_data in _generated_io_coordinates.inputs:
			if area_data.area_id == cortical_id:
				var new_feagi_coords = Vector3(area_data.new_coordinates)
				new_feagi_coords.z = -new_feagi_coords.z  # Flip Z for Godot
				desired_world_pos = new_feagi_coords
				found_coords = true
				break
		
		# Check outputs if not found in inputs
		if not found_coords:
			for area_data in _generated_io_coordinates.outputs:
				if area_data.area_id == cortical_id:
					var new_feagi_coords = Vector3(area_data.new_coordinates)
					new_feagi_coords.z = -new_feagi_coords.z  # Flip Z for Godot
					desired_world_pos = new_feagi_coords
					found_coords = true
					break
		
		if not found_coords:
			continue
		# Update DDA renderer position
		if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
			cortical_viz._dda_renderer._static_body.global_position = desired_world_pos
			if cortical_viz._dda_renderer._friendly_name_label != null:
				# Label positioned below cortical area: -(scale.y / 2.0 + 2.0)
				var label_y_offset = -(cortical_viz._dda_renderer._static_body.scale.y / 2.0 + 2.0)
				cortical_viz._dda_renderer._friendly_name_label.global_position = desired_world_pos + Vector3(0, label_y_offset, 0)
		
		# Update DirectPoints renderer position
		if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
			cortical_viz._directpoints_renderer._static_body.global_position = desired_world_pos
			if cortical_viz._directpoints_renderer._friendly_name_label != null:
				# Label positioned below cortical area: -(scale.y / 2.0 + 2.0)
				var label_y_offset = -(cortical_viz._directpoints_renderer._static_body.scale.y / 2.0 + 2.0)
				cortical_viz._directpoints_renderer._friendly_name_label.global_position = desired_world_pos + Vector3(0, label_y_offset, 0)
	
	for twin_id in _cortical_area_twin_visualizations.keys():
		var twin_viz: UI_BrainMonitor_CorticalArea = _hosted_output_twin(twin_id)
		if twin_viz == null:
			continue
		for area_data in _generated_io_coordinates.outputs:
			if area_data.area_id == twin_id:
				var twin_coords = Vector3(area_data.new_coordinates)
				twin_coords.z = -twin_coords.z  # Flip Z for Godot
				_place_visualization_at_world(twin_viz, twin_coords)
				break
	
	# print("    ✅ I/O cortical area position update complete")

## Updates all I/O cortical area positions when brain region moves (maintains relative offsets) - DISABLED
func _update_io_area_positions_DISABLED() -> void:
	# print("    🔄 Repositioning all I/O cortical areas to maintain relative positions...")
	
	# Go through all stored cortical area visualizations and reposition them
	for cortical_id in _cortical_area_visualizations.keys():
		var cortical_viz = _cortical_area_visualizations[cortical_id]
		
		# Find this cortical area in the generated coordinates to get its relative offset
		var found_coords = false
		var new_position = Vector3.ZERO
		
		# Check inputs
		for area_data in _generated_io_coordinates.inputs:
			if area_data.area_id == cortical_id:
				# Calculate new absolute position: current brain region position + stored relative offset
				var region_origin = Vector3(_representing_region.coordinates_3D)
				var input_offset = Vector3(1.0, 0.0, 0.0)  # Same offset as coordinate generation
				new_position = Vector3(input_offset.x, 0.0, input_offset.z)  # Y=0 for plate surface
				found_coords = true
				break
		
		# Check outputs if not found in inputs
		if not found_coords:
			for area_data in _generated_io_coordinates.outputs:
				if area_data.area_id == cortical_id:
					# Calculate new absolute position: current brain region position + stored relative offset  
					var region_origin = Vector3(_representing_region.coordinates_3D)
					var output_offset = Vector3(5.0, 0.0, 0.0)  # Same offset as coordinate generation
					new_position = Vector3(output_offset.x, 0.0, output_offset.z)  # Y=0 for plate surface
					found_coords = true
					break
		
		if not found_coords:
			continue
		# Apply the new position to the cortical area renderers
		if cortical_viz._dda_renderer != null and cortical_viz._dda_renderer._static_body != null:
			cortical_viz._dda_renderer._static_body.position = new_position
			if cortical_viz._dda_renderer._friendly_name_label != null:
				# Label positioned 2.0 units below the bottom of the cortical area
				var label_y = -(cortical_viz._dda_renderer._static_body.scale.y / 2.0 + 2.0)
				cortical_viz.set_friendly_name_label_local_position(new_position + Vector3(0.0, label_y, 0.0))
		
		if cortical_viz._directpoints_renderer != null and cortical_viz._directpoints_renderer._static_body != null:
			cortical_viz._directpoints_renderer._static_body.position = new_position
			if cortical_viz._directpoints_renderer._friendly_name_label != null:
				# Label positioned 2.0 units below the bottom of the cortical area
				var label_y = -(cortical_viz._directpoints_renderer._static_body.scale.y / 2.0 + 2.0)
				cortical_viz.set_friendly_name_label_local_position(new_position + Vector3(0.0, label_y, 0.0))
	
	# print("    ✅ I/O cortical area repositioning complete")

## Updates frame label/appearance when region name changes
func _update_frame_label(new_name: StringName) -> void:
	# Update node name
	name = "BrainRegion3D_" + _representing_region.region_ID + "_" + str(new_name)
	
	# Update the region name label if it exists
	if _region_name_label:
		_region_name_label.text = str(new_name)
		# print("  🏷️ Updated region label text to: '%s'" % new_name)

## Signal handlers for dynamic updates
func _on_cortical_area_added(area: AbstractCorticalArea) -> void:
	# print("🧠 BrainRegion3D: Cortical area added to region, refreshing frame")
	# Connect monitoring signals for the new area
	_connect_area_signals(area)
	_queue_frame_refresh()

func _on_cortical_area_removed(area: AbstractCorticalArea) -> void:
	# print("🧠 BrainRegion3D: Cortical area removed from region, refreshing frame")
	# The 3D scene owns the volume node. Drop only this plate's tracking entry.
	if area != null and area.cortical_ID in _cortical_area_visualizations:
		_cortical_area_visualizations.erase(area.cortical_ID)
	if area != null:
		_cortical_area_twin_visualizations.erase(area.cortical_ID)
		var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
		if brain_monitor != null:
			brain_monitor.on_area_left_circuit(area)
	_queue_frame_refresh()


var _frame_refresh_queued: bool = false

## Hundreds of areas can come or go in one step. The plates are rebuilt once, after all of them.
func _queue_frame_refresh() -> void:
	if not _frame_refresh_queued:
		_frame_refresh_queued = true
		_refresh_queued_frame.call_deferred()


func _refresh_queued_frame() -> void:
	_frame_refresh_queued = false
	if is_inside_tree() and not is_queued_for_deletion():
		_refresh_frame_contents()

## Forces a complete refresh of the brain region (public method for external calls)
func force_refresh() -> void:
	if is_inside_tree():
		_refresh_frame_contents()

## Starts monitoring connections for changes that could affect I/O status
func _start_connection_monitoring() -> void:
	# print("🔗 CONNECTION MONITORING: Starting for region '%s'" % _representing_region.friendly_name)
	if _external_io_anchor:
		_connect_external_io_tree(_representing_region)
	else:
		for area in _representing_region.contained_cortical_areas:
			_connect_area_signals(area)
	
	# Also listen to global mapping cache updates and refresh if related to this region
	if FeagiCore and FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.mapping_data:
		var mappings_cache := FeagiCore.feagi_local_cache.mapping_data
		if not mappings_cache.mapping_created.is_connected(_on_global_mapping_changed):
			mappings_cache.mapping_created.connect(_on_global_mapping_changed)
		if not mappings_cache.mapping_updated.is_connected(_on_global_mapping_changed):
			mappings_cache.mapping_updated.connect(_on_global_mapping_changed)

	# Listen to region-level partial mapping updates (if emitted) to trigger refresh
	if _representing_region:
		if not _representing_region.partial_mappings_inputted.is_connected(_on_region_partial_mappings_changed):
			_representing_region.partial_mappings_inputted.connect(_on_region_partial_mappings_changed)
		if not _representing_region.partial_mappings_about_to_be_removed.is_connected(_on_region_partial_mappings_changed):
			_representing_region.partial_mappings_about_to_be_removed.connect(_on_region_partial_mappings_changed)
		# A classifier that arrives after the plates were built adds its stamp and outputs to them.
		if not _representing_region.classifier_added_to_region.is_connected(_on_region_classifiers_changed):
			_representing_region.classifier_added_to_region.connect(_on_region_classifiers_changed)
		if not _representing_region.classifier_removed_from_region.is_connected(_on_region_classifiers_changed):
			_representing_region.classifier_removed_from_region.connect(_on_region_classifiers_changed)
	if FeagiCore and FeagiCore.feagi_local_cache:
		if not FeagiCore.feagi_local_cache.classifiers_reloaded.is_connected(_on_region_classifiers_changed):
			FeagiCore.feagi_local_cache.classifiers_reloaded.connect(_on_region_classifiers_changed)

func _connect_external_io_tree(region: BrainRegion) -> void:
	if region == null:
		return
	if not region.cortical_area_added_to_region.is_connected(_on_cortical_area_added):
		region.cortical_area_added_to_region.connect(_on_cortical_area_added)
	if not region.cortical_area_removed_from_region.is_connected(_on_cortical_area_removed):
		region.cortical_area_removed_from_region.connect(_on_cortical_area_removed)
	for area in region.contained_cortical_areas:
		_connect_area_signals(area)
	for child in region.contained_regions:
		_connect_external_io_tree(child)


## Connects to signals for a cortical area to monitor connection changes
func _connect_area_signals(area: AbstractCorticalArea) -> void:
	# Connect to concrete mapping structure change signals on the cortical area
	if area.has_signal("afferent_input_cortical_area_added"):
		# Backward safety: older versions bound the area, which caused signature mismatch
		var old_cb_aff_add := _on_area_connections_changed.bind(area)
		if area.afferent_input_cortical_area_added.is_connected(old_cb_aff_add):
			area.afferent_input_cortical_area_added.disconnect(old_cb_aff_add)
		if not area.afferent_input_cortical_area_added.is_connected(_on_area_connections_changed):
			area.afferent_input_cortical_area_added.connect(_on_area_connections_changed)
	if area.has_signal("efferent_input_cortical_area_added"):
		var old_cb_eff_add := _on_area_connections_changed.bind(area)
		if area.efferent_input_cortical_area_added.is_connected(old_cb_eff_add):
			area.efferent_input_cortical_area_added.disconnect(old_cb_eff_add)
		if not area.efferent_input_cortical_area_added.is_connected(_on_area_connections_changed):
			area.efferent_input_cortical_area_added.connect(_on_area_connections_changed)
	if area.has_signal("afferent_input_cortical_area_removed"):
		var old_cb_aff_rem := _on_area_connections_changed.bind(area)
		if area.afferent_input_cortical_area_removed.is_connected(old_cb_aff_rem):
			area.afferent_input_cortical_area_removed.disconnect(old_cb_aff_rem)
		if not area.afferent_input_cortical_area_removed.is_connected(_on_area_connections_changed):
			area.afferent_input_cortical_area_removed.connect(_on_area_connections_changed)
	if area.has_signal("efferent_input_cortical_area_removed"):
		var old_cb_eff_rem := _on_area_connections_changed.bind(area)
		if area.efferent_input_cortical_area_removed.is_connected(old_cb_eff_rem):
			area.efferent_input_cortical_area_removed.disconnect(old_cb_eff_rem)
		if not area.efferent_input_cortical_area_removed.is_connected(_on_area_connections_changed):
			area.efferent_input_cortical_area_removed.connect(_on_area_connections_changed)

	# Also connect to dimension changes which might affect positioning
	var cb_dim := _on_area_dimensions_changed.bind(area)
	if not area.dimensions_3D_updated.is_connected(cb_dim):
		area.dimensions_3D_updated.connect(cb_dim)
		# print("  📐 Connected to dimensions_updated for area: %s" % area.cortical_ID)

## Disconnects signals previously connected for a cortical area
func _disconnect_area_signals(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	# Backward safety: disconnect both legacy (bound) and current (unbound) callables.
	var cb_conn := _on_area_connections_changed.bind(area)
	var cb_dim := _on_area_dimensions_changed.bind(area)
	# Mapping structure change signals
	if area.has_signal("afferent_input_cortical_area_added"):
		if area.afferent_input_cortical_area_added.is_connected(cb_conn):
			area.afferent_input_cortical_area_added.disconnect(cb_conn)
		if area.afferent_input_cortical_area_added.is_connected(_on_area_connections_changed):
			area.afferent_input_cortical_area_added.disconnect(_on_area_connections_changed)
	if area.has_signal("efferent_input_cortical_area_added"):
		if area.efferent_input_cortical_area_added.is_connected(cb_conn):
			area.efferent_input_cortical_area_added.disconnect(cb_conn)
		if area.efferent_input_cortical_area_added.is_connected(_on_area_connections_changed):
			area.efferent_input_cortical_area_added.disconnect(_on_area_connections_changed)
	if area.has_signal("afferent_input_cortical_area_removed"):
		if area.afferent_input_cortical_area_removed.is_connected(cb_conn):
			area.afferent_input_cortical_area_removed.disconnect(cb_conn)
		if area.afferent_input_cortical_area_removed.is_connected(_on_area_connections_changed):
			area.afferent_input_cortical_area_removed.disconnect(_on_area_connections_changed)
	if area.has_signal("efferent_input_cortical_area_removed"):
		if area.efferent_input_cortical_area_removed.is_connected(cb_conn):
			area.efferent_input_cortical_area_removed.disconnect(cb_conn)
		if area.efferent_input_cortical_area_removed.is_connected(_on_area_connections_changed):
			area.efferent_input_cortical_area_removed.disconnect(_on_area_connections_changed)
	# Dimension change signal
	if area.dimensions_3D_updated.is_connected(cb_dim):
		area.dimensions_3D_updated.disconnect(cb_dim)


## Global mapping cache event handler (created/updated)
func _on_global_mapping_changed(mapping: InterCorticalMappingSet) -> void:
	if not _connection_monitoring_enabled:
		return
	# Only refresh if this mapping involves an area within this region
	var src := mapping.source_cortical_area
	var dst := mapping.destination_cortical_area
	var touches_host: bool = false
	if _representing_region != null:
		if _external_io_anchor:
			touches_host = _representing_region.is_cortical_area_in_region_recursive(src) or _representing_region.is_cortical_area_in_region_recursive(dst)
		else:
			touches_host = src in _representing_region.contained_cortical_areas or dst in _representing_region.contained_cortical_areas
	if touches_host:
		# Suppressed spam log during clone
		_schedule_io_check()


## Region-level partial mappings change handler
## Classifiers loaded, added to or removed from the region: re-run the same plate refresh as an IO change.
func _on_region_classifiers_changed(_classifier = null) -> void:
	if not _connection_monitoring_enabled or not is_inside_tree():
		return
	_schedule_io_check()


func _on_region_partial_mappings_changed(_param) -> void:
	if not _connection_monitoring_enabled:
		return
	# Suppressed spam log during clone
	_schedule_io_check()


## Coalesces any number of IO-affecting events in one frame into a single deferred check.
func _schedule_io_check() -> void:
	if _io_check_pending:
		return
	if is_queued_for_deletion() or not is_inside_tree():
		return
	_io_check_pending = true
	call_deferred("_check_io_status_and_refresh")


## What the plates are built from: the input and output area lists (same sources as the plate builders,
## including the external-anchor branch and classifier plate areas). The area object id is part of the entry,
## so an area deleted and re-created under the same cortical ID counts as a change.
func _compute_io_signature() -> Array:
	var signature: Array = [[], []]
	for area in _get_input_cortical_areas_internal():
		(signature[0] as Array).append("%s#%d" % [area.cortical_ID, area.get_instance_id()])
	for area in _get_output_cortical_areas_internal():
		(signature[1] as Array).append("%s#%d" % [area.cortical_ID, area.get_instance_id()])
	return signature


## Checks if I/O status has changed and refreshes only if the plate inputs differ from what was last drawn.
func _check_io_status_and_refresh() -> void:
	_io_check_pending = false
	if is_queued_for_deletion() or not is_inside_tree() or _representing_region == null or not is_instance_valid(_representing_region):
		return
	if FEAGIRequests._clone_operation_in_progress:
		return
	if _refresh_in_progress or _refresh_pending:
		# A rebuild is running; re-check once it finishes (see _finish_refresh_cycle).
		_io_recheck_after_refresh = true
		return
	if _compute_io_signature() == _last_rendered_io_signature:
		return
	force_refresh()

## Validates that all plates are properly aligned
func _validate_plate_alignment() -> void:
	if not _frame_container:
		return
		
	# print("🔍 PLATE ALIGNMENT VALIDATION:")
	var input_plate = _frame_container.get_node_or_null("InputPlate")
	var output_plate = _frame_container.get_node_or_null("OutputPlate") 
	
	# Check alignment
	if not (input_plate and output_plate):
		return
	var y_diff_input_output = abs(input_plate.position.y - output_plate.position.y)
	if y_diff_input_output > 0.1:
		return

static var _holds: int = 0
static var _held: Dictionary = {} ## circuits that asked for a refresh meanwhile

## Many changes in a row, such as an undo that creates forty areas and their connections, redraw each circuit once at the end.
static func hold_refreshes() -> void:
	_holds += 1


static func are_refreshes_held() -> bool:
	return _holds > 0


static func release_all_refreshes() -> void:
	_holds = 0
	release_refreshes()


static func release_refreshes() -> void:
	_holds = maxi(_holds - 1, 0)
	if _holds > 0:
		return
	var waiting: Array = _held.keys()
	_held.clear()
	for frame: Variant in waiting:
		if is_instance_valid(frame):
			(frame as UI_BrainMonitor_BrainRegion3D)._queue_frame_refresh()


## Refreshes the entire frame contents
func _refresh_frame_contents() -> void:
	if _holds > 0:
		_held[self] = true
		return
	# CRITICAL: Skip refresh during active clone operations to prevent freeing the new visualization
	if FEAGIRequests._clone_operation_in_progress:
		# Suppressed spam log during clone
		return
	if _refresh_in_progress:
		_refresh_pending = true
		return
	_refresh_in_progress = true
	_last_rendered_io_signature = _compute_io_signature()
	_plate_rebuild_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][Region3D] plate rebuild #%d region=%s external_anchor=%s" % [
			_plate_rebuild_count,
			String(_representing_region.region_ID) if _representing_region != null else "none",
			str(_external_io_anchor),
		])
	
	# print("🔄 REFRESH: Starting frame content refresh for region '%s'" % _representing_region.friendly_name)
	
	# Log current partial mappings state for debugging
	# print("  📊 CURRENT PARTIAL MAPPINGS:")
	# print("    📊 Total partial_mappings: %d" % _representing_region.partial_mappings.size())
	for i in range(_representing_region.partial_mappings.size()):
		var mapping = _representing_region.partial_mappings[i]
	# print("      🔗 Mapping %d: %s (%s)" % [i, mapping.internal_target_cortical_area.cortical_ID, "INPUT" if mapping.is_region_input else "OUTPUT"])
	
	# CRITICAL: Clean up ALL children to prevent node duplication
	var shown_before: Array = _cortical_area_visualizations.keys()
	_cleanup_all_children()
	
	# Get current I/O areas to determine what should be kept
	var current_input_areas = _get_input_cortical_areas()
	var current_output_areas = _get_output_cortical_areas()
	_show_if_connected()

	var current_io_ids: Array[String] = []
	
	for area in current_input_areas:
		current_io_ids.append(area.cortical_ID)
	for area in current_output_areas:
		current_io_ids.append(area.cortical_ID)
	
	var scene: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	if scene != null and not _external_io_anchor: # what is no input or output any more went back to the view, where it has no place
		for area_id in shown_before:
			var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(area_id), null)
			if String(area_id) not in current_io_ids and area != null:
				scene.on_area_left_circuit(area)

	# Only clear visualizations that are no longer I/O areas
	var visualizations_to_remove: Array[String] = []
	for area_id in _cortical_area_visualizations.keys():
		if area_id not in current_io_ids:
			visualizations_to_remove.append(area_id)
		# print("🧹 REFRESH: Removing visualization for area %s (no longer I/O for this region)" % area_id)
	
	# Return outdated I/O volumes to the 3D scene. They are not owned by this plate.
	for area_id in visualizations_to_remove:
		if area_id in _cortical_area_visualizations:
			var stale_viz: Variant = _cortical_area_visualizations[area_id]
			if stale_viz != null and is_instance_valid(stale_viz) and stale_viz is UI_BrainMonitor_CorticalArea:
				if _external_io_anchor:
					var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
					if brain_monitor != null:
						brain_monitor.release_external_io_visualization(stale_viz as UI_BrainMonitor_CorticalArea)
					else:
						(stale_viz as Node).queue_free()
				else:
					var scene_root: Node = get_parent()
					if scene_root != null:
						_return_cortical_visualization_to_scene_root(stale_viz as UI_BrainMonitor_CorticalArea, scene_root)
			_cortical_area_visualizations.erase(area_id)
	
	# print("🔄 REFRESH: Keeping %d existing I/O visualizations, removed %d outdated ones" % [current_io_ids.size() - visualizations_to_remove.size(), visualizations_to_remove.size()])
	
	# Position the brain region: FEAGI coordinates = front-left corner of INPUT plate
	if _representing_region:
		var coords = _plate_anchor_feagi()
		var godot_position = Vector3(coords.x, coords.y, -coords.z)
		global_position = godot_position
		
		# DEBUG: Log label positions during refresh
		if _region_name_label:
			pass
			# print("🔍 DEBUG LABEL POSITIONING (DURING REFRESH):")
			# print("    🧠 Brain region FEAGI coordinates: %s" % coords)
			# print("    🧠 Brain region global_position: %s" % global_position)
			# print("    🏷️ Label local position: %s" % _region_name_label.position)
			# print("    🏷️ Label global_position: %s" % _region_name_label.global_position)
		# print("🔧 REFRESH: Positioned brain region '%s' at FEAGI coords %s -> global_position %s" % [_representing_region.friendly_name, coords, global_position])
		# print("  📍 Region coordinates = front-left corner of INPUT plate")
	
	# CRITICAL FIX: Regenerate coordinates for newly detected I/O areas
	# print("🔄 REFRESH: Regenerating I/O coordinates for updated area set")
	_generated_io_coordinates = generate_io_coordinates_for_brain_region(_representing_region)
	
	# CRITICAL FIX: Recreate plates with updated sizes for new I/O area count
	# print("🔄 REFRESH: Recreating plates for updated I/O area set")
	if _frame_container:
		_frame_container.queue_free()
		# Reset container references since they'll be recreated
		_input_areas_container = null
		_output_areas_container = null
	_create_3d_plate()
	_create_containers()
	
	# Repopulate (will reuse existing I/O visualizations where possible)
	_populate_cortical_areas()
	
	# Ensure plate sizing/layout is fully recomputed.
	# _refresh_frame_contents() rebuilds plates synchronously and relies on queue_free(), which
	# does not take effect until the end of the frame. The comprehensive recalculation coroutine
	# properly yields to let old nodes be freed before rebuilding, avoiding stale plate sizing.
	call_deferred("_recalculate_plates_and_positioning_after_dimension_change")
	
	# Validate plate alignment
	call_deferred("_validate_plate_alignment")
	
	# CRITICAL FIX: Update label position after all elements are in place
	call_deferred("_update_label_position_after_refresh")
	call_deferred("_finish_refresh_cycle")

func _finish_refresh_cycle() -> void:
	_refresh_in_progress = false
	if _refresh_pending:
		_refresh_pending = false
		_io_recheck_after_refresh = false
		_refresh_frame_contents()
	elif _io_recheck_after_refresh:
		_io_recheck_after_refresh = false
		_check_io_status_and_refresh()
	else:
		var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
		if brain_monitor != null:
			brain_monitor.drop_moved_out()

## Fixed title under the external input/output plates. Not a region popup.
func _place_external_io_label() -> void:
	if not _external_io_anchor or _frame_container == null:
		return
	var label_missing: bool = _region_name_label == null or not is_instance_valid(_region_name_label) or _region_name_label.is_queued_for_deletion() or _region_name_label.get_parent() != _frame_container
	if label_missing:
		_region_name_label = SceneLabel3D.create(SceneLabel3D.ROLE.REGION_TITLE, &"ExternalIOLabel")
		_frame_container.add_child(_region_name_label)
	_region_name_label.text = String(_io_pair_spec["title"]) if not _io_pair_spec.is_empty() else EXTERNAL_IO_LABEL_TEXT
	_place_title()
	_region_name_label.visible = not is_circuit_io()


## Updates the region label position to center it between the new plates after refresh
func _update_label_position_after_refresh() -> void:
	if _external_io_anchor:
		_place_external_io_label()
		return
	if not _representing_region:
		return
	if is_queued_for_deletion() or not is_inside_tree():
		return

	# During refresh/rebuild we temporarily clear `_frame_container` while nodes are queued for deletion.
	# Defer label attachment/positioning until the RegionAssembly container is recreated.
	if _frame_container == null:
		# Avoid recursively queueing deferred calls (can lead to stale callables during teardown/rebuild).
		await get_tree().process_frame
		if _frame_container == null or is_queued_for_deletion() or not is_inside_tree():
			return
		return
	
	# Ensure label exists - recreate if destroyed during cleanup
	if not _region_name_label:
		_region_name_label = _make_region_name_label()
		_frame_container.add_child(_region_name_label)
	
	if not _region_name_label:
		return
	
	_place_title()

## Handles hover/selection interaction
func set_hover_state(is_hovered: bool) -> void:
	# Note: Dual-plate design doesn't need hover color changes - plates already have distinct colors
	# Input plate: dark green, Output plate: dark blue
	
	region_hover_changed.emit(_representing_region, is_hovered)

## Handles double-click for diving into region
func handle_double_click() -> void:
	region_double_clicked.emit(_representing_region)
	# print("🧠 BrainRegion3D: Double-clicked region '%s' - ready for dive-in navigation" % _representing_region.friendly_name)

## Pull cortical volumes off this plate before plate nodes are freed.
## Those nodes are owned by UI_BrainMonitor_3DScene._cortical_visualizations_by_ID.
func detach_shared_cortical_visualizations() -> void:
	if _external_io_anchor:
		_release_external_visualizations()
		return
	var scene_root: Node = get_parent()
	if scene_root == null or not is_instance_valid(scene_root):
		return
	_release_inside_areas()
	_detach_cortical_visualizations_under(self, scene_root)


func _detach_cortical_visualizations_under(node: Node, scene_root: Node) -> void:
	var children: Array = node.get_children()
	for child in children:
		if child == null or not is_instance_valid(child):
			continue
		if child is UI_BrainMonitor_CorticalArea:
			# A twin is freed, never returned: the scene keeps one root-placed copy per area.
			_return_cortical_visualization_to_scene_root(child as UI_BrainMonitor_CorticalArea, scene_root)
			continue
		_detach_cortical_visualizations_under(child, scene_root)


func _release_external_visualizations() -> void:
	var brain_monitor: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
	for cortical_id in _cortical_area_visualizations.keys():
		var viz_any: Variant = _cortical_area_visualizations[cortical_id]
		if viz_any != null and is_instance_valid(viz_any) and viz_any is UI_BrainMonitor_CorticalArea:
			var hosted := viz_any as UI_BrainMonitor_CorticalArea
			_disconnect_plate_dimension_handler(hosted.cortical_area)
			if brain_monitor != null:
				brain_monitor.release_external_io_visualization(hosted)
			else:
				(hosted as Node).queue_free()
		else:
			_disconnect_plate_dimension_handler_by_id(StringName(cortical_id))
	_cortical_area_visualizations.clear()
	for twin_id in _cortical_area_twin_visualizations.keys():
		if brain_monitor != null:
			brain_monitor.release_output_twin_visualization(twin_id)
	_cortical_area_twin_visualizations.clear()


func _find_brain_monitor_3d() -> UI_BrainMonitor_3DScene:
	var current_node: Node = self
	var search_depth: int = 0
	while current_node != null and search_depth < 6:
		current_node = current_node.get_parent()
		search_depth += 1
		if current_node is UI_BrainMonitor_3DScene:
			return current_node as UI_BrainMonitor_3DScene
	return null


## Move a plate-hosted volume back to the scene root and restore FEAGI-driven placement.
func _return_cortical_visualization_to_scene_root(viz: UI_BrainMonitor_CorticalArea, scene_root: Node) -> void:
	if viz == null or not is_instance_valid(viz) or viz.is_queued_for_deletion():
		return
	if scene_root == null or not is_instance_valid(scene_root):
		return
	if viz.is_output_twin:
		var twin_scene: UI_BrainMonitor_3DScene = _find_brain_monitor_3d()
		if viz.cortical_area != null:
			_cortical_area_twin_visualizations.erase(viz.cortical_area.cortical_ID)
			if twin_scene != null:
				twin_scene.release_output_twin_visualization(viz.cortical_area.cortical_ID)
				return
		viz.queue_free()
		return
	var area: AbstractCorticalArea = viz.cortical_area
	if area != null:
		_disconnect_plate_dimension_handler(area)
		var slaved_to_power: bool = AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(area.cortical_ID)
		if not slaved_to_power and not area.coordinates_3D_updated.is_connected(viz.set_new_position):
			area.coordinates_3D_updated.connect(viz.set_new_position)
		if viz._dda_renderer != null and is_instance_valid(viz._dda_renderer):
			if not area.coordinates_3D_updated.is_connected(viz._dda_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.connect(viz._dda_renderer.update_position_with_new_FEAGI_coordinate)
			if not area.dimensions_3D_updated.is_connected(viz._dda_renderer.update_dimensions):
				area.dimensions_3D_updated.connect(viz._dda_renderer.update_dimensions)
		if viz._directpoints_renderer != null and is_instance_valid(viz._directpoints_renderer):
			if not slaved_to_power and not area.coordinates_3D_updated.is_connected(viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate):
				area.coordinates_3D_updated.connect(viz._directpoints_renderer.update_position_with_new_FEAGI_coordinate)
			if not area.dimensions_3D_updated.is_connected(viz._directpoints_renderer.update_dimensions):
				area.dimensions_3D_updated.connect(viz._directpoints_renderer.update_dimensions)
	var parent_node: Node = viz.get_parent()
	if parent_node != scene_root:
		if parent_node != null:
			parent_node.remove_child(viz)
		scene_root.add_child(viz)
	if area != null and not AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(area.cortical_ID):
		viz.set_new_position(area.coordinates_3D)


## CRITICAL: Cleans up ALL children to prevent node duplication during refresh
func _cleanup_all_children() -> void:
	_release_inside_areas()
	# print("🧹 CLEANUP: Removing all children from region '%s' to prevent duplication" % _representing_region.friendly_name)
	detach_shared_cortical_visualizations()
	var children_count = get_child_count()
	# print("  📦 Removing %d children..." % children_count)
	
	# Keep click areas to avoid recreating physics bodies during refresh
	var keep_names: Array[String] = [
		"InputPlateClickArea",
		"OutputPlateClickArea",
		"MotherPlateClickArea",
		"RegionLabelClickArea",
		"CircuitInside"
	]
	
	# Remove all children
	for child in get_children():
		if child.name in keep_names:
			continue
		if child is UI_BrainMonitor_CorticalArea:
			continue
		# print("    🗑️ Removing child: %s (%s)" % [child.name, child.get_class()])
		remove_child(child)
		child.queue_free()
	
	# Reset important references
	_frame_container = null
	_input_areas_container = null
	_output_areas_container = null
	_region_name_label = null
	_title_counts.clear()
	_description_hover_label = null
	_cortical_area_visualizations.clear()
	_cortical_area_twin_visualizations.clear()
	
	# print("  ✅ Cleanup complete - all children removed and references reset")

## CRITICAL: Disable connection monitoring to prevent recursive refresh loops
var _connection_monitoring_enabled: bool = true
var _dimension_recalc_in_progress: bool = false
var _io_check_pending: bool = false
## An IO check arrived while a rebuild was running; run it once the rebuild finishes.
var _io_recheck_after_refresh: bool = false
## Input/output area signature the plates were last built from (see _compute_io_signature).
var _last_rendered_io_signature: Array = []
## Number of plate rebuilds, printed under BV_REGION_RELOAD_DEBUG.
var _plate_rebuild_count: int = 0
var _dimension_recalc_pending: bool = false
var _plates_build: int = 0 # counts up with every build of the plates, base and wall
## Drawn size per plate area, as last used to place it.
var _plate_drawn_sizes: Dictionary = {}

func _disable_connection_monitoring() -> void:
	_connection_monitoring_enabled = false
	# print("🔇 MONITORING: Disabled connection monitoring for region '%s'" % _representing_region.friendly_name)
	# Disconnect area-level signals to avoid duplicate connections later
	if _representing_region:
		for area in _representing_region.contained_cortical_areas:
			_disconnect_area_signals(area)
	# Disconnect global mapping cache listeners
	if FeagiCore and FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.mapping_data:
		var mappings_cache := FeagiCore.feagi_local_cache.mapping_data
		if mappings_cache.mapping_created.is_connected(_on_global_mapping_changed):
			mappings_cache.mapping_created.disconnect(_on_global_mapping_changed)
		if mappings_cache.mapping_updated.is_connected(_on_global_mapping_changed):
			mappings_cache.mapping_updated.disconnect(_on_global_mapping_changed)
	# Disconnect region-level partial mapping listeners
	if _representing_region:
		if _representing_region.partial_mappings_inputted.is_connected(_on_region_partial_mappings_changed):
			_representing_region.partial_mappings_inputted.disconnect(_on_region_partial_mappings_changed)
		if _representing_region.partial_mappings_about_to_be_removed.is_connected(_on_region_partial_mappings_changed):
			_representing_region.partial_mappings_about_to_be_removed.disconnect(_on_region_partial_mappings_changed)
		if _representing_region.classifier_added_to_region.is_connected(_on_region_classifiers_changed):
			_representing_region.classifier_added_to_region.disconnect(_on_region_classifiers_changed)
		if _representing_region.classifier_removed_from_region.is_connected(_on_region_classifiers_changed):
			_representing_region.classifier_removed_from_region.disconnect(_on_region_classifiers_changed)
	if FeagiCore and FeagiCore.feagi_local_cache:
		if FeagiCore.feagi_local_cache.classifiers_reloaded.is_connected(_on_region_classifiers_changed):
			FeagiCore.feagi_local_cache.classifiers_reloaded.disconnect(_on_region_classifiers_changed)

func _enable_connection_monitoring() -> void:
	_connection_monitoring_enabled = true
	# print("🔊 MONITORING: Enabled connection monitoring for region '%s'" % _representing_region.friendly_name)
	# Reconnect listeners now that monitoring is enabled
	_start_connection_monitoring()

## DEBUG: Prints detailed system state for troubleshooting flaky behavior
func debug_current_system_state() -> void:
	# print("🔍 DEBUG STATE: Current system state for region '%s'" % _representing_region.friendly_name)
	# print("  🔗 Connection monitoring enabled: %s" % _connection_monitoring_enabled)
	# print("  📦 Child count: %d" % get_child_count())
	# print("  🎨 Cortical visualizations count: %d" % _cortical_area_visualizations.size())
	
	# Check partial mappings
	# print("  📊 PARTIAL MAPPINGS (%d total):" % _representing_region.partial_mappings.size())
	for i in range(_representing_region.partial_mappings.size()):
		var mapping = _representing_region.partial_mappings[i]
		# print("    🔗 %d: %s (%s)" % [i, mapping.internal_target_cortical_area.cortical_ID, "INPUT" if mapping.is_region_input else "OUTPUT"])
	
	# Check I/O detection results
	var input_areas = _get_input_cortical_areas()
	var output_areas = _get_output_cortical_areas() 

	# Check plate existence
	# print("  🏗️ PLATE STATUS:")
		
	# Check container references
	# print("  📦 CONTAINER REFERENCES:")
	# print("    📥 Input container: %s" % ("EXISTS" if _input_areas_container else "NULL"))
	# print("    📤 Output container: %s" % ("EXISTS" if _output_areas_container else "NULL"))

## Called when connections change for an area in this region (with monitoring control)
func _on_area_connections_changed(_other_area: AbstractCorticalArea, _mapping_set: InterCorticalMappingSet) -> void:
	if not _connection_monitoring_enabled:
		# Avoid noisy output for mapping refresh storms.
		return
	if is_queued_for_deletion() or not is_inside_tree():
		return
		
	# Guard prevents duplicate deferred calls when multiple connection changes arrive per frame.
	_schedule_io_check()

## Called when dimensions change for an area in this region (with monitoring control)
func _on_area_dimensions_changed(_new_dims: Vector3i, area: AbstractCorticalArea) -> void:
	if not _connection_monitoring_enabled:
		# print("🔇 MONITORING: Ignoring dimension change for %s (monitoring disabled)" % area.cortical_ID)
		return
	if is_queued_for_deletion() or not is_inside_tree():
		return
	# Guard prevents duplicate deferred calls when multiple areas change dimensions in the same frame.
	if not _dimension_recalc_pending:
		_dimension_recalc_pending = true
		call_deferred("_recalculate_plates_and_positioning_after_dimension_change")
