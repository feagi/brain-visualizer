extends SubViewportContainer
class_name UI_BrainMonitor_3DScene
## One 3D view of a circuit: the main view, a circuit's own tab, or the small window of a single area.
## This script holds what is drawn and which neurons are selected. Everything else is in its parts, listed below.

const SCENE_BRAIN_MONITOR_PATH: StringName = "res://addons/UI_BrainMonitor/BrainMonitor.tscn"
const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const IsolatedAreaInspectLib = preload("res://addons/UI_BrainMonitor/IsolatedAreaInspect.gd")
const GenomeClassifierLib = preload("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/Classifiers/GenomeClassifier.gd")
const ExternalRegionIOLib = preload("res://addons/UI_BrainMonitor/ExternalRegionIO.gd")
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const SceneSummaryLib = preload("res://addons/UI_BrainMonitor/SceneSummary.gd")
const SceneLabel3DLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameEntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")

signal scene_setup_finished
signal cortical_area_selected_neurons_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i])
signal cortical_area_selected_neurons_changed_delta(area: AbstractCorticalArea, selected_neuron_coordinate: Vector3i, is_added: bool)
signal requesting_to_clear_all_selected_neurons()

## Every 3D scene in the tree, open tabs included.
const GROUP: StringName = &"brain_monitor_3d_scenes"

## What the mouse does in the scene: what it stands over, and what a click selects.
var scene_pointer: UI_BrainMonitor_ScenePointer = UI_BrainMonitor_ScenePointer.new(self)

## Where the camera stands: the opening view, standard views, framing what is selected or was just added, and what the mouse turns and zooms around.
var framing: UI_BrainMonitor_ViewFraming = UI_BrainMonitor_ViewFraming.new(self)

## How much room things take in the scene: areas, circuits, plates, and all of it together.
var scene_bounds: UI_BrainMonitor_SceneBounds = UI_BrainMonitor_SceneBounds.new(self)

## The connection lines: which are drawn, from where to where, and the counts on them.
var lines: UI_BrainMonitor_SceneLines = UI_BrainMonitor_SceneLines.new(self)

## The plates of inputs and outputs: one pair for each device, and the ones of a circuit.
var io_plates: UI_BrainMonitor_SceneIOPlates = UI_BrainMonitor_SceneIOPlates.new(self)

## Previews of what is about to be placed, where there is room for it, and the arrow that points at it.
var preview_placement: UI_BrainMonitor_ScenePlacement = UI_BrainMonitor_ScenePlacement.new(self)

## Keeps the scene the same as the genome when areas and circuits come, go or change.
var upkeep: UI_BrainMonitor_SceneUpkeep = UI_BrainMonitor_SceneUpkeep.new(self)

## Draws the firing neurons of every area in this scene.
var firing_field: UI_BrainMonitor_FiringField = UI_BrainMonitor_FiringField.new()

## Shows circuits with their insides on the root view.
var circuit_boxes: UI_BrainMonitor_CircuitBoxes = UI_BrainMonitor_CircuitBoxes.new(self)
var compact_view: UI_BrainMonitor_CompactView = UI_BrainMonitor_CompactView.new(self)
var transforms: UI_BrainMonitor_TransformSession = UI_BrainMonitor_TransformSession.new(self)
var area_names: UI_BrainMonitor_AreaNames = UI_BrainMonitor_AreaNames.new(self)
var core_plates: UI_BrainMonitor_CorePlates = UI_BrainMonitor_CorePlates.new(self)
var repeated_firing: UI_BrainMonitor_RepeatedFiring = UI_BrainMonitor_RepeatedFiring.new(self)
var voxel_synapses: UI_BrainMonitor_VoxelSynapses = UI_BrainMonitor_VoxelSynapses.new(self)
var box_session: UI_BrainMonitor_BoxSelectSession = UI_BrainMonitor_BoxSelectSession.new(self)
var quick_connect: UI_BrainMonitor_QuickConnectGuide = UI_BrainMonitor_QuickConnectGuide.new(self)

var representing_region: BrainRegion:
	get: return _representing_region
var _node_3D_root: Node3D
var _pancake_cam: UI_BrainMonitor_PancakeCamera
var _UI_layer_for_BM: UI_BrainMonitor_Overlay = null
var _representing_region: BrainRegion
var _scene_setup_complete: bool = false

## Set for the floating single-area inspect view. That view shows only this area.
var _isolated_cortical_area: AbstractCorticalArea = null
var _world_3D: World3D # used for physics stuff

## Primary copy of each area. For a both-way area this is the Inputs-plate copy.
var _cortical_visualizations_by_ID: Dictionary[StringName, UI_BrainMonitor_CorticalArea]

## Outputs-plate copy of each both-way area (a full instance, not a mirror). Untyped so a freed node cannot throw on read.
var _cortical_visualization_twins_by_ID: Dictionary = {}
var _brain_region_visualizations_by_ID: Dictionary  # Dictionary[StringName, UI_BrainMonitor_BrainRegion3D]
var _restrict_neuron_selection_to: AbstractCorticalArea = null
var _io_indicator_suspend_depth: int = 0


func hide_live_voxel_inspector() -> void:
	if _UI_layer_for_BM != null:
		_UI_layer_for_BM.hide_live_inspector()


## Spawns an non-setup Brain Visualizer Scene. # WARNING be sure to add it to the scene tree before running setup on it!
static func create_uninitialized_brain_monitor() -> UI_BrainMonitor_3DScene:
	return load(SCENE_BRAIN_MONITOR_PATH).instantiate()


func _init() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	cortical_area_selected_neurons_changed.connect(func(_area: AbstractCorticalArea, neurons: Array[Vector3i]) -> void:
		if not neurons.is_empty():
			SelectionActions.neurons_are_newest = true)
	# Area names are laid out in _process from the drawn camera. The camera moves in its own _process (and the renderers lerp),
	# so run after every default-priority node: the name's world point then matches the camera that is drawn this frame.
	process_priority = AreaNameEntryMath.LAYOUT_PROCESS_PRIORITY
	visibility_changed.connect(_tell_shown, CONNECT_DEFERRED)
	_tell_shown.call_deferred()
	_node_3D_root = $SubViewport/Center
	_node_3D_root.add_child(SceneStyle.make_light())
	_node_3D_root.add_child(firing_field)
	for part: Node in [circuit_boxes, compact_view, transforms, area_names, core_plates, repeated_firing, voxel_synapses, box_session, quick_connect,
			scene_pointer, framing, scene_bounds, lines, io_plates, preview_placement, upkeep]:
		add_child(part)
	add_child(UI_BrainMonitor_LiveConnections.new(self))
	framing.scene_floor = SceneStyle.make_floor()
	framing.scene_floor.visible = false
	_node_3D_root.add_child(framing.scene_floor)
	lines.mapping_renderer = UI_BrainMonitor_SceneLines.MappingCurveRendererLib.new()
	lines.mapping_renderer.entries_provider = lines.collect_mapping_entries
	lines.mapping_renderer.walls_provider = lines.walls_for_lines
	_node_3D_root.add_child(lines.mapping_renderer)
	_node_3D_root.child_entered_tree.connect(_on_scene_contents_changed)
	_node_3D_root.child_exiting_tree.connect(_on_scene_contents_changed)
	_UI_layer_for_BM = $SubViewport/UI_Canvas/BM_UI
	# Keep SubViewport size in sync with container for consistent UI scaling.
	resized.connect(_update_subviewport_size)
	_update_subviewport_size()
	# Split/tab BMs often get 0 size until the parent SplitContainer lays out; refresh after the frame settles.
	_update_subviewport_size.call_deferred()
	
	# TODO check mode (PC)
	_pancake_cam = $SubViewport/Center/PancakeCam
	_pancake_cam.fov = SceneStyle.CAMERA_FOV
	if _pancake_cam:
		if not _pancake_cam.current:
			_pancake_cam.current = true
		resized.connect(framing.refit_opening_view)
		resized.connect(framing.keep_in_frame)
		FeagiCore.feagi_local_cache.cortical_areas.cortical_area_added.connect(framing.on_area_added_to_brain)
		($SubViewport/Center/Arrows as Node3D).visible = false # the axes are in the corner of the view instead
		add_child(UI_BrainMonitor_AxisCorner.new(self))
		add_child(UI_BrainMonitor_EmptyHint.new(self))
		if BV.UI != null:
			BV.UI.theming.theme_changed.connect(func(_theme: Theme) -> void: framing.refit_opening_view.call_deferred())
		_pancake_cam.BM_input_events.connect(scene_pointer.process_user_input)
		# Use new auto-frame formula when user presses R
		if not _pancake_cam.camera_reset_requested.is_connected(framing.on_user_camera_reset_requested):
			_pancake_cam.camera_reset_requested.connect(framing.on_user_camera_reset_requested)
		if not _pancake_cam.camera_standard_view_requested.is_connected(framing.on_camera_standard_view_requested):
			_pancake_cam.camera_standard_view_requested.connect(framing.on_camera_standard_view_requested)
		_pancake_cam.orbit_pivot_provider = framing.resolve_orbit_pivot
		_pancake_cam.pan_point_provider = framing.resolve_pan_point
		_pancake_cam.zoom_target_provider = framing.resolve_zoom_target
		# Track mouse enter/exit on this container so keyboard actions (R) are scoped to hovered tab/viewport
		if not mouse_entered.is_connected(scene_pointer.on_container_mouse_entered):
			mouse_entered.connect(scene_pointer.on_container_mouse_entered)
		if not mouse_exited.is_connected(scene_pointer.on_container_mouse_exited):
			mouse_exited.connect(scene_pointer.on_container_mouse_exited)
		
		# Ensure SubViewport has a World3D with proper environment
		var subviewport = $SubViewport as SubViewport
		_apply_tab_subviewport_input_mode()
		# Always use a dedicated World3D per SubViewport. Sharing one World3D between temp_root and tab/split
		# monitors (previous bootstrap path) can break rendering of meshes under the second viewport — e.g. child
		# circuit plates visible in the main monitor but missing in split view.
		if subviewport.world_3d == null:
			subviewport.world_3d = _create_world3d_with_environment()
		
		_world_3D = _pancake_cam.get_world_3d()


func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED:
		return
	if is_visible_in_tree():
		# Opening split view or switching tabs can leave SubViewport at 1x1 until this control is shown.
		_update_subviewport_size.call_deferred()


func _exit_tree() -> void:
	transforms.forget_unfinished()
	repeated_firing._stop_continuous_selected_neuron_firing(false)
	repeated_firing._disconnect_continuous_fire_timestep_signal()


## Tab/split monitors need SubViewport-local mouse coords so overlay buttons
## (Elements) receive _gui_input. temp_root_bm is often assigned after _ready.
func _apply_tab_subviewport_input_mode() -> void:
	var subviewport := $SubViewport as SubViewport
	if subviewport == null:
		return
	if BV == null or BV.UI == null:
		return
	if BV.UI.temp_root_bm != null and BV.UI.temp_root_bm != self:
		subviewport.handle_input_locally = true


## Ensure SubViewport matches this container size to avoid UI scale drift.
func _update_subviewport_size() -> void:
	var subviewport := $SubViewport as SubViewport
	if subviewport == null:
		return
	var target_size := Vector2i(maxi(1, int(size.x)), maxi(1, int(size.y)))
	if subviewport.size != target_size:
		subviewport.size = target_size


## Public accessor to the Pancake camera to avoid external access to private members
func get_pancake_camera() -> UI_BrainMonitor_PancakeCamera:
	return _pancake_cam


func is_mouse_inside_subviewport() -> bool:
	var subviewport := $SubViewport as SubViewport
	if subviewport == null:
		return false
	return Rect2(Vector2.ZERO, Vector2(subviewport.size)).has_point(subviewport.get_mouse_position())


## Hosted [UITabContainer] owns the styled tooltip overlay used by region description hover.
func get_custom_tooltip_manager() -> Node:
	var current: Node = get_parent()
	while current != null:
		if current.has_method("get_custom_tooltip_manager") and current != self:
			var manager: Node = current.get_custom_tooltip_manager()
			if manager != null:
				return manager
		current = current.get_parent()
	return null


## True for the floating inspect view of one cortical area.
func is_isolated_cortical_inspect() -> bool:
	return _isolated_cortical_area != null


## Builds this monitor as a single-area inspect view. Call after the monitor is in the scene tree.
func setup_isolated_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		push_error("Isolated cortical inspect requires a cortical area")
		return
	_isolated_cortical_area = area
	framing.enable_startup_camera_intro = false
	_representing_region = area.current_parent_region
	name = "BM_Isolated_" + String(area.cortical_ID)
	var viz: UI_BrainMonitor_CorticalArea = _add_cortical_area(area, true)
	if viz == null:
		push_error("Isolated cortical inspect could not show area %s" % String(area.cortical_ID))
		return
	if _pancake_cam:
		_pancake_cam.inspect_tumble = true
		_pancake_cam.ignore_direct_key_input = true
		await framing.auto_frame_camera_to_objects()
	area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()


## True after [method setup] has framed the scene. A tab created this frame is still false.
func is_scene_setup_complete() -> bool:
	return _scene_setup_complete


func setup(region: BrainRegion) -> void:
	_representing_region = region
	name = "BM_" + region.region_ID
	_apply_tab_subviewport_input_mode()
	
	# Create cortical areas from target region
	for area in _representing_region.contained_cortical_areas:
		_add_cortical_area(area)
	
	# Check cortical areas in child regions that might be I/O areas
	for child_region in _representing_region.contained_regions:
		for area in child_region.contained_cortical_areas:
			var is_io = UI_BrainMonitor_SceneUpkeep.is_on_plate_of(area, child_region)
			if is_io:
				_add_cortical_area(area)
	
	# Create child brain region frames
	for child_region in _representing_region.contained_regions:
		upkeep.add_brain_region_frame(child_region)

	io_plates.ensure_external_io_plates()
	


	


	# Connect to region signals for dynamic updates
	upkeep.connect_representing_region_dynamic_signals(_representing_region)

	# Connect to completed cache replacement events ONCE (guarded) to refresh cortical connections
	if FeagiCore.feagi_local_cache:
		var cache = FeagiCore.feagi_local_cache
		if not cache.genome_cache_replaced.is_connected(upkeep.on_cache_replaced_refresh_all_connections):
			cache.genome_cache_replaced.connect(upkeep.on_cache_replaced_refresh_all_connections)
		if not cache.mappings_reloaded.is_connected(upkeep.on_mappings_reloaded_refresh_connections):
			cache.mappings_reloaded.connect(upkeep.on_mappings_reloaded_refresh_connections)
			cache.mappings_reloaded.connect(io_plates.queue_io_homes)
			cache.templates_updated.connect(io_plates.on_templates_updated)
			cache.mapping_data.mapping_created.connect(io_plates.queue_io_homes)
			cache.mapping_data.mapping_updated.connect(io_plates.queue_io_homes)
			cache.mapping_data.mapping_deleted.connect(io_plates.queue_io_homes)
			for changed: Signal in [cache.mappings_reloaded, cache.mapping_data.mapping_created, cache.mapping_data.mapping_updated, cache.mapping_data.mapping_deleted]:
				changed.connect(core_plates.queue_show_or_hide)
			if _monitor_is_root_scene():
				FeagiCore.requests.modulators.modulators_changed.connect(io_plates.read_modulator_drivers)
				cache.genome_cache_replaced.connect(io_plates.read_modulator_drivers, CONNECT_DEFERRED) # another file was opened
		if not cache.cortical_id_remapped.is_connected(upkeep.on_cortical_id_remapped):
			cache.cortical_id_remapped.connect(upkeep.on_cortical_id_remapped)
		if not cache.cortical_areas_reloaded.is_connected(upkeep.on_cortical_areas_reloaded):
			cache.cortical_areas_reloaded.connect(upkeep.on_cortical_areas_reloaded)
		if not cache.brain_regions_reloaded.is_connected(upkeep.on_brain_regions_reloaded):
			cache.brain_regions_reloaded.connect(upkeep.on_brain_regions_reloaded)
		if not cache.classifiers_reloaded.is_connected(upkeep.on_cortical_areas_reloaded):
			cache.classifiers_reloaded.connect(upkeep.on_cortical_areas_reloaded)

	# Position camera to frame all 3D objects in this scene
	if _pancake_cam and not (region.contained_cortical_areas.is_empty() and region.contained_regions.is_empty()):
		await framing.auto_frame_camera_to_objects()
		# Optionally play startup intro (drop from sky + gentle zoom) on first setup
		if framing.enable_startup_camera_intro:
			framing.startup_intro_center = framing.last_scene_center
			framing.play_startup_camera_intro()
	
	# Ensure cortical area labels are snapped to the camera-facing edge after initial camera framing.
	area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()
	_scene_setup_complete = true
	scene_setup_finished.emit()


func are_io_direction_indicators_allowed() -> bool:
	return (not framing.startup_intro_animating) and _io_indicator_suspend_depth == 0


func _push_io_indicator_suspend() -> void:
	_io_indicator_suspend_depth += 1
	# Clear active arrows immediately while refresh/rebuild is in flight.
	_refresh_all_io_direction_indicators()


func _release_io_indicator_suspend_after_settle() -> void:
	for frame in 2:
		if is_inside_tree(): # its tab may close meanwhile
			await get_tree().process_frame
	_io_indicator_suspend_depth = maxi(0, _io_indicator_suspend_depth - 1)
	if _io_indicator_suspend_depth == 0:
		_refresh_all_io_direction_indicators()


var _arrows_due: bool = false


## An area changed circuits: whether it and those it is connected to lead outside may be different now.
func _on_area_changed_circuit(_from: BrainRegion, _to: BrainRegion) -> void:
	if _arrows_due or not is_inside_tree():
		return
	_arrows_due = true
	for frame in 3: # the rest of the move, and circuits that go with it
		await get_tree().process_frame
		if not is_inside_tree():
			return
	_arrows_due = false
	upkeep.drop_areas_of_gone_circuit()
	_refresh_all_io_direction_indicators()


func _refresh_all_io_direction_indicators() -> void:
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			cortical_viz._refresh_io_direction_indicator()


var _scroll_fast_modifier_held: bool = false


## Shift held in the main window. The 3D view's own input state does not see that key.
func is_scroll_fast_modifier_held() -> bool:
	return _scroll_fast_modifier_held


## While the intro is running, keep the camera aimed at the scene center as it moves
func _process(delta: float) -> void:
	_scroll_fast_modifier_held = ModifierKeys.shift_held()
	var has_preview := transforms._manipulation_has_target()
	if transforms._manipulation_active and (transforms._manipulation_gizmo == null or not has_preview):
		transforms._manipulation_active = false
	scene_pointer.emit_tab_hover_event()
	
	
	# Keep area titles at the top-bar size; lay them out only when the view or the title set changed.
	area_names._update_area_name_labels(delta)
	if transforms._manipulation_active:
		transforms._update_manipulation_gizmo_transform() # screen-constant size follows camera, viewport and UI scale
		transforms._update_manipulation_position_label()
	lines.sync_mapping_hover_hold()


func _ensure_ui_overlay() -> void:
	if _UI_layer_for_BM == null:
		if has_node("SubViewport/UI_Canvas/BM_UI"):
			_UI_layer_for_BM = get_node("SubViewport/UI_Canvas/BM_UI")


func has_selected_neurons() -> bool:
	for area: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
		if area != null and is_instance_valid(area) and not area.get_neuron_selection_states().is_empty():
			return true
	return false


func _create_world3d_with_environment() -> World3D:
	var new_world = World3D.new()
	new_world.environment = SceneStyle.make_environment()
	return new_world


func _is_isolated_target_area(area: AbstractCorticalArea) -> bool:
	return _isolated_cortical_area != null and area != null and area.cortical_ID == _isolated_cortical_area.cortical_ID


## True while this scene is drawing every mapping, not only the area under the pointer.
func _tell_shown() -> void:
	if not is_visible_in_tree():
		if not scene_pointer.previously_moused_over_volumes.is_empty():
			scene_pointer.process_user_input([])
	elif BV.UI != null:
		BV.UI.connection_inspector.on_view_shown(self)


## Render cost facts of this monitor for get_bv_render_stats (see RenderStats.gd). Read-only.
func render_stats_snapshot() -> Dictionary:
	var curves: int = 0
	var build_ms: float = 0.0
	var suppressed: bool = false
	if lines.mapping_renderer != null:
		lines.mapping_renderer.flush()
		curves = lines.mapping_renderer.visible_mapping_count()
		build_ms = lines.mapping_renderer.last_build_msec()
		suppressed = lines.mapping_renderer.suppressed
	return {
		"scene": String(name),
		"areas_drawn": _cortical_visualizations_by_ID.size(),
		"inspector": lines.connection_inspector_state(),
		"suppressed": suppressed,
		"curves_drawn": curves,
		"inspector_build_ms": build_ms,
	}


## Forwards a key into this view's camera. Used when the camera's SubViewport does not receive root-viewport keys.
func forward_key_to_camera(event: InputEvent) -> void:
	if _pancake_cam == null:
		return
	_pancake_cam.apply_key_input(event)


func _update_tab_title_after_setup() -> void:
	if _representing_region and get_parent() is TabContainer:
		var tab_container = get_parent() as TabContainer
		var tab_index = tab_container.get_tab_idx_from_control(self)
		if tab_index >= 0:
			tab_container.set_tab_title(tab_index, _representing_region.shown_name)


## Keeps the owning TabContainer's tab label in sync when the represented region is renamed.
func _on_representing_region_friendly_name_updated(new_name: StringName) -> void:
	if get_parent() is TabContainer:
		var tab_container = get_parent() as TabContainer
		var tab_index = tab_container.get_tab_idx_from_control(self)
		if tab_index >= 0:
			tab_container.set_tab_title(tab_index, _representing_region.shown_name)


func clear_all_selected_cortical_area_neurons() -> void:
	var announced_clear: Dictionary = {}
	for area: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
		if area != null and is_instance_valid(area):
			var had_selected_neurons: bool = not area.get_neuron_selection_states().is_empty()
			area.clear_all_neuron_selection_states()
			if had_selected_neurons and area.cortical_area != null and not announced_clear.has(area.cortical_area.cortical_ID):
				announced_clear[area.cortical_area.cortical_ID] = true
				var cleared_selection: Array[Vector3i] = []
				cortical_area_selected_neurons_changed.emit(area.cortical_area, cleared_selection)
	requesting_to_clear_all_selected_neurons.emit()


## The selected neurons of an area in this view. An area drawn twice counts once.
func get_selected_neurons(cortical_id: StringName) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	out.assign(repeated_firing._collect_selected_neuron_coordinates_by_area().get(cortical_id, []))
	return out


## Selects [param neurons] in an area and drops what was selected in the others, so that Space does not fire those as well.
func select_only_neurons(cortical_id: StringName, neurons: Array[Vector3i]) -> void:
	for view: UI_BrainMonitor_3DScene in get_tree().get_nodes_in_group(GROUP): # Space fires what is selected in any of them
		for other: Variant in view.repeated_firing._collect_selected_neuron_coordinates_by_area():
			if StringName(other) != cortical_id:
				view.set_selected_neurons(StringName(other), [] as Array[Vector3i])
	set_selected_neurons(cortical_id, neurons)


## Selects exactly [param neurons] in an area, on every copy of it in this view.
func set_selected_neurons(cortical_id: StringName, neurons: Array[Vector3i]) -> void:
	var before := {}
	for neuron in get_selected_neurons(cortical_id):
		before[neuron] = true
	var area: AbstractCorticalArea = null
	for viz: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
		if is_instance_valid(viz) and viz.cortical_area != null and viz.cortical_area.cortical_ID == cortical_id:
			area = viz.cortical_area
			viz.set_neuron_selection_states(neurons)
	if area == null:
		return
	cortical_area_selected_neurons_changed.emit(area, neurons)
	for neuron in neurons:
		if not before.erase(neuron):
			cortical_area_selected_neurons_changed_delta.emit(area, neuron, true)
	for neuron: Vector3i in before:
		cortical_area_selected_neurons_changed_delta.emit(area, neuron, false)


func world_root() -> Node3D:
	return _node_3D_root


## Additively selects voxels in [param cortical_id] (Shift+click behavior) and emits selection signals.
func apply_voxels_to_cortical_area_selection(cortical_id: StringName, voxels: Array[Vector3i]) -> Dictionary:
	var result: Dictionary = {"added_count": 0, "skipped_count": 0}
	if voxels.is_empty():
		return result
	var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(cortical_id))
	if viz == null or viz.cortical_area == null:
		return result
	var current_selection: Array[Vector3i] = viz.get_neuron_selection_states()
	var newly_added: Array[Vector3i] = []
	for voxel in voxels:
		if current_selection.find(voxel) != -1:
			result.skipped_count = int(result.skipped_count) + 1
			continue
		viz.set_neuron_selection_state(voxel, true)
		newly_added.append(voxel)
		result.added_count = int(result.added_count) + 1
	if newly_added.is_empty():
		return result
	cortical_area_selected_neurons_changed.emit(viz.cortical_area, viz.get_neuron_selection_states())
	for voxel in newly_added:
		cortical_area_selected_neurons_changed_delta.emit(viz.cortical_area, voxel, true)
	return result


func set_further_neuron_selection_restriction_to_cortical_area(restrict_to: AbstractCorticalArea) -> void:
	if restrict_to.cortical_ID in _cortical_visualizations_by_ID:
		_restrict_neuron_selection_to = restrict_to


func remove_neuron_cortical_are_selection_restrictions() -> void:
	_restrict_neuron_selection_to = null


func _find_area_in_array_by_id(areas: Array[AbstractCorticalArea], cortical_id: Variant) -> AbstractCorticalArea:
	for a in areas:
		if String(a.cortical_ID) == String(cortical_id):
			return a
	return null


## Collect all cortical areas that are part of the same unit (uses shared AbstractCorticalArea logic).
func _get_unit_group_members(area: AbstractCorticalArea) -> Array[AbstractCorticalArea]:
	if area == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return []
	var all_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	return area.get_unit_group_members(all_areas)


func _get_unit_group_members_in_same_region(area: AbstractCorticalArea) -> Array[AbstractCorticalArea]:
	var members: Array[AbstractCorticalArea] = _get_unit_group_members(area)
	if members.size() <= 1 or area == null:
		return members
	var filtered: Array[AbstractCorticalArea] = []
	var anchor_region: BrainRegion = area.current_parent_region
	for member in members:
		if member != null and member.current_parent_region == anchor_region:
			filtered.append(member)
	return filtered


## True for the root 3D scene. External-connection plates stay off this scene.
## Uses the same test as the core row: live root id, or a top-level region whose parent is null
## when [method BrainRegion.is_root_region] still disagrees with that id.
func _monitor_is_root_scene() -> bool:
	if _representing_region == null:
		return false
	return ExternalRegionIOLib.monitor_is_root_scene(
		_brain_monitor_viewing_feagi_root_region(),
		_representing_region.current_parent_region == null
	)


# NOTE: Cortical area movements, resizes, and renames are handled by the [UI_BrainMonitor_CorticalArea]s themselves!

func _add_cortical_area(area: AbstractCorticalArea, allow_external: bool = false, inside_circuit: bool = false) -> UI_BrainMonitor_CorticalArea:
	if area == null:
		return null
	var isolated_target: bool = _is_isolated_target_area(area)
	if _isolated_cortical_area != null and not isolated_target:
		return null
	if not isolated_target and not allow_external and not inside_circuit and _monitor_is_root_scene() \
			and AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID) and not UI_BrainMonitor_CorePlates.is_shown(area):
		return null
	# No sweep over every existing area here: that made loading N areas quadratic. This area is checked just below, and an
	# area that turns into a hidden classifier internal later is caught by [method _on_area_classifier_hide_inputs_changed].
	if not isolated_target and not inside_circuit and upkeep.area_hidden_as_memory_in_this_monitor(area):
		return null
	# Rebuild iterates contained_cortical_areas / partial mappings that can still hold
	# an instance removed from available_cortical_areas. Cache is the source of truth.
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.cortical_areas != null:
		if not FeagiCore.feagi_local_cache.cortical_areas.has_live_instance(area):
			return null
	
	# Show call stack to find who's calling this - SUPPRESSED DUE TO OUTPUT OVERFLOW
	# Reuse visualization only if it is still bound to this exact cache instance. After FEAGI reconnect /
	# cache refresh, AbstractCorticalArea objects are recreated with the same ID; returning the old viz
	# skips setup() and BV neuron-activity registration.
	if area.cortical_ID in _cortical_visualizations_by_ID:
		var existing_viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
		if existing_viz != null:
			var bound: AbstractCorticalArea = existing_viz.cortical_area
			if bound != null and bound == area:
				var visiting: bool = io_plates.external_io_plates != null and is_instance_valid(io_plates.external_io_plates) and io_plates.external_io_plates.is_ancestor_of(existing_viz)
				if not visiting or not upkeep.is_area_direct_child_of_representing_region(area):
					return existing_viz
				release_external_io_visualization(existing_viz) # it moved in: the plates of other circuits' areas would take their drawing along
			# Drop stale visualization for this cortical ID, then create a fresh one below.
			var old_area: AbstractCorticalArea = existing_viz.cortical_area
			if old_area != null:
				var rm := _remove_cortical_area.bind(old_area)
				if old_area.about_to_be_deleted.is_connected(rm):
					old_area.about_to_be_deleted.disconnect(rm)
			scene_pointer.previously_moused_over_volumes.erase(existing_viz)
			scene_pointer.previously_moused_over_cortical_area_neurons.erase(existing_viz)
			existing_viz.queue_free()
		release_output_twin_visualization(area.cortical_ID)
		_cortical_visualizations_by_ID.erase(area.cortical_ID)
	
	# Check if this area should be created.
	# Direct parent is the source of truth. A child circuit's areas stay in that circuit.
	var is_direct_member = upkeep.is_area_direct_child_of_representing_region(area)
	# Product rule: MEMORY areas stay out of the *root* brain monitor (they belong in Autogen / dedicated views).
	var memory_excluded_at_root = upkeep.area_hidden_as_memory_in_this_monitor(area)
	var is_subtree_ok = is_direct_member and not memory_excluded_at_root
	var is_io_of_child_region = upkeep.is_area_input_output_of_child_region(area)
	var is_io_of_this_region = upkeep.is_area_input_output_of_region(area)
	# Reserved system core areas (power, death, fatigue, ...) when parented under FEAGI root or monitor shows root plate.
	var is_special_invariant_core: bool = upkeep.should_show_feagi_invariant_core_in_this_monitor(area)
	var is_root_io_volume: bool = io_plates.should_show_root_io_volume(area)

	# Create if: direct member of this circuit, an I/O bridge, a root IPU/OPU, or an invariant core on the root monitor.
	if not isolated_target and not allow_external and not is_subtree_ok and not is_io_of_child_region and not is_io_of_this_region and not is_special_invariant_core and not is_root_io_volume:
		return null

	var rendering_area: UI_BrainMonitor_CorticalArea = UI_BrainMonitor_CorticalArea.new()
	_node_3D_root.add_child(rendering_area)
	rendering_area.setup(area)
	_cortical_visualizations_by_ID[area.cortical_ID] = rendering_area
	area_names._mark_name_geometry_membership_changed()
	upkeep.schedule_classifier_strip_sweep()
	var classifier_cb := upkeep.on_area_classifier_hide_inputs_changed
	if not area.classifier_hide_inputs_changed.is_connected(classifier_cb):
		area.classifier_hide_inputs_changed.connect(classifier_cb)
	var rename_cb := upkeep.on_area_renamed_for_classifier_hide.bind(area)
	if not area.friendly_name_updated.is_connected(rename_cb):
		area.friendly_name_updated.connect(rename_cb)
	
	
	var remove_callable := _remove_cortical_area.bind(area)
	if not area.about_to_be_deleted.is_connected(remove_callable):
		area.about_to_be_deleted.connect(remove_callable)
	if AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(area.cortical_ID):
		# Visual position comes from [_refresh_core_cluster_layout]; power alone tracks FEAGI.
		pass
	elif area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		# Modulator positions come from the row layout; a raw coordinate re-apply must not override it.
		pass
	else:
		area.coordinates_3D_updated.connect(rendering_area.set_new_position)
	if not area.parent_region_updated.is_connected(_on_area_changed_circuit):
		area.parent_region_updated.connect(_on_area_changed_circuit)
	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		var parent_cb := core_plates._on_modulator_parent_region_updated
		if not area.parent_region_updated.is_connected(parent_cb):
			area.parent_region_updated.connect(parent_cb)
	if AbstractCorticalArea.is_power_area(area.cortical_ID) or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		var power_cb := core_plates._on_power_core_area_coordinates_changed
		if not area.coordinates_3D_updated.is_connected(power_cb):
			area.coordinates_3D_updated.connect(power_cb)
	core_plates._schedule_core_cluster_layout_refresh()
	if not inside_circuit:
		compact_view.request()
		framing.keep_in_frame()
		if is_root_io_volume and bool(io_plates.io_plates_parsed.get("valid", false)): # new, and on no plate yet
			io_plates.request_io_plates_refresh.call_deferred()
	
	# If this area is I/O of a child region, it will be moved later by the brain region component
	# For now, position it normally - it will be repositioned when brain regions populate
	pass  # I/O areas will be repositioned by brain region wireframes
	
	return rendering_area


## Public wrapper to avoid external access to private member.
func add_cortical_area(area: AbstractCorticalArea) -> UI_BrainMonitor_CorticalArea:
	return _add_cortical_area(area)


## Creates a volume for an outside area that is shown only on the fixed external plates.
func add_external_io_cortical_area(area: AbstractCorticalArea) -> UI_BrainMonitor_CorticalArea:
	return _add_cortical_area(area, true)


## Creates a real area in the place of one drawn by [param inside]. The circuit decides where it stands.
func add_inside_cortical_area(area: AbstractCorticalArea, inside: UI_BrainMonitor_CircuitInside) -> UI_BrainMonitor_CorticalArea:
	var viz: UI_BrainMonitor_CorticalArea = _add_cortical_area(area, true, true)
	if viz == null:
		return null
	if area.coordinates_3D_updated.is_connected(viz.set_new_position):
		area.coordinates_3D_updated.disconnect(viz.set_new_position)
	for renderer in [viz._dda_renderer, viz._directpoints_renderer]:
		if renderer != null and area.coordinates_3D_updated.is_connected(renderer.update_position_with_new_FEAGI_coordinate):
			area.coordinates_3D_updated.disconnect(renderer.update_position_with_new_FEAGI_coordinate)
	viz.get_parent().remove_child(viz)
	inside.add_child(viz)
	return viz


## True while the pointer, the selection or a tool needs [param viz] to be a real area.
func is_area_in_use(viz: UI_BrainMonitor_CorticalArea) -> bool:
	return lines.connection_inspector_latched or viz in scene_pointer.previously_moused_over_volumes or viz.cortical_area.UI_is_highlighted \
		or lines.mapping_pinned_cortical_id == viz.cortical_area.cortical_ID or viz.cortical_area == transforms._manipulation_area \
		or not viz.get_neuron_selection_states().is_empty()


## Is this one circuit opened by itself?
func _is_circuit_view() -> bool:
	return _representing_region != null and _isolated_cortical_area == null and not _monitor_is_root_scene()


## An area, a circuit or a plate came or went. What was placed before that may have been placed around something that is gone,
## so everything finds its place again, once, when all of them have come and gone.
func _on_scene_contents_changed(what: Node) -> void:
	if what is UI_BrainMonitor_CorticalArea or what is UI_BrainMonitor_BrainRegion3D:
		compact_view.request()
		circuit_boxes.request_arrange()


## [param detach]: take it out of the tree at once. Without it the area stays in place until the end of the frame,
## so that name layout work already under way does not trip over it.
func release_external_io_visualization(viz: UI_BrainMonitor_CorticalArea, detach: bool = true) -> void:
	if viz == null or not is_instance_valid(viz):
		return
	if viz.is_output_twin:
		if viz.cortical_area != null:
			release_output_twin_visualization(viz.cortical_area.cortical_ID)
		return
	var area: AbstractCorticalArea = viz.cortical_area
	if area != null:
		release_output_twin_visualization(area.cortical_ID)
		var current: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
		if current == viz:
			_cortical_visualizations_by_ID.erase(area.cortical_ID)
	var parent_node: Node = viz.get_parent()
	if parent_node != null and detach:
		parent_node.remove_child(viz)
	viz.queue_free()
	area_names._mark_name_geometry_membership_changed()


## Every live volume node: each area's primary copy (the Inputs-plate copy), then any Outputs-plate twin.
## Use this for loops that act on volumes. A both-way area appears twice, so count by area, not by node.
func _all_cortical_visualizations() -> Array:
	var all_volumes: Array = []
	for cortical_id in _cortical_visualizations_by_ID.keys():
		var primary: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(cortical_id)
		if primary != null:
			all_volumes.append(primary)
	for cortical_id in _cortical_visualization_twins_by_ID.keys():
		var twin: UI_BrainMonitor_CorticalArea = get_output_twin_visualization(cortical_id)
		if twin != null:
			all_volumes.append(twin)
	return all_volumes


## The Outputs-plate copy of a both-way area, or null when the area has no twin.
func get_output_twin_visualization(cortical_id: Variant) -> UI_BrainMonitor_CorticalArea:
	var twin_raw: Variant = _cortical_visualization_twins_by_ID.get(StringName(cortical_id))
	if twin_raw == null or not is_instance_valid(twin_raw):
		return null
	return twin_raw as UI_BrainMonitor_CorticalArea


## Creates (or returns) the Outputs-plate copy of a both-way area. The caller (a region plate) mounts it.
func ensure_output_twin_visualization(area: AbstractCorticalArea) -> UI_BrainMonitor_CorticalArea:
	if area == null or _node_3D_root == null:
		return null
	var existing: UI_BrainMonitor_CorticalArea = get_output_twin_visualization(area.cortical_ID)
	if existing != null:
		if existing.cortical_area == area and not existing.is_queued_for_deletion():
			return existing
		release_output_twin_visualization(area.cortical_ID)
	var primary: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(area.cortical_ID))
	if primary == null:
		return null
	var twin: UI_BrainMonitor_CorticalArea = UI_BrainMonitor_CorticalArea.new()
	twin.is_output_twin = true
	_node_3D_root.add_child(twin)
	twin.setup(area)
	_cortical_visualization_twins_by_ID[area.cortical_ID] = twin
	area_names._mark_name_geometry_membership_changed()
	return twin


## Frees the Outputs-plate copy of an area. The primary copy stays.
func release_output_twin_visualization(cortical_id: Variant) -> void:
	var key: StringName = StringName(cortical_id)
	var twin: UI_BrainMonitor_CorticalArea = get_output_twin_visualization(key)
	_cortical_visualization_twins_by_ID.erase(key)
	if twin == null:
		return
	scene_pointer.previously_moused_over_volumes.erase(twin)
	scene_pointer.previously_moused_over_cortical_area_neurons.erase(twin)
	area_names._mark_name_geometry_membership_changed()
	var parent_node: Node = twin.get_parent()
	if parent_node != null:
		parent_node.remove_child(twin)
	twin.queue_free()


## Gets an existing cortical area visualization by ID (used by brain region frames)
func get_cortical_area_visualization(cortical_id: String) -> UI_BrainMonitor_CorticalArea:
	var viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(cortical_id)
	if viz == null:
		viz = _read_cortical_visualization(StringName(cortical_id))
	if viz != null:
		return viz
	if _cortical_visualizations_by_ID.has(cortical_id):
		_cortical_visualizations_by_ID.erase(cortical_id)
	if _cortical_visualizations_by_ID.has(StringName(cortical_id)):
		_cortical_visualizations_by_ID.erase(StringName(cortical_id))
	var want: String = cortical_id.strip_edges().to_lower()
	for key in _cortical_visualizations_by_ID.keys():
		if str(key).strip_edges().to_lower() != want:
			continue
		var matched: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(key)
		if matched != null:
			return matched
		_cortical_visualizations_by_ID.erase(key)
	return null


## Read one cortical volume without throwing when the stored node was already freed.
## Godot 4.5 typed Dictionary assignment errors with "previously freed instance".
func _read_cortical_visualization(cortical_id: Variant) -> UI_BrainMonitor_CorticalArea:
	var v_raw: Variant = _cortical_visualizations_by_ID.get(cortical_id)
	if v_raw == null or not is_instance_valid(v_raw):
		return null
	return v_raw as UI_BrainMonitor_CorticalArea


## Check if this brain monitor is currently visualizing a specific cortical area
func has_cortical_area_visualization(cortical_id: String) -> bool:
	return get_cortical_area_visualization(cortical_id) != null


func _remove_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null or area.cortical_ID not in _cortical_visualizations_by_ID:
		if area != null:
			push_warning("Unable to remove from BM nonexistant cortical area of ID %s!" % area.cortical_ID)
		return
	var rendering_area: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
	if rendering_area != null:
		scene_pointer.previously_moused_over_volumes.erase(rendering_area)
		scene_pointer.previously_moused_over_cortical_area_neurons.erase(rendering_area)
		rendering_area.queue_free()
	else:
		scene_pointer.prune_invalid_cortical_refs_from_mouse_tracking()
	release_output_twin_visualization(area.cortical_ID)
	_cortical_visualizations_by_ID.erase(area.cortical_ID)
	area_names._mark_name_geometry_membership_changed()
	core_plates._schedule_core_cluster_layout_refresh()


## What this monitor has drawn right now (see SceneSummary.gd). Read-only.
func scene_summary(include_area_ids: bool) -> Dictionary:
	var region_frames: Array = _brain_region_visualizations_by_ID.values()
	var area_ids: Array = []
	for cortical_id in _cortical_visualizations_by_ID.keys():
		area_ids.append(String(cortical_id))
	return SceneSummaryLib.summarize(io_plates.io_plate_pairs, region_frames, area_ids, include_area_ids)


## True when this monitor's region is FEAGI's root. Prefer over [method BrainRegion.is_root_region] here because
## the cached root id used there can disagree with [method BrainRegionsCache.get_root_region] right after hash refresh,
## which would reject invariant cores in [method _add_cortical_area].
func _brain_monitor_viewing_feagi_root_region() -> bool:
	if _representing_region == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	var br = FeagiCore.feagi_local_cache.brain_regions
	if br == null or not br.is_root_available():
		return false
	var root: BrainRegion = br.get_root_region()
	if root == null:
		return false
	return String(_representing_region.region_ID) == String(root.region_ID)
