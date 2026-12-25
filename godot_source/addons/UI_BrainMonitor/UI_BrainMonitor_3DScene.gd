extends SubViewportContainer
class_name UI_BrainMonitor_3DScene
## Handles running the scene of Brain monitor, which shows a single instance of a brain region
# Force re-parse to fix Godot parsing issues
const SCENE_BRAIN_MONITOR_PATH: StringName = "res://addons/UI_BrainMonitor/BrainMonitor.tscn"
const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const CameraStandardViewLib = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const CameraOrbitLib = preload("res://addons/UI_BrainMonitor/CameraOrbit.gd")
const QuickConnectDestinationPickLib = preload("res://BrainVisualizer/UI/Windows/QuickConnect/QuickConnectDestinationPick.gd")
const IsolatedAreaInspectLib = preload("res://addons/UI_BrainMonitor/IsolatedAreaInspect.gd")
const GenomeClassifierLib = preload("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/Classifiers/GenomeClassifier.gd")
const MappingHoverHold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")
const MappingCurveRendererLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")
const ExternalRegionIOLib = preload("res://addons/UI_BrainMonitor/ExternalRegionIO.gd")
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const SceneSummaryLib = preload("res://addons/UI_BrainMonitor/SceneSummary.gd")


signal clicked_cortical_area(area: AbstractCorticalArea) ## Clicked cortical area (regardless of context)
signal cortical_area_selected_neurons_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i])
signal cortical_area_selected_neurons_changed_delta(area: AbstractCorticalArea, selected_neuron_coordinate: Vector3i, is_added: bool)
signal requesting_to_clear_all_selected_neurons()


const SceneLabel3DLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameEntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")

## Every 3D scene in the tree, open tabs included.
const GROUP: StringName = &"brain_monitor_3d_scenes"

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

signal scene_setup_finished

var representing_region: BrainRegion:
	get: return _representing_region

var _node_3D_root: Node3D
var _pancake_cam: UI_BrainMonitor_PancakeCamera
var _UI_layer_for_BM: UI_BrainMonitor_Overlay = null
var _combo: BrainObjectsCombo = null
var _should_show_combo_buttons: bool = true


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
var _external_io_plates: UI_BrainMonitor_BrainRegion3D = null
## Root-scene agent and Unassigned IO plate pairs. Empty when FEAGI does not offer the feature.
var _io_plate_pairs: Array[UI_BrainMonitor_BrainRegion3D] = []
var _io_plates_parsed: Dictionary = {}
var _io_plates_signature: String = ""
var _io_plates_request_in_flight: bool = false
var _io_plates_request_again: bool = false
var _active_previews: Array[UI_BrainMonitor_InteractivePreview] = []
var _restrict_neuron_selection_to: AbstractCorticalArea = null

# Quick Connect: live guide curve state
const RESTING_HOVER_INTERVAL_MSEC: int = 100
var _last_hover_view: Array = []
var _last_hover_msec: int = 0


var _previously_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea] = []
var _previously_moused_over_cortical_area_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {} # where Array is an Array of Vector3i representing Neuron Coordinates

## Cortical ID for the bottom hover line ([method UI_BrainMonitor_Overlay.mouse_over_single_cortical_area]); 3D name labels use the same condition.
var _mouse_context_cortical_id: StringName = &""


func hide_live_voxel_inspector() -> void:
	if _UI_layer_for_BM != null:
		_UI_layer_for_BM.hide_live_inspector()


## Hides area-to-area mapping curves, or restores them on areas that are still hovered or Shift-held.
func set_cortical_mapping_curves_suppressed(suppressed: bool) -> void:
	if _mapping_renderer != null:
		_mapping_renderer.suppressed = suppressed
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz == null or not is_instance_valid(cortical_viz):
			continue
		if suppressed:
			cortical_viz._hide_neural_connections()
		elif cortical_viz.neural_connections_should_show():
			cortical_viz._show_neural_connections()


func brain_monitor_sync_mouse_context_cortical_id(cortical_id: StringName) -> void:
	_mouse_context_cortical_id = cortical_id


func brain_monitor_mouse_context_cortical_id() -> StringName:
	return _mouse_context_cortical_id


func brain_monitor_clear_mouse_context_cortical_id() -> void:
	_mouse_context_cortical_id = &""


## Startup camera intro configuration and state
@export var enable_startup_camera_intro: bool = true ## If true, plays a brief drop-and-zoom on first scene init
@export var auto_frame_k_height: float = 1.4
@export var auto_frame_k_width: float = 1.5
@export var auto_frame_min_dist: float = 45.0
var _opened_at_msec: int = Time.get_ticks_msec() ## The whole brain stays in frame until the first click, scroll or key after this
var _startup_intro_animating: bool = false
var _startup_intro_center: Vector3 = Vector3.ZERO
var _startup_tween: Tween = null
var _startup_prev_cam_mode: UI_BrainMonitor_PancakeCamera.MODE = UI_BrainMonitor_PancakeCamera.MODE.TANK
var _intro_start_pos: Vector3
var _intro_control_pos: Vector3
var _intro_final_pos: Vector3
var _intro_start_fov: float
var _intro_final_fov: float
var _intro_start_rot: Quaternion
var _intro_target_rot: Quaternion
var _io_indicator_suspend_depth: int = 0
# Coalesces the three cache-reload handlers (genome_cache_replaced, cortical_areas_reloaded,
# brain_regions_reloaded) into a single full rebuild per frame. A hash refresh emits two of these
# back-to-back and a full genome load adds the third; without coalescing each one runs a complete
# teardown+rebuild of every cortical area in the same frame, flooding Godot's CallQueue with deferred
# calls (overflow crash) and leaving deferred work queued on just-freed nodes (dangling-callable crash).
var _cache_rebuild_pending: bool = false
## Set by genome replacement, region reloads and cortical ID remaps: the pending coalesced rebuild must be a full
## teardown. Without it the rebuild is a partial reconcile that keeps existing visuals. A full request wins the frame.
var _cache_full_rebuild_requested: bool = false
var _picks_are_of_last_brain: bool = false
## Debug counters (printed when BV_REGION_RELOAD_DEBUG is on).
var _dbg_full_teardown_count: int = 0
var _dbg_partial_reconcile_count: int = 0
var _active_preview_indicators: Array[Node3D] = []
var _last_scene_center: Vector3 = Vector3.ZERO
var _is_mouse_hovering_viewport: bool = false
## Backtick or the inspector control is drawing every mapping in this scene.
var _connection_inspector_latched: bool = false
## Grid floor under everything drawn here. Placed by [method _fit_scene_floor].
var _scene_floor: MeshInstance3D = null
## Draws every area-to-area mapping line from a few MultiMesh instances. Owned by this scene.
var _mapping_renderer: Node3D = null
var _debug_hover_identity_enabled: bool = false
var _last_hovered_debug_path: NodePath = NodePath("")
var _debug_large_mesh_scan_enabled: bool = false
var _debug_large_mesh_scan_seconds: float = 0.0
var _debug_large_mesh_scan_interval: float = 2.0
var _debug_large_mesh_scan_threshold: Vector3 = Vector3(200.0, 50.0, 0.0)
var _has_auto_framed_once: bool = false

func _region_reload_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_REGION_RELOAD_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"

func _invariant_core_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_INVARIANT_CORE_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"

## Spawns an non-setup Brain Visualizer Scene. # WARNING be sure to add it to the scene tree before running setup on it!
static func create_uninitialized_brain_monitor() -> UI_BrainMonitor_3DScene:
	return load(SCENE_BRAIN_MONITOR_PATH).instantiate()

func _init() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	# Area names are laid out in _process from the drawn camera. The camera moves in its own _process (and the renderers lerp),
	# so run after every default-priority node: the name's world point then matches the camera that is drawn this frame.
	process_priority = AreaNameEntryMath.LAYOUT_PROCESS_PRIORITY
	visibility_changed.connect(_tell_shown, CONNECT_DEFERRED)
	_tell_shown.call_deferred()
	_node_3D_root = $SubViewport/Center
	_node_3D_root.add_child(SceneStyle.make_light())
	_node_3D_root.add_child(firing_field)
	add_child(circuit_boxes)
	add_child(compact_view)
	add_child(transforms)
	add_child(area_names)
	add_child(core_plates)
	add_child(repeated_firing)
	add_child(voxel_synapses)
	add_child(box_session)
	add_child(quick_connect)
	add_child(UI_BrainMonitor_LiveConnections.new(self))
	_scene_floor = SceneStyle.make_floor()
	_scene_floor.visible = false
	_node_3D_root.add_child(_scene_floor)
	_mapping_renderer = MappingCurveRendererLib.new()
	_mapping_renderer.entries_provider = _collect_mapping_entries
	_mapping_renderer.walls_provider = _walls_for_lines
	_node_3D_root.add_child(_mapping_renderer)
	_UI_layer_for_BM = $SubViewport/UI_Canvas/BM_UI
	# Keep SubViewport size in sync with container for consistent UI scaling.
	resized.connect(_update_subviewport_size)
	_update_subviewport_size()
	# Split/tab BMs often get 0 size until the parent SplitContainer lays out; refresh after the frame settles.
	call_deferred("_update_subviewport_size")
	
	# TODO check mode (PC)
	_pancake_cam = $SubViewport/Center/PancakeCam
	_pancake_cam.fov = SceneStyle.CAMERA_FOV
	if _pancake_cam:
		if not _pancake_cam.current:
			_pancake_cam.current = true
		resized.connect(_refit_opening_view)
		resized.connect(keep_in_frame)
		FeagiCore.feagi_local_cache.cortical_areas.cortical_area_added.connect(_on_area_added_to_brain)
		($SubViewport/Center/Arrows as Node3D).visible = false # the axes are in the corner of the view instead
		add_child(UI_BrainMonitor_AxisCorner.new(self))
		add_child(UI_BrainMonitor_EmptyHint.new(self))
		if BV.UI != null:
			BV.UI.theme_changed.connect(func(_theme: Theme) -> void: _refit_opening_view.call_deferred())
		_pancake_cam.BM_input_events.connect(_process_user_input)
		# Log camera and scene bounds when user moves camera (debounced)
		if not _pancake_cam.camera_user_moved.is_connected(_on_user_camera_moved):
			_pancake_cam.camera_user_moved.connect(_on_user_camera_moved)
		# Use new auto-frame formula when user presses R
		if not _pancake_cam.camera_reset_requested.is_connected(_on_user_camera_reset_requested):
			_pancake_cam.camera_reset_requested.connect(_on_user_camera_reset_requested)
		if not _pancake_cam.camera_standard_view_requested.is_connected(_on_camera_standard_view_requested):
			_pancake_cam.camera_standard_view_requested.connect(_on_camera_standard_view_requested)
		_pancake_cam.orbit_pivot_provider = _resolve_orbit_pivot
		_pancake_cam.pan_point_provider = _resolve_pan_point
		_pancake_cam.zoom_target_provider = _resolve_zoom_target
		# Track mouse enter/exit on this container so keyboard actions (R) are scoped to hovered tab/viewport
		if not mouse_entered.is_connected(_on_container_mouse_entered):
			mouse_entered.connect(_on_container_mouse_entered)
		if not mouse_exited.is_connected(_on_container_mouse_exited):
			mouse_exited.connect(_on_container_mouse_exited)
		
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
	_sync_tab_menu_visibility()
	if is_visible_in_tree():
		# Opening split view or switching tabs can leave SubViewport at 1x1 until this control is shown.
		call_deferred("_update_subviewport_size")


func _exit_tree() -> void:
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


## Show this tab's menu only while the pointer is on this Brain Monitor.
func _sync_tab_menu_visibility() -> void:
	if _combo == null or not is_instance_valid(_combo):
		return
	_combo.sync_tab_strip_visibility(_pointer_inside_this_tab())


func _pointer_inside_this_tab() -> bool:
	if not is_visible_in_tree():
		return false
	return get_global_rect().has_point(get_global_mouse_position())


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


func _is_region_plate_or_label_click_area(hit_body: Node) -> bool:
	if hit_body == null:
		return false
	match hit_body.name:
		"InputPlateClickArea", "OutputPlateClickArea", "MotherPlateClickArea", "RegionLabelClickArea":
			return true
		_:
			return false


func _is_region_description_hover_collider(hit_body: Node) -> bool:
	if hit_body == null:
		return false
	return hit_body.name == "MotherPlateClickArea" or hit_body.name == "RegionLabelClickArea"


func _show_region_description_tooltip_for_frame(region_frame: Node) -> void:
	for region_id in _brain_region_visualizations_by_ID.keys():
		var other: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if other == null or not is_instance_valid(other) or other == region_frame:
			continue
		other.hide_region_description_tooltip()
	if region_frame != null and region_frame.has_method("show_region_description_tooltip"):
		region_frame.show_region_description_tooltip()


func _raycast_first_description_hover_region(
	space: PhysicsDirectSpaceState3D,
	base_query: PhysicsRayQueryParameters3D,
) -> UI_BrainMonitor_BrainRegion3D:
	if space == null or base_query == null:
		return null
	var exclude: Array[RID] = []
	for _i in range(16):
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(base_query.from, base_query.to)
		q.collision_mask = base_query.collision_mask
		q.collide_with_areas = base_query.collide_with_areas
		q.collide_with_bodies = base_query.collide_with_bodies
		q.exclude = exclude
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return null
		var body: StaticBody3D = hit.get(&"collider") as StaticBody3D
		if body == null:
			return null
		if _is_region_description_hover_collider(body) and body.get_parent() is UI_BrainMonitor_BrainRegion3D:
			return body.get_parent() as UI_BrainMonitor_BrainRegion3D
		exclude.append(body.get_rid())
	return null


func _pick_region_title_at_screen(mouse_pos: Vector2) -> UI_BrainMonitor_BrainRegion3D:
	if _pancake_cam == null:
		return null
	var best: UI_BrainMonitor_BrainRegion3D = null
	var best_area: float = INF
	for region_id in _brain_region_visualizations_by_ID.keys():
		var region_frame: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if region_frame == null or not is_instance_valid(region_frame):
			continue
		var rect: Rect2 = region_frame.get_region_title_screen_rect(_pancake_cam)
		if rect.size == Vector2.ZERO or not rect.has_point(mouse_pos):
			continue
		var area: float = rect.size.x * rect.size.y
		if area < best_area:
			best_area = area
			best = region_frame
	return best


## The circuit title that hovering and clicking at [param screen_pos] means. A title may lie over the circuit's own areas:
## then the area in [param area_hit] counts, so that what lights up is also what a click selects.
func _title_in_front_of(screen_pos: Vector2, area_hit: Dictionary) -> UI_BrainMonitor_BrainRegion3D:
	var title := _pick_region_title_at_screen(screen_pos)
	if title == null or area_hit.is_empty():
		return title
	var renderer := (area_hit[&"collider"] as Node).get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer
	var hit_area: UI_BrainMonitor_CorticalArea = renderer.get_parent_BM_abstraction() if renderer != null else null
	if hit_area == null or hit_area.cortical_area == null:
		return title
	var circuit: BrainRegion = hit_area.cortical_area.current_parent_region
	while circuit != null and not circuit.is_root_region():
		if circuit == title.representing_region:
			return null
		circuit = circuit.current_parent_region
	return title


func _apply_region_title_or_plate_hover(region_frame: UI_BrainMonitor_BrainRegion3D) -> void:
	if region_frame == null or region_frame.representing_region == null:
		return
	if _UI_layer_for_BM != null:
		_UI_layer_for_BM.show_plate_hover(region_frame.representing_region.friendly_name, "")
	_show_region_description_tooltip_for_frame(region_frame)


func _hide_all_region_description_labels() -> void:
	for region_id in _brain_region_visualizations_by_ID.keys():
		var region_frame: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if region_frame != null and is_instance_valid(region_frame):
			region_frame.hide_region_description_tooltip()


var _pressed_region_frame: UI_BrainMonitor_BrainRegion3D = null


func _activate_region_frame_click(
	region_frame: UI_BrainMonitor_BrainRegion3D,
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
) -> void:
	if region_frame == null or region_frame.representing_region == null:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	if bm_input_event.button_pressed:
		_pressed_region_frame = region_frame
		if bm_input_event.button_double_clicked and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and not bm_input_event.ctrl_pressed:
			_pressed_region_frame = null
			region_frame.handle_double_click()
		return
	# A circuit is large. A drag that starts on it moves the view and is no click.
	if bm_input_event.was_dragging or _pressed_region_frame != region_frame:
		return
	_pressed_region_frame = null
	if bm_input_event.ctrl_pressed and _focus_plane_from_held_number_keys() == &"": # as with areas: one more, or one less
		var selection := BV.UI.selection_system
		if selection.is_highlighted(region_frame.representing_region):
			selection.remove_from_highlighted(region_frame.representing_region)
		else:
			selection.add_to_highlighted(region_frame.representing_region)
		selection.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)
		return
	if bm_input_event.ctrl_pressed:
		if _pancake_cam:
			var region_aabb = _compute_region_frame_aabb(region_frame)
			if region_aabb.size != Vector3.ZERO and (region_aabb.size.x + region_aabb.size.y + region_aabb.size.z) > 0.01:
				_frame_camera_to_aabb(region_aabb)
			else:
				_pancake_cam.teleport_to_look_at_without_changing_angle(region_frame.global_position)
		return
	if _is_menu_click_on_group(bm_input_event, region_frame.representing_region):
		BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)
		return
	BV.UI.selection_system.clear_all_highlighted()
	BV.UI.selection_system.add_to_highlighted(region_frame.representing_region)
	BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)


## A right click on one of several selected things is for all of them.
static func _is_menu_click_on_group(click: UI_BrainMonitor_InputEvent_Click, object: GenomeObject) -> bool:
	return click.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY and BV.UI.selection_system.is_highlighted(object) \
		and BV.UI.selection_system.get_highlighted().size() > 1


## Focus camera on a cortical area with framing when possible.
func focus_on_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null or _pancake_cam == null:
		return
	var viz := get_cortical_area_visualization(String(area.cortical_ID))
	if viz != null:
		var volume_aabb := viz.get_volume_world_aabb()
		if _aabb_can_frame_camera(volume_aabb):
			_frame_camera_to_aabb(volume_aabb)
			return
		_frame_camera_to_aabb(_aabb_for_cortical_focus(viz))
		return
	if AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID) and not UI_BrainMonitor_CorePlates.is_shown(area):
		return # not in the main view, so there is nothing to go to
	var coords := Vector3(area.coordinates_3D)
	var dims := Vector3(area.dimensions_3D)
	var center_pos := Vector3(coords.x + dims.x * 0.5, coords.y + dims.y * 0.5, -(coords.z + dims.z * 0.5))
	_pancake_cam.teleport_to_look_at_without_changing_angle(center_pos)


## World bounds used to place the camera in front of a cortical visualization.
func _aabb_for_cortical_focus(viz: Node) -> AABB:
	var aabb := _compute_world_aabb(viz)
	if aabb.size != Vector3.ZERO and (aabb.size.x + aabb.size.y + aabb.size.z) >= 0.01:
		return aabb
	var anchor := _cortical_focus_anchor(viz)
	return AABB(anchor - Vector3.ONE, Vector3.ONE * 2.0)


func _cortical_focus_anchor(viz: Node) -> Vector3:
	if viz is Node3D:
		return (viz as Node3D).global_position
	for child in viz.get_children():
		if child is Node3D:
			return (child as Node3D).global_position
	return Vector3.ZERO


## Focus camera on a brain region with framing when possible.
func focus_on_brain_region(region: BrainRegion) -> void:
	if region == null or _pancake_cam == null:
		return
	var region_frame = _brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame):
		var aabb: AABB = region_frame.circuit_box()
		aabb.position += region_frame.global_position
		if not _aabb_can_frame_camera(aabb):
			aabb = _compute_world_aabb(region_frame)
		if _aabb_can_frame_camera(aabb):
			_frame_camera_to_aabb_with_padding(aabb, 1.25, 0.0)
			return
		if region_frame is Node3D:
			_pancake_cam.teleport_to_look_at_without_changing_angle((region_frame as Node3D).global_position)
			return
	var coords := Vector3(region.coordinates_3D)
	_pancake_cam.teleport_to_look_at_without_changing_angle(Vector3(coords.x, coords.y, -coords.z))


func _aabb_can_frame_camera(aabb: AABB) -> bool:
	return aabb.size != Vector3.ZERO and (aabb.size.x + aabb.size.y + aabb.size.z) >= 0.01


## True while the startup camera intro is driving the camera.
func is_startup_intro_running() -> bool:
	return _startup_intro_animating


## World bounds of this circuit's own content: its areas and child circuit frames. Leaves out the External Connections plate.
func get_content_world_aabb() -> AABB:
	var have: bool = false
	var merged: AABB = AABB()
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		var a: AABB = _compute_world_aabb(viz)
		if _aabb_can_frame_camera(a):
			merged = a if not have else merged.merge(a)
			have = true
	var frames: AABB = _compute_brain_region_frames_aabb()
	if _aabb_can_frame_camera(frames):
		merged = frames if not have else merged.merge(frames)
		have = true
	return merged if have else AABB()


## World bounds of the External Connections plate. Empty when this view has none.
func get_external_plates_world_aabb() -> AABB:
	if _external_io_plates == null or not is_instance_valid(_external_io_plates):
		return AABB()
	return _compute_world_aabb(_external_io_plates)


## World bounds of one cortical area's visualization. Empty when the area is not drawn here.
func get_area_world_aabb(area: AbstractCorticalArea) -> AABB:
	if area == null:
		return AABB()
	var viz := get_cortical_area_visualization(String(area.cortical_ID))
	if viz == null:
		return AABB()
	var volume_aabb := viz.get_volume_world_aabb()
	if _aabb_can_frame_camera(volume_aabb):
		return volume_aabb
	return _aabb_for_cortical_focus(viz)


## World bounds of a child circuit's frame in this view. Empty when this view draws no frame for it.
func get_region_frame_world_aabb(region: BrainRegion) -> AABB:
	if region == null:
		return AABB()
	var region_frame = _brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame == null or not is_instance_valid(region_frame):
		return AABB()
	return _compute_world_aabb(region_frame)


## Applies one of the T, B, F, L, R standard views (see CameraStandardView.gd) to the whole scene.
## [param exact]: straight at that side, also where the front view would look down on rows of circuits.
func apply_standard_view(view_id: int, exact: bool = false) -> void:
	_on_camera_standard_view_requested(view_id, exact)


## Show a temporary focus indicator above a cortical area visualization.
func flash_indicator_for_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	# Use the existing visualization to place the arrow at the true world center.
	var viz: UI_BrainMonitor_CorticalArea = _cortical_visualizations_by_ID.get(area.cortical_ID, null)
	if viz != null and is_instance_valid(viz):
		_spawn_indicator_for_node_center(viz)


## Show a temporary focus indicator above a brain region frame.
func flash_indicator_for_brain_region(region: BrainRegion) -> void:
	if region == null:
		return
	# Use the existing visualization to place the arrow at the true world center.
	var region_frame = _brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame):
		_spawn_indicator_for_node_center(region_frame)

## True for the floating inspect view of one cortical area.
func is_isolated_cortical_inspect() -> bool:
	return _isolated_cortical_area != null


## Builds this monitor as a single-area inspect view. Call after the monitor is in the scene tree.
func setup_isolated_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		push_error("Isolated cortical inspect requires a cortical area")
		return
	_isolated_cortical_area = area
	_should_show_combo_buttons = false
	enable_startup_camera_intro = false
	_representing_region = area.current_parent_region
	name = "BM_Isolated_" + String(area.cortical_ID)
	var viz: UI_BrainMonitor_CorticalArea = _add_cortical_area(area, true)
	if viz == null:
		push_error("Isolated cortical inspect could not show area %s" % String(area.cortical_ID))
		return
	if _pancake_cam:
		_pancake_cam.inspect_tumble = true
		_pancake_cam.ignore_direct_key_input = true
		await _auto_frame_camera_to_objects()
	area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()


## True after [method setup] has framed the scene. A tab created this frame is still false.
func is_scene_setup_complete() -> bool:
	return _scene_setup_complete


func setup(region: BrainRegion, show_combo_buttons: bool = true) -> void:
	_should_show_combo_buttons = show_combo_buttons
	_representing_region = region
	name = "BM_" + region.region_ID
	
	
	# Add the context-aware brain objects combo to the overlay top-left
	if _UI_layer_for_BM and _should_show_combo_buttons:
		# Ensure Bottom_Row stays last so it sits at the bottom
		if _UI_layer_for_BM.has_node("Bottom_Row"):
			var bottom_row: Control = _UI_layer_for_BM.get_node("Bottom_Row") as Control
			_UI_layer_for_BM.move_child(bottom_row, _UI_layer_for_BM.get_child_count() - 1)
		# Use a dedicated overlay layer so the combo can be offset like Circuit Builder (8,8)
		var top_row_layer: Control = null
		if $SubViewport.has_node("Top_Row_Layer"):
			top_row_layer = $SubViewport.get_node("Top_Row_Layer") as Control
		else:
			top_row_layer = Control.new()
			top_row_layer.name = "Top_Row_Layer"
			top_row_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
			top_row_layer.mouse_filter = Control.MOUSE_FILTER_PASS
			$SubViewport.add_child(top_row_layer)
		# If an old Top_Row exists, migrate the combo out of it
		if _UI_layer_for_BM.has_node("Top_Row"):
			var old_top_row: Control = _UI_layer_for_BM.get_node("Top_Row") as Control
			if old_top_row.has_node("BrainObjectsCombo"):
				_combo = old_top_row.get_node("BrainObjectsCombo") as BrainObjectsCombo
				old_top_row.remove_child(_combo)
				top_row_layer.add_child(_combo)
		# Instantiate combo into layer if not already present
		if _combo == null and top_row_layer.has_node("BrainObjectsCombo"):
			_combo = top_row_layer.get_node("BrainObjectsCombo") as BrainObjectsCombo
		if _combo == null:
			var combo_scene: PackedScene = load("res://BrainVisualizer/UI/GenericElements/BrainObjectsCombo/BrainObjectsCombo.tscn")
			_combo = combo_scene.instantiate()
			_combo.name = "BrainObjectsCombo"
			top_row_layer.add_child(_combo)
		_combo.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_combo.position = Vector2(8, 8)
		_combo.z_index = BrainObjectsCombo.TAB_OVERLAY_Z_INDEX
		_combo.mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_tab_subviewport_input_mode()
		_combo.set_3d_context(self, _representing_region)
		_sync_tab_menu_visibility()
	

	

	
	# Create cortical areas from target region
	for area in _representing_region.contained_cortical_areas:
		_add_cortical_area(area)
	
	# Check cortical areas in child regions that might be I/O areas
	for child_region in _representing_region.contained_regions:
		for area in child_region.contained_cortical_areas:
			var is_io = _is_area_input_output_of_specific_child_region(area, child_region)
			if is_io:
				_add_cortical_area(area)
	
	# Create child brain region frames
	for child_region in _representing_region.contained_regions:
		_add_brain_region_frame(child_region)

	_ensure_external_io_plates()
	


	


	# Connect to region signals for dynamic updates
	_connect_representing_region_dynamic_signals(_representing_region)

	# Connect to completed cache replacement events ONCE (guarded) to refresh cortical connections
	if FeagiCore.feagi_local_cache:
		var cache = FeagiCore.feagi_local_cache
		if not cache.genome_cache_replaced.is_connected(_on_cache_replaced_refresh_all_connections):
			cache.genome_cache_replaced.connect(_on_cache_replaced_refresh_all_connections)
		if not cache.mappings_reloaded.is_connected(_on_mappings_reloaded_refresh_connections):
			cache.mappings_reloaded.connect(_on_mappings_reloaded_refresh_connections)
			cache.mappings_reloaded.connect(_queue_io_homes)
			cache.templates_updated.connect(_on_templates_updated)
			cache.mapping_data.mapping_created.connect(_queue_io_homes)
			cache.mapping_data.mapping_updated.connect(_queue_io_homes)
			cache.mapping_data.mapping_deleted.connect(_queue_io_homes)
			for changed: Signal in [cache.mappings_reloaded, cache.mapping_data.mapping_created, cache.mapping_data.mapping_updated, cache.mapping_data.mapping_deleted]:
				changed.connect(core_plates.queue_show_or_hide)
			if _monitor_is_root_scene():
				FeagiCore.requests.modulators_changed.connect(_read_modulator_drivers)
		if not cache.cortical_id_remapped.is_connected(_on_cortical_id_remapped):
			cache.cortical_id_remapped.connect(_on_cortical_id_remapped)
		if not cache.cortical_areas_reloaded.is_connected(_on_cortical_areas_reloaded):
			cache.cortical_areas_reloaded.connect(_on_cortical_areas_reloaded)
		if not cache.brain_regions_reloaded.is_connected(_on_brain_regions_reloaded):
			cache.brain_regions_reloaded.connect(_on_brain_regions_reloaded)
		if not cache.classifiers_reloaded.is_connected(_on_cortical_areas_reloaded):
			cache.classifiers_reloaded.connect(_on_cortical_areas_reloaded)

	# Position camera to frame all 3D objects in this scene
	if _pancake_cam and not (region.contained_cortical_areas.is_empty() and region.contained_regions.is_empty()):
		await _auto_frame_camera_to_objects()
		# Optionally play startup intro (drop from sky + gentle zoom) on first setup
		if enable_startup_camera_intro:
			_startup_intro_center = _last_scene_center
			_play_startup_camera_intro()
	
	# Ensure cortical area labels are snapped to the camera-facing edge after initial camera framing.
	area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()
	_scene_setup_complete = true
	scene_setup_finished.emit()

## Plays a brief camera intro that drops from above and gently zooms into the scene
## The camera ends exactly at its current transform, which is assumed to be the intended initial view
func _play_startup_camera_intro() -> void:
	if _pancake_cam == null:
		return
	if _startup_intro_animating:
		return
	
	# Capture final transform (already positioned and oriented to look at center)
	var final_pos: Vector3 = _pancake_cam.position
	var final_rot: Vector3 = _pancake_cam.rotation
	var final_fov: float = _pancake_cam.fov
	
	# Compute a start transform: slightly higher in Y and farther back along view direction (lowered overall height)
	var drop_height: float = 40.0
	var zoom_back_distance: float = 240.0
	var dir_to_center: Vector3 = (_startup_intro_center - final_pos).normalized()
	var start_pos: Vector3 = final_pos - (dir_to_center * zoom_back_distance) + Vector3(0.0, drop_height, 0.0)
	
	# Temporarily lock camera control to animation
	_startup_prev_cam_mode = _pancake_cam.movement_mode
	_pancake_cam.movement_mode = UI_BrainMonitor_PancakeCamera.MODE.ANIMATION
	_pancake_cam.allow_user_control = false
	_startup_intro_animating = true
	# Immediately hide I/O direction arrows for the full intro duration.
	_refresh_all_io_direction_indicators()
	
	# Apply start transform and widened FOV, keep looking at the center during motion
	_pancake_cam.position = start_pos
	_pancake_cam.look_at(_startup_intro_center, Vector3.UP)
	var start_fov: float = clamp(final_fov * 1.25, 20.0, 90.0)
	_pancake_cam.fov = start_fov
	
	# Do not modify final_pos; intro should finish exactly at the framed position
	_intro_start_rot = _pancake_cam.quaternion
	_intro_target_rot = Basis.from_euler(final_rot).get_rotation_quaternion()
	
	# Create tween for smooth curved motion and FOV change (single stage)
	if _startup_tween != null:
		_startup_tween.kill()
	_startup_tween = create_tween()
	_startup_tween.set_trans(Tween.TRANS_SINE)
	_startup_tween.set_ease(Tween.EASE_OUT)
	var duration: float = 1.8 * 1.8 # a bit slower than before
	
	# Define a quadratic Bézier control point to create a descending curve
	_intro_start_pos = start_pos
	_intro_final_pos = final_pos
	_intro_start_fov = start_fov
	_intro_final_fov = final_fov
	_intro_control_pos = Vector3(
		lerp(start_pos.x, final_pos.x, 0.55),
		lerp(start_pos.y, final_pos.y, 0.25), # keep higher Y early, descend smoothly
		lerp(start_pos.z, final_pos.z, 0.55)
	)
	
	# Drive the animation via a single tweened method from t=0..1
	_startup_tween.tween_method(Callable(self, "_update_startup_camera_bezier"), 0.0, 1.0, duration)
	
	# Cleanup when finished
	_startup_tween.finished.connect(func():
		_startup_intro_animating = false
		_pancake_cam.position = _intro_final_pos
		_pancake_cam.quaternion = _intro_target_rot
		_framed_as = _pancake_cam.global_transform
		_pancake_cam.fov = final_fov
		_pancake_cam.movement_mode = _startup_prev_cam_mode
		_pancake_cam.allow_user_control = true
		call_deferred("_refresh_all_io_direction_indicators")
	)

## Circuits and plates can arrive after the first framing. Keeps the whole brain in frame until the user does something.
func _refit_opening_view() -> void:
	if not _user_has_acted():
		_fit_everything()


var _framed_as: Transform3D ## Where the camera stood when BV last put everything in frame
var _refit_queued: bool = false
var _settles_until: int = 0
const SETTLE_MSEC: int = 1500 ## Circuits and plates find their places within this after something is added

## Something was added, or the view changed size. Everything stays in frame until the user moves the camera.
func _on_area_added_to_brain(_area: AbstractCorticalArea) -> void:
	keep_in_frame() # also when it is inside a circuit, which grows


func keep_in_frame(added := true) -> void:
	if added:
		_settles_until = Time.get_ticks_msec() + SETTLE_MSEC
	if _refit_queued or not _has_auto_framed_once or not is_inside_tree():
		return
	_refit_queued = true
	var tree := get_tree() # this view may be out of the tree by the next frame, while its tab moves
	await tree.process_frame
	await tree.process_frame # circuits and plates take their places first
	_refit_queued = false
	if is_inside_tree() and _pancake_cam != null and (_startup_intro_animating or _pancake_cam.global_transform.is_equal_approx(_framed_as)):
		_fit_everything()


func _fit_everything() -> void:
	if not _has_auto_framed_once or transforms._manipulation_active or _pancake_cam == null or _isolated_cortical_area != null:
		return
	var own_view: bool = _is_circuit_view() or _brain_region_visualizations_by_ID.is_empty()
	if not own_view and not circuit_boxes.arranged():
		return
	var fov_now: float = _pancake_cam.fov
	if _startup_intro_animating:
		_pancake_cam.fov = _intro_final_fov
	var view := _fit_own_view() if own_view else _fit_brain_with_names()
	_pancake_cam.fov = fov_now
	if _startup_intro_animating:
		_intro_final_pos = view.origin
		_intro_target_rot = view.basis.get_rotation_quaternion()
	else:
		_pancake_cam.global_transform = view
		_framed_as = _pancake_cam.global_transform


## No _input() here: with one, this view would get every key before UIManager does.
func _user_has_acted() -> bool:
	return BV.UI.last_user_action_msec > _opened_at_msec # the click that opened this view can be in the same millisecond


func are_io_direction_indicators_allowed() -> bool:
	return (not _startup_intro_animating) and _io_indicator_suspend_depth == 0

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
	_drop_areas_of_gone_circuit()
	_refresh_all_io_direction_indicators()


func _refresh_all_io_direction_indicators() -> void:
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			cortical_viz._refresh_io_direction_indicator()

## Updates camera along a quadratic Bézier curve and eases FOV
func _update_startup_camera_bezier(t: float) -> void:
	# Quadratic Bézier interpolation
	var a: Vector3 = _intro_start_pos.lerp(_intro_control_pos, t)
	var b: Vector3 = _intro_control_pos.lerp(_intro_final_pos, t)
	var bezier_pos: Vector3 = a.lerp(b, t)
	_pancake_cam.position = bezier_pos
	# Turn toward the framed view
	_pancake_cam.quaternion = _intro_start_rot.slerp(_intro_target_rot, t)
	# Smooth FOV easing in sync
	_pancake_cam.fov = lerp(_intro_start_fov, _intro_final_fov, t)

## Spawns a pulsing, glowing red downward arrow at a world position for 3 seconds.
## If [param source_node] is provided, indicator is removed immediately when that node exits.
func _spawn_preview_indicator(world_center_xz: Vector3, tip_y: float, source_node: Node = null) -> void:
	var indicator: Node3D = Node3D.new()
	indicator.name = "PreviewIndicator"
	_node_3D_root.add_child(indicator)
	_hold_focus_title_for_indicator(indicator, source_node)
	# Our arrow is oriented downward (180 deg on X). The cone tip should be at indicator origin, so position indicator at tip
	indicator.global_position = Vector3(world_center_xz.x, tip_y, world_center_xz.z)

	# Build a simple arrow using MeshInstance3D primitives (cone for the head, cylinder for the shaft)
	var shaft := MeshInstance3D.new()
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.1
	shaft_mesh.bottom_radius = 0.1
	shaft_mesh.height = 1.8
	shaft.mesh = shaft_mesh
	# With the tip at the indicator origin (y=0) and arrow pointing down (rot 180°), place shaft below tip
	shaft.position = Vector3(0, -shaft_mesh.height / 2.0, 0)
	indicator.add_child(shaft)

	var head := MeshInstance3D.new()
	var head_mesh := CylinderMesh.new() # Use cylinder with top_radius 0 to simulate cone
	head_mesh.top_radius = 0.0
	head_mesh.bottom_radius = 0.35
	head_mesh.height = 0.9
	head.mesh = head_mesh
	# Place the cone so its tip sits at the indicator origin (y=0)
	head.position = Vector3(0, -head_mesh.height / 2.0, 0)
	indicator.add_child(head)

	# Orient arrow downward
	indicator.rotation_degrees = Vector3(180, 0, 0)

	# Material: emissive red
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 0, 1)
	mat.emission_enabled = true
	mat.emission = Color(1, 0.2, 0.2, 1)
	mat.emission_energy_multiplier = 1.5
	shaft.material_override = mat
	head.material_override = mat

	# Scale by camera distance to ensure visibility
	var cam: Camera3D = _pancake_cam
	if cam:
		var dist: float = cam.global_position.distance_to(indicator.global_position)
		var scale_factor: float = clamp(dist * 0.02, 0.75, 6.0)
		indicator.scale = Vector3.ONE * scale_factor

	# Pulse tween (scale and emission) for 3 seconds, then free
	var pulse_tween := create_tween()
	pulse_tween.set_trans(Tween.TRANS_SINE)
	pulse_tween.set_ease(Tween.EASE_IN_OUT)
	var life: float = 5.0
	# Pulse scale subtly
	pulse_tween.tween_property(indicator, "scale", indicator.scale * 1.2, life * 0.5)
	pulse_tween.tween_property(indicator, "scale", indicator.scale, life * 0.5)
	# Pulse emission energy (simulate glow)
	var emissive_up := create_tween()
	emissive_up.set_trans(Tween.TRANS_SINE)
	emissive_up.set_ease(Tween.EASE_IN_OUT)
	emissive_up.tween_property(mat, "emission_energy_multiplier", 3.5, life * 0.5)
	emissive_up.tween_property(mat, "emission_energy_multiplier", 1.5, life * 0.5)

	# Bounce animation: gently bob the arrow up and down to draw attention
	var start_y: float = indicator.position.y
	var bounce_amp: float = clamp(indicator.scale.y * 0.3, 0.4, 3.0)
	var bounce_period: float = 0.6
	var bounce_loops: int = int(ceil(life / bounce_period))
	var bounce_tween := create_tween()
	bounce_tween.set_trans(Tween.TRANS_SINE)
	bounce_tween.set_ease(Tween.EASE_IN_OUT)
	bounce_tween.set_loops(bounce_loops)
	# Up then back to base, total time per loop = bounce_period
	bounce_tween.tween_property(indicator, "position:y", start_y + bounce_amp, bounce_period * 0.5)
	bounce_tween.tween_property(indicator, "position:y", start_y, bounce_period * 0.5)

	_active_preview_indicators.append(indicator)
	var indicator_ref: WeakRef = weakref(indicator)
	if source_node != null and is_instance_valid(source_node):
		source_node.tree_exiting.connect(func():
			_cleanup_preview_indicator(indicator_ref)
		, CONNECT_ONE_SHOT)
	get_tree().create_timer(life).timeout.connect(func():
		_cleanup_preview_indicator(indicator_ref)
	)

func _cleanup_preview_indicator(indicator_ref: WeakRef) -> void:
	var indicator_node: Node3D = indicator_ref.get_ref() as Node3D
	if indicator_node != null and is_instance_valid(indicator_node):
		_release_focus_title_for_indicator(indicator_node)
		indicator_node.queue_free()
	var filtered: Array = _active_preview_indicators.filter(
		func(node) -> bool:
			return node != null and is_instance_valid(node)
	)
	_active_preview_indicators.assign(filtered)

const _FOCUS_TITLE_META: StringName = &"bv_focus_title_viz"


## Keeps the area title on screen for the same time this arrow is pointing at it.
func _hold_focus_title_for_indicator(indicator: Node3D, source_node: Node) -> void:
	if indicator == null or not source_node is UI_BrainMonitor_CorticalArea:
		return
	var viz := source_node as UI_BrainMonitor_CorticalArea
	viz.hold_focus_indicator_title()
	indicator.set_meta(_FOCUS_TITLE_META, viz)


## Drops the title hold once, even if both the timer and the source node ask to remove the arrow.
func _release_focus_title_for_indicator(indicator: Node3D) -> void:
	if indicator == null or not indicator.has_meta(_FOCUS_TITLE_META):
		return
	var viz: Variant = indicator.get_meta(_FOCUS_TITLE_META)
	indicator.remove_meta(_FOCUS_TITLE_META)
	if is_instance_valid(viz) and viz is UI_BrainMonitor_CorticalArea:
		(viz as UI_BrainMonitor_CorticalArea).release_focus_indicator_title()


## Defers indicator spawning until transforms are updated, then places it at true world center
func _spawn_indicator_for_node_center(node: Node) -> void:
	# Wait 2 frames to ensure the preview's MeshInstance3D children are instantiated and transformed
	await get_tree().process_frame
	await get_tree().process_frame
	if node == null:
		return
	var aabb := _compute_world_aabb(node)
	var center := aabb.position + (aabb.size / 2.0)
	var world_center := Vector3(center.x, center.y, center.z)
	_spawn_preview_indicator(world_center, world_center.y, node)

## Computes a world-space AABB for a Node3D by aggregating all MeshInstance3D children
func _compute_world_aabb(node: Node) -> AABB:
	# Voxel synapse cylinders are decorative; including them in root AABB breaks auto-frame (camera aims wrong).
	if node.get_meta("bv_exclude_from_scene_aabb", false):
		return AABB()
	var have: bool = false
	var aabb: AABB = AABB()
	# If this node is a mesh, include its transformed bounds
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var local := mi.mesh.get_aabb()
			var p := local.position
			var s := local.size
			var corners := [
				Vector3(p.x, p.y, p.z),
				Vector3(p.x + s.x, p.y, p.z),
				Vector3(p.x, p.y + s.y, p.z),
				Vector3(p.x, p.y, p.z + s.z),
				Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
				Vector3(p.x + s.x, p.y + s.y, p.z),
				Vector3(p.x + s.x, p.y, p.z + s.z),
				Vector3(p.x, p.y + s.y, p.z + s.z)
			]
			for c in corners:
				var wp: Vector3 = mi.global_transform * c
				if !have:
					aabb = AABB(wp, Vector3.ZERO)
					have = true
				else:
					aabb = aabb.expand(wp)
	# Recurse into children
	for child in node.get_children():
		if child is Node:
			var caabb := _compute_world_aabb(child as Node)
			if caabb.size != Vector3.ZERO or !caabb.position.is_equal_approx(Vector3.ZERO):
				if !have:
					aabb = caabb
					have = true
				else:
					aabb = aabb.merge(caabb)
	# Fallback to node position if nothing else was found
	if !have:
		if node is Node3D:
			return AABB((node as Node3D).global_position, Vector3.ZERO)
		else:
			return AABB(Vector3.ZERO, Vector3.ZERO)
	return aabb

var _scroll_fast_modifier_held: bool = false
var _mapping_shift_was_held: bool = false
var _mapping_pinned_cortical_id: StringName = &""
var _mapping_count_buttons_active: bool = false


## Shift held in the main window. The 3D view's own input state does not see that key.
func is_scroll_fast_modifier_held() -> bool:
	return _scroll_fast_modifier_held


## While the intro is running, keep the camera aimed at the scene center as it moves
func _process(delta: float) -> void:
	_scroll_fast_modifier_held = ModifierKeys.shift_held()
	_sync_tab_menu_visibility()
	var has_preview := transforms._manipulation_has_target()
	if transforms._manipulation_active and (transforms._manipulation_gizmo == null or not has_preview):
		transforms._manipulation_active = false
	_emit_tab_hover_event()
	if _debug_large_mesh_scan_enabled:
		_debug_large_mesh_scan_seconds += delta
		if _debug_large_mesh_scan_seconds >= _debug_large_mesh_scan_interval:
			_debug_large_mesh_scan_seconds = 0.0
			_debug_log_large_meshes()
	
	
	# Keep area titles at the top-bar size; lay them out only when the view or the title set changed.
	area_names._update_area_name_labels(delta)
	if transforms._manipulation_active:
		transforms._update_manipulation_gizmo_transform() # screen-constant size follows camera, viewport and UI scale
		transforms._update_manipulation_position_label()
	_sync_mapping_hover_hold()


## Pins the hovered area's mapping lines while Shift is held, and keeps count buttons on those lines.
func _sync_mapping_hover_hold() -> void:
	var shift_held := is_scroll_fast_modifier_held()
	var just_pressed := shift_held and not _mapping_shift_was_held
	_mapping_shift_was_held = shift_held
	var hovered_id := _hovered_cortical_id_for_mapping_hold()
	var next_pin := MappingHoverHold.next_pinned_cortical_id(hovered_id, _mapping_pinned_cortical_id, shift_held, just_pressed)
	if next_pin != _mapping_pinned_cortical_id or next_pin != &"":
		_apply_mapping_line_pin(next_pin)
	_mapping_pinned_cortical_id = next_pin
	if shift_held or _mapping_count_buttons_active:
		_sync_mapping_count_buttons(shift_held)


func _hovered_cortical_id_for_mapping_hold() -> StringName:
	for volume in _previously_moused_over_volumes:
		if volume != null and is_instance_valid(volume) and volume.cortical_area != null:
			return volume.cortical_area.cortical_ID
	return &""


func _apply_mapping_line_pin(pinned_id: StringName) -> void:
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		# Only the primary copy holds the lines, so a both-way area draws them once.
		var pinned: bool = pinned_id != &"" and not viz.is_output_twin and viz.cortical_area != null and viz.cortical_area.cortical_ID == pinned_id
		viz.set_shift_pin_holds_connections(pinned)


func _sync_mapping_count_buttons(shift_held: bool) -> void:
	if _UI_layer_for_BM == null or _pancake_cam == null:
		return
	var specs: Array[Dictionary] = []
	if shift_held:
		for viz in _all_cortical_visualizations():
			if viz == null or not is_instance_valid(viz):
				continue
			if not MappingHoverHold.should_show_count_buttons(viz.neural_connections_visible(), true):
				continue
			specs.append_array(viz.mapping_count_button_specs())
		# Nobody points at an area: number every line that is drawn, whatever asked for it, the nearest to the pointer first.
		if (specs.is_empty() or _connection_inspector_latched) and _mapping_renderer != null:
			specs = _nearest_to_pointer(_mapping_renderer.count_button_specs())
		specs = _dedupe_mapping_count_specs(specs)
	_mapping_count_buttons_active = not specs.is_empty()
	_UI_layer_for_BM.sync_mapping_count_buttons(specs, _pancake_cam)


const MOST_COUNT_BUTTONS: int = 60


## The numbers of a big brain would cover each other, so only those around the pointer are shown.
func _nearest_to_pointer(specs: Array[Dictionary]) -> Array[Dictionary]:
	var pointer: Vector2 = ($SubViewport as SubViewport).get_mouse_position()
	var found: Array = []
	for spec in specs:
		var at: Vector3 = spec["world_position"]
		if at.is_finite() and _pancake_cam.is_position_in_frustum(at):
			found.append([_pancake_cam.unproject_position(at).distance_squared_to(pointer), spec])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var near: Array[Dictionary] = []
	for item: Array in found.slice(0, MOST_COUNT_BUTTONS):
		near.append(item[1])
	return near


## Closest cortical renderer hit along the ray. Skips plate pick volumes and any other non-cortical colliders
## (mother plate, bridges, wireframe shells, etc.) so thin DDA plates behind them still receive hover.
func _raycast_first_cortical_renderer_hit(space: PhysicsDirectSpaceState3D, base_query: PhysicsRayQueryParameters3D) -> Dictionary:
	var excludes: Array[RID] = []
	const MAX_NON_CORTICAL_SKIPS: int = 48
	for _pass_idx in MAX_NON_CORTICAL_SKIPS:
		var q := PhysicsRayQueryParameters3D.new()
		q.from = base_query.from
		q.to = base_query.to
		q.collision_mask = base_query.collision_mask
		q.collide_with_areas = base_query.collide_with_areas
		q.collide_with_bodies = base_query.collide_with_bodies
		q.exclude = excludes
		var ray_hit: Dictionary = space.intersect_ray(q)
		if ray_hit.is_empty():
			return ray_hit
		var collider_variant: Variant = ray_hit.get(&"collider")
		if collider_variant == null:
			return ray_hit
		var collider_node: Node = collider_variant as Node
		if collider_node == null:
			return ray_hit
		if collider_node.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
			return ray_hit
		if collider_variant is CollisionObject3D:
			excludes.append((collider_variant as CollisionObject3D).get_rid())
			continue
		return {}
	return {}


## An area drawn inside a circuit becomes a real one once the pointer is on it. It can be picked from the next frame on.
func _swap_in_area_under(space: PhysicsDirectSpaceState3D, base_query: PhysicsRayQueryParameters3D) -> void:
	if circuit_boxes.insides().is_empty():
		return
	var query := PhysicsRayQueryParameters3D.create(base_query.from, base_query.to, base_query.collision_mask)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return
	var inside := (hit[&"collider"] as Node).get_parent() as UI_BrainMonitor_CircuitInside
	if inside != null:
		circuit_boxes.swap_in(inside, inside.area_of_shape(hit[&"shape"]))


## Volume center of the classifier stamp under the ray.
## Returns [constant Vector3.INF] when the ray is not on a stamp, so a stamp at the world origin still anchors.
## Another cortical volume in front of the stamp keeps the original ray hit.
func _quick_connect_classifier_stamp_anchor(space: PhysicsDirectSpaceState3D, ray_query: PhysicsRayQueryParameters3D, first_hit: Dictionary) -> Vector3:
	var cortical_hit: Dictionary = _raycast_first_cortical_renderer_hit(space, ray_query)
	if cortical_hit.is_empty():
		return Vector3.INF
	var collider: Node = cortical_hit.get(&"collider") as Node
	if collider == null:
		return Vector3.INF
	var renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer = collider.get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer
	if renderer == null:
		return Vector3.INF
	var viz: UI_BrainMonitor_CorticalArea = renderer.get_parent_BM_abstraction()
	if viz == null or viz.cortical_area == null:
		return Vector3.INF
	var other_cortical_in_front: bool = false
	if not first_hit.is_empty():
		var blocking_collider: Node = first_hit.get(&"collider") as Node
		if blocking_collider != null and blocking_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
			other_cortical_in_front = blocking_collider.get_parent() != renderer
	if not GenomeClassifier.quick_connect_should_anchor_on_stamp(viz.cortical_area.is_classifier_sample_memory(), other_cortical_in_front):
		return Vector3.INF
	return viz.get_volume_world_center()


func _emit_tab_hover_event() -> void:
	if _pancake_cam == null or BV == null or BV.UI == null:
		return
	var subviewport := $SubViewport as SubViewport
	if subviewport == null:
		return
	var mouse_pos := subviewport.get_mouse_position()
	var local_rect := Rect2(Vector2.ZERO, Vector2(subviewport.size))
	var is_root_bm: bool = BV.UI.temp_root_bm == self
	var tab_has_mouse: bool = BV.UI.is_mouse_over_tab_brain_monitor() if is_root_bm else false
	if not FEAGIUtils.should_synthesize_brain_monitor_hover(
		is_root_bm,
		tab_has_mouse,
		_is_mouse_hovering_viewport,
		local_rect.has_point(mouse_pos)
	):
		if is_root_bm and tab_has_mouse:
			_hide_all_region_description_labels()
		if not _previously_moused_over_volumes.is_empty(): # the view changed under the pointer, or a tab took its place
			_process_user_input([])
		return
	
	# With the pointer and camera at rest, look again only now and then, for things that moved under the pointer.
	var view := [mouse_pos, _pancake_cam.global_transform, _pancake_cam.fov, subviewport.size]
	var now := Time.get_ticks_msec()
	if view == _last_hover_view and now - _last_hover_msec < RESTING_HOVER_INTERVAL_MSEC:
		return
	_last_hover_view = view
	_last_hover_msec = now

	# Ensure overlay exists before processing hover
	_ensure_ui_overlay()
	
	var ray_start: Vector3 = _pancake_cam.project_ray_origin(mouse_pos)
	var ray_end: Vector3 = ray_start + (_pancake_cam.project_ray_normal(mouse_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	
	var hover_event := UI_BrainMonitor_InputEvent_Hover.new([], ray_start, ray_end)
	_process_user_input([hover_event])

## Debug scan for large meshes without collision (visual-only).
func _debug_log_large_meshes() -> void:
	if _representing_region == null:
		return
	var root := self as Node
	_debug_log_large_meshes_recursive(root)

func _debug_log_large_meshes_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var box_mesh := mesh_instance.mesh as BoxMesh
		if box_mesh != null:
			if mesh_instance.name.begins_with("Edge_"):
				pass
			elif mesh_instance.get_parent() != null and String(mesh_instance.get_parent().name).ends_with("_Wireframe"):
				pass
			else:
				var size = box_mesh.size
				var scale = mesh_instance.global_transform.basis.get_scale()
				var effective_size = Vector3(abs(scale.x) * size.x, abs(scale.y) * size.y, abs(scale.z) * size.z)
				if effective_size.x >= _debug_large_mesh_scan_threshold.x or effective_size.y >= _debug_large_mesh_scan_threshold.y:
					print("🧪 LARGE VISUAL MESH: node=%s path=%s size=%s scale=%s effective=%s" % [
						mesh_instance.name,
						mesh_instance.get_path(),
						size,
						scale,
						effective_size
					])
	if node is CSGShape3D:
		var csg := node as CSGShape3D
		var csg_scale = csg.global_transform.basis.get_scale()
		var csg_aabb = csg.get_aabb()
		var csg_effective = Vector3(abs(csg_scale.x) * csg_aabb.size.x, abs(csg_scale.y) * csg_aabb.size.y, abs(csg_scale.z) * csg_aabb.size.z)
		if csg_effective.x >= _debug_large_mesh_scan_threshold.x or csg_effective.y >= _debug_large_mesh_scan_threshold.y or csg_effective.z >= _debug_large_mesh_scan_threshold.z:
			print("🧪 LARGE CSG: node=%s path=%s aabb=%s scale=%s effective=%s" % [
				csg.name,
				csg.get_path(),
				csg_aabb,
				csg_scale,
				csg_effective
			])
	for child in node.get_children():
		if child is Node:
			_debug_log_large_meshes_recursive(child as Node)

func _ensure_ui_overlay() -> void:
	if _UI_layer_for_BM == null:
		if has_node("SubViewport/UI_Canvas/BM_UI"):
			_UI_layer_for_BM = get_node("SubViewport/UI_Canvas/BM_UI")

func _on_container_mouse_entered() -> void:
	if _pancake_cam:
		_pancake_cam.set_mouse_hover_state(true)
	_is_mouse_hovering_viewport = true
	if BV != null and BV.UI != null:
		BV.UI.set_active_hover_bm(self)
	# Track the last entry position in this SubViewport in pixels
	var sv: SubViewport = $SubViewport
	quick_connect._qc_last_mouse_entry_pos = sv.get_mouse_position()

func _on_container_mouse_exited() -> void:
	if _pancake_cam:
		_pancake_cam.set_mouse_hover_state(false)
	_is_mouse_hovering_viewport = false
	if BV != null and BV.UI != null:
		BV.UI.clear_active_hover_bm(self)
	# Reset bridge and entry tracking when leaving this viewport
	quick_connect._clear_bridge_segment()
	quick_connect._qc_last_mouse_entry_pos = Vector2.ZERO
	box_session._cancel_box_select()
	_process_user_input([]) # nothing is under the pointer now; the panels beside the view would leave the last area lit
	# Root BM sits behind Circuit Builder; mouse_exited fires while the 3D view is still hovered.
	if BV == null or BV.UI == null or BV.UI.temp_root_bm != self:
		_hide_all_region_description_labels()
		if BV != null and BV.UI != null:
			BV.UI.end_live_voxel_inspector_hover(_UI_layer_for_BM)


func has_selected_neurons() -> bool:
	for area: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
		if area != null and is_instance_valid(area) and not area.get_neuron_selection_states().is_empty():
			return true
	return false


func _create_world3d_with_environment() -> World3D:
	var new_world = World3D.new()
	new_world.environment = SceneStyle.make_environment()
	return new_world


## Computes scene bounds and positions camera so all objects fit in view with sensible padding
func _auto_frame_camera_to_objects() -> void:
	# Ensure transforms are current
	await get_tree().process_frame
	await get_tree().process_frame
	# Primary: world-space bounds of cortical meshes and brain region plates ([_compute_scene_aabb]).
	# FEAGI cache coords ([_compute_cortical_data_aabb]) reflect genome/load positions and miss
	# on-plate layout; using them first made R reset look like "before regions" or wrong zoom.
	var aabb := _compute_scene_aabb()
	# Always include any active previews so framing contains in-progress placements
	var previews_aabb := _compute_previews_aabb()
	if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
		aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
	if aabb.size == Vector3.ZERO:
		# Meshes not ready yet: combine FEAGI-derived cortical bounds with region frame world AABBs
		var cortical_aabb := _compute_cortical_data_aabb()
		var regions_aabb := _compute_brain_region_frames_aabb()
		if cortical_aabb.size != Vector3.ZERO or !cortical_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = cortical_aabb
		if regions_aabb.size != Vector3.ZERO or !regions_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = regions_aabb if aabb.size == Vector3.ZERO else aabb.merge(regions_aabb)
		if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
	# Retry a few frames until bounds become valid (meshes may instantiate after load)
	var tries := 0
	while (aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01) and tries < 8:
		await get_tree().process_frame
		aabb = _compute_scene_aabb()
		if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
		tries += 1
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		# Fallback to legacy heuristic using FEAGI coordinates
		if _representing_region and _representing_region.contained_cortical_areas.size() > 0:
			var center_pos := Vector3.ZERO
			for area in _representing_region.contained_cortical_areas:
				center_pos += Vector3(area.coordinates_3D)
			center_pos /= _representing_region.contained_cortical_areas.size()
			_last_scene_center = center_pos
			var legacy_cam := center_pos + Vector3(0, 50, 100)
			_pancake_cam.global_position = legacy_cam
			_pancake_cam.look_at(center_pos, Vector3.UP)
			_pancake_cam.current = true
			_pancake_cam.near = 0.05
			_has_auto_framed_once = true
			_log_objects_relative_to_camera("fallback_legacy")
		return
	var center := aabb.position + (aabb.size / 2.0)
	_last_scene_center = center
	# Choose a straight-on view along +Z, level (no pitch), so we face the circuit
	var up := Vector3.UP
	var dir_hint := Vector3(0, 0, 1) # camera behind +Z looking toward -Z at center
	# Compute FOVs (guard bad/zero FOV)
	var fov_used: float = _pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	if circuit_boxes.arranged() and not _brain_region_visualizations_by_ID.is_empty():
		# Circuits stand in rows on one floor: look down at them a little, from the left.
		_pancake_cam.global_transform = _fit_brain_with_names()
		_framed_as = _pancake_cam.global_transform
		_pancake_cam.current = true
		_has_auto_framed_once = true
		return
	if _is_circuit_view() or (_isolated_cortical_area == null and _brain_region_visualizations_by_ID.is_empty()):
		_pancake_cam.global_transform = _fit_own_view()
		_framed_as = _pancake_cam.global_transform
		_pancake_cam.current = true
		_has_auto_framed_once = true
		return
	# Half extents
	var half_w: float = max(0.01, aabb.size.x * 0.5)
	var half_h: float = max(0.01, aabb.size.y * 0.5)
	var half_d: float = max(0.01, aabb.size.z * 0.5)
	# Compute distance with balanced padding and depth accommodation.
	var distance: float = _compute_frame_distance_for_aabb(aabb, vfov_rad, hfov_rad)
	# Set camera position and orientation (level, centered in Y)
	var cam_pos := center + (dir_hint * distance)
	cam_pos.y = center.y
	_pancake_cam.global_position = cam_pos
	_pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)
	_pancake_cam.current = true
	_pancake_cam.near = 0.05
	_has_auto_framed_once = true
	_log_objects_relative_to_camera("after_auto_frame")

## Computes AABB only over cortical and brain region visualizations for reliable framing
func _compute_scene_aabb() -> AABB:
	var have: bool = false
	var merged := AABB()
	# Merge cortical area visualizations
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	# Merge brain region frames
	for viz in _brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	if _external_io_plates != null and is_instance_valid(_external_io_plates):
		var external_aabb := _compute_world_aabb(_external_io_plates)
		if external_aabb.size != Vector3.ZERO or !external_aabb.position.is_equal_approx(Vector3.ZERO):
			merged = external_aabb if !have else merged.merge(external_aabb)
			have = true
	# Fallback to entire 3D root
	if !have:
		return _compute_world_aabb(_node_3D_root)
	return merged

## Computes depth along camera forward to the front face of this scene's AABB (closest point)
func _compute_front_depth_along_forward(cam: Camera3D) -> float:
	var aabb := _compute_scene_aabb()
	if aabb.size == Vector3.ZERO:
		return max(0.02, cam.near)
	var cam_pos := cam.global_position
	var forward := (-cam.global_transform.basis.z).normalized()
	# Evaluate depths of all 8 AABB corners relative to camera forward
	var p := aabb.position
	var s := aabb.size
	var corners := [
		Vector3(p.x, p.y, p.z),
		Vector3(p.x + s.x, p.y, p.z),
		Vector3(p.x, p.y + s.y, p.z),
		Vector3(p.x, p.y, p.z + s.z),
		Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
		Vector3(p.x + s.x, p.y + s.y, p.z),
		Vector3(p.x + s.x, p.y, p.z + s.z),
		Vector3(p.x, p.y + s.y, p.z + s.z)
	]
	var min_depth: float = 1e20
	for c in corners:
		var v: Vector3 = c - cam_pos
		var d: float = v.dot(forward)
		if d < min_depth:
			min_depth = d
	# Ensure in front of near plane
	return max(min_depth, max(0.02, cam.near))

## Computes tight AABB from cortical area data only (FEAGI coords + dimensions -> Godot space)
func _compute_cortical_data_aabb() -> AABB:
	var have := false
	var merged := AABB()
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		var ca = viz.get("cortical_area")
		if ca == null:
			continue
		var dims = ca.get("dimensions_3D")
		var coords = ca.get("coordinates_3D")
		if dims == null or coords == null:
			continue
		var dimv: Vector3 = Vector3(dims)
		var coordv: Vector3 = Vector3(coords)
		# FEAGI LLF -> Godot min/max
		var min_g: Vector3 = Vector3(coordv.x, coordv.y, -(coordv.z + dimv.z))
		var max_g: Vector3 = Vector3(coordv.x + dimv.x, coordv.y + dimv.y, -coordv.z)
		var a := AABB(min_g, max_g - min_g)
		merged = a if !have else merged.merge(a)
		have = true
	return merged if have else AABB()

## Merges world AABBs of all brain region plate visualizations (same geometry as in [_compute_scene_aabb]).
func _compute_brain_region_frames_aabb() -> AABB:
	var have: bool = false
	var merged := AABB()
	for viz in _brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	return merged if have else AABB()

## Computes world-space AABB for a brain region frame node (includes all its visualizations)
func _compute_region_frame_aabb(region_frame: Node3D) -> AABB:
	if region_frame == null or not is_instance_valid(region_frame):
		return AABB()
	# Use the existing world AABB computation which handles all children recursively
	return _compute_world_aabb(region_frame)

## Frames the camera to show the entire AABB with appropriate distance
func _frame_camera_to_aabb(aabb: AABB) -> void:
	_frame_camera_to_aabb_with_plane(aabb, &"xy")

## Frames the camera to show the AABB from a selected world plane.
## plane_name values:
## - "xy": camera normal to XY plane (along +/-Z)
## - "xz": camera normal to XZ plane (along +/-Y)
## - "yz": camera normal to YZ plane (along +/-X)
func _frame_camera_to_aabb_with_plane(aabb: AABB, plane_name: StringName) -> void:
	if _pancake_cam == null:
		return
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		# Invalid AABB - cannot frame, caller should handle fallback
		return
	var center := aabb.position + (aabb.size / 2.0)
	var view_dir := _resolve_view_direction_for_plane(center, plane_name)
	var up := _resolve_up_for_plane(plane_name)
	_place_camera_for_frame(aabb, center, view_dir, up)


## Places the camera on [param view_dir] from the volume center, looking back at that center.
func _place_camera_for_frame(aabb: AABB, center: Vector3, view_dir: Vector3, up: Vector3) -> void:
	# Compute FOVs (guard bad/zero FOV)
	var fov_used: float = _pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	# Compute distance with balanced padding and depth accommodation.
	var distance: float = _compute_frame_distance_for_aabb_from_orientation(aabb, vfov_rad, hfov_rad, view_dir, up)
	# Set camera position and orientation.
	var cam_pos := center + (view_dir * distance)
	_pancake_cam.global_position = cam_pos
	_pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)


## Frame the camera to an AABB with explicit padding controls.
func _frame_camera_to_aabb_with_padding(aabb: AABB, padding_factor: float, depth_padding_factor: float) -> void:
	_frame_camera_to_aabb_with_padding_and_plane(aabb, padding_factor, depth_padding_factor, &"xy")

## Frame the camera to an AABB with explicit padding controls and plane orientation.
func _frame_camera_to_aabb_with_padding_and_plane(
	aabb: AABB,
	padding_factor: float,
	depth_padding_factor: float,
	plane_name: StringName
) -> void:
	if _pancake_cam == null:
		return
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center := aabb.position + (aabb.size / 2.0)
	var view_dir := _resolve_view_direction_for_plane(center, plane_name)
	var up := _resolve_up_for_plane(plane_name)
	var fov_used: float = _pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	var extents := aabb.size * 0.5
	var right := up.cross(-view_dir).normalized()
	var half_w := max(0.01, extents.dot(Vector3(abs(right.x), abs(right.y), abs(right.z))))
	var half_h := max(0.01, extents.dot(Vector3(abs(up.x), abs(up.y), abs(up.z))))
	var half_d := max(0.01, extents.dot(Vector3(abs(view_dir.x), abs(view_dir.y), abs(view_dir.z))))
	var dist_by_h: float = half_h / max(0.001, tan(vfov_rad * 0.5))
	var dist_by_w: float = half_w / max(0.001, tan(hfov_rad * 0.5))
	var beyond_face: float = max(dist_by_h, dist_by_w) * padding_factor
	beyond_face += half_d * depth_padding_factor
	beyond_face = max(beyond_face, auto_frame_min_dist * 0.5)
	var distance: float = frame_distance_from_center(beyond_face, half_d)
	var cam_pos := center + (view_dir * distance)
	_pancake_cam.global_position = cam_pos
	_pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)


## Distance from the volume center to the camera.
## [param beyond_face] is measured from the surface that faces the camera, not from the midpoint.
static func frame_distance_from_center(beyond_face: float, half_depth: float) -> float:
	return max(half_depth, 0.0) + max(beyond_face, 0.0)


## Compute framing distance with balanced padding and depth.
func _compute_frame_distance_for_aabb(aabb: AABB, vfov_rad: float, hfov_rad: float) -> float:
	return _compute_frame_distance_for_aabb_from_orientation(aabb, vfov_rad, hfov_rad, Vector3(0, 0, 1), Vector3.UP)

func _compute_frame_distance_for_aabb_from_orientation(
	aabb: AABB,
	vfov_rad: float,
	hfov_rad: float,
	view_dir: Vector3,
	up: Vector3
) -> float:
	var extents := aabb.size * 0.5
	var right := up.cross(-view_dir).normalized()
	var half_w := max(0.01, extents.dot(Vector3(abs(right.x), abs(right.y), abs(right.z))))
	var half_h := max(0.01, extents.dot(Vector3(abs(up.x), abs(up.y), abs(up.z))))
	var half_d := max(0.01, extents.dot(Vector3(abs(view_dir.x), abs(view_dir.y), abs(view_dir.z))))
	var dist_by_h: float = half_h / max(0.001, tan(vfov_rad * 0.5))
	var dist_by_w: float = half_w / max(0.001, tan(hfov_rad * 0.5))
	# Fit the face that points at the camera. That gap starts at the surface.
	var beyond_face: float = max(auto_frame_k_height * dist_by_h, auto_frame_k_width * dist_by_w)
	beyond_face = max(beyond_face, auto_frame_min_dist * 0.5)
	return frame_distance_from_center(beyond_face, half_d)


func _resolve_up_for_plane(plane_name: StringName) -> Vector3:
	match plane_name:
		&"xz":
			# FEAGI +Z maps to Godot -Z; keep FEAGI +Z at the top of screen in top view.
			return Vector3(0, 0, -1)
		&"yz":
			return Vector3.UP
		_:
			return Vector3.UP

func _resolve_view_direction_for_plane(center: Vector3, plane_name: StringName) -> Vector3:
	var to_camera := _pancake_cam.global_position - center
	match plane_name:
		&"xz":
			return Vector3(0, signf(to_camera.y), 0) if abs(to_camera.y) > 0.001 else Vector3(0, 1, 0)
		&"yz":
			return Vector3(signf(to_camera.x), 0, 0) if abs(to_camera.x) > 0.001 else Vector3(1, 0, 0)
		_:
			return Vector3(0, 0, signf(to_camera.z)) if abs(to_camera.z) > 0.001 else Vector3(0, 0, 1)

## Computes AABB over active previews (interactive and brain-region previews)
func _compute_previews_aabb() -> AABB:
	var have := false
	var merged := AABB()
	# Interactive previews tracked in _active_previews
	for p in _active_previews:
		if p == null:
			continue
		var a := _compute_world_aabb(p)
		if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
			merged = a if !have else merged.merge(a)
			have = true
	# Brain region previews are added as children but not tracked; include any matching class
	for child in _node_3D_root.get_children():
		if child is UI_BrainMonitor_BrainRegionPreview:
			var a2 := _compute_world_aabb(child)
			if a2.size != Vector3.ZERO or !a2.position.is_equal_approx(Vector3.ZERO):
				merged = a2 if !have else merged.merge(a2)
				have = true
	return merged if have else AABB()


#endregion


#endregion


#endregion


#region Full layout
## Keeps the floor under the lowest area or plate. Runs with the name layout, so only after something moved and the camera is still.
func _fit_scene_floor() -> void:
	if _scene_floor == null:
		return
	var bounds := AABB()
	var have: bool = false
	for viz in area_names._geo_vizs:
		if viz == null or not is_instance_valid(viz):
			continue
		var box: AABB = viz.get_volume_world_aabb()
		bounds = bounds.merge(box) if have else box
		have = true
	for region_viz in area_names._titled_plates():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_circuit_base_world_aabb"):
			var base_box: AABB = region_viz.get_circuit_base_world_aabb()
			if base_box.size != Vector3.ZERO:
				bounds = bounds.merge(base_box) if have else base_box
				have = true
	_scene_floor.visible = have
	if have:
		SceneStyle.fit_floor(_scene_floor, bounds)


#endregion


#endregion


## Group labels sit a touch quieter than names: the same font, size and depth policy, light gray instead of white.
## Opening view of the root scene while circuits are shown with their insides.
const VIEW_FILL: float = 0.88
## Height of the bars over the top of the view.
const VIEW_TOP_GAP_PX: float = 12.0
## Room for the names under the front row.
const VIEW_BOTTOM_MARGIN_PX: float = 90.0
## A circuit's own view: room under it for the names of the lowest areas, and smaller names, as every area has one.
const OWN_VIEW_BOTTOM_MARGIN_PX: float = 40.0
## The least a circuit's own view takes in, in neurons.
const SMALLEST_VIEW: float = 10.0
const BOXED_VIEW_ANGLES := Vector3(-0.5, -0.26, 0.0)


## Debug helper: logs which major objects are in front of vs behind the camera based on dot product with camera forward
func _log_objects_relative_to_camera(context: String = "") -> void:
	if _pancake_cam == null:
		return
	var cam_pos: Vector3 = _pancake_cam.global_position
	var cam_fwd: Vector3 = -_pancake_cam.global_transform.basis.z
	var in_front: Array[String] = []
	var behind: Array[String] = []

	# Collect cortical area viz
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz)
			var center := a.position + (a.size / 2.0)
			var v := center - cam_pos
			var d: float = v.length()
			var dotv: float = v.normalized().dot(cam_fwd)
			var name_str: String = (str(viz.name) if viz != null else "unknown")
			var label: String = name_str + " d=" + str(snapped(d, 0.01))
			if dotv >= 0.0:
				in_front.append(label)
			else:
				behind.append(label)

	# Collect brain region frames
	for viz in _brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz)
			var center := a.position + (a.size / 2.0)
			var v := center - cam_pos
			var d: float = v.length()
			var dotv: float = v.normalized().dot(cam_fwd)
			var name_str2: String = (str(viz.name) if viz != null else "unknown")
			var label: String = name_str2 + " d=" + str(snapped(d, 0.01))
			if dotv >= 0.0:
				in_front.append(label)
			else:
				behind.append(label)

## The user moved the camera. Camera-dependent area work (outline boost, label targets, names) is driven by the scene's own
## camera tick, which sees every kind of camera move; nothing is done here.
func _on_user_camera_moved() -> void:
	pass

## Home frames the whole brain from the front. T, B, F, L, and R are the fixed side views.
func _on_user_camera_reset_requested() -> void:
	_drop_quick_menu()
	frame_all()


## It stands beside what was clicked, which is elsewhere in the new view.
func _drop_quick_menu() -> void:
	if BV.WM != null and QuickCorticalMenu.WINDOW_NAME in BV.WM.loaded_windows:
		BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)


func frame_all() -> void:
	await _auto_frame_camera_to_objects()


## Is the middle of [param viz] somewhere the user can see it, below the top bar?
func shows_area(viz: UI_BrainMonitor_CorticalArea) -> bool:
	var middle: Vector3 = viz.get_volume_world_aabb().get_center()
	return not _pancake_cam.is_position_behind(middle) \
		and _pancake_cam.get_viewport().get_visible_rect().grow_side(SIDE_TOP, -_covered_by_top_bar()).has_point(_pancake_cam.unproject_position(middle))


## T, B, F, L, and R frame the brain from a fixed side. Home remains the front reset.
func _on_camera_standard_view_requested(view_id: int, exact: bool = false) -> void:
	if _pancake_cam == null:
		return
	if transforms._manipulation_dragging or box_session._box_select.is_active():
		return
	var orient: Dictionary = CameraStandardViewLib.orientation(view_id)
	if orient.is_empty():
		push_error("Brain Monitor camera view %d has no orientation" % view_id)
		return
	var boxes := _selected_boxes()
	if boxes.is_empty():
		boxes = _boxes_in_view()
	if boxes.is_empty():
		return
	_drop_quick_menu()
	var basis := Basis.looking_at(-(orient[&"view_dir"] as Vector3), orient[&"up"])
	if view_id == CameraStandardViewLib.VIEW.FRONT and not exact:
		var whole: AABB = boxes.reduce(func(all: AABB, box: AABB) -> AABB: return all.merge(box))
		if whole.size.z > whole.size.y: # rows behind one another: look down on them, or the first hides the rest
			basis = Basis.from_euler(Vector3(BOXED_VIEW_ANGLES.x, 0.0, 0.0))
	_pancake_cam.global_transform = _fit_view(boxes, basis, (OWN_VIEW_BOTTOM_MARGIN_PX if _is_circuit_view() else VIEW_BOTTOM_MARGIN_PX) * BV.UI.loaded_theme_scale.y)
	area_names._update_all_cortical_area_label_positions_to_camera_edge()

## World point under the cursor, for grab-and-drag panning. Empty-handed when nothing is hit.
func _resolve_pan_point(screen_pos: Vector2) -> Dictionary:
	if _pancake_cam == null or _world_3D == null:
		return {&"found": false}
	var ray := PhysicsRayQueryParameters3D.new()
	ray.from = _pancake_cam.project_ray_origin(screen_pos)
	ray.to = ray.from + _pancake_cam.project_ray_normal(screen_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH
	ray.collision_mask = 0x7FFFFFFF
	ray.collide_with_areas = true
	ray.collide_with_bodies = true
	var hit: Dictionary = _raycast_first_cortical_renderer_hit(_world_3D.direct_space_state, ray)
	if hit.has(&"position"):
		return {&"found": true, &"position": hit[&"position"] as Vector3}
	return {&"found": false}


## What zooming goes by: the distance to the thing under the cursor, or to the nearest one in front when the cursor is on
## nothing, and the size of the circuit (in a circuit's own view: of all of it) so that the steps get finer close to it.
func _resolve_zoom_target(screen_pos: Vector2) -> Dictionary:
	if _pancake_cam == null:
		return {&"found": false}
	var eye: Vector3 = _pancake_cam.global_position
	var forward: Vector3 = -_pancake_cam.global_transform.basis.z.normalized()
	var boxes: Array[AABB] = _scene_boxes() if not _is_circuit_view() else ([] as Array[AABB])
	if boxes.is_empty():
		boxes = _boxes_in_view()
	var whole := AABB()
	var nearest: float = INF
	var size: float = 0.0
	for box in boxes:
		whole = box if whole.size == Vector3.ZERO else whole.merge(box)
		var closest: Vector3 = eye.clamp(box.position, box.end)
		if (closest - eye).dot(forward) >= 0.0 and eye.distance_to(closest) < nearest:
			nearest = eye.distance_to(closest)
			size = box.get_longest_axis_size()
	if _is_circuit_view():
		size = whole.get_longest_axis_size()
	# Anything that is there counts, also an area inside a circuit that is only drawn as part of it.
	var ray := PhysicsRayQueryParameters3D.create(_pancake_cam.project_ray_origin(screen_pos), _pancake_cam.project_ray_origin(screen_pos) + _pancake_cam.project_ray_normal(screen_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	ray.collide_with_areas = true
	var hit: Dictionary = _world_3D.direct_space_state.intersect_ray(ray) if _world_3D != null else {}
	if not hit.is_empty():
		var depth: float = ((hit[&"position"] as Vector3) - eye).dot(forward)
		if depth > 0.001:
			return {&"found": true, &"distance": depth, &"size": maxf(size, 1.0), &"under_pointer": true}
	if nearest == INF or nearest < 0.001: # nothing in front, or inside a box: the camera's own way of telling
		return {&"found": false}
	return {&"found": true, &"distance": nearest, &"size": size}


## Orbit pivot for the camera, chosen when an orbit drag starts. See [method CameraOrbitLib.choose_pivot] for the order.
## The isolated inspect view always revolves around that one area.
func _resolve_orbit_pivot() -> Dictionary:
	if is_isolated_cortical_inspect():
		return IsolatedAreaInspectLib.pivot_for_area(_isolated_area_world_aabb())
	var center_hit: Dictionary = {}
	if _pancake_cam != null and _world_3D != null:
		var screen_center: Vector2 = Vector2(($SubViewport as SubViewport).size) * 0.5
		var ray := PhysicsRayQueryParameters3D.new()
		ray.from = _pancake_cam.project_ray_origin(screen_center)
		ray.to = ray.from + _pancake_cam.project_ray_normal(screen_center) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH
		ray.collision_mask = 0x7FFFFFFF
		ray.collide_with_areas = true
		ray.collide_with_bodies = true
		center_hit = _raycast_first_cortical_renderer_hit(_world_3D.direct_space_state, ray)
	return CameraOrbitLib.choose_pivot(_compute_selected_areas_aabb(), center_hit, _compute_scene_aabb())


func _isolated_area_world_aabb() -> AABB:
	if _isolated_cortical_area == null:
		return AABB()
	var viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(_isolated_cortical_area.cortical_ID)
	if viz == null or not is_instance_valid(viz):
		return AABB()
	return viz.get_volume_world_aabb()


func _is_isolated_target_area(area: AbstractCorticalArea) -> bool:
	return _isolated_cortical_area != null and area != null and area.cortical_ID == _isolated_cortical_area.cortical_ID


func is_pointer_over_view() -> bool:
	return _is_mouse_hovering_viewport


## True while this scene is drawing every mapping, not only the area under the pointer.
func _tell_shown() -> void:
	if not is_visible_in_tree():
		if not _previously_moused_over_volumes.is_empty():
			_process_user_input([])
	elif BV.UI != null:
		BV.UI.on_view_shown(self)


func is_connection_inspector_latched() -> bool:
	return _connection_inspector_latched


## Draws every mapping in this scene, or returns areas to the real pointer hover.
func set_connection_inspector_latched(enabled: bool) -> void:
	_connection_inspector_latched = enabled
	if _mapping_renderer != null:
		_mapping_renderer.show_all = enabled
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz.is_output_twin:
			# Both copies would draw the same lines. The primary copy carries them.
			continue
		if enabled or viz not in _previously_moused_over_volumes:
			viz.set_hover_over_volume_state(enabled)
	# The latch changes hover flags: run the notify and layout path now, not on the next idle frame.
	area_names._update_area_name_labels()


## Requester that holds this scene's one-area inspector view on the mapping curve renderer.
var _area_view_requester: RefCounted = null
var _area_view_area_id: StringName = &""


## True while one area's mapping lines are drawn by a command (not by hover and not by the latch).
func has_connection_inspector_area_view() -> bool:
	return _area_view_area_id != &""


## "off", "all" (latched) or "area:<id>" (one-area view). The two on-states never hold together.
func connection_inspector_state() -> String:
	if _connection_inspector_latched:
		return "all"
	if _area_view_area_id != &"":
		return "area:%s" % String(_area_view_area_id)
	return "off"


## Draws one area's incoming, outgoing and recursive lines until released. The toolbar inspector
## button is not touched (the floating Stop button is the way out). Returns false when this scene
## does not draw [param area_id]. Replaces the all-mappings latch and any earlier area view.
func set_connection_inspector_area_view(area_id: StringName) -> bool:
	if _mapping_renderer == null or not _cortical_visualizations_by_ID.has(area_id):
		return false
	if _connection_inspector_latched:
		set_connection_inspector_latched(false)
	if _area_view_requester == null:
		_area_view_requester = RefCounted.new()
	_mapping_renderer.request_area(_area_view_requester, area_id)
	_area_view_area_id = area_id
	return true


## Releases the one-area view (no effect when it is not on).
func clear_connection_inspector_area_view() -> void:
	if _mapping_renderer != null and _area_view_requester != null:
		_mapping_renderer.release_area(_area_view_requester)
	_area_view_area_id = &""


## Render cost facts of this monitor for get_bv_render_stats (see RenderStats.gd). Read-only.
func render_stats_snapshot() -> Dictionary:
	var curves: int = 0
	var build_ms: float = 0.0
	var suppressed: bool = false
	if _mapping_renderer != null:
		_mapping_renderer.flush()
		curves = _mapping_renderer.visible_mapping_count()
		build_ms = _mapping_renderer.last_build_msec()
		suppressed = _mapping_renderer.suppressed
	return {
		"scene": String(name),
		"areas_drawn": _cortical_visualizations_by_ID.size(),
		"inspector": connection_inspector_state(),
		"suppressed": suppressed,
		"curves_drawn": curves,
		"inspector_build_ms": build_ms,
	}


## Keeps this scene's tab-strip inspector button matched to [param enabled].
func sync_connection_inspector_combo(enabled: bool) -> void:
	if _combo != null and is_instance_valid(_combo):
		_combo.sync_connection_inspector_enabled(enabled)


## Forwards a key into this view's camera. Used when the camera's SubViewport does not receive root-viewport keys.
func forward_key_to_camera(event: InputEvent) -> void:
	if _pancake_cam == null:
		return
	_pancake_cam.apply_key_input(event)


func _focus_plane_from_held_number_keys() -> StringName:
	if Input.is_physical_key_pressed(KEY_1):
		return &"xy"
	if Input.is_physical_key_pressed(KEY_2):
		return &"xz"
	if Input.is_physical_key_pressed(KEY_3):
		return &"yz"
	return &""


func _request_isolated_cortical_inspect(area: AbstractCorticalArea) -> void:
	if area == null or BV == null or BV.WM == null:
		return
	BV.WM.spawn_isolated_cortical_inspect(area, self, _click_point_in_root_viewport())


## Mouse position for this Brain Monitor, in the same root-viewport space as floating windows.
func _click_point_in_root_viewport() -> Vector2:
	var local := _get_bm_mouse_position()
	var global_rect := get_global_rect()
	var viewport_size := Vector2(($SubViewport as SubViewport).size)
	if viewport_size.x > 1.0 and viewport_size.y > 1.0 and global_rect.size.x > 1.0 and global_rect.size.y > 1.0:
		local = Vector2(local.x * global_rect.size.x / viewport_size.x, local.y * global_rect.size.y / viewport_size.y)
	var point := global_rect.position + local
	var anchor_viewport := get_viewport()
	if anchor_viewport is SubViewport:
		var container := anchor_viewport.get_parent()
		if container is SubViewportContainer:
			point += (container as SubViewportContainer).get_global_position()
	return point


## Combined world bounds of the selected cortical areas shown in this Brain Monitor. Empty when none are shown here.
func _compute_selected_areas_aabb() -> AABB:
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return AABB()
	var have: bool = false
	var merged := AABB()
	for area in BV.UI.selection_system.get_highlighted_cortical_areas():
		if area == null:
			continue
		var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(area.cortical_ID))
		if viz == null:
			continue
		var area_aabb: AABB = viz.get_volume_world_aabb()
		if area_aabb.size == Vector3.ZERO:
			continue
		merged = area_aabb if not have else merged.merge(area_aabb)
		have = true
	return merged if have else AABB()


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


## Click handling when the ray hits a cortical renderer collider (primary hit only).
func _handle_cortical_pick_click_event(
	bm_input_event: UI_BrainMonitor_InputEvent_Abstract,
	hit_parent: UI_BrainMonitor_AbstractCorticalAreaRenderer,
	hit_world_location: Vector3,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var hit_parent_parent: UI_BrainMonitor_CorticalArea = hit_parent.get_parent_BM_abstraction()
	if hit_parent_parent == null:
		return
	var neuron_coordinate_clicked: Vector3i = hit_parent.world_godot_position_to_neuron_coordinate(hit_world_location)
	currently_moused_over_volumes.append(hit_parent_parent)
	var arr_test: Array[GenomeObject] = [_selection_object_for_cortical_area(hit_parent_parent.cortical_area)]
	if not bm_input_event.button_pressed:
		return
	if IsolatedAreaInspectLib.is_open_gesture(
		bm_input_event.ctrl_pressed,
		bm_input_event.shift_pressed,
		bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN,
		bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY,
		bm_input_event.button_pressed,
		bm_input_event.was_dragging,
	):
		if not is_isolated_cortical_inspect():
			_request_isolated_cortical_inspect(hit_parent_parent.cortical_area)
		return
	if is_isolated_cortical_inspect():
		var isolated_plane: StringName = _focus_plane_from_held_number_keys()
		if bm_input_event.ctrl_pressed and isolated_plane != &"" and (bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY):
			var isolated_aabb: AABB = _compute_world_aabb(hit_parent)
			if isolated_aabb.size != Vector3.ZERO and (isolated_aabb.size.x + isolated_aabb.size.y + isolated_aabb.size.z) > 0.01:
				_frame_camera_to_aabb_with_plane(isolated_aabb, isolated_plane)
			return
		if UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.HOLD_TO_SELECT_NEURONS in bm_input_event.all_buttons_being_held and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
			if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
				return
			var isolated_selected: bool = hit_parent_parent.toggle_neuron_selection_state(neuron_coordinate_clicked)
			cortical_area_selected_neurons_changed.emit(hit_parent_parent.cortical_area, hit_parent_parent.get_neuron_selection_states())
			cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, isolated_selected)
		return
	# Cortical Area Explorer is the picker while it is open, including voxel-click mode.
	if (bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY) and _choose_area_in_open_cortical_explorer(hit_parent_parent.cortical_area):
		return
	var quick_connect_override_active: bool = BV != null and BV.UI != null and BV.UI.selection_system != null and BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT)
	var quick_connect_neuron_click_voxel_mode: bool = _should_disable_unit_group_auto_selection_for_click()
	var selecting_quick_connect_neuron_voxel_with_click: bool = quick_connect_neuron_click_voxel_mode and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN
	if (not quick_connect_override_active and UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.HOLD_TO_SELECT_NEURONS in bm_input_event.all_buttons_being_held) or selecting_quick_connect_neuron_voxel_with_click:
		if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
			return
		var is_neuron_selected: bool = hit_parent_parent.toggle_neuron_selection_state(neuron_coordinate_clicked)
		cortical_area_selected_neurons_changed.emit(hit_parent_parent.cortical_area, hit_parent_parent.get_neuron_selection_states())
		cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, is_neuron_selected)
	else:
		if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
			if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
				return
			# Quick Connect destination is the clicked area alone. Ctrl still multi-selects.
			if quick_connect_override_active and not bm_input_event.ctrl_pressed:
				var qc_ctx: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
				if hit_parent_parent.cortical_area.current_parent_region != _representing_region:
					qc_ctx = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
				var qc_clicked: AbstractCorticalArea = hit_parent_parent.cortical_area
				var qc_object: GenomeObject = _selection_object_for_cortical_area(qc_clicked)
				var qc_selection: SelectionSystem = BV.UI.selection_system
				qc_selection.clear_all_highlighted()
				qc_selection.add_to_highlighted(qc_object)
				qc_selection.select_objects(qc_ctx, [qc_object])
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and _is_quick_connect_neuron_waiting_for_entire_area_selection():
					cortical_area_selected_neurons_changed_delta.emit(qc_clicked, neuron_coordinate_clicked, true)
				return
			if bm_input_event.ctrl_pressed:
				var focus_plane: StringName = _focus_plane_from_held_number_keys()
				if focus_plane != &"":
					if _pancake_cam:
						var cortical_aabb = _compute_world_aabb(hit_parent)
						if cortical_aabb.size != Vector3.ZERO and (cortical_aabb.size.x + cortical_aabb.size.y + cortical_aabb.size.z) > 0.01:
							_frame_camera_to_aabb_with_plane(cortical_aabb, focus_plane)
							print("Focused camera on cortical area: %s (%s plane)" % [hit_parent_parent.cortical_area.cortical_ID, String(focus_plane).to_upper()])
						else:
							_pancake_cam.teleport_to_look_at_without_changing_angle(hit_parent.global_position)
							print("Focused camera on cortical area: %s (fallback)" % hit_parent_parent.cortical_area.cortical_ID)
				else:
					var ctx: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
					if hit_parent_parent.cortical_area.current_parent_region != _representing_region:
						ctx = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
					var clicked_area: AbstractCorticalArea = hit_parent_parent.cortical_area
					var clicked_object: GenomeObject = _selection_object_for_cortical_area(clicked_area)
					var selection_system: SelectionSystem = BV.UI.selection_system
					if selection_system.is_highlighted(clicked_object):
						selection_system.remove_from_highlighted(clicked_object)
					elif clicked_object is GenomeClassifier:
						selection_system.add_to_highlighted(clicked_object)
					else:
						var unit_members: Array[AbstractCorticalArea] = _get_unit_group_members(clicked_area)
						var filtered_group: Array[AbstractCorticalArea] = []
						if unit_members.size() > 1:
							var clicked_region = clicked_area.current_parent_region
							for m in unit_members:
								if m.current_parent_region == clicked_region:
									filtered_group.append(m)
						if filtered_group.size() > 1:
							for member in filtered_group:
								if not selection_system.is_highlighted(member):
									selection_system.add_to_highlighted(member)
						else:
							selection_system.add_to_highlighted(clicked_area)
					BV.UI.selection_system.select_objects(ctx)
				return
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
				var ctx_select: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
				if hit_parent_parent.cortical_area.current_parent_region != _representing_region:
					ctx_select = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
				if _is_menu_click_on_group(bm_input_event, arr_test[0]):
					BV.UI.selection_system.select_objects(ctx_select)
					return
				var to_select: Array[GenomeObject] = arr_test
				BV.UI.selection_system.clear_all_highlighted()
				for obj in to_select:
					BV.UI.selection_system.add_to_highlighted(obj)
				BV.UI.selection_system.select_objects(ctx_select, to_select)
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and _is_quick_connect_neuron_waiting_for_entire_area_selection():
					cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, true)
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
					BV.UI.selection_system.cortical_area_voxel_clicked(hit_parent_parent.cortical_area, neuron_coordinate_clicked)


func _process_user_input(bm_input_events: Array[UI_BrainMonitor_InputEvent_Abstract]) -> void:
	_ensure_ui_overlay()
	var current_space: PhysicsDirectSpaceState3D = _world_3D.direct_space_state
	var currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea] = []
	var currently_mousing_over_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {} # where Array is an Array of Vector3i representing Neuron Coordinates
	
	for bm_input_event in bm_input_events: # multiple events can happen at once
		
		if bm_input_event is UI_BrainMonitor_InputEvent_Hover:
			# If user is currently dragging a gizmo axis, consume hover moves to update preview.
			if transforms._manipulation_active and transforms._manipulation_dragging and UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN in bm_input_event.all_buttons_being_held:
				transforms._process_manipulation_drag(bm_input_event)
				continue
			if box_session._box_select.is_active():
				box_session._update_box_select_pointer()
				if box_session._box_select.is_dragging():
					continue
			_swap_in_area_under(current_space, bm_input_event.get_ray_query())
			var action_body := transforms._raycast_close_handle(bm_input_event.get_ray_query()) if transforms._manipulation_active else null
			var action_kind: StringName = transforms._get_gizmo_action_kind(action_body)
			var hit: Dictionary = current_space.intersect_ray(bm_input_event.get_ray_query())
			if _debug_hover_identity_enabled:
				var hovered_collider := hit.get(&"collider") if not hit.is_empty() else null
				if hovered_collider is Node:
					var hovered_node := hovered_collider as Node
					if hovered_node.get_path() != _last_hovered_debug_path:
						_last_hovered_debug_path = hovered_node.get_path()
						print("🧪 HOVER DEBUG: node=%s path=%s class=%s" % [hovered_node.name, hovered_node.get_path(), hovered_node.get_class()])
				elif hit.is_empty() and _last_hovered_debug_path != NodePath(""):
					_last_hovered_debug_path = NodePath("")
					print("🧪 HOVER DEBUG: node=<none>")
			if transforms._manipulation_active and transforms._manipulation_gizmo != null:
				if transforms._manipulation_gizmo.has_method("set_close_hovered"):
					transforms._manipulation_gizmo.set_close_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE)
				if transforms._manipulation_gizmo.has_method("set_accept_hovered"):
					transforms._manipulation_gizmo.set_accept_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT)
			# Single gizmo ray for axis hover text + per-axis arrow scale (close/accept suppress axis highlight).
			var gizmo_hover_hit: Dictionary = {}
			var gizmo_axis_hover_index: int = -1
			if transforms._manipulation_active and transforms._manipulation_gizmo != null:
				if action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
					gizmo_hover_hit = transforms._raycast_gizmo(bm_input_event.get_ray_query())
					if not gizmo_hover_hit.is_empty():
						var pick_body: StaticBody3D = gizmo_hover_hit.get(&"collider") as StaticBody3D
						if pick_body and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
							var pick_kind: StringName = pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
							if pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
								gizmo_axis_hover_index = int(pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS))
				if transforms._manipulation_gizmo.has_method("set_axis_hovered"):
					transforms._manipulation_gizmo.set_axis_hovered(gizmo_axis_hover_index)
			if transforms._manipulation_active and _UI_layer_for_BM != null:
				if action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
					_UI_layer_for_BM.show_gizmo_cancel_hover()
					continue
				if action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
					if _UI_layer_for_BM.has_method("show_gizmo_accept_hover"):
						_UI_layer_for_BM.show_gizmo_accept_hover()
					continue
				if not gizmo_hover_hit.is_empty():
					var body: StaticBody3D = gizmo_hover_hit.get(&"collider") as StaticBody3D
					if body and body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
						var kind: StringName = body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
						if kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
							var axis: int = body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS)
							var is_move: bool = kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_MOVE
							_UI_layer_for_BM.show_gizmo_axis_hover(axis, is_move)
							continue
			var source_bm = BV.UI.qc_guide_source_bm
			# Compute end point and hover state if either we own the guide or we need to draw a bridge
			var need_visual := quick_connect._qc_guide_active or (source_bm != null)
			if need_visual:
				var end_point: Vector3
				var is_over_cortical: bool = false
				var anchor_on_classifier: bool = false
				# Default to thin guide when not over a cortical area.
				# Region shells and plates sit in front of areas. The line follows the area, not that shell.
				quick_connect._qc_guide_current_radius = quick_connect._qc_guide_radius_thin
				var cortical_guide_hit: Dictionary = _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
				var guide_hit: Dictionary = cortical_guide_hit if QuickConnectDestinationPickLib.guide_follows_cortical_hit(not cortical_guide_hit.is_empty()) else {}
				if quick_connect._qc_guide_active and quick_connect._qc_guide_end_locked:
					end_point = quick_connect._qc_guide_locked_end
					is_over_cortical = true
					anchor_on_classifier = true
					quick_connect._qc_guide_current_radius = quick_connect._qc_guide_radius_thick
				elif guide_hit.is_empty():
					# Fallback: keep at the mouse tip but limit depth (Z) relative to camera
					var rq: PhysicsRayQueryParameters3D = bm_input_event.get_ray_query()
					var ray_from: Vector3 = rq.from
					var ray_to: Vector3 = rq.to
					var cam: Camera3D = _pancake_cam
					var forward: Vector3 = (-cam.global_transform.basis.z).normalized()
					var from_to: Vector3 = ray_to - ray_from
					# project vector onto camera forward to get depth along view, clamp depth
					var depth_along_view: float = from_to.dot(forward)
					var clamped_depth: float = clamp(depth_along_view, 0.0, quick_connect._qc_guide_off_target_depth)
					# recompute endpoint along the ray direction but with limited depth component
					var ray_dir: Vector3 = from_to.normalized()
					# Find scale such that ray_dir's projection on forward equals clamped_depth
					var proj_on_fwd: float = max(0.0001, ray_dir.dot(forward))
					var scale: float = clamped_depth / proj_on_fwd
					end_point = ray_from + ray_dir * scale
				else:
					end_point = guide_hit[&"position"]
					var collider_parent = (guide_hit[&"collider"] as Node).get_parent()
					is_over_cortical = collider_parent is UI_BrainMonitor_AbstractCorticalAreaRenderer
					if is_over_cortical:
						quick_connect._qc_guide_current_radius = quick_connect._qc_guide_radius_thick
					var stamp_anchor: Vector3 = _quick_connect_classifier_stamp_anchor(current_space, bm_input_event.get_ray_query(), guide_hit)
					if stamp_anchor != Vector3.INF:
						end_point = stamp_anchor
						is_over_cortical = true
						anchor_on_classifier = true
						quick_connect._qc_guide_current_radius = quick_connect._qc_guide_radius_thick
					# Cap distance when over cortical as well (using a larger cap).
					# A classifier anchor must stay on the stamp, so it is not shortened.
					elif quick_connect._qc_guide_active:
						var vec2: Vector3 = end_point - quick_connect._qc_guide_start
						var d2: float = vec2.length()
						if d2 > quick_connect._qc_guide_max_distance_on_target:
							end_point = quick_connect._qc_guide_start + vec2.normalized() * quick_connect._qc_guide_max_distance_on_target
				# Update visuals depending on which BM we are
				if quick_connect._qc_guide_active:
					# We are the source BM: update the main guide; clear any local bridge
					quick_connect._clear_bridge_segment()
					quick_connect._set_quick_connect_guide_color(is_over_cortical)
					# Save source segment for combined logging
					BV.UI.qc_last_source_scene_name = name
					BV.UI.qc_last_source_start = quick_connect._qc_guide_start
					BV.UI.qc_last_source_end = end_point
					quick_connect.update_quick_connect_guide(end_point, anchor_on_classifier)
				elif source_bm != null and source_bm != self and _is_mouse_hovering_viewport and GenomeClassifier.quick_connect_should_draw_cross_scene_bridge(source_bm.quick_connect._qc_guide_end_locked):
					# We are a non-source BM: draw/update the bridge segment using the SAME curve logic.
					# Skip when this viewport is not under the cursor, and once the destination end is stuck,
					# so moving into the root scene does not grow a second line.
					var sv: SubViewport = $SubViewport
					var cam2: Camera3D = _pancake_cam
					var mouse2: Vector2 = sv.get_mouse_position()
					# On first entry, cache a static start on the left edge; reuse afterwards
					if quick_connect._qc_last_mouse_entry_pos == Vector2.ZERO:
						quick_connect._qc_last_mouse_entry_pos = Vector2(1.0, mouse2.y)
					var edge_px: Vector2 = quick_connect._qc_last_mouse_entry_pos
					var edge_origin: Vector3 = cam2.project_ray_origin(edge_px)
					var edge_dir: Vector3 = cam2.project_ray_normal(edge_px)
					var forward2: Vector3 = (-cam2.global_transform.basis.z).normalized()
					# Compute front-face depth of this scene's AABB along camera forward
					var front_depth: float = _compute_front_depth_along_forward(cam2)
					# Solve for t so that dot((edge_origin + edge_dir * t) - cam_pos, forward) = front_depth
					var cam_pos2: Vector3 = cam2.global_position
					var num: float = front_depth - (edge_origin - cam_pos2).dot(forward2)
					var denom2: float = max(0.0001, edge_dir.dot(forward2))
					var t2: float = num / denom2
					# Small epsilon forward to avoid clipping with near plane
					var epsilon2: float = 0.05
					var bridge_start: Vector3 = edge_origin + edge_dir * (t2 + epsilon2)
					# End: mouse tip in this scene (hit or forward depth), same as native logic above.
					# A chosen classifier keeps the bridge on the stamp.
					var curr_origin: Vector3 = cam2.project_ray_origin(mouse2)
					var curr_dir: Vector3 = cam2.project_ray_normal(mouse2)
					var bridge_end: Vector3 = quick_connect._qc_bridge_locked_end if quick_connect._qc_bridge_end_locked else end_point
					if quick_connect._qc_bridge_end_locked:
						is_over_cortical = true
					elif guide_hit.is_empty():
						var depth2: float = quick_connect._qc_bridge_off_target_depth
						var proj2: float = max(0.0001, curr_dir.dot(forward2))
						var scale2: float = depth2 / proj2
						bridge_end = curr_origin + curr_dir * scale2
					quick_connect._set_quick_connect_guide_color(is_over_cortical)
					# Save bridge segment for combined logging
					BV.UI.qc_last_bridge_scene_name = name
					BV.UI.qc_last_bridge_start = bridge_start
					BV.UI.qc_last_bridge_end = bridge_end
					quick_connect._update_or_create_bridge_segment(bridge_start, bridge_end)
					# Emit combined log once both segments are available
					if BV.UI.qc_last_source_scene_name != "" and BV.UI.qc_last_bridge_scene_name != "":
						BV.UI.qc_log_both()
				elif source_bm != null and source_bm != self:
					quick_connect._clear_bridge_segment()
			# Plate volumes sit in front of neurons mounted on a region. Do not let that hover
			# swallow the neuron; live neuron and synapse inspectors use the cortical hit.
			var cortical_hover_hit: Dictionary = _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
			var neuron_under_cursor: bool = not cortical_hover_hit.is_empty() and _title_in_front_of(_get_bm_mouse_position(), cortical_hover_hit) == null
			if not VoxelInspectorSummary.plate_hover_defers_to_neuron(neuron_under_cursor):
				var title_region: UI_BrainMonitor_BrainRegion3D = _pick_region_title_at_screen(_get_bm_mouse_position())
				if title_region != null:
					_apply_region_title_or_plate_hover(title_region)
					continue
				var plate_region: UI_BrainMonitor_BrainRegion3D = _raycast_first_description_hover_region(current_space, bm_input_event.get_ray_query())
				if plate_region != null:
					_apply_region_title_or_plate_hover(plate_region)
					continue
			if hit.is_empty():
				# Mousing over nothing right now
				
				_UI_layer_for_BM.clear() # temp!
				_hide_all_region_description_labels()
				
				continue
				
			var hit_body: StaticBody3D = hit[&"collider"]
			
			# PRIORITY: Plate click areas first so we don't short-circuit on region frame parent
			if _is_region_plate_or_label_click_area(hit_body):
				var region_frame = hit_body.get_parent()
				if region_frame and _UI_layer_for_BM:
					var plate_kind := ""
					match hit_body.name:
						"InputPlateClickArea": plate_kind = "Input plate"
						"OutputPlateClickArea": plate_kind = "Output plate"
						"MotherPlateClickArea", "RegionLabelClickArea": plate_kind = ""
						_:
							plate_kind = "Plate"
					if region_frame != null and region_frame.has_method("is_external_io_anchor") and region_frame.is_external_io_anchor():
						_show_plate_frame_hover(region_frame, plate_kind, "External")
					else:
						var region_name: String = "Region"
						if region_frame and region_frame.get("representing_region") != null:
							var rep = region_frame.get("representing_region")
							var fname = rep.get("friendly_name") if rep != null else null
							if fname != null:
								region_name = str(fname)
						_UI_layer_for_BM.show_plate_hover(region_name, plate_kind)
						if _is_region_description_hover_collider(hit_body):
							_show_region_description_tooltip_for_frame(region_frame)
			# Cortical pick: use a pass-through ray so plate pick volumes do not hide output-side areas
			var showed_live_voxel_inspector := false
			if not cortical_hover_hit.is_empty():
				var cortical_collider: StaticBody3D = cortical_hover_hit.get(&"collider") as StaticBody3D
				if cortical_collider != null and cortical_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
					var hit_parent: UI_BrainMonitor_AbstractCorticalAreaRenderer = cortical_collider.get_parent()
					var hit_world_location: Vector3 = cortical_hover_hit["position"]
					var hit_parent_parent: UI_BrainMonitor_CorticalArea = hit_parent.get_parent_BM_abstraction()
					var neuron_coordinate_mousing_over: Vector3i = hit_parent.world_godot_position_to_neuron_coordinate(hit_world_location)
					if hit_parent_parent:
						currently_moused_over_volumes.append(hit_parent_parent)
						if hit_parent_parent in currently_mousing_over_neurons:
							if neuron_coordinate_mousing_over not in currently_mousing_over_neurons[hit_parent_parent]:
								currently_mousing_over_neurons[hit_parent_parent].append(neuron_coordinate_mousing_over)
						else:
							var typed_arr: Array[Vector3i] = [neuron_coordinate_mousing_over]
							currently_mousing_over_neurons[hit_parent_parent] = typed_arr
						
						if _UI_layer_for_BM != null:
							_UI_layer_for_BM.mouse_over_single_cortical_area(hit_parent_parent.cortical_area, neuron_coordinate_mousing_over)
							if BV != null and BV.UI != null:
								BV.UI.request_live_voxel_inspector(_UI_layer_for_BM, hit_parent_parent.cortical_area, neuron_coordinate_mousing_over, _get_bm_mouse_position())
								showed_live_voxel_inspector = true
			elif (not _is_region_description_hover_collider(hit_body)) and hit_body.get_parent() and hit_body.get_parent().get_script() and hit_body.get_parent().get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
				var region_frame = hit_body.get_parent()  # UI_BrainMonitor_BrainRegion3D
				if region_frame:
					_hide_all_region_description_labels()
					region_frame.set_hover_state(true)
					# Fallback plate detection by hit position against plate meshes (in case plate colliders weren't hit)
					if _UI_layer_for_BM:
						var hit_pos: Vector3 = hit["position"]
						var plate_map := {
							"Input plate": "RegionAssembly/InputPlate",
							"Output plate": "RegionAssembly/OutputPlate"
						}
						var plate_wire_map := {
							"Input plate": "RegionAssembly/InputPlate_Wireframe",
							"Output plate": "RegionAssembly/OutputPlate_Wireframe"
						}
						for plate_label in plate_map.keys():
							if region_frame.has_node(plate_map[plate_label]) or region_frame.has_node(plate_wire_map[plate_label]):
								var plate_path = plate_map[plate_label] if region_frame.has_node(plate_map[plate_label]) else plate_wire_map[plate_label]
								var plate: MeshInstance3D = region_frame.get_node(plate_path)
								if plate.mesh is BoxMesh:
									var box: BoxMesh = plate.mesh as BoxMesh
									var half_x = box.size.x * 0.5
									var half_z = box.size.z * 0.5
									# Project the view ray onto the plate's Z level for precise Z matching
									var rq: PhysicsRayQueryParameters3D = bm_input_event.get_ray_query()
									var ray_from: Vector3 = rq.from
									var ray_to: Vector3 = rq.to
									var z_plate: float = plate.global_position.z
									var z_dir: float = ray_to.z - ray_from.z
									if abs(z_dir) < 0.0001:
										continue
									var t: float = (z_plate - ray_from.z) / z_dir
									if t < 0.0 or t > 1.0:
										continue
									var projected: Vector3 = ray_from.lerp(ray_to, t)
									var local: Vector3 = plate.global_transform.affine_inverse() * projected
									if abs(local.x) <= half_x and abs(local.z) <= half_z:
										var hover_name: String = "External" if region_frame.is_external_io_anchor() else region_frame.representing_region.friendly_name
										_show_plate_frame_hover(region_frame, plate_label, hover_name)
										break
			# Check if we hit a plate click area (input/output/mother) or region title
			elif _is_region_plate_or_label_click_area(hit_body):
				var region_frame = hit_body.get_parent()
				if region_frame and _UI_layer_for_BM:
					var plate_kind := ""
					match hit_body.name:
						"InputPlateClickArea": plate_kind = "Input plate"
						"OutputPlateClickArea": plate_kind = "Output plate"
						"MotherPlateClickArea", "RegionLabelClickArea": plate_kind = ""
						_:
							plate_kind = "Plate"
					if region_frame.has_method("is_external_io_anchor") and region_frame.is_external_io_anchor():
						_show_plate_frame_hover(region_frame, plate_kind, "External")
					else:
						var region_name := "Region"
						if region_frame.representing_region:
							region_name = region_frame.representing_region.friendly_name
						_UI_layer_for_BM.show_plate_hover(region_name, plate_kind)
						if _is_region_description_hover_collider(hit_body):
							_show_region_description_tooltip_for_frame(region_frame)
			if not showed_live_voxel_inspector and BV != null and BV.UI != null:
				BV.UI.end_live_voxel_inspector_hover(_UI_layer_for_BM)
			
		elif bm_input_event is UI_BrainMonitor_InputEvent_Click:
			
			# special cases for actions
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.FIRE_SELECTED_NEURONS && bm_input_event.button_pressed: # special case when firing neurons
				repeated_firing._handle_fire_selected_neurons_key(bm_input_event.shift_pressed)
				return
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.CLEAR_ALL_SELECTED_NEURONS && bm_input_event.button_pressed: # special case when clearing all neurons
				repeated_firing._stop_continuous_selected_neuron_firing(true)
				var announced_clear: Dictionary = {}
				for bm_cortical_area in _all_cortical_visualizations():
					# Check if the cortical area object is still valid before accessing it
					if not is_instance_valid(bm_cortical_area):
						continue
					var had_selected_neurons: bool = not bm_cortical_area.get_neuron_selection_states().is_empty()
					bm_cortical_area.clear_all_neuron_selection_states() # slow but I dont care right now
					if had_selected_neurons:
						SelectionActions.neurons_cleared_in = Engine.get_process_frames()
					if had_selected_neurons and bm_cortical_area.cortical_area != null and not announced_clear.has(bm_cortical_area.cortical_area.cortical_ID):
						announced_clear[bm_cortical_area.cortical_area.cortical_ID] = true
						var cleared_selection: Array[Vector3i] = []
						cortical_area_selected_neurons_changed.emit(bm_cortical_area.cortical_area, cleared_selection)
				requesting_to_clear_all_selected_neurons.emit()
			
			
			
			# When manipulation active, raycast gizmo first (axes + close) so cortical areas/plates cannot block.
			if transforms._manipulation_active:
				# Always prioritize explicit action-handle hits to avoid axis/body intersections stealing the click.
				var action_body_active := transforms._raycast_close_handle(bm_input_event.get_ray_query())
				var action_kind_active: StringName = transforms._get_gizmo_action_kind(action_body_active)
				if action_kind_active != &"":
					if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
						if action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
							transforms._cancel_manipulation()
						elif action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
							transforms._finish_manipulation_drag_and_confirm()
					continue
				var gizmo_hit: Dictionary = transforms._raycast_gizmo(bm_input_event.get_ray_query())
				if not gizmo_hit.is_empty():
					var hit_body: StaticBody3D = gizmo_hit[&"collider"] as StaticBody3D
					if is_instance_valid(hit_body):
						if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) and hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
							if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
								transforms._cancel_manipulation()
							continue
						if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
							if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
								if bm_input_event.button_pressed:
									transforms._start_manipulation_drag(hit_body, bm_input_event)
								else:
									transforms._manipulation_dragging = false
									if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
										_pancake_cam.call("set_tank_pan_enabled", true)
							continue
				# Gizmo not hit: click outside, save.
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
					if not transforms.is_placing_new(): # what does not exist yet needs its Add button, the check mark or Enter
						transforms._finish_manipulation_drag_and_confirm()
					continue
			if box_session._try_handle_box_select_click(bm_input_event, currently_moused_over_volumes):
				continue
			# Use primary ray hit only for clicks so plate / brain-region picks stay authoritative.
			# Pass-through cortical picking is hover-only (area labels on output plates).
			_process_scene_pick_click(bm_input_event, currently_moused_over_volumes)
	
	# Higlight what has been moused over (and unhighlight what hasnt) (this is slow but not really a problem right now)
	var prev_valid_volumes: Array[UI_BrainMonitor_CorticalArea] = _previously_moused_over_volumes.filter(
		func(volume): return volume != null and is_instance_valid(volume)
	)
	var curr_valid_volumes: Array[UI_BrainMonitor_CorticalArea] = currently_moused_over_volumes.filter(
		func(volume): return volume != null and is_instance_valid(volume)
	)
	for previously_moused_over_volume in prev_valid_volumes:
		if previously_moused_over_volume not in curr_valid_volumes:
			# A latched inspector keeps every mapping until backtick or Stop Inspector.
			if not _connection_inspector_latched:
				previously_moused_over_volume.set_hover_over_volume_state(false)
	for currently_moused_over_volume in curr_valid_volumes:
		if currently_moused_over_volume not in prev_valid_volumes:
			currently_moused_over_volume.set_hover_over_volume_state(true)
	_previously_moused_over_volumes = curr_valid_volumes
	
	# highlight neurons that are moused over (and unhighlight what wasnt)
	var previous_valid: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {}
	for previous_area in _previously_moused_over_cortical_area_neurons.keys():
		if previous_area != null and is_instance_valid(previous_area):
			var prev_list = _previously_moused_over_cortical_area_neurons[previous_area]
			if prev_list is Array:
				previous_valid[previous_area] = prev_list
	_previously_moused_over_cortical_area_neurons = previous_valid
	currently_mousing_over_neurons.merge(previous_valid, false)
	for cortical_area in currently_mousing_over_neurons.keys():
		var typed_arr: Array[UI_BrainMonitor_CorticalArea] = []
		if len(currently_mousing_over_neurons[cortical_area]) == 0:
			# Cortical area has nothing hovering over it, tell the renderer to clear it
			cortical_area.clear_hover_state_for_all_neurons()
			currently_mousing_over_neurons.erase(cortical_area)
		else:
			# cortical area has things hovering over it, tell renderer to show it
			cortical_area.set_highlighted_neurons(currently_mousing_over_neurons[cortical_area])
		currently_mousing_over_neurons[cortical_area] = typed_arr
	_previously_moused_over_cortical_area_neurons = currently_mousing_over_neurons

#region Interaction

func _get_bm_mouse_position() -> Vector2:
	if _pancake_cam != null and _pancake_cam.pointer != Vector2.INF:
		return _pancake_cam.pointer
	var sv: SubViewport = $SubViewport
	return sv.get_mouse_position()


## Checks the clicked cortical area in Cortical Area Explorer. The area itself is used, not a classifier stand-in.
func _choose_area_in_open_cortical_explorer(area: AbstractCorticalArea) -> bool:
	if area == null or BV == null or BV.WM == null:
		return false
	if WindowSelectGenomeObject.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var window: WindowSelectGenomeObject = BV.WM.loaded_windows[WindowSelectGenomeObject.WINDOW_NAME] as WindowSelectGenomeObject
	if window == null:
		return false
	return window.choose_scene_area(area)


func _quick_connect_click_prefers_cortical_volume() -> bool:
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return false
	var selection: SelectionSystem = BV.UI.selection_system
	return QuickConnectDestinationPickLib.click_prefers_cortical_volume(
		selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT),
		selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON),
	)


func _process_scene_pick_click(
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var current_space: PhysicsDirectSpaceState3D = _world_3D.direct_space_state
	# Plate pick volumes sit in front of areas. Quick Connect must still receive the area click.
	if _quick_connect_click_prefers_cortical_volume():
		var cortical_hit: Dictionary = _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
		if not cortical_hit.is_empty():
			var cortical_collider: Node = cortical_hit.get(&"collider") as Node
			if cortical_collider != null and cortical_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
				_handle_cortical_pick_click_event(
					bm_input_event,
					cortical_collider.get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer,
					cortical_hit["position"],
					currently_moused_over_volumes,
				)
				return
	var clicked_at: Vector2 = _pancake_cam.unproject_position(bm_input_event.get_ray_query().to)
	for pair in _io_plate_pairs: # the strip is small, so its name can be clicked too
		if is_instance_valid(pair) and pair.is_unused_io() and pair.get_region_title_screen_rect(_pancake_cam).has_point(clicked_at):
			_on_io_plate_clicked(pair, bm_input_event)
			return
	var title_region: UI_BrainMonitor_BrainRegion3D = _title_in_front_of(clicked_at, _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query()))
	if title_region != null:
		_activate_region_frame_click(title_region, bm_input_event)
		return
	var hit: Dictionary = current_space.intersect_ray(bm_input_event.get_ray_query())
	if hit.is_empty():
		if _UI_layer_for_BM:
			_UI_layer_for_BM.clear_plate_hover()
		return
	var hit_body: StaticBody3D = hit[&"collider"] as StaticBody3D
	if hit_body == null:
		return
	if hit_body.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
		var cortical_renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer = hit_body.get_parent()
		if cortical_renderer != null:
			_handle_cortical_pick_click_event(
				bm_input_event,
				cortical_renderer,
				hit["position"],
				currently_moused_over_volumes,
			)
	elif hit_body.get_parent() and hit_body.get_parent().get_script() and hit_body.get_parent().get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
		var picked_frame: UI_BrainMonitor_BrainRegion3D = hit_body.get_parent() as UI_BrainMonitor_BrainRegion3D
		if picked_frame != null and picked_frame.has_io_pair_spec():
			_on_io_plate_clicked(picked_frame, bm_input_event)
			return
		if picked_frame != null and picked_frame.is_external_io_anchor():
			return
		_activate_region_frame_click(picked_frame, bm_input_event)
	elif _is_region_plate_or_label_click_area(hit_body):
		if _UI_layer_for_BM and not bm_input_event.button_pressed:
			_UI_layer_for_BM.clear_plate_hover()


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

## Allows any external element to create a 3D preview in this BM that it can edit and free as needed
func create_preview(initial_FEAGI_position: Vector3i, initial_dimensions: Vector3i, show_voxels: bool, cortical_area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE = AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN, existing_cortical_area: AbstractCorticalArea = null, auto_frame_on_create: bool = true, auto_frame_on_interaction: bool = true, stays_as_drawn: bool = false) -> UI_BrainMonitor_InteractivePreview:
	var preview: UI_BrainMonitor_InteractivePreview = UI_BrainMonitor_InteractivePreview.new()
	_node_3D_root.add_child(preview)  # CRITICAL FIX: Add to 3D scene root, not brain monitor container
	preview.setup(initial_FEAGI_position, initial_dimensions, show_voxels, cortical_area_type, existing_cortical_area)
	_active_previews.append(preview)
	preview.tree_exiting.connect(_preview_closing)
	if not stays_as_drawn:
		compact_view.show_true_positions_during(preview, existing_cortical_area)
	# Defer indicator spawn to ensure preview children are initialized and transforms updated
	_spawn_indicator_for_node_center(preview)
	# Keep camera framing valid while preview is added or moved/resized by user
	# Use weak reference to self to avoid capturing freed objects
	var weak_self = weakref(self)
	if auto_frame_on_interaction:
		preview.user_moved_preview.connect(func(_pos: Vector3i):
			# Check if self still exists before scheduling callback
			if weak_self.get_ref():
				# Debounce: schedule after one frame
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_auto_frame_camera_to_objects()
				)
		)
		preview.user_resized_preview.connect(func(_dim: Vector3i):
			# Check if self still exists before scheduling callback
			if weak_self.get_ref():
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_auto_frame_camera_to_objects()
				)
		)
	# Immediately frame to include this new preview (deferred by one frame) - only if requested
	if auto_frame_on_create:
		get_tree().create_timer(0.0).timeout.connect(func():
			if weak_self.get_ref():
				_auto_frame_camera_to_objects()
		)
	return preview


func _find_area_in_array_by_id(areas: Array[AbstractCorticalArea], cortical_id: Variant) -> AbstractCorticalArea:
	for a in areas:
		if String(a.cortical_ID) == String(cortical_id):
			return a
	return null


func _get_preview_static_body(preview: UI_BrainMonitor_InteractivePreview) -> StaticBody3D:
	if preview == null:
		return null
	var body := preview.find_child("CorticalArea_DDA_Body", true, false)
	return body as StaticBody3D


## Godot world position to FEAGI integer coordinates (matches [UI_BrainMonitor_BrainRegionPreview] Z flip).
func _feagi_vector3i_from_godot_world(p: Vector3) -> Vector3i:
	return Vector3i(int(round(p.x)), int(round(p.y)), int(round(-p.z)))

## Minimum distance from [param p] to the surface or interior of [param box].
func _distance_point_to_aabb(p: Vector3, box: AABB) -> float:
	var mn: Vector3 = box.position
	var mx: Vector3 = box.position + box.size
	var q := Vector3(clampf(p.x, mn.x, mx.x), clampf(p.y, mn.y, mx.y), clampf(p.z, mn.z, mx.z))
	return p.distance_to(q)


## Padded world AABBs for cortical areas and brain region frames (used for open-space placement scoring).
func _collect_individual_occupancy_aabbs_for_placement(pad: float) -> Array[AABB]:
	var out: Array[AABB] = []
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		var ca = viz.get("cortical_area")
		if ca == null:
			continue
		var dims = ca.get("dimensions_3D")
		var coords = ca.get("coordinates_3D")
		if dims == null or coords == null:
			continue
		var dimv: Vector3 = Vector3(dims)
		var coordv: Vector3 = Vector3(coords)
		var min_g: Vector3 = Vector3(coordv.x, coordv.y, -(coordv.z + dimv.z))
		var max_g: Vector3 = Vector3(coordv.x + dimv.x, coordv.y + dimv.y, -coordv.z)
		var a: AABB = AABB(min_g, max_g - min_g)
		out.append(a.grow(pad))
	for viz in _brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _compute_world_aabb(viz as Node)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				out.append(a.grow(pad))
	return out

## 2D UI that overlaps this brain monitor in root viewport space (floating windows, notifications, etc.).
func _collect_screen_occlusion_rects_for_brain_monitor() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if BV == null or BV.WM == null:
		return out
	out.append_array(BV.WM.get_open_floating_window_occlusion_rects_in_root_viewport())
	if BV.UI != null and BV.UI.has_method("get_split_view_occlusion_rects_in_root_viewport"):
		out.append_array(BV.UI.get_split_view_occlusion_rects_in_root_viewport())
	if BV.UI != null and BV.UI.has_method("get_split_view_behind_line_occlusion_rect_in_root_viewport"):
		var behind_line: Rect2 = BV.UI.get_split_view_behind_line_occlusion_rect_in_root_viewport()
		if behind_line.has_area():
			out.append(behind_line)
	if BV.NOTIF != null and BV.NOTIF.is_visible_in_tree():
		var nr: Rect2 = BV.WM.get_anchor_rect_for_placement(BV.NOTIF)
		if nr.has_area():
			out.append(nr)
	return out

func _screen_point_occluded_in_root_viewport(p: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if r.has_point(p):
			return true
	return false

## Suggests FEAGI 3D coordinates for a new circuit: a free place on the floor that is in view, close to what is there.
## Without one, for example when the camera looks along the floor, the place to the right of everything.
func suggest_feagi_position_for_new_circuit_visible_open_space() -> Vector3i:
	const GRID_N: int = 11
	const ROOM: float = 12.0 ## a small circuit fits in this
	const NEAR: float = 40.0 ## how far outside of what is there it may stand
	var there: AABB = _compute_scene_aabb()
	if there.size == Vector3.ZERO:
		return Vector3i.ZERO
	var taken: Array[AABB] = _collect_individual_occupancy_aabbs_for_placement(0.0)
	var level: float = floor_level(there)
	var around: AABB = there.grow(NEAR)
	var view: Vector2 = Vector2(($SubViewport as SubViewport).size)
	var covered: Array[Rect2] = _collect_screen_occlusion_rects_for_brain_monitor()
	var on_screen: Rect2 = BV.WM.get_anchor_rect_for_placement(self) if BV.WM != null else Rect2()
	var best: Vector3 = Vector3(there.end.x + ROOM, level, there.end.z)
	var best_off_center: float = INF
	for ix in GRID_N:
		for iy in GRID_N:
			var at := Vector2((ix + 0.5) / GRID_N, (iy + 0.5) / GRID_N)
			var pixel: Vector2 = at * view
			if on_screen.has_area() and _screen_point_occluded_in_root_viewport(pixel + on_screen.position, covered):
				continue
			var ray: Vector3 = _pancake_cam.project_ray_normal(pixel)
			if ray.y > -0.15: # it runs along the floor, a small step on the screen would be a long way there
				continue
			var from: Vector3 = _pancake_cam.project_ray_origin(pixel)
			var hit: Vector3 = from + ray * ((level - from.y) / ray.y)
			if from.y <= level or hit.x < around.position.x or hit.x > around.end.x or hit.z < around.position.z or hit.z > around.end.z:
				continue
			if is_free_spot(hit, taken, ROOM) and at.distance_to(Vector2(0.5, 0.5)) < best_off_center:
				best_off_center = at.distance_to(Vector2(0.5, 0.5))
				best = hit
	return _feagi_vector3i_from_godot_world(best)


## The height circuits stand on: 0, or the lowest point when everything is above or below that.
static func floor_level(there: AABB) -> float:
	return 0.0 if there.position.y <= 0.0 and there.end.y >= 0.0 else there.position.y


## Whether nothing stands within [param room] of [param spot], seen from above.
static func is_free_spot(spot: Vector3, taken: Array[AABB], room: float) -> bool:
	for box in taken:
		var flat := Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow(room)
		if flat.has_point(Vector2(spot.x, spot.z)):
			return false
	return true


## Allows external elements to create a brain region preview showing dual plates.
## [param auto_frame_on_create]: frame camera once after preview is added (e.g. edit/create region dialogs).
## [param auto_frame_on_interaction]: reframe while preview moves (keeps relocation in view during drag).
func create_brain_region_preview(
	brain_region: BrainRegion,
	initial_FEAGI_position: Vector3i,
	auto_frame_on_create: bool = true,
	auto_frame_on_interaction: bool = true,
	stays_as_drawn: bool = false
) -> UI_BrainMonitor_BrainRegionPreview:
	var preview: UI_BrainMonitor_BrainRegionPreview = UI_BrainMonitor_BrainRegionPreview.new()
	_node_3D_root.add_child(preview)  # Add to 3D scene root
	preview.setup(brain_region, initial_FEAGI_position)
	preview.tree_exiting.connect(_brain_region_preview_closing)
	if not stays_as_drawn:
		compact_view.show_true_positions_during(preview, null)
		circuit_boxes.show_true_positions_during(preview, _brain_region_visualizations_by_ID.get(brain_region.region_ID) if brain_region != null else null)
	print("Created brain region preview for: %s" % brain_region.friendly_name)
	# Defer indicator spawn to ensure preview children are initialized and transforms updated
	_spawn_indicator_for_node_center(preview)
	# Use weak reference to self to avoid capturing freed objects
	var weak_self = weakref(self)
	if auto_frame_on_create:
		get_tree().create_timer(0.0).timeout.connect(func():
			if weak_self.get_ref():
				_auto_frame_camera_to_objects()
		)
	if auto_frame_on_interaction:
		preview.user_moved_preview.connect(func(_pos: Vector3i):
			if weak_self.get_ref():
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_auto_frame_camera_to_objects()
				)
		)
	return preview

## The user is moving [param region]: it stays where it is dropped, also in a view that sets circuits out itself.
func hold_circuit(region: BrainRegion, to: Vector3i) -> void:
	var circuit: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID.get(region.region_ID, null)
	if circuit != null and is_instance_valid(circuit) and (circuit_boxes.arranged() if _monitor_is_root_scene() else compact_view.enabled):
		(circuit_boxes if _monitor_is_root_scene() else compact_view).held.hold(region.region_ID, region.coordinates_3D, to, circuit.display_offset())


## Closes all currently active previews
func clear_all_open_previews() -> void:
	var previews_duplicated: Array[UI_BrainMonitor_InteractivePreview] = _active_previews.duplicate()
	for active_preview in previews_duplicated:
		if active_preview:
			active_preview.queue_free()
	_active_previews = []

## Called when the preview is about to be free'd for any reason
func _preview_closing() -> void:
	var still_valid: Array[UI_BrainMonitor_InteractivePreview] = []
	for p in _active_previews:
		if p != null and is_instance_valid(p):
			still_valid.append(p)
	_active_previews = still_valid

## Called when a brain region preview is about to be freed
func _brain_region_preview_closing():
	pass  # Preview cleanup is handled automatically when the node is freed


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

## Returns true when QuickConnectNeuron expects voxel selection via main click.
func _should_disable_unit_group_auto_selection_for_click() -> bool:
	if BV == null or BV.WM == null:
		return false
	if WindowQuickConnectNeuron.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var quick_connect_neuron_window: Variant = BV.WM.loaded_windows[WindowQuickConnectNeuron.WINDOW_NAME]
	if quick_connect_neuron_window == null or not is_instance_valid(quick_connect_neuron_window):
		return false
	if quick_connect_neuron_window is WindowQuickConnectNeuron:
		return (quick_connect_neuron_window as WindowQuickConnectNeuron).expects_voxel_selection_on_primary_click()
	return false

## Returns true when QuickConnectNeuron expects selecting a whole cortical area with primary click.
func _is_quick_connect_neuron_waiting_for_entire_area_selection() -> bool:
	if BV == null or BV.WM == null:
		return false
	if WindowQuickConnectNeuron.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var quick_connect_neuron_window: Variant = BV.WM.loaded_windows[WindowQuickConnectNeuron.WINDOW_NAME]
	if quick_connect_neuron_window == null or not is_instance_valid(quick_connect_neuron_window):
		return false
	if quick_connect_neuron_window is WindowQuickConnectNeuron:
		return (quick_connect_neuron_window as WindowQuickConnectNeuron).expects_entire_area_selection_on_primary_click()
	return false


#endregion


#endregion


#region Invariant core cluster layout (power anchor + fixed row; binder plate)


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


## IPU and OPU volumes on the root scene. A drifted parent id must not hide them.
func _should_show_root_io_volume(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	if IOPlatesLib.is_hosted(_io_plates_parsed, String(area.cortical_ID)):
		return false
	var is_io := (
		area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
		or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
	)
	return ExternalRegionIOLib.should_draw_io_volume_on_monitor(_monitor_is_root_scene(), false, is_io)


## Draws every live IPU and OPU on the root scene. Returns true when a volume was missing.
func _add_root_io_volumes_from_cache() -> bool:
	if not _monitor_is_root_scene():
		return false
	if _node_3D_root == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	if FeagiCore.feagi_local_cache.cortical_areas == null:
		return false
	var added_any := false
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		var area := ca as AbstractCorticalArea
		if not _should_show_root_io_volume(area):
			continue
		if area.cortical_ID not in _cortical_visualizations_by_ID:
			added_any = true
		_add_cortical_area(area)
	return added_any


#endregion


#region Cache Responses

# NOTE: Cortical area movements, resizes, and renames are handled by the [UI_BrainMonitor_CorticalArea]s themselves!

func _add_cortical_area(area: AbstractCorticalArea, allow_external: bool = false, inside_circuit: bool = false) -> UI_BrainMonitor_CorticalArea:
	# print("🚨 _add_cortical_area() CALLED for area: %s in brain monitor instance %d (region: %s)" % [area.cortical_ID, get_instance_id(), _representing_region.friendly_name])  # Suppressed - causes output overflow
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
	if not isolated_target and not inside_circuit and _area_hidden_as_memory_in_this_monitor(area):
		return null
	# Rebuild iterates contained_cortical_areas / partial mappings that can still hold
	# an instance removed from available_cortical_areas. Cache is the source of truth.
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.cortical_areas != null:
		if not FeagiCore.feagi_local_cache.cortical_areas.has_live_instance(area):
			return null
	
	# Show call stack to find who's calling this - SUPPRESSED DUE TO OUTPUT OVERFLOW
	# print("🚨 CALL STACK for _add_cortical_area:")
	# Reuse visualization only if it is still bound to this exact cache instance. After FEAGI reconnect /
	# cache refresh, AbstractCorticalArea objects are recreated with the same ID; returning the old viz
	# skips setup() and BV neuron-activity registration.
	if area.cortical_ID in _cortical_visualizations_by_ID:
		var existing_viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
		if existing_viz != null:
			var bound: AbstractCorticalArea = existing_viz.cortical_area
			if bound != null and bound == area:
				var visiting: bool = _external_io_plates != null and is_instance_valid(_external_io_plates) and _external_io_plates.is_ancestor_of(existing_viz)
				if not visiting or not _is_area_direct_child_of_representing_region(area):
					return existing_viz
				release_external_io_visualization(existing_viz) # it moved in: the plates of other circuits' areas would take their drawing along
			# Drop stale visualization for this cortical ID, then create a fresh one below.
			var old_area: AbstractCorticalArea = existing_viz.cortical_area
			if old_area != null:
				var rm := Callable(self, "_remove_cortical_area").bind(old_area)
				if old_area.about_to_be_deleted.is_connected(rm):
					old_area.about_to_be_deleted.disconnect(rm)
			_previously_moused_over_volumes.erase(existing_viz)
			_previously_moused_over_cortical_area_neurons.erase(existing_viz)
			existing_viz.queue_free()
		release_output_twin_visualization(area.cortical_ID)
		_cortical_visualizations_by_ID.erase(area.cortical_ID)
	
	# Check if this area should be created.
	# Direct parent is the source of truth. A child circuit's areas stay in that circuit.
	var is_direct_member = _is_area_direct_child_of_representing_region(area)
	# Product rule: MEMORY areas stay out of the *root* brain monitor (they belong in Autogen / dedicated views).
	var memory_excluded_at_root = _area_hidden_as_memory_in_this_monitor(area)
	var is_subtree_ok = is_direct_member and not memory_excluded_at_root
	var is_io_of_child_region = _is_area_input_output_of_child_region(area)
	var is_io_of_this_region = _is_area_input_output_of_region(area)
	# Reserved system core areas (power, death, fatigue, ...) when parented under FEAGI root or monitor shows root plate.
	var is_special_invariant_core: bool = _should_show_feagi_invariant_core_in_this_monitor(area)
	var is_root_io_volume: bool = _should_show_root_io_volume(area)

	# Create if: direct member of this circuit, an I/O bridge, a root IPU/OPU, or an invariant core on the root monitor.
	if not isolated_target and not allow_external and not is_subtree_ok and not is_io_of_child_region and not is_io_of_this_region and not is_special_invariant_core and not is_root_io_volume:
		return null

	var rendering_area: UI_BrainMonitor_CorticalArea = UI_BrainMonitor_CorticalArea.new()
	_node_3D_root.add_child(rendering_area)
	# print("  🎯 ADDED: Cortical area %s added as child to 3D root instance %d" % [area.cortical_ID, _node_3D_root.get_instance_id()])  # Suppressed - too verbose
	rendering_area.setup(area)
	_cortical_visualizations_by_ID[area.cortical_ID] = rendering_area
	area_names._mark_name_geometry_membership_changed()
	_schedule_classifier_strip_sweep()
	var classifier_cb := Callable(self, "_on_area_classifier_hide_inputs_changed")
	if not area.classifier_hide_inputs_changed.is_connected(classifier_cb):
		area.classifier_hide_inputs_changed.connect(classifier_cb)
	var rename_cb := Callable(self, "_on_area_renamed_for_classifier_hide").bind(area)
	if not area.friendly_name_updated.is_connected(rename_cb):
		area.friendly_name_updated.connect(rename_cb)
	
	# print("  📍 Area coordinates: %s" % area.coordinates_3D)  # Suppressed - too frequent
	# print("  🎯 Total areas in this brain monitor: %d" % _cortical_visualizations_by_ID.size())  # Suppressed - too frequent
	
	var remove_callable := Callable(self, "_remove_cortical_area").bind(area)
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
		var parent_cb := Callable(core_plates, "_on_modulator_parent_region_updated")
		if not area.parent_region_updated.is_connected(parent_cb):
			area.parent_region_updated.connect(parent_cb)
	if AbstractCorticalArea.is_power_area(area.cortical_ID) or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		var power_cb := Callable(core_plates, "_on_power_core_area_coordinates_changed")
		if not area.coordinates_3D_updated.is_connected(power_cb):
			area.coordinates_3D_updated.connect(power_cb)
	core_plates._schedule_core_cluster_layout_refresh()
	if not inside_circuit:
		compact_view.request()
		keep_in_frame()
		if is_root_io_volume and bool(_io_plates_parsed.get("valid", false)): # new, and on no plate yet
			_request_io_plates_refresh.call_deferred()
	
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
	return _connection_inspector_latched or viz in _previously_moused_over_volumes or viz.cortical_area.UI_is_highlighted \
		or _mapping_pinned_cortical_id == viz.cortical_area.cortical_ID or viz.cortical_area == transforms._manipulation_area \
		or not viz.get_neuron_selection_states().is_empty()


## The space of the brain's own inputs, outputs, core areas and loose areas. [param packed]: as if the compact view were on.
func root_io_world_aabb(packed: bool = false, with_unused: bool = true) -> AABB:
	var bounds := AABB()
	for pair in _io_plate_pairs:
		if pair != null and is_instance_valid(pair) and not pair.is_circuit_io() and (with_unused or not pair.is_unused_io()):
			var box: AABB = pair.circuit_box()
			box.position += pair.global_position
			bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	for viz in _all_cortical_visualizations():
		if viz.get_parent() == _node_3D_root and not circuit_boxes.is_swapped_in(viz):
			var area_box: AABB = viz.get_volume_world_aabb()
			if packed:
				area_box.position += compact_view.to_packed(viz.cortical_area.cortical_ID)
			if bounds.size == Vector3.ZERO:
				bounds = area_box
			elif viz.cortical_area.cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM, AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY]:
				bounds = bounds.merge(area_box)
			else: # height and floor come from the plates
				bounds = bounds.merge(AABB(Vector3(area_box.position.x, bounds.position.y, area_box.position.z), Vector3(area_box.size.x, 1.0, area_box.size.z)))
	return bounds


## The spaces that make up the scene: the brain's own inputs and outputs, then each circuit.
func _scene_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var own: AABB = root_io_world_aabb()
	for pair in _io_plate_pairs: # what stands on the plates can be much taller than they are
		if pair != null and is_instance_valid(pair) and not pair.is_circuit_io():
			for area: AbstractCorticalArea in pair.all_io_pair_areas():
				var viz: Variant = pair.io_pair_volume(area.cortical_ID)
				if is_instance_valid(viz) and viz.is_inside_tree():
					own = viz.get_volume_world_aabb() if own.size == Vector3.ZERO else own.merge(viz.get_volume_world_aabb())
	if own.size != Vector3.ZERO:
		boxes.append(own)
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz):
			var box: AABB = region_viz.circuit_box()
			box.position += region_viz.global_position
			boxes.append(box)
	return boxes


## The plates under the core areas and modulators. They are wider than what stands on them.
func _core_plate_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for plate: Variant in [core_plates._core_cluster_plate, core_plates._modulator_plate]:
		if is_instance_valid(plate) and plate.visible and plate.is_inside_tree():
			var plate_size: Vector3 = (plate.mesh as BoxMesh).size
			boxes.append(AABB(plate.global_position - plate_size * 0.5, plate_size))
	return boxes


## How far the top bar reaches into this view, with a small gap.
func _covered_by_top_bar() -> float:
	var bar: Control = BV.UI.top_bar
	if bar == null or not bar.is_visible_in_tree():
		return 0.0
	return clampf(bar.get_global_rect().end.y - global_position.y + VIEW_TOP_GAP_PX, 0.0, size.y * 0.4)


## Is this one circuit opened by itself?
func _is_circuit_view() -> bool:
	return _representing_region != null and _isolated_cortical_area == null and not _monitor_is_root_scene()


## Camera placement for a circuit's own view: straight on unless told otherwise, as close as everything in it allows.
func _fit_own_view(basis: Basis = Basis.IDENTITY) -> Transform3D:
	var boxes := _boxes_in_view()
	if boxes.is_empty():
		return _pancake_cam.global_transform
	var whole: AABB = boxes.reduce(func(all: AABB, box: AABB) -> AABB: return all.merge(box))
	var side: float = whole.get_longest_axis_size()
	if side < SMALLEST_VIEW: # a first area of one neuron would fill the whole view
		boxes.append(whole.grow((SMALLEST_VIEW - side) * 0.5))
	return _fit_view(boxes, basis, OWN_VIEW_BOTTOM_MARGIN_PX * BV.UI.loaded_theme_scale.y)


## Brings everything selected into frame, seen from where the camera looks now. Returns false when nothing selected is drawn here.
func frame_selected() -> bool:
	var boxes := _selected_boxes()
	if boxes.is_empty() or _pancake_cam == null:
		return false
	_pancake_cam.global_transform = _fit_view(boxes, _pancake_cam.global_basis.orthonormalized(), OWN_VIEW_BOTTOM_MARGIN_PX * BV.UI.loaded_theme_scale.y)
	return true


## Boxes around what is selected in this view.
func _selected_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for selected in BV.UI.selection_system.get_highlighted():
		var box := AABB()
		if selected is BrainRegion:
			var region_viz: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID.get((selected as BrainRegion).region_ID, null)
			if region_viz != null and is_instance_valid(region_viz):
				box = region_viz.circuit_box()
				box.position += region_viz.global_position
		elif selected is AbstractCorticalArea:
			var id: StringName = (selected as AbstractCorticalArea).cortical_ID
			var viz := get_cortical_area_visualization(String(id))
			var inside: UI_BrainMonitor_CircuitInside = circuit_boxes.inside_of(id) if viz == null else null
			if viz != null:
				box = viz.get_volume_world_aabb()
			elif inside != null:
				box = AABB(inside.world_center_of(id) - inside.world_size_of(id) * 0.5, inside.world_size_of(id))
		if box.size != Vector3.ZERO:
			boxes.append(box)
	return boxes


## Boxes around everything in this view.
func _boxes_in_view() -> Array[AABB]:
	var boxes: Array[AABB] = []
	if circuit_boxes.arranged():
		boxes = _scene_boxes()
	for viz in _all_cortical_visualizations():
		if viz != null and is_instance_valid(viz):
			var box: AABB = viz.drawn_world_aabb()
			if box.size != Vector3.ZERO:
				boxes.append(box)
	for more in [fixed_world_aabb(), _compute_brain_region_frames_aabb(), _compute_previews_aabb()]:
		if more.size != Vector3.ZERO:
			boxes.append(more)
	return boxes


## Camera placement for the whole brain. Names keep their size on screen and make way for each other downwards, so how much
## room they need below the brain is only known from where they end up.
func _fit_brain_with_names() -> Transform3D:
	var boxes := _scene_boxes() if not _io_plate_pairs.is_empty() else _boxes_in_view() # no plates: inputs and outputs stand by themselves
	boxes.append_array(_core_plate_boxes())
	var previews := _compute_previews_aabb()
	if previews.size != Vector3.ZERO:
		boxes.append(previews)
	var basis := Basis.from_euler(BOXED_VIEW_ANGLES)
	var before: Transform3D = _pancake_cam.global_transform
	var height: float = _pancake_cam.get_viewport().get_visible_rect().size.y
	var margin: float = VIEW_BOTTOM_MARGIN_PX * BV.UI.loaded_theme_scale.y
	var view := _fit_view(boxes, basis, margin)
	for _attempt in 5:
		_pancake_cam.global_transform = view
		area_names._apply_region_title_pixel_size(area_names._title_pixel_size_matching_top_bar(_pancake_cam.get_viewport()) * SceneLabel3DLib.REGION_TITLE_SCALE, 0.0) # exact, so the same brain always gets the same view
		area_names._separate_region_titles()
		var lowest: float = 0.0
		for plate in area_names._titled_plates():
			if plate != null and is_instance_valid(plate):
				lowest = maxf(lowest, plate.get_region_title_screen_rect(_pancake_cam).end.y)
		if lowest <= height or margin >= height * 0.4:
			break
		margin = minf(margin + lowest - height + 2.0, height * 0.4)
		view = _fit_view(boxes, basis, margin)
	_pancake_cam.global_transform = before
	return view


## Camera placement that just fits all [param boxes] when looking along [param basis].
func _fit_view(boxes: Array[AABB], basis: Basis, bottom_margin_px: float) -> Transform3D:
	var corners := PackedVector3Array()
	for box in boxes:
		for corner in 8:
			corners.append(box.get_endpoint(corner) * basis) # into the camera's axes
	var size: Vector2 = _pancake_cam.get_viewport().get_visible_rect().size
	var tan_v: float = tan(deg_to_rad(_pancake_cam.fov) * 0.5) * VIEW_FILL
	var tan_h: float = tan_v * size.x / maxf(size.y, 1.0)
	var tan_low: float = tan_v - 2.0 * tan(deg_to_rad(_pancake_cam.fov) * 0.5) * bottom_margin_px / maxf(size.y, 1.0)
	var tan_top: float = minf(tan_v, tan(deg_to_rad(_pancake_cam.fov) * 0.5) * (1.0 - 2.0 * _covered_by_top_bar() / maxf(size.y, 1.0)))
	# Each corner bounds the camera's place on both sides, per axis. The two bounds meet at the closest place that fits.
	var left: float = -INF
	var right: float = -INF
	var low: float = -INF
	var high: float = -INF
	for c in corners:
		left = maxf(left, c.z - c.x / tan_h)
		right = maxf(right, c.z + c.x / tan_h)
		low = maxf(low, c.z - c.y / tan_low)
		high = maxf(high, c.z + c.y / tan_top)
	var both: float = (low * tan_low + high * tan_top) / (tan_low + tan_top)
	var away: float = maxf((left + right) * 0.5, both)
	# With depth to spare, the slack is shared between top and bottom.
	var y: float = ((high - away) * tan_top - (low - away) * tan_low) * 0.5
	var place := Vector3((right - left) * 0.5 * tan_h, y, away)
	return Transform3D(basis, basis * place)


var _clip_boxes: Array[AABB] = []
var _clip_boxes_until: int = 0


## Depth is stored with limited precision. Clipping just in front of the nearest thing keeps far surfaces from flickering
## through each other, and clipping behind the farthest keeps a large brain whole.
func _fit_clip_planes() -> void:
	var nearest: float = INF
	var farthest: float = 0.0
	var eye: Vector3 = _pancake_cam.global_position
	if _clip_boxes.is_empty() or Time.get_ticks_msec() > _clip_boxes_until:
		_clip_boxes_until = Time.get_ticks_msec() + 500
		_clip_boxes = _scene_boxes()
		if not _monitor_is_root_scene():
			_clip_boxes.append(get_content_world_aabb())
	for box in _clip_boxes:
		nearest = minf(nearest, _distance_point_to_aabb(eye, box))
		farthest = maxf(farthest, eye.distance_to(box.get_center()) + box.size.length() * 0.5)
	nearest *= 0.2
	if _scene_floor != null and _scene_floor.visible: # the floor in front of the camera is not cut off either
		nearest = minf(nearest, absf(eye.y - _scene_floor.global_position.y) * 0.6)
	_pancake_cam.near = clampf(nearest, 0.05, 50.0) if nearest != INF else 0.05
	_pancake_cam.far = maxf(4000.0, farthest * 3.0)


func on_circuits_arranged() -> void:
	place_circuit_io()
	_queue_io_homes() # an area may have moved to another circuit
	drop_moved_out()
	_refit_opening_view()
	if Time.get_ticks_msec() < _settles_until: # not after a drag: the view would jump under the user's hand
		keep_in_frame(false)
	area_names._mark_name_geometry_membership_changed()
	refresh_connection_lines()


var _moved_out: Dictionary = {}

## An area left a circuit that is drawn here. Its circuit gave the drawing back, which now stands free at its genome position.
func on_area_left_circuit(area: AbstractCorticalArea) -> void:
	_moved_out[area] = true
	circuit_boxes.request_arrange()


func drop_moved_out() -> void:
	if UI_BrainMonitor_BrainRegion3D.are_refreshes_held():
		return # its circuits have not been redrawn yet
	for area: AbstractCorticalArea in _moved_out.keys():
		var viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
		if viz != null and viz.get_parent() != _node_3D_root:
			continue # the circuit has not given it back yet, or another one has it
		_moved_out.erase(area)
		if viz == null or _isolated_cortical_area != null:
			continue
		if not (_is_area_direct_child_of_representing_region(area) or _is_area_input_output_of_child_region(area) or _is_area_input_output_of_region(area) or _should_show_feagi_invariant_core_in_this_monitor(area) or _should_show_root_io_volume(area)):
			release_external_io_visualization(viz)


## What areas at their genome position are kept near: plates, and the rows of core areas and modulators.
func fixed_world_aabb() -> AABB:
	var bounds := AABB()
	var unused_follows: bool = _monitor_is_root_scene() and unused_io_stands_beside_circuits() # which stand behind what is placed around these
	for plates in _io_plate_pairs + [_external_io_plates]:
		if plates != null and is_instance_valid(plates) and plates.visible and not (unused_follows and plates.is_unused_io()):
			var box: AABB = plates.circuit_box()
			box.position += plates.global_position
			if box.size != Vector3.ZERO:
				bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	var free := compact_view.free_areas()
	for viz in _all_cortical_visualizations():
		if viz != null and is_instance_valid(viz) and viz.get_parent() == _node_3D_root and viz not in free and not circuit_boxes.is_swapped_in(viz):
			var area_box: AABB = viz.get_volume_world_aabb()
			bounds = area_box if bounds.size == Vector3.ZERO else bounds.merge(area_box)
	return bounds


## Where the genome has a circuit that is drawn here, in FEAGI coordinates. No size when it is not drawn.
func genome_box_of_circuit(region: BrainRegion) -> AABB:
	var circuit: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID.get(region.region_ID)
	if circuit == null or not is_instance_valid(circuit):
		return AABB()
	var box: AABB = circuit.get_circuit_base_world_aabb()
	var offset: Vector3i = circuit.display_offset()
	return AABB(Vector3(box.position.x - offset.x, box.position.y - offset.y, -box.end.z - offset.z), box.size)


## The plates with the areas outside this circuit, in FEAGI coordinates. No size when there are none.
func genome_box_of_plates() -> AABB:
	var box := fixed_world_aabb()
	return AABB(Vector3(box.position.x, box.position.y, -box.end.z), box.size)


const SHEET_VIEW_ANGLES: Array[Vector3] = [Vector3(-0.2, -1.0, 0.0), Vector3(-0.9, 0.0, 0.0), Vector3.ZERO] ## Level on X, Y, Z


## Brings a whole circuit back into its own view, once everything stands where it belongs. [param axis]: X, Y or Z, the one
## it is level on. The camera looks at the sheet from its face, not its edge.
func show_whole_circuit(axis: int) -> void:
	if not _is_circuit_view() or _pancake_cam == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_inside_tree() and not _startup_intro_animating:
		_pancake_cam.global_transform = _fit_own_view(Basis.from_euler(SHEET_VIEW_ANGLES[axis]))


func on_view_compacted() -> void:
	if _monitor_is_root_scene():
		circuit_boxes.request_arrange() # circuits stand behind the loose areas
	else:
		_refit_opening_view()
		_look_for_lost_view.call_deferred()
	area_names._mark_name_geometry_membership_changed()
	refresh_connection_lines()


## The first connection to something outside brings a plate, and the circuit's areas move next to it: [param moved_by] in the
## world. The view goes along, and shows everything again if the user has not moved the camera.
func on_plates_changed(moved_by: Vector3) -> void:
	if _pancake_cam == null or _startup_intro_animating:
		return
	if _pancake_cam.global_transform.is_equal_approx(_framed_as):
		keep_in_frame()
	else:
		_pancake_cam.global_position += moved_by


## Areas moved out of sight, for example because Compact was switched while the camera was elsewhere: show them again.
func _look_for_lost_view() -> void:
	if _pancake_cam == null or not is_inside_tree() or _refit_queued: # everything comes into frame anyway
		return
	var boxes := _boxes_in_view()
	if not boxes.is_empty() and not boxes.any(func(box: AABB) -> bool: return is_in_view(box.get_center())):
		_pancake_cam.global_transform = _fit_own_view()


## Redraws connection lines on the next frame, from where areas are by then.
func refresh_connection_lines() -> void:
	if _mapping_renderer != null:
		_mapping_renderer.request_refresh()


func is_in_view(point: Vector3) -> bool:
	return _pancake_cam != null and _pancake_cam.is_position_in_frustum(point)


func shift_camera(by: Vector3) -> void:
	if _pancake_cam != null:
		_pancake_cam.global_position += by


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


## The copy that lines leave from: the Outputs-plate twin when there is one, else the primary copy.
func get_output_cortical_area_visualization(cortical_id: String) -> UI_BrainMonitor_CorticalArea:
	var twin: UI_BrainMonitor_CorticalArea = get_output_twin_visualization(cortical_id)
	if twin != null:
		return twin
	return get_cortical_area_visualization(cortical_id)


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
	_previously_moused_over_volumes.erase(twin)
	_previously_moused_over_cortical_area_neurons.erase(twin)
	area_names._mark_name_geometry_membership_changed()
	var parent_node: Node = twin.get_parent()
	if parent_node != null:
		parent_node.remove_child(twin)
	twin.queue_free()


## The one renderer that draws this scene's area-to-area mapping lines.
func mapping_curve_renderer() -> Node3D:
	return _mapping_renderer


## Collects every directed mapping in this scene once, keyed "source>destination", for the mapping curve renderer.
## Lines leave the source's Outputs-plate copy and land on the destination's Inputs-plate copy. The destination is
## remapped onto its classifier stamp. The source is not remapped (the efferent rule), so a mapping draws the same
## from either end. Hidden classifier internals, the classifier stamp aliases and the twin aliases are kept.
## The back walls of circuits. In the compact view lines keep their low, short way.
func _walls_for_lines() -> Array[AABB]:
	var walls: Array[AABB] = []
	if not compact_view.enabled and circuit_boxes.showing():
		for region_viz in circuit_boxes._region_vizs():
			var wall: AABB = region_viz.back_wall()
			if wall.size != Vector3.ZERO:
				walls.append(wall)
	return walls


func _collect_mapping_entries() -> Array:
	var entries: Array = []
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return entries
	var cache = FeagiCore.feagi_local_cache
	var classifiers: Dictionary = cache.classifiers
	var seen: Dictionary = {}
	var center_cache: Dictionary = {}
	var out_cache: Dictionary = {}
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz) or viz.is_output_twin or viz.cortical_area == null:
			continue
		var area: AbstractCorticalArea = viz.cortical_area
		var area_id: StringName = area.cortical_ID
		var center: Vector3 = _mapping_center_of(area_id, center_cache)
		if center == Vector3.ZERO:
			continue
		var out_anchor: Vector3 = viz._output_anchor_position()
		out_cache[area_id] = out_anchor
		for destination in area.efferent_mappings.keys():
			var dest_area: AbstractCorticalArea = destination
			if GenomeClassifierLib.is_internal_only_classifier_mapping(area, dest_area, classifiers):
				continue
			var visual_dest: AbstractCorticalArea = viz._visual_area_for_connection(dest_area)
			var dest_position: Vector3 = _mapping_center_of(visual_dest.cortical_ID, center_cache)
			if dest_position == Vector3.ZERO:
				continue
			var key: String = "%s>%s" % [area_id, dest_area.cortical_ID]
			if seen.has(key):
				continue
			seen[key] = true
			entries.append(MappingCurveRendererLib.entry_from_set(
				key, area_id, dest_area.cortical_ID, visual_dest.cortical_ID, out_anchor, dest_position,
				area.efferent_mappings[dest_area]
			))
		for recursive_area in area.recursive_mappings.keys():
			var loop_key: String = "%s>%s" % [area_id, recursive_area.cortical_ID]
			if seen.has(loop_key):
				continue
			seen[loop_key] = true
			entries.append(MappingCurveRendererLib.entry_from_set(
				loop_key, area_id, recursive_area.cortical_ID, recursive_area.cortical_ID, center, center,
				area.recursive_mappings[recursive_area], true
			))
	_collect_inside_entries(entries, seen, center_cache)
	var areas: Dictionary = cache.cortical_areas.available_cortical_areas
	for classifier_raw in classifiers.values():
		var classifier: GenomeClassifier = classifier_raw
		if classifier == null:
			continue
		_collect_classifier_alias_entries(classifier, areas, entries, seen, center_cache)
	var half_cache: Dictionary = {}
	for entry: Dictionary in entries:
		entry["half"] = _mapping_half_size_of(entry["dst_vis_id"], half_cache)
	return entries


## Half size of an area as it is drawn, so that a line can stop at its surface.
func _mapping_half_size_of(area_id: StringName, half_cache: Dictionary) -> Vector3:
	if not half_cache.has(area_id):
		var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(area_id))
		var inside: UI_BrainMonitor_CircuitInside = circuit_boxes.inside_of(area_id) if viz == null else null
		half_cache[area_id] = viz.drawn_half_size() if viz != null else inside.world_size_of(area_id) * 0.5 if inside != null else Vector3.ZERO
	return half_cache[area_id]


## Lines that leave an area drawn inside a circuit.
func _collect_inside_entries(entries: Array, seen: Dictionary, center_cache: Dictionary) -> void:
	for inside in circuit_boxes.insides():
		for area in inside.areas():
			var start: Vector3 = _mapping_center_of(area.cortical_ID, center_cache)
			for destination: AbstractCorticalArea in area.efferent_mappings.keys():
				var key: String = "%s>%s" % [area.cortical_ID, destination.cortical_ID]
				if seen.has(key) or GenomeClassifierLib.is_internal_only_classifier_mapping(area, destination, FeagiCore.feagi_local_cache.classifiers):
					continue
				var shown_at: AbstractCorticalArea = _visual_area_for_alias(destination)
				var end: Vector3 = _mapping_center_of(shown_at.cortical_ID, center_cache)
				if end == Vector3.ZERO:
					continue
				seen[key] = true
				entries.append(MappingCurveRendererLib.entry_from_set(
					key, area.cortical_ID, destination.cortical_ID, shown_at.cortical_ID, start, end, area.efferent_mappings[destination]))


## Stamp has no NPU afferents, so sample and class inputs are drawn onto the stamp. Stamp to output twins are drawn too.
func _collect_classifier_alias_entries(classifier: GenomeClassifier, areas: Dictionary, entries: Array, seen: Dictionary, center_cache: Dictionary) -> void:
	var sample_area: AbstractCorticalArea = areas.get(classifier.sample_memory_id, null)
	if sample_area != null and sample_area.is_classifier_sample_memory():
		var stamp_position: Vector3 = _mapping_center_of(sample_area.cortical_ID, center_cache)
		if stamp_position != Vector3.ZERO:
			var dest_ids: Array[StringName] = [classifier.sample_memory_id, classifier.class_memory_id]
			for source_id in classifier.inbound_visual_source_ids():
				var source_area: AbstractCorticalArea = areas.get(source_id, null)
				if source_area == null:
					continue
				var visual_source: AbstractCorticalArea = _visual_area_for_alias(source_area)
				var source_position: Vector3 = _mapping_center_of(visual_source.cortical_ID, center_cache)
				if source_position == Vector3.ZERO:
					continue
				var mapping_set: InterCorticalMappingSet = null
				var matched_dest_id: StringName = classifier.sample_memory_id
				for dest_id in dest_ids:
					var dest_area: AbstractCorticalArea = areas.get(dest_id, null)
					if dest_area != null and source_area.efferent_mappings.has(dest_area):
						mapping_set = source_area.efferent_mappings[dest_area]
						matched_dest_id = dest_id
						break
				var key: String = "%s>%s" % [source_id, matched_dest_id]
				if seen.has(key):
					continue
				seen[key] = true
				entries.append(MappingCurveRendererLib.entry_from_set(
					key, source_id, matched_dest_id, sample_area.cortical_ID, source_position, stamp_position, mapping_set
				))
	var stamp: AbstractCorticalArea = classifier.get_stamp_area()
	if stamp == null:
		return
	var stamp_center: Vector3 = _mapping_center_of(stamp.cortical_ID, center_cache)
	if stamp_center == Vector3.ZERO:
		return
	for twin in classifier.get_visible_output_areas():
		if twin == null:
			continue
		var twin_center: Vector3 = _mapping_center_of(twin.cortical_ID, center_cache)
		if twin_center == Vector3.ZERO:
			continue
		var twin_key: String = "%s>%s" % [stamp.cortical_ID, twin.cortical_ID]
		if seen.has(twin_key):
			continue
		seen[twin_key] = true
		entries.append(MappingCurveRendererLib.entry_from_set(
			twin_key, stamp.cortical_ID, twin.cortical_ID, twin.cortical_ID, stamp_center, twin_center, null
		))


## Hidden classifier internals draw on the stamp.
func _visual_area_for_alias(area: AbstractCorticalArea) -> AbstractCorticalArea:
	var resolved: GenomeObject = GenomeClassifierLib.resolve_visual_connectable(area, FeagiCore.feagi_local_cache.classifiers)
	if resolved is AbstractCorticalArea:
		return resolved as AbstractCorticalArea
	if resolved is GenomeClassifier:
		var stamp: AbstractCorticalArea = (resolved as GenomeClassifier).get_stamp_area()
		if stamp != null:
			return stamp
	return area


## World center of an area's Inputs-plate (primary) volume, read once per collection pass.
func _mapping_center_of(area_id: StringName, center_cache: Dictionary) -> Vector3:
	if center_cache.has(area_id):
		return center_cache[area_id]
	var found: Vector3 = Vector3.ZERO
	var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(area_id))
	if viz != null:
		found = viz._get_cortical_area_center_position()
	else:
		var inside: UI_BrainMonitor_CircuitInside = circuit_boxes.inside_of(area_id)
		if inside != null:
			found = inside.world_center_of(area_id)
	center_cache[area_id] = found
	return found


## Drops a pair of mapping count buttons that two copies of one area both reported.
func _dedupe_mapping_count_specs(specs: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary = {}
	var unique: Array[Dictionary] = []
	for spec in specs:
		var source: AbstractCorticalArea = spec.get("source") as AbstractCorticalArea
		var destination: AbstractCorticalArea = spec.get("destination") as AbstractCorticalArea
		if source == null or destination == null:
			unique.append(spec)
			continue
		var key: String = "%s>%s" % [source.cortical_ID, destination.cortical_ID]
		if seen.has(key):
			continue
		seen[key] = true
		unique.append(spec)
	return unique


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


## TypedArray.erase / Dictionary.erase validate object arguments; a freed UI_BrainMonitor_CorticalArea
## reference must not be passed. Drops invalid keys/elements from hover-tracking structures.
func _prune_invalid_cortical_refs_from_mouse_tracking() -> void:
	# Avoid Array.filter here: TypedArray + lambda can fail with "Cannot convert argument 1 from Object to Object"
	# when entries are freed during cache refresh (Godot 4.5).
	var pruned_volumes: Array[UI_BrainMonitor_CorticalArea] = []
	for v in _previously_moused_over_volumes:
		if v != null and is_instance_valid(v):
			pruned_volumes.append(v)
	_previously_moused_over_volumes = pruned_volumes
	var rebuilt: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {}
	for k in _previously_moused_over_cortical_area_neurons.keys():
		if is_instance_valid(k):
			rebuilt[k] = _previously_moused_over_cortical_area_neurons[k]
	_previously_moused_over_cortical_area_neurons = rebuilt


func _remove_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null or area.cortical_ID not in _cortical_visualizations_by_ID:
		if area != null:
			push_warning("Unable to remove from BM nonexistant cortical area of ID %s!" % area.cortical_ID)
		return
	var rendering_area: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(area.cortical_ID)
	if rendering_area != null:
		_previously_moused_over_volumes.erase(rendering_area)
		_previously_moused_over_cortical_area_neurons.erase(rendering_area)
		rendering_area.queue_free()
	else:
		_prune_invalid_cortical_refs_from_mouse_tracking()
	release_output_twin_visualization(area.cortical_ID)
	_cortical_visualizations_by_ID.erase(area.cortical_ID)
	area_names._mark_name_geometry_membership_changed()
	core_plates._schedule_core_cluster_layout_refresh()

func _ensure_external_io_plates() -> void:
	if _representing_region == null or _node_3D_root == null or _representing_region.is_display_only or not ExternalRegionIOLib.should_build_external_io_plates(_monitor_is_root_scene()):
		_clear_external_io_plates()
		if _node_3D_root != null and _monitor_is_root_scene():
			_add_root_io_volumes_from_cache()
			_request_io_plates_refresh()
		return
	if _external_io_plates != null and is_instance_valid(_external_io_plates):
		var bound: BrainRegion = _external_io_plates.representing_region
		if bound != null and bound.region_ID == _representing_region.region_ID and bound == _representing_region:
			_external_io_plates.force_refresh()
			return
		_clear_external_io_plates()
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	_external_io_plates = region_script.new()
	_node_3D_root.add_child(_external_io_plates)
	_external_io_plates.circuit_box_changed.connect(compact_view.request)
	_external_io_plates.setup_external_io(_representing_region)


## Asks FEAGI for the per-agent IO plate layout. An error or 404 means the feature is absent:
## all inputs and outputs then stand on the "Unused" plates, so that none lie about in the root view.
func _request_io_plates_refresh() -> void:
	if not _monitor_is_root_scene():
		return
	if FeagiCore == null or FeagiCore.requests == null or not FeagiCore.can_interact_with_feagi():
		return
	if _io_plates_request_in_flight:
		_io_plates_request_again = true
		return
	_io_plates_request_in_flight = true
	var output: FeagiRequestOutput = await FeagiCore.requests.get_io_plates()
	_io_plates_request_in_flight = false
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var body: Variant = null
	if output != null and output.success:
		var text: String = output.decode_response_as_string().replace("\u0000", "").strip_edges()
		if not text.is_empty():
			var json := JSON.new()
			if json.parse(text) == OK:
				body = json.data
	if body == null and _io_plate_pairs.any(func(pair: Variant) -> bool: return is_instance_valid(pair) and pair.is_agent_io()):
		pass # one failed answer: the agents' plates stay
	else:
		if not bool(IOPlatesLib.parse_response(body)["valid"]): # an older FEAGI does not know about agents' plates
			body = IOPlatesLib.all_unused([])
		var first: bool = _io_plates_body.is_empty()
		_io_plates_body = body
		if first:
			_read_modulator_drivers()
		_apply_io_homes()
	if _io_plates_request_again:
		_io_plates_request_again = false
		_request_io_plates_refresh()


## The shape of a unit, such as segmented vision, comes with the templates. After a load they arrive when the areas are already drawn.
func _on_templates_updated() -> void:
	if FeagiCore.feagi_local_cache.IPU_templates.is_empty() or not is_inside_tree():
		return
	if not _io_plate_pairs.is_empty():
		_clear_io_plate_pairs()
		_io_plates_signature = ""
		_queue_io_homes()
	for region_viz: Variant in _brain_region_visualizations_by_ID.values() + [_external_io_plates]:
		if is_instance_valid(region_viz):
			region_viz.force_refresh()


## Which area triggers which modulator. FEAGI wants those areas in the root, BV shows them with the circuit they work for.
func _read_modulator_drivers() -> void:
	if not FeagiCore.can_interact_with_feagi():
		return
	var response: FeagiRequestOutput = await FeagiCore.requests.list_modulators()
	if not is_instance_valid(self) or not is_inside_tree() or response == null or not response.success:
		return
	var listing: Dictionary = response.decode_response_as_dict()
	var modulated: Dictionary = {}
	for id: String in listing:
		if listing[id] is Dictionary and String(listing[id].get("driver_cortical_id", "")) != "":
			var usage: FeagiRequestOutput = await FeagiCore.requests.get_modulator_usage(id)
			if not is_instance_valid(self) or not is_inside_tree():
				return
			if usage != null and usage.success:
				modulated[id] = usage.decode_response_as_dict().get("areas", [])
	IOPlatesLib.register_modulators(listing, modulated)
	_queue_io_homes()


var _io_plates_body: Dictionary = {} ## FEAGI's last answer
var _io_homes_queued: bool = false
var io_plates_built: int = 0 ## For tests: they are only built again when something changed


## Connections changed: an input or output may belong to another circuit now, or to none.
func _queue_io_homes(_changed: Variant = null) -> void:
	if not _io_homes_queued and not _io_plates_body.is_empty() and _monitor_is_root_scene():
		_io_homes_queued = true
		_apply_io_homes.call_deferred()


func _apply_io_homes() -> void:
	_io_homes_queued = false
	if _io_plates_body.is_empty() or not is_inside_tree() or FeagiCore.feagi_local_cache == null:
		return
	var available: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var body: Dictionary = IOPlatesLib.with_unlisted(_io_plates_body, available.values())
	var free: Array = []
	for id: String in body["unassigned"]["input_area_ids"] + body["unassigned"]["output_area_ids"]:
		if available.has(StringName(id)):
			free.append(available[StringName(id)])
	var homes: Dictionary = IOPlatesLib.circuits_of(free)
	body["unassigned"]["wired"] = free.any(func(area: AbstractCorticalArea) -> bool:
		return not homes.has(String(area.cortical_ID)) and not (area.afferent_mappings.is_empty() and area.efferent_mappings.is_empty()))
	var before: String = _io_plates_signature
	var looked_at: AbstractCorticalArea = _area_looked_at()
	var stood_at: Vector3 = _place_of(looked_at)
	var drivers: Array = available.values().filter(func(area: AbstractCorticalArea) -> bool:
		return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and _is_area_direct_child_of_representing_region(area))
	apply_io_plates_response(IOPlatesLib.with_modulators(IOPlatesLib.placed_in_circuits(body, homes), IOPlatesLib.circuits_of(drivers, IOPlatesLib.users_of_modulators(available.values()))))
	for area: AbstractCorticalArea in drivers: # one that left its circuit is back in the row beside Brain Power
		if IOPlatesLib.circuit_of_area(area.cortical_ID) == &"" and not has_cortical_area_visualization(area.cortical_ID):
			_add_cortical_area(area)
	if before != _io_plates_signature:
		core_plates._schedule_core_cluster_layout_refresh()
		keep_in_frame()
		_follow_area(looked_at, stood_at)
		for view: UI_BrainMonitor_3DScene in BV.UI.get_all_visible_brain_monitors():
			if view != self and is_instance_valid(view._external_io_plates):
				view._external_io_plates.force_refresh()


## The one selected area, when it is in the picture.
func _area_looked_at() -> AbstractCorticalArea:
	var selected: Array[AbstractCorticalArea] = BV.UI.selection_system.get_highlighted_cortical_areas()
	return selected[0] if selected.size() == 1 and _is_in_picture(_place_of(selected[0])) else null


func _place_of(area: AbstractCorticalArea) -> Vector3:
	var place: Vector3 = _mapping_center_of(area.cortical_ID, {}) if area != null else Vector3.ZERO
	return place if place != Vector3.ZERO else Vector3.INF # zero: not drawn here


func _is_in_picture(place: Vector3) -> bool:
	return place.is_finite() and _pancake_cam != null and _pancake_cam.is_position_in_frustum(place)


## BV gave [param area] another place, so the camera goes along. Otherwise the user would look at an empty floor.
func _follow_area(area: AbstractCorticalArea, stood_at: Vector3) -> void:
	if area == null:
		return
	for frame in 4: # the rest takes its place as well
		await get_tree().process_frame
		if not is_inside_tree():
			return
	var now: Vector3 = _place_of(area)
	if now.is_finite() and not _is_in_picture(now) and not transforms._manipulation_active:
		_pancake_cam.global_position += now - stood_at


const HIDDEN_BY_PLATES: float = 0.25 ## A circuit narrower than this part of the plates is lost in front of them

## In a circuit's own view: plates far wider than everything in the circuit would hide it. They then stand left of it, and stay
## there as long as they are not in the way: Apply Compact Layout must not move anything on screen.
## [param contents] are the boxes of what is in the circuit, at its genome position.
func place_external_plates(contents: Array[AABB]) -> void:
	if not is_instance_valid(_external_io_plates) or not _external_io_plates.visible:
		return
	var anchor: Vector3i = _external_io_plates.external_anchor()
	var plates: AABB = _external_io_plates.circuit_box()
	if not contents.is_empty():
		var all: AABB = contents.reduce(func(sum: AABB, box: AABB) -> AABB: return sum.merge(box))
		var left: float = anchor.x + plates.position.x
		if all.size.x < plates.size.x * HIDDEN_BY_PLATES and all.position.x < left + plates.size.x and all.end.x > left:
			anchor.x = floori(all.position.x - UI_BrainMonitor_CircuitBoxes.Arrangement.GAP - plates.end.x)
	_external_io_plates.move_external_anchor(anchor)


## Puts the inputs and outputs that belong to a circuit on its base, and makes room for them there.
func place_circuit_io() -> void:
	var used: Dictionary = {}
	for pair in _io_plate_pairs:
		if pair == null or not is_instance_valid(pair) or not pair.is_circuit_io():
			continue
		var circuit: UI_BrainMonitor_BrainRegion3D = _brain_region_visualizations_by_ID.get(pair.io_pair_spec()["circuit"])
		if circuit == null or not is_instance_valid(circuit) or not circuit.is_inside_tree():
			continue
		used[circuit] = true
		if not circuit.moved.is_connected(place_circuit_io):
			circuit.moved.connect(place_circuit_io)
		var extent: AABB = pair.io_extent()
		circuit.set_io_room(extent.size)
		var corner: Vector3 = circuit.io_room_corner() - Vector3(extent.position.x, 0.0, 0.0)
		var anchor := Vector3i(roundi(corner.x), roundi(corner.y), roundi(-corner.z))
		if anchor != pair.io_pair_spec()["anchor"]:
			pair.move_io_pair_anchor(anchor)
	for circuit: Variant in _brain_region_visualizations_by_ID.values():
		if is_instance_valid(circuit) and not used.has(circuit):
			circuit.set_io_room(Vector3.ZERO)


## Builds one plate pair per agent plus the single Unassigned pair from a response body.
## A null or malformed body (404, error) removes every pair and restores the free IO volumes.
func apply_io_plates_response(body: Variant) -> void:
	var parsed: Dictionary = IOPlatesLib.parse_response(body)
	IOPlatesLib.register_owners(parsed)
	var was_active: bool = bool(_io_plates_parsed.get("valid", false))
	var signature: String = IOPlatesLib.signature(parsed)
	if not bool(parsed.get("valid", false)):
		_io_plates_parsed = {}
		_io_plates_signature = ""
		_clear_io_plate_pairs()
		if was_active and _node_3D_root != null:
			_add_root_io_volumes_from_cache()
		return
	if signature == _io_plates_signature and _io_plate_pairs.size() == parsed["pairs"].size(): # also when there are none
		return
	_clear_io_plate_pairs()
	io_plates_built += 1
	_io_plates_parsed = parsed
	_io_plates_signature = signature
	_build_io_plate_pairs(parsed)
	_refit_opening_view()


func _build_io_plate_pairs(parsed: Dictionary) -> void:
	if _node_3D_root == null or _representing_region == null or not _monitor_is_root_scene():
		return
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	for spec in parsed["pairs"]:
		var pair: UI_BrainMonitor_BrainRegion3D = region_script.new()
		_node_3D_root.add_child(pair)
		pair.circuit_box_changed.connect(circuit_boxes.request_arrange)
		pair.setup_io_pair(_representing_region, spec.duplicate()) # its anchor changes
		_io_plate_pairs.append(pair)
	place_circuit_io()
	_place_unassigned_pair_by_core_plate()
	circuit_boxes.request_arrange()
	compact_view.request()
	BV.UI.update_unused_io()


const TALL_UNUSED: int = 12 ## A camera's picture this high would hide the circuits behind it

## Without agents and without the core plate, nothing stands in front of the circuits. The unused plates then go beside them.
## So do unused plates with something tall on them, such as the first camera of a new project.
func unused_io_stands_beside_circuits() -> bool:
	if core_plates.is_core_plate_shown() and not unused_io_areas().any(func(area: AbstractCorticalArea) -> bool: return area.dimensions_3D.y > TALL_UNUSED):
		return false
	return not _io_plate_pairs.any(func(pair: Variant) -> bool: return is_instance_valid(pair) and pair.is_agent_io())


## FEAGI gives the unused inputs and outputs no place. They stand in line with the agents' plates, to the right of them and of
## the core plate. Without agents they stand left of the core plate, and without that to the right of the circuits.
func _place_unassigned_pair_by_core_plate() -> void:
	var core := AABB()
	if core_plates._core_cluster_plate != null and is_instance_valid(core_plates._core_cluster_plate) and core_plates._core_cluster_plate.visible and core_plates._core_cluster_plate.mesh is BoxMesh:
		var core_size: Vector3 = (core_plates._core_cluster_plate.mesh as BoxMesh).size
		core = AABB(core_plates._core_cluster_plate.global_position - core_size * 0.5, core_size)
	var unused: UI_BrainMonitor_BrainRegion3D = null
	var last: UI_BrainMonitor_BrainRegion3D = null
	var right: float = core.end.x if core.size != Vector3.ZERO else -INF
	for pair in _io_plate_pairs:
		if pair == null or not is_instance_valid(pair) or not pair.has_io_pair_spec() or pair.is_circuit_io():
			continue
		if pair.is_unused_io():
			unused = pair
			continue
		var end: float = pair.io_pair_spec()["anchor"].x + pair.io_pair_total_width()
		if last == null or end > last.io_pair_spec()["anchor"].x + last.io_pair_total_width():
			last = pair
		right = maxf(right, end)
	if unused == null:
		return
	var anchor: Vector3i = unused.io_pair_spec()["anchor"]
	if last != null:
		anchor = last.io_pair_spec()["anchor"]
		anchor.x = roundi(right + UI_BrainMonitor_CircuitBoxes.Arrangement.GAP)
	elif core.size != Vector3.ZERO and not unused_io_stands_beside_circuits():
		anchor = IOPlatesLib.unassigned_anchor_feagi(core.get_center(), core.size, unused.io_pair_total_width())
	else:
		var circuits := AABB()
		for circuit in circuit_boxes._region_vizs():
			var box: AABB = circuit.circuit_box()
			box.position += circuit.global_position
			circuits = box if circuits.size == Vector3.ZERO else circuits.merge(box)
		if circuits.size != Vector3.ZERO:
			var floor_y: float = circuits.position.y + UI_BrainMonitor_BrainRegion3D.IO_BASE_HEIGHT
			anchor = Vector3i(roundi(circuits.end.x + circuit_boxes.gap()), roundi(floor_y), roundi(-circuits.end.z))
	if anchor != unused.io_pair_spec()["anchor"]:
		unused.move_io_pair_anchor(anchor)
		circuit_boxes.request_arrange()


## What this monitor has drawn right now (see SceneSummary.gd). Read-only.
func scene_summary(include_area_ids: bool) -> Dictionary:
	var region_frames: Array = _brain_region_visualizations_by_ID.values()
	var area_ids: Array = []
	for cortical_id in _cortical_visualizations_by_ID.keys():
		area_ids.append(String(cortical_id))
	return SceneSummaryLib.summarize(_io_plate_pairs, region_frames, area_ids, include_area_ids)


## The inputs and outputs that no agent owns.
func unused_io_areas() -> Array[AbstractCorticalArea]:
	for pair in _io_plate_pairs:
		if pair != null and is_instance_valid(pair) and pair.is_unused_io():
			return pair.all_io_pair_areas()
	return []


func get_io_plate_pair_count() -> int:
	return _io_plate_pairs.size()


func _clear_io_plate_pairs() -> void:
	for pair in _io_plate_pairs:
		if pair == null or not is_instance_valid(pair):
			continue
		if pair.has_method("detach_shared_cortical_visualizations"):
			pair.detach_shared_cortical_visualizations()
		pair.queue_free()
	_io_plate_pairs.clear()


## A cache rebuild or reconcile can free or replace the volumes the plate pairs host (the area is
## drawn again at its own FEAGI coordinates, off its plate). The plan did not change, so the
## signature check would skip a rebuild. Re-host every pair when any hosted volume is no longer the
## scene's current one.
func _rebuild_io_plate_pairs_if_volumes_replaced() -> void:
	if _io_plate_pairs.is_empty() or not bool(_io_plates_parsed.get("valid", false)):
		return
	if _node_3D_root == null or _representing_region == null or not _monitor_is_root_scene():
		return
	var cache_areas: Dictionary = {}
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.cortical_areas != null:
		cache_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var stale := false
	for pair in _io_plate_pairs:
		if pair == null or not is_instance_valid(pair):
			stale = true
			break
		var spec: Dictionary = pair.io_pair_spec()
		for id in spec.get("input_ids", []) + spec.get("output_ids", []):
			var key := StringName(id)
			if not cache_areas.has(key):
				continue
			var scene_viz: Variant = _read_cortical_visualization(key)
			if scene_viz == null or pair.io_pair_volume(key) != scene_viz:
				stale = true
				break
		if stale:
			break
	if not stale:
		return
	var parsed: Dictionary = _io_plates_parsed
	_clear_io_plate_pairs()
	_build_io_plate_pairs(parsed)


func _io_plate_pair_holds_area(area: AbstractCorticalArea) -> bool:
	for pair in _io_plate_pairs:
		if pair != null and is_instance_valid(pair) and pair.holds_external_area(area):
			return true
	return false


## Click on an agent plate: quick menu with Forget agent. On the unused inputs and outputs: a menu to open them.
func _on_io_plate_clicked(pair: UI_BrainMonitor_BrainRegion3D, bm_input_event: UI_BrainMonitor_InputEvent_Click) -> void:
	if pair.is_circuit_io(): # part of the circuit's base
		_activate_region_frame_click(_brain_region_visualizations_by_ID.get(pair.io_pair_spec()["circuit"]), bm_input_event)
		return
	if not bm_input_event.button_pressed:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	var spec: Dictionary = pair.io_pair_spec()
	if BV == null or BV.WM == null:
		return
	if spec.get("kind") == IOPlatesLib.KIND_UNASSIGNED:
		BV.WM.spawn_io_plate_menu(spec, Callable(), Callable(), BV.UI.open_unused_io)
		return
	BV.WM.spawn_io_plate_menu(spec, _unlock_io_plates.bind(String(spec["uuid"])), transforms.start_io_plate_relocation.bind(pair))


func _unlock_io_plates(owner_agent_uuid: String) -> void:
	if FeagiCore == null or FeagiCore.requests == null:
		return
	await FeagiCore.requests.unlock_io_plates(owner_agent_uuid)
	if is_instance_valid(self) and is_inside_tree():
		_request_io_plates_refresh()


## Hover text for any plate frame: agent/Unassigned pairs use the approved wording.
func _show_plate_frame_hover(region_frame: Node, plate_kind: String, fallback_name: String) -> void:
	if _UI_layer_for_BM == null:
		return
	if region_frame is UI_BrainMonitor_BrainRegion3D and region_frame.is_circuit_io():
		var circuit: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(region_frame.io_pair_spec()["circuit"])
		fallback_name = String(circuit.friendly_name) if circuit != null else fallback_name
	elif region_frame != null and region_frame.has_method("has_io_pair_spec") and region_frame.has_io_pair_spec():
		var io_text: String = region_frame.io_pair_hover_text(plate_kind)
		if io_text != "":
			_UI_layer_for_BM.show_io_plate_hover(io_text)
			return
	_UI_layer_for_BM.show_plate_hover(fallback_name, plate_kind)


func _clear_external_io_plates() -> void:
	if _external_io_plates == null or not is_instance_valid(_external_io_plates):
		_external_io_plates = null
		return
	if _external_io_plates.has_method("detach_shared_cortical_visualizations"):
		_external_io_plates.detach_shared_cortical_visualizations()
	_external_io_plates.queue_free()
	_external_io_plates = null


func _add_brain_region_frame(brain_region: BrainRegion):  # -> UI_BrainMonitor_BrainRegion3D
	# print("🚨🚨🚨 DEBUG: _add_brain_region_frame called for: %s" % brain_region.friendly_name)  # Suppressed - causes output overflow
	if brain_region.region_ID in _brain_region_visualizations_by_ID:
		push_warning("Unable to add to BM already existing brain region of ID %s!" % brain_region.region_ID)
		return null
	
	var brain_region_script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var region_frame = brain_region_script.new()  # UI_BrainMonitor_BrainRegion3D
	_node_3D_root.add_child(region_frame)
	region_frame.setup(brain_region)
	_brain_region_visualizations_by_ID[brain_region.region_ID] = region_frame
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] Added plate region_id=%s parent=%s children=%d input_links=%d output_links=%d partials=%d" % [
			String(brain_region.region_ID),
			String(brain_region.current_parent_region.region_ID) if brain_region.current_parent_region != null else "none",
			brain_region.contained_cortical_areas.size(),
			brain_region.input_open_chain_links.size(),
			brain_region.output_open_chain_links.size(),
			brain_region.partial_mappings.size(),
		])
	
	# Connect region frame signals
	region_frame.region_double_clicked.connect(_on_brain_region_double_clicked)
	region_frame.region_hover_changed.connect(_on_brain_region_hover_changed)
	brain_region.about_to_be_deleted.connect(_remove_brain_region_frame.bind(brain_region))
	circuit_boxes.update()
	compact_view.request()
	keep_in_frame()
	
	return region_frame

## False for an area that has no place here any more: its circuit left, or moved into another one.
func _belongs_in_this_view(area: AbstractCorticalArea) -> bool:
	return (_is_area_direct_child_of_representing_region(area) and not _area_hidden_as_memory_in_this_monitor(area)) \
		or _is_area_input_output_of_child_region(area) or _is_area_input_output_of_region(area) \
		or _should_show_feagi_invariant_core_in_this_monitor(area) or _should_show_root_io_volume(area) \
		or (_external_io_plates != null and is_instance_valid(_external_io_plates) and _external_io_plates.holds_external_area(area)) \
		or _io_plate_pair_holds_area(area)


## A circuit's frame hands its areas back to the view when it goes. Those that went with the circuit would stay on the floor.
func _drop_areas_of_gone_circuit() -> void:
	if _representing_region == null or _isolated_cortical_area != null:
		return
	var dropped := false
	for area_id in _cortical_visualizations_by_ID.keys():
		var viz: Variant = _cortical_visualizations_by_ID.get(area_id)
		if is_instance_valid(viz) and viz.cortical_area != null and not _belongs_in_this_view(viz.cortical_area):
			_remove_cortical_area(viz.cortical_area)
			dropped = true
	if dropped: # a circuit's plate may show one of them
		_refresh_existing_region_plates_after_cortical_rebuild()


func _remove_brain_region_frame(brain_region: BrainRegion) -> void:
	if brain_region.region_ID not in _brain_region_visualizations_by_ID:
		push_warning("Unable to remove from BM nonexistant brain region of ID %s!" % brain_region.region_ID)
		return
	var region_frame = _brain_region_visualizations_by_ID[brain_region.region_ID]  # UI_BrainMonitor_BrainRegion3D
	if region_frame != null and is_instance_valid(region_frame):
		if region_frame.has_method("detach_shared_cortical_visualizations"):
			region_frame.detach_shared_cortical_visualizations()
		region_frame.queue_free()
	_brain_region_visualizations_by_ID.erase(brain_region.region_ID)
	var on_deleted: Callable = _remove_brain_region_frame.bind(brain_region)
	if brain_region.about_to_be_deleted.is_connected(on_deleted): # it may get a new frame later
		brain_region.about_to_be_deleted.disconnect(on_deleted)
	circuit_boxes.request_arrange()
	_drop_areas_of_gone_circuit.call_deferred()

func _on_brain_region_double_clicked(brain_region: BrainRegion) -> void:
	BV.WM.spawn_3d_brain_monitor_tab.call_deferred(brain_region)
	
func _on_brain_region_hover_changed(brain_region: BrainRegion, is_hovered: bool) -> void:
	pass

## Checks if a cortical area is I/O of a specific child region (using same logic as brain region)
func _is_area_input_output_of_specific_child_region(area: AbstractCorticalArea, child_region: BrainRegion) -> bool:
	# Checking if area is I/O of specific child region - debug output suppressed
	
	# Method 1: Check connection chain links first
	# Checking input chain links - debug output suppressed
	for link: ConnectionChainLink in child_region.input_open_chain_links:
		if link.destination == area:
			return true
	
	# print("        📤 Checking %d output_open_chain_links..." % child_region.output_open_chain_links.size())  # Suppressed - too spammy
	for link: ConnectionChainLink in child_region.output_open_chain_links:
		if link.source == area:
			return true
	
	# Method 2: Check partial mappings (from FEAGI direct inputs/outputs arrays) - CRITICAL FIX!
	for partial_mapping in child_region.partial_mappings:
		if partial_mapping.internal_target_cortical_area == area:
			return true
	if GenomeClassifierLib.area_is_classifier_plate_face(area, child_region):
		return true
	
	# print("        ❌ Area %s is NOT I/O of child region '%s'" % [area.cortical_ID, child_region.friendly_name])  # Suppressed - too spammy
	return false

## Checks if a cortical area is used as input/output by this region.
## Uses the same chain/partial mapping logic as brain-region plates.
func _is_area_input_output_of_region(area: AbstractCorticalArea) -> bool:
	if area == null or _representing_region == null:
		return false

	for link: ConnectionChainLink in _representing_region.input_open_chain_links:
		if link.destination == area:
			return true

	for link: ConnectionChainLink in _representing_region.output_open_chain_links:
		if link.source == area:
			return true

	for partial_mapping in _representing_region.partial_mappings:
		if partial_mapping.internal_target_cortical_area == area:
			return true
	if GenomeClassifierLib.area_is_classifier_plate_face(area, _representing_region):
		return true

	return false

## Checks if a cortical area is used as input/output by any child brain regions (using same logic as specific method)
func _is_area_input_output_of_child_region(area: AbstractCorticalArea) -> bool:
	# Check all child brain regions to see if this area is their I/O
	# print("    🔍 Checking if area %s is I/O of any child region..." % area.cortical_ID)  # Suppressed - too spammy
	
	for child_region: BrainRegion in _representing_region.contained_regions:
		# print("      🏗️ Checking child region: %s" % child_region.friendly_name)  # Suppressed - too spammy
		
		# Use the SAME logic as _is_area_input_output_of_specific_child_region
		if _is_area_input_output_of_specific_child_region(area, child_region):
			return true
	
	# print("    ❌ Area %s is NOT I/O of any child region" % area.cortical_ID)  # Suppressed - too spammy
	return false


func _connect_representing_region_dynamic_signals(region: BrainRegion) -> void:
	if region == null:
		return
	if not region.cortical_area_added_to_region.is_connected(_add_cortical_area):
		region.cortical_area_added_to_region.connect(_add_cortical_area)
	if not region.cortical_area_removed_from_region.is_connected(_remove_cortical_area):
		region.cortical_area_removed_from_region.connect(_remove_cortical_area)
	if not region.subregion_added_to_region.is_connected(_add_brain_region_frame):
		region.subregion_added_to_region.connect(_add_brain_region_frame)
	if not region.subregion_removed_from_region.is_connected(_remove_brain_region_frame):
		region.subregion_removed_from_region.connect(_remove_brain_region_frame)
	if not region.friendly_name_updated.is_connected(_on_representing_region_friendly_name_updated):
		region.friendly_name_updated.connect(_on_representing_region_friendly_name_updated)


func _disconnect_representing_region_dynamic_signals(region: BrainRegion) -> void:
	if region == null or not is_instance_valid(region):
		return
	if region.cortical_area_added_to_region.is_connected(_add_cortical_area):
		region.cortical_area_added_to_region.disconnect(_add_cortical_area)
	if region.cortical_area_removed_from_region.is_connected(_remove_cortical_area):
		region.cortical_area_removed_from_region.disconnect(_remove_cortical_area)
	if region.subregion_added_to_region.is_connected(_add_brain_region_frame):
		region.subregion_added_to_region.disconnect(_add_brain_region_frame)
	if region.subregion_removed_from_region.is_connected(_remove_brain_region_frame):
		region.subregion_removed_from_region.disconnect(_remove_brain_region_frame)
	if region.friendly_name_updated.is_connected(_on_representing_region_friendly_name_updated):
		region.friendly_name_updated.disconnect(_on_representing_region_friendly_name_updated)


## After FEAGI reconnect the cache replaces BrainRegion instances; keep this scene on the live object and signals.
func _ensure_representing_region_from_cache() -> void:
	if _representing_region == null:
		return
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.brain_regions == null:
		return
	var regions: BrainRegionsCache = FeagiCore.feagi_local_cache.brain_regions
	var fresh: Variant = regions.available_brain_regions.get(_representing_region.region_ID)
	# Another brain has a root with another ID. The view of the root then shows the new one.
	if fresh == null and _representing_region.current_parent_region == null and not _representing_region.is_display_only and regions.is_root_available():
		fresh = regions.get_root_region()
		_opened_at_msec = Time.get_ticks_msec() # frames the new brain as it did the first one
	if fresh == null or not (fresh is BrainRegion):
		return
	var new_region: BrainRegion = fresh as BrainRegion
	if new_region == _representing_region:
		return
	_disconnect_representing_region_dynamic_signals(_representing_region)
	_representing_region = new_region
	_connect_representing_region_dynamic_signals(_representing_region)
	_update_tab_title_after_setup() # another brain may use the same ID for a circuit of another name
	if _combo != null and is_instance_valid(_combo):
		_combo.set_3d_context(self, _representing_region)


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


func strip_classifier_internal_memory_visuals() -> void:
	_strip_classifier_internal_memory_visuals()


func _selection_object_for_cortical_area(area: AbstractCorticalArea) -> GenomeObject:
	if area == null:
		return null
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return area
	var owner: GenomeClassifier = FeagiCore.feagi_local_cache.get_classifier_owning_area(area.cortical_ID)
	if owner == null:
		return area
	if owner.is_class_output_id(area.cortical_ID) or owner.is_answer_area_id(area.cortical_ID):
		return area
	return owner


## An area's classifier role or name changed after it was added (details arrive after creation, or it was renamed). When it
## now counts as a hidden classifier internal, only that area is removed. Replaces the sweep that ran on every add.
func _on_area_classifier_hide_inputs_changed(area: AbstractCorticalArea) -> void:
	if area == null or area.cortical_ID not in _cortical_visualizations_by_ID:
		return
	if GenomeClassifier.should_hide_area_in_brain_monitor(area):
		_remove_cortical_area(area)


var _classifier_strip_pending: bool = false

## One coalesced sweep after a burst of adds: dead entries are forgotten and classifier internals hidden once, not once per add.
func _schedule_classifier_strip_sweep() -> void:
	if _classifier_strip_pending:
		return
	_classifier_strip_pending = true
	call_deferred("_run_classifier_strip_sweep")


func _run_classifier_strip_sweep() -> void:
	_classifier_strip_pending = false
	if is_inside_tree():
		_strip_classifier_internal_memory_visuals()


func _on_area_renamed_for_classifier_hide(_new_name: StringName, area: AbstractCorticalArea) -> void:
	_on_area_classifier_hide_inputs_changed(area)


## Sweeps every area drawn here: hides classifier internals and forgets dead entries. Not run per add (see
## [method _add_cortical_area]); called after a classifier refresh (FEAGIRequests) and once, deferred, after a burst of adds.
func _strip_classifier_internal_memory_visuals() -> void:
	# Snapshot keys. Do not assign dict values to typed vars: Godot 4.5 throws
	# "Trying to assign invalid previously freed instance" after a plate teardown.
	var ids_snapshot: Array = _cortical_visualizations_by_ID.keys()
	var hide_ids: Array = []
	var dead_ids: Array = []
	for cortical_id in ids_snapshot:
		var viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(cortical_id)
		if viz == null:
			dead_ids.append(cortical_id)
			continue
		var bound: AbstractCorticalArea = viz.cortical_area
		if bound != null and GenomeClassifier.should_hide_area_in_brain_monitor(bound):
			hide_ids.append(cortical_id)
	for cortical_id in dead_ids:
		_cortical_visualizations_by_ID.erase(cortical_id)
	for cortical_id in hide_ids:
		var viz: UI_BrainMonitor_CorticalArea = _read_cortical_visualization(cortical_id)
		if viz == null or viz.cortical_area == null:
			_cortical_visualizations_by_ID.erase(cortical_id)
			continue
		_remove_cortical_area(viz.cortical_area)


## Classifier internals stay off Brain Monitor; regular memories stay off the root monitor only.
func _area_hidden_as_memory_in_this_monitor(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	if GenomeClassifier.should_hide_area_in_brain_monitor(area):
		return true
	if area.is_classifier_sample_memory():
		return false
	return _brain_monitor_viewing_feagi_root_region() and area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY


func _is_area_direct_child_of_representing_region(area: AbstractCorticalArea) -> bool:
	if area == null or _representing_region == null or area.current_parent_region == null:
		return false
	if _representing_region.is_display_only:
		return area in _representing_region.contained_cortical_areas
	return String(area.current_parent_region.region_ID) == String(_representing_region.region_ID)


## True for power/death/fatigue (etc.) when they should get a volume on this monitor. After region diffs the
## Circuit Builder may still reference a child region UUID while FEAGI root is a different id; cores stay under
## the genome root, so use [method BrainRegion.is_cortical_area_in_region_recursive] from FEAGI root, not only
## [method _brain_monitor_viewing_feagi_root_region].
func _should_show_feagi_invariant_core_in_this_monitor(area: AbstractCorticalArea) -> bool:
	if area == null or not AbstractCorticalArea.is_feagi_invariant_core_area(area):
		return false
	if _brain_monitor_viewing_feagi_root_region():
		if _invariant_core_debug_enabled():
			print("[INVARIANT-CORE][ALLOW] area=%s monitor_region=%s reason=explicit-root-monitor" % [
				String(area.cortical_ID),
				String(_representing_region.region_ID) if _representing_region != null else "none"
			])
		return true
	# Root-tab resilience: after cache/hash refresh the root ID can transiently drift while this
	# monitor still represents the top-level region. Allow invariant cores only for top-level tabs.
	# Child brain-region tabs must never get FEAGI invariant cores.
	if _representing_region != null and _representing_region.current_parent_region == null:
		if _invariant_core_debug_enabled():
			print("[INVARIANT-CORE][ALLOW] area=%s monitor_region=%s reason=top-level-region-parent-null" % [
				String(area.cortical_ID),
				String(_representing_region.region_ID)
			])
		return true
	if _invariant_core_debug_enabled():
		print("[INVARIANT-CORE][DENY] area=%s monitor_region=%s parent_region=%s reason=non-root-child-region-tab" % [
			String(area.cortical_ID),
			String(_representing_region.region_ID) if _representing_region != null else "none",
			String(_representing_region.current_parent_region.region_ID) if _representing_region != null and _representing_region.current_parent_region != null else "none"
		])
	return false


## Drops every cortical volume node and clears the ID map. Caller must call [method _add_missing_cortical_area_visualizations] next.
func _teardown_all_cortical_area_visualizations() -> void:
	_dbg_full_teardown_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] full cortical teardown #%d (partial reconciles so far: %d)" % [_dbg_full_teardown_count, _dbg_partial_reconcile_count])
	core_plates._teardown_core_cluster_plate()
	# Snapshot keys: do not assign dict values directly to typed vars (freed nodes throw on assignment in Godot 4.5).
	var ids_snapshot: Array = _cortical_visualizations_by_ID.keys()
	for vid in ids_snapshot:
		var v_raw: Variant = _cortical_visualizations_by_ID.get(vid)
		if v_raw == null or not is_instance_valid(v_raw):
			continue
		var cortical_viz: UI_BrainMonitor_CorticalArea = v_raw as UI_BrainMonitor_CorticalArea
		if cortical_viz == null:
			continue
		var area: AbstractCorticalArea = cortical_viz.cortical_area
		if area != null:
			var remove_callable := Callable(self, "_remove_cortical_area").bind(area)
			if area.about_to_be_deleted.is_connected(remove_callable):
				area.about_to_be_deleted.disconnect(remove_callable)
		cortical_viz.queue_free()
	_cortical_visualizations_by_ID.clear()
	for twin_id in _cortical_visualization_twins_by_ID.keys():
		var twin_raw: Variant = _cortical_visualization_twins_by_ID.get(twin_id)
		if twin_raw != null and is_instance_valid(twin_raw):
			(twin_raw as Node).queue_free()
	_cortical_visualization_twins_by_ID.clear()


## Full cortical rebuild (teardown of every visual): only for [signal genome_cache_replaced], brain region reloads and
## cortical ID remaps. Hash-driven cortical / classifier refreshes use [method _reconcile_cortical_visualizations_after_cache_touch].
func _rebuild_cortical_visualizations_after_cache_touch() -> void:
	_teardown_all_cortical_area_visualizations()
	_add_missing_cortical_area_visualizations()


## Partial reload: keeps existing visuals; [method _add_missing_cortical_area_visualizations] removes stale / hidden
## ones and adds missing ones. Returns true when the visual set changed.
func _reconcile_cortical_visualizations_after_cache_touch() -> bool:
	var ids_before: Array = _cortical_visualizations_by_ID.keys()
	_add_missing_cortical_area_visualizations()
	var ids_after: Array = _cortical_visualizations_by_ID.keys()
	var set_changed: bool = ids_before.size() != ids_after.size()
	if not set_changed:
		for vid in ids_after:
			if not ids_before.has(vid):
				set_changed = true
				break
	_dbg_partial_reconcile_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] partial cortical reconcile #%d visual_set_changed=%s (full teardowns so far: %d)" % [_dbg_partial_reconcile_count, str(set_changed), _dbg_full_teardown_count])
	return set_changed


## Public entry for FeagiCore after transport rebind when connectome hashes did not change (e.g. embodiment / MuJoCo).
func resync_visualization_after_transport_recovery() -> void:
	_ensure_representing_region_from_cache()
	_create_missing_brain_region_visualizations()
	# Do NOT call [_rebuild_cortical_visualizations_after_cache_touch] here: it queue_frees every root cortical
	# volume for no reason. Full rebuild is reserved for genome replace, region reloads and ID remaps; hash-driven cortical/classifier refreshes only reconcile (and only when the cache saw a real change).
	call_deferred("_create_missing_brain_region_visualizations")


## Cache replacement event handler - refreshes all cortical area connections AND creates new brain regions.
## Heavy teardown+rebuild is coalesced via [method _request_coalesced_cache_rebuild] so multiple cache
## signals in one frame produce a single rebuild. The suspend push here is balanced by the deferred release
## below (1:1 per handler), so the indicator-suspend depth stays correct regardless of how many signals fire.
func _on_cache_replaced_refresh_all_connections() -> void:
	_picks_are_of_last_brain = true
	_push_io_indicator_suspend()
	_cache_full_rebuild_requested = true
	_request_coalesced_cache_rebuild()
	call_deferred("_release_io_indicator_suspend_after_settle")


## A cortical ID changed: visuals are keyed by ID, so the next coalesced rebuild is a full one.
func _on_cortical_id_remapped() -> void:
	_cache_full_rebuild_requested = true


## Fires only when the cache saw a real change (area added/removed/changed, regions or classifiers changed; hash-driven
## refreshes share this path). Results in a partial reconcile unless a full rebuild was also requested this frame.
func _on_cortical_areas_reloaded() -> void:
	_push_io_indicator_suspend()
	_request_coalesced_cache_rebuild()
	call_deferred("_release_io_indicator_suspend_after_settle")


func _on_brain_regions_reloaded() -> void:
	_push_io_indicator_suspend()
	_cache_full_rebuild_requested = true
	if _region_reload_debug_enabled():
		var br = FeagiCore.feagi_local_cache.brain_regions if FeagiCore != null and FeagiCore.feagi_local_cache != null else null
		print("[REGION-DBG][3DScene] brain_regions_reloaded representing=%s available_regions=%d existing_plates=%d" % [
			String(_representing_region.region_ID) if _representing_region != null else "none",
			br.available_brain_regions.size() if br != null else -1,
			_brain_region_visualizations_by_ID.size(),
		])
	_request_coalesced_cache_rebuild()
	call_deferred("_release_io_indicator_suspend_after_settle")


## Debounced entry point for the three cache-reload handlers. Queues exactly one full rebuild for the
## next idle frame; subsequent requests in the same frame are no-ops. The cache signals fire after the
## cache is fully updated, so a single rebuild on the next frame captures the final state.
func _request_coalesced_cache_rebuild() -> void:
	if _cache_rebuild_pending:
		return
	_cache_rebuild_pending = true
	call_deferred("_perform_coalesced_cache_rebuild")


## Performs the single, coalesced full rebuild. Replaces the per-handler synchronous rebuilds.
func _perform_coalesced_cache_rebuild() -> void:
	_cache_rebuild_pending = false
	var picked: Dictionary = {} if _picks_are_of_last_brain else repeated_firing._collect_selected_neuron_coordinates_by_area().duplicate(true)
	_picks_are_of_last_brain = false
	_ensure_representing_region_from_cache()
	# CRITICAL: Check for new brain regions that need visualization after cloning / reload.
	_create_missing_brain_region_visualizations()
	var full_rebuild: bool = _cache_full_rebuild_requested
	_cache_full_rebuild_requested = false
	var visuals_changed: bool = true
	if full_rebuild:
		_rebuild_cortical_visualizations_after_cache_touch()
	else:
		visuals_changed = _reconcile_cortical_visualizations_after_cache_touch()
	if visuals_changed:
		_refresh_existing_region_plates_after_cortical_rebuild()
	_drop_areas_of_gone_circuit.call_deferred()
	_ensure_external_io_plates()
	_rebuild_io_plate_pairs_if_volumes_replaced()
	# Force refresh connections for hovered areas and any Shift-held mapping lines.
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			cortical_viz.refresh_neural_connections_if_shown()
	area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()
	core_plates._schedule_core_cluster_layout_refresh()
	_give_back_picks(picked)


## A property change can draw the areas anew. The neurons picked in them stay picked.
func _give_back_picks(picked: Dictionary) -> void:
	for id: Variant in picked:
		for viz: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
			if is_instance_valid(viz) and viz.cortical_area != null and viz.cortical_area.cortical_ID == StringName(id):
				set_selected_neurons(StringName(id), VoxelClipboardPayload.fitting(picked[id], viz.cortical_area.dimensions_3D))
				break


## Re-runs region plate population after cortical rebuild so rebuilt nodes are reparented off root.
func _refresh_existing_region_plates_after_cortical_rebuild() -> void:
	for plate_raw in _brain_region_visualizations_by_ID.values():
		if plate_raw == null or not is_instance_valid(plate_raw):
			continue
		var plate: UI_BrainMonitor_BrainRegion3D = plate_raw as UI_BrainMonitor_BrainRegion3D
		if plate == null:
			continue
		plate.force_refresh()

## Creates visualizations for any new cortical areas in this region after cache refresh
func _add_missing_cortical_area_visualizations() -> void:
	if not _representing_region:
		return
	
	# Refresh representing region reference to the latest cache object
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.brain_regions:
		var fresh_region = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(_representing_region.region_ID)
		if fresh_region and fresh_region != _representing_region:
			_disconnect_representing_region_dynamic_signals(_representing_region)
			_representing_region = fresh_region
			_connect_representing_region_dynamic_signals(_representing_region)
			_update_tab_title_after_setup()
	
	# Remove visualizations that no longer belong in this region.
	for area_id in _cortical_visualizations_by_ID.keys():
		var viz = _cortical_visualizations_by_ID.get(area_id, null)
		if viz == null or not is_instance_valid(viz):
			_cortical_visualizations_by_ID.erase(area_id)
			continue
		var area = viz.cortical_area
		# Do not use is_instance_valid(RefCounted) here: valid cache objects can be misclassified,
		# which would queue_free every cortical viz and break Type 11 / DirectPoints registration.
		if area == null:
			continue
		if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
			if not FeagiCore.feagi_local_cache.cortical_areas.has_live_instance(area):
				_remove_cortical_area(area)
				continue
		if not _belongs_in_this_view(area):
			_remove_cortical_area(area)

	# Add areas directly in this region
	var added_any = false
	for area in _representing_region.contained_cortical_areas:
		if area.cortical_ID not in _cortical_visualizations_by_ID:
			added_any = true
		_add_cortical_area(area)

	# Add I/O areas for this region (in case they are not directly contained)
	for link: ConnectionChainLink in _representing_region.input_open_chain_links:
		if link.destination is AbstractCorticalArea:
			var dest_area := link.destination as AbstractCorticalArea
			if dest_area.cortical_ID not in _cortical_visualizations_by_ID:
				added_any = true
			_add_cortical_area(dest_area)

	for link: ConnectionChainLink in _representing_region.output_open_chain_links:
		if link.source is AbstractCorticalArea:
			var src_area := link.source as AbstractCorticalArea
			if src_area.cortical_ID not in _cortical_visualizations_by_ID:
				added_any = true
			_add_cortical_area(src_area)

	for partial_mapping in _representing_region.partial_mappings:
		var area = partial_mapping.internal_target_cortical_area
		if area is AbstractCorticalArea:
			var target_area := area as AbstractCorticalArea
			if target_area.cortical_ID not in _cortical_visualizations_by_ID:
				added_any = true
			_add_cortical_area(target_area)
	
	# Add I/O areas from child regions that should appear in this region
	for child_region in _representing_region.contained_regions:
		for area in child_region.contained_cortical_areas:
			if _is_area_input_output_of_specific_child_region(area, child_region):
				if area.cortical_ID not in _cortical_visualizations_by_ID:
					added_any = true
				_add_cortical_area(area)
		for area in GenomeClassifierLib.classifier_plate_input_areas(child_region):
			if area.cortical_ID not in _cortical_visualizations_by_ID:
				added_any = true
			_add_cortical_area(area)
		for area in GenomeClassifierLib.classifier_plate_output_areas(child_region):
			if area.cortical_ID not in _cortical_visualizations_by_ID:
				added_any = true
			_add_cortical_area(area)

	# Areas parented here whose containment list is stale after a cache refresh.
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
		for area in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
			if area.cortical_ID in _cortical_visualizations_by_ID:
				continue
			if not _is_area_direct_child_of_representing_region(area):
				continue
			if _area_hidden_as_memory_in_this_monitor(area):
				continue
			added_any = true
			_add_cortical_area(area)

	# Ensure invariant cores from cache get vizzes even when the monitor plate is a child region UUID (region diff).
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
		for area in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
			if area.cortical_ID in _cortical_visualizations_by_ID:
				continue
			if _should_show_feagi_invariant_core_in_this_monitor(area):
				added_any = true
				_add_cortical_area(area)

	if _add_root_io_volumes_from_cache():
		added_any = true

	if added_any:
		# Preserve user camera state during cache-driven add/remove updates.
		# Only auto-frame if this monitor has never been framed yet.
		if not _has_auto_framed_once:
			call_deferred("_auto_frame_camera_to_objects")
		area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()

## Creates visualizations for any new brain regions that don't have them yet (e.g., after cloning)
func _create_missing_brain_region_visualizations() -> void:
	if not FeagiCore.feagi_local_cache or not FeagiCore.feagi_local_cache.brain_regions:
		return
	
	var all_regions = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	if not FeagiCore.feagi_local_cache.brain_regions.is_root_available():
		return
	var debug_regions := _region_reload_debug_enabled()
	if debug_regions:
		print("[REGION-DBG][3DScene] create_missing start representing=%s total_regions=%d existing_plates=%d" % [
			String(_representing_region.region_ID) if _representing_region != null else "none",
			all_regions.size(),
			_brain_region_visualizations_by_ID.size(),
		])
	_prune_stale_brain_region_visualizations(all_regions, debug_regions)
	
	for region_id in all_regions.keys():
		var region = all_regions[region_id]
		# Skip existing valid plates only; if the node was freed, drop the dict entry so we can recreate.
		if region_id in _brain_region_visualizations_by_ID:
			var existing_plate: Variant = _brain_region_visualizations_by_ID[region_id]
			if existing_plate != null and is_instance_valid(existing_plate):
				var existing_plate_region := (existing_plate as UI_BrainMonitor_BrainRegion3D).representing_region if existing_plate is UI_BrainMonitor_BrainRegion3D else null
				if existing_plate_region == region and not _should_render_region_plate(region): # it went into another circuit
					_remove_brain_region_frame(region)
				elif existing_plate_region != region:
					# Cache replacement can reuse region IDs with new object instances; recreate plate
					# so click bodies/signals are bound to the latest region object deterministically.
					existing_plate.queue_free()
					_brain_region_visualizations_by_ID.erase(region_id)
				else:
					if debug_regions:
						print("[REGION-DBG][3DScene] skip existing plate region_id=%s" % String(region_id))
					continue
			else:
				_brain_region_visualizations_by_ID.erase(region_id)
		
		if not _should_render_region_plate(region):
			if debug_regions:
				print("[REGION-DBG][3DScene] skip non-renderable region_id=%s parent=%s representing=%s" % [
					String(region_id),
					String(region.current_parent_region.region_ID) if region.current_parent_region != null else "none",
					String(_representing_region.region_ID) if _representing_region != null else "none",
				])
			continue
		
		# Create visualization for this new region
		_add_brain_region_frame(region)
	if debug_regions:
		print("[REGION-DBG][3DScene] create_missing done existing_plates=%d" % _brain_region_visualizations_by_ID.size())
	

func _should_render_region_plate(region: BrainRegion) -> bool:
	if region == null or _representing_region == null:
		return false
	# Never render a floating plate for this monitor's represented region.
	if region.region_ID == _representing_region.region_ID:
		return false
	# Root is represented by the monitor itself, not a child plate.
	if region.is_root_region():
		return false
	for child_region in _representing_region.contained_regions:
		if child_region.region_ID == region.region_ID:
			return true
	var parent_region: BrainRegion = region.current_parent_region
	return parent_region != null and parent_region.region_ID == _representing_region.region_ID


func _prune_stale_brain_region_visualizations(all_regions: Dictionary, debug_regions: bool) -> void:
	var existing_region_ids: Array = _brain_region_visualizations_by_ID.keys().duplicate()
	for region_id in existing_region_ids:
		var existing_plate: Variant = _brain_region_visualizations_by_ID.get(region_id, null)
		if existing_plate == null or not is_instance_valid(existing_plate):
			_brain_region_visualizations_by_ID.erase(region_id)
			continue
		if not all_regions.has(region_id):
			if debug_regions:
				print("[REGION-DBG][3DScene] prune missing region_id=%s" % String(region_id))
			existing_plate.queue_free()
			_brain_region_visualizations_by_ID.erase(region_id)
			continue
		var region: BrainRegion = all_regions[region_id]
		if not _should_render_region_plate(region):
			if debug_regions:
				print("[REGION-DBG][3DScene] prune non-renderable region_id=%s" % String(region_id))
			existing_plate.queue_free()
			_brain_region_visualizations_by_ID.erase(region_id)


## Manual force refresh of all cortical area connections (for debugging/troubleshooting)
func force_refresh_all_cortical_connections() -> void:
	print("BrainMonitor 3D Scene: 🔧 MANUAL REFRESH - Force refreshing all cortical area connections")
	_on_mappings_reloaded_refresh_connections()

func _on_mappings_reloaded_refresh_connections() -> void:
	var refreshed_count = 0
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			if cortical_viz.refresh_neural_connections_if_shown():
				refreshed_count += 1
			cortical_viz._refresh_io_direction_indicator()
	print("BrainMonitor 3D Scene: ✅ Mapping refresh updated %d hovered areas" % refreshed_count)

#endregion
