extends SubViewportContainer
class_name UI_BrainMonitor_3DScene
## Handles running the scene of Brain monitor, which shows a single instance of a brain region
# Force re-parse to fix Godot parsing issues
const SCENE_BRAIN_MONITOR_PATH: StringName = "res://addons/UI_BrainMonitor/BrainMonitor.tscn"
const ContinuousSelectedNeuronFiringLib = preload("res://addons/UI_BrainMonitor/ContinuousSelectedNeuronFiring.gd")
const BoxSelectLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_BoxSelect.gd")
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

@export var multi_select_key: Key = KEY_SHIFT

signal clicked_cortical_area(area: AbstractCorticalArea) ## Clicked cortical area (regardless of context)
signal cortical_area_selected_neurons_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i])
signal cortical_area_selected_neurons_changed_delta(area: AbstractCorticalArea, selected_neuron_coordinate: Vector3i, is_added: bool)
signal requesting_to_fire_selected_neurons(area_IDs_and_neuron_coordinates: Dictionary[StringName, Array]) # NOTE: Array is of type Array[Vector3i]
signal requesting_to_clear_all_selected_neurons()

enum MANIPULATION_MODE { MOVE, RESIZE }

const SceneLabel3DLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameLabelVisibility = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelVisibility.gd")
const AreaNameLabelLayout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const AreaNameEntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")
const DirectPointsRendererLib = preload("res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DirectPoints/UI_BrainMonitor_DirectPointsCorticalAreaRenderer.gd")
## Match brain-region preview gizmo placement below titles.
const CLASSIFIER_STAMP_GIZMO_CLEARANCE_BELOW_LABEL: float = 0.75
const CLASSIFIER_STAMP_GIZMO_AXIS_VERTICAL_INSET: float = 0.35

var _manipulation_active: bool = false
var _manipulation_mode: MANIPULATION_MODE = MANIPULATION_MODE.MOVE
var _manipulation_area: AbstractCorticalArea = null
var _manipulation_region: BrainRegion = null
var _manipulation_plate_pair: UI_BrainMonitor_BrainRegion3D = null  # agent IO plate pair being relocated
var _manipulation_plate_uuid: String = ""
var _manipulation_plate_start: Vector3i = Vector3i.ZERO
var _manipulation_preview: UI_BrainMonitor_InteractivePreview = null
var _manipulation_region_preview: UI_BrainMonitor_BrainRegionPreview = null
var _manipulation_gizmo: UI_BrainMonitor_RuntimeTransformGizmo = null
var _manipulation_dragging: bool = false
var _manipulation_axis: int = -1  # UI_BrainMonitor_RuntimeTransformGizmo.AXIS
var _manipulation_start_pos: Vector3i = Vector3i.ZERO
var _manipulation_start_dims: Vector3i = Vector3i.ZERO
var _manipulation_start_param: float = 0.0
var _manipulation_axis_origin: Vector3 = Vector3.ZERO  # Fixed axis origin during drag; avoids feedback when gizmo moves with preview
var _manipulation_drag_start_pos: Vector3i = Vector3i.ZERO  # Position when drag started; used for "did user move?" check (not updated during drag)
var _manipulation_drag_start_dims: Vector3i = Vector3i.ZERO
var _manipulation_current_pos: Vector3i = Vector3i.ZERO
var _manipulation_current_dims: Vector3i = Vector3i.ZERO
var _manipulation_group_anchor_pos: Vector3i = Vector3i.ZERO
var _manipulation_group_start_positions: Dictionary = {}  # AbstractCorticalArea -> Vector3i
var _manipulation_group_previews: Dictionary = {}  # AbstractCorticalArea -> UI_BrainMonitor_InteractivePreview
var _manipulation_explicit_members: Array[AbstractCorticalArea] = []  # Explicit user-selected members for multi-area manipulation
var _manipulation_is_core_cluster: bool = false  # Move session: save only power; slaved cores follow layout
var _manipulation_external_preview_mode: bool = false  # true when gizmo controls a pre-create preview (no FEAGI save/apply)
var _manipulation_external_position_changed: Callable = Callable()
var _manipulation_moved_cb: Callable = Callable()    # stored for explicit disconnect before preview is freed
var _manipulation_resized_cb: Callable = Callable()  # stored for explicit disconnect before preview is freed
var _core_cluster_plate: MeshInstance3D = null
var _core_cluster_layout_refresh_pending: bool = false
var _modulator_plate: MeshInstance3D = null
var _ws_fastpath_resync_pending: bool = false
# Number of [method FeagiCore.bv_begin_visual_rebuild_pause] calls awaiting their matching release.
# Accumulated (never dropped) so overlapping rebuild cycles - e.g. cortical_areas_hash and
# brain_geometry_hash both changing from one property update and resolving at different times -
# can never leave [method FeagiCore.bv_is_type11_visual_rebuild_pause_active] stuck true.
var _ws_fastpath_resync_pause_ends_owed: int = 0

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
var _qc_guide_active: bool = false
var _qc_guide_node: Node3D = null
var _qc_guide_start: Vector3 = Vector3.ZERO
var _qc_guide_material: StandardMaterial3D = null
var _qc_guide_radius_thin: float = 0.10
var _qc_guide_radius_thick: float = 0.25
var _qc_guide_current_radius: float = 0.10
var _qc_guide_max_distance: float = 300.0
var _qc_guide_min_distance: float = 0.05
var _qc_guide_max_arc_height: float = 60.0
var _qc_guide_max_distance_off_target: float = 80.0
var _qc_guide_max_distance_on_target: float = 300.0
var _qc_guide_off_target_depth: float = 60.0
var _qc_bridge_off_target_depth: float = 150.0
var _qc_last_mouse_entry_pos: Vector2 = Vector2.ZERO
## Classifier destination: hold the guide end on the stamp center instead of the mouse.
var _qc_guide_end_locked: bool = false
var _qc_guide_locked_end: Vector3 = Vector3.ZERO
## Split view: the scene that shows the classifier holds the bridge end on the stamp.
var _qc_bridge_end_locked: bool = false
var _qc_bridge_locked_end: Vector3 = Vector3.ZERO

# Bridge segment for cross-view (split-screen) continuation
var _qc_bridge_active: bool = false
var _qc_bridge_node: Node3D = null
var _qc_bridge_start: Vector3 = Vector3.ZERO

## Voxel Inspector: arcs from inspected voxel to peer voxels (reuses cortical connection curve materials).
var _voxel_synapse_curve_nodes: Array[Node3D] = []
## Parent for voxel synapse curves only; excluded from _compute_world_aabb so framing stays on regions/cortical areas.
var _voxel_synapse_overlay: Node3D = null

var _previously_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea] = []
var _previously_moused_over_cortical_area_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {} # where Array is an Array of Vector3i representing Neuron Coordinates

## Cortical ID for the bottom hover line ([method UI_BrainMonitor_Overlay.mouse_over_single_cortical_area]); 3D name labels use the same condition.
var _mouse_context_cortical_id: StringName = &""

## Shift+Space toggles repeating stimulation of currently selected voxels until Space is pressed again.
var _continuous_selected_neuron_firing_active: bool = false
var _continuous_selected_neuron_firing_timer: Timer = null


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
## Debug counters (printed when BV_REGION_RELOAD_DEBUG is on).
var _dbg_full_teardown_count: int = 0
var _dbg_partial_reconcile_count: int = 0
var _active_preview_indicators: Array[Node3D] = []
var _last_scene_center: Vector3 = Vector3.ZERO
var _is_mouse_hovering_viewport: bool = false
## An area that fired within this many seconds ranks above quiet areas when titles compete for space.
const AREA_NAME_FIRING_WINDOW_SEC: float = 1.0
## Stop delay, view margins and per-frame caps for the area-name layout (see [method _update_area_name_labels]).
## The camera counts as stopped this long after its key last changed; the full layout runs then.
const NAME_STOP_DELAY_MSEC: int = 150
## An area enters the view on touching it and leaves only once it is this far clear of it, so an edge area does not flicker.
const NAME_VIEW_LEAVE_MARGIN_PX: float = 48.0
## Exact measures (8-corner projection plus text size) per moving frame for names waiting to be placed. The rest wait for later frames.
const NAME_ENTRANT_EXAMINE_CAP: int = 64
## Placements per moving frame; entrants beyond it are carried to the next frame.
const NAME_ENTRANT_PLACEMENT_CAP: int = 24
var _name_tick_hidden: bool = false
## The camera key of the last tick, and whether the camera is moving (its key changed within [constant NAME_STOP_DELAY_MSEC]).
var _cam_key: PackedFloat64Array = PackedFloat64Array()
var _cam_key_valid: bool = false
var _cam_last_move_msec: int = 0
var _cam_moving: bool = false
## A full layout is due (an input changed). It runs when the camera is still.
var _name_layout_dirty: bool = true
var _name_layout_ran: bool = false
var _in_name_layout: bool = false
## Cache of every area drawn here, in parallel arrays; rebuilt when the set changes, one entry re-read when an area reports a change.
var _geo_full_dirty: bool = true
var _geo_rebuilt: bool = false
var _geo_dirty: Dictionary = {}
var _geo_refreshed: Array = []
var _geo_vizs: Array = []
var _geo_index: Dictionary = {}
var _geo_center: PackedVector3Array = PackedVector3Array()
var _geo_radius: PackedFloat32Array = PackedFloat32Array()
var _geo_has_title: PackedByteArray = PackedByteArray()
var _geo_in_view: PackedByteArray = PackedByteArray()
var _applied_title_pixel_size: float = 0.0
## Renderers that need the camera pass: a far-small outline boost, or a visible name the layout does not own (instance id -> renderer).
## Everything else is left alone while the camera moves.
var _cam_work: Dictionary = {}
## Renderers whose label still has distance to cover toward its target (instance id -> renderer).
var _converging: Dictionary = {}
## Inputs polled cheaply every frame (see [method _poll_scene_name_inputs]).
var _name_selection_connected: bool = false
var _name_selected_dirty: bool = true
var _name_selected_ids: Dictionary = {}
var _name_always_ids: Dictionary = {}
var _name_always_hash: int = 0
var _name_always_new: Array = []
var _name_scene_sig: float = 0.0
var _name_hosted_count: int = -1
var _name_viz_count: int = -1
## Moving-camera bookkeeping: names without a slot that are in view (label id -> [viz, counted in a group]), and so on.
var _nm_waiting: Dictionary = {}
var _nm_fresh: Array = []
var _nm_cursor: int = 0
var _nm_entered: Array = []
var _nm_left: Array = []
var _nm_group_of: Dictionary = {}
var _nm_groups: Dictionary = {}
var _nm_plate_ids: Dictionary = {}
var _nm_last_placed: int = 0
## The names shown now, flattened for the per-frame follow pass: keys, areas, labels, slots, and the 8 world corners of
## each area's box (so a whole frame projects with one native transform). Rebuilt when the shown set or a box changes.
var _nm_follow_dirty: bool = true
var _nm_f_keys: Array = []
var _nm_f_vizs: Array = []
var _nm_f_slots: PackedInt32Array = PackedInt32Array()
var _nm_f_corners: PackedVector3Array = PackedVector3Array()
## Screen rects of the shown names, as placed by the last follow pass (used as occupied space for entrants).
var _nm_f_rects: Array = []
## Label id -> on-screen size per pixel of unit distance, and the same for group labels. Cached from the last measure.
var _name_size_units: Dictionary = {}
var _name_group_size_units: Dictionary = {}
var _name_prev_context_id: StringName = &""
## Label instance id -> { viz, label } for every title the layout currently owns (offset or hidden).
var _name_layout_active: Dictionary = {}
## Label instance id -> slot held last layout. Keeps a title where it is while that spot stays free.
var _name_layout_prev_slots: Dictionary = {}
## Group labels ("12 input areas"): one Label3D per group key, reused between layouts and freed with this view.
var _area_group_labels: Dictionary = {}
var _area_group_prev_slots: Dictionary = {}
var _name_title_pixel_size: float = 0.0
## Backtick or the inspector control is drawing every mapping in this scene.
var _connection_inspector_latched: bool = false
## Draws every area-to-area mapping line from a few MultiMesh instances. Owned by this scene.
var _mapping_renderer: Node3D = null
var _box_select = BoxSelectLib.new()
var _enter_key_latched: bool = false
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

func _ready() -> void:
	# Area names are laid out in _process from the drawn camera. The camera moves in its own _process (and the renderers lerp),
	# so run after every default-priority node: the name's world point then matches the camera that is drawn this frame.
	process_priority = AreaNameEntryMath.LAYOUT_PROCESS_PRIORITY
	_node_3D_root = $SubViewport/Center
	_mapping_renderer = MappingCurveRendererLib.new()
	_mapping_renderer.entries_provider = _collect_mapping_entries
	_node_3D_root.add_child(_mapping_renderer)
	_UI_layer_for_BM = $SubViewport/UI_Canvas/BM_UI
	# Keep SubViewport size in sync with container for consistent UI scaling.
	resized.connect(_update_subviewport_size)
	_update_subviewport_size()
	# Split/tab BMs often get 0 size until the parent SplitContainer lays out; refresh after the frame settles.
	call_deferred("_update_subviewport_size")
	
	# TODO check mode (PC)
	_pancake_cam = $SubViewport/Center/PancakeCam
	if _pancake_cam:
		if not _pancake_cam.current:
			_pancake_cam.current = true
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
	_stop_continuous_selected_neuron_firing(false)
	_disconnect_continuous_fire_timestep_signal()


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


func get_node_3d_root() -> Node3D:
	return _node_3D_root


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


func _activate_region_frame_click(
	region_frame: UI_BrainMonitor_BrainRegion3D,
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
) -> void:
	if region_frame == null or region_frame.representing_region == null:
		return
	if not bm_input_event.button_pressed:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	if bm_input_event.ctrl_pressed:
		if _pancake_cam:
			var region_aabb = _compute_region_frame_aabb(region_frame)
			if region_aabb.size != Vector3.ZERO and (region_aabb.size.x + region_aabb.size.y + region_aabb.size.z) > 0.01:
				_frame_camera_to_aabb(region_aabb)
			else:
				_pancake_cam.teleport_to_look_at_without_changing_angle(region_frame.global_position)
		return
	if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
		BV.UI.selection_system.clear_all_highlighted()
		BV.UI.selection_system.add_to_highlighted(region_frame.representing_region)
		BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)
	region_frame.handle_double_click()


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
		var aabb := _compute_world_aabb(region_frame)
		if _aabb_can_frame_camera(aabb):
			_frame_camera_to_aabb_with_padding(aabb, 1.1, 0.0)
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
func apply_standard_view(view_id: int) -> void:
	_on_camera_standard_view_requested(view_id)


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
	call_deferred("_update_all_cortical_area_label_positions_to_camera_edge")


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
		if not cache.cortical_id_remapped.is_connected(_on_cortical_id_remapped):
			cache.cortical_id_remapped.connect(_on_cortical_id_remapped)
		if not cache.cortical_areas_reloaded.is_connected(_on_cortical_areas_reloaded):
			cache.cortical_areas_reloaded.connect(_on_cortical_areas_reloaded)
		if not cache.brain_regions_reloaded.is_connected(_on_brain_regions_reloaded):
			cache.brain_regions_reloaded.connect(_on_brain_regions_reloaded)
		if not cache.classifiers_reloaded.is_connected(_on_cortical_areas_reloaded):
			cache.classifiers_reloaded.connect(_on_cortical_areas_reloaded)

	# Position camera to frame all 3D objects in this scene
	if _pancake_cam and region.contained_cortical_areas.size() > 0:
		await _auto_frame_camera_to_objects()
		# Optionally play startup intro (drop from sky + gentle zoom) on first setup
		if enable_startup_camera_intro:
			_startup_intro_center = _last_scene_center
			_play_startup_camera_intro()
	
	# Ensure cortical area labels are snapped to the camera-facing edge after initial camera framing.
	call_deferred("_update_all_cortical_area_label_positions_to_camera_edge")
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
	# Compute a level (horizontal) final orientation that faces the center in XZ only
	var horizontal_dir: Vector3 = Vector3(_startup_intro_center.x, final_pos.y, _startup_intro_center.z) - final_pos
	if horizontal_dir.length() < 0.001:
		# Fallback: use current forward flattened
		horizontal_dir = (-_pancake_cam.global_transform.basis.z)
		horizontal_dir.y = 0.0
	if horizontal_dir.length() > 0.001:
		horizontal_dir = horizontal_dir.normalized()
	var target_basis: Basis = Basis().looking_at(horizontal_dir, Vector3.UP)
	_intro_target_rot = target_basis.get_rotation_quaternion()
	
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
		_pancake_cam.position = final_pos
		_pancake_cam.quaternion = _intro_target_rot
		_pancake_cam.fov = final_fov
		_pancake_cam.movement_mode = _startup_prev_cam_mode
		_pancake_cam.allow_user_control = true
		call_deferred("_refresh_all_io_direction_indicators")
	)

func are_io_direction_indicators_allowed() -> bool:
	return (not _startup_intro_animating) and _io_indicator_suspend_depth == 0

func _push_io_indicator_suspend() -> void:
	_io_indicator_suspend_depth += 1
	# Clear active arrows immediately while refresh/rebuild is in flight.
	_refresh_all_io_direction_indicators()

func _release_io_indicator_suspend_after_settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_io_indicator_suspend_depth = maxi(0, _io_indicator_suspend_depth - 1)
	if _io_indicator_suspend_depth == 0:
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
	# Smoothly slerp rotation toward horizontal orientation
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
	if viz is UI_BrainMonitor_CorticalArea and is_instance_valid(viz):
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
	if _startup_intro_animating and _pancake_cam != null:
		_pancake_cam.look_at(_startup_intro_center, Vector3.UP)
	var has_preview := _manipulation_has_target()
	if _manipulation_active and (_manipulation_gizmo == null or not has_preview):
		_manipulation_active = false
	_emit_tab_hover_event()
	if _debug_large_mesh_scan_enabled:
		_debug_large_mesh_scan_seconds += delta
		if _debug_large_mesh_scan_seconds >= _debug_large_mesh_scan_interval:
			_debug_large_mesh_scan_seconds = 0.0
			_debug_log_large_meshes()
	
	
	# Keep area titles at the top-bar size; lay them out only when the view or the title set changed.
	_update_area_name_labels(delta)
	if _manipulation_active:
		_update_manipulation_gizmo_transform() # screen-constant size follows camera, viewport and UI scale
		_update_manipulation_position_label()
		var enter_down := Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER)
		if enter_down and not _enter_key_latched:
			_finish_manipulation_drag_and_confirm(true)
		_enter_key_latched = enter_down
	else:
		_enter_key_latched = false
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
		specs = _dedupe_mapping_count_specs(specs)
	_mapping_count_buttons_active = not specs.is_empty()
	_UI_layer_for_BM.sync_mapping_count_buttons(specs, _pancake_cam)


## True when mouse is over gizmo action handle (close/accept) or axis.
func _is_mouse_over_gizmo() -> bool:
	if not _manipulation_active or _manipulation_gizmo == null or _pancake_cam == null:
		return false
	var sv: SubViewport = $SubViewport as SubViewport
	if sv == null:
		return false
	var mouse_pos: Vector2 = sv.get_mouse_position()
	var ray_start: Vector3 = _pancake_cam.project_ray_origin(mouse_pos)
	var ray_end: Vector3 = ray_start + (_pancake_cam.project_ray_normal(mouse_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	var rq := PhysicsRayQueryParameters3D.new()
	rq.from = ray_start
	rq.to = ray_end
	if _raycast_close_handle(rq) != null:
		return true
	return not _raycast_gizmo(rq).is_empty()

## Raycast only against gizmo action-handle colliders (close/accept).
func _raycast_close_handle(ray_query: PhysicsRayQueryParameters3D) -> StaticBody3D:
	var close_query := PhysicsRayQueryParameters3D.new()
	close_query.from = ray_query.from
	close_query.to = ray_query.to
	close_query.collision_mask = UI_BrainMonitor_RuntimeTransformGizmo.CLOSE_LAYER
	close_query.collide_with_areas = false
	close_query.collide_with_bodies = true
	close_query.hit_from_inside = true
	var hit: Dictionary = _world_3D.direct_space_state.intersect_ray(close_query)
	if hit.is_empty():
		return null
	return hit[&"collider"] as StaticBody3D

func _get_gizmo_action_kind(hit_body: StaticBody3D) -> StringName:
	if hit_body == null or not hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
		return &""
	var kind: StringName = hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
	if kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE or kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
		return kind
	return &""

## Raycast only against gizmo (axes + close). Use when manipulation active so cortical areas/plates cannot block.
func _raycast_gizmo(ray_query: PhysicsRayQueryParameters3D) -> Dictionary:
	var gizmo_query := PhysicsRayQueryParameters3D.new()
	gizmo_query.from = ray_query.from
	gizmo_query.to = ray_query.to
	gizmo_query.collision_mask = UI_BrainMonitor_RuntimeTransformGizmo.GIZMO_AXIS_LAYER | UI_BrainMonitor_RuntimeTransformGizmo.CLOSE_LAYER
	gizmo_query.collide_with_areas = false
	gizmo_query.collide_with_bodies = true
	gizmo_query.hit_from_inside = true
	return _world_3D.direct_space_state.intersect_ray(gizmo_query)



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
		return
	
	# Ensure overlay exists before processing hover
	_ensure_ui_overlay()
	if _UI_layer_for_BM == null:
		print("⚠️ [TAB HOVER] No overlay found for tab %s" % name)
	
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
	_qc_last_mouse_entry_pos = sv.get_mouse_position()

func _on_container_mouse_exited() -> void:
	if _pancake_cam:
		_pancake_cam.set_mouse_hover_state(false)
	_is_mouse_hovering_viewport = false
	if BV != null and BV.UI != null:
		BV.UI.clear_active_hover_bm(self)
	# Reset bridge and entry tracking when leaving this viewport
	_clear_bridge_segment()
	_qc_last_mouse_entry_pos = Vector2.ZERO
	_cancel_box_select()
	# Root BM sits behind Circuit Builder; mouse_exited fires while the 3D view is still hovered.
	if BV == null or BV.UI == null or BV.UI.temp_root_bm != self:
		_hide_all_region_description_labels()
		if BV != null and BV.UI != null:
			BV.UI.end_live_voxel_inspector_hover(_UI_layer_for_BM)

func is_transform_manipulation_active() -> bool:
	return _manipulation_active


func cancel_transform_manipulation() -> void:
	if _manipulation_active:
		_cancel_manipulation()


func is_box_select_active() -> bool:
	return _box_select.is_active()


func cancel_box_select() -> void:
	_cancel_box_select()


func has_selected_neurons() -> bool:
	for area: UI_BrainMonitor_CorticalArea in _all_cortical_visualizations():
		if area != null and is_instance_valid(area) and not area.get_neuron_selection_states().is_empty():
			return true
	return false


func stop_continuous_selected_neuron_firing() -> void:
	_stop_continuous_selected_neuron_firing(false)


func _record_position_edit(edit: PositionEdit) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.record_position_edit(edit)


## Enter confirms an active move/resize. Escape is handled in UIManager: this container
## turns _unhandled_input off while the 3D view is focused, so Escape never arrived here
## after a voxel or cortical-area click.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
				if not _manipulation_active:
					return
				_finish_manipulation_drag_and_confirm(true)

func _create_world3d_with_environment() -> World3D:
	var new_world = World3D.new()
	
	# Try to copy environment from the main scene's viewport
	var main_viewport = get_viewport()
	if main_viewport and main_viewport.world_3d and main_viewport.world_3d.environment:
		new_world.environment = main_viewport.world_3d.environment
		return new_world
	
	# Fallback: Create basic environment if can't copy
	var environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.08, 0.11, 0.15, 1)  # Dark blue-black (slightly brighter)
	new_world.environment = environment
	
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


## World-space AABB of the object(s) being manipulated (anchor preview, region preview, group previews).
func _compute_manipulation_target_world_aabb() -> AABB:
	var have := false
	var merged := AABB()
	if _manipulation_preview != null and is_instance_valid(_manipulation_preview):
		var a := _compute_world_aabb(_manipulation_preview)
		if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
			merged = a if !have else merged.merge(a)
			have = true
	if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
		var ar := _compute_world_aabb(_manipulation_region_preview)
		if ar.size != Vector3.ZERO or !ar.position.is_equal_approx(Vector3.ZERO):
			merged = ar if !have else merged.merge(ar)
			have = true
	for gp in _manipulation_group_previews.values():
		if gp == null or not is_instance_valid(gp):
			continue
		var ag := _compute_world_aabb(gp)
		if ag.size != Vector3.ZERO or !ag.position.is_equal_approx(Vector3.ZERO):
			merged = ag if !have else merged.merge(ag)
			have = true
	return merged if have else AABB()


## During relocation/resize gizmo: preserve camera orientation; only push the camera back along the
## anchor-to-camera ray if the manipulation AABB no longer fits in the current frustum.
func _nudge_camera_distance_for_manipulation_if_needed() -> void:
	if _pancake_cam == null or not _manipulation_active:
		return
	var aabb := _compute_manipulation_target_world_aabb()
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center: Vector3 = aabb.get_center()
	var cam_pos: Vector3 = _pancake_cam.global_position
	var to_cam: Vector3 = cam_pos - center
	var len_sq: float = to_cam.length_squared()
	if len_sq < 1e-8:
		return
	var view_dir: Vector3 = to_cam.normalized()
	var cam_up: Vector3 = _pancake_cam.global_transform.basis.y.normalized()
	if absf(cam_up.dot(view_dir)) > 0.98:
		cam_up = Vector3.UP
		if absf(cam_up.dot(view_dir)) > 0.98:
			cam_up = Vector3.RIGHT
	var fov_used: float = _pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	var required: float = _compute_frame_distance_for_aabb_from_orientation(
		aabb, vfov_rad, hfov_rad, view_dir, cam_up
	)
	var current: float = sqrt(len_sq)
	# Small epsilon avoids jitter when already barely fits.
	if required <= current * 1.002:
		return
	_pancake_cam.global_position = center + view_dir * required


## During external preview relocation: reframe only when the manipulation target drifts near the
## viewport edge (within a margin) or behind the camera. Also pulls the camera back in when the
## target returns toward the scene center and the current framing has excess empty space.
func _reframe_if_manipulation_near_viewport_edge() -> void:
	if _pancake_cam == null or not _manipulation_active:
		return
	var aabb := _compute_manipulation_target_world_aabb()
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center := aabb.get_center()
	if _pancake_cam.is_position_behind(center):
		_auto_frame_camera_to_objects()
		return
	var screen_pos := _pancake_cam.unproject_position(center)
	var vp_size := _pancake_cam.get_viewport().get_visible_rect().size
	var margin_fraction := 0.15
	var min_x := vp_size.x * margin_fraction
	var max_x := vp_size.x * (1.0 - margin_fraction)
	var min_y := vp_size.y * margin_fraction
	var max_y := vp_size.y * (1.0 - margin_fraction)
	if screen_pos.x < min_x or screen_pos.x > max_x or screen_pos.y < min_y or screen_pos.y > max_y:
		_auto_frame_camera_to_objects()
		return
	# Preview is comfortably inside the viewport; check if camera is zoomed out more than needed
	# (from a prior edge-triggered reframe) and pull it back in using the full scene AABB.
	var scene_aabb := _compute_scene_aabb()
	var previews_aabb := _compute_previews_aabb()
	if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
		scene_aabb = previews_aabb if scene_aabb.size == Vector3.ZERO else scene_aabb.merge(previews_aabb)
	if scene_aabb.size == Vector3.ZERO or (scene_aabb.size.x + scene_aabb.size.y + scene_aabb.size.z) < 0.01:
		return
	var scene_center := scene_aabb.get_center()
	var cam_pos := _pancake_cam.global_position
	var to_cam := cam_pos - scene_center
	var len_sq := to_cam.length_squared()
	if len_sq < 1e-8:
		return
	var view_dir := to_cam.normalized()
	var cam_up := _pancake_cam.global_transform.basis.y.normalized()
	if absf(cam_up.dot(view_dir)) > 0.98:
		cam_up = Vector3.UP
		if absf(cam_up.dot(view_dir)) > 0.98:
			cam_up = Vector3.RIGHT
	var fov_used := _pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad := deg_to_rad(fov_used)
	var vp := _pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp.x / max(1.0, vp.y)
	var hfov_rad := 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	var required := _compute_frame_distance_for_aabb_from_orientation(
		scene_aabb, vfov_rad, hfov_rad, view_dir, cam_up
	)
	var current := sqrt(len_sq)
	if required > current * 1.002:
		# Need to zoom out to fit
		_pancake_cam.global_position = scene_center + view_dir * required
	elif current > required * 1.4:
		# Camera is significantly further than needed; ease in to reduce empty space
		var target_pos := scene_center + view_dir * required
		_pancake_cam.global_position = _pancake_cam.global_position.lerp(target_pos, 0.12)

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

## Label3D pixel_size that draws an area or region title at the Circuits / Inputs / Outputs font size.
## fixed_size titles grow with viewport height, so the world scale shrinks to hold that cap.
func _title_pixel_size_matching_top_bar(viewport: Viewport) -> float:
	if viewport == null:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var height: float = float(viewport.size.y)
	if height <= 1.0:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var header_px: float = SceneLabel3DLib.TOP_BAR_HEADER_FONT_PX
	if BV != null and BV.UI != null and BV.UI.loaded_theme != null:
		var theme: Theme = BV.UI.loaded_theme
		if theme.has_font_size(&"font_size", &"Label_Header"):
			header_px = float(theme.get_font_size(&"font_size", &"Label_Header"))
	var fov_deg: float = SceneLabel3DLib.REFERENCE_VERTICAL_FOV_DEG
	var keep_height: bool = true
	if _pancake_cam != null:
		fov_deg = _pancake_cam.fov
		keep_height = _pancake_cam.keep_aspect == Camera3D.KEEP_HEIGHT
	var aspect: float = float(viewport.size.x) / height
	var vertical_fov: float = SceneLabel3DLib.vertical_fov_degrees(fov_deg, keep_height, aspect)
	var visual_scale: float = SceneLabel3DLib.visual_scale_for_screen_px(header_px, vertical_fov, height)
	if visual_scale <= 0.0:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	return visual_scale / float(SceneLabel3DLib.FONT_SIZE)



## Scene camera tick plus the area-name layout. Runs once per frame, after the camera has moved (process priority).
##
## What it does each frame, in order:
## 1. Compares a camera key (camera transform, projection, viewport size, title font size). Any change is a move: the user,
##    the intro, auto-frame, a CameraShot animation and a single direct write all count. Nothing here relies on camera_user_moved.
## 2. On a move, or for areas whose own inputs changed, runs the per-area camera work (the renderers' far-small outline
##    boost and the label target of labels the layout does not own), then steps the labels that are still converging.
## 3. Names. While the camera is still, a full layout runs when an input changed (see [method on_area_layout_inputs_changed]
##    and [method _poll_scene_name_inputs]). While it moves, shown names stay where they are (their world point follows
##    their area), names for areas entering the view are added where they fit, and the full layout runs once
##    [constant NAME_STOP_DELAY_MSEC] after the camera stops.
## This function never writes [member Label3D.visible]. The cortical area does, from should_show and layout_hidden.
func _update_area_name_labels(delta: float = 0.0) -> void:
	if _pancake_cam == null or not _pancake_cam.current:
		return
	if not is_visible_in_tree():
		_name_tick_hidden = true
		return
	var viewport := _pancake_cam.get_viewport()
	if viewport == null:
		return
	var now_msec: int = Time.get_ticks_msec()
	if _name_tick_hidden:
		# Shown again after being hidden: nothing was tracked meanwhile, so redo everything once.
		_name_tick_hidden = false
		_cam_key_valid = false
		_geo_full_dirty = true
		_name_layout_dirty = true
	_connect_name_selection_signals()
	_notify_area_name_inputs_changed(_mouse_context_cortical_id)
	var title_pixel_size := _title_pixel_size_matching_top_bar(viewport)
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var key := _camera_key(vp_size, title_pixel_size)
	var cam_moved: bool = (not _cam_key_valid) or key != _cam_key
	if cam_moved:
		_cam_key = key
		_cam_key_valid = true
		_cam_last_move_msec = now_msec
		_cam_moving = true
	elif _cam_moving and now_msec - _cam_last_move_msec >= NAME_STOP_DELAY_MSEC:
		_cam_moving = false
		_name_layout_dirty = true # one full layout once the camera has stopped
	_name_title_pixel_size = title_pixel_size
	if _geo_full_dirty:
		_rebuild_name_geometry()
	var geo_changed: bool = _refresh_dirty_name_geometry()
	_poll_scene_name_inputs(title_pixel_size)
	if cam_moved or _geo_rebuilt:
		_geo_rebuilt = false
		_camera_pass_all(title_pixel_size, vp_size)
	elif geo_changed:
		_camera_pass_dirty(vp_size)
	_step_converging_labels(delta)
	if _cam_moving and _name_layout_ran:
		_moving_names_step(viewport, vp_size)
	elif _name_layout_dirty:
		_name_layout_dirty = false
		_run_full_name_layout(viewport)


## Cheap per-frame key of everything the on-screen size and place of a name depends on, besides the areas themselves.
func _camera_key(vp_size: Vector2, title_pixel_size: float) -> PackedFloat64Array:
	var key := PackedFloat64Array()
	var xf: Transform3D = _pancake_cam.global_transform
	for v in [xf.origin, xf.basis.x, xf.basis.y, xf.basis.z]:
		key.append(v.x)
		key.append(v.y)
		key.append(v.z)
	key.append_array(PackedFloat64Array([
		float(_pancake_cam.projection), _pancake_cam.fov, _pancake_cam.size, float(_pancake_cam.keep_aspect),
		vp_size.x, vp_size.y, title_pixel_size,
	]))
	return key


#region Area geometry cache
## Called by a cortical area when an input of the name layout changed: its body moved or resized, its title text changed,
## a focus arrow holds or released its title, or its label went back to the renderer rule.
## Only this area is re-read; the full layout waits for the camera to be still.
func on_area_layout_inputs_changed(viz: UI_BrainMonitor_CorticalArea) -> void:
	if viz == null:
		return
	_geo_dirty[viz.get_instance_id()] = viz
	if not _in_name_layout:
		_name_layout_dirty = true


## Rebuilds the cache of every area drawn here (the scene's own, the Outputs-plate copies and those hosted on region plates).
func _rebuild_name_geometry() -> void:
	_geo_full_dirty = false
	_geo_dirty.clear()
	var seen: Dictionary = {}
	var vizs: Array = []
	for viz in _all_cortical_visualizations():
		if viz != null and is_instance_valid(viz) and not seen.has(viz.get_instance_id()):
			seen[viz.get_instance_id()] = true
			vizs.append(viz)
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz == null or not is_instance_valid(region_viz) or region_viz.get("_cortical_area_visualizations") == null:
			continue
		for cortical_viz in region_viz._cortical_area_visualizations.values():
			if cortical_viz != null and is_instance_valid(cortical_viz) and not seen.has(cortical_viz.get_instance_id()):
				seen[cortical_viz.get_instance_id()] = true
				vizs.append(cortical_viz)
	_geo_vizs = vizs
	_cam_work.clear()
	_applied_title_pixel_size = 0.0 # new areas start at the default title size: the next camera pass writes it to all
	_geo_rebuilt = true
	_geo_index.clear()
	var n: int = vizs.size()
	_geo_center.resize(n)
	_geo_radius.resize(n)
	_geo_has_title.resize(n)
	_geo_in_view.resize(n)
	_geo_in_view.fill(0)
	for i in range(n):
		_geo_index[(vizs[i] as Object).get_instance_id()] = i
		_read_name_geometry(i)
	_name_layout_dirty = true
	_nm_reset_waiting()


## Reads one area's centre, bounding radius and whether it has a title into the cache.
func _read_name_geometry(i: int) -> void:
	var viz: UI_BrainMonitor_CorticalArea = _geo_vizs[i] # valid: the cache was just built, or the area just reported a change
	var box: AABB = viz.get_volume_world_aabb()
	_geo_center[i] = box.get_center()
	_geo_radius[i] = box.size.length() * 0.5
	var label: Label3D = viz.get_area_name_label()
	_geo_has_title[i] = 1 if (label != null and label.text != "" and UI_BrainMonitor_CorticalArea.friendly_name_label_should_show(viz.cortical_area)) else 0
	_register_camera_work(viz)


## Puts each of the area's renderers in the camera-work set, or takes it out, by what it needs now.
func _register_camera_work(viz: UI_BrainMonitor_CorticalArea) -> void:
	var dda: Variant = viz._dda_renderer
	if dda != null:
		_register_renderer_camera_work(dda)
	var dp: Variant = viz._directpoints_renderer
	if dp != null:
		_register_renderer_camera_work(dp)


func _register_renderer_camera_work(renderer: Object) -> void:
	var id: int = renderer.get_instance_id()
	if renderer.bv_camera_work_needed():
		_cam_work[id] = renderer
	else:
		_cam_work.erase(id)


## Re-reads the areas that reported a change. An area the cache does not know yet means the set changed: rebuild.
## Returns true when any area was re-read (the camera pass then refreshes just those).
func _refresh_dirty_name_geometry() -> bool:
	if _geo_dirty.is_empty():
		return false
	if _geo_full_dirty:
		return true
	_geo_refreshed.clear()
	for id in _geo_dirty.keys():
		var viz: Variant = _geo_dirty[id]
		if viz == null or not is_instance_valid(viz):
			continue
		if not _geo_index.has(id):
			_geo_full_dirty = true
			_geo_dirty.clear()
			_rebuild_name_geometry()
			return true
		var i: int = _geo_index[id]
		_read_name_geometry(i)
		_geo_refreshed.append(viz)
		_nm_follow_dirty = true
	_geo_dirty.clear()
	return not _geo_refreshed.is_empty()


## True once for each cortical area added, removed or re-hosted: the cache is rebuilt at the next tick.
func _mark_name_geometry_membership_changed() -> void:
	_geo_full_dirty = true
	_name_layout_dirty = true
	_nm_follow_dirty = true
#endregion


#region Camera pass
## Camera work for the areas that need it, and the title size for every area when it moved (a FOV tween or a new view size).
func _camera_pass_all(title_pixel_size: float, vp_size: Vector2) -> void:
	var cam_pos: Vector3 = _pancake_cam.global_position
	var apply_pixel_size: bool = title_pixel_size > 0.0 and (_applied_title_pixel_size <= 0.0 or absf(title_pixel_size - _applied_title_pixel_size) / _applied_title_pixel_size > 0.02)
	if apply_pixel_size:
		_applied_title_pixel_size = title_pixel_size
		for viz in _geo_vizs:
			if viz != null and is_instance_valid(viz):
				_apply_title_pixel_size(viz, title_pixel_size)
		_apply_region_title_pixel_size(title_pixel_size)
	for id in _cam_work.keys():
		var renderer: Variant = _cam_work[id]
		if renderer == null or not is_instance_valid(renderer):
			_cam_work.erase(id)
			continue
		if renderer.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[id] = renderer


## Camera work for just the areas whose inputs changed.
func _camera_pass_dirty(vp_size: Vector2) -> void:
	var cam_pos: Vector3 = _pancake_cam.global_position
	for viz in _geo_refreshed:
		if viz == null or not is_instance_valid(viz):
			continue
		_apply_title_pixel_size(viz, _name_title_pixel_size)
		var dda: Variant = viz._dda_renderer
		if dda != null and dda.bv_camera_work_needed() and dda.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[dda.get_instance_id()] = dda
		var dp: Variant = viz._directpoints_renderer
		if dp != null and dp.bv_camera_work_needed() and dp.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[dp.get_instance_id()] = dp


## Keeps one area's title at the top-bar size, skipping sub-2% changes so a FOV tween does not rebuild every title mesh each frame.
func _apply_title_pixel_size(viz: UI_BrainMonitor_CorticalArea, title_pixel_size: float) -> void:
	if title_pixel_size <= 0.0:
		return
	var dda: Variant = viz._dda_renderer
	if dda != null:
		_set_label_pixel_size(dda._friendly_name_label, title_pixel_size)
	var dp: Variant = viz._directpoints_renderer
	if dp != null:
		_set_label_pixel_size(dp._friendly_name_label, title_pixel_size)


func _set_label_pixel_size(label: Label3D, title_pixel_size: float) -> void:
	if label == null or label.text == "":
		return
	var current: float = label.pixel_size
	if current <= 0.0 or absf(current - title_pixel_size) / current > 0.02:
		label.pixel_size = title_pixel_size


## One smoothing step for each label still converging on its target. A label drops out of the set once it has arrived.
func _step_converging_labels(delta: float) -> void:
	if _converging.is_empty():
		return
	for id in _converging.keys():
		var renderer: Variant = _converging[id]
		if renderer == null or not is_instance_valid(renderer) or not renderer.bv_step_label_lerp(delta):
			_converging.erase(id)


func _apply_region_title_pixel_size(title_pixel_size: float) -> void:
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("apply_region_title_pixel_size"):
			region_viz.apply_region_title_pixel_size(title_pixel_size)
#endregion


#region Scene-level layout inputs
## Hooks the selection system once: a selection change is an input of the name layout.
func _connect_name_selection_signals() -> void:
	if _name_selection_connected or BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	_name_selection_connected = true
	var sel = BV.UI.selection_system
	sel.highlighted_cortical_area_added.connect(_on_name_selection_changed)
	sel.highlighted_cortical_area_removed.connect(_on_name_selection_changed)
	_name_selected_dirty = true


func _on_name_selection_changed(_area: AbstractCorticalArea) -> void:
	_name_selected_dirty = true


## Selected cortical ids, rebuilt only after a selection change.
func _selected_area_name_ids_cached() -> Dictionary:
	if _name_selected_dirty:
		_name_selected_dirty = false
		_name_selected_ids = _selected_area_name_ids()
	return _name_selected_ids


## Inputs that are not a single area's: the mouse-context id, pointer hover, selection, plate visibility, region titles,
## the region and hosted-area set. Each has a cheap per-frame compare (a few values; the region loop is per region, not per
## area), so there is no per-area scan. A change marks the full layout dirty, or, while the camera moves, changes only
## the affected names (see [method _moving_names_step]).
func _poll_scene_name_inputs(title_pixel_size: float) -> void:
	var always_ids: Dictionary = {}
	for id in _real_hover_area_ids().keys():
		always_ids[id] = true
	if _mouse_context_cortical_id != &"":
		always_ids[_mouse_context_cortical_id] = true
	for id in _selected_area_name_ids_cached().keys():
		always_ids[id] = true
	if always_ids.hash() != _name_always_hash or always_ids.size() != _name_always_ids.size():
		_name_always_new = []
		for id in always_ids.keys():
			if not _name_always_ids.has(id):
				_name_always_new.append(id)
		_name_always_ids = always_ids
		_name_always_hash = always_ids.hash()
		if not _cam_moving:
			_name_layout_dirty = true
	# Plate visibility, and the region frames: titles and the set of areas they host.
	var sig: float = (1.0 if (_core_cluster_plate != null and is_instance_valid(_core_cluster_plate) and _core_cluster_plate.visible) else 0.0)
	sig += (2.0 if (_modulator_plate != null and is_instance_valid(_modulator_plate) and _modulator_plate.visible) else 0.0)
	var hosted: int = 0
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz == null or not is_instance_valid(region_viz):
			continue
		var region_label: Variant = region_viz.get("_region_name_label")
		if region_label is Label3D and is_instance_valid(region_label):
			var rl := region_label as Label3D
			sig += rl.global_position.dot(Vector3(2.3, 1.1, 5.9)) + float(rl.text.hash() % 997) + (1.0 if rl.visible else 0.0)
		if region_viz.get("_cortical_area_visualizations") != null:
			hosted += region_viz._cortical_area_visualizations.size()
	if hosted != _name_hosted_count:
		_name_hosted_count = hosted
		_geo_full_dirty = true
	var viz_count: int = _cortical_visualizations_by_ID.size() + _cortical_visualization_twins_by_ID.size() + _brain_region_visualizations_by_ID.size()
	if viz_count != _name_viz_count:
		_name_viz_count = viz_count
		_geo_full_dirty = true
	if sig != _name_scene_sig:
		_name_scene_sig = sig
		_name_layout_dirty = true
#endregion


#region Full layout
## The full layout over every area that has a title. Runs when the camera is still and an input changed, once
## [constant NAME_STOP_DELAY_MSEC] after the camera stops, and the first time there is anything to lay out.
func _run_full_name_layout(viewport: Viewport) -> void:
	var candidates: Array = []
	for i in range(_geo_vizs.size()):
		if _geo_has_title[i] == 1:
			var viz: Variant = _geo_vizs[i]
			if viz != null and is_instance_valid(viz):
				candidates.append(viz)
	_name_always_new = []
	_in_name_layout = true
	_layout_area_name_labels(candidates, viewport)
	_in_name_layout = false
	_name_layout_ran = true
	_nm_follow_dirty = true
	_nm_sync_after_layout(viewport.get_visible_rect().size)
#endregion


#region Names while the camera moves
## Forgets the moving-camera bookkeeping (the cache was rebuilt, so every index changed).
func _nm_reset_waiting() -> void:
	_nm_waiting.clear()
	_nm_fresh.clear()
	_nm_group_of.clear()
	_nm_cursor = 0


## After a full layout: which areas count as in view, which of them have no name (they wait to be retried), and which
## group each waiting area is counted in. Entering and leaving are then tracked against this.
func _nm_sync_after_layout(vp_size: Vector2) -> void:
	_nm_update_in_view(vp_size, true)
	_nm_waiting.clear()
	_nm_fresh.clear()
	_nm_group_of.clear()
	for gkey in _nm_groups.keys():
		for member in (_nm_groups[gkey]["members"] as Dictionary).keys():
			_nm_group_of[member] = gkey
	for i in range(_geo_vizs.size()):
		if _geo_has_title[i] == 0 or _geo_in_view[i] == 0:
			continue
		var viz_v: Variant = _geo_vizs[i]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_v
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _name_layout_prev_slots.has(key):
			continue
		_nm_waiting[key] = [viz, _nm_group_of.has(key)]


## Conservative in-view test for every titled area, in bulk: the bounding sphere (centre plus radius) against the viewport.
## An area enters on touching the view and leaves only when clear of it by [constant NAME_VIEW_LEAVE_MARGIN_PX], so one
## sitting on the edge does not flicker. With [param reset] the flags are rewritten from scratch (after a full layout).
## Fills [member _nm_entered] and [member _nm_left] with geometry indices.
func _nm_update_in_view(vp_size: Vector2, reset: bool = false) -> void:
	_nm_entered.clear()
	_nm_left.clear()
	var cam: Camera3D = _pancake_cam
	var ortho: bool = cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var focal: float = AreaNameEntryMath.view_focal_px(ortho, cam.fov, cam.size, cam.keep_aspect == Camera3D.KEEP_HEIGHT, vp_size)
	AreaNameEntryMath.update_in_view(cam.global_transform.affine_inverse(), cam.near, ortho, focal, vp_size, _geo_center, _geo_radius, _geo_has_title, _geo_in_view, NAME_VIEW_LEAVE_MARGIN_PX, reset, _nm_entered, _nm_left)


## One frame of names while the camera moves. Shown names keep their state and follow their areas (their world point is
## pinned). Names for areas that enter the view, and the on-screen ones that were crowded out, are tried with add-only placement.
func _moving_names_step(viewport: Viewport, vp_size: Vector2) -> void:
	var cam: Camera3D = _pancake_cam
	var waiting_changed: bool = false
	_nm_update_in_view(vp_size)
	for i in _nm_left:
		var viz_left: Variant = _geo_vizs[i]
		if viz_left == null or not is_instance_valid(viz_left):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_left
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _nm_waiting.erase(key):
			waiting_changed = true
		if _name_layout_prev_slots.erase(key):
			# Clear of the view: hide it like the full layout does for an area outside the view.
			viz.set_layout_hidden(true)
			viz.clear_name_layout_target()
			_nm_follow_dirty = true
	for i in _nm_entered:
		var viz_in: Variant = _geo_vizs[i]
		if viz_in == null or not is_instance_valid(viz_in):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_in
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _name_layout_prev_slots.has(key) or _nm_waiting.has(key):
			continue
		_nm_waiting[key] = [viz, false]
		_nm_fresh.append(key)
		_nm_group_of[key] = _nm_group_key_for(viz)
	# Shown names follow their areas: each frame they are put at the same slot of the area's new screen rect.
	_nm_follow_shown(cam, vp_size)
	# Hover, selection and the inspector latch: only the affected names change now; the rest waits for the stop.
	if not _name_always_new.is_empty():
		var unit_px: float = _fixed_size_unit_px(cam, vp_size)
		for id in _name_always_new:
			var always_viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(id))
			if always_viz != null:
				if _force_show_name_moving(always_viz, cam, vp_size, unit_px):
					waiting_changed = true
		_name_always_new = []
	var placed_any: bool = false
	if not _nm_waiting.is_empty():
		var tried: Dictionary = _nm_try_waiting(cam, vp_size)
		if tried["placed"] > 0 or tried["counted_changed"]:
			waiting_changed = true
		placed_any = tried["placed"] > 0
	if waiting_changed or placed_any:
		_nm_update_group_counts()


## A name's size in pixels per (label pixel size x unit distance pixels). Pixel size shrinks as unit_px grows, so a title keeps
## its size on screen; storing it this way keeps it right if the title size changes while the camera moves.
static func _size_px_to_units(size_px: Vector2, pixel_size: float, unit_px: float) -> Vector2:
	return size_px / maxf(pixel_size * unit_px, 0.000001)


## Rebuilds the flat arrays the follow pass reads.
func _nm_rebuild_follow() -> void:
	_nm_follow_dirty = false
	_nm_f_keys.clear()
	_nm_f_vizs.clear()
	var slots := PackedInt32Array()
	var corners := PackedVector3Array()
	for key in _name_layout_prev_slots.keys():
		var info: Variant = _name_layout_active.get(key)
		if info == null or not _name_size_units.has(key):
			continue
		var viz_v: Variant = info["viz"]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var box: AABB = (viz_v as UI_BrainMonitor_CorticalArea).get_volume_world_aabb()
		if box.size == Vector3.ZERO:
			continue
		_nm_f_keys.append(key)
		_nm_f_vizs.append(viz_v)
		slots.append(int(_name_layout_prev_slots[key]))
		for c in range(8):
			corners.append(box.get_endpoint(c))
	_nm_f_slots = slots
	_nm_f_corners = corners


## Puts every shown name at its slot of its area's screen rect for this frame's camera, so names follow their areas exactly
## (the same slot, gap and viewport clipping as the full layout, so the stop layout does not move them). All the boxes'
## corners go through one native transform. A box that crosses the near plane is measured exactly instead.
func _nm_follow_shown(cam: Camera3D, vp_size: Vector2) -> void:
	if _nm_follow_dirty:
		_nm_rebuild_follow()
	_nm_f_rects = []
	var n: int = _nm_f_keys.size()
	if n == 0:
		return
	var unit_px: float = _fixed_size_unit_px(cam, vp_size)
	var cs: PackedVector3Array = cam.global_transform.affine_inverse() * _nm_f_corners
	var near_z: float = cam.near + AreaNameEntryMath.NEAR_EPSILON
	var ortho: bool = cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var keep_height: bool = cam.keep_aspect == Camera3D.KEEP_HEIGHT
	var hx: float = vp_size.x * 0.5
	var hy: float = vp_size.y * 0.5
	var focal: float = AreaNameEntryMath.view_focal_px(ortho, cam.fov, cam.size, keep_height, vp_size)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var gap: float = AreaNameLabelLayout.GAP_PX
	for k in range(n):
		var viz_v: Variant = _nm_f_vizs[k]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_v
		var key: int = _nm_f_keys[k]
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var size_px: Vector2 = (_name_size_units[key] as Vector2) * (label.pixel_size * unit_px)
		var base: int = k * 8
		var min_x: float = INF
		var min_y: float = INF
		var max_x: float = -INF
		var max_y: float = -INF
		var min_depth: float = INF
		var crossing: bool = false
		for j in range(8):
			var c: Vector3 = cs[base + j]
			var depth: float = -c.z
			if depth < near_z:
				crossing = true
				break
			min_depth = minf(min_depth, depth)
			var sx: float
			var sy: float
			if ortho:
				sx = hx + c.x * focal
				sy = hy - c.y * focal
			else:
				var inv_d: float = focal / depth
				sx = hx + c.x * inv_d
				sy = hy - c.y * inv_d
			min_x = minf(min_x, sx)
			max_x = maxf(max_x, sx)
			min_y = minf(min_y, sy)
			max_y = maxf(max_y, sy)
		var anchor: Rect2
		var depth_used: float
		if crossing:
			var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.get_volume_world_aabb())
			if m["unplaced"] or not m["on_screen"]:
				continue
			anchor = m["anchor_rect_px"]
			depth_used = float(m["depth"])
			size_px = m["label_size_px"]
		else:
			anchor = Rect2(min_x, min_y, max_x - min_x, max_y - min_y).intersection(vp_rect)
			if anchor.size.x <= 0.0 or anchor.size.y <= 0.0:
				continue # outside the view; the leave test hides it once it is clear of the margin
			depth_used = min_depth
		var slot_center := Vector2(anchor.get_center().x, anchor.end.y + gap + size_px.y * 0.5)
		if _nm_f_slots[k] == AreaNameLabelLayout.SLOT_ABOVE:
			slot_center.y = anchor.position.y - gap - size_px.y * 0.5
		viz.set_name_layout_target(cam.project_position(slot_center, maxf(depth_used, near_z)))
		_nm_f_rects.append(Rect2(slot_center - size_px * 0.5, size_px))


## Hovered, selected or context area while the camera moves: its name is never hidden. Puts it in its default slot now.
## Returns true when it was waiting (so its group count changes).
func _force_show_name_moving(viz: UI_BrainMonitor_CorticalArea, cam: Camera3D, vp_size: Vector2, unit_px: float) -> bool:
	var label: Label3D = viz.get_area_name_label()
	if label == null or label.text == "":
		return false
	var key: int = label.get_instance_id()
	if _name_layout_prev_slots.has(key):
		viz.set_layout_hidden(false)
		return false
	var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.get_volume_world_aabb())
	if m["unplaced"] or not m["on_screen"]:
		return false
	viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, m["default_center_px"], float(m["depth"])))
	if label.offset != Vector2.ZERO:
		label.offset = Vector2.ZERO
	viz.set_layout_hidden(false)
	_name_layout_active[key] = {"viz": viz, "label": label}
	_name_layout_prev_slots[key] = AreaNameLabelLayout.SLOT_BELOW
	_name_size_units[key] = _size_px_to_units(m["label_size_px"], label.pixel_size, unit_px)
	_nm_follow_dirty = true
	return _nm_waiting.erase(key)


## Tries up to [constant NAME_ENTRANT_EXAMINE_CAP] waiting names (newly entered first, then the rest in turn) with add-only
## placement against everything shown now. At most [constant NAME_ENTRANT_PLACEMENT_CAP] are placed; the others stay waiting
## and are offered again on a later frame. Returns { "placed": int, "counted_changed": bool }.
func _nm_try_waiting(cam: Camera3D, vp_size: Vector2) -> Dictionary:
	var result := {"placed": 0, "counted_changed": false}
	var unit_px: float = _fixed_size_unit_px(cam, vp_size)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var picks: Array = []
	var picked: Dictionary = {}
	while not _nm_fresh.is_empty() and picks.size() < NAME_ENTRANT_EXAMINE_CAP:
		var fresh_key: int = _nm_fresh.pop_front()
		if _nm_waiting.has(fresh_key) and not picked.has(fresh_key):
			picks.append(fresh_key)
			picked[fresh_key] = true
	if picks.size() < NAME_ENTRANT_EXAMINE_CAP:
		var all_keys: Array = _nm_waiting.keys()
		var total: int = all_keys.size()
		if _nm_cursor >= total:
			_nm_cursor = 0
		var steps: int = mini(total, NAME_ENTRANT_EXAMINE_CAP - picks.size())
		for s in range(steps):
			var k: int = all_keys[(_nm_cursor + s) % total]
			if not picked.has(k):
				picks.append(k)
				picked[k] = true
		_nm_cursor = (_nm_cursor + steps) % maxi(total, 1)
	var entrants: Array = []
	var measured: Dictionary = {}
	for key in picks:
		var wait: Array = _nm_waiting[key]
		var viz: Variant = wait[0]
		if viz == null or not is_instance_valid(viz):
			_nm_waiting.erase(key)
			continue
		var label: Label3D = viz.get_area_name_label()
		if label == null or label.text == "":
			_nm_waiting.erase(key)
			continue
		var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.get_volume_world_aabb())
		var counted: bool = not m["unplaced"] and m["on_screen"]
		if counted != wait[1]:
			wait[1] = counted
			result["counted_changed"] = true
		if not counted:
			continue
		var priority: int = AreaNameLabelLayout.PRIORITY_OTHER
		if _name_always_ids.has(viz.cortical_area.cortical_ID):
			priority = AreaNameLabelLayout.PRIORITY_ALWAYS
		elif viz.focus_indicator_holds_title:
			priority = AreaNameLabelLayout.PRIORITY_HELD
		elif viz.seconds_since_last_firing() < AREA_NAME_FIRING_WINDOW_SEC:
			priority = AreaNameLabelLayout.PRIORITY_FIRING
		entrants.append({
			"key": key,
			"anchor_rect_px": m["anchor_rect_px"],
			"default_center_px": m["default_center_px"],
			"label_size_px": m["label_size_px"],
			"priority": priority,
			"depth": m["depth"],
			"prev_slot": AreaNameLabelLayout.SLOT_NONE,
		})
		measured[key] = {"viz": viz, "label": label, "m": m}
	if entrants.is_empty():
		return result
	var placed: Dictionary = AreaNameLabelLayout.place_additions(entrants, _nm_occupied_rects(cam, vp_size, unit_px), vp_rect, NAME_ENTRANT_PLACEMENT_CAP)
	_nm_last_placed = int(placed["placed"])
	var names: Dictionary = placed["names"]
	for key in names.keys():
		var pr: Dictionary = names[key]
		if not pr["visible"]:
			continue
		var info: Dictionary = measured[key]
		var viz: UI_BrainMonitor_CorticalArea = info["viz"]
		var label: Label3D = info["label"]
		var m: Dictionary = info["m"]
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (pr["offset_px"] as Vector2)
		viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, slot_center, float(m["depth"])))
		if label.offset != Vector2.ZERO:
			label.offset = Vector2.ZERO
		viz.set_layout_hidden(false)
		_name_layout_active[key] = {"viz": viz, "label": label}
		_name_layout_prev_slots[key] = pr["slot"]
		_name_size_units[key] = _size_px_to_units(m["label_size_px"], label.pixel_size, unit_px)
		_nm_waiting.erase(key)
		result["placed"] += 1
		_nm_follow_dirty = true
	# Entrants not tried because of the placement cap go to the front of the next frame.
	for carried_key in placed["carried"]:
		if _nm_waiting.has(carried_key):
			_nm_fresh.push_front(carried_key)
	return result


## Screen rects of what is shown now: names, group labels and region titles, projected from where they are drawn this frame
## with their cached pixel sizes (no text measuring).
func _nm_occupied_rects(cam: Camera3D, vp_size: Vector2, unit_px: float) -> Array:
	var rects: Array = _nm_f_rects.duplicate()
	for gkey in _area_group_prev_slots.keys():
		var glabel_v: Variant = _area_group_labels.get(gkey)
		if glabel_v == null or not is_instance_valid(glabel_v) or not _name_group_size_units.has(gkey):
			continue
		var glabel := glabel_v as Label3D
		if not glabel.visible or cam.is_position_behind(glabel.global_position):
			continue
		var gsize: Vector2 = (_name_group_size_units[gkey] as Vector2) * (_name_title_pixel_size * unit_px)
		rects.append(Rect2(cam.unproject_position(glabel.global_position) - gsize * 0.5, gsize))
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_region_title_screen_rect"):
			var title_rect: Rect2 = region_viz.get_region_title_screen_rect(cam)
			if title_rect.size != Vector2.ZERO:
				rects.append(title_rect)
	return rects


## The group an entering area would be counted in, or "" when its (kind, container) has no group label. Free areas have no
## group while the camera moves: clusters are regrouped only by the full layout.
func _nm_group_key_for(viz: UI_BrainMonitor_CorticalArea) -> String:
	var container: int = _area_name_container(viz, _nm_plate_ids)
	if container == AreaNameLabelLayout.FREE_CONTAINER:
		return ""
	var gkey: String = AreaNameLabelLayout.group_key(_area_name_group_kind(viz), container)
	return gkey if _nm_groups.has(gkey) else ""


## Group labels keep live counts while the camera moves: the names waiting in each group. A group with none left hides.
func _nm_update_group_counts() -> void:
	var counts: Dictionary = {}
	for key in _nm_waiting.keys():
		var wait: Array = _nm_waiting[key]
		if not wait[1]:
			continue
		var gkey: String = String(_nm_group_of.get(key, ""))
		if gkey != "":
			counts[gkey] = int(counts.get(gkey, 0)) + 1
	for gkey in _nm_groups.keys():
		var label_v: Variant = _area_group_labels.get(gkey)
		if label_v == null or not is_instance_valid(label_v):
			continue
		var label := label_v as Label3D
		var n: int = int(counts.get(gkey, 0))
		if n > 0:
			var text: String = AreaNameLabelLayout.group_text(int(_nm_groups[gkey]["kind"]), n)
			if label.text != text:
				label.text = text
		AreaNameLabelVisibility.fade_label(label, n > 0)
#endregion


## The area is the only writer of label.visible. When the mouse-context id changes, tell the affected areas to re-run it.
func _notify_area_name_inputs_changed(ctx_id: StringName) -> void:
	var targets: Dictionary = AreaNameLabelVisibility.refresh_targets(_name_prev_context_id, ctx_id)
	_name_prev_context_id = ctx_id
	if (targets["ids"] as Array).is_empty():
		return
	var vizs: Array = _all_cortical_visualizations()
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.get("_cortical_area_visualizations") != null:
			vizs.append_array(region_viz._cortical_area_visualizations.values())
	for viz in vizs:
		if viz == null or not is_instance_valid(viz) or viz.cortical_area == null:
			continue
		if (targets["ids"] as Array).has(viz.cortical_area.cortical_ID):
			viz.refresh_area_name_visibility()



## Screen pixels one world unit spans at "unit distance" for a fixed-size label.
## Godot draws fixed-size labels as if 1 unit from a perspective camera; orthographic uses the 90 degree equivalent.
func _fixed_size_unit_px(cam: Camera3D, viewport_size: Vector2) -> float:
	return AreaNameEntryMath.fixed_size_unit_px(cam, viewport_size)


## Screen rect of a world box; empty when the whole box is behind the camera.
func _project_world_aabb_rect(cam: Camera3D, box: AABB) -> Rect2:
	return AreaNameEntryMath.project_world_aabb_rect(cam, box)


## Cortical ids under the real pointer. [member _previously_moused_over_volumes] only holds what the pointer is over;
## the Connection Inspector latch sets the hover flag on every area but never touches this list.
func _real_hover_area_ids() -> Dictionary:
	var ids: Dictionary = {}
	for volume in _previously_moused_over_volumes:
		if volume != null and is_instance_valid(volume) and volume.cortical_area != null:
			ids[volume.cortical_area.cortical_ID] = true
	return ids


## ALWAYS priority (the name is never hidden): real pointer hover, the bottom-line context area, or a selected area.
func _area_name_is_always(area_id: StringName, hovered_ids: Dictionary, selected_ids: Dictionary) -> bool:
	return AreaNameLabelVisibility.name_is_always(hovered_ids.has(area_id), area_id == _mouse_context_cortical_id, selected_ids.has(area_id))


## The region, I/O pair or plate an area sits on; [constant AreaNameLabelLayout.FREE_CONTAINER] for an area on none.
## Free areas are then clustered by screen proximity in [method _layout_area_name_labels]. Groups are per (kind, container).
## [param plate_ids] maps cortical id to the instance id of the core-cluster or modulator plate the area is drawn on.
func _area_name_container(viz: UI_BrainMonitor_CorticalArea, plate_ids: Dictionary) -> int:
	var region_id: int = 0
	var node: Node = viz.get_parent()
	while node != null and node != self:
		if node is UI_BrainMonitor_BrainRegion3D:
			region_id = node.get_instance_id()
			break
		node = node.get_parent()
	var plate_id: int = int(plate_ids.get(viz.cortical_area.cortical_ID, 0))
	return AreaNameLabelLayout.resolve_container(region_id, plate_id)


## Cortical id -> instance id of the plate it is drawn on. The core-cluster plate holds the core areas and the modulators;
## when it is hidden the modulator plate holds the modulators. Areas are positioned on these plates, not parented to them.
func _area_plate_ids() -> Dictionary:
	var ids: Dictionary = {}
	var core_on: bool = _core_cluster_plate != null and is_instance_valid(_core_cluster_plate) and _core_cluster_plate.visible
	var mod_on: bool = _modulator_plate != null and is_instance_valid(_modulator_plate) and _modulator_plate.visible
	if not core_on and not mod_on:
		return ids
	var modulators: Array[AbstractCorticalArea] = _collect_modulator_row_areas()
	if core_on:
		for ca in _collect_present_core_cluster_areas_ordered():
			ids[ca.cortical_ID] = _core_cluster_plate.get_instance_id()
	for ca in modulators:
		if core_on:
			ids[ca.cortical_ID] = _core_cluster_plate.get_instance_id()
		elif mod_on:
			ids[ca.cortical_ID] = _modulator_plate.get_instance_id()
	return ids


func _area_name_group_kind(viz: UI_BrainMonitor_CorticalArea) -> int:
	var t: AbstractCorticalArea.CORTICAL_AREA_TYPE = viz.cortical_area.cortical_type
	return AreaNameLabelLayout.kind_of(t == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, t == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU, viz.is_output_twin)


## Cortical ids of the selected areas. Their names are never hidden by the layout.
func _selected_area_name_ids() -> Dictionary:
	var ids: Dictionary = {}
	if BV != null and BV.UI != null and BV.UI.selection_system != null:
		for selected_area in BV.UI.selection_system.get_highlighted_cortical_areas():
			if selected_area != null:
				ids[selected_area.cortical_ID] = true
	return ids


func _layout_area_name_labels(candidates: Array, viewport: Viewport) -> void:
	var cam: Camera3D = _pancake_cam
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var unit_px := _fixed_size_unit_px(cam, vp_size)
	var selected_ids: Dictionary = _selected_area_name_ids_cached()
	var hovered_ids: Dictionary = _real_hover_area_ids()

	var entries: Array = []
	var meta: Dictionary = {}
	var next_active: Dictionary = {}
	var plate_ids: Dictionary = _area_plate_ids()
	_nm_plate_ids = plate_ids
	for viz in candidates:
		var label: Label3D = viz.get_area_name_label()
		var key: int = label.get_instance_id()
		next_active[key] = {"viz": viz, "label": label}
		var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.get_volume_world_aabb())
		# Off-screen rule: an area whose box is entirely outside the viewport is not a candidate and is not counted in a group.
		if m["unplaced"] or not m["on_screen"]:
			meta[key] = {"viz": viz, "label": label, "unplaced": true}
			viz.clear_name_layout_target()
			continue
		var default_center: Vector2 = m["default_center_px"]
		var anchor_rect: Rect2 = m["anchor_rect_px"]
		var size_px: Vector2 = m["label_size_px"]
		var area_id: StringName = viz.cortical_area.cortical_ID
		var priority: int = AreaNameLabelLayout.PRIORITY_OTHER
		if _area_name_is_always(area_id, hovered_ids, selected_ids):
			priority = AreaNameLabelLayout.PRIORITY_ALWAYS
		elif viz.focus_indicator_holds_title:
			priority = AreaNameLabelLayout.PRIORITY_HELD
		elif viz.seconds_since_last_firing() < AREA_NAME_FIRING_WINDOW_SEC:
			priority = AreaNameLabelLayout.PRIORITY_FIRING
		entries.append({
			"key": key,
			"anchor_rect_px": anchor_rect,
			"default_center_px": default_center,
			"label_size_px": size_px,
			"priority": priority,
			"depth": m["depth"],
			"prev_slot": int(_name_layout_prev_slots.get(key, AreaNameLabelLayout.SLOT_NONE)),
			"kind": _area_name_group_kind(viz),
			"container": _area_name_container(viz, plate_ids),
		})
		meta[key] = {"viz": viz, "label": label, "default_center_px": default_center, "depth": m["depth"], "size_px": size_px}

	# Areas on no region or plate: one container per screen cluster, over every on-screen candidate of the kind.
	AreaNameLabelLayout.cluster_free_entries(entries)

	# Obstacles: region titles. The I/O arrows are not obstacles: names may cover them.
	var obstacles: Array = []
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_region_title_screen_rect"):
			var title_rect: Rect2 = region_viz.get_region_title_screen_rect(cam)
			if title_rect.size != Vector2.ZERO:
				obstacles.append(title_rect)

	var group_pixel_size: float = _name_title_pixel_size if _name_title_pixel_size > 0.0 else SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var measure_group := func(text: String) -> Vector2:
		return AreaNameEntryMath.measure_text_px(text, group_pixel_size, unit_px)
	var laid_out := AreaNameLabelLayout.layout_with_groups(entries, obstacles, vp_rect, measure_group, _area_group_prev_slots)
	var result: Dictionary = laid_out["names"]

	var next_slots: Dictionary = {}
	_name_size_units.clear()
	for key in meta.keys():
		var m: Dictionary = meta[key]
		var viz: UI_BrainMonitor_CorticalArea = m["viz"]
		var label: Label3D = m["label"]
		if m.has("unplaced"):
			viz.set_layout_hidden(true)
			continue
		var placed: Dictionary = result[key]
		viz.set_layout_hidden(not placed["visible"])
		if not placed["visible"]:
			continue
		next_slots[key] = placed["slot"]
		_name_size_units[key] = _size_px_to_units(m["size_px"], label.pixel_size, unit_px)
		# Screen-first: the slot center is a screen point; the name is drawn at the world point that projects there.
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (placed["offset_px"] as Vector2)
		viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, slot_center, float(m["depth"])))
		if label.offset != Vector2.ZERO:
			label.offset = Vector2.ZERO

	# Titles that left the candidate set go back to the default slot.
	_reset_dropped_name_layouts(_name_layout_active, next_active)
	_name_layout_active = next_active
	_name_layout_prev_slots = next_slots
	_apply_area_group_labels(laid_out["groups"], meta, cam)
	# What the moving-camera pass needs: each visible group's members and cached size.
	_nm_groups.clear()
	_name_group_size_units.clear()
	for gkey in laid_out["groups"].keys():
		var g: Dictionary = laid_out["groups"][gkey]
		if not g["visible"]:
			continue
		var member_set: Dictionary = {}
		for member in g["members"]:
			member_set[member] = true
		_nm_groups[gkey] = {"kind": g["kind"], "members": member_set}
		_name_group_size_units[gkey] = _size_px_to_units((g["rect_px"] as Rect2).size, group_pixel_size, unit_px)


## Titles that left the candidate set go back to the default slot. A brain reload frees their nodes while the
## dictionary still holds them, so validity is tested on the raw value before any cast (casting a freed object errors).
static func _reset_dropped_name_layouts(active: Dictionary, next_active: Dictionary) -> void:
	for old_key in active.keys():
		if next_active.has(old_key):
			continue
		var old: Dictionary = active[old_key]
		if is_instance_valid(old["label"]):
			var old_label: Label3D = old["label"] as Label3D
			if old_label != null and old_label.offset != Vector2.ZERO:
				old_label.offset = Vector2.ZERO
		if is_instance_valid(old["viz"]):
			var old_viz: UI_BrainMonitor_CorticalArea = old["viz"] as UI_BrainMonitor_CorticalArea
			if old_viz != null:
				old_viz.clear_name_layout_target()
				old_viz.set_layout_hidden(false)


## Group labels sit a touch quieter than names: the same font, size and depth policy, a cool light grey instead of white.
const AREA_GROUP_LABEL_COLOR: Color = Color(0.72, 0.78, 0.86, 1.0)
## Above this many pooled group labels, the ones that are hidden get freed.
const AREA_GROUP_POOL_LIMIT: int = 32


## Writes the group labels ("12 input areas") for the placed groups. The only writer of their visibility:
## the same fade as names, and a count change rewrites the text without fading again.
func _apply_area_group_labels(groups: Dictionary, meta: Dictionary, cam: Camera3D) -> void:
	var parent: Node = _pancake_cam.get_parent()
	var next_slots: Dictionary = {}
	for gkey in groups.keys():
		var g: Dictionary = groups[gkey]
		if not g["visible"]:
			continue
		var depth: float = INF
		var first_viz: UI_BrainMonitor_CorticalArea = null
		for member in g["members"]:
			var mm: Dictionary = meta.get(member, {})
			if mm.has("depth"):
				depth = minf(depth, float(mm["depth"]))
				if first_viz == null:
					first_viz = mm["viz"]
		if depth == INF or first_viz == null:
			continue
		var label: Label3D = null
		# Validity before the cast: a freed label may still sit in the pool.
		if is_instance_valid(_area_group_labels.get(gkey)):
			label = _area_group_labels[gkey] as Label3D
		if label == null:
			label = SceneLabel3DLib.create(SceneLabel3DLib.ROLE.AREA_NAME, &"AreaGroupName")
			label.modulate = AREA_GROUP_LABEL_COLOR
			label.visible = false
			parent.add_child(label)
			_area_group_labels[gkey] = label
		var text: String = g["text"]
		if label.text != text:
			label.text = text
		if _name_title_pixel_size > 0.0 and absf(label.pixel_size - _name_title_pixel_size) / maxf(label.pixel_size, 1e-9) > 0.02:
			label.pixel_size = _name_title_pixel_size
		# Plate names draw over everything on the plate; groups follow the first area they count.
		var on_plate: bool = first_viz._is_on_brain_region_plate()
		label.no_depth_test = on_plate
		SceneLabel3DLib.apply_render_priority(label, 2 if on_plate else 1)
		# Fixed-size billboard: its world point only has to project to the middle of the placed rect.
		var center: Vector2 = (g["rect_px"] as Rect2).get_center()
		label.global_position = cam.project_position(center, depth)
		next_slots[gkey] = g["slot"]
		AreaNameLabelVisibility.fade_label(label, true)
	for gkey in _area_group_labels.keys():
		if next_slots.has(gkey):
			continue
		var stale: Label3D = null
		if is_instance_valid(_area_group_labels[gkey]):
			stale = _area_group_labels[gkey] as Label3D
		if stale == null:
			_area_group_labels.erase(gkey)
			continue
		AreaNameLabelVisibility.fade_label(stale, false)
		if _area_group_labels.size() > AREA_GROUP_POOL_LIMIT and not stale.visible:
			_area_group_labels.erase(gkey)
			stale.queue_free()
	_area_group_prev_slots = next_slots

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
	await _auto_frame_camera_to_objects()


## T, B, F, L, and R frame the brain from a fixed side. Home remains the front reset.
func _on_camera_standard_view_requested(view_id: int) -> void:
	if _pancake_cam == null:
		return
	if _manipulation_dragging or _box_select.is_active():
		return
	var orient: Dictionary = CameraStandardViewLib.orientation(view_id)
	if orient.is_empty():
		push_error("Brain Monitor camera view %d has no orientation" % view_id)
		return
	var aabb := _compute_scene_aabb()
	var previews_aabb := _compute_previews_aabb()
	if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
		aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center := aabb.position + (aabb.size / 2.0)
	_place_camera_for_frame(aabb, center, orient[&"view_dir"], orient[&"up"])
	_update_all_cortical_area_label_positions_to_camera_edge()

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
	_update_area_name_labels()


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


## Repositions cortical area labels so they remain below each area but appear at the camera-facing edge of the cortical depth.
func _update_all_cortical_area_label_positions_to_camera_edge() -> void:
	# Main scene cortical visualizations
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		viz.bv_update_friendly_name_label_positions()
	
	# Cortical areas within brain region frames (plates)
	for region_viz in _brain_region_visualizations_by_ID.values():
		if region_viz == null or not is_instance_valid(region_viz):
			continue
		if region_viz.get("_cortical_area_visualizations") == null:
			continue
		var cortical_visualizations = region_viz._cortical_area_visualizations
		if cortical_visualizations == null:
			continue
		for cortical_viz in cortical_visualizations.values():
			if cortical_viz == null or not is_instance_valid(cortical_viz):
				continue
			cortical_viz.bv_update_friendly_name_label_positions()


func _update_tab_title_after_setup() -> void:
	if _representing_region and get_parent() is TabContainer:
		var tab_container = get_parent() as TabContainer
		var tab_index = tab_container.get_tab_idx_from_control(self)
		if tab_index >= 0:
			tab_container.set_tab_title(tab_index, _representing_region.friendly_name)


## Keeps the owning TabContainer's tab label in sync when the represented region is renamed.
func _on_representing_region_friendly_name_updated(new_name: StringName) -> void:
	if get_parent() is TabContainer:
		var tab_container = get_parent() as TabContainer
		var tab_index = tab_container.get_tab_idx_from_control(self)
		if tab_index >= 0:
			tab_container.set_tab_title(tab_index, new_name)


## Handles Space (one-shot) and Shift+Space (continuous until Space).
func _handle_fire_selected_neurons_key(shift_held: bool) -> void:
	var action: ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION = ContinuousSelectedNeuronFiringLib.resolve_space_press(shift_held, _continuous_selected_neuron_firing_active)
	match action:
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.STOP_CONTINUOUS:
			_stop_continuous_selected_neuron_firing(true)
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.START_CONTINUOUS:
			_start_continuous_selected_neuron_firing()
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.ONE_SHOT:
			_emit_selected_neuron_firing()


## Collects currently selected voxels across cortical visualizations in this Brain Monitor.
func _collect_selected_neuron_coordinates_by_area() -> Dictionary[StringName, Array]:
	var dict: Dictionary[StringName, Array] = {}
	for BM_cortical_area in _all_cortical_visualizations():
		if not is_instance_valid(BM_cortical_area) or not BM_cortical_area.cortical_area:
			continue
		var selected_neurons: Array[Vector3i] = BM_cortical_area.get_neuron_selection_states()
		if selected_neurons.is_empty():
			continue
		var area_key: StringName = BM_cortical_area.cortical_area.cortical_ID
		if not dict.has(area_key):
			dict[area_key] = selected_neurons
			continue
		# Both copies of a both-way area may hold voxels. Count each voxel once.
		var merged: Array[Vector3i] = []
		merged.append_array(dict[area_key])
		for coordinate in selected_neurons:
			if coordinate not in merged:
				merged.append(coordinate)
		dict[area_key] = merged
	return dict


## Emits one manual-stimulation request for the current voxel selection.
## Returns false when nothing is selected.
func _emit_selected_neuron_firing() -> bool:
	var dict: Dictionary[StringName, Array] = _collect_selected_neuron_coordinates_by_area()
	if dict.is_empty():
		return false
	requesting_to_fire_selected_neurons.emit(dict)
	return true


## Reads FEAGI burst interval from cache. Returns 0.0 when cache is unavailable.
func _continuous_fire_interval_seconds() -> float:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return 0.0
	return FeagiCore.feagi_local_cache.simulation_timestep


func _ensure_continuous_fire_timer() -> void:
	if _continuous_selected_neuron_firing_timer != null:
		return
	_continuous_selected_neuron_firing_timer = Timer.new()
	_continuous_selected_neuron_firing_timer.name = "ContinuousSelectedNeuronFiringTimer"
	_continuous_selected_neuron_firing_timer.one_shot = false
	_continuous_selected_neuron_firing_timer.timeout.connect(_on_continuous_selected_neuron_firing_tick)
	add_child(_continuous_selected_neuron_firing_timer)
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if not FeagiCore.feagi_local_cache.simulation_timestep_changed.is_connected(_on_continuous_fire_timestep_changed):
			FeagiCore.feagi_local_cache.simulation_timestep_changed.connect(_on_continuous_fire_timestep_changed)


func _start_continuous_selected_neuron_firing() -> void:
	var timestep: float = _continuous_fire_interval_seconds()
	if not ContinuousSelectedNeuronFiringLib.is_valid_interval_seconds(timestep):
		push_error("Continuous voxel activation: simulation_timestep is not a positive interval")
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Cannot start continuous voxel activation: invalid burst interval.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	if not _emit_selected_neuron_firing():
		return
	_ensure_continuous_fire_timer()
	_continuous_selected_neuron_firing_timer.wait_time = timestep
	_continuous_selected_neuron_firing_timer.start()
	_continuous_selected_neuron_firing_active = true
	if BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification("Continuous voxel activation started. Press Space to stop.")


func _stop_continuous_selected_neuron_firing(notify_user: bool) -> void:
	var was_active: bool = _continuous_selected_neuron_firing_active
	_continuous_selected_neuron_firing_active = false
	if _continuous_selected_neuron_firing_timer != null:
		_continuous_selected_neuron_firing_timer.stop()
	if notify_user and was_active and BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification("Continuous voxel activation stopped.")


func _on_continuous_selected_neuron_firing_tick() -> void:
	if not _continuous_selected_neuron_firing_active:
		return
	if not _emit_selected_neuron_firing():
		_stop_continuous_selected_neuron_firing(true)


func _on_continuous_fire_timestep_changed(new_timestep: float) -> void:
	if not _continuous_selected_neuron_firing_active:
		return
	if not ContinuousSelectedNeuronFiringLib.is_valid_interval_seconds(new_timestep):
		push_error("Continuous voxel activation: simulation_timestep became invalid; stopping")
		_stop_continuous_selected_neuron_firing(true)
		return
	if _continuous_selected_neuron_firing_timer != null:
		_continuous_selected_neuron_firing_timer.wait_time = new_timestep


func _disconnect_continuous_fire_timestep_signal() -> void:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return
	if FeagiCore.feagi_local_cache.simulation_timestep_changed.is_connected(_on_continuous_fire_timestep_changed):
		FeagiCore.feagi_local_cache.simulation_timestep_changed.disconnect(_on_continuous_fire_timestep_changed)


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
					if BV.UI != null:
						BV.UI.refresh_area_firing_recorder_from_ctrl_selection()
				return
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
				if BV != null and BV.UI != null:
					BV.UI.dismiss_area_firing_recorder_for_normal_selection()
				var ctx_select: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
				if hit_parent_parent.cortical_area.current_parent_region != _representing_region:
					ctx_select = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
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
			if _manipulation_active and _manipulation_dragging and UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN in bm_input_event.all_buttons_being_held:
				_process_manipulation_drag(bm_input_event)
				continue
			if _box_select.is_active():
				_update_box_select_pointer()
				if _box_select.is_dragging():
					continue
			var action_body := _raycast_close_handle(bm_input_event.get_ray_query()) if _manipulation_active else null
			var action_kind: StringName = _get_gizmo_action_kind(action_body)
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
			if _manipulation_active and _manipulation_gizmo != null:
				if _manipulation_gizmo.has_method("set_close_hovered"):
					_manipulation_gizmo.set_close_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE)
				if _manipulation_gizmo.has_method("set_accept_hovered"):
					_manipulation_gizmo.set_accept_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT)
			# Single gizmo ray for axis hover text + per-axis arrow scale (close/accept suppress axis highlight).
			var gizmo_hover_hit: Dictionary = {}
			var gizmo_axis_hover_index: int = -1
			if _manipulation_active and _manipulation_gizmo != null:
				if action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
					gizmo_hover_hit = _raycast_gizmo(bm_input_event.get_ray_query())
					if not gizmo_hover_hit.is_empty():
						var pick_body: StaticBody3D = gizmo_hover_hit.get(&"collider") as StaticBody3D
						if pick_body and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
							var pick_kind: StringName = pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
							if pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
								gizmo_axis_hover_index = int(pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS))
				if _manipulation_gizmo.has_method("set_axis_hovered"):
					_manipulation_gizmo.set_axis_hovered(gizmo_axis_hover_index)
			if _manipulation_active and _UI_layer_for_BM != null:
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
			var need_visual := _qc_guide_active or (source_bm != null)
			if need_visual:
				var end_point: Vector3
				var is_over_cortical: bool = false
				var anchor_on_classifier: bool = false
				# Default to thin guide when not over a cortical area.
				# Region shells and plates sit in front of areas. The line follows the area, not that shell.
				_qc_guide_current_radius = _qc_guide_radius_thin
				var cortical_guide_hit: Dictionary = _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
				var guide_hit: Dictionary = cortical_guide_hit if QuickConnectDestinationPickLib.guide_follows_cortical_hit(not cortical_guide_hit.is_empty()) else {}
				if _qc_guide_active and _qc_guide_end_locked:
					end_point = _qc_guide_locked_end
					is_over_cortical = true
					anchor_on_classifier = true
					_qc_guide_current_radius = _qc_guide_radius_thick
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
					var clamped_depth: float = clamp(depth_along_view, 0.0, _qc_guide_off_target_depth)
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
						_qc_guide_current_radius = _qc_guide_radius_thick
					var stamp_anchor: Vector3 = _quick_connect_classifier_stamp_anchor(current_space, bm_input_event.get_ray_query(), guide_hit)
					if stamp_anchor != Vector3.INF:
						end_point = stamp_anchor
						is_over_cortical = true
						anchor_on_classifier = true
						_qc_guide_current_radius = _qc_guide_radius_thick
					# Cap distance when over cortical as well (using a larger cap).
					# A classifier anchor must stay on the stamp, so it is not shortened.
					elif _qc_guide_active:
						var vec2: Vector3 = end_point - _qc_guide_start
						var d2: float = vec2.length()
						if d2 > _qc_guide_max_distance_on_target:
							end_point = _qc_guide_start + vec2.normalized() * _qc_guide_max_distance_on_target
				# Update visuals depending on which BM we are
				if _qc_guide_active:
					# We are the source BM: update the main guide; clear any local bridge
					_clear_bridge_segment()
					_set_quick_connect_guide_color(is_over_cortical)
					# Save source segment for combined logging
					BV.UI.qc_last_source_scene_name = name
					BV.UI.qc_last_source_start = _qc_guide_start
					BV.UI.qc_last_source_end = end_point
					update_quick_connect_guide(end_point, anchor_on_classifier)
				elif source_bm != null and source_bm != self and _is_mouse_hovering_viewport and GenomeClassifier.quick_connect_should_draw_cross_scene_bridge(source_bm._qc_guide_end_locked):
					# We are a non-source BM: draw/update the bridge segment using the SAME curve logic.
					# Skip when this viewport is not under the cursor, and once the destination end is stuck,
					# so moving into the root scene does not grow a second line.
					var sv: SubViewport = $SubViewport
					var cam2: Camera3D = _pancake_cam
					var mouse2: Vector2 = sv.get_mouse_position()
					# On first entry, cache a static start on the left edge; reuse afterwards
					if _qc_last_mouse_entry_pos == Vector2.ZERO:
						_qc_last_mouse_entry_pos = Vector2(1.0, mouse2.y)
					var edge_px: Vector2 = _qc_last_mouse_entry_pos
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
					var bridge_end: Vector3 = _qc_bridge_locked_end if _qc_bridge_end_locked else end_point
					if _qc_bridge_end_locked:
						is_over_cortical = true
					elif guide_hit.is_empty():
						var depth2: float = _qc_bridge_off_target_depth
						var proj2: float = max(0.0001, curr_dir.dot(forward2))
						var scale2: float = depth2 / proj2
						bridge_end = curr_origin + curr_dir * scale2
					_set_quick_connect_guide_color(is_over_cortical)
					# Save bridge segment for combined logging
					BV.UI.qc_last_bridge_scene_name = name
					BV.UI.qc_last_bridge_start = bridge_start
					BV.UI.qc_last_bridge_end = bridge_end
					_update_or_create_bridge_segment(bridge_start, bridge_end)
					# Emit combined log once both segments are available
					if BV.UI.qc_last_source_scene_name != "" and BV.UI.qc_last_bridge_scene_name != "":
						BV.UI.qc_log_both()
				elif source_bm != null and source_bm != self:
					_clear_bridge_segment()
			# Plate volumes sit in front of neurons mounted on a region. Do not let that hover
			# swallow the neuron; live neuron and synapse inspectors use the cortical hit.
			var cortical_hover_hit: Dictionary = _raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
			var neuron_under_cursor: bool = not cortical_hover_hit.is_empty()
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
				_handle_fire_selected_neurons_key(bm_input_event.shift_pressed)
				return
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.CLEAR_ALL_SELECTED_NEURONS && bm_input_event.button_pressed: # special case when clearing all neurons
				_stop_continuous_selected_neuron_firing(true)
				var announced_clear: Dictionary = {}
				for bm_cortical_area in _all_cortical_visualizations():
					# Check if the cortical area object is still valid before accessing it
					if not is_instance_valid(bm_cortical_area):
						continue
					var had_selected_neurons: bool = not bm_cortical_area.get_neuron_selection_states().is_empty()
					bm_cortical_area.clear_all_neuron_selection_states() # slow but I dont care right now
					if had_selected_neurons and bm_cortical_area.cortical_area != null and not announced_clear.has(bm_cortical_area.cortical_area.cortical_ID):
						announced_clear[bm_cortical_area.cortical_area.cortical_ID] = true
						var cleared_selection: Array[Vector3i] = []
						cortical_area_selected_neurons_changed.emit(bm_cortical_area.cortical_area, cleared_selection)
				requesting_to_clear_all_selected_neurons.emit()
			
			
			
			# When manipulation active, raycast gizmo first (axes + close) so cortical areas/plates cannot block.
			if _manipulation_active:
				# Always prioritize explicit action-handle hits to avoid axis/body intersections stealing the click.
				var action_body_active := _raycast_close_handle(bm_input_event.get_ray_query())
				var action_kind_active: StringName = _get_gizmo_action_kind(action_body_active)
				if action_kind_active != &"":
					if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
						if action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
							_cancel_manipulation()
						elif action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
							_finish_manipulation_drag_and_confirm(true)
					continue
				var gizmo_hit: Dictionary = _raycast_gizmo(bm_input_event.get_ray_query())
				if not gizmo_hit.is_empty():
					var hit_body: StaticBody3D = gizmo_hit[&"collider"] as StaticBody3D
					if is_instance_valid(hit_body):
						if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) and hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
							if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
								_cancel_manipulation()
							continue
						if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
							if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
								if bm_input_event.button_pressed:
									_start_manipulation_drag(hit_body, bm_input_event)
								else:
									_manipulation_dragging = false
									if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
										_pancake_cam.call("set_tank_pan_enabled", true)
							continue
				# Gizmo not hit: click outside, save.
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button_pressed:
					_finish_manipulation_drag_and_confirm(true)
					continue
			if _try_handle_box_select_click(bm_input_event, currently_moused_over_volumes):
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


func _box_select_is_allowed() -> bool:
	if is_isolated_cortical_inspect():
		return false
	if _manipulation_active:
		return false
	if _qc_guide_active:
		return false
	if BV != null and BV.UI != null and BV.UI.selection_system != null:
		if BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT):
			return false
		if BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
			return false
	if _should_disable_unit_group_auto_selection_for_click():
		return false
	if _is_quick_connect_neuron_waiting_for_entire_area_selection():
		return false
	return true


func _update_box_select_pointer() -> void:
	_box_select.update_pointer(_get_bm_mouse_position())
	if _box_select.is_dragging() and _UI_layer_for_BM != null:
		_UI_layer_for_BM.set_box_select_rect(_box_select.get_screen_rect())


func _restore_tank_pan_after_box_select() -> void:
	if _pancake_cam != null and not _manipulation_dragging:
		_pancake_cam.set_tank_pan_enabled(true)


func _cancel_box_select() -> void:
	if not _box_select.is_active():
		return
	_box_select.reset()
	_restore_tank_pan_after_box_select()
	if _UI_layer_for_BM != null:
		_UI_layer_for_BM.clear_box_select_rect()


func _try_handle_box_select_click(
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> bool:
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
		return false
	if bm_input_event.button_pressed:
		if not ModifierKeys.is_key_held(multi_select_key) or not _box_select_is_allowed():
			return false
		_box_select.begin_press(_get_bm_mouse_position())
		if _pancake_cam != null:
			_pancake_cam.set_tank_pan_enabled(false)
		return true
	if not _box_select.is_active():
		return false
	_box_select.update_pointer(_get_bm_mouse_position())
	var screen_rect: Rect2 = _box_select.get_screen_rect()
	var ended_phase: int = _box_select.finish()
	_restore_tank_pan_after_box_select()
	if _UI_layer_for_BM != null:
		_UI_layer_for_BM.clear_box_select_rect()
	if ended_phase == BoxSelectLib.PHASE.DRAGGING:
		_commit_box_select(screen_rect)
		return true
	_replay_deferred_shift_click(bm_input_event, currently_moused_over_volumes)
	return true


func _replay_deferred_shift_click(
	release_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var press_event: UI_BrainMonitor_InputEvent_Click = UI_BrainMonitor_InputEvent_Click.new(
		release_event.all_buttons_being_held,
		release_event.ray_start_point,
		release_event.ray_end_point,
		true,
		release_event.button_double_clicked,
		release_event.button,
		false,
		release_event.ctrl_pressed,
		release_event.shift_pressed,
		release_event.alt_pressed,
	)
	_process_scene_pick_click(press_event, currently_moused_over_volumes)


func _commit_box_select(screen_rect: Rect2) -> void:
	if _pancake_cam == null or BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	var entries: Array = []
	for viz in _all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz) or viz.cortical_area == null:
			continue
		var target: Node = viz.box_select_bounds_node()
		if target == null or not is_instance_valid(target):
			continue
		var aabb: AABB = _compute_world_aabb(target)
		if aabb.size == Vector3.ZERO and aabb.position.is_equal_approx(Vector3.ZERO):
			continue
		var points: Array[Vector2] = BoxSelectLib.project_aabb_corners(
			aabb,
			func(p: Vector3) -> bool: return _pancake_cam.is_position_behind(p),
			func(p: Vector3) -> Vector2: return _pancake_cam.unproject_position(p),
		)
		entries.append({
			&"object": _selection_object_for_cortical_area(viz.cortical_area),
			&"bounds": BoxSelectLib.screen_bounds_from_points(points),
		})
	var selected_raw: Array = BoxSelectLib.collect_overlapping_objects(entries, screen_rect)
	if selected_raw.is_empty():
		return
	var selected: Array[GenomeObject] = []
	for obj in selected_raw:
		if obj is GenomeObject:
			selected.append(obj as GenomeObject)
	if selected.is_empty():
		return
	BV.UI.dismiss_area_firing_recorder_for_normal_selection()
	var selection_system: SelectionSystem = BV.UI.selection_system
	selection_system.clear_all_highlighted()
	for obj in selected:
		selection_system.add_to_highlighted(obj)
	selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE, selected)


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
	var title_region: UI_BrainMonitor_BrainRegion3D = _pick_region_title_at_screen(_get_bm_mouse_position())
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
func create_preview(initial_FEAGI_position: Vector3i, initial_dimensions: Vector3i, show_voxels: bool, cortical_area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE = AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN, existing_cortical_area: AbstractCorticalArea = null, auto_frame_on_create: bool = true, auto_frame_on_interaction: bool = true) -> UI_BrainMonitor_InteractivePreview:
	var preview: UI_BrainMonitor_InteractivePreview = UI_BrainMonitor_InteractivePreview.new()
	_node_3D_root.add_child(preview)  # CRITICAL FIX: Add to 3D scene root, not brain monitor container
	preview.setup(initial_FEAGI_position, initial_dimensions, show_voxels, cortical_area_type, existing_cortical_area)
	_active_previews.append(preview)
	preview.tree_exiting.connect(_preview_closing)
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

## Starts a runtime manipulation session (move or resize) for a cortical area.
## Visuals: uses existing InteractivePreview + warning coloring.
## Persist: on mouse release, prompts confirmation and then calls FEAGI API update.
func start_cortical_area_manipulation(area: AbstractCorticalArea, mode: MANIPULATION_MODE) -> void:
	if area == null:
		return
	# One session at a time
	if _manipulation_active:
		_end_manipulation_session(true)

	_manipulation_active = true
	_manipulation_mode = mode
	_manipulation_area = area
	_manipulation_start_pos = area.coordinates_3D
	_manipulation_start_dims = area.dimensions_3D
	_manipulation_current_pos = _manipulation_start_pos
	_manipulation_current_dims = _manipulation_start_dims
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_start_param = 0.0
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	_manipulation_explicit_members.clear()

	_manipulation_preview = create_preview(
		area.coordinates_3D,
		area.dimensions_3D,
		false,
		area.cortical_type,
		area,
		false,  # do not auto-frame on create during manipulation (gizmo already placed)
		false  # no full auto-frame on drag (preserves camera angle); see _nudge_camera_distance_for_manipulation_if_needed
	)
	_update_manipulation_position_label()

	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(
		UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE if mode == MANIPULATION_MODE.MOVE else UI_BrainMonitor_RuntimeTransformGizmo.MODE.RESIZE
	)
	_node_3D_root.add_child(_manipulation_gizmo)

	_update_manipulation_gizmo_transform()
	_update_manipulation_capacity_warning()
	if _pancake_cam != null and not _pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)

	# Keep gizmo pinned as preview moves/resizes.
	# Lambdas stored so they can be explicitly disconnected before the preview is freed,
	# preventing "Lambda capture at index 0 was freed" when call_deferred fires after session end.
	_manipulation_moved_cb = func(p: Vector3i):
		_manipulation_current_pos = p
		_update_manipulation_group_previews(p)
		_update_manipulation_gizmo_transform()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_preview.user_moved_preview.connect(_manipulation_moved_cb)
	_manipulation_resized_cb = func(d: Vector3i):
		_manipulation_current_dims = d
		_update_manipulation_group_resize_previews(d)
		_update_manipulation_capacity_warning()
		_update_manipulation_gizmo_transform()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_preview.user_resized_preview.connect(_manipulation_resized_cb)
	if mode == MANIPULATION_MODE.RESIZE and _is_isvi_peripheral(area):
		_setup_manipulation_group_previews(area)

## Starts a runtime manipulation session for multiple cortical areas selected by the user.
## Uses one anchor area plus group previews so a single gizmo can move all selected areas together.
func start_cortical_area_multi_manipulation(areas: Array[AbstractCorticalArea], mode: MANIPULATION_MODE = MANIPULATION_MODE.MOVE) -> void:
	if areas.is_empty():
		return
	var unique_areas: Array[AbstractCorticalArea] = []
	for area in areas:
		if area == null:
			continue
		if area not in unique_areas:
			unique_areas.append(area)
	if unique_areas.is_empty():
		return
	# Multi-area 3D manipulation currently supports MOVE only.
	if mode != MANIPULATION_MODE.MOVE:
		mode = MANIPULATION_MODE.MOVE
	var anchor_area: AbstractCorticalArea = unique_areas[0]
	start_cortical_area_manipulation(anchor_area, mode)
	if not _manipulation_active:
		return
	_manipulation_explicit_members = unique_areas.duplicate()
	# Override group members with explicit user selection instead of unit/subunit auto-grouping.
	_manipulation_group_anchor_pos = anchor_area.coordinates_3D
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	for member in unique_areas:
		if member == anchor_area:
			continue
		_manipulation_group_start_positions[member] = member.coordinates_3D
		var preview: UI_BrainMonitor_InteractivePreview = create_preview(
			member.coordinates_3D,
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false
		)
		_manipulation_group_previews[member] = preview

## Starts 3D move for FEAGI invariant core areas as one row: previews move together; only power coordinates are saved to FEAGI.
func start_core_cluster_cortical_manipulation(trigger_area: AbstractCorticalArea) -> void:
	if trigger_area == null:
		return
	var modulators: Array[AbstractCorticalArea] = _collect_modulator_row_areas()
	var layout_modulators: Array[AbstractCorticalArea] = []
	var modulator_layout: Dictionary = _modulator_row_layout()
	for mod_id in modulator_layout.keys():
		layout_modulators.append(_find_area_in_array_by_id(modulators, mod_id))
	var power: AbstractCorticalArea = _find_power_core_area_in_cache() if _can_apply_core_cluster_layout() else null
	var anchor: AbstractCorticalArea = power
	var members: Array[AbstractCorticalArea] = []
	if power != null:
		members = _collect_present_core_cluster_areas_ordered()
	elif trigger_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and not layout_modulators.is_empty():
		# No power anchor (child tab or power missing): the first modulator carries the row.
		anchor = layout_modulators[0]
	members.append_array(layout_modulators)
	if anchor == null or members.size() <= 1:
		start_cortical_area_manipulation(trigger_area, MANIPULATION_MODE.MOVE)
		return
	start_cortical_area_manipulation(anchor, MANIPULATION_MODE.MOVE)
	if not _manipulation_active:
		return
	_manipulation_is_core_cluster = true
	_manipulation_explicit_members = members.duplicate()
	_manipulation_group_anchor_pos = anchor.coordinates_3D
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	for member in members:
		if member == anchor:
			continue
		var start_pos: Vector3i
		if modulator_layout.has(member.cortical_ID):
			start_pos = modulator_layout[member.cortical_ID]
		else:
			start_pos = AbstractCorticalArea.core_cluster_computed_feagi_position(
				member.cortical_ID, anchor.coordinates_3D)
		_manipulation_group_start_positions[member] = start_pos
		var preview: UI_BrainMonitor_InteractivePreview = create_preview(
			start_pos,
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false
		)
		_manipulation_group_previews[member] = preview

func _find_area_in_array_by_id(areas: Array[AbstractCorticalArea], cortical_id: Variant) -> AbstractCorticalArea:
	for a in areas:
		if String(a.cortical_ID) == String(cortical_id):
			return a
	return null

## Starts a runtime manipulation session for a brain region (move plates in 3D).
## Shares gizmo and drag logic with cortical area; only preview type and apply differ.
func start_brain_region_manipulation(region: BrainRegion) -> void:
	if region == null or region.is_root_region():
		if region != null and region.is_root_region():
			BV.NOTIF.add_notification("Root circuit cannot be relocated.")
		return
	if _manipulation_active:
		_end_manipulation_session(true)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = region
	_manipulation_area = null
	_manipulation_preview = null
	_manipulation_start_pos = region.coordinates_3D
	_manipulation_current_pos = _manipulation_start_pos
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_region_preview = create_brain_region_preview(
		region,
		region.coordinates_3D,
		false,
		false
	)
	var region_frame: Node3D = _brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame):
		region_frame.visible = false
		if region_frame.has_method("set_collision_enabled"):
			region_frame.set_collision_enabled(false)
	if _pancake_cam != null:
		_pancake_cam.current = true
	_update_manipulation_position_label()
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	if _pancake_cam != null and not _pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)
	_manipulation_moved_cb = func(p: Vector3i):
		_manipulation_current_pos = p
		_update_manipulation_gizmo_transform()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_region_preview.user_moved_preview.connect(_manipulation_moved_cb)

## Starts relocate gizmo for an externally managed brain-region preview (e.g., Create New Circuit window).
## This session is preview-only and does NOT apply FEAGI updates on click/enter.
func start_brain_region_preview_relocation(preview: UI_BrainMonitor_BrainRegionPreview, initial_pos: Vector3i, on_position_changed: Callable = Callable()) -> void:
	_start_external_preview_relocation(preview, true, initial_pos, on_position_changed)

## Stops preview-only relocation gizmo session for the given preview without deleting that preview node.
func stop_brain_region_preview_relocation(preview: UI_BrainMonitor_BrainRegionPreview) -> void:
	_stop_external_preview_relocation(preview, true)

## Starts relocate gizmo for an externally managed cortical-area preview (Create Cortical Area window).
## Preview-only session: moves preview and emits callback, but never applies FEAGI updates.
func start_cortical_preview_relocation(preview: UI_BrainMonitor_InteractivePreview, initial_pos: Vector3i, on_position_changed: Callable = Callable()) -> void:
	_start_external_preview_relocation(preview, false, initial_pos, on_position_changed)

## Stops preview-only relocation gizmo session for the given cortical preview without deleting preview node.
func stop_cortical_preview_relocation(preview: UI_BrainMonitor_InteractivePreview) -> void:
	_stop_external_preview_relocation(preview, false)

## Shared start path for externally managed preview relocation (circuit + cortical).
func _start_external_preview_relocation(preview: Node, is_region_preview: bool, initial_pos: Vector3i, on_position_changed: Callable = Callable()) -> void:
	if preview == null or not is_instance_valid(preview):
		return
	# End any existing manipulation session first; preserve externally managed preview nodes.
	if _manipulation_active:
		_end_manipulation_session(false)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = null
	_manipulation_area = null
	_manipulation_preview = null
	_manipulation_region_preview = null
	if is_region_preview:
		_manipulation_region_preview = preview as UI_BrainMonitor_BrainRegionPreview
	else:
		_manipulation_preview = preview as UI_BrainMonitor_InteractivePreview
	_manipulation_external_preview_mode = true
	_manipulation_external_position_changed = on_position_changed
	_manipulation_start_pos = initial_pos
	_manipulation_current_pos = initial_pos
	_manipulation_group_anchor_pos = initial_pos
	if _pancake_cam != null:
		_pancake_cam.current = true
	_update_manipulation_position_label()
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	if _pancake_cam != null and not _pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)
	if preview.has_signal("user_moved_preview"):
		_manipulation_moved_cb = func(p: Vector3i):
			_manipulation_current_pos = p
			_update_manipulation_gizmo_transform()
			call_deferred("_reframe_if_manipulation_near_viewport_edge")
			if _manipulation_external_position_changed.is_valid():
				_manipulation_external_position_changed.call(p)
		preview.user_moved_preview.connect(_manipulation_moved_cb)

## Shared stop path for externally managed preview relocation (circuit + cortical).
func _stop_external_preview_relocation(preview: Node, is_region_preview: bool) -> void:
	if preview == null:
		return
	if is_region_preview:
		if _manipulation_region_preview != preview:
			return
	else:
		if _manipulation_preview != preview:
			return
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_active = false
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_area = null
	_manipulation_region = null
	# Safety: ensure camera pan is restored if session ends while dragging.
	if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
		_pancake_cam.call("set_tank_pan_enabled", true)
	if is_instance_valid(_manipulation_gizmo):
		_manipulation_gizmo.queue_free()
	_manipulation_gizmo = null
	# Disconnect stored lambda from the externally managed preview before releasing the reference;
	# prevents "Lambda capture freed" if a deferred call fires after the session ends.
	if _manipulation_moved_cb.is_valid():
		if is_instance_valid(_manipulation_preview) and _manipulation_preview.has_signal("user_moved_preview") and _manipulation_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
		if is_instance_valid(_manipulation_region_preview) and _manipulation_region_preview.has_signal("user_moved_preview") and _manipulation_region_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_region_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_external_preview_mode = false
	_manipulation_external_position_changed = Callable()
	_manipulation_moved_cb = Callable()
	_manipulation_resized_cb = Callable()
	_clear_manipulation_group_previews()
	_manipulation_group_start_positions.clear()
	_manipulation_group_anchor_pos = Vector3i.ZERO
	_manipulation_explicit_members.clear()
	_manipulation_is_core_cluster = false
	if _UI_layer_for_BM and _UI_layer_for_BM.has_method("clear_manipulation_position"):
		_UI_layer_for_BM.clear_manipulation_position()

## Cancel manipulation: reset to original position, do not save.
func _cancel_manipulation() -> void:
	_end_manipulation_session(true)

func _end_manipulation_session(clear_nodes: bool) -> void:
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_active = false
	_manipulation_mode = MANIPULATION_MODE.MOVE
	var region_to_restore: BrainRegion = _manipulation_region
	var plate_to_restore: UI_BrainMonitor_BrainRegion3D = _manipulation_plate_pair
	var plate_start: Vector3i = _manipulation_plate_start
	_manipulation_plate_pair = null
	_manipulation_plate_uuid = ""
	if clear_nodes and plate_to_restore != null and is_instance_valid(plate_to_restore):
		plate_to_restore.move_io_pair_anchor(plate_start)
	_manipulation_area = null
	_manipulation_region = null
	_clear_manipulation_group_previews()
	# Safety: ensure camera pan is restored if session ends while dragging.
	if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
		_pancake_cam.call("set_tank_pan_enabled", true)
	# Disconnect stored lambdas before freeing previews; prevents "Lambda capture freed" errors
	# when call_deferred calls queued by the lambda fire after the session ends.
	if is_instance_valid(_manipulation_preview):
		if _manipulation_moved_cb.is_valid() and _manipulation_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
		if _manipulation_resized_cb.is_valid() and _manipulation_preview.user_resized_preview.is_connected(_manipulation_resized_cb):
			_manipulation_preview.user_resized_preview.disconnect(_manipulation_resized_cb)
	if is_instance_valid(_manipulation_region_preview):
		if _manipulation_moved_cb.is_valid() and _manipulation_region_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_region_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
	if clear_nodes:
		if is_instance_valid(_manipulation_preview):
			_manipulation_preview.queue_free()
		if is_instance_valid(_manipulation_region_preview):
			_manipulation_region_preview.queue_free()
		if is_instance_valid(_manipulation_gizmo):
			_manipulation_gizmo.queue_free()
		if region_to_restore != null:
			var region_frame: Node3D = _brain_region_visualizations_by_ID.get(region_to_restore.region_ID, null)
			if region_frame != null and is_instance_valid(region_frame):
				if region_frame.has_method("set_collision_enabled"):
					region_frame.set_collision_enabled(true)
				region_frame.visible = true
	if _UI_layer_for_BM and _UI_layer_for_BM.has_method("clear_manipulation_position"):
		_UI_layer_for_BM.clear_manipulation_position()
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_gizmo = null
	_manipulation_group_start_positions.clear()
	_manipulation_group_anchor_pos = Vector3i.ZERO
	_manipulation_explicit_members.clear()
	_manipulation_is_core_cluster = false
	_manipulation_moved_cb = Callable()
	_manipulation_resized_cb = Callable()

func _setup_manipulation_group_previews(area: AbstractCorticalArea) -> void:
	var members: Array[AbstractCorticalArea] = _get_unit_group_members_in_same_region(area)
	if members.size() <= 1:
		return
	var is_peripheral_resize := _manipulation_mode == MANIPULATION_MODE.RESIZE and _is_isvi_peripheral(area)
	for member in members:
		if member == area:
			continue
		if is_peripheral_resize:
			member.ensure_unit_subunit_ids_from_cortical_id()
			if member.subunit_id == 4:
				continue
		_manipulation_group_start_positions[member] = member.coordinates_3D
		var preview: UI_BrainMonitor_InteractivePreview = create_preview(
			member.coordinates_3D,
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false
		)
		_manipulation_group_previews[member] = preview

func _update_manipulation_group_previews(current_pos: Vector3i) -> void:
	if _manipulation_group_previews.is_empty():
		return
	var delta = current_pos - _manipulation_group_anchor_pos
	for member in _manipulation_group_previews.keys():
		var preview: UI_BrainMonitor_InteractivePreview = _manipulation_group_previews[member]
		if preview == null or not is_instance_valid(preview):
			continue
		var start_pos: Vector3i = _manipulation_group_start_positions.get(member, member.coordinates_3D)
		preview.set_new_position(start_pos + delta)

## Updates group previews during resize (peripheral ISVI).
func _update_manipulation_group_resize_previews(new_dims: Vector3i) -> void:
	if _manipulation_group_previews.is_empty():
		return
	if _manipulation_mode != MANIPULATION_MODE.RESIZE:
		return
	for preview in _manipulation_group_previews.values():
		if preview == null or not is_instance_valid(preview):
			continue
		preview.set_new_dimensions(new_dims)

func _clear_manipulation_group_previews() -> void:
	for preview in _manipulation_group_previews.values():
		if preview != null and is_instance_valid(preview):
			preview.queue_free()
	_manipulation_group_previews.clear()

func _get_preview_static_body(preview: UI_BrainMonitor_InteractivePreview) -> StaticBody3D:
	if preview == null:
		return null
	var body := preview.find_child("CorticalArea_DDA_Body", true, false)
	return body as StaticBody3D

func _is_classifier_stamp_manipulation() -> bool:
	if _manipulation_area != null and _manipulation_area.is_classifier_sample_memory():
		return true
	if _manipulation_preview != null and _manipulation_preview.has_method("is_classifier_stamp_preview"):
		return _manipulation_preview.is_classifier_stamp_preview()
	return false


## Classifier stamp relocate gizmo sits below the area name (same rule as region previews under titles).
func _classifier_stamp_manipulation_gizmo_global_pos(body: StaticBody3D, axis_len: float) -> Vector3:
	var offset_x: float = (body.scale.x * 0.5) + (axis_len * 0.5)
	var half_y: float = absf(body.scale.y) * 0.5
	var label_center_y: float = DirectPointsRendererLib.friendly_name_label_center_y_from_volume_center(
		body.global_position.y,
		half_y
	)
	var label_half_height: float = SceneLabel3DLib.AREA_NAME_VISUAL_SCALE * 0.5
	var gizmo_y: float = (
		label_center_y
		- label_half_height
		- CLASSIFIER_STAMP_GIZMO_CLEARANCE_BELOW_LABEL
		- axis_len * CLASSIFIER_STAMP_GIZMO_AXIS_VERTICAL_INSET
	)
	return Vector3(body.global_position.x + offset_x, gizmo_y, body.global_position.z)


func _update_manipulation_gizmo_transform() -> void:
	if not _manipulation_active or _manipulation_gizmo == null:
		return
	if _manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair):
		var plate_anchor: Vector3 = _manipulation_plate_pair.global_position
		var plate_scale: float = _get_gizmo_scale_for_camera(plate_anchor)
		_manipulation_gizmo.scale = Vector3.ONE * plate_scale
		var plate_axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
		plate_axis_len *= plate_scale
		_manipulation_gizmo.global_position = plate_anchor
		if _pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
			_update_gizmo_action_handles(plate_axis_len)
		return
	# Brain region path (shared gizmo logic; different anchor source)
	if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
		var anchor: Vector3 = _manipulation_region_preview.get_manipulation_gizmo_anchor_global()
		var gizmo_scale: float = _get_gizmo_scale_for_camera(anchor)
		_manipulation_gizmo.scale = Vector3.ONE * gizmo_scale
		var axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
		axis_len *= gizmo_scale
		_manipulation_gizmo.global_position = anchor
		if _pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
			_update_gizmo_action_handles(axis_len)
		return
	# Cortical area path (unchanged)
	if _manipulation_preview == null:
		return
	var body := _get_preview_static_body(_manipulation_preview)
	if body == null:
		return
	var base_axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
	var gizmo_scale: float = _get_gizmo_scale_for_camera(body.global_position)
	var axis_len: float = base_axis_len * gizmo_scale
	# Two passes: placement depends on axis_len, so rescale at the placed position.
	for _pass in range(2):
		_manipulation_gizmo.scale = Vector3.ONE * gizmo_scale
		axis_len = base_axis_len * gizmo_scale
		if _is_classifier_stamp_manipulation():
			_manipulation_gizmo.global_position = _classifier_stamp_manipulation_gizmo_global_pos(body, axis_len)
		else:
			var offset_x: float = (body.scale.x * 0.5) + (axis_len * 0.5)
			_manipulation_gizmo.global_position = body.global_position + Vector3(offset_x, 0.0, 0.0)
		if _pass == 0:
			gizmo_scale = _get_gizmo_scale_for_camera(_manipulation_gizmo.global_position)
	if _pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
		_update_gizmo_action_handles(axis_len)

func _update_gizmo_action_handles(axis_len: float) -> void:
	if _pancake_cam == null or _manipulation_gizmo == null or not _manipulation_gizmo.has_method("update_close_handle"):
		return
	var camera_pos: Vector3 = _pancake_cam.global_position
	var toward_camera := (camera_pos - _manipulation_gizmo.global_position).normalized()
	var base_world_pos := _manipulation_gizmo.global_position + Vector3(0.0, -axis_len * 0.7, 0.0) + toward_camera * (axis_len * 0.6)
	var camera_right: Vector3 = _pancake_cam.global_transform.basis.x.normalized()
	var side_dir: Vector3 = camera_right - toward_camera * camera_right.dot(toward_camera)
	if side_dir.length_squared() < 0.000001:
		side_dir = toward_camera.cross(Vector3.UP).normalized()
	if side_dir.length_squared() < 0.000001:
		side_dir = Vector3.RIGHT
	side_dir = side_dir.normalized()
	var side_offset := side_dir * (axis_len * 0.30)
	var close_world_pos := base_world_pos - side_offset
	var accept_world_pos := base_world_pos + side_offset
	if _manipulation_gizmo.has_method("update_action_handles"):
		_manipulation_gizmo.update_action_handles(close_world_pos, accept_world_pos, camera_pos)
	else:
		_manipulation_gizmo.update_close_handle(close_world_pos, camera_pos)

func _get_gizmo_scale_for_camera(target_pos: Vector3) -> float:
	if _pancake_cam == null:
		return 1.0
	var ui_scale: float = 1.0
	if BV != null and BV.UI != null and BV.UI.loaded_theme_scale.x > 0.0:
		ui_scale = BV.UI.loaded_theme_scale.x
	return UI_BrainMonitor_RuntimeTransformGizmo.screen_constant_scale(
		_manipulation_gizmo.get_axis_length() if _manipulation_gizmo != null else 0.0,
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS_SCREEN_LENGTH_PX,
		ui_scale,
		_pancake_cam.world_units_per_pixel_at(target_pos)
	)

func _update_manipulation_capacity_warning() -> void:
	if not _manipulation_active or _manipulation_preview == null:
		return
	if _manipulation_mode != MANIPULATION_MODE.RESIZE:
		_manipulation_preview.set_warning_state(false)
		return
	var body := _get_preview_static_body(_manipulation_preview)
	if body == null:
		return
	var new_dims := Vector3i(int(round(body.scale.x)), int(round(body.scale.y)), int(round(body.scale.z)))
	new_dims.x = max(1, new_dims.x)
	new_dims.y = max(1, new_dims.y)
	new_dims.z = max(1, new_dims.z)
	_manipulation_preview.set_warning_state(_would_overflow_capacity(new_dims))

## Godot world position to FEAGI integer coordinates (matches [UI_BrainMonitor_BrainRegionPreview] Z flip).
func _feagi_vector3i_from_godot_world(p: Vector3) -> Vector3i:
	return Vector3i(int(round(p.x)), int(round(p.y)), int(round(-p.z)))

## Minimum distance from [param p] to the surface or interior of [param box].
func _distance_point_to_aabb(p: Vector3, box: AABB) -> float:
	var mn: Vector3 = box.position
	var mx: Vector3 = box.position + box.size
	var q := Vector3(clampf(p.x, mn.x, mx.x), clampf(p.y, mn.y, mx.y), clampf(p.z, mn.z, mx.z))
	return p.distance_to(q)

## Ray [param origin] + t * [param dir] intersects plane through [param plane_point] with normal [param plane_normal]. Returns t or -1 if parallel/invalid.
func _intersect_ray_plane_param(origin: Vector3, dir: Vector3, plane_point: Vector3, plane_normal: Vector3) -> float:
	var denom: float = dir.dot(plane_normal)
	if abs(denom) < 1e-8:
		return -1.0
	var t: float = (plane_point - origin).dot(plane_normal) / denom
	return t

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

## Helper for new-circuit placement: sample visible viewport points and pick the world hit with the highest
## clearance to existing cortical/region occupancy AABBs ("most empty" location).
func _find_most_empty_visible_hit_on_plane(
	vp: Vector2,
	bm_rect: Rect2,
	plane_point: Vector3,
	plane_normal: Vector3,
	occupancy: Array[AABB],
	occlusion_rects: Array[Rect2],
	grid_n: int,
	viewport_margin: float,
	apply_occlusion: bool
) -> Dictionary:
	var best_score: float = -1.0
	var best_clearance: float = -1.0
	var best_center_bias: float = 1e20
	var best_pocket_radius_px: float = -1.0
	var best_hit: Vector3 = Vector3.ZERO
	var u0: float = viewport_margin
	var u1: float = 1.0 - viewport_margin
	# If two candidates are similarly empty, prefer the one closer to viewport center.
	const CLEARANCE_TIE_SLACK: float = 6.0
	# Prioritize the largest visible screen-space pocket first (radius in pixels).
	const POCKET_TIE_SLACK_PX: float = 20.0
	for ix in grid_n:
		for iy in grid_n:
			var u: float = lerpf(u0, u1, (float(ix) + 0.5) / float(grid_n))
			var v: float = lerpf(u0, u1, (float(iy) + 0.5) / float(grid_n))
			var px: Vector2 = Vector2(u * vp.x, v * vp.y)
			var global_sample: Vector2 = px + bm_rect.position if bm_rect.has_area() else px
			if apply_occlusion and bm_rect.has_area():
				if _screen_point_occluded_in_root_viewport(global_sample, occlusion_rects):
					continue
			# Screen-space pocket radius: how far this sample is from viewport edges and occlusion blocks.
			var edge_dist_px: float = minf(minf(px.x, vp.x - px.x), minf(px.y, vp.y - px.y))
			var occ_dist_px: float = 1e20
			if bm_rect.has_area():
				for r in occlusion_rects:
					var clamped: Vector2 = Vector2(
						clampf(global_sample.x, r.position.x, r.position.x + r.size.x),
						clampf(global_sample.y, r.position.y, r.position.y + r.size.y)
					)
					var dpx: float = global_sample.distance_to(clamped)
					if dpx < occ_dist_px:
						occ_dist_px = dpx
			var pocket_radius_px: float = minf(edge_dist_px, occ_dist_px)
			var ro: Vector3 = _pancake_cam.project_ray_origin(px)
			var rd: Vector3 = _pancake_cam.project_ray_normal(px)
			var t: float = _intersect_ray_plane_param(ro, rd, plane_point, plane_normal)
			if t <= 0.0:
				continue
			var hit: Vector3 = ro + rd * t
			var clearance: float
			if occupancy.is_empty():
				clearance = 1.0
			else:
				clearance = 1e20
				for box in occupancy:
					var d: float = _distance_point_to_aabb(hit, box)
					if d < clearance:
						clearance = d
			# Prefer the center once emptiness is "good enough" to avoid edge hugging.
			var center_bias: float = absf(u - 0.5) + absf(v - 0.5)
			var adjusted: float = clearance - center_bias * 0.01
			if pocket_radius_px > best_pocket_radius_px + POCKET_TIE_SLACK_PX:
				best_pocket_radius_px = pocket_radius_px
				best_clearance = clearance
				best_center_bias = center_bias
				best_score = adjusted
				best_hit = hit
			elif pocket_radius_px >= best_pocket_radius_px - POCKET_TIE_SLACK_PX:
				if clearance > best_clearance + CLEARANCE_TIE_SLACK:
					best_pocket_radius_px = pocket_radius_px
					best_clearance = clearance
					best_center_bias = center_bias
					best_score = adjusted
					best_hit = hit
				elif clearance >= best_clearance - CLEARANCE_TIE_SLACK:
				# Similar emptiness: strongly prefer closer-to-middle candidate.
					if center_bias < best_center_bias or (
						is_equal_approx(center_bias, best_center_bias) and adjusted > best_score
					):
						best_pocket_radius_px = pocket_radius_px
						best_clearance = clearance
						best_center_bias = center_bias
						best_score = adjusted
						best_hit = hit
	return {
		"found": best_score >= 0.0,
		"score": best_score,
		"hit": best_hit,
		"pocket_radius_px": best_pocket_radius_px,
		"clearance": best_clearance,
		"center_bias": best_center_bias,
	}

## Suggests FEAGI 3D coordinates for a new circuit: samples the visible viewport on a plane facing the camera through the scene center and picks the point with the most clearance from existing geometry.
## Skips screen pixels covered by floating windows or other 2D UI when possible; samples only this widget's on-screen rect (split-view safe).
func suggest_feagi_position_for_new_circuit_visible_open_space() -> Vector3i:
	const GRID_N: int = 7
	const VIEWPORT_MARGIN: float = 0.08
	const OCC_PAD: float = 6.0
	const MIN_FEAGI_Y: int = 1
	const FALLBACK: Vector3i = Vector3i(0, 10, 0)
	if _pancake_cam == null:
		return FALLBACK
	var sv: SubViewport = $SubViewport as SubViewport
	if sv == null:
		return FALLBACK
	var vp: Vector2 = Vector2(sv.size)
	if vp.x < 1.0 or vp.y < 1.0:
		return FALLBACK
	var merged_scene: AABB = _compute_scene_aabb()
	var plane_point: Vector3
	if merged_scene.size != Vector3.ZERO and (merged_scene.size.x + merged_scene.size.y + merged_scene.size.z) >= 0.01:
		plane_point = merged_scene.get_center()
	else:
		plane_point = Vector3(0.0, 10.0, 0.0)
	var forward: Vector3 = (-_pancake_cam.global_transform.basis.z).normalized()
	var plane_normal: Vector3 = forward
	var occupancy: Array[AABB] = _collect_individual_occupancy_aabbs_for_placement(OCC_PAD)
	var occlusion_rects: Array[Rect2] = _collect_screen_occlusion_rects_for_brain_monitor()
	var bm_rect: Rect2 = Rect2()
	if BV != null and BV.WM != null:
		# WindowManager expects a Control anchor; this SubViewport is rendered by this
		# SubViewportContainer, so use self (Control) for root-viewport rect mapping.
		bm_rect = BV.WM.get_anchor_rect_for_placement(self)
	var split_open: bool = BV != null and BV.UI != null and BV.UI.has_method("is_split_view_open") and BV.UI.is_split_view_open()
	var hosted_in_split: bool = BV != null and BV.UI != null and BV.UI.has_method("_is_brain_monitor_under_cb_holder") and BV.UI._is_brain_monitor_under_cb_holder(self)
	var grid_n: int = GRID_N
	var viewport_margin: float = VIEWPORT_MARGIN
	# If this monitor is behind split UI, visible area can be a very thin edge strip.
	# Sample edges too (no inset) and denser grid so we can still find a valid visible point.
	if split_open and not hosted_in_split:
		grid_n = 11
		viewport_margin = 0.0
	var allow_occlusion_bypass: bool = true
	if BV != null and BV.UI != null and BV.UI.has_method("is_split_view_open"):
		# In split mode the divider lane is a hard non-visible strip: never bypass occlusion filtering.
		allow_occlusion_bypass = not BV.UI.is_split_view_open()
	var pass_list: Array[bool] = [true]
	if allow_occlusion_bypass:
		pass_list.append(false)
	var best_score: float = -1.0
	var best_hit: Vector3 = Vector3.ZERO
	for pass_use_occlusion in pass_list:
		var scan: Dictionary = _find_most_empty_visible_hit_on_plane(
			vp,
			bm_rect,
			plane_point,
			plane_normal,
			occupancy,
			occlusion_rects,
			grid_n,
			viewport_margin,
			pass_use_occlusion
		)
		if bool(scan.get("found", false)):
			best_score = float(scan.get("score", -1.0))
			best_hit = scan.get("hit", Vector3.ZERO)
			break
	if best_score < 0.0:
		return FALLBACK
	var best_feagi: Vector3i = _feagi_vector3i_from_godot_world(best_hit)
	best_feagi.y = maxi(MIN_FEAGI_Y, best_feagi.y)
	return best_feagi

## Allows external elements to create a brain region preview showing dual plates.
## [param auto_frame_on_create]: frame camera once after preview is added (e.g. edit/create region dialogs).
## [param auto_frame_on_interaction]: reframe while preview moves (keeps relocation in view during drag).
func create_brain_region_preview(
	brain_region: BrainRegion,
	initial_FEAGI_position: Vector3i,
	auto_frame_on_create: bool = true,
	auto_frame_on_interaction: bool = true
) -> UI_BrainMonitor_BrainRegionPreview:
	var preview: UI_BrainMonitor_BrainRegionPreview = UI_BrainMonitor_BrainRegionPreview.new()
	_node_3D_root.add_child(preview)  # Add to 3D scene root
	preview.setup(brain_region, initial_FEAGI_position)
	preview.tree_exiting.connect(_brain_region_preview_closing)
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


func _start_manipulation_drag(hit_body: StaticBody3D, bm_input_event: UI_BrainMonitor_InputEvent_Click) -> void:
	var has_preview := _manipulation_has_target()
	if not _manipulation_active or not has_preview or _manipulation_gizmo == null:
		return
	# Prevent camera pan (left-drag) while user is dragging gizmo.
	if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
		_pancake_cam.call("set_tank_pan_enabled", false)
	_manipulation_axis = int(hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS))
	_manipulation_dragging = true
	# Fixed axis origin for the entire drag; the gizmo moves with the preview, so using gizmo position
	# would cause param to shift each frame and produce choppy back-and-forth movement.
	_manipulation_axis_origin = _manipulation_gizmo.global_position
	# IMPORTANT: baseline must come from the current preview state, not the underlying cortical area,
	# because the user may be doing multiple drags before confirming/saving to FEAGI.
	_manipulation_start_pos = _manipulation_current_pos
	_manipulation_drag_start_pos = _manipulation_current_pos
	_manipulation_drag_start_dims = _manipulation_current_dims
	_manipulation_start_dims = _manipulation_current_dims
	_manipulation_start_param = _axis_param_from_ray(
		_manipulation_axis_origin,
		_axis_dir_world(_manipulation_axis),
		bm_input_event.get_ray_query()
	)
	# Parallel to the axis: there is no usable drag parameter. Do not start a drag
	# that would later subtract a camera-sized offset from the area location.
	if is_nan(_manipulation_start_param):
		_manipulation_dragging = false
		if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
			_pancake_cam.call("set_tank_pan_enabled", true)
		return
	if _manipulation_gizmo.has_method("set_axis_hovered"):
		_manipulation_gizmo.set_axis_hovered(_manipulation_axis)

func _process_manipulation_drag(bm_hover_event: UI_BrainMonitor_InputEvent_Hover) -> void:
	var has_preview := _manipulation_has_target()
	if not _manipulation_active or not _manipulation_dragging or not has_preview or _manipulation_gizmo == null:
		return
	var axis_dir := _axis_dir_world(_manipulation_axis)
	var ray_query := bm_hover_event.get_ray_query()
	var param := UI_BrainMonitor_RuntimeTransformGizmo.axis_drag_param(
		_manipulation_axis_origin,
		axis_dir,
		ray_query.from,
		ray_query.to
	)
	if is_nan(param):
		return
	var step_delta := int(round(param - _manipulation_start_param))
	if step_delta == 0:
		return
	# One bad sample must not teleport the area. A parallel-axis fallback used to
	# report the camera's X offset (tens of thousands of voxels) as a single step.
	var max_step := 512
	if _pancake_cam != null:
		max_step = int(maxf(512.0, _pancake_cam.global_position.distance_to(_manipulation_axis_origin) * 0.5))
	if absi(step_delta) > max_step:
		return

	# Apply incrementally to avoid snapping back/forth due to rounding jitter in ray projection.
	# After applying, advance the baseline so subsequent hover events are relative to the latest applied state.
	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		var new_pos := _manipulation_current_pos
		match _manipulation_axis:
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
				new_pos.x += step_delta
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
				new_pos.y += step_delta
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
				new_pos.z += step_delta
		_manipulation_current_pos = new_pos
		if _manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair):
			_manipulation_plate_pair.move_io_pair_anchor(new_pos)
		elif _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
			_manipulation_region_preview.update_position_with_new_FEAGI_coordinate(new_pos)
		else:
			_manipulation_preview.set_new_position(new_pos)
		_update_manipulation_position_label()
	else:
		var new_dims := _manipulation_current_dims
		match _manipulation_axis:
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
				new_dims.x = max(1, new_dims.x + step_delta)
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
				new_dims.y = max(1, new_dims.y + step_delta)
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
				new_dims.z = max(1, new_dims.z + step_delta)
		_manipulation_current_dims = new_dims
		_manipulation_preview.set_new_dimensions(new_dims)
		_update_manipulation_position_label()

	_manipulation_start_param += float(step_delta)
	_manipulation_start_pos = _manipulation_current_pos
	_manipulation_start_dims = _manipulation_current_dims

func _update_manipulation_position_label() -> void:
	_ensure_ui_overlay()
	if _UI_layer_for_BM == null:
		return
	# Do not overwrite when mouse is over gizmo (close or axis) - hover handler shows that
	if _is_mouse_over_gizmo():
		return
	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		if _manipulation_region != null and _UI_layer_for_BM.has_method("show_manipulation_position_region"):
			_UI_layer_for_BM.show_manipulation_position_region(_manipulation_region, _manipulation_current_pos)
		elif _manipulation_area != null and _UI_layer_for_BM.has_method("show_manipulation_position"):
			_UI_layer_for_BM.show_manipulation_position(_manipulation_area, _manipulation_current_pos)
	elif _manipulation_mode == MANIPULATION_MODE.RESIZE and _manipulation_area != null and _UI_layer_for_BM.has_method("show_manipulation_dimensions"):
		_UI_layer_for_BM.show_manipulation_dimensions(_manipulation_area, _manipulation_current_dims)

func _finish_manipulation_drag_and_confirm(force_commit: bool = false) -> void:
	if not _manipulation_active:
		return
	_manipulation_dragging = false
	# Re-enable camera pan now that gizmo drag ended.
	if _pancake_cam != null and _pancake_cam.has_method("set_tank_pan_enabled"):
		_pancake_cam.call("set_tank_pan_enabled", true)
	# External preview mode (Create windows): commit preview position only, never send FEAGI update.
	if _manipulation_external_preview_mode:
		# End preview relocation via the dedicated stop path so gizmo/action handles are always freed.
		if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
			_stop_external_preview_relocation(_manipulation_region_preview, true)
		elif _manipulation_preview != null and is_instance_valid(_manipulation_preview):
			_stop_external_preview_relocation(_manipulation_preview, false)
		elif is_instance_valid(_manipulation_gizmo):
			# Defensive cleanup if preview was freed externally before accept.
			_manipulation_gizmo.queue_free()
			_manipulation_gizmo = null
			_manipulation_active = false
			_manipulation_external_preview_mode = false
			_manipulation_external_position_changed = Callable()
			if _UI_layer_for_BM and _UI_layer_for_BM.has_method("clear_manipulation_position"):
				_UI_layer_for_BM.clear_manipulation_position()
		return
	if _manipulation_plate_pair != null:
		if not is_instance_valid(_manipulation_plate_pair) or FeagiCore == null or FeagiCore.requests == null:
			_end_manipulation_session(true)
			return
		if _manipulation_current_pos == _manipulation_plate_start and not force_commit:
			_end_manipulation_session(true)
			return
		_apply_io_plate_move(_manipulation_current_pos)
		return
	# Cortical area: original guards. Brain region: separate guards.
	if _manipulation_region != null:
		if _manipulation_region_preview == null or not is_instance_valid(_manipulation_region_preview) or FeagiCore == null or FeagiCore.requests == null:
			return
	else:
		if _manipulation_area == null or _manipulation_preview == null or FeagiCore == null or FeagiCore.requests == null:
			return
	var candidate_pos := _manipulation_current_pos
	var candidate_dims := _manipulation_current_dims

	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		if candidate_pos == _manipulation_drag_start_pos and not force_commit:
			_end_manipulation_session(true)
			return
		if _manipulation_region != null:
			_apply_region_move(candidate_pos)
		else:
			_apply_move(candidate_pos)
		return

	# RESIZE
	if candidate_dims == _manipulation_drag_start_dims and not force_commit:
		_end_manipulation_session(true)
		return
	if _would_overflow_capacity(candidate_dims):
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Resize blocked",
			"Cannot apply: resize would exceed NPU capacity.\n\nReduce dimensions or free up neurons elsewhere."
		))
		return
	if force_commit:
		_apply_resize(candidate_dims)
		return
	_prompt_confirm_and_apply_resize(candidate_dims)

func _apply_move(new_pos: Vector3i) -> void:
	if _manipulation_is_core_cluster:
		await _apply_core_cluster_move(new_pos)
		return
	var selected_members: Array[AbstractCorticalArea] = _manipulation_explicit_members
	if selected_members.size() > 1:
		await _apply_group_move(selected_members, new_pos)
		return
	var before_pos: Vector3i = _manipulation_area.coordinates_3D
	var moved_id: StringName = _manipulation_area.cortical_ID
	var payload := {"coordinates_3d": FEAGIUtils.vector3i_to_array(new_pos)}
	var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(moved_id, payload)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"FEAGI rejected the update.\n\n%s\n%s" % [details[0], details[1]]
		))
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved position but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
		return
	# Update local cache so BV visuals move immediately.
	if _manipulation_area != null:
		_manipulation_area.FEAGI_change_coordinates_3D(new_pos)
		_manipulation_area.FEAGI_change_dimensions_3D(_manipulation_current_dims)
		_record_position_edit(PositionEdit.cortical_3d_moves(
			"Move",
			[moved_id] as Array[StringName],
			[before_pos] as Array[Vector3i],
			[new_pos] as Array[Vector3i]
		))
	_end_manipulation_session(true)

func _manipulation_has_target() -> bool:
	return _manipulation_preview != null \
		or (_manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview)) \
		or (_manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair))

## Relocate gizmo for an agent IO plate pair. The plate and its areas follow the gizmo live.
func start_io_plate_relocation(pair: UI_BrainMonitor_BrainRegion3D) -> void:
	if pair == null or not pair.has_io_pair_spec():
		return
	var spec: Dictionary = pair.io_pair_spec()
	if not IOPlatesLib.move_available(spec):
		return
	if _manipulation_active:
		_end_manipulation_session(true)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = null
	_manipulation_area = null
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_plate_pair = pair
	_manipulation_plate_uuid = String(spec.get("uuid", ""))
	_manipulation_plate_start = spec["anchor"]
	_manipulation_start_pos = _manipulation_plate_start
	_manipulation_current_pos = _manipulation_plate_start
	_manipulation_group_anchor_pos = _manipulation_plate_start
	if _pancake_cam != null:
		_pancake_cam.current = true
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	if _pancake_cam != null and not _pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)

func _apply_io_plate_move(new_pos: Vector3i) -> void:
	var uuid: String = _manipulation_plate_uuid
	var result: FeagiRequestOutput = await FeagiCore.requests.move_io_plates(uuid, new_pos)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"FEAGI rejected the plate move.\n\n%s\n%s" % [details[0], details[1]]
		))
		_end_manipulation_session(true)
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved position but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
	# The pair already sits at new_pos; keep it there and re-read the plates from FEAGI.
	_manipulation_plate_start = new_pos
	_end_manipulation_session(true)
	if is_instance_valid(self) and is_inside_tree():
		_request_io_plates_refresh()

func _apply_region_move(new_pos: Vector3i) -> void:
	if _manipulation_region == null or _manipulation_region.current_parent_region == null:
		_end_manipulation_session(true)
		return
	var before_pos: Vector3i = _manipulation_region.coordinates_3D
	var region_id: StringName = _manipulation_region.region_ID
	var result: FeagiRequestOutput = await FeagiCore.requests.edit_region_object(
		_manipulation_region,
		_manipulation_region.current_parent_region,
		_manipulation_region.friendly_name,
		"",
		_manipulation_region.coordinates_2D,
		new_pos
	)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"FEAGI rejected the region update.\n\n%s\n%s" % [details[0], details[1]]
		))
		_end_manipulation_session(true)
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved position but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
	if _manipulation_region != null:
		_manipulation_region.FEAGI_change_coordinates_3D(new_pos)
		var region_edit := PositionEdit.new()
		region_edit.label = "Move"
		region_edit.add_region_3d(region_id, before_pos, new_pos)
		_record_position_edit(region_edit)
	_end_manipulation_session(true)

## Persists only the power core position; slaved cores follow via [_refresh_core_cluster_layout].
func _apply_core_cluster_move(new_pos: Vector3i) -> void:
	if _manipulation_area == null or not (AbstractCorticalArea.is_power_area(_manipulation_area.cortical_ID) \
			or _manipulation_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR):
		_end_manipulation_session(true)
		return
	var before_pos: Vector3i = _manipulation_area.coordinates_3D
	var moved_id: StringName = _manipulation_area.cortical_ID
	var payload := {"coordinates_3d": FEAGIUtils.vector3i_to_array(new_pos)}
	var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(moved_id, payload)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"FEAGI rejected the update.\n\n%s\n%s" % [details[0], details[1]]
		))
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved position but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
		return
	_manipulation_area.FEAGI_change_coordinates_3D(new_pos)
	_manipulation_area.FEAGI_change_dimensions_3D(_manipulation_current_dims)
	_record_position_edit(PositionEdit.cortical_3d_moves(
		"Move",
		[_manipulation_area.cortical_ID] as Array[StringName],
		[before_pos] as Array[Vector3i],
		[new_pos] as Array[Vector3i]
	))
	_refresh_core_cluster_layout()
	_end_manipulation_session(true)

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

## Apply a move to all subunits in the same unit.
func _apply_group_move(members: Array[AbstractCorticalArea], new_pos: Vector3i) -> void:
	if members.is_empty():
		return
	var base_pos = _manipulation_area.coordinates_3D
	var delta = new_pos - base_pos
	var failed: Array[StringName] = []
	var moved_ids: Array[StringName] = []
	var moved_befores: Array[Vector3i] = []
	var moved_afters: Array[Vector3i] = []
	for area in members:
		var before_pos: Vector3i = area.coordinates_3D
		var target_pos: Vector3i = before_pos + delta
		var payload := {"coordinates_3d": FEAGIUtils.vector3i_to_array(target_pos)}
		var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(area.cortical_ID, payload)
		if result.has_errored:
			failed.append(area.cortical_ID)
			continue
		area.FEAGI_change_coordinates_3D(target_pos)
		moved_ids.append(area.cortical_ID)
		moved_befores.append(before_pos)
		moved_afters.append(target_pos)
	_record_position_edit(PositionEdit.cortical_3d_moves("Move", moved_ids, moved_befores, moved_afters))
	if not failed.is_empty():
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"Failed to move %d/%d subunits.\n\n%s" % [failed.size(), members.size(), ", ".join(failed)]
		))
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved positions but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
		return
	_end_manipulation_session(true)

func _prompt_confirm_and_apply_resize(new_dims: Vector3i) -> void:
	var resize_plan = _build_resize_plan(_manipulation_area, new_dims)
	if resize_plan.is_empty():
		return
	var msg := "Save new size for '%s'?\n\nFrom: %s\nTo:   %s" % [str(_manipulation_area.friendly_name), str(_manipulation_start_dims), str(new_dims)]
	if _manipulation_area != null and _is_isvi_peripheral(_manipulation_area):
		msg += "\n\nThis will resize all peripheral vision subunits (excluding the center)."
	var accept := func() -> void:
		if _manipulation_area != null and _is_isvi_peripheral(_manipulation_area):
			await _apply_isvi_peripheral_resize(_manipulation_area, new_dims)
			return
		var payload: Dictionary = resize_plan["payload"]
		var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(_manipulation_area.cortical_ID, payload)
		if result.has_errored:
			var details = result.decode_response_as_generic_error_code()
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Resize failed",
				"FEAGI rejected the update.\n\n%s\n%s" % [details[0], details[1]]
			))
			return
		var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
		if save_result.has_errored:
			var save_details = save_result.decode_response_as_generic_error_code()
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Save failed",
				"Saved size but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
			))
			return
		# Update local cache so BV visuals resize immediately.
		if _manipulation_area != null:
			_apply_resize_to_cache(_manipulation_area, resize_plan)
		_end_manipulation_session(true)
	BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup("Confirm Resize", msg, accept, "Save", "Cancel"))

func _apply_resize(new_dims: Vector3i) -> void:
	if _manipulation_area != null and _is_isvi_peripheral(_manipulation_area):
		await _apply_isvi_peripheral_resize(_manipulation_area, new_dims)
		return
	var resize_plan = _build_resize_plan(_manipulation_area, new_dims)
	if resize_plan.is_empty():
		return
	var payload: Dictionary = resize_plan["payload"]
	var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(_manipulation_area.cortical_ID, payload)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Resize failed",
			"FEAGI rejected the update.\n\n%s\n%s" % [details[0], details[1]]
		))
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved size but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
		return
	# Update local cache so BV visuals resize immediately.
	if _manipulation_area != null:
		_apply_resize_to_cache(_manipulation_area, resize_plan)
		_clear_neuron_selections_for_area(_manipulation_area)
		_refresh_io_positioning_after_resize(_manipulation_area)
	_end_manipulation_session(true)

func _is_isvi_peripheral(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	area.ensure_unit_subunit_ids_from_cortical_id()
	var subtype := area.cortical_subtype.replace("\u0000", "").strip_edges()
	if subtype != "isvi":
		return false
	return area.subunit_id in [0, 1, 2, 3, 5, 6, 7, 8]

func _apply_isvi_peripheral_resize(area: AbstractCorticalArea, new_dims: Vector3i) -> void:
	var members: Array[AbstractCorticalArea] = _get_unit_group_members_in_same_region(area)
	if members.is_empty():
		return
	var resize_plan = _build_resize_plan(area, new_dims)
	if resize_plan.is_empty():
		return
	var failed: Array[StringName] = []
	for member in members:
		member.ensure_unit_subunit_ids_from_cortical_id()
		if member.subunit_id == 4:
			continue
		var payload: Dictionary = resize_plan["payload"]
		var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(member.cortical_ID, payload)
		if result.has_errored:
			failed.append(member.cortical_ID)
			continue
		_apply_resize_to_cache(member, resize_plan)
		_clear_neuron_selections_for_area(member)
	if not failed.is_empty():
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Resize failed",
			"Failed to resize %d/%d peripheral subunits.\n\n%s" % [
				failed.size(),
				members.size() - 1,
				", ".join(failed)
			]
		))
		return
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	if save_result.has_errored:
		var save_details = save_result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Save failed",
			"Saved sizes but failed to save genome.\n\n%s\n%s" % [save_details[0], save_details[1]]
		))
		return
	_refresh_io_positioning_after_resize(area)
	_end_manipulation_session(true)

func _build_resize_plan(area: AbstractCorticalArea, new_dims: Vector3i) -> Dictionary:
	if area == null:
		return {}
	if area is IPUCorticalArea or area is OPUCorticalArea:
		var device_count: int = _resolve_device_count_for_resize(area, new_dims)
		if device_count <= 0:
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Resize unavailable",
				"Device count is not available for I/O cortical area '%s'." % str(area.friendly_name)
			))
			return {}
		if new_dims.z % device_count != 0:
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Resize blocked",
				"Depth must be a multiple of device count (%d) for '%s'." % [
					device_count,
					str(area.friendly_name)
				]
			))
			return {}
		var per_device_dims = Vector3i(new_dims.x, new_dims.y, int(new_dims.z / device_count))
		return {
			"payload": {"cortical_dimensions_per_device": FEAGIUtils.vector3i_to_array(per_device_dims)},
			"per_device_dims": per_device_dims,
			"total_dims": new_dims
		}
	return {
		"payload": {"cortical_dimensions": FEAGIUtils.vector3i_to_array(new_dims)},
		"total_dims": new_dims
	}

func _apply_resize_to_cache(area: AbstractCorticalArea, resize_plan: Dictionary) -> void:
	if area == null or resize_plan.is_empty():
		return
	if resize_plan.has("total_dims"):
		area.FEAGI_change_dimensions_3D(resize_plan["total_dims"])
	if resize_plan.has("per_device_dims"):
		if area is IPUCorticalArea:
			(area as IPUCorticalArea).FEAGI_set_cortical_dimensions_per_device(resize_plan["per_device_dims"])
		elif area is OPUCorticalArea:
			(area as OPUCorticalArea).FEAGI_set_cortical_dimensions_per_device(resize_plan["per_device_dims"])

func _clear_neuron_selections_for_area(area: AbstractCorticalArea) -> void:
	if area == null or BV == null or BV.UI == null:
		return
	var brain_monitors: Array[UI_BrainMonitor_3DScene] = BV.UI.get_all_visible_brain_monitors()
	for bm in brain_monitors:
		if bm == null:
			continue
		var viz = bm.get_cortical_area_visualization(String(area.cortical_ID))
		if viz != null:
			viz.clear_all_neuron_selection_states()

func _refresh_io_positioning_after_resize(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	if area is IPUCorticalArea or area is OPUCorticalArea:
		UI_BrainMonitor_BrainRegion3D.refresh_all_brain_regions_positioning()

func _resolve_device_count_for_resize(area: AbstractCorticalArea, new_dims: Vector3i) -> int:
	var device_count: int = 0
	var per_device_dims: Vector3i = Vector3i.ZERO
	if area is IPUCorticalArea:
		device_count = (area as IPUCorticalArea).device_count
		per_device_dims = (area as IPUCorticalArea).cortical_dimensions_per_device
	elif area is OPUCorticalArea:
		device_count = (area as OPUCorticalArea).device_count
		per_device_dims = (area as OPUCorticalArea).cortical_dimensions_per_device
	if device_count > 0:
		return device_count
	if per_device_dims.z > 0 and new_dims.z > 0 and new_dims.z % per_device_dims.z == 0:
		return int(new_dims.z / per_device_dims.z)
	var current_dims: Vector3i = area.dimensions_3D
	if per_device_dims.z > 0 and current_dims.z > 0 and current_dims.z % per_device_dims.z == 0:
		return int(current_dims.z / per_device_dims.z)
	return -1

func _would_overflow_capacity(candidate_dims: Vector3i) -> bool:
	if _manipulation_area == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	var old_count: int = _manipulation_area.neuron_count
	var new_count: int = AbstractCorticalArea.get_neuron_count(candidate_dims, float(_manipulation_area.cortical_neuron_per_vox_count))
	var projected_total: int = FeagiCore.feagi_local_cache.neuron_count_current - old_count + new_count
	return projected_total > FeagiCore.feagi_local_cache.neuron_count_max

func _axis_dir_world(axis: int) -> Vector3:
	match axis:
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
			return Vector3.RIGHT
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
			return Vector3.UP
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
			# FEAGI +Z maps to Godot -Z (FORWARD) in this project (renderer flips Z).
			return Vector3.FORWARD
		_:
			return Vector3.RIGHT

## Returns the scalar parameter (in world units) along the axis line through origin that is closest to the mouse ray.
func _axis_param_from_ray(axis_origin: Vector3, axis_dir: Vector3, ray_query: PhysicsRayQueryParameters3D) -> float:
	return UI_BrainMonitor_RuntimeTransformGizmo.axis_drag_param(axis_origin, axis_dir, ray_query.from, ray_query.to)


#endregion


#region Quick Connect Guide Curve
## Starts a live curved guide from a source cortical area's center to the mouse pointer
func start_quick_connect_guide(source_area: AbstractCorticalArea) -> void:
	"""
	Start rendering a 3D curved guide line from the given source cortical area's center.
	The guide's end will follow the mouse tip using world ray hits while active.
	"""
	if source_area == null:
		return
	# Resolve the cortical area's visualization in this brain monitor
	var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(source_area.cortical_ID)
	if viz == null:
		return
	# Compute world-space start at the cortical area's center
	var start_pos: Vector3 = viz._get_cortical_area_center_position()
	if start_pos == Vector3.ZERO:
		return
	# Reset any previous guide
	stop_quick_connect_guide()
	_qc_guide_start = start_pos
	_qc_guide_node = Node3D.new()
	_qc_guide_node.name = "QC_Guide"
	_node_3D_root.add_child(_qc_guide_node)
	# Create (once) a neutral, bright material similar to our connection visuals
	if _qc_guide_material == null:
		_qc_guide_material = _create_qc_guide_material()
	_qc_guide_active = true
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	# Initialize with a tiny segment to avoid a frame of emptiness
	update_quick_connect_guide(_qc_guide_start)

## Updates the live guide's end position; call on hover world hit updates.
## [param preserve_end] keeps a classifier stamp anchor from being shortened by the distance cap.
func update_quick_connect_guide(end_pos: Vector3, preserve_end: bool = false) -> void:
	"""
	Update the guide curve end point. No-ops if guide is not active.
	"""
	if not _qc_guide_active or _qc_guide_node == null:
		return
	_rebuild_qc_guide_curve(_qc_guide_start, end_pos, preserve_end or _qc_guide_end_locked)

## Hold the quick-connect end on [param area]'s volume center (the classifier stamp).
## Returns true when this scene has that volume. The source scene locks its guide;
## a split-view scene locks the bridge that continues into it.
func stick_quick_connect_end_to_area(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	var viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(area.cortical_ID)
	if viz == null:
		return false
	var end_pos: Vector3 = viz.get_volume_world_center()
	if not _qc_guide_active:
		return false
	_qc_guide_end_locked = true
	_qc_guide_locked_end = end_pos
	_qc_guide_current_radius = _qc_guide_radius_thick
	_set_quick_connect_guide_color(true)
	update_quick_connect_guide(end_pos, true)
	return true

## Drop a classifier end lock. The source guide is freed separately by [method stop_quick_connect_guide].
func release_quick_connect_end_stick() -> void:
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	_qc_bridge_end_locked = false
	_qc_bridge_locked_end = Vector3.ZERO
	if not _qc_guide_active:
		_clear_bridge_segment()

## Stops and clears the live guide curve if present
func stop_quick_connect_guide() -> void:
	"""
	Stop rendering the guide and free any guide nodes.
	"""
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	_qc_bridge_end_locked = false
	_qc_bridge_locked_end = Vector3.ZERO
	if _qc_guide_node != null:
		_qc_guide_node.queue_free()
		_qc_guide_node = null
	_qc_guide_active = false
	_clear_bridge_segment()

## Internal: rebuilds the guide from start to end as a Bézier arc using thin cylinder segments.
## [param preserve_end] leaves the endpoint on a classifier stamp instead of clamping it short.
func _rebuild_qc_guide_curve(start_pos: Vector3, end_pos: Vector3, preserve_end: bool = false) -> void:
	# Clear old segments
	for child in _qc_guide_node.get_children():
		child.queue_free()
	# Compute a pleasing upward arc
	var raw_direction := (end_pos - start_pos)
	var raw_length := raw_direction.length()
	var distance := raw_length if preserve_end else clamp(raw_length, _qc_guide_min_distance, _qc_guide_max_distance)
	# Clamp end point to max distance to avoid runaway curves
	var direction := raw_direction
	if not preserve_end and raw_length > distance:
		direction = raw_direction.normalized() * distance
		end_pos = start_pos + direction
	var mid := (start_pos + end_pos) / 2.0
	# Limit arc height and keep proportional for near distances
	var arc_height := clamp(distance * 0.35, 0.5, _qc_guide_max_arc_height)
	var control := mid + Vector3(0.0, arc_height, 0.0)
	# Create segments along a quadratic Bézier
	var num_segments := 12
	for i in range(num_segments):
		var t1 := float(i) / float(num_segments)
		var t2 := float(i + 1) / float(num_segments)
		var p1 := _quadratic_bezier(start_pos, control, end_pos, t1)
		var p2 := _quadratic_bezier(start_pos, control, end_pos, t2)
		var seg := _create_qc_guide_segment(p1, p2, i)
		_qc_guide_node.add_child(seg)

## Internal: create a thin cylinder segment aligned between two points
func _create_qc_guide_segment(start_pos: Vector3, end_pos: Vector3, idx: int) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "QC_GuideSegment_" + str(idx)
	var direction := (end_pos - start_pos)
	var seg_len := max(0.001, direction.length())
	var center := (start_pos + end_pos) / 2.0
	var cyl := CylinderMesh.new()
	cyl.top_radius = _qc_guide_current_radius
	cyl.bottom_radius = _qc_guide_current_radius
	cyl.height = seg_len
	cyl.radial_segments = 6
	cyl.rings = 1
	mesh_instance.mesh = cyl
	mesh_instance.position = center
	# Align cylinder Y axis with direction
	if direction.length() > 0.001:
		var n := direction.normalized()
		var up := Vector3.UP
		if abs(n.dot(Vector3.UP)) > 0.9:
			up = Vector3.FORWARD
		var right := up.cross(n).normalized()
		var corrected_up := n.cross(right).normalized()
		mesh_instance.basis = Basis(right, n, corrected_up)
	mesh_instance.material_override = _qc_guide_material
	return mesh_instance

## Internal: material for the guide (neutral bright, semi-transparent)
func _create_qc_guide_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	m.emission = Color(0.9, 0.9, 0.9)
	m.emission_enabled = true
	m.emission_energy_multiplier = 2.4
	m.flags_unshaded = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## Bridge: create or update a segment from a local start to the current endpoint
func _update_or_create_bridge_segment(start_pos: Vector3, end_pos: Vector3) -> void:
	if _qc_bridge_node == null:
		_qc_bridge_node = Node3D.new()
		_qc_bridge_node.name = "QC_Bridge"
		_node_3D_root.add_child(_qc_bridge_node)
	# Ensure we have a white guide material in this scene too
	if _qc_guide_material == null:
		_qc_guide_material = _create_qc_guide_material()
	_qc_bridge_active = true
	# Rebuild curved bridge using SAME logic as main guide
	_rebuild_qc_bridge_curve(start_pos, end_pos, _qc_bridge_end_locked)

## Bridge: clear if exists
func _clear_bridge_segment() -> void:
	if _qc_bridge_node != null:
		_qc_bridge_node.queue_free()
		_qc_bridge_node = null
	_qc_bridge_active = false

## Bridge: build Bezier curve identical to the main guide, but into the bridge node.
## [param preserve_end] keeps a locked classifier stamp from being shortened.
func _rebuild_qc_bridge_curve(start_pos: Vector3, end_pos: Vector3, preserve_end: bool = false) -> void:
	# Clear old segments
	for child in _qc_bridge_node.get_children():
		child.queue_free()
	# Compute arc with same clamping rules
	var raw_direction := (end_pos - start_pos)
	var raw_length := raw_direction.length()
	var distance := raw_length if preserve_end else clamp(raw_length, _qc_guide_min_distance, _qc_guide_max_distance)
	var direction := raw_direction
	if not preserve_end and raw_length > distance:
		direction = raw_direction.normalized() * distance
		end_pos = start_pos + direction
	var mid := (start_pos + end_pos) / 2.0
	var arc_height := clamp(distance * 0.35, 0.5, _qc_guide_max_arc_height)
	var control := mid + Vector3(0.0, arc_height, 0.0)
	# Create segments along a quadratic Bezier
	var num_segments := 12
	for i in range(num_segments):
		var t1 := float(i) / float(num_segments)
		var t2 := float(i + 1) / float(num_segments)
		var p1 := _quadratic_bezier(start_pos, control, end_pos, t1)
		var p2 := _quadratic_bezier(start_pos, control, end_pos, t2)
		var seg := _create_qc_guide_segment(p1, p2, i)
		_qc_bridge_node.add_child(seg)

## Debug: log QC points
func _log_qc_guide_points(kind: String, start_pos: Vector3, end_pos: Vector3, over_cortical: bool) -> void:
	var cam := _pancake_cam
	var vp_mouse: Vector2 = $SubViewport.get_mouse_position()
	print("[QC_", kind, "] scene=", name, " cam_pos=", (cam.global_position if cam else Vector3.ZERO),
		" start=", start_pos, " end=", end_pos, " mouse_px=", vp_mouse, " over_cortical=", over_cortical)

## Internal: set color of guide based on hover validity (green on cortical, red otherwise)
func _set_quick_connect_guide_color(is_valid_target: bool) -> void:
	if _qc_guide_material == null:
		return
	# Adjust thickness instead of color to avoid confusion with conn. semantics
	_qc_guide_current_radius = _qc_guide_radius_thick if is_valid_target else _qc_guide_radius_thin
	# Optionally add a subtle emission change for feedback without semantic color
	_qc_guide_material.emission_energy = 3.0 if is_valid_target else 2.2

## Internal: quadratic Bézier interpolation used for the arc
func _quadratic_bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	# Guard against out-of-range t values due to float inaccuracy
	var tt: float = float(clamp(t, 0.0, 1.0))
	var u: float = 1.0 - tt
	return u * u * p0 + 2.0 * u * tt * p1 + tt * tt * p2
#endregion


#region Invariant core cluster layout (power anchor + fixed row; binder plate)

func _can_apply_core_cluster_layout() -> bool:
	return _monitor_is_root_scene()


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

func _find_power_core_area_in_cache() -> AbstractCorticalArea:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if ca is AbstractCorticalArea and AbstractCorticalArea.is_power_area((ca as AbstractCorticalArea).cortical_ID):
			return ca as AbstractCorticalArea
	return null

func _find_core_area_by_special_name(special_name: String) -> AbstractCorticalArea:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if ca is AbstractCorticalArea:
			var a := ca as AbstractCorticalArea
			if AbstractCorticalArea.get_special_core_area_name(a.cortical_ID) == special_name:
				return a
	return null

func _collect_present_core_cluster_areas_ordered() -> Array[AbstractCorticalArea]:
	var out: Array[AbstractCorticalArea] = []
	for row_name in AbstractCorticalArea.CORE_CLUSTER_ROW_ORDER:
		var ca := _find_core_area_by_special_name(row_name)
		if ca != null:
			out.append(ca)
	return out

var _last_logged_modulator_row_count: int = -1

func _schedule_core_cluster_layout_refresh() -> void:
	if _core_cluster_layout_refresh_pending:
		return
	_core_cluster_layout_refresh_pending = true
	call_deferred("_deferred_refresh_core_cluster_layout")

func _deferred_refresh_core_cluster_layout() -> void:
	_core_cluster_layout_refresh_pending = false
	_refresh_core_cluster_layout()

func _on_power_core_area_coordinates_changed(_new_pos: Vector3i) -> void:
	_schedule_core_cluster_layout_refresh()

## Modulator membership depends on current_parent_region, which the cache may link after the viz is created.
func _on_modulator_parent_region_updated(_old_region, _new_region) -> void:
	_schedule_core_cluster_layout_refresh()

## Places non-power reserved cores on a fixed row relative to power and lays out the modulator trigger row; updates binder plates. Only power coords come from FEAGI.
func _refresh_core_cluster_layout() -> void:
	var power: AbstractCorticalArea = _find_power_core_area_in_cache() if _can_apply_core_cluster_layout() else null
	if power != null:
		for row_name in AbstractCorticalArea.CORE_CLUSTER_ROW_ORDER:
			if row_name == "power":
				continue
			var slave := _find_core_area_by_special_name(row_name)
			if slave == null:
				continue
			var pos := AbstractCorticalArea.core_cluster_computed_feagi_position(slave.cortical_ID, power.coordinates_3D)
			if slave.coordinates_3D != pos:
				slave.FEAGI_change_coordinates_3D(pos)
			# Slaved cores do not auto-follow coordinates_3D_updated on the DirectPoints renderer (API coords can disagree
			# with the fixed row layout). Always snap the visualization to the computed plate position.
			var slave_viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(slave.cortical_ID))
			if slave_viz != null and is_instance_valid(slave_viz):
				slave_viz.set_new_position(pos)
	# Modulator trigger row: visual positions only (cache keeps stored coordinates).
	var mod_layout: Dictionary = _modulator_row_layout()
	if mod_layout.size() != _last_logged_modulator_row_count:
		_last_logged_modulator_row_count = mod_layout.size()
		print("[MOD-ROW] region=%s root=%s members=%d plate=%s" % [
			String(_representing_region.region_ID) if _representing_region != null else "none",
			str(_can_apply_core_cluster_layout()),
			mod_layout.size(),
			"core" if _can_apply_core_cluster_layout() else "own"])
	for mod_id in mod_layout.keys():
		var mod_viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(String(mod_id))
		if mod_viz != null and is_instance_valid(mod_viz):
			mod_viz.set_new_position(mod_layout[mod_id])
	call_deferred("_update_core_cluster_plate_transform")

## MODULATOR areas that are direct children of the region this monitor represents.
func _collect_modulator_row_areas() -> Array[AbstractCorticalArea]:
	var out: Array[AbstractCorticalArea] = []
	if _representing_region == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return out
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		var a := ca as AbstractCorticalArea
		if a != null and a.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and _is_area_direct_child_of_representing_region(a):
			out.append(a)
	return out

## Visual FEAGI positions of the modulator row (id -> Vector3i, sorted by ID). Power-anchored on the root monitor when a power core exists, else anchored at the first modulator.
func _modulator_row_layout() -> Dictionary:
	var stored: Dictionary = {}
	for a in _collect_modulator_row_areas():
		stored[a.cortical_ID] = a.coordinates_3D
	if stored.is_empty():
		return stored
	var power: AbstractCorticalArea = _find_power_core_area_in_cache() if _can_apply_core_cluster_layout() else null
	return AbstractCorticalArea.modulator_row_layout(stored, power.coordinates_3D if power != null else null)

func _create_row_plate(plate_name: String) -> MeshInstance3D:
	var plate := MeshInstance3D.new()
	plate.name = plate_name
	plate.mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.32, 0.42, 0.52, 0.24)
	mat.emission_enabled = true
	mat.emission = Color(0.18, 0.26, 0.34, 1.0)
	mat.emission_energy = 0.4
	mat.flags_unshaded = true
	mat.flags_transparent = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.flags_do_not_receive_shadows = true
	plate.material_override = mat
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node_3D_root.add_child(plate)
	return plate

## Sizes and places a row plate under [param areas]' volumes; hidden when fewer than [param min_members] have a volume.
func _fit_row_plate(plate: MeshInstance3D, areas: Array, min_members: int) -> void:
	var xs: Array[float] = []
	var zs: Array[float] = []
	var ys: Array[float] = []
	for ca in areas:
		var viz := get_cortical_area_visualization(String((ca as AbstractCorticalArea).cortical_ID))
		if viz == null or not is_instance_valid(viz):
			continue
		var gp: Vector3 = viz.get_volume_world_center()
		xs.append(gp.x)
		zs.append(gp.z)
		ys.append(gp.y)
	if xs.size() < min_members or xs.is_empty():
		plate.visible = false
		return
	var min_x: float = xs[0]
	var max_x: float = xs[0]
	var min_z: float = zs[0]
	var max_z: float = zs[0]
	var sum_y: float = ys[0]
	for i in range(1, xs.size()):
		min_x = minf(min_x, xs[i])
		max_x = maxf(max_x, xs[i])
		min_z = minf(min_z, zs[i])
		max_z = maxf(max_z, zs[i])
		sum_y += ys[i]
	var cy: float = sum_y / float(ys.size())
	const pad: float = 3.0
	const min_span: float = 6.0
	var width: float = maxf(max_x - min_x + pad * 2.0, min_span)
	var depth: float = maxf(max_z - min_z + pad * 2.0, min_span)
	var height: float = 0.4
	var mesh := plate.mesh as BoxMesh
	if mesh != null:
		mesh.size = Vector3(width, height, depth)
	plate.global_position = Vector3((min_x + max_x) * 0.5, cy - 1.8, (min_z + max_z) * 0.5)
	plate.visible = true

func _ensure_core_cluster_plate() -> void:
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		return
	_core_cluster_plate = _create_row_plate("CoreClusterBinderPlate")

func _ensure_modulator_plate() -> void:
	if _modulator_plate != null and is_instance_valid(_modulator_plate):
		return
	_modulator_plate = _create_row_plate("ModulatorRowPlate")

## Root: the core plate spans the core row plus the modulator row. Subregion tab: its own modulator row gets a separate plate.
func _update_core_cluster_plate_transform() -> void:
	_update_core_cluster_plate_transform_inner()
	_place_unassigned_pair_by_core_plate()


func _update_core_cluster_plate_transform_inner() -> void:
	if _node_3D_root == null:
		return
	var modulators: Array[AbstractCorticalArea] = _collect_modulator_row_areas()
	if _can_apply_core_cluster_layout():
		if _modulator_plate != null and is_instance_valid(_modulator_plate):
			_modulator_plate.visible = false
		_ensure_core_cluster_plate()
		var members: Array = _collect_present_core_cluster_areas_ordered()
		members.append_array(modulators)
		_fit_row_plate(_core_cluster_plate, members, 2)
		return
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		_core_cluster_plate.visible = false
	if modulators.is_empty():
		if _modulator_plate != null and is_instance_valid(_modulator_plate):
			_modulator_plate.visible = false
		return
	_ensure_modulator_plate()
	_fit_row_plate(_modulator_plate, modulators, 1)

func _teardown_core_cluster_plate() -> void:
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		_core_cluster_plate.queue_free()
	_core_cluster_plate = null
	if _modulator_plate != null and is_instance_valid(_modulator_plate):
		_modulator_plate.queue_free()
	_modulator_plate = null

#endregion


#region Cache Responses

# NOTE: Cortical area movements, resizes, and renames are handled by the [UI_BrainMonitor_CorticalArea]s themselves!

func _add_cortical_area(area: AbstractCorticalArea, allow_external: bool = false) -> UI_BrainMonitor_CorticalArea:
	# print("🚨 _add_cortical_area() CALLED for area: %s in brain monitor instance %d (region: %s)" % [area.cortical_ID, get_instance_id(), _representing_region.friendly_name])  # Suppressed - causes output overflow
	if area == null:
		return null
	var isolated_target: bool = _is_isolated_target_area(area)
	if _isolated_cortical_area != null and not isolated_target:
		return null
	# No sweep over every existing area here: that made loading N areas quadratic. This area is checked just below, and an
	# area that turns into a hidden classifier internal later is caught by [method _on_area_classifier_hide_inputs_changed].
	if not isolated_target and _area_hidden_as_memory_in_this_monitor(area):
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
				return existing_viz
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
	_mark_name_geometry_membership_changed()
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
	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		var parent_cb := Callable(self, "_on_modulator_parent_region_updated")
		if not area.parent_region_updated.is_connected(parent_cb):
			area.parent_region_updated.connect(parent_cb)
	if AbstractCorticalArea.is_power_area(area.cortical_ID) or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		var power_cb := Callable(self, "_on_power_core_area_coordinates_changed")
		if not area.coordinates_3D_updated.is_connected(power_cb):
			area.coordinates_3D_updated.connect(power_cb)
	_schedule_core_cluster_layout_refresh()
	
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


func release_external_io_visualization(viz: UI_BrainMonitor_CorticalArea) -> void:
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
	if parent_node != null:
		parent_node.remove_child(viz)
	viz.queue_free()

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
	_mark_name_geometry_membership_changed()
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
	_mark_name_geometry_membership_changed()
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
	var areas: Dictionary = cache.cortical_areas.available_cortical_areas
	for classifier_raw in classifiers.values():
		var classifier: GenomeClassifier = classifier_raw
		if classifier == null:
			continue
		_collect_classifier_alias_entries(classifier, areas, entries, seen, center_cache)
	return entries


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
	_mark_name_geometry_membership_changed()
	_schedule_core_cluster_layout_refresh()

func _ensure_external_io_plates() -> void:
	if _representing_region == null or _node_3D_root == null or not ExternalRegionIOLib.should_build_external_io_plates(_monitor_is_root_scene()):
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
	_external_io_plates.setup_external_io(_representing_region)


## Asks FEAGI for the per-agent IO plate layout. An error or 404 means the feature is absent:
## the root scene then keeps today's free IPU and OPU volumes.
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
	apply_io_plates_response(body)
	if _io_plates_request_again:
		_io_plates_request_again = false
		_request_io_plates_refresh()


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
	if signature == _io_plates_signature and not _io_plate_pairs.is_empty():
		return
	_clear_io_plate_pairs()
	_io_plates_parsed = parsed
	_io_plates_signature = signature
	_build_io_plate_pairs(parsed)


func _build_io_plate_pairs(parsed: Dictionary) -> void:
	if _node_3D_root == null or _representing_region == null or not _monitor_is_root_scene():
		return
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	for spec in parsed["pairs"]:
		var pair: UI_BrainMonitor_BrainRegion3D = region_script.new()
		_node_3D_root.add_child(pair)
		pair.setup_io_pair(_representing_region, spec)
		_io_plate_pairs.append(pair)
	_place_unassigned_pair_by_core_plate()


## The Unassigned pair follows the core plate: left of it with a gap, set back so it never overlaps.
## Until the core plate exists the pair keeps its fallback anchor; this runs again when the core
## plate is (re)fitted.
func _place_unassigned_pair_by_core_plate() -> void:
	if _core_cluster_plate == null or not is_instance_valid(_core_cluster_plate) or not _core_cluster_plate.visible:
		return
	var mesh := _core_cluster_plate.mesh as BoxMesh
	if mesh == null:
		return
	for pair in _io_plate_pairs:
		if pair == null or not is_instance_valid(pair) or not pair.has_io_pair_spec():
			continue
		if pair.io_pair_spec().get("kind") != IOPlatesLib.KIND_UNASSIGNED:
			continue
		var anchor: Vector3i = IOPlatesLib.unassigned_anchor_feagi(_core_cluster_plate.global_position, mesh.size, pair.io_pair_total_width())
		if anchor != pair.io_pair_spec().get("anchor"):
			pair.move_io_pair_anchor(anchor)


## What this monitor has drawn right now (see SceneSummary.gd). Read-only.
func scene_summary(include_area_ids: bool) -> Dictionary:
	var region_frames: Array = _brain_region_visualizations_by_ID.values()
	var area_ids: Array = []
	for cortical_id in _cortical_visualizations_by_ID.keys():
		area_ids.append(String(cortical_id))
	return SceneSummaryLib.summarize(_io_plate_pairs, region_frames, area_ids, include_area_ids)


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


## Click on an agent plate: quick menu with Forget agent. Unassigned plates have no menu.
func _on_io_plate_clicked(pair: UI_BrainMonitor_BrainRegion3D, bm_input_event: UI_BrainMonitor_InputEvent_Click) -> void:
	if not bm_input_event.button_pressed:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	var spec: Dictionary = pair.io_pair_spec()
	if spec.get("kind") != IOPlatesLib.KIND_AGENT or BV == null or BV.WM == null:
		return
	BV.WM.spawn_io_plate_menu(spec, _unlock_io_plates.bind(String(spec["uuid"])), start_io_plate_relocation.bind(pair))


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
	if region_frame != null and region_frame.has_method("has_io_pair_spec") and region_frame.has_io_pair_spec():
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
	
	return region_frame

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

func _on_brain_region_double_clicked(brain_region: BrainRegion) -> void:
	# TODO: Implement navigation/diving into brain region (future tab system)
	pass
	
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
	var rid: StringName = _representing_region.region_ID
	var fresh: Variant = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(rid)
	if fresh == null or not (fresh is BrainRegion):
		return
	var new_region: BrainRegion = fresh as BrainRegion
	if new_region == _representing_region:
		return
	_disconnect_representing_region_dynamic_signals(_representing_region)
	_representing_region = new_region
	_connect_representing_region_dynamic_signals(_representing_region)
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


## Desktop WS Type 11 applies to MultiMeshes registered on AbstractCorticalArea; schedule rebuild after BM recreates nodes.
## Guard dedupes the deferred *work* when several signal handlers fire per frame, but every call still
## registers one owed pause-release in [member _ws_fastpath_resync_pause_ends_owed] so a caller whose
## [method FeagiCore.bv_begin_visual_rebuild_pause] gets coalesced into an already-pending resync is
## still guaranteed a matching release (see [method _deferred_invoke_ws_fastpath_rebuild]).
func _schedule_ws_fastpath_resync_after_cortical_visuals_refresh() -> void:
	_ws_fastpath_resync_pause_ends_owed += 1
	if _ws_fastpath_resync_pending:
		return
	_ws_fastpath_resync_pending = true
	call_deferred("_deferred_invoke_ws_fastpath_rebuild")


func _deferred_invoke_ws_fastpath_rebuild() -> void:
	_ws_fastpath_resync_pending = false
	var pause_ends_owed: int = _ws_fastpath_resync_pause_ends_owed
	_ws_fastpath_resync_pause_ends_owed = 0
	if FeagiCore == null:
		# No FeagiCore reference means [method FeagiCore.bv_begin_visual_rebuild_pause] could not have
		# run either, so there is nothing outstanding to release.
		return
	var sink: FEAGIVisualizationSink = FeagiCore.network.visualization_sink if FeagiCore.network != null else null
	if sink == null:
		# Paired with [method FeagiCore.bv_begin_visual_rebuild_pause]; release all owed pauses if the
		# network/visualization sink node is gone before rebuild.
		for _i in range(pause_ends_owed):
			FeagiCore.bv_end_visual_rebuild_pause_one()
		return
	sink.request_bv_fastpath_cache_rebuild(pause_ends_owed)


## Drops every cortical volume node and clears the ID map. Caller must call [method _add_missing_cortical_area_visualizations] next.
func _teardown_all_cortical_area_visualizations() -> void:
	_dbg_full_teardown_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] full cortical teardown #%d (partial reconciles so far: %d)" % [_dbg_full_teardown_count, _dbg_partial_reconcile_count])
	_teardown_core_cluster_plate()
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
	if FeagiCore != null and FeagiCore.network != null and FeagiCore.network.visualization_sink != null:
		FeagiCore.bv_begin_visual_rebuild_pause()
	_teardown_all_cortical_area_visualizations()
	_add_missing_cortical_area_visualizations()
	_schedule_ws_fastpath_resync_after_cortical_visuals_refresh()


## Partial reload: keeps existing visuals; [method _add_missing_cortical_area_visualizations] removes stale / hidden
## ones and adds missing ones. Pause/resync stay 1:1 with the full path. Returns true when the visual set changed.
func _reconcile_cortical_visualizations_after_cache_touch() -> bool:
	if FeagiCore != null and FeagiCore.network != null and FeagiCore.network.visualization_sink != null:
		FeagiCore.bv_begin_visual_rebuild_pause()
	var ids_before: Array = _cortical_visualizations_by_ID.keys()
	_add_missing_cortical_area_visualizations()
	_schedule_ws_fastpath_resync_after_cortical_visuals_refresh()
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
	# volume, unregisters DirectPoints on [AbstractCorticalArea], and races [method request_bv_fastpath_cache_rebuild]
	# — the classic broken IPU / sensory state after embodiment. Full rebuild is reserved for genome replace, region reloads and ID remaps; hash-driven cortical/classifier refreshes only reconcile (and only when the cache saw a real change).
	call_deferred("_create_missing_brain_region_visualizations")
	# FeagiCore already requests a fast-path rebuild; one more deferred pass after this frame so new region plates register.
	_schedule_ws_fastpath_resync_after_cortical_visuals_refresh()


## Cache replacement event handler - refreshes all cortical area connections AND creates new brain regions.
## Heavy teardown+rebuild is coalesced via [method _request_coalesced_cache_rebuild] so multiple cache
## signals in one frame produce a single rebuild. The suspend push here is balanced by the deferred release
## below (1:1 per handler), so the indicator-suspend depth stays correct regardless of how many signals fire.
func _on_cache_replaced_refresh_all_connections() -> void:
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
	_ensure_external_io_plates()
	_rebuild_io_plate_pairs_if_volumes_replaced()
	# Force refresh connections for hovered areas and any Shift-held mapping lines.
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			cortical_viz.refresh_neural_connections_if_shown()
	call_deferred("_update_all_cortical_area_label_positions_to_camera_edge")
	_schedule_core_cluster_layout_refresh()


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
			_representing_region = fresh_region
	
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
		var is_direct_member = _is_area_direct_child_of_representing_region(area)
		var memory_hide_at_root = _area_hidden_as_memory_in_this_monitor(area)
		var subtree_keeps_viz = is_direct_member and not memory_hide_at_root
		var is_io_child = _is_area_input_output_of_child_region(area)
		var is_io_self = _is_area_input_output_of_region(area)
		var is_reserved_core: bool = _should_show_feagi_invariant_core_in_this_monitor(area)
		var is_root_io_volume: bool = _should_show_root_io_volume(area)
		var kept_on_external_plates: bool = (_external_io_plates != null and is_instance_valid(_external_io_plates) and _external_io_plates.holds_external_area(area)) or _io_plate_pair_holds_area(area)
		if not subtree_keeps_viz and not is_io_child and not is_io_self and not is_reserved_core and not is_root_io_volume and not kept_on_external_plates:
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
		call_deferred("_update_all_cortical_area_label_positions_to_camera_edge")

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
				if existing_plate_region != region:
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

## Manual trigger for creating missing brain region visualizations (for debugging)
func force_create_missing_regions() -> void:
	print("BrainMonitor 3D Scene: 🔧 MANUAL TRIGGER - Force creating missing brain region visualizations")
	_create_missing_brain_region_visualizations()
	
	var refreshed_count = 0
	for cortical_viz in _all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			# Hide any existing connections
			cortical_viz._hide_neural_connections()
			
			if cortical_viz.neural_connections_should_show():
				cortical_viz._show_neural_connections()
				refreshed_count += 1
	
	print("BrainMonitor 3D Scene: ✅ Manual refresh completed for ", refreshed_count, " areas")


func _ensure_voxel_synapse_overlay() -> Node3D:
	if _voxel_synapse_overlay != null and is_instance_valid(_voxel_synapse_overlay):
		return _voxel_synapse_overlay
	if _node_3D_root == null:
		return null
	var overlay := Node3D.new()
	overlay.name = "VoxelSynapseOverlay"
	overlay.set_meta("bv_exclude_from_scene_aabb", true)
	_node_3D_root.add_child(overlay)
	_voxel_synapse_overlay = overlay
	return overlay


func clear_voxel_synapse_visualization() -> void:
	for n in _voxel_synapse_curve_nodes:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_voxel_synapse_curve_nodes.clear()


## JSON numbers are often float (e.g. 3.0); coerce so voxel indices match the genome volume.
func _synapse_payload_coord_to_int(v: Variant) -> int:
	if v == null:
		return 0
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT:
		return int(round(v))
	if typeof(v) == TYPE_STRING:
		return int(round(String(v).to_float()))
	return int(round(float(v)))


func _psp_byte_is_inhibitory(psp_value: Variant) -> bool:
	var p: int = int(round(float(psp_value)))
	p = p & 0xFF
	if p >= 128:
		p -= 256
	return p < 0


## Inhibitory/excitatory classification for voxel synapse visuals.
## FEAGI payloads may encode inhibition via `synapse_type` (authoritative), while PSP can stay positive.
func _synapse_is_inhibitory(syn: Dictionary) -> bool:
	if syn.has("synapse_type"):
		var st: int = _synapse_payload_coord_to_int(syn.get("synapse_type", 0))
		# FEAGI convention: 0 = excitatory, 1 = inhibitory
		if st == 1:
			return true
		if st == 0:
			return false
	return _psp_byte_is_inhibitory(syn.get("postsynaptic_potential", 0))


func _voxel_synapses_array_from_payload(v: Variant) -> Array:
	if v is Array:
		return v
	return []

## Extract queried voxel coordinate from payload.
## Prefer `voxel_coordinate` (canonical API response field), then fall back to top-level x/y/z.
func _payload_query_voxel_coord(d: Dictionary) -> Vector3i:
	var vc_raw: Variant = d.get("voxel_coordinate", null)
	if vc_raw is Array:
		var vc: Array = vc_raw
		if vc.size() >= 3:
			return Vector3i(
				_synapse_payload_coord_to_int(vc[0]),
				_synapse_payload_coord_to_int(vc[1]),
				_synapse_payload_coord_to_int(vc[2])
			)
	return Vector3i(
		_synapse_payload_coord_to_int(d.get("x", 0)),
		_synapse_payload_coord_to_int(d.get("y", 0)),
		_synapse_payload_coord_to_int(d.get("z", 0))
	)

## Extract a neuron coordinate from one entry in `neurons[]`; fallback to `default_coord` if fields are missing.
func _payload_neuron_coord(nd: Dictionary, default_coord: Vector3i) -> Vector3i:
	if nd.has("x") and nd.has("y") and nd.has("z"):
		return Vector3i(
			_synapse_payload_coord_to_int(nd.get("x", default_coord.x)),
			_synapse_payload_coord_to_int(nd.get("y", default_coord.y)),
			_synapse_payload_coord_to_int(nd.get("z", default_coord.z))
		)
	return default_coord


## Builds arcs from `/v1/cortical_area/voxel_neurons` JSON: outgoing from query voxel to targets, incoming from sources to query voxel.
func rebuild_voxel_synapse_visualization_from_api_payload(d: Dictionary) -> void:
	clear_voxel_synapse_visualization()
	var q_cid: String = str(d.get("cortical_id", ""))
	if q_cid.is_empty():
		return
	var q_viz: UI_BrainMonitor_CorticalArea = get_cortical_area_visualization(q_cid)
	if q_viz == null:
		return
	var q_coord: Vector3i = _payload_query_voxel_coord(d)
	var qx: int = q_coord.x
	var qy: int = q_coord.y
	var qz: int = q_coord.z
	var overlay := _ensure_voxel_synapse_overlay()
	if overlay == null:
		return
	var line_idx: int = 0
	var neurons_raw: Variant = d.get("neurons", [])
	if not (neurons_raw is Array):
		return
	for neuron in neurons_raw:
		if not (neuron is Dictionary):
			continue
		var nd: Dictionary = neuron
		var neuron_coord: Vector3i = _payload_neuron_coord(nd, Vector3i(qx, qy, qz))
		var neuron_world: Vector3 = q_viz.feagi_voxel_center_world_position(neuron_coord)
		for syn in _voxel_synapses_array_from_payload(nd.get("outgoing_synapses")):
			if syn is Dictionary:
				_add_one_voxel_synapse_line(q_viz, neuron_world, syn as Dictionary, true, line_idx, overlay)
				line_idx += 1
		for syn in _voxel_synapses_array_from_payload(nd.get("incoming_synapses")):
			if syn is Dictionary:
				_add_one_voxel_synapse_line(q_viz, neuron_world, syn as Dictionary, false, line_idx, overlay)
				line_idx += 1


func _add_one_voxel_synapse_line(
	query_viz: UI_BrainMonitor_CorticalArea,
	query_world: Vector3,
	syn: Dictionary,
	is_outgoing: bool,
	line_idx: int,
	parent_3d: Node3D
) -> void:
	var peer_cid: String
	var px: int
	var py: int
	var pz: int
	if is_outgoing:
		peer_cid = str(syn.get("target_cortical_id", "")).strip_edges()
		px = _synapse_payload_coord_to_int(syn.get("target_x", 0))
		py = _synapse_payload_coord_to_int(syn.get("target_y", 0))
		pz = _synapse_payload_coord_to_int(syn.get("target_z", 0))
	else:
		peer_cid = str(syn.get("source_cortical_id", "")).strip_edges()
		px = _synapse_payload_coord_to_int(syn.get("source_x", 0))
		py = _synapse_payload_coord_to_int(syn.get("source_y", 0))
		pz = _synapse_payload_coord_to_int(syn.get("source_z", 0))
	if peer_cid.is_empty():
		return
	var query_cid: String = ""
	if query_viz.cortical_area != null:
		query_cid = String(query_viz.cortical_area.cortical_ID)
	var peer_viz: UI_BrainMonitor_CorticalArea = query_viz if peer_cid == query_cid else get_cortical_area_visualization(peer_cid)
	if peer_viz == null:
		return
	var peer_world: Vector3 = peer_viz.feagi_voxel_center_world_position(Vector3i(px, py, pz))
	var start_w: Vector3
	var end_w: Vector3
	if is_outgoing:
		start_w = query_world
		end_w = peer_world
	else:
		start_w = peer_world
		end_w = query_world
	# Build voxel synapse curves in world-space (top_level) so parent transform changes cannot skew endpoints.
	var start_p: Vector3 = start_w
	var end_p: Vector3 = end_w
	if start_p.distance_squared_to(end_p) < 1e-8:
		# Same voxel (self-synapse): short vertical stub so the Bezier pipeline stays non-degenerate.
		end_p = start_w + Vector3(0.0, 0.4, 0.0)
	var is_inhibitory: bool = _synapse_is_inhibitory(syn)
	var dir_tag: String = "out" if is_outgoing else "in"
	var line_id: StringName = StringName("VS_%d_%s" % [line_idx, dir_tag])
	# Same Bezier arc for intra-area (recursive) and inter-area: voxel center to voxel center.
	var curve: Node3D = query_viz.create_voxel_level_synapse_visualization_curve(start_p, end_p, line_id, is_inhibitory, 0.0)
	curve.top_level = true
	parent_3d.add_child(curve)
	_voxel_synapse_curve_nodes.append(curve)

#endregion
