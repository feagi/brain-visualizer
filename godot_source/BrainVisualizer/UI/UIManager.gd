extends Node
class_name UIManager
## Manages UI aspects of BV as a whole

const PREFAB_CB: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.tscn")
const EscapeSelectionDismissLib = preload("res://addons/UI_BrainMonitor/EscapeSelectionDismiss.gd")
const MOUSE_CONTEXT_MARGIN_PX: int = 10
const MOUSE_CONTEXT_HEIGHT_PX: int = 44

# TODO dev menu - build_settings_object



## public var references and init for this object
#region References and Init

var window_manager:
	get: return _window_manager
var notification_system: NotificationSystem:
	get: return _notification_system
var top_bar: TopBar:
	get: return _top_bar
var root_UI_view: UIView:
	get: return _root_UI_view
var selection_system: SelectionSystem:
	get: return _selection_system
var genome_history: GenomeHistory = GenomeHistory.new()
var genome_saver: GenomeSaver = GenomeSaver.new()
var explorer: Explorer = Explorer.new()
var workspace: Workspace = Workspace.new()
var _position_history_busy: bool = false
# Main brain monitor instance - public access
var temp_root_bm: UI_BrainMonitor_3DScene = null
var qc_guide_source_bm: UI_BrainMonitor_3DScene = null
var qc_last_source_scene_name: String = ""
var qc_last_source_start: Vector3 = Vector3.ZERO
var qc_last_source_end: Vector3 = Vector3.ZERO
var qc_last_bridge_scene_name: String = ""
var qc_last_bridge_start: Vector3 = Vector3.ZERO
var qc_last_bridge_end: Vector3 = Vector3.ZERO

# Session-scoped last created cortical position (for prefill nudging)
var last_created_cortical_location: Vector3i = Vector3i.ZERO
var last_created_cortical_size: Vector3i = Vector3i.ZERO

func qc_log_both() -> void:
	print("[QC_BOTH] src_scene=", qc_last_source_scene_name,
		" src_start=", qc_last_source_start,
		" src_end=", qc_last_source_end,
		" br_scene=", qc_last_bridge_scene_name,
		" br_start=", qc_last_bridge_start,
		" br_end=", qc_last_bridge_end)

var _top_bar: TopBar
var _window_manager
var _root_UI_view: UIView
var _notification_system: NotificationSystem
var _version_label: Label
var _mouse_context_label: Label
var voxel_capture_wanted: bool = false ## Inspect > Voxel Selection Capture
var _active_hover_bm: UI_BrainMonitor_3DScene = null

# CRITICAL: Track whether 3D scene has been successfully instantiated
# This prevents hiding the loading screen before the 3D scene is actually ready
var _3d_scene_instantiated: bool = false
var _selection_system: SelectionSystem
var _temp_bm_holder: UI_Capsules_Capsule
var _temp_bm_camera_pos: Vector3 = Vector3(0,0,0)
var _temp_bm_camera_rot: Vector3
var _fps_label: Label
var _loading_status_label: Label
## What the user fired last with Space: "msec", and "neurons" as cortical id -> coordinates.
var fired_by_hand: Dictionary = {}
var _manual_stim_pending_workers: Dictionary = {}
var _manual_stim_timeouts: Dictionary = {}
var _genome_confirm_retry_in_flight: bool = false
var _startup_scale_locked_by_endpoint: bool = false
## What the user picked, relative to the system's own scale, so it carries over to another monitor. 0 = automatic.
var _user_scale_factor: float = 0.0
## Below 1 while the window has too little room for the full-size interface.
var _room_factor: float = 0.0
var _rescale_timer: Timer = null

var _connection_inspector_stop_layer: CanvasLayer
var _connection_inspector_stop_button: Button
## True while the shared bottom-right Stop Inspector button belongs to live voxel inspector.
var _stop_overlay_for_live_inspector: bool = false
## True while live synapse inspector owns the view and area-to-area mapping curves must stay hidden.
var _suppress_cortical_mapping_for_live_synapse: bool = false
var _camera_presentation_layer: CanvasLayer
var _camera_presentation_reset_button: Button
var _camera_presentation_prev_button: Button
var _camera_presentation_play_pause_button: Button
var _camera_presentation_next_button: Button
var _camera_presentation_close_button: Button
var _camera_presentation_controller: WindowDeveloperOptionsPartCameraAnimations = null
const CameraShotLib = preload("res://addons/UI_BrainMonitor/CameraShot.gd")
var _camera_shot: CameraShotLib = null
var _voxel_capture_layer: CanvasLayer
var _voxel_capture_summary_label: Label
var _voxel_capture_preview_text: TextEdit
var _voxel_capture_copy_button: Button
var _voxel_capture_close_button: Button
var _voxel_capture_selected_by_area: Dictionary[StringName, Dictionary] = {}
const VOXEL_CAPTURE_MIN_VISIBLE_VOXELS: int = 2
var _area_firing_recorder: AreaFiringVoxelRecorder
var _area_firing_recorder_layer: CanvasLayer
var _area_firing_recorder_status_label: Label
var _area_firing_recorder_areas_label: Label
var _area_firing_recorder_start_button: Button
var _area_firing_recorder_stop_button: Button
var _area_firing_recorder_close_button: Button
var area_firing_recorder_wanted: bool = false ## Inspect > Area Firing Recorder

const RESCALE_DEBOUNCE_SEC: float = 0.25

## Top bar "brain activity" tool: global connection curves vs voxel-level API inspector.
enum BRAIN_MONITOR_ACTIVITY_MODE { GLOBAL_NEURAL_CONNECTIONS = 0, VOXEL_INSPECTOR = 1, MEMORY_INSPECTOR = 2, CORTICAL_INSPECTOR = 3 }

var brain_monitor_activity_mode: BRAIN_MONITOR_ACTIVITY_MODE = BRAIN_MONITOR_ACTIVITY_MODE.GLOBAL_NEURAL_CONNECTIONS
var _voxel_inspector_fetch_generation: int = 0
var _live_voxel_inspector_generation: int = 0
var _live_voxel_key: String = ""
var _live_voxel_text: String = ""
var _live_voxel_inflight: bool = false
var _live_voxel_hovering: bool = false
var _live_voxel_mouse_pos: Vector2 = Vector2.ZERO
var _live_voxel_overlay: UI_BrainMonitor_Overlay = null
## Brain monitor under the cursor. Synapse arcs are drawn here so plate and off-plate areas share one view.
var _live_voxel_brain_monitor: UI_BrainMonitor_3DScene = null
var _live_voxel_cortical_id: String = ""
var _live_voxel_coord: Vector3i = Vector3i.ZERO
var _live_voxel_area_name: String = ""
var _live_voxel_payload: Dictionary = {}
## True while the 3D synapse arcs were drawn for the hovered voxel, not the Inspect payload.
var _live_synapse_viz_active: bool = false
var _live_synapse_drawn_key: String = ""
## Fire-time membrane sample for the hovered voxel. Null until a visualization frame includes it.
var _live_firing_sample: Variant = null
var _memory_inspector_fetch_generation: int = 0
var _memory_neuron_fetch_generation: int = 0


func _enter_tree():
	_screen_size = get_viewport().get_visible_rect().size
	get_viewport().size_changed.connect(_update_screen_size)
	_find_possible_scales()
	_user_scale_factor = UserLayout.read("interface", "scale_factor", 0.0)
	_rescale_timer = Timer.new()
	_rescale_timer.one_shot = true
	_rescale_timer.wait_time = RESCALE_DEBOUNCE_SEC
	_rescale_timer.timeout.connect(_apply_interface_scale)
	add_child(_rescale_timer)
	get_viewport().size_changed.connect(_on_display_changed)
	get_window().dpi_changed.connect(_on_display_changed)
	_apply_interface_scale()
	# Restoring the window can move BV to another monitor a few frames after the start.
	_on_display_changed()

func _process(_delta: float):
	if _fps_label:
		var fps = Engine.get_frames_per_second()
		_fps_label.text = "%d FPS" % fps

func _ready():
	_notification_system = $NotificationSystem
	_top_bar = $TopBar
	_window_manager = $FloatingWindowsLayer/WindowManager
	_version_label = $VersionLabel
	_root_UI_view = $CB_Holder/UIView
	_selection_system = SelectionSystem.new()
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(_selection_system.drop_removed_area)
	_selection_system.highlighted_objects_changed.connect(_on_selection_highlighted_objects_changed)
	_loading_status_label = $LoadingScreenOverlayLayer/TempLoadingScreen/LoadingOverlay/VBoxContainer/StatusLabel
	
	_version_label.text = Time.get_datetime_string_from_unix_time(BVVersion.brain_visualizer_timestamp)
	_top_bar.resized.connect(_top_bar_resized)
	_setup_workspace()
	get_viewport().gui_focus_changed.connect(func(control: Control) -> void:
		if control is LineEdit and Input.is_key_pressed(KEY_TAB): # tabbed into: typing replaces what is there
			(control as LineEdit).select_all.call_deferred())
	
	_setup_connection_inspector_stop_overlay()
	_setup_camera_presentation_overlay()
	_setup_voxel_capture_overlay()
	_setup_area_firing_recorder_overlay()
	for layer: CanvasLayer in [_connection_inspector_stop_layer, _camera_presentation_layer, _voxel_capture_layer, _area_firing_recorder_layer]:
		workspace.add_view(layer.get_child(0) as Control)
	
	# Connect cortical area cache signals
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_added.connect(_proxy_notification_cortical_area_added)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(_proxy_notification_cortical_area_removed)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(_on_genome_object_removed)
	FeagiCore.feagi_local_cache.brain_regions.region_about_to_be_removed.connect(_on_genome_object_removed)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mass_updated.connect(_proxy_notification_cortical_area_updated)
	#FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mappings_changed.connect(_proxy_notification_mappings_updated)
	FeagiCore.feagi_local_cache.morphologies.morphology_added.connect(_proxy_notification_morphology_added)
	FeagiCore.feagi_local_cache.morphologies.morphology_about_to_be_removed.connect(_proxy_notification_morphology_removed)
	#FeagiCore.feagi_local_cache.morphologies.morphology_updated.connect(_proxy_notification_morphology_updated)
	FeagiCore.feagi_local_cache.brain_readiness_changed.connect(_on_brain_readiness_changed)
	FeagiCore.feagi_local_cache.genome_loading_changed.connect(_on_genome_loading_changed)
	FeagiCore.feagi_local_cache.genome_availability_changed.connect(_on_genome_availability_changed)
	FeagiCore.feagi_local_cache.genome_cache_replaced.connect(_on_genome_cache_replaced)
	FeagiCore.network.connection_state_changed.connect(_on_connection_state_changed)
	FeagiCore.network.visualization_link_health_changed.connect(_on_websocket_health_changed)
	FeagiCore.genome_load_state_changed.connect(_on_genome_load_state_changed)
	add_child(genome_saver)
	FeagiCore.feagi_local_cache.brain_differs.connect(genome_saver._on_brain_differs)
	device_messages = DeviceMessages.new()
	add_child(device_messages)
	FeagiCore.feagi_local_cache.devices_read.connect(device_messages.on_devices_read)
	FeagiCore.burst_rate_changed_elsewhere.connect(device_messages.on_rate_changed_elsewhere)
	_sync_position_history_acceptance(FeagiCore.genome_load_state)
	BV.UI.selection_system.objects_selection_event_called.connect(_selection_processing)

	_setup_visible_caret_style_globally()

#endregion


## Applies [VisibleCaretStyle] to controls already under this manager and subscribes to new nodes (spawned windows, reparented popups).
func _setup_visible_caret_style_globally() -> void:
	if not get_tree().node_added.is_connected(_on_node_added_apply_visible_caret):
		get_tree().node_added.connect(_on_node_added_apply_visible_caret)
	call_deferred("_apply_visible_caret_to_existing_ui_nodes")


func _apply_visible_caret_to_existing_ui_nodes() -> void:
	VisibleCaretStyle.apply_to_subtree(self)


func _on_node_added_apply_visible_caret(node: Node) -> void:
	if node is LineEdit:
		VisibleCaretStyle.apply_to_line_edit(node as LineEdit)
	elif node is TextEdit:
		VisibleCaretStyle.apply_to_text_edit(node as TextEdit)
	elif node is SpinBox:
		var le: LineEdit = (node as SpinBox).get_line_edit()
		if le != null:
			VisibleCaretStyle.apply_to_line_edit(le)
	elif node is Slider:
		_leave_wheel_to_page(node)


## The wheel scrolls the page a slider is on. It must not change the values that pass under the pointer.
static func _leave_wheel_to_page(slider: Slider) -> void:
	var parent := slider.get_parent()
	while parent is Control:
		if parent is ScrollContainer:
			slider.scrollable = false
			return
		parent = parent.get_parent()

## Initializes the global mouse hover label shown in the screen corner.
## Floating bottom-right control so users can exit connection inspector without reaching the top bar.
func _setup_connection_inspector_stop_overlay() -> void:
	_connection_inspector_stop_layer = CanvasLayer.new()
	_connection_inspector_stop_layer.name = "ConnectionInspectorStopLayer"
	_connection_inspector_stop_layer.layer = 24
	_connection_inspector_stop_layer.visible = false
	var host := Control.new()
	host.name = "ConnectionInspectorStopHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_connection_inspector_stop_button = Button.new()
	_connection_inspector_stop_button.name = "StopInspectorButton"
	_connection_inspector_stop_button.text = "Stop Inspector"
	_connection_inspector_stop_button.tooltip_text = "Turn off connection inspector"
	_connection_inspector_stop_button.focus_mode = Control.FOCUS_NONE
	_connection_inspector_stop_button.anchor_left = 1.0
	_connection_inspector_stop_button.anchor_top = 1.0
	_connection_inspector_stop_button.anchor_right = 1.0
	_connection_inspector_stop_button.anchor_bottom = 1.0
	_connection_inspector_stop_button.offset_left = -288.0
	_connection_inspector_stop_button.offset_top = -212.0 # above the axes
	_connection_inspector_stop_button.offset_right = -18.0
	_connection_inspector_stop_button.offset_bottom = -142.0
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = UIColors.FLOATING
	style_normal.border_color = UIColors.BORDER_STRONG
	style_normal.set_border_width_all(2)
	style_normal.set_corner_radius_all(12)
	style_normal.content_margin_left = 26.0
	style_normal.content_margin_right = 26.0
	style_normal.content_margin_top = 16.0
	style_normal.content_margin_bottom = 16.0
	var style_hover: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = UIColors.BUTTON_HOVER
	style_hover.border_color = UIColors.TEXT_DIM
	var style_pressed: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = UIColors.BUTTON_PRESSED
	_connection_inspector_stop_button.add_theme_stylebox_override(&"normal", style_normal)
	_connection_inspector_stop_button.add_theme_stylebox_override(&"hover", style_hover)
	_connection_inspector_stop_button.add_theme_stylebox_override(&"pressed", style_pressed)
	_connection_inspector_stop_button.add_theme_font_size_override(&"font_size", 22)
	_connection_inspector_stop_button.add_theme_color_override(&"font_color", UIColors.TEXT)
	_connection_inspector_stop_button.add_theme_color_override(&"font_hover_color", UIColors.TEXT_STRONG)
	_connection_inspector_stop_button.add_theme_color_override(&"font_pressed_color", UIColors.TEXT_ON_LIGHT)
	_connection_inspector_stop_button.pressed.connect(_on_connection_inspector_stop_pressed)
	host.add_child(_connection_inspector_stop_button)
	_connection_inspector_stop_layer.add_child(host)
	add_child(_connection_inspector_stop_layer)


## Shows or hides the floating stop control when connection inspector (global neural connection arcs) is active.
func set_connection_inspector_stop_overlay_visible(visible: bool) -> void:
	if _connection_inspector_stop_layer != null:
		_connection_inspector_stop_layer.visible = visible


## Escape uses the same action as the bottom-right Stop Inspector button while it is showing.
func stop_visible_inspector_on_escape(key: InputEventKey) -> bool:
	if key == null:
		return false
	var overlay_visible := _connection_inspector_stop_layer != null and _connection_inspector_stop_layer.visible
	if not EscapeSelectionDismissLib.stops_visible_inspector(key.keycode, key.physical_keycode, key.pressed, key.echo, overlay_visible):
		return false
	_on_connection_inspector_stop_pressed()
	return true


func _on_connection_inspector_stop_pressed() -> void:
	if _stop_overlay_for_live_inspector:
		var win := _voxel_inspector_window()
		if win != null:
			win.set_live_inspector_enabled(false)
			win.set_live_synapse_inspector_enabled(false)
		if _stop_overlay_for_live_inspector:
			set_live_inspector_stop_overlay(false)
		return
	stop_connection_inspector()


## Shows the shared Stop Inspector button while live neuron or live synapse inspection is on.
func set_live_inspector_stop_overlay(enabled: bool) -> void:
	_stop_overlay_for_live_inspector = enabled
	if _connection_inspector_stop_button != null:
		var win := _voxel_inspector_window()
		var neuron_on: bool = win != null and win.is_live_inspector_enabled()
		var synapse_on: bool = win != null and win.is_live_synapse_inspector_enabled()
		_connection_inspector_stop_button.tooltip_text = VoxelInspectorSummary.live_stop_tooltip(neuron_on, synapse_on, enabled)
	if enabled:
		set_connection_inspector_stop_overlay_visible(true)
		return
	set_connection_inspector_stop_overlay_visible(false)


## Bare backtick toggles mappings on the active 3D scene under the pointer.
## Other scenes stay as they are. No scene under the pointer means the key does nothing.
func toggle_connection_inspector() -> void:
	var target := _brain_monitor_for_connection_inspector_shortcut()
	if target != null:
		if _connections_in_every_view and target.is_connection_inspector_latched(): # the Connections button switched it on everywhere
			set_connection_inspector(false)
			return
		_show_connection_inspector(target, not target.is_connection_inspector_latched())


## Draws every connection in all views on screen, or stops doing so.
func set_connection_inspector(enable: bool) -> void:
	_connections_in_every_view = enable
	for view in _find_all_brain_monitors_in_scene_tree():
		if (view.is_visible_in_tree() or not enable) and view.is_connection_inspector_latched() != enable:
			_show_connection_inspector(view, enable)


var _connections_in_every_view: bool = false


## A tab that comes to the front draws the connections too, when the switch is on.
func on_view_shown(view: UI_BrainMonitor_3DScene) -> void:
	if _connections_in_every_view and view.is_visible_in_tree() and not view.is_connection_inspector_latched():
		_show_connection_inspector(view, true)


func _show_connection_inspector(target: UI_BrainMonitor_3DScene, enable: bool) -> void:
	print("🔗 Global neural connections ", "ENABLED" if enable else "DISABLED")
	if enable:
		clear_live_voxel_inspector()
	_set_connection_inspector_enabled_for_brain_monitor(target, enable)
	_sync_connection_inspector_toggle_for_brain_monitor(target, enable)
	refresh_connection_inspector_stop_overlay()


## Shows Stop Inspector while any scene still has the connection inspector latched.
func refresh_connection_inspector_stop_overlay() -> void:
	if _stop_overlay_for_live_inspector:
		return
	set_connection_inspector_stop_overlay_visible(_any_connection_inspector_latched())


func _any_connection_inspector_latched() -> bool:
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor == null or not is_instance_valid(brain_monitor):
			continue
		if brain_monitor.is_connection_inspector_latched() or brain_monitor.has_connection_inspector_area_view():
			return true
	return false


## True while the live voxel inspector is hovering a voxel or its Stop button is showing.
func _live_voxel_inspector_is_open() -> bool:
	return _live_voxel_hovering or _stop_overlay_for_live_inspector


## Applies an assistant's connection inspector command to one monitor (off, all or area).
## Idempotent. Returns {"ok", "state", "suppressed", "closed_voxel_inspector"} or {"ok": false, "error"}.
## "all" and "area" close the live voxel inspector, like backtick. "area" does not touch the toolbar button.
func apply_connection_inspector_command(brain_monitor: UI_BrainMonitor_3DScene, mode: String, area_id: String) -> Dictionary:
	if brain_monitor == null or not is_instance_valid(brain_monitor):
		return {"ok": false, "error": "that brain monitor is gone"}
	var closed_voxel: bool = false
	match mode:
		"all":
			closed_voxel = _live_voxel_inspector_is_open()
			clear_live_voxel_inspector()
			brain_monitor.clear_connection_inspector_area_view()
			_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, true)
			_sync_connection_inspector_toggle_for_brain_monitor(brain_monitor, true)
		"area":
			if not brain_monitor.has_method("set_connection_inspector_area_view"):
				return {"ok": false, "error": "this brain monitor cannot show an area view"}
			closed_voxel = _live_voxel_inspector_is_open()
			clear_live_voxel_inspector()
			if not brain_monitor.set_connection_inspector_area_view(StringName(area_id)):
				return {"ok": false, "error": "this brain monitor does not draw area '%s'" % area_id}
			_sync_connection_inspector_toggle_for_brain_monitor(brain_monitor, false)
		"off":
			brain_monitor.clear_connection_inspector_area_view()
			_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, false)
			_sync_connection_inspector_toggle_for_brain_monitor(brain_monitor, false)
		_:
			return {"ok": false, "error": "unknown mode '%s': use off, all or area" % mode}
	refresh_connection_inspector_stop_overlay()
	var renderer: Node3D = brain_monitor.mapping_curve_renderer()
	return {
		"ok": true,
		"state": brain_monitor.connection_inspector_state(),
		"suppressed": renderer != null and bool(renderer.suppressed),
		"closed_voxel_inspector": closed_voxel,
	}


## The visible, active Brain Monitor the pointer is on.
## The control under the pointer wins, so a scene behind the split or another view does not.
## The main scene clears its hover flag while the pointer is still on it, so that view uses its rect.
func _brain_monitor_for_connection_inspector_shortcut() -> UI_BrainMonitor_3DScene:
	var ordered: Array[UI_BrainMonitor_3DScene] = []
	var candidates: Array = []
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor == null or not is_instance_valid(brain_monitor):
			continue
		ordered.append(brain_monitor)
		candidates.append({
			KeybindCatalog.SCENE_VISIBLE: brain_monitor.is_visible_in_tree(),
			KeybindCatalog.SCENE_POINTER_INSIDE: _pointer_is_on_brain_monitor(brain_monitor),
			KeybindCatalog.SCENE_ACTIVE: _brain_monitor_is_active_scene(brain_monitor),
			KeybindCatalog.SCENE_COVERED: _root_scene_covered_at_pointer(brain_monitor),
			KeybindCatalog.SCENE_AREA: brain_monitor.get_global_rect().get_area(),
		})
	var index := KeybindCatalog.connection_inspector_target_index(candidates)
	if index < 0 or index >= ordered.size():
		return null
	return ordered[index]


## True when this scene is the one under the pointer.
## Tab scenes report themselves as the hovered control. The main scene often does not.
func _pointer_is_on_brain_monitor(brain_monitor: UI_BrainMonitor_3DScene) -> bool:
	if brain_monitor == null or not is_instance_valid(brain_monitor) or not brain_monitor.is_visible_in_tree():
		return false
	if _root_scene_covered_at_pointer(brain_monitor):
		return false
	var hovered_control := get_viewport().gui_get_hovered_control()
	if _brain_monitor_ancestor(hovered_control) == brain_monitor:
		return true
	var subviewport := brain_monitor.get_node_or_null("SubViewport") as SubViewport
	if subviewport != null and _pointer_inside_control(brain_monitor):
		if _brain_monitor_ancestor(subviewport.gui_get_hovered_control()) == brain_monitor:
			return true
	if brain_monitor.is_pointer_over_view() and _pointer_inside_control(brain_monitor):
		return true
	# mouse_exited runs on the main scene while the 3D view is still under the pointer.
	if brain_monitor != temp_root_bm or not _pointer_inside_control(brain_monitor):
		return false
	return not _pointer_is_on_blocking_chrome(hovered_control)


## The top bar and floating windows sit over the main scene. Backtick there is not for that scene.
func _pointer_is_on_blocking_chrome(hovered_control: Control) -> bool:
	if hovered_control == null:
		return false
	if hovered_control is LineEdit or hovered_control is TextEdit:
		return true
	var current: Node = hovered_control
	while current != null:
		if current == _top_bar or current is BaseDraggableWindow:
			return true
		current = current.get_parent()
	return false


func _brain_monitor_ancestor(node: Node) -> UI_BrainMonitor_3DScene:
	var current := node
	while current != null:
		if current is UI_BrainMonitor_3DScene:
			return current as UI_BrainMonitor_3DScene
		current = current.get_parent()
	return null


func _pointer_inside_control(control: Control) -> bool:
	if control == null or not is_instance_valid(control) or not control.is_visible_in_tree():
		return false
	var rect := control.get_global_rect()
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return false
	if rect.has_point(control.get_global_mouse_position()):
		return true
	# The main scene is parented under a plain Node, so its own mouse position can disagree with the window.
	var viewport := control.get_viewport()
	if viewport == null:
		return false
	return rect.has_point(viewport.get_mouse_position())


## A tab scene is active only while its tab is the current one. The main scene and floating views are active while visible.
func _brain_monitor_is_active_scene(brain_monitor: UI_BrainMonitor_3DScene) -> bool:
	if brain_monitor == null or not is_instance_valid(brain_monitor) or not brain_monitor.is_visible_in_tree():
		return false
	var current: Node = brain_monitor.get_parent()
	while current != null:
		if current is UITabContainer:
			var tab_container := current as UITabContainer
			if tab_container.get_tab_count() <= 0:
				return false
			var current_control := tab_container.get_tab_control(tab_container.current_tab)
			if current_control == null:
				return false
			return current_control == brain_monitor or current_control.is_ancestor_of(brain_monitor)
		current = current.get_parent()
	return true


## The main scene draws behind the split. It is not the scene under the pointer while the pointer is on that split.
func _root_scene_covered_at_pointer(brain_monitor: UI_BrainMonitor_3DScene) -> bool:
	if brain_monitor != temp_root_bm or not is_split_view_open():
		return false
	return _pointer_inside_control(get_node_or_null("CB_Holder") as Control)


## Hard-stops Connection inspector regardless of which toolbar instance enabled it.
## This is used by the floating stop button to reliably clear inspector arcs in the active monitor tab.
func stop_connection_inspector() -> void:
	_connections_in_every_view = false
	clear_live_voxel_inspector()
	brain_monitor_activity_mode = BRAIN_MONITOR_ACTIVITY_MODE.GLOBAL_NEURAL_CONNECTIONS
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor != null and is_instance_valid(brain_monitor):
			brain_monitor.clear_connection_inspector_area_view()
	_set_connection_inspector_enabled_for_all_brain_monitors(false)
	_sync_connection_inspector_toggle_visuals(false)
	set_connection_inspector_stop_overlay_visible(false)


## Applies global connection hover state to every known brain monitor instance.
func _set_connection_inspector_enabled_for_all_brain_monitors(enabled: bool) -> void:
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor == null or not is_instance_valid(brain_monitor):
			continue
		_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, enabled)


## Forces one monitor to draw every mapping, or return that scene to pointer hover.
func _set_connection_inspector_enabled_for_brain_monitor(brain_monitor: UI_BrainMonitor_3DScene, enabled: bool) -> void:
	if brain_monitor == null or not is_instance_valid(brain_monitor):
		return
	brain_monitor.set_connection_inspector_latched(enabled)


## Matches the inspector button of this scene only.
func _sync_connection_inspector_toggle_for_brain_monitor(brain_monitor: UI_BrainMonitor_3DScene, enabled: bool) -> void:
	if brain_monitor == null or not is_instance_valid(brain_monitor):
		return
	brain_monitor.sync_connection_inspector_combo(enabled)


## Keeps the inspector toggles of all tab strips in sync after a forced stop.
func _sync_connection_inspector_toggle_visuals(enabled: bool) -> void:
	var combos: Array[BrainObjectsCombo] = _find_all_brain_objects_combo_nodes()
	for combo in combos:
		if combo == null or not is_instance_valid(combo):
			continue
		combo.sync_connection_inspector_enabled(enabled)


func _find_all_brain_objects_combo_nodes() -> Array[BrainObjectsCombo]:
	var combos: Array[BrainObjectsCombo] = []
	var seen: Dictionary = {}
	var scene_tree := get_tree()
	if scene_tree == null:
		return combos
	if scene_tree.current_scene != null:
		_recursive_collect_brain_objects_combos(scene_tree.current_scene, combos, seen)
	var bv_root: Node = scene_tree.root.get_node_or_null("BrainVisualizer")
	if bv_root != null:
		_recursive_collect_brain_objects_combos(bv_root, combos, seen)
	return combos


func _recursive_collect_brain_objects_combos(node: Node, combos: Array[BrainObjectsCombo], seen: Dictionary) -> void:
	if node is BrainObjectsCombo:
		var combo: BrainObjectsCombo = node as BrainObjectsCombo
		var iid: int = combo.get_instance_id()
		if not seen.has(iid):
			seen[iid] = true
			combos.append(combo)
	for child in node.get_children():
		_recursive_collect_brain_objects_combos(child, combos, seen)


## Floating bottom-right presentation controls for camera animation checkpoints.
func _setup_camera_presentation_overlay() -> void:
	_camera_presentation_layer = CanvasLayer.new()
	_camera_presentation_layer.name = "CameraPresentationLayer"
	_camera_presentation_layer.layer = 25
	_camera_presentation_layer.visible = false
	var host := Control.new()
	host.name = "CameraPresentationHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "CameraPresentationPanel"
	panel.focus_mode = Control.FOCUS_NONE
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -472.0
	panel.offset_top = -90.0
	panel.offset_right = -18.0
	panel.offset_bottom = -22.0
	var row := HBoxContainer.new()
	row.name = "ButtonRow"
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_top = 8.0
	row.offset_right = -10.0
	row.offset_bottom = -8.0
	_camera_presentation_reset_button = _create_camera_presentation_button("CameraPresentationReset", "Reset", "Return to initial camera pose")
	_camera_presentation_prev_button = _create_camera_presentation_button("CameraPresentationPrev", "<", "Previous checkpoint")
	_camera_presentation_play_pause_button = _create_camera_presentation_button("CameraPresentationPlayPause", "Play", "Play timed animation")
	_camera_presentation_next_button = _create_camera_presentation_button("CameraPresentationNext", ">", "Next checkpoint")
	_camera_presentation_close_button = _create_camera_presentation_button("CameraPresentationClose", "X", "Exit presentation mode")
	_camera_presentation_reset_button.pressed.connect(_on_camera_presentation_reset_pressed)
	_camera_presentation_prev_button.pressed.connect(_on_camera_presentation_prev_pressed)
	_camera_presentation_play_pause_button.pressed.connect(_on_camera_presentation_play_pause_pressed)
	_camera_presentation_next_button.pressed.connect(_on_camera_presentation_next_pressed)
	_camera_presentation_close_button.pressed.connect(_on_camera_presentation_close_pressed)
	row.add_child(_camera_presentation_reset_button)
	row.add_child(_camera_presentation_play_pause_button)
	row.add_child(_camera_presentation_prev_button)
	row.add_child(_camera_presentation_next_button)
	row.add_child(_camera_presentation_close_button)
	panel.add_child(row)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	_camera_presentation_layer.add_child(host)
	add_child(_camera_presentation_layer)


## Floating bottom-right voxel capture panel for Shift+click neuron selections.
func _setup_voxel_capture_overlay() -> void:
	_voxel_capture_layer = CanvasLayer.new()
	_voxel_capture_layer.name = "VoxelCaptureLayer"
	_voxel_capture_layer.layer = 1 # behind the windows
	_voxel_capture_layer.visible = false
	var host := Control.new()
	host.name = "VoxelCaptureHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "VoxelCapturePanel"
	panel.focus_mode = Control.FOCUS_NONE
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -560.0
	panel.offset_top = -300.0
	panel.offset_right = -18.0
	panel.offset_bottom = -22.0
	var content := VBoxContainer.new()
	content.name = "VoxelCaptureContent"
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override(&"separation", 8)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 10.0
	content.offset_top = 10.0
	content.offset_right = -10.0
	content.offset_bottom = -10.0
	var title_row := HBoxContainer.new()
	title_row.name = "VoxelCaptureTitleRow"
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override(&"separation", 8)
	var title := Label.new()
	title.name = "VoxelCaptureTitle"
	title.text = "Voxel Selection Capture"
	title.add_theme_font_size_override(&"font_size", 18)
	title.add_theme_color_override(&"font_color", UIColors.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voxel_capture_close_button = Button.new()
	_voxel_capture_close_button.name = "VoxelCaptureClose"
	_voxel_capture_close_button.text = "X"
	_voxel_capture_close_button.tooltip_text = "Hide voxel capture panel"
	_voxel_capture_close_button.focus_mode = Control.FOCUS_NONE
	_voxel_capture_close_button.custom_minimum_size = Vector2(42.0, 32.0)
	_voxel_capture_close_button.pressed.connect(_on_voxel_capture_close_pressed)
	title_row.add_child(title)
	title_row.add_child(_voxel_capture_close_button)
	_voxel_capture_summary_label = Label.new()
	_voxel_capture_summary_label.name = "VoxelCaptureSummary"
	_voxel_capture_summary_label.text = "0 neurons from 0 areas"
	_voxel_capture_summary_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	_voxel_capture_preview_text = TextEdit.new()
	_voxel_capture_preview_text.name = "VoxelCapturePreview"
	_voxel_capture_preview_text.editable = false
	_voxel_capture_preview_text.selecting_enabled = true
	_voxel_capture_preview_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_voxel_capture_preview_text.custom_minimum_size = Vector2(0.0, 150.0)
	_voxel_capture_preview_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var preview_style := StyleBoxFlat.new()
	preview_style.bg_color = UIColors.FIELD
	preview_style.border_color = UIColors.BORDER
	preview_style.set_border_width_all(1)
	preview_style.set_corner_radius_all(8)
	preview_style.content_margin_left = 12.0
	preview_style.content_margin_right = 10.0
	preview_style.content_margin_top = 10.0
	preview_style.content_margin_bottom = 10.0
	_voxel_capture_preview_text.add_theme_stylebox_override(&"normal", preview_style)
	var preview_focus_style: StyleBoxFlat = preview_style.duplicate() as StyleBoxFlat
	preview_focus_style.border_color = UIColors.BORDER_STRONG
	_voxel_capture_preview_text.add_theme_stylebox_override(&"focus", preview_focus_style)
	_voxel_capture_preview_text.text = "No voxels selected yet.\n\nHold Shift and click voxels to build a live selection."
	_voxel_capture_copy_button = _create_camera_presentation_button(
		"VoxelCaptureCopyJSON",
		"Copy selections to clipboard",
		"Copy selected voxels JSON to clipboard"
	)
	_voxel_capture_copy_button.pressed.connect(_on_voxel_capture_copy_pressed)
	content.add_child(title_row)
	content.add_child(_voxel_capture_summary_label)
	content.add_child(_voxel_capture_preview_text)
	content.add_child(_voxel_capture_copy_button)
	panel.add_child(content)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	_voxel_capture_layer.add_child(host)
	add_child(_voxel_capture_layer)


func _create_camera_presentation_button(name: String, text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.name = name
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(78.0, 48.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override(&"font_size", 18)
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = UIColors.BUTTON
	style_normal.border_color = UIColors.TEXT_DIM
	style_normal.set_border_width_all(1)
	style_normal.set_corner_radius_all(9)
	style_normal.content_margin_left = 10.0
	style_normal.content_margin_right = 10.0
	style_normal.content_margin_top = 10.0
	style_normal.content_margin_bottom = 10.0
	var style_hover: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = UIColors.BUTTON_HOVER
	style_hover.border_color = UIColors.TEXT_DIM
	var style_pressed: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = UIColors.BUTTON_PRESSED
	button.add_theme_stylebox_override(&"normal", style_normal)
	button.add_theme_stylebox_override(&"hover", style_hover)
	button.add_theme_stylebox_override(&"pressed", style_pressed)
	button.add_theme_color_override(&"font_color", UIColors.TEXT)
	button.add_theme_color_override(&"font_hover_color", UIColors.TEXT_STRONG)
	button.add_theme_color_override(&"font_pressed_color", UIColors.TEXT_ON_LIGHT)
	return button


## The one camera service: finds circuit views, frames, orbits and plays camera paths.
func get_camera_shot() -> CameraShotLib:
	if _camera_shot == null:
		_camera_shot = CameraShotLib.new()
		_camera_shot.name = "CameraShot"
		add_child(_camera_shot)
	return _camera_shot


## Activates camera presentation controls and attaches them to the active camera animation controller.
func show_camera_presentation_overlay(controller: WindowDeveloperOptionsPartCameraAnimations) -> void:
	_camera_presentation_controller = controller
	if _camera_presentation_layer != null:
		_camera_presentation_layer.visible = controller != null


## Hides camera presentation controls and clears active camera animation controller.
func hide_camera_presentation_overlay() -> void:
	_camera_presentation_controller = null
	if _camera_presentation_layer != null:
		_camera_presentation_layer.visible = false


## Updates play/pause text and manual stepping availability for camera presentation controls.
func set_camera_presentation_overlay_state(is_playing_timed: bool, can_step_prev: bool, can_step_next: bool) -> void:
	if _camera_presentation_play_pause_button != null:
		_camera_presentation_play_pause_button.text = "Pause" if is_playing_timed else "Play"
		_camera_presentation_play_pause_button.tooltip_text = "Pause timed animation" if is_playing_timed else "Play timed animation"
	if _camera_presentation_prev_button != null:
		_camera_presentation_prev_button.disabled = not can_step_prev
	if _camera_presentation_next_button != null:
		_camera_presentation_next_button.disabled = not can_step_next


func _on_camera_presentation_prev_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_previous_checkpoint()


func _on_camera_presentation_reset_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_reset_to_initial()


func _on_camera_presentation_play_pause_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_toggle_play_pause()


func _on_camera_presentation_next_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_next_checkpoint()


func _on_camera_presentation_close_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_close()
	else:
		hide_camera_presentation_overlay()


func _connect_voxel_capture_signals_to_root_bm() -> void:
	if temp_root_bm == null or not is_instance_valid(temp_root_bm):
		return
	if not temp_root_bm.cortical_area_selected_neurons_changed.is_connected(_on_voxel_capture_selection_changed):
		temp_root_bm.cortical_area_selected_neurons_changed.connect(_on_voxel_capture_selection_changed)


func _disconnect_voxel_capture_signals_from_root_bm() -> void:
	if temp_root_bm == null or not is_instance_valid(temp_root_bm):
		return
	if temp_root_bm.cortical_area_selected_neurons_changed.is_connected(_on_voxel_capture_selection_changed):
		temp_root_bm.cortical_area_selected_neurons_changed.disconnect(_on_voxel_capture_selection_changed)


func _on_voxel_capture_selection_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i]) -> void:
	if area == null:
		return
	var area_id: StringName = area.cortical_ID
	if selected_neuron_coordinates.is_empty():
		_voxel_capture_selected_by_area.erase(area_id)
		_refresh_voxel_capture_overlay()
		return
	var encoded_voxels: Array[Array] = []
	for voxel in selected_neuron_coordinates:
		encoded_voxels.append([voxel.x, voxel.y, voxel.z])
	_voxel_capture_selected_by_area[area_id] = {
		"friendly_name": String(area.friendly_name),
		"voxels": encoded_voxels
	}
	_refresh_voxel_capture_overlay()


func _build_voxel_capture_payload() -> Dictionary:
	var by_cortical_id: Dictionary = {}
	var areas: Array[Dictionary] = []
	var area_keys: Array[StringName] = _voxel_capture_selected_by_area.keys()
	area_keys.sort()
	var total_voxels: int = 0
	for area_id in area_keys:
		var info: Dictionary = _voxel_capture_selected_by_area[area_id]
		var voxels: Array = info.get("voxels", [])
		total_voxels += voxels.size()
		by_cortical_id[String(area_id)] = voxels
		areas.append({
			"cortical_id": String(area_id),
			"friendly_name": String(info.get("friendly_name", "")),
			"voxel_count": voxels.size(),
			"voxels": voxels,
		})
	return {
		"area_count": area_keys.size(),
		"total_voxel_count": total_voxels,
		"by_cortical_id": by_cortical_id,
		"areas": areas,
	}


func _build_voxel_capture_display_text(payload: Dictionary) -> String:
	var areas: Array = payload.get("areas", [])
	if areas.is_empty():
		return "No voxels selected yet.\n\nHold Shift and click voxels to build a live selection."
	var lines: PackedStringArray = []
	lines.append("Selections by area:")
	lines.append("")
	for area_entry in areas:
		var cortical_id: String = String(area_entry.get("cortical_id", ""))
		var friendly_name: String = String(area_entry.get("friendly_name", ""))
		var voxel_count: int = int(area_entry.get("voxel_count", 0))
		var voxels: Array = area_entry.get("voxels", [])
		var title: String = "- %s [%s]: %d voxels" % [friendly_name if not friendly_name.is_empty() else cortical_id, cortical_id, voxel_count]
		lines.append(title)
		var voxel_line_parts: PackedStringArray = []
		for voxel in voxels:
			if voxel is Array and (voxel as Array).size() >= 3:
				voxel_line_parts.append("(%s,%s,%s)" % [str(voxel[0]), str(voxel[1]), str(voxel[2])])
		if voxel_line_parts.is_empty():
			lines.append("  (none)")
		else:
			lines.append("  " + ", ".join(voxel_line_parts))
		lines.append("")
	return "\n".join(lines).strip_edges()


func _refresh_voxel_capture_overlay() -> void:
	if _voxel_capture_layer == null:
		return
	var payload: Dictionary = _build_voxel_capture_payload()
	var total_areas: int = int(payload.get("area_count", 0))
	var total_voxels: int = int(payload.get("total_voxel_count", 0))
	_voxel_capture_layer.visible = voxel_capture_wanted
	if total_voxels < VOXEL_CAPTURE_MIN_VISIBLE_VOXELS:
		if _voxel_capture_summary_label != null:
			_voxel_capture_summary_label.text = "%d neurons from %d areas" % [total_voxels, total_areas]
		if _voxel_capture_preview_text != null:
			_voxel_capture_preview_text.text = "Select at least 2 voxels to show capture details."
		if _voxel_capture_copy_button != null:
			_voxel_capture_copy_button.disabled = true
		return
	if _voxel_capture_summary_label != null:
		_voxel_capture_summary_label.text = "%d neurons from %d areas" % [total_voxels, total_areas]
	if _voxel_capture_preview_text != null:
		_voxel_capture_preview_text.text = _build_voxel_capture_display_text(payload)
	if _voxel_capture_copy_button != null:
		_voxel_capture_copy_button.disabled = false


func show_voxel_capture(shown: bool) -> void:
	voxel_capture_wanted = shown
	_refresh_voxel_capture_overlay()


func _get_voxel_capture_total_selected_count() -> int:
	var payload: Dictionary = _build_voxel_capture_payload()
	return int(payload.get("total_voxel_count", 0))


func _can_copy_voxels_from_selection() -> bool:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if KeybindCatalog.focus_blocks_keybinds(focus_owner):
		return false
	return _get_voxel_capture_total_selected_count() > 0


func _copy_selected_voxels_to_clipboard() -> bool:
	if _voxel_capture_selected_by_area.is_empty():
		return false
	var payload: Dictionary = _build_voxel_capture_payload()
	var total_count: int = int(payload.get("total_voxel_count", 0))
	if total_count == 0:
		return false
	var payload_json: String = JSON.stringify(payload, "\t")
	DisplayServer.clipboard_set(payload_json)
	if BV != null and BV.NOTIF != null:
		var area_count: int = int(payload.get("area_count", 0))
		BV.NOTIF.add_notification("Copied %d neuron%s from %d area%s." % [total_count, "" if total_count == 1 else "s", area_count, "" if area_count == 1 else "s"])
	return true


func _on_voxel_capture_copy_pressed() -> void:
	_copy_selected_voxels_to_clipboard()


func _on_voxel_capture_close_pressed() -> void:
	show_voxel_capture(false)


## Floating panel that records which neurons of the selected areas fire.
func _setup_area_firing_recorder_overlay() -> void:
	_area_firing_recorder = AreaFiringVoxelRecorder.new()
	_area_firing_recorder.recording_state_changed.connect(_on_area_firing_recorder_recording_state_changed)
	_area_firing_recorder.accumulation_updated.connect(_refresh_area_firing_recorder_overlay)
	_area_firing_recorder_layer = CanvasLayer.new()
	_area_firing_recorder_layer.name = "AreaFiringRecorderLayer"
	_area_firing_recorder_layer.layer = 1
	_area_firing_recorder_layer.visible = false
	var host := Control.new()
	host.name = "AreaFiringRecorderHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "AreaFiringRecorderPanel"
	panel.focus_mode = Control.FOCUS_NONE
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -560.0
	panel.offset_top = -210.0
	panel.offset_right = -18.0
	panel.offset_bottom = -22.0
	var content := VBoxContainer.new()
	content.name = "AreaFiringRecorderContent"
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override(&"separation", 8)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 10.0
	content.offset_top = 10.0
	content.offset_right = -10.0
	content.offset_bottom = -10.0
	var title_row := HBoxContainer.new()
	title_row.name = "AreaFiringRecorderTitleRow"
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override(&"separation", 8)
	var title := Label.new()
	title.name = "AreaFiringRecorderTitle"
	title.text = "Area Firing Recorder"
	title.add_theme_font_size_override(&"font_size", 18)
	title.add_theme_color_override(&"font_color", UIColors.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_area_firing_recorder_close_button = Button.new()
	_area_firing_recorder_close_button.name = "AreaFiringRecorderClose"
	_area_firing_recorder_close_button.text = "X"
	_area_firing_recorder_close_button.tooltip_text = "Hide area firing recorder panel"
	_area_firing_recorder_close_button.focus_mode = Control.FOCUS_NONE
	_area_firing_recorder_close_button.custom_minimum_size = Vector2(42.0, 32.0)
	_area_firing_recorder_close_button.pressed.connect(_on_area_firing_recorder_close_pressed)
	title_row.add_child(title)
	title_row.add_child(_area_firing_recorder_close_button)
	_area_firing_recorder_areas_label = Label.new()
	_area_firing_recorder_areas_label.name = "AreaFiringRecorderAreas"
	_area_firing_recorder_areas_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_area_firing_recorder_areas_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	_area_firing_recorder_status_label = Label.new()
	_area_firing_recorder_status_label.name = "AreaFiringRecorderStatus"
	_area_firing_recorder_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_area_firing_recorder_status_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	var button_row := HBoxContainer.new()
	button_row.name = "AreaFiringRecorderButtons"
	button_row.add_theme_constant_override(&"separation", 8)
	_area_firing_recorder_start_button = _create_camera_presentation_button(
		"AreaFiringRecorderStart",
		"Start Recording",
		"Record fired voxels for selected cortical areas"
	)
	_area_firing_recorder_start_button.pressed.connect(_on_area_firing_recorder_start_pressed)
	_area_firing_recorder_stop_button = _create_camera_presentation_button(
		"AreaFiringRecorderStop",
		"Stop + Copy",
		"Stop recording and copy captured voxels JSON to clipboard"
	)
	_area_firing_recorder_stop_button.pressed.connect(_on_area_firing_recorder_stop_pressed)
	button_row.add_child(_area_firing_recorder_start_button)
	button_row.add_child(_area_firing_recorder_stop_button)
	content.add_child(title_row)
	content.add_child(_area_firing_recorder_areas_label)
	content.add_child(_area_firing_recorder_status_label)
	content.add_child(button_row)
	panel.add_child(content)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	_area_firing_recorder_layer.add_child(host)
	add_child(_area_firing_recorder_layer)
	_refresh_area_firing_recorder_overlay()


## Records what is selected. While it runs, the selection can change.
func show_area_firing_recorder(shown: bool) -> void:
	area_firing_recorder_wanted = shown
	if not shown and _area_firing_recorder != null:
		_area_firing_recorder.cancel_recording()
	_on_selection_highlighted_objects_changed([])


func _on_selection_highlighted_objects_changed(_objects: Array[GenomeObject]) -> void:
	if _area_firing_recorder == null:
		return
	if area_firing_recorder_wanted and not _area_firing_recorder.is_recording():
		_area_firing_recorder.set_monitored_areas(_selection_system.get_highlighted_cortical_areas())
	_refresh_area_firing_recorder_overlay()


func _refresh_area_firing_recorder_overlay() -> void:
	if _area_firing_recorder_layer == null or _area_firing_recorder == null:
		return
	_area_firing_recorder_layer.visible = area_firing_recorder_wanted
	if not area_firing_recorder_wanted:
		return
	if _area_firing_recorder_areas_label != null:
		_area_firing_recorder_areas_label.text = _area_firing_recorder.get_area_summary_text()
	if _area_firing_recorder_status_label != null:
		_area_firing_recorder_status_label.text = _area_firing_recorder.get_status_text()
	if _area_firing_recorder_start_button != null:
		_area_firing_recorder_start_button.disabled = _area_firing_recorder.is_recording() or _area_firing_recorder.get_monitored_area_count() == 0
	if _area_firing_recorder_stop_button != null:
		_area_firing_recorder_stop_button.disabled = not _area_firing_recorder.is_recording()


func _on_area_firing_recorder_start_pressed() -> void:
	if _area_firing_recorder == null:
		return
	if not _area_firing_recorder.start_recording():
		return
	_refresh_area_firing_recorder_overlay()


func _on_area_firing_recorder_stop_pressed() -> void:
	if _area_firing_recorder == null:
		return
	var payload: Dictionary = _area_firing_recorder.stop_recording()
	var payload_json: String = JSON.stringify(payload, "\t")
	DisplayServer.clipboard_set(payload_json)
	if BV != null and BV.NOTIF != null:
		var area_count: int = int(payload.get("area_count", 0))
		var total_count: int = int(payload.get("total_voxel_count", 0))
		BV.NOTIF.add_notification(
			"Stopped recording. Copied %d neurons that fired, from %d areas." % [total_count, area_count]
		)
	_refresh_area_firing_recorder_overlay()


func _on_area_firing_recorder_close_pressed() -> void:
	show_area_firing_recorder(false)


func _on_area_firing_recorder_recording_state_changed(_is_recording: bool) -> void:
	_refresh_area_firing_recorder_overlay()


func _reset_area_firing_recorder_state() -> void:
	show_area_firing_recorder(false)


## Marks which brain monitor currently owns hover updates.
func set_active_hover_bm(bm: UI_BrainMonitor_3DScene) -> void:
	_active_hover_bm = bm

## Clears hover ownership and the label when a BM loses hover.
func clear_active_hover_bm(bm: UI_BrainMonitor_3DScene) -> void:
	if _active_hover_bm != bm:
		return
	_active_hover_bm = null
	if _mouse_context_label:
		_mouse_context_label.text = ""

## Updates the global hover label from the active brain monitor only.
func update_mouse_context(text: String, source_bm: UI_BrainMonitor_3DScene) -> void:
	if _mouse_context_label == null:
		return
	if _active_hover_bm != null and source_bm != _active_hover_bm:
		return
	_mouse_context_label.text = text
	_mouse_context_label.tooltip_text = text # it is cut when long

## Clears the global hover label if the active monitor requests it.
func clear_mouse_context(source_bm: UI_BrainMonitor_3DScene) -> void:
	if _mouse_context_label == null:
		return
	if _active_hover_bm != null and source_bm != _active_hover_bm:
		return
	_mouse_context_label.text = ""


func _voxel_inspector_window() -> WindowVoxelInspector:
	if _window_manager == null:
		return null
	return _window_manager.loaded_windows.get(WindowVoxelInspector.WINDOW_NAME) as WindowVoxelInspector


## Called from the Voxel inspector window: fetch `/v1/cortical_area/voxel_neurons` for the chosen area and voxel.
## `synapse_page` is 0-based; outgoing/incoming synapse lists are paged together (see FEAGI API).
func request_voxel_inspector_fetch(cortical_id: StringName, coord: Vector3i, synapse_page: int = 0) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	var win := _voxel_inspector_window()
	if win == null:
		_window_manager.spawn_voxel_inspector()
		win = _voxel_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_error_line("FEAGI is not ready.")
		win.restore_pagination_after_failed_fetch()
		return
	_voxel_inspector_fetch_generation += 1
	var gen: int = _voxel_inspector_fetch_generation
	win.set_loading()
	_voxel_inspector_query_async(cortical_id, coord, synapse_page, gen)


func _voxel_inspector_query_async(cortical_id: StringName, coord: Vector3i, synapse_page: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.get_voxel_neurons(str(cortical_id), coord.x, coord.y, coord.z, synapse_page)
	if gen != _voxel_inspector_fetch_generation:
		return
	var win := _voxel_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_json_content(_format_voxel_inspector_response(d))
		win.update_summary_from_response(d)
		win.set_last_successful_voxel_payload(d)
		win.update_synapse_pagination_from_response(d)
		if win.is_voxel_synapse_visualization_enabled() and not _live_synapse_viz_active:
			_voxel_inspector_apply_synapse_visualization(d)
	else:
		win.set_error_line(out.decode_response_as_string())
		win.restore_pagination_after_failed_fetch()


func _live_neuron_inspector_enabled() -> bool:
	var win := _voxel_inspector_window()
	return win != null and win.is_live_inspector_enabled()


func _live_synapse_inspector_enabled() -> bool:
	var win := _voxel_inspector_window()
	return win != null and win.is_live_synapse_inspector_enabled()


func _live_voxel_inspector_allowed() -> bool:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return false
	return VoxelInspectorSummary.live_hover_should_fetch(_live_neuron_inspector_enabled(), _live_synapse_inspector_enabled())


## Hover readout for voxel inspector. Does not replace the Inspect panel contents.
## Live neuron inspector shows the summary. Live synapse inspector draws the same arcs as Inspect.
func request_live_voxel_inspector(overlay: UI_BrainMonitor_Overlay, cortical_area: AbstractCorticalArea, coord: Vector3i, mouse_pos: Vector2) -> void:
	if overlay == null or cortical_area == null or not _live_voxel_inspector_allowed():
		end_live_voxel_inspector_hover(overlay)
		return
	_ensure_live_inspector_stop_overlay()
	var key: String = "%s:%d,%d,%d" % [cortical_area.cortical_ID, coord.x, coord.y, coord.z]
	var voxel_changed: bool = key != _live_voxel_key
	_live_voxel_hovering = true
	_live_voxel_mouse_pos = mouse_pos
	_live_voxel_overlay = overlay
	_live_voxel_brain_monitor = overlay.owning_brain_monitor()
	var hovered_cortical_id: String = str(cortical_area.cortical_ID)
	if hovered_cortical_id != _live_voxel_cortical_id:
		_set_live_inspector_bulk_decode(hovered_cortical_id)
	_live_voxel_cortical_id = hovered_cortical_id
	_live_voxel_coord = coord
	_live_voxel_area_name = cortical_area.friendly_name
	if voxel_changed:
		_live_voxel_payload = {}
		_live_firing_sample = null
		_release_live_synapse_visualization(false)
	if key == _live_voxel_key and not _live_voxel_payload.is_empty():
		_present_live_inspector_hover()
		return
	if VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		var loading: String = VoxelInspectorSummary.format_live_inspector_status(cortical_area.friendly_name, coord, "Loading…")
		overlay.show_live_inspector(loading, mouse_pos)
	else:
		overlay.hide_live_inspector()
	if key == _live_voxel_key and _live_voxel_inflight:
		return
	if not FeagiCore.can_interact_with_feagi():
		_live_voxel_key = key
		_live_voxel_inflight = false
		if VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
			_live_voxel_text = VoxelInspectorSummary.format_live_inspector_status(cortical_area.friendly_name, coord, "FEAGI is not ready.")
			overlay.show_live_inspector(_live_voxel_text, mouse_pos)
		else:
			_live_voxel_text = ""
			overlay.hide_live_inspector()
		return
	_live_voxel_key = key
	_live_voxel_text = ""
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = true
	_live_voxel_query_async(cortical_area.friendly_name, cortical_area.cortical_ID, coord, key, _live_voxel_inspector_generation)


func _live_voxel_query_async(area_name: String, cortical_id: StringName, coord: Vector3i, key: String, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.get_voxel_neurons(str(cortical_id), coord.x, coord.y, coord.z, 0)
	if gen != _live_voxel_inspector_generation:
		return
	_live_voxel_inflight = false
	if key != _live_voxel_key or not _live_voxel_hovering:
		return
	if out.success:
		_live_voxel_payload = out.decode_response_as_dict()
		_live_voxel_area_name = area_name
		_live_voxel_coord = coord
		_present_live_inspector_hover()
		return
	_release_live_synapse_visualization(true)
	if not VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		_live_voxel_text = ""
		if _live_voxel_overlay != null and is_instance_valid(_live_voxel_overlay):
			_live_voxel_overlay.hide_live_inspector()
		return
	var text: String = VoxelInspectorSummary.format_live_inspector_status(area_name, coord, out.decode_response_as_string())
	_live_voxel_text = text
	if _live_voxel_overlay != null and is_instance_valid(_live_voxel_overlay):
		_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)


## Latest visualization frame. Firing neurons report membrane potential at spike time;
## the neuron array itself is already reset to 0.
#region Self-test hooks (tests/self_test)

## Whether the live voxel inspector currently has a hovered voxel.
var is_live_voxel_hovering: bool:
	get: return _live_voxel_hovering

## Latest fire-time sample for the hovered voxel ({found, value, count}), or null before the first frame.
var live_inspector_firing_sample: Variant:
	get: return _live_firing_sample


## Hover [param coord] of [param cortical_area] with the live neuron inspector as if the mouse were over it:
## switches to voxel-inspector mode, opens the Voxel Inspector with live readout on, and requests the hover
## on the first Brain Monitor. Returns false when no Brain Monitor overlay exists.
func debug_hover_live_inspector(cortical_area: AbstractCorticalArea, coord: Vector3i) -> bool:
	var overlay: UI_BrainMonitor_Overlay = _debug_first_brain_monitor_overlay()
	if overlay == null:
		return false
	brain_monitor_activity_mode = BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR
	var win: WindowVoxelInspector = _window_manager.spawn_voxel_inspector()
	win.set_live_inspector_enabled(true)
	request_live_voxel_inspector(overlay, cortical_area, coord, Vector2(200, 200))
	return true


## End a hover started by [method debug_hover_live_inspector] and turn the live readout off.
func debug_end_live_inspector_hover() -> void:
	end_live_voxel_inspector_hover(_debug_first_brain_monitor_overlay())
	var win := _voxel_inspector_window()
	if win != null:
		win.set_live_inspector_enabled(false)


func _debug_first_brain_monitor_overlay() -> UI_BrainMonitor_Overlay:
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm != null and bm._UI_layer_for_BM != null:
			return bm._UI_layer_for_BM
	return null

#endregion


## Have the visualization sink decode the hovered area's packets so the readout gets fire-time potentials.
func _set_live_inspector_bulk_decode(cortical_id: String) -> void:
	if FeagiCore == null or FeagiCore.network == null or FeagiCore.network.visualization_sink == null:
		return
	var ids: Array = [] if cortical_id.is_empty() else [cortical_id]
	FeagiCore.network.visualization_sink.bulk_decode_registry.set_source_ids(Type11BulkDecodeRegistry.SOURCE_LIVE_INSPECTOR, ids)


func note_live_inspector_firing_frame(areas: Dictionary) -> void:
	if not _live_voxel_hovering or _live_voxel_cortical_id.is_empty():
		return
	var sample: Dictionary = _firing_sample_for_hovered_voxel(areas)
	if _firing_samples_match(_live_firing_sample, sample):
		return
	_live_firing_sample = sample
	if _live_voxel_payload.is_empty():
		return
	_publish_live_inspector_text()


func _firing_sample_for_hovered_voxel(areas: Dictionary) -> Dictionary:
	var want: String = _live_voxel_cortical_id.to_lower()
	for cortical_id in areas.keys():
		var clean: String = String(cortical_id).strip_edges().replace("'", "").replace('"', "")
		if clean.to_lower() != want:
			continue
		var area_any: Variant = areas.get(cortical_id, null)
		if not (area_any is Dictionary):
			break
		var area_data: Dictionary = area_any
		var x_array: PackedInt32Array = area_data.get("x_array", PackedInt32Array()) as PackedInt32Array
		var y_array: PackedInt32Array = area_data.get("y_array", PackedInt32Array()) as PackedInt32Array
		var z_array: PackedInt32Array = area_data.get("z_array", PackedInt32Array()) as PackedInt32Array
		var p_array: PackedFloat32Array = area_data.get("p_array", PackedFloat32Array()) as PackedFloat32Array
		return VoxelInspectorSummary.firing_membrane_at_coordinate(x_array, y_array, z_array, p_array, _live_voxel_coord)
	return {"found": false, "value": 0.0, "count": 0}


func _firing_samples_match(current: Variant, next: Dictionary) -> bool:
	var current_found: bool = current is Dictionary and bool((current as Dictionary).get("found", false))
	var next_found: bool = bool(next.get("found", false))
	if current_found != next_found:
		return false
	if not next_found:
		return true
	return int((current as Dictionary).get("count", 0)) == int(next.get("count", 0)) and is_equal_approx(float((current as Dictionary).get("value", 0.0)), float(next.get("value", 0.0)))


func _publish_live_inspector_text() -> void:
	if _live_voxel_overlay == null or not is_instance_valid(_live_voxel_overlay):
		return
	if not VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		_live_voxel_text = ""
		_live_voxel_overlay.hide_live_inspector()
		return
	var firing_sample: Variant = _live_firing_sample if _live_firing_sample is Dictionary and bool((_live_firing_sample as Dictionary).get("found", false)) else null
	var text: String = VoxelInspectorSummary.format_live_inspector_text(_live_voxel_area_name, _live_voxel_coord, _live_voxel_payload, firing_sample)
	if text == _live_voxel_text:
		_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)
		return
	_live_voxel_text = text
	_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)


## Summary box and/or synapse arcs for the voxel currently under the cursor.
func _present_live_inspector_hover() -> void:
	_publish_live_inspector_text()
	if not VoxelInspectorSummary.live_hover_shows_synapses(_live_synapse_inspector_enabled()):
		_release_live_synapse_visualization(true)
		return
	if _live_voxel_payload.is_empty() or _live_synapse_drawn_key == _live_voxel_key:
		return
	_live_synapse_viz_active = true
	_live_synapse_drawn_key = _live_voxel_key
	_voxel_inspector_apply_synapse_visualization(_live_voxel_payload)


func _ensure_live_inspector_stop_overlay() -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	if VoxelInspectorSummary.live_hover_should_fetch(_live_neuron_inspector_enabled(), _live_synapse_inspector_enabled()):
		set_live_inspector_stop_overlay(true)


## Live neuron inspector was turned off. Synapse hover keeps running when that toggle is still on.
func on_live_neuron_inspector_disabled() -> void:
	_live_voxel_text = ""
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.hide_live_voxel_inspector()
	if _live_synapse_inspector_enabled():
		_ensure_live_inspector_stop_overlay()
		return
	clear_live_voxel_inspector()


## Live synapse inspector toggled. Hover arcs use the same payload shape as Inspect.
func on_live_synapse_inspector_toggled(enabled: bool) -> void:
	if enabled:
		_set_cortical_mapping_suppressed_for_live_synapse(true)
		_ensure_live_inspector_stop_overlay()
		if _live_voxel_hovering and not _live_voxel_payload.is_empty():
			_present_live_inspector_hover()
		return
	_release_live_synapse_visualization(true)
	_set_cortical_mapping_suppressed_for_live_synapse(false)
	if _live_neuron_inspector_enabled():
		_ensure_live_inspector_stop_overlay()
		return
	clear_live_voxel_inspector()


func cortical_mapping_suppressed_for_live_synapse_inspector() -> bool:
	return _suppress_cortical_mapping_for_live_synapse


## Re-applies mapping suppression when the voxel inspector is opened with the synapse toggle still on.
func sync_cortical_mapping_for_live_synapse_inspector() -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	if not VoxelInspectorSummary.suppress_cortical_mapping(_live_synapse_inspector_enabled()):
		return
	_set_cortical_mapping_suppressed_for_live_synapse(true)


func _set_cortical_mapping_suppressed_for_live_synapse(suppressed: bool) -> void:
	_suppress_cortical_mapping_for_live_synapse = suppressed
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.set_cortical_mapping_curves_suppressed(suppressed)


## Inspect's 3D synapse toggle. Live hover arcs take priority until the pointer leaves the voxel.
func on_voxel_synapse_visualization_toggled(enabled: bool) -> void:
	if enabled:
		if not _live_synapse_viz_active:
			request_voxel_synapse_visualization_rebuild()
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	_live_synapse_viz_active = false
	_live_synapse_drawn_key = ""
	if _live_synapse_inspector_enabled() and _live_voxel_hovering and not _live_voxel_payload.is_empty():
		_live_synapse_viz_active = true
		_live_synapse_drawn_key = _live_voxel_key
		_voxel_inspector_apply_synapse_visualization(_live_voxel_payload)


func _release_live_synapse_visualization(restore_static: bool) -> void:
	var was_active: bool = _live_synapse_viz_active
	_live_synapse_viz_active = false
	_live_synapse_drawn_key = ""
	if not was_active:
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	if not restore_static:
		return
	var win := _voxel_inspector_window()
	if win != null and win.is_voxel_synapse_visualization_enabled():
		request_voxel_synapse_visualization_rebuild()


## Drops the hover box and cancels an in-flight live fetch. Safe to call when the pointer leaves a voxel.
func end_live_voxel_inspector_hover(overlay: UI_BrainMonitor_Overlay) -> void:
	_live_voxel_hovering = false
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = false
	_live_voxel_key = ""
	_live_voxel_text = ""
	_live_voxel_overlay = null
	_live_voxel_brain_monitor = null
	_live_voxel_payload = {}
	_live_firing_sample = null
	_live_voxel_cortical_id = ""
	_set_live_inspector_bulk_decode("")
	_release_live_synapse_visualization(true)
	if overlay != null and is_instance_valid(overlay):
		overlay.hide_live_inspector()


## Hides the hover box on every brain monitor and drops live synapse arcs.
func clear_live_voxel_inspector() -> void:
	if _stop_overlay_for_live_inspector:
		set_live_inspector_stop_overlay(false)
	_release_live_synapse_visualization(true)
	if _suppress_cortical_mapping_for_live_synapse:
		_set_cortical_mapping_suppressed_for_live_synapse(false)
	_live_voxel_hovering = false
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = false
	_live_voxel_key = ""
	_live_voxel_text = ""
	_live_voxel_overlay = null
	_live_voxel_brain_monitor = null
	_live_voxel_payload = {}
	_live_firing_sample = null
	_live_voxel_cortical_id = ""
	_set_live_inspector_bulk_decode("")
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.hide_live_voxel_inspector()


## Rebuild 3D voxel synapse arcs from the last successful Inspect payload (toggle on).
func request_voxel_synapse_visualization_rebuild() -> void:
	var win := _voxel_inspector_window()
	if win == null:
		return
	var d: Dictionary = win.get_last_successful_voxel_payload()
	if d.is_empty():
		return
	_voxel_inspector_apply_synapse_visualization(d)


func _voxel_inspector_apply_synapse_visualization(d: Dictionary) -> void:
	var cid: String = str(d.get("cortical_id", ""))
	if cid.is_empty() or FeagiCore.feagi_local_cache == null:
		return
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(
		StringName(cid),
		null
	)
	if area == null:
		return
	var bm: UI_BrainMonitor_3DScene = _brain_monitor_for_voxel_synapse_draw(str(area.cortical_ID))
	if bm == null:
		bm = get_brain_monitor_for_cortical_area(area)
	if bm == null:
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	bm.voxel_synapses.rebuild_voxel_synapse_visualization_from_api_payload(d)


## Prefer the hovered view when it actually displays the area, so arcs to off-plate areas stay in that view.
func _brain_monitor_for_voxel_synapse_draw(cortical_id: String) -> UI_BrainMonitor_3DScene:
	var hovered_hosts: bool = (
		_live_voxel_brain_monitor != null
		and is_instance_valid(_live_voxel_brain_monitor)
		and _live_voxel_brain_monitor.has_cortical_area_visualization(cortical_id)
	)
	if VoxelInspectorSummary.prefer_hovered_monitor_for_synapses(hovered_hosts):
		return _live_voxel_brain_monitor
	var fallback: UI_BrainMonitor_3DScene = null
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm == null or not is_instance_valid(bm):
			continue
		if not bm.has_cortical_area_visualization(cortical_id):
			continue
		if bm.is_visible_in_tree():
			return bm
		fallback = bm
	return fallback


func clear_voxel_synapse_visualization_all_brain_monitors() -> void:
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.voxel_synapses.clear_voxel_synapse_visualization()


func _format_voxel_inspector_response(d: Dictionary) -> String:
	# JSON.parse() in Godot stores every number as float; stringify would show 1.0 for integers.
	var normalized: Variant = _json_floats_whole_to_int_for_display(d)
	var s: String = JSON.stringify(normalized, "\t")
	if s.length() > 4000:
		s = s.substr(0, 4000) + "\n...(truncated)"
	return s


## Recursively convert float variants that are mathematically integers to int so JSON.stringify prints 1 not 1.0.
func _json_floats_whole_to_int_for_display(v: Variant) -> Variant:
	var t: int = typeof(v)
	if t == TYPE_FLOAT:
		var f: float = v
		if not is_finite(f):
			return v
		var r: float = roundf(f)
		if is_equal_approx(f, r):
			return int(r)
		return v
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		var out: Dictionary = {}
		for k in d.keys():
			out[k] = _json_floats_whole_to_int_for_display(d[k])
		return out
	if t == TYPE_ARRAY:
		var a: Array = v
		var out: Array = []
		out.resize(a.size())
		for i in range(a.size()):
			out[i] = _json_floats_whole_to_int_for_display(a[i])
		return out
	return v


func _memory_inspector_window() -> WindowMemoryInspector:
	if _window_manager == null:
		return null
	return _window_manager.loaded_windows.get(WindowMemoryInspector.WINDOW_NAME) as WindowMemoryInspector


## Fetch `/v1/cortical_area/memory` for the selected memory cortical area (paginated neuron id list in JSON).
func request_memory_inspector_fetch(cortical_id: StringName, page: int = 0, page_size: int = 50) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR:
		return
	var win := _memory_inspector_window()
	if win == null:
		_window_manager.spawn_memory_inspector()
		win = _memory_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_error_line("FEAGI is not ready.")
		win.restore_pagination_after_failed_fetch()
		return
	_memory_inspector_fetch_generation += 1
	var gen: int = _memory_inspector_fetch_generation
	win.set_loading()
	_memory_inspector_query_async(cortical_id, page, page_size, gen)


func _memory_inspector_query_async(cortical_id: StringName, page: int, page_size: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.get_memory_cortical_area(str(cortical_id), page, page_size)
	if gen != _memory_inspector_fetch_generation:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_area_json_content(_format_voxel_inspector_response(d))
		win.update_summary_from_response(d)
		win.update_area_pagination_from_response(d)
	else:
		win.set_error_line(out.decode_response_as_string())
		win.restore_pagination_after_failed_fetch()


## Fetch `/v1/connectome/memory_neuron` for a single memory neuron id (detail JSON).
func request_memory_neuron_detail_fetch(neuron_id: int) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_neuron_error_line("FEAGI is not ready.")
		return
	_memory_neuron_fetch_generation += 1
	var gen: int = _memory_neuron_fetch_generation
	win.set_neuron_loading()
	_memory_neuron_query_async(neuron_id, gen)


func _memory_neuron_query_async(neuron_id: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.get_memory_neuron(neuron_id)
	if gen != _memory_neuron_fetch_generation:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_neuron_json_content(_format_voxel_inspector_response(d))
	else:
		win.set_neuron_error_line(out.decode_response_as_string())


## Interactions with FEAGICORE
#region FEAGI Interactions
## Called from above when we are about to reset genome, may want to clear some things...
func FEAGI_about_to_reset_genome() -> void:
	if _camera_shot != null:
		_camera_shot.on_brain_replaced()
	_notification_system.add_notification("Reloading Genome...")
	_window_manager.force_close_all_windows()
	if _selection_system:
		_selection_system.clear_all_highlighted()
	_reset_area_firing_recorder_state()
	_root_UI_view.reset()
	#_root_UI_view.close_all_non_root_brain_region_views()
	#toggle_loading_screen(true)
	if _temp_bm_holder:
		(_temp_bm_holder.get_holding_UI() as UI_BrainMonitor_3DScene).clear_all_open_previews()
		_temp_bm_camera_pos = temp_root_bm.get_node("SubViewport/Center/PancakeCam").position
		_temp_bm_camera_rot = temp_root_bm.get_node("SubViewport/Center/PancakeCam").rotation
		_temp_bm_holder.queue_free()
	


## Called from above when we have no genome, disable UI elements that connect to it
func FEAGI_no_genome() -> void:
	window_manager.force_close_all_windows()
	top_bar.toggle_buttons_interactability(false)
	
	# CRITICAL: Mark 3D scene as not instantiated when genome is lost
	_3d_scene_instantiated = false
	
	# Force loading screen check to show loading screen again
	_update_loading_screen_visibility()


## Handle brain readiness changes
func _on_brain_readiness_changed(ready: bool) -> void:
	if ready:
		update_loading_status("FEAGI brain is ready")
	_update_loading_screen_visibility()

func _on_genome_loading_changed(_loading: bool) -> void:
	_update_loading_screen_visibility()

## Handle genome availability changes
func _on_genome_availability_changed(available: bool) -> void:
	_update_loading_screen_visibility()

## Handle completed genome cache replacement events
func _on_genome_cache_replaced() -> void:
	genome_history.clear()
	update_loading_status("Updating brain visualizer cache...")
	# Same-session genome loads keep the UI mounted (trainer / in-process upload).
	# Full reloads rebuild tabs in FEAGI_confirmed_genome. Only the READY path
	# can leave previous-genome region tabs visible.
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	_on_brain_replaced.call_deferred()
	if _root_UI_view != null:
		var root: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
		var tabs := _root_UI_view._get_primary_child() as UITabContainer
		# Another brain has a root with another ID. Its 2D view opens before the old one closes, so the pane stays.
		if root != null and tabs != null and _root_UI_view.return_UITabContainer_holding_CB_of_given_region(root) == null:
			tabs.spawn_CB_of_region(root)
		_root_UI_view.close_views_absent_from_genome()
		for container in _root_UI_view.get_recursive_UITabContainer_children():
			container.renew_outdated_CBs(FeagiCore.feagi_local_cache.brain_regions.available_brain_regions)
		_collapse_split_if_region_tabs_empty()


## A brain was opened over the one that ran, or another program loaded one. BV stays up, so the load state does not change.
func _on_brain_replaced() -> void:
	genome_saver.forget() # Ctrl+S must not write this brain over the file of the last one
	_handle_voxel_selection_cleared() # else Ctrl+C copies neurons of the last brain
	UI_BrainMonitor_CorePlates.forget()
	genome_saver.brain_is_ready()
	if (get_node_or_null("CB_Holder") as TempSplit) != null and (get_node("CB_Holder") as TempSplit).current_state == TempSplit.STATES.CB_FULL:
		top_bar._set_split(TempSplit.STATES.CB_CLOSED) # a brain is first seen in 3D
	_open_empty_project()


## Hide the region split when a genome replace removed every Brain Monitor tab.
func _collapse_split_if_region_tabs_empty() -> void:
	if _root_UI_view == null:
		return
	var secondary: UITabContainer = _root_UI_view.get_secondary_tab_container()
	if secondary == null:
		return
	if not FEAGIUtils.should_close_split_after_stale_region_tabs(secondary.get_tab_count()):
		return
	if not has_node("CB_Holder"):
		return
	var temp_split: TempSplit = $CB_Holder as TempSplit
	if temp_split != null:
		temp_split.close_split_view()

## Handle genome load state changes to show/hide loading screen
func _on_genome_load_state_changed(current_state: FeagiCore.GENOME_LOAD_STATE, _prev_state: FeagiCore.GENOME_LOAD_STATE) -> void:
	_sync_position_history_acceptance(current_state)
	_update_loading_screen_visibility()


func _sync_position_history_acceptance(state: FeagiCore.GENOME_LOAD_STATE) -> void:
	var ready := state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	if not ready and state != FeagiCore.GENOME_LOAD_STATE.GENOME_PROCESSING:
		genome_history.clear()
		genome_saver.connection_lost()
		changes_under_way = 0
		area_news_paused = false
		if FeagiCore.requests != null:
			FeagiCore.requests.forget_many()
		genome_saver.forget()
		UI_BrainMonitor_CorePlates.forget()
	_set_history_accepting(ready)
	if ready:
		genome_saver.brain_is_ready()
		_start_project.call_deferred()


func _start_project() -> void:
	_close_empty_split() # not only after the question below is answered
	if await genome_saver.offer_lost_project():
		return
	if not await genome_saver.replace_untouched_starter(): # when it is replaced, _on_brain_replaced opens the new one
		_open_empty_project()


var device_messages: DeviceMessages
var _brains_opened: int = 0

## A new project has one circuit with nothing in it. That is where the work starts, so it opens by itself.
func _open_empty_project() -> void:
	_brains_opened += 1
	FeagiCore.requests.learn_memory_twins()
	if _brains_opened > 1:
		device_messages.opened_at = Time.get_ticks_msec()
		get_node("/root/DesktopTeamEvents").start_over()
	for attempt in 40: # the main view comes a little after the genome
		if temp_root_bm != null and temp_root_bm._has_auto_framed_once:
			break
		await get_tree().create_timer(0.25).timeout
	if genome_saver.brings_own_views:
		_root_UI_view.close_all_non_root_brain_region_views()
		await get_tree().process_frame
		await get_tree().process_frame
	_close_empty_split()
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var circuits: Array = cache.brain_regions.available_brain_regions.values().filter(func(region: BrainRegion) -> bool: return not region.is_root_region())
	var only_core: bool = cache.cortical_areas.available_cortical_areas.values().all(func(area: AbstractCorticalArea) -> bool:
		return AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID))
	if circuits.size() == 1 and only_core and temp_root_bm != null and not is_split_view_open():
		open_circuit_in_3d(circuits[0])
		await get_tree().create_timer(0.5).timeout # the main view has become narrower
		if temp_root_bm != null:
			temp_root_bm._refit_opening_view()
	elif await SavedViews.restore(genome_saver.path):
		pass
	elif _brains_opened > 1 and temp_root_bm != null: # the camera still stands where the last brain was
		temp_root_bm.frame_all()


## After a restart of FEAGI the circuits that stood there are gone.
func _close_empty_split() -> void:
	if is_split_view_open() and not _root_UI_view.is_2d_pane_shown() and not _root_UI_view.has_3d_tabs():
		close_split_view()


func _set_history_accepting(accepting: bool) -> void:
	genome_history.set_accepting(accepting)
	if FeagiCore.requests == null:
		return
	var changes: GenomeChangeLog = FeagiCore.requests.changes
	changes.active = accepting
	if not changes.edited.is_connected(_on_genome_edited):
		changes.edited.connect(_on_genome_edited)
		changes.area_ids_changed.connect(func(ids: Dictionary) -> void: genome_history.remap_areas(ids))


func _on_genome_edited(label: String, parts: Array[Dictionary]) -> void:
	record_genome_edit(GenomeChangeEdit.new(label, parts))
	for part in parts:
		if part["kind"] == GenomeChangeLog.MAPPING and (part["before"] as Array).is_empty() and not (part["after"] as Array).is_empty():
			var known: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
			if not known.get(StringName(part["destination"]), null) is MemoryCorticalArea: # a memory watches, it takes no share
				_say_when_output_is_split(known.get(StringName(part["id"]), null))
		elif part["kind"] == GenomeChangeLog.MAPPING and (part["after"] as Array).size() > (part["before"] as Array).size():
			_say_when_rules_share(part)


## One more connection makes all others of the area weaker, and what worked before may fall silent.
func _say_when_output_is_split(area: AbstractCorticalArea) -> void:
	if area == null or area is MemoryCorticalArea:
		return
	await get_tree().create_timer(0.5).timeout # until the new connection is known here
	var targets: int = area.efferent_mappings.keys().filter(func(to: AbstractCorticalArea) -> bool: return not to is MemoryCorticalArea).size() + area.recursive_mappings.size()
	if targets > 1 and not area.post_synaptic_potential_paramamters.neuron_psp_uniform_distribution:
		_notification_system.add_notification("%s feeds %d areas now. Each of its neurons shares its output among all its synapses, so one that feeds several gives each less. (PSP Uniformity is off)" % [area.friendly_name, targets])


## A second rule between the same two areas takes its share of the output as well.
func _say_when_rules_share(part: Dictionary) -> void:
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var source: AbstractCorticalArea = areas.get(StringName(part["id"]), null)
	var destination: AbstractCorticalArea = areas.get(StringName(part["destination"]), null)
	if source == null or destination == null or source is MemoryCorticalArea or source.post_synaptic_potential_paramamters.neuron_psp_uniform_distribution:
		return
	_notification_system.add_notification("%s feeds %s through %d rules now, so each synapse may get less. (PSP Uniformity is off)" % [
			source.friendly_name, destination.friendly_name, (part["after"] as Array).size()])


## Handle websocket health changes to show/hide loading screen
func _on_websocket_health_changed(_prev_health, _current_health) -> void:
	_update_loading_screen_visibility()

## Handle connection state changes to show/hide loading screen
func _on_connection_state_changed(_prev_state: FEAGINetworking.CONNECTION_STATE, new_state: FEAGINetworking.CONNECTION_STATE) -> void:
	
	# Update loading status based on connection state
	match new_state:
		FEAGINetworking.CONNECTION_STATE.INITIAL_HTTP_PROBING:
			update_loading_status("Checking FEAGI health...")
		FEAGINetworking.CONNECTION_STATE.INITIAL_STREAM_PROBING:
			update_loading_status("Connecting to the FEAGI data stream...")
		FEAGINetworking.CONNECTION_STATE.HEALTHY:
			update_loading_status("Connected to FEAGI!")
		FEAGINetworking.CONNECTION_STATE.RETRYING_HTTP:
			update_loading_status("Retrying HTTP connection...")
		FEAGINetworking.CONNECTION_STATE.RETRYING_STREAM:
			update_loading_status("Retrying the FEAGI data stream...")
		FEAGINetworking.CONNECTION_STATE.RETRYING_HTTP_STREAM:
			update_loading_status("Retrying connections...")
		FEAGINetworking.CONNECTION_STATE.DISCONNECTED:
			update_loading_status("Disconnected")
	
	_update_loading_screen_visibility()

## Centralized function to determine if loading screen should be visible
## Loading screen is hidden ONLY when ALL conditions are met:
## 1. Connection is HEALTHY
## 2. Brain is ready 
## 3. Genome is available
## 4. Websocket is actually connected (if using websocket transport)
## 5. Genome load state is GENOME_READY (3D scene has been initialized)
func _update_loading_screen_visibility() -> void:
	var connection_healthy = FeagiCore.network.connection_state == FEAGINetworking.CONNECTION_STATE.HEALTHY
	var brain_ready = FeagiCore.feagi_local_cache.brain_readiness
	var genome_available = FeagiCore.feagi_local_cache.genome_availability
	var genome_scene_ready = FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	
	# Additional check: If using websocket transport, verify websocket is actually connected
	var websocket_ok = true
	if FeagiCore.network.transport_mode == FEAGINetworking.TRANSPORT_MODE.WEBSOCKET:
		websocket_ok = FeagiCore.network.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	
	
	# CRITICAL: Only hide loading screen when 3D scene is ACTUALLY instantiated
	# This prevents hiding the loading screen during the gap between genome_load_state becoming GENOME_READY
	# and the actual 3D scene being created via FEAGI_confirmed_genome()
	var should_hide_loading_screen = connection_healthy and brain_ready and genome_available and genome_scene_ready and _3d_scene_instantiated and websocket_ok
	
	if should_hide_loading_screen:
		update_loading_status("Ready!")
		toggle_loading_screen(false)
	else:
		# Status line (bottom of flashing-lights overlay): last writer wins unless ordered by priority below.
		# Genome loading message: set in UIManager._update_loading_screen_visibility when FEAGI health_check
		# reports genome_loading (see FEAGILocalCache.genome_loading). Show whenever that flag is true and
		# HTTP is healthy, even if brain_readiness is still true on the server during a transition.
		if not websocket_ok:
			update_loading_status("FEAGI does not answer. BV connects again by itself.%s" % genome_saver.safety_note())
		elif connection_healthy and FeagiCore.feagi_local_cache.genome_loading:
			update_loading_status("Genome loading, please wait.")
		elif not brain_ready and connection_healthy:
			update_loading_status("Awaiting FEAGI brain readiness...")
		elif not genome_scene_ready:
			if connection_healthy and brain_ready and genome_available:
				update_loading_status("Loading 3D scene...")
		elif genome_scene_ready and not _3d_scene_instantiated:
			update_loading_status("Initializing 3D scene...")
		toggle_loading_screen(true)

## Called from above when we confirmed genome to feagi, enable UI elements that connect to it
func FEAGI_confirmed_genome() -> void:
	top_bar.toggle_buttons_interactability(true)
	
	if !FeagiCore.feagi_local_cache.brain_regions.is_root_available():
		update_loading_status("Waiting for Main circuit data...")
		if not _genome_confirm_retry_in_flight:
			_genome_confirm_retry_in_flight = true
			var retry_delay_seconds: float = 0.0
			if FeagiCore.feagi_settings != null:
				retry_delay_seconds = FeagiCore.feagi_settings.seconds_between_healthcheck_pings
			if retry_delay_seconds > 0.0:
				get_tree().create_timer(retry_delay_seconds).timeout.connect(_retry_confirmed_genome_init)
			else:
				call_deferred("_retry_confirmed_genome_init")
		return
	_genome_confirm_retry_in_flight = false
	
	var root_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	
	var initial_tabs: Array[Control]
	#TODO need a better function to add CB in general
	var cb: CircuitBuilder = PREFAB_CB.instantiate()
	initial_tabs = [cb]
	_root_UI_view.reset()
	_root_UI_view.set_this_as_root_view()
	# CircuitBuilder must be in the scene tree before setup(): GraphEdit only wires item_rect_changed to
	# _connection_layer when that layer is in-tree at GraphElement add_child_notify time.
	_root_UI_view.setup_as_single_tab(initial_tabs)
	cb.setup(root_region)
	
	# temp BM
	_temp_bm_holder = UI_Capsules_Capsule.spawn_uninitialized_UI_in_capsule(UI_Capsules_Capsule.HELD_TYPE.BRAIN_MONITOR)
	if _temp_bm_holder == null:
		print("UIMANAGER: [3D_SCENE_DEBUG] ❌ CRITICAL: Failed to create brain monitor capsule!")
		return
	
	$test.add_child(_temp_bm_holder)
	
	var brain_monitor: UI_BrainMonitor_3DScene = _temp_bm_holder.get_holding_UI() as UI_BrainMonitor_3DScene
	if brain_monitor == null:
		print("UIMANAGER: [3D_SCENE_DEBUG] ❌ CRITICAL: Failed to get brain monitor UI component!")
		return
	
	workspace.add_view(brain_monitor)
	brain_monitor.setup(root_region, false)  # false = don't show combo buttons in main scene
	brain_monitor.repeated_firing.requesting_to_fire_selected_neurons.connect(_send_activations_to_FEAGI)
	brain_monitor.requesting_to_clear_all_selected_neurons.connect(_handle_voxel_selection_cleared)
	# NOTE: Main brain monitor does NOT connect to central handlers to avoid infinite recursion
	# Only brain region tab monitors connect to central handlers, which then forward to main monitor
	_disconnect_voxel_capture_signals_from_root_bm()
	temp_root_bm = brain_monitor
	_connect_voxel_capture_signals_to_root_bm()
	_voxel_capture_selected_by_area.clear()
	_refresh_voxel_capture_overlay()

	# If we restored a previous camera position (e.g., genome reload), disable the startup intro this time
	if _temp_bm_camera_pos.length() > 0.01:
		brain_monitor.enable_startup_camera_intro = false
	
	# CRITICAL: Mark 3D scene as fully instantiated BEFORE checking loading screen
	# This ensures loading screen is only hidden when 3D scene is actually visible
	_3d_scene_instantiated = true
	
	# CRITICAL: Force loading screen visibility check NOW that 3D scene is actually ready
	# This is the ONLY safe time to hide the loading screen - after all 3D elements exist
	_update_loading_screen_visibility()
	
	# CRITICAL: Create visualizations for any missing child regions (e.g., after cloning)
	# This ensures cloned regions appear immediately after genome reload
	# NOTE: Root region is explicitly excluded - only child regions get plate visualizations
	brain_monitor._create_missing_brain_region_visualizations()
	
	# ADDITIONAL: Also schedule a deferred update to catch any regions that might be added after this
	brain_monitor.call_deferred("_create_missing_brain_region_visualizations")
	if _window_manager != null and _window_manager.has_method("open_deferred_amalgamation_window"):
		_window_manager.open_deferred_amalgamation_window()
	
	if _temp_bm_camera_pos.length() > 0.01:
		temp_root_bm.get_node("SubViewport/Center/PancakeCam").position = _temp_bm_camera_pos
		temp_root_bm.get_node("SubViewport/Center/PancakeCam").rotation = _temp_bm_camera_rot
		# Clear saved camera markers so next fresh init can play intro again if desired
		_temp_bm_camera_pos = Vector3(0,0,0)
		_temp_bm_camera_rot = Vector3(0,0,0)
	
	
	# This is utter cancer
	set_advanced_mode(UserLayout.read("interface", "advanced_mode", FeagiCore._in_use_endpoint_details.is_advanced_mode))
	var option_string: String = FeagiCore._in_use_endpoint_details.theme_string
	if option_string == "":
		return
	if _room_factor < 1.0 or _user_scale_factor > 0.0:
		return
	_startup_scale_locked_by_endpoint = true
	var split_strings: PackedStringArray = option_string.split(" ")
	var color_setting: UIManager.THEME_COLORS
	if split_strings[0] == "Dark":
		color_setting = UIManager.THEME_COLORS.DARK
	var zoom_value: float = split_strings[1].to_float()
	BV.UI.request_switch_to_theme(zoom_value, color_setting)
	

func _retry_confirmed_genome_init() -> void:
	_genome_confirm_retry_in_flight = false
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	FEAGI_confirmed_genome()

## Returns the main brain monitor instance - alternative getter for external access
func get_temp_root_bm() -> UI_BrainMonitor_3DScene:
	return temp_root_bm


## Rebuilds cortical visualization and DirectPoints registration on every Brain Monitor after WS/SHM transport recovery.
func resync_all_brain_monitors_after_transport_recovery() -> void:
	var done: Dictionary = {}
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm == null:
			continue
		var bm_id: int = bm.get_instance_id()
		if done.has(bm_id):
			continue
		done[bm_id] = true
		if bm.has_method("resync_visualization_after_transport_recovery"):
			bm.resync_visualization_after_transport_recovery()
	if temp_root_bm != null and is_instance_valid(temp_root_bm):
		var root_id: int = temp_root_bm.get_instance_id()
		if not done.has(root_id) and temp_root_bm.has_method("resync_visualization_after_transport_recovery"):
			temp_root_bm.resync_visualization_after_transport_recovery()

# TEMP - > for sending activation firings to FEAGI
func _send_activations_to_FEAGI(area_IDs_and_neuron_coordinates: Dictionary[StringName, Array]) -> void:
	# Sending neuron activations to FEAGI via HTTP POST
	
	# Verify we actually have neurons to fire
	if area_IDs_and_neuron_coordinates.is_empty():
		push_error("Manual stimulation: No cortical areas provided")
		return
	
	var total_neurons = 0
	for area_id in area_IDs_and_neuron_coordinates:
		var neuron_array = area_IDs_and_neuron_coordinates[area_id]
		total_neurons += neuron_array.size()
	
	if total_neurons == 0:
		push_error("Manual stimulation: No neurons selected")
		return
	
	# Continuous firing reuses this HTTP path once per burst. Skip while a prior
	# stimulation call is still in flight so workers cannot accumulate.
	if not _manual_stim_pending_workers.is_empty():
		return
	
	# Check if network components are available
	if not FeagiCore or not FeagiCore.network or not FeagiCore.network.http_API:
		push_error("Manual stimulation: Network not available")
		return
	
	# Check HTTP API health
	var api_health = FeagiCore.network.http_API.http_health
	match api_health:
		FeagiCore.network.http_API.HTTP_HEALTH.NO_CONNECTION:
			push_error("Manual stimulation: FEAGI not reachable")
			return
		FeagiCore.network.http_API.HTTP_HEALTH.ERROR:
			push_error("Manual stimulation: Connection error")
			return
	if not FeagiCore.network.supports_feature(FEAGINetworking.FEAGI_FEATURE.MANUAL_STIMULATION):
		_notification_system.add_notification("This FEAGI does not support manual stimulation.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		return
	
	# Build the correct payload format for manual stimulation API
	var stimulation_payload: Dictionary = {}
	for area_ID in area_IDs_and_neuron_coordinates:
		var arr: Array[Array] = []
		for vector in area_IDs_and_neuron_coordinates[area_ID]:
			arr.append([vector.x, vector.y, vector.z])
		var area_id_string: String = str(area_ID)
		stimulation_payload[area_id_string] = arr
	
	var payload_to_send: Dictionary = {"stimulation_payload": stimulation_payload}
	fired_by_hand = {"msec": Time.get_ticks_msec(), "neurons": area_IDs_and_neuron_coordinates.duplicate(true)}
	
	# Send via HTTP POST to /v1/agent/manual_stimulation
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_agent_manualStimulation, payload_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	
	# Add timeout mechanism
	var worker_id: int = HTTP_FEAGI_request_worker.get_instance_id()
	_manual_stim_pending_workers[worker_id] = weakref(HTTP_FEAGI_request_worker)
	get_tree().create_timer(10.0).timeout.connect(_on_manual_stimulation_timeout.bind(worker_id))
	
	await HTTP_FEAGI_request_worker.worker_done
	_manual_stim_pending_workers.erase(worker_id)
	
	var timed_out: bool = _manual_stim_timeouts.has(worker_id)
	_manual_stim_timeouts.erase(worker_id)
	if timed_out:
		return
	
	var request_output: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	
	if not request_output.success:
		push_error("Manual stimulation failed: %s" % request_output.failed_requirement)

## Handles manual stimulation timeouts without capturing freed instances.
func _on_manual_stimulation_timeout(worker_id: int) -> void:
	if not _manual_stim_pending_workers.has(worker_id):
		return
	_manual_stim_timeouts[worker_id] = true
	push_error("Manual stimulation: Request timed out")
	var worker_ref = _manual_stim_pending_workers[worker_id]
	if worker_ref is WeakRef:
		var worker = (worker_ref as WeakRef).get_ref()
		if worker and is_instance_valid(worker):
			(worker as APIRequestWorker).kill_worker()

# CRITICAL: Central voxel selection handlers for QuickConnect functionality
# These receive signals ONLY from brain region tab monitors and forward to main monitor
# Main monitor does NOT connect to these handlers to avoid infinite recursion

## Central handler for full neuron selection state changes (used by QuickConnect)
func _handle_voxel_selection_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i]) -> void:
	# Re-emit this signal through the main brain monitor so QuickConnect systems receive it
	# This is only called by brain region tab monitors, never by the main monitor
	if temp_root_bm:
		temp_root_bm.cortical_area_selected_neurons_changed.emit(area, selected_neuron_coordinates)

## Central handler for individual voxel selection changes (used by QuickConnectNeuron)
func _handle_voxel_selection_changed_delta(area: AbstractCorticalArea, neuron_coordinate: Vector3i, is_added: bool) -> void:
	# Re-emit this signal through the main brain monitor so QuickConnectNeuron receives it
	# This is only called by brain region tab monitors, never by the main monitor
	if temp_root_bm:
		temp_root_bm.cortical_area_selected_neurons_changed_delta.emit(area, neuron_coordinate, is_added)

## Central handler for "clear all selected voxels" actions from any Brain Monitor.
func _handle_voxel_selection_cleared() -> void:
	_voxel_capture_selected_by_area.clear()
	_refresh_voxel_capture_overlay()



#endregion


#region User Interactions
signal advanced_mode_setting_changed(is_in_advanced_mode: bool)


var is_in_advanced_mode: bool:
	get: return _is_in_advanced_mode

## Escape clears voxels and cortical-area highlights. Open windows also call this,
## because they receive the key before this node and mark it handled.
func dismiss_scene_selection_on_escape() -> bool:
	var monitors: Array[UI_BrainMonitor_3DScene] = _find_all_brain_monitors_in_scene_tree()
	var manipulation_active := false
	var box_select_active := false
	var has_voxel_selection := false
	for brain_monitor in monitors:
		if brain_monitor.transforms.is_transform_manipulation_active():
			manipulation_active = true
		if brain_monitor.box_session.is_box_select_active():
			box_select_active = true
		if brain_monitor.has_selected_neurons():
			has_voxel_selection = true
	var has_genome_object_selection := _selection_system != null and _selection_system.has_highlighted_objects()
	var action: int = EscapeSelectionDismissLib.resolve(
		KEY_ESCAPE,
		KEY_NONE,
		true,
		false,
		manipulation_active,
		box_select_active,
		has_genome_object_selection,
		has_voxel_selection,
	)
	return _apply_escape_selection_action(action, monitors)


## Escape during a move, a resize or a box select is about that and nothing else. Placing something new belongs to the window
## that adds it, which may be behind the one that got the key.
func cancel_drag_on_escape() -> bool:
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_placing_new():
			continue
		if brain_monitor.transforms.is_transform_manipulation_active() or brain_monitor.box_session.is_box_select_active():
			return dismiss_scene_selection_on_escape()
	return false


## Enter applies the move or resize in progress, unless it belongs to a text field or to an open question.
func _confirm_manipulation_on_enter() -> bool:
	if _keybinds_shortcut_blocked_by_text() or _window_manager.has_open_popup():
		return false
	var confirmed := false
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_transform_manipulation_active():
			brain_monitor.transforms.confirm_transform_manipulation()
			confirmed = true
	return confirmed


## Space fires the selected neurons. Without this it would also press the button or list entry that was clicked last.
func _give_space_to_neurons() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if not (focused is BaseButton or focused is Tree or focused is ItemList) or _window_manager.has_open_popup():
		return
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if not brain_monitor.repeated_firing._collect_selected_neuron_coordinates_by_area().is_empty():
			focused.release_focus()
			return


func _apply_escape_selection_action(action: int, monitors: Array[UI_BrainMonitor_3DScene]) -> bool:
	if action == EscapeSelectionDismissLib.ACTION.CANCEL_MANIPULATION:
		for brain_monitor in monitors:
			if brain_monitor.transforms.is_transform_manipulation_active():
				brain_monitor.transforms.cancel_transform_manipulation()
		return true
	if action == EscapeSelectionDismissLib.ACTION.CANCEL_BOX_SELECT:
		for brain_monitor in monitors:
			if brain_monitor.box_session.is_box_select_active():
				brain_monitor.box_session.cancel_box_select()
		return true
	if action != EscapeSelectionDismissLib.ACTION.CLEAR_SELECTION:
		return false
	if _selection_system != null:
		_selection_system.clear_all_highlighted()
	for brain_monitor in monitors:
		brain_monitor.repeated_firing.stop_continuous_selected_neuron_firing()
		brain_monitor.clear_all_selected_cortical_area_neurons()
	if _window_manager != null:
		_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)
	return true


const QUESTION_KEYS: Array[Key] = [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_TAB, KEY_SHIFT, KEY_CTRL, KEY_META, KEY_ALT, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
var last_user_action_msec: int = -1 ## Last click, scroll or key


## A button or switch clicked with the mouse would keep the keyboard: Enter and Space press it again, and F2, Delete and
## the like no longer reach the selection. Buttons reached with Tab keep it.
func _leave_clicked_button() -> void:
	var clicked := get_viewport().gui_get_focus_owner() as BaseButton
	if clicked != null and clicked.get_global_rect().has_point(clicked.get_global_mouse_position()):
		clicked.release_focus()


func _input(event):
	if (event is InputEventMouseButton or event is InputEventKey) and event.is_pressed():
		last_user_action_msec = Time.get_ticks_msec()
		if event is InputEventMouseButton:
			SelectionActions.use_view(get_viewport().gui_get_hovered_control())
	if event is InputEventMouseButton and not event.is_pressed():
		_leave_clicked_button.call_deferred()
	ModifierKeys.update_from_event(event) # source of truth for modifier state; never consumes the event
	if FeagiCore.feagi_settings == null:
		return
	
	if event is InputEventKey:
		var keyboard_event: InputEventKey = event as InputEventKey
		if keyboard_event.pressed and _window_manager.has_window_that_takes_keys() and keyboard_event.keycode not in QUESTION_KEYS:
			if not (get_viewport().gui_get_focus_owner() is LineEdit):
				get_viewport().set_input_as_handled()
			return
		if keyboard_event.pressed and SelectionActions.line_up_key(keyboard_event):
			get_viewport().set_input_as_handled()
			return
		if keyboard_event.pressed and not keyboard_event.echo:
			if keyboard_event.keycode == KEY_ESCAPE or keyboard_event.physical_keycode == KEY_ESCAPE:
				if stop_visible_inspector_on_escape(keyboard_event):
					get_viewport().set_input_as_handled()
					return
				var field := get_viewport().gui_get_focus_owner() as AbstractLineInput
				if field != null: # it only leaves the field
					field.cancel_typing()
					field.release_focus()
					get_viewport().set_input_as_handled()
					return
				if (explorer.search.has_focus() and explorer.clear_search()) or dismiss_scene_selection_on_escape() \
						or (not _window_manager.has_open_popup() and explorer.clear_search()):
					get_viewport().set_input_as_handled()
					return
				if area_firing_recorder_wanted and not _area_firing_recorder.is_recording() and not _window_manager.has_open_popup():
					show_area_firing_recorder(false)
					get_viewport().set_input_as_handled()
					return
			if keyboard_event.keycode == KEY_ENTER or keyboard_event.keycode == KEY_KP_ENTER:
				if _confirm_manipulation_on_enter():
					get_viewport().set_input_as_handled()
					return
			if keyboard_event.keycode == KEY_SPACE:
				_give_space_to_neurons()
			if keyboard_event.keycode == KEY_C and (keyboard_event.ctrl_pressed or keyboard_event.meta_pressed):
				if _can_copy_voxels_from_selection() and _copy_selected_voxels_to_clipboard():
					get_viewport().set_input_as_handled()
					return
				if not keyboard_event.echo and selection_system.has_highlighted_objects() and not KeybindCatalog.focus_blocks_keybinds(get_viewport().gui_get_focus_owner()):
					_notification_system.add_notification("Ctrl+C copies selected neurons. Ctrl+D duplicates an area or circuit.")
			if keyboard_event.keycode == KEY_V and (keyboard_event.ctrl_pressed or keyboard_event.meta_pressed):
				if _try_paste_clipboard_voxels_to_hovered_area():
					get_viewport().set_input_as_handled()
					return
			var save_shortcut := GenomeSaver.file_shortcut(keyboard_event.keycode, keyboard_event.ctrl_pressed or keyboard_event.meta_pressed, keyboard_event.shift_pressed, keyboard_event.alt_pressed)
			if save_shortcut != &"":
				get_viewport().set_input_as_handled()
				genome_saver.run(save_shortcut)
				return
			var selection_action := SelectionActions.shortcut(keyboard_event.keycode, keyboard_event.ctrl_pressed or keyboard_event.meta_pressed, keyboard_event.shift_pressed, keyboard_event.alt_pressed)
			if selection_action != &"" and SelectionActions.run(selection_action):
				get_viewport().set_input_as_handled()
				return
			if GlobalSearchCatalog.is_search_shortcut(
				keyboard_event.keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				get_viewport().set_input_as_handled()
				open_search()
				return
			if KeybindCatalog.is_keybinds_shortcut(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				_toggle_keybinds()
				return
			var panel := Workspace.panel_for_key(keyboard_event)
			if panel != Workspace.SIDE_NONE and not _keybinds_shortcut_blocked_by_text():
				get_viewport().set_input_as_handled()
				workspace.toggle(panel as Workspace.SIDE)
				return
			if KeybindCatalog.is_connection_inspector_shortcut(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				toggle_connection_inspector()
				return
			var split_digit: int = KeybindCatalog.split_layout_digit(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			)
			if split_digit != 0:
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				_apply_split_layout_digit(split_digit)
				return
			var history_shortcut: StringName = GenomeHistory.history_shortcut(
				keyboard_event.keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			)
			if history_shortcut != &"":
				if _position_history_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				undo_or_redo(history_shortcut == &"redo")
		if keyboard_event.keycode == FeagiCore.feagi_settings.developer_menu_hotkey:
			if !keyboard_event.pressed:
				return
			if !FeagiCore.feagi_settings.allow_developer_menu:
				return
			show_developer_menu()

var _is_in_advanced_mode: bool = false


func record_genome_edit(edit: GenomeEdit) -> void:
	genome_saver.unsaved = true
	genome_history.record(edit)


func record_position_edit(edit: PositionEdit) -> void:
	record_genome_edit(edit)


## Areas in the root scene use the top-bar camera. Areas inside a sub-circuit open that circuit tab first.
func focus_searched_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	_select_alone(area)
	var parent := area.current_parent_region
	var parent_is_root := parent != null and parent.is_root_region()
	if not GlobalSearchCatalog.area_opens_circuit_tab(parent != null, parent_is_root):
		if top_bar != null:
			top_bar.focus_menu_cortical_area(area)
		return
	var monitor := open_circuit_in_3d(parent)
	if monitor == null:
		return
	if not monitor.is_scene_setup_complete():
		monitor.enable_startup_camera_intro = false
		await monitor.scene_setup_finished
	if not is_instance_valid(monitor):
		return
	monitor.focus_on_cortical_area(area)
	monitor.flash_indicator_for_cortical_area(area)


## What was looked for is also what the properties and the next command are about.
func _select_alone(object: GenomeObject) -> void:
	if selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) or selection_system.is_highlighted(object):
		return
	selection_system.clear_all_highlighted()
	selection_system.add_to_highlighted(object)


## Shows [param object] (a cortical area, a brain region or a classifier) in the Brain Monitor the way
## global search does when it is selected. A classifier is drawn as its stamp area (sample memory), so it
## takes the cortical area path. Shared by global search and the circuit schematic's shift-click.
func focus_searched_object(object: Object) -> void:
	if object is AbstractCorticalArea:
		focus_searched_cortical_area(object as AbstractCorticalArea)
	elif object is BrainRegion:
		_select_alone(object as BrainRegion)
		if top_bar != null:
			top_bar.focus_menu_region(object as BrainRegion)
	elif object is GenomeClassifier:
		var classifier: GenomeClassifier = object as GenomeClassifier
		var stamp: AbstractCorticalArea = classifier.get_stamp_area()
		if stamp == null:
			push_warning("Show in Brain Monitor: classifier %s has no stamp area in the cache" % classifier.friendly_name)
			return
		focus_searched_cortical_area(stamp)


## Opens [param region] in its own 3D tab, or brings that tab to the front. Every way of opening a circuit comes through here.
## The 2D Circuit Builder is not opened along with it. It stays if the user already has it on screen.
func open_circuit_in_3d(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	if _root_UI_view == null or region == null:
		return null
	if not region.is_display_only and not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.has(region.region_ID): # deleted
		return null
	var using_2d: bool = is_split_view_open() and _root_UI_view.is_2d_pane_shown()
	if _root_UI_view.mode != UIView.MODE.SPLIT:
		_root_UI_view.setup_as_split()
	_root_UI_view.show_2d_pane(using_2d)
	var monitor := _root_UI_view.show_or_create_BM_of_region(region, _root_UI_view.get_secondary_tab_container())
	_open_split_view()
	return monitor


## Opens [param region] in the 2D Circuit Builder, beside the 3D tabs if there are any.
func open_circuit_in_2d(region: BrainRegion) -> void:
	if _root_UI_view == null or region == null:
		return
	_root_UI_view.show_or_create_CB_of_region(region, _root_UI_view._get_primary_child() as UITabContainer)
	_open_split_view()


## A 3D view that a tab or the Circuit Builder covers comes into sight, so that what starts there can be seen.
func bring_to_front(view: UI_BrainMonitor_3DScene) -> void:
	var temp_split: TempSplit = get_node_or_null("CB_Holder") as TempSplit
	if view == null or temp_split == null:
		return
	if view != temp_root_bm:
		if not view.is_visible_in_tree():
			open_circuit_in_3d(view.representing_region)
	elif temp_split.current_state == TempSplit.STATES.CB_FULL:
		show_split(TempSplit.STATES.CB_HORIZONTAL)


func _open_split_view() -> void:
	var temp_split: TempSplit = get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null or temp_split.current_state != TempSplit.STATES.CB_CLOSED:
		return
	temp_split.set_view(TempSplit.STATES.CB_HORIZONTAL)
	if _top_bar != null:
		_top_bar.show_split_view_state(TempSplit.STATES.CB_HORIZONTAL)


func show_split(state: TempSplit.STATES) -> void:
	(get_node("CB_Holder") as TempSplit).set_view(state)
	if _top_bar != null:
		_top_bar.show_split_view_state(state)


func close_split_view() -> void:
	var temp_split: TempSplit = get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null:
		return
	temp_split.close_split_view()
	if _top_bar != null:
		_top_bar.show_split_view_state(TempSplit.STATES.CB_CLOSED)


const UNUSED_IO_ID: StringName = &"bv_unused_io"
var _unused_io: BrainRegion = null ## Set of the areas in the "Unused" view


## Opens the inputs and outputs that no agent owns in a 3D tab. FEAGI has no circuit for them, so there is no Circuit Builder tab.
func open_unused_io() -> void:
	var root := FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root == null or _root_UI_view == null:
		return
	if _unused_io == null or _unused_io.current_parent_region != root:
		_unused_io = BrainRegion.make_display_only(UNUSED_IO_ID, "Unused", root)
	update_unused_io()
	open_circuit_in_3d(_unused_io)


## Agents came or went.
func update_unused_io() -> void:
	if _unused_io != null and temp_root_bm != null:
		_unused_io.set_display_only_areas(temp_root_bm.unused_io_areas())


## 1 hides the split, 2 opens a vertical split, 3 opens a horizontal split.
## Hiding only collapses the container, so the circuit and monitor tabs remain.
func _apply_split_layout_digit(digit: int) -> void:
	var state: int = KeybindCatalog.split_state_for_digit(digit)
	if state < 0:
		return
	var temp_split: TempSplit = get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null or (int(temp_split.current_state) == state and not temp_split.is_dragged_shut()):
		return
	temp_split.set_view(state as TempSplit.STATES)
	if _top_bar != null:
		_top_bar.show_split_view_state(state as TempSplit.STATES)


## K opens the shortcuts table. The same key closes it when it is already open.
func _toggle_keybinds() -> void:
	if _window_manager == null:
		return
	if WindowKeybinds.WINDOW_NAME in _window_manager.loaded_windows:
		_window_manager.force_close_window(WindowKeybinds.WINDOW_NAME)
		return
	_window_manager.spawn_keybinds()


func _keybinds_shortcut_blocked_by_text() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	return KeybindCatalog.focus_blocks_keybinds(viewport.gui_get_focus_owner())


## Ctrl/Cmd+F: the search field above the explorer, with its text selected.
func open_search() -> void:
	workspace.set_shown(Workspace.SIDE.LEFT, true)
	explorer.focus_search()


func _position_history_shortcut_blocked_by_text() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	return GenomeHistory.focus_blocks_history_shortcut(viewport.gui_get_focus_owner())


func _any_transform_manipulation_active() -> bool:
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_transform_manipulation_active():
			return true
	return false


## Pressed again while FEAGI still works on the last one, it waits its turn.
func undo_or_redo(redo: bool) -> void:
	if _any_transform_manipulation_active(): # the move that waits for its tick is the last thing done
		if not redo:
			cancel_drag_on_escape()
		return
	if _window_manager.has_open_popup():
		_notification_system.add_notification("Answer the open question first.")
		return
	_waiting_history.append(redo)
	if _position_history_busy:
		return
	_position_history_busy = true
	var shield := EditShield.new()
	add_child(shield)
	await _changes_to_arrive()
	while not _waiting_history.is_empty():
		shield.say("Redoing ..." if _waiting_history[0] else "Undoing ...")
		await _run_position_history(_waiting_history.pop_front())
	_position_history_busy = false
	shield.queue_free()


var _waiting_history: Array[bool] = []
## Changes that several requests make together, and that are recorded as a step only at their end.
var changes_under_way: int = 0
const CHANGE_ARRIVAL_SEC: float = 15.0


## What the user did a moment ago is a step only once FEAGI has answered. Undo is about that step, not about the one before it.
func _changes_to_arrive() -> void:
	var until := Time.get_ticks_msec() + int(CHANGE_ARRIVAL_SEC * 1000.0)
	while (changes_under_way > 0 or FeagiCore.requests.changes.is_open() or FeagiCore.network.http_API.is_changing_the_brain()) and Time.get_ticks_msec() < until:
		await get_tree().process_frame


var _undo_that_failed: GenomeEdit = null
var _redo_that_failed: GenomeEdit = null


func _run_position_history(forward: bool) -> void:
	if FeagiCore.requests != null:
		FeagiCore.requests.changes.close_abandoned()
	var edit: GenomeEdit = genome_history.peek_redo() if forward else genome_history.peek_undo()
	if edit == null:
		_waiting_history.assign(_waiting_history.filter(func(waiting: bool) -> bool: return waiting != forward)) # one answer is enough
		var empty_message: StringName = "Nothing to redo" if forward else "Nothing to undo"
		_notification_system.add_notification(empty_message)
		return
	if not edit.can_undo():
		genome_history.drop_undo()
		_notification_system.add_notification("The %s can't be undone. Undo again for the step before it." % edit.label)
		return
	var was_accepting := genome_history.is_accepting()
	_set_history_accepting(false)
	FeagiCore.requests.begin_many()
	var outcome: Dictionary = await GenomeEditApplier.apply(edit, forward)
	await FeagiCore.requests.end_many()
	_set_history_accepting(was_accepting)
	if not bool(outcome.get("ok", false)):
		if not forward and _undo_that_failed == edit: # it would block every step before it
			_undo_that_failed = null
			genome_history.drop_undo()
			_notification_system.add_notification("The %s can't be undone. Undo again for the step before it." % edit.label)
			return
		if forward and _redo_that_failed == edit: # nothing after it can be redone either
			_redo_that_failed = null
			genome_history.drop_redo()
			_notification_system.add_notification("The %s can't be redone." % edit.label)
			return
		_undo_that_failed = null if forward else edit
		_redo_that_failed = edit if forward else null
		var failed_message: StringName = "Redo failed" if forward else "Undo failed"
		_notification_system.add_notification(failed_message, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	if forward:
		genome_history.confirm_redo()
	else:
		genome_history.confirm_undo()
	if not edit is PositionEdit: # an area that came back can be the trigger of a modulator, and stands with the circuit it works for
		FeagiCore.requests.modulators_changed.emit()
	genome_saver.unsaved = true
	var gone: PackedStringArray = outcome.get("gone", PackedStringArray())
	if not gone.is_empty():
		_notification_system.add_notification("%s the %s, because the modulator %s no longer exists." % ["Skipped" if outcome["skipped"] else "Only partly " + ("redid" if forward else "undid"), edit.label, " and ".join(gone)])
		return
	var verb := "Redid" if forward else "Undid"
	_notification_system.add_notification("%s %s.%s" % [verb, edit.label.left(1).to_lower() + edit.label.substr(1), "" if edit.can_redo() else " It can't be redone."])
	if bool(outcome.get("save_failed", false)):
		_notification_system.add_notification(
			"The change was applied but the genome save failed.",
			NotificationSystemNotification.NOTIFICATION_TYPE.WARNING
		)

func set_advanced_mode(is_advanced_mode: bool) -> void:
	if is_advanced_mode == _is_in_advanced_mode:
		return
	_is_in_advanced_mode = is_advanced_mode
	advanced_mode_setting_changed.emit(_is_in_advanced_mode)


## Open the developer menu
func show_developer_menu():
	_window_manager.spawn_developer_options()

## Show the guide overlay with markdown content.



func toggle_loading_screen(is_on: bool) -> void:
	$LoadingScreenOverlayLayer/TempLoadingScreen.visible = is_on

## Update the loading status message displayed on the loading screen
func update_loading_status(message: String) -> void:
	if _loading_status_label:
		_loading_status_label.text = message
		_loading_status_label.mouse_filter = Control.MOUSE_FILTER_STOP
		_loading_status_label.tooltip_text = _build_loading_status_tooltip()

## Builds the loading status tooltip (connection + failure details).
func _build_loading_status_tooltip() -> String:
	var endpoint = FeagiCore.network._feagi_endpoint_details
	var http_addr = endpoint.full_http_address if endpoint != null else "unknown"
	var ws_addr = endpoint.full_websocket_address if endpoint != null else "unknown"
	var link_status: Dictionary = FeagiCore.network.get_visualization_link_status()
	var transport = link_status.transport
	var ws_retry: int = link_status.retry_count
	var ws_retry_max = FeagiCore.feagi_settings.number_of_times_to_retry_WS_connections if FeagiCore.feagi_settings != null else 0
	var http_retrying = FeagiCore.network.http_API._retrying_workers.size() if FeagiCore.network.http_API != null else 0
	var shm_path: String = link_status.shm_path
	var failure_summary = _build_loading_failure_summary()
	return "FEAGI HTTP: %s\nFEAGI WS: %s\nTransport: %s\nSHM path: %s\nWS retries: %d / %d\nHTTP retrying workers: %d\nFailure status: %s" % [
		http_addr,
		ws_addr,
		transport,
		shm_path if shm_path != "" else "not active",
		ws_retry,
		ws_retry_max,
		http_retrying,
		failure_summary
	]

## Returns a concise summary of why loading is blocked.
func _build_loading_failure_summary() -> String:
	var reasons: Array[String] = []
	var connection_healthy = FeagiCore.network.connection_state == FEAGINetworking.CONNECTION_STATE.HEALTHY
	var brain_ready = FeagiCore.feagi_local_cache.brain_readiness
	var genome_available = FeagiCore.feagi_local_cache.genome_availability
	var genome_scene_ready = FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	var websocket_ok = true
	if FeagiCore.network.transport_mode == FEAGINetworking.TRANSPORT_MODE.WEBSOCKET:
		websocket_ok = FeagiCore.network.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	if not connection_healthy:
		reasons.append("connection not healthy")
	if not brain_ready:
		reasons.append("brain not ready")
	if not genome_available:
		reasons.append("no genome available")
	if not genome_scene_ready:
		reasons.append("3D scene loading")
	if genome_scene_ready and not _3d_scene_instantiated:
		reasons.append("3D scene instantiating")
	if not websocket_ok:
		reasons.append("data stream not connected")
	return "ok" if reasons.is_empty() else ", ".join(reasons)

## Show the shutdown screen with custom styling
func show_shutdown_screen() -> void:
	# Change the title from "Loading..." to "Shutting down..."
	var loading_label = $LoadingScreenOverlayLayer/TempLoadingScreen/LoadingOverlay/VBoxContainer/Label
	if loading_label:
		loading_label.text = "Shutting down..."
		loading_label.visible = true
	
	# Show the screen
	toggle_loading_screen(true)
	update_loading_status("Preparing to exit...")
	
	# Force UI to update immediately
	await get_tree().process_frame
	
	print("UIMANAGER: ✅ Shutdown screen displayed")

## Update shutdown status (forces UI refresh)
func update_shutdown_status(message: String) -> void:
	update_loading_status(message)
	# Force UI update
	await get_tree().process_frame

func _selection_processing(objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT, override_usecases: Array[SelectionSystem.OVERRIDE_USECASE]) -> void:
	var quick_connect_active: bool = SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT in override_usecases
	var quick_connect_neuron_active: bool = SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON in override_usecases
	if !quick_connect_active and !quick_connect_neuron_active:
		if objects.is_empty():
			_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)
			return
		_window_manager.spawn_quick_cortical_menu(objects, context)
	if SelectionSystem.OVERRIDE_USECASE.CORTICAL_PROPERTIES in override_usecases:
		var cortical_areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(objects)
		if len(cortical_areas) != 0:
			_window_manager.spawn_adv_cortical_properties(cortical_areas)
	if SelectionSystem.OVERRIDE_USECASE.CORTICAL_INSPECTOR in override_usecases:
		var inspector_areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(objects)
		var cortical_inspector: WindowCorticalInspector = _window_manager.get_open_cortical_inspector()
		if cortical_inspector != null and not inspector_areas.is_empty():
			cortical_inspector.focus_from_selection(inspector_areas)
	if SelectionSystem.OVERRIDE_USECASE.CLASSIFIER_PROPERTIES in override_usecases:
		var classifiers: Array[GenomeClassifier] = GenomeObject.filter_classifiers(objects)
		if not classifiers.is_empty():
			_window_manager.refresh_open_classifier_editor(classifiers[0])

#endregion


## Functionality related to screen size, theming, and scaling of all elements
#region Theming and Scaling
const THEME_FOLDER: StringName = "res://BrainVisualizer/UI/Themes/"

enum THEME_COLORS { # SO MANY COLORS
	DARK
}

signal screen_size_changed(new_screen_size: Vector2)
signal theme_changed(theme: Theme) ## New theme (likely with vustom scale changes) applied

var screen_size: Vector2:  # keep as float for easy division
	get: return _screen_size
var screen_center: Vector2:
	get: return _screen_size / 2.0
var loaded_theme: Theme:
	get: return _loaded_theme
var possible_UI_scales: Array[float]:
	get: return _possible_UI_scales
var loaded_theme_scale: Vector2:
	get: return _loaded_theme_scale

var _screen_size: Vector2
var _loaded_theme: Theme
var _loaded_theme_scale: Vector2 = Vector2(1.0, 1.0)
var _possible_UI_scales: Array[float] = []

# Split handle textures (generated at runtime to avoid SVG import sizing quirks)
var _split_handle_v: Texture2D = null ## @cursor:critical-path - UI affordance must be deterministic across platforms
var _split_handle_h: Texture2D = null ## @cursor:critical-path - UI affordance must be deterministic across platforms


## Ensures splitter handle textures exist. We generate these at runtime to guarantee pixel size
## (SVG import settings can clamp the rendered size and make the handle appear tiny).
func _ensure_split_handle_textures() -> void:
	# Always regenerate so edits to sizes/colors apply deterministically after restart/theme reload.
	# (These textures were previously cached and could make changes appear to have no effect.)
	#
	# "Option A + B":
	# - Make the handle visually thicker (bigger bump)
	# - Keep it elegant with longer "|| / ==" marks
	# Make marks 3x longer:
	# - Vertical: increase texture height (length), keep width (thickness)
	# - Horizontal: increase texture width (length), keep height (thickness)
	_split_handle_v = _make_split_handle_texture(Vector2i(20, 216), true)  # thickness 20px, 3x length
	_split_handle_h = _make_split_handle_texture(Vector2i(216, 20), false) # thickness 20px, 3x length


## Generates an "||" (or "==") split handle icon of a known pixel size.
static func _make_split_handle_texture(size_px: Vector2i, is_vertical: bool) -> Texture2D:
	var img: Image = Image.create(size_px.x, size_px.y, false, Image.FORMAT_RGBA8)
	img.fill(UIColors.CLEAR)
	# Brighter neutral gray so it reads on dark backgrounds.
	# Slightly dimmed (per UX feedback) while remaining discoverable.
	var bar_color: Color = UIColors.GRIP
	if is_vertical:
		# Two vertical bars centered in a fixed-width texture.
		var bar_w: int = maxi(2, int(size_px.x * 0.16))
		var gap: int = maxi(2, int(size_px.x * 0.12))
		var bar_h: int = maxi(14, int(size_px.y * 0.72)) # longer mark (Option B)
		var y0: int = (size_px.y - bar_h) / 2
		var x0: int = (size_px.x - (bar_w * 2 + gap)) / 2
		img.fill_rect(Rect2i(x0, y0, bar_w, bar_h), bar_color)
		img.fill_rect(Rect2i(x0 + bar_w + gap, y0, bar_w, bar_h), bar_color)
	else:
		# Two horizontal bars centered in a fixed-height texture.
		var bar_h2: int = maxi(2, int(size_px.y * 0.16))
		var gap2: int = maxi(2, int(size_px.y * 0.12))
		var bar_w2: int = maxi(14, int(size_px.x * 0.72)) # longer mark (Option B)
		var x02: int = (size_px.x - bar_w2) / 2
		var y02: int = (size_px.y - (bar_h2 * 2 + gap2)) / 2
		img.fill_rect(Rect2i(x02, y02, bar_w2, bar_h2), bar_color)
		img.fill_rect(Rect2i(x02, y02 + bar_h2 + gap2, bar_w2, bar_h2), bar_color)
	return ImageTexture.create_from_image(img)


## Given the element node, uses the theme_variant property to retrieve the minimum size of the current theme. If there is no theme variant, fall back onto the given default option
func get_minimum_size_from_loaded_theme_variant_given_control(control: Control, fallback_type: StringName) -> Vector2i:
	if control.theme_type_variation != &"":
		fallback_type = control.theme_type_variation
	return get_minimum_size_from_loaded_theme(fallback_type)

## Given the name of the element, try to grab the minimum size defined by the currently loaded theme. If element doesnt exist, return 32x32
func get_minimum_size_from_loaded_theme(element: StringName) -> Vector2i:
	var output: Vector2i = Vector2i(32,32)
	
	if loaded_theme == null:
		push_error("THEME: Theme has not been loaded correctly, a LOT of UI elements will be broken!")
		return output
	
	if loaded_theme.has_constant("size_x", element):
		output.x = loaded_theme.get_constant("size_x", element)
	else:
		push_error("THEME: Loaded theme file is missing size_x for element %s. There will be sizing issues!" % element)
	if BV.UI.loaded_theme.has_constant("size_y", element):
		output.y = loaded_theme.get_constant("size_y", element)
	else:
		push_error("THEME: Loaded theme file is missing size_y for element %s. There will be sizing issues!" % element)
	return output

## Attempts to switch toa  theme file with the given scale and color. If it doesnt exist, will do nothing
func request_switch_to_theme(requested_scale: float, color: THEME_COLORS) -> void:
	var theme_file: Theme = load_theme_resource(requested_scale, color)
	if theme_file == null:
		return
	_load_new_theme(theme_file)


## Scale picked by the user by hand. Kept for the next start.
func request_user_theme_scale(requested_scale: float, color: THEME_COLORS) -> void:
	print("UI: requesting scale change to ", requested_scale)
	_user_scale_factor = requested_scale / _system_scale()
	UserLayout.write("interface", "scale_factor", _user_scale_factor)
	request_switch_to_theme(requested_scale, color)


## Goes back to following the monitor.
func use_automatic_scale() -> void:
	_user_scale_factor = 0.0
	_startup_scale_locked_by_endpoint = false
	UserLayout.write("interface", "scale_factor", 0.0)
	_apply_interface_scale()


func is_scale_automatic() -> bool:
	return _user_scale_factor <= 0.0


## The scale BV uses on this monitor and window size when the user has not picked one.
func get_automatic_scale() -> float:
	return InterfaceScale.automatic(_system_scale(), _room_factor, OS.has_feature("web"), _possible_UI_scales)


func _system_scale() -> float:
	var screen: int = _resolve_screen_for_window(get_window())
	return InterfaceScale.system_scale(OS.get_name(), DisplayServer.screen_get_dpi(screen), _engine_display_scale())


## The window was resized or moved to another monitor. Waits until that is over.
func _on_display_changed() -> void:
	_apply_splash_scale()
	_rescale_timer.start()


func _apply_interface_scale() -> void:
	_room_factor = InterfaceScale.room_factor(get_viewport().get_visible_rect().size, _system_scale(), OS.has_feature("web"), _room_factor)
	if _startup_scale_locked_by_endpoint:
		return
	var target: float = get_automatic_scale()
	if not is_scale_automatic():
		target = InterfaceScale.nearest(_system_scale() * _user_scale_factor, _possible_UI_scales)
	if _loaded_theme == null or not is_equal_approx(target, _loaded_theme_scale.x):
		request_switch_to_theme(target, THEME_COLORS.DARK)


## Splash layout: one centered card (max SPLASH_CARD_MAX_W wide, SPLASH_GUTTER from the panel edges).
## Font sizes and spacing follow the smaller of the viewport's width and height. On short panels spacing
## tightens first, then the copyright line is hidden; the warning is always shown.
const SPLASH_CARD_MAX_W: float = 560.0
const SPLASH_GUTTER: float = 20.0

func _apply_splash_scale() -> void:
	var splash: Control = get_node_or_null("LoadingScreenOverlayLayer/TempLoadingScreen") as Control
	if splash == null:
		return
	# k = display scale (device px per logical/CSS px); the viewport is in device px.
	var k: float = _system_scale()
	var vp: Vector2 = get_viewport().get_visible_rect().size / k
	var s: float = clampf(minf(vp.x, vp.y) / 700.0, 0.5, 1.2)
	var gutter: float = SPLASH_GUTTER
	var card_w: float = maxf(1.0, minf(SPLASH_CARD_MAX_W, vp.x - 2.0 * gutter))
	var vb: String = "LoadingOverlay/VBoxContainer/"
	var wm: String = vb + "WarningPanel/WarningMargin/"
	# path -> [base size, min size, max size] in logical px; text stays readable on short panels
	var font_sizes: Dictionary = {
		vb + "TitleLabel": [34, 22, 34], vb + "Label": [18, 14, 16], vb + "StatusLabel": [18, 14, 16],
		wm + "WarningVBox/WarningTitle": [22, 18, 22], wm + "WarningVBox/WarningBody": [16, 14, 16],
		"BottomCenterOverlay/CopyrightLabel": [14, 12, 14],
	}
	for path: String in font_sizes:
		var label: Label = splash.get_node_or_null(path) as Label
		if label == null:
			continue
		label.add_theme_font_size_override("font_size", roundi(clampf(float(font_sizes[path][0]) * s, float(font_sizes[path][1]), float(font_sizes[path][2])) * k))
	var card: VBoxContainer = splash.get_node_or_null(vb.trim_suffix("/")) as VBoxContainer
	if card != null:
		card.custom_minimum_size.x = card_w * k
		var short: bool = vp.y < 480.0
		card.add_theme_constant_override("separation", roundi(18.0 * s * k * (0.5 if short else 1.0)))
	var margin_box: MarginContainer = splash.get_node_or_null(wm.trim_suffix("/")) as MarginContainer
	if margin_box != null:
		var mh: int = roundi(20.0 * s * k)
		var mv: int = roundi((10.0 if vp.y >= 480.0 else 6.0) * s * k)
		margin_box.add_theme_constant_override("margin_left", mh)
		margin_box.add_theme_constant_override("margin_right", mh)
		margin_box.add_theme_constant_override("margin_top", mv)
		margin_box.add_theme_constant_override("margin_bottom", mv)
	var shutdown_label: Label = splash.get_node_or_null(vb + "Label") as Label
	if shutdown_label != null:
		shutdown_label.visible = not shutdown_label.text.strip_edges().is_empty()
	var copyright: Label = splash.get_node_or_null("BottomCenterOverlay/CopyrightLabel") as Label
	if copyright != null:
		var h: float = copyright.get_combined_minimum_size().y
		copyright.offset_bottom = -gutter * 0.6 * k
		copyright.offset_top = copyright.offset_bottom - h
	_update_splash_copyright_visibility.call_deferred()


## Display scale: device px per logical (CSS) px. Web reads window.devicePixelRatio; native uses the engine screen scale.
func _engine_display_scale() -> float:
	var d: float = 1.0
	if OS.has_feature("web"):
		var v: Variant = JavaScriptBridge.eval("window.devicePixelRatio")
		if v != null and float(v) > 0.0:
			d = float(v)
	else:
		d = DisplayServer.screen_get_scale(get_window().current_screen)
	return maxf(d, 0.25)


## Hides the copyright line when the card plus that line do not fit the panel height.
func _update_splash_copyright_visibility() -> void:
	await get_tree().process_frame
	var splash: Control = get_node_or_null("LoadingScreenOverlayLayer/TempLoadingScreen") as Control
	if splash == null:
		return
	var card: Control = splash.get_node_or_null("LoadingOverlay/VBoxContainer") as Control
	var copyright: Label = splash.get_node_or_null("BottomCenterOverlay/CopyrightLabel") as Label
	if card == null or copyright == null:
		return
	var k: float = _system_scale()
	var strip: float = copyright.get_combined_minimum_size().y + SPLASH_GUTTER * k
	copyright.visible = card.get_combined_minimum_size().y + 2.0 * strip <= splash.size.y


## Load a theme file without switching the active UI theme.
func load_theme_resource(requested_scale: float, color: THEME_COLORS) -> Theme:
	var file_list: PackedStringArray = DirAccess.get_files_at(THEME_FOLDER)
	var color_suffix: StringName = "-" + THEME_COLORS.keys()[color] + ".tres"
	var guessing_file: StringName = ""
	for file: StringName in file_list:
		if !file.ends_with(color_suffix):
			continue
		var base: StringName = file.get_slice("-", 0)
		if base.is_valid_float() and abs(base.to_float() - requested_scale) < 0.0001:
			guessing_file = file
			break
	if guessing_file == "":
		push_error("THEME: Unable to find theme file matching scale %s and color %s!" % [requested_scale, THEME_COLORS.keys()[color]])
		return null
	var theme_file: Theme = load(THEME_FOLDER + guessing_file)
	if theme_file == null:
		push_error("THEME:  Found theme file %s but unable to parse file as a theme!" % guessing_file)
		return null
	return theme_file


## Updates the screensize 
func _update_screen_size():
	_screen_size = get_viewport().get_visible_rect().size
	screen_size_changed.emit(screen_size)
	if _window_manager != null:
		_window_manager.fit_windows.call_deferred()

## Used to reposition notifications so they dont intersect with top bar
func _top_bar_resized() -> void:
	workspace.refresh()


## The panels around the 3D view, and what floats over the view.
func _setup_workspace() -> void:
	workspace.name = "Workspace"
	add_child(workspace)
	var status_bar := StatusBar.new()
	workspace.setup(explorer, PropertiesPanel.new(), status_bar)
	_fps_label = status_bar.fps_label
	_mouse_context_label = status_bar.context_label
	workspace.area_changed.connect(func(area: Rect2) -> void:
		($CB_Holder as TempSplit).fit(area)
		_notification_system.place_in(area, _screen_size))
	($CB_Holder.get_child(0) as Control).item_rect_changed.connect(workspace.refresh_main_view)
	$CB_Holder.visibility_changed.connect(workspace.refresh_main_view)

func _load_new_theme(theme: Theme) -> void:
	var scalar: Vector2 = Vector2(1,1)
	
	_loaded_theme = theme
	# Ensure split handles are a consistent, visible size across all platforms/themes.
	_ensure_split_handle_textures()
	_loaded_theme.set_icon("h_grabber", "SplitContainer", _split_handle_v)
	_loaded_theme.set_icon("v_grabber", "SplitContainer", _split_handle_h)
	_loaded_theme.set_icon("h_touch_dragger", "SplitContainer", _split_handle_v)
	_loaded_theme.set_icon("v_touch_dragger", "SplitContainer", _split_handle_h)
	_loaded_theme.set_icon("grabber", "HSplitContainer", _split_handle_v)
	_loaded_theme.set_icon("grabber", "VSplitContainer", _split_handle_h)
	_loaded_theme.set_icon("touch_dragger", "HSplitContainer", _split_handle_v)
	_loaded_theme.set_icon("touch_dragger", "VSplitContainer", _split_handle_h)
	if _loaded_theme.has_constant("size_x", "generic_scale"):
		scalar.x = float(_loaded_theme.get_constant("size_x", "generic_scale")) / 4.0
	else:
		push_error("UI: Unable to find size_x under the generic_scale type of the newely loaded theme! There will be scaling issues!")
	if _loaded_theme.has_constant("size_y", "generic_scale"):
		scalar.y = float(_loaded_theme.get_constant("size_y", "generic_scale")) / 4.0
	else:
		push_error("UI: Unable to find size_y under the generic_scale type of the newely loaded theme! There will be scaling issues!")
	
	_loaded_theme_scale = scalar

	# IMPORTANT: Ensure the theme is actually applied to the active UI Control tree.
	# Many BV widgets opt-in to theme_changed and set their own theme, but core containers
	# like SplitContainer will continue using the project default theme unless we set it here.
	#
	# This is the key reason prior "make it bigger" changes appeared to have no effect.
	if has_node("/root/BrainVisualizer/UIManager/CB_Holder"):
		$CB_Holder.theme = _loaded_theme
		# Ensure nested UIView inherits the theme even if reparented later.
		if $CB_Holder.has_node("UIView"):
			$CB_Holder/UIView.theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/TopBar"):
		$TopBar.theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/NotificationSystem"):
		$NotificationSystem.theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/LoadingScreenOverlayLayer/TempLoadingScreen"):
		$LoadingScreenOverlayLayer/TempLoadingScreen.theme = _loaded_theme

	$VersionLabel.theme = theme
	_apply_splash_scale()
	theme_changed.emit(theme)


func _find_possible_scales() -> void:
	_possible_UI_scales.clear()
	var file_list: PackedStringArray = DirAccess.get_files_at(THEME_FOLDER)
	for file: StringName in file_list:
		var first_part: StringName = file.get_slice("-", 0)
		if first_part.is_valid_float():
			_possible_UI_scales.append(first_part.to_float())
	_possible_UI_scales.sort()

## Resolves the display index for metrics that must match the monitor showing BV (DPI, scale),
## not the OS primary display. On macOS, [member Window.current_screen] and usable-rect probes alone
## can track the main display until the window is fully placed.
func _resolve_screen_for_window(window: Window) -> int:
	var screen_count: int = DisplayServer.get_screen_count()
	if screen_count <= 1:
		return 0
	var wid: int = window.get_window_id()
	var reported: int = DisplayServer.window_get_current_screen(wid)
	if reported >= 0 and reported < screen_count:
		return reported
	var window_center: Vector2i = window.position + (window.size / 2)
	for i in range(screen_count):
		var sp: Vector2i = DisplayServer.screen_get_position(i)
		var sz: Vector2i = DisplayServer.screen_get_size(i)
		var full_rect: Rect2i = Rect2i(sp, sz)
		if full_rect.has_point(window_center):
			return i
	var mouse_pos: Vector2i = DisplayServer.mouse_get_position()
	for i in range(screen_count):
		var sp2: Vector2i = DisplayServer.screen_get_position(i)
		var sz2: Vector2i = DisplayServer.screen_get_size(i)
		var full_rect2: Rect2i = Rect2i(sp2, sz2)
		if full_rect2.has_point(mouse_pos):
			return i
	for i in range(screen_count):
		var usable_rect: Rect2i = DisplayServer.screen_get_usable_rect(i)
		if usable_rect.has_point(window_center):
			return i
	var fallback_screen: int = window.current_screen
	if fallback_screen >= 0 and fallback_screen < screen_count:
		return fallback_screen
	return 0

#endregion


const AREA_NEWS_DELAY_SEC: float = 0.4
const NEW_AREA_MS: int = 3000

var _area_news: Dictionary = {} ## What happened -> {area id: name}, until it is shown
var _area_added_at: Dictionary = {} ## Area id -> msec
var area_news_paused: bool = false ## While BV tidies up after FEAGI, which is not the user's doing
var _removed_objects: Array = []


## One message for everything that happens together. FEAGI follows each new area with an update, which is not news.
func _queue_area_news(what: StringName, area: AbstractCorticalArea) -> void:
	if what == &"addition":
		_area_added_at[area.cortical_ID] = Time.get_ticks_msec()
		if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and area.current_parent_region != null and area.current_parent_region.is_root_region() and not _position_history_busy:
			_notification_system.add_notification("%s is in the list on the left. The main view does not draw memory areas." % area.friendly_name)
	if _position_history_busy or area_news_paused: # "Undid ..." says it
		return
	if what == &"update" and _window_manager.has_open_edits_on_the_way(): # the properties panel already shows it
		return
	if what == &"update" and Time.get_ticks_msec() - int(_area_added_at.get(area.cortical_ID, -NEW_AREA_MS)) < NEW_AREA_MS:
		return
	if _area_news.is_empty():
		get_tree().create_timer(AREA_NEWS_DELAY_SEC).timeout.connect(_show_area_news)
	if what == &"removal": # what happened to it before is no longer news
		for earlier: Dictionary in _area_news.values():
			earlier.erase(area.cortical_ID)
	(_area_news.get_or_add(what, {}) as Dictionary)[area.cortical_ID] = area.friendly_name


func _show_area_news() -> void:
	var news := _area_news
	_area_news = {}
	for what in news:
		var names: Array = (news[what] as Dictionary).values()
		if names.is_empty():
			continue
		var verb: String = {&"addition": "Added", &"update": "Changed", &"removal": "Deleted"}[what]
		var what_it_is: String = names[0] if names.size() == 1 else "%d areas" % names.size()
		var classifier: String = _classifier_made_of(names)
		_notification_system.add_notification("%s %s." % [verb, what_it_is if classifier.is_empty() else "classifier " + classifier])


## A classifier comes and goes as several areas that all carry its name. Empty if [param names] are not one.
static func _classifier_made_of(names: Array) -> String:
	for area_name: Variant in names:
		if String(area_name).ends_with("_sample_mem"):
			var title := String(area_name).trim_suffix("_sample_mem")
			if names.size() > 1 and names.all(func(other: Variant) -> bool: return String(other).begins_with(title)):
				return title
	return ""


## Windows, tabs and moves that are about something deleted would otherwise stay open and act on nothing.
func _on_genome_object_removed(object: GenomeObject) -> void:
	if _removed_objects.is_empty():
		_let_go_of_removed_objects.call_deferred()
	_removed_objects.append(object)


func _let_go_of_removed_objects() -> void:
	var gone := _removed_objects
	_removed_objects = []
	_selection_system.drop_removed(gone)
	for brain_monitor in _find_all_brain_monitors_in_scene_tree():
		brain_monitor.transforms.cancel_if_moving_any_of(gone)
	_window_manager.close_windows_about(gone)
	if _root_UI_view != null and gone.any(func(object: GenomeObject) -> bool: return object is BrainRegion):
		_root_UI_view.close_views_absent_from_genome()
		_collapse_split_if_region_tabs_empty()


## Brings areas the user just made into view, unless they are there already.
func show_new_areas(ids: Array) -> void:
	if _position_history_busy:
		return
	await get_tree().create_timer(0.2).timeout
	var view := get_active_brain_monitor()
	if view == null:
		return
	for id in ids:
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(id), null)
		var viz := view.get_cortical_area_visualization(String(id))
		if area == null or viz == null or view.shows_area(viz):
			continue
		if view.is_inside_tree() and FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.size() > 1 and view == temp_root_bm:
			view.focus_on_cortical_area(area)
		else:
			view.frame_all()
		return


## To prevent spam, some signals are first validated to ensure they aren't being spammed
#region Notification Filtering Proxies

## Not while a brain is being opened, and not during undo, which has a message of its own.
func _tells_about_changes() -> bool:
	return FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY and genome_history.is_accepting() \
		and not FeagiCore.feagi_local_cache.is_replacing and not FeagiCore.feagi_local_cache.is_clearing


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_cortical_area_added(cortical_area: AbstractCorticalArea) -> void:
	if not _tells_about_changes():
		return
	_queue_area_news(&"addition", cortical_area)
	
	
## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
## Also refreshes visualization when properties are updated
func _proxy_notification_cortical_area_updated(cortical_area: AbstractCorticalArea) -> void:
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	if FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications:
		return
	
	# print("UI: Cortical area %s properties updated - refreshing visualization" % cortical_area.cortical_ID)
	# print("  🔍 Current dimensions: %s" % cortical_area.dimensions_3D)
	# print("  🔍 Current coordinates: %s" % cortical_area.coordinates_3D)
	# print("  🔍 Current visibility (cortical_visibility): %s" % cortical_area.cortical_visibility)
	# print("  🔍 Cortical type: %s" % cortical_area.cortical_type)
	# print("  🔍 Voxel granularity: %s" % cortical_area.visualization_voxel_granularity)
	
	# CRITICAL FIX (similar to clone coordinate fix): Force-trigger dimension update signal
	# to refresh renderer even if dimensions haven't changed. This ensures visualization
	# stays in sync after property updates (e.g., firing threshold changes).
	# The renderer is connected to dimensions_3D_updated signal and will refresh all visuals.
	# print("  🔧 Emitting dimensions_3D_updated signal with dims: %s" % cortical_area.dimensions_3D)
	var current_dims = cortical_area.dimensions_3D
	cortical_area.dimensions_3D_updated.emit(current_dims)
	
	# Also refresh granularity-specific visuals
	cortical_area.BV_refresh_renderer_visuals()
	# print("  ✅ Visualization refresh complete for %s" % cortical_area.cortical_ID)
	
	if _tells_about_changes():
		_queue_area_news(&"update", cortical_area)
	
	
## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_cortical_area_removed(cortical_area: AbstractCorticalArea) -> void:
	if not _tells_about_changes():
		return
	_queue_area_news(&"removal", cortical_area)
	
## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_mappings_updated(source: AbstractCorticalArea, destination: AbstractCorticalArea) -> void:
	if not _tells_about_changes():
		return
	_notification_system.add_notification(("Changed the connection from %s to %s." if source.efferent_mappings.has(destination) else "Removed the connection from %s to %s.") % [source.friendly_name, destination.friendly_name])


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_morphology_added(morphology: BaseMorphology) -> void:
	if not _tells_about_changes():
		return
	_notification_system.add_notification("Added the rule %s." % morphology.name)


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_morphology_updated(morphology: BaseMorphology) -> void:
	if not _tells_about_changes():
		return
	_notification_system.add_notification("Changed the rule %s." % morphology.name)


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func _proxy_notification_morphology_removed(morphology: BaseMorphology) -> void:
	if not _tells_about_changes():
		return
	_notification_system.add_notification("Removed the rule %s." % morphology.name)

#endregion

#region Icons for cortical areas

const ICON_CUSTOM_INPUT: StringName = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/unknowns/custom-input.png"
const ICON_CUSTOM_OUTPUT: StringName = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/unknowns/custom-output.png"

const KNOWN_ICON_PATHS : Dictionary = {
	"ishock" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/ishk.png",
	"iv00_C" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/iimg.png",
	"i_hear" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/i_hear.png",
	"i_spos" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/isvp00.png",
	"i__acc" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/i__acc.png",
	"i__bat" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/ibat.png",
	"i__bci" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/i__bci.png",
	"i__gyr" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/i__gyr.png",
	"i__inf" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/iinf.png",
	"i__pro" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/ipro.png",
	"idpt" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/ilidar.png",
	"i___id" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/i___id.png",
	"o__mot" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/omot.png",
	"___pwr" : "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/_power.png",
}

## Gets the icon texture given the cortical ID
static func get_icon_texture_by_ID(cortical_ID: StringName, fallback_is_input: bool = true) -> Texture:
	# First try dynamic lookup in knowns/<ID>.png as per asset naming convention
	var knowns_base: String = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/"
	var candidate_path: String = knowns_base + String(cortical_ID) + ".png"
	if ResourceLoader.exists(candidate_path):
		return (load(candidate_path) as Texture)
	# Fallback to curated mapping table (legacy)
	if cortical_ID in KNOWN_ICON_PATHS:
		return (load(KNOWN_ICON_PATHS[cortical_ID]) as Texture)
	# Final fallback to placeholders in unknowns/
	if fallback_is_input:
		return  (load(ICON_CUSTOM_INPUT) as Texture)
	else:
		return  (load(ICON_CUSTOM_OUTPUT) as Texture)

## Visible brain monitor that is drawing this cortical area, if one exists.
func find_visible_brain_monitor_with_cortical_area(cortical_id: String) -> UI_BrainMonitor_3DScene:
	var hidden_match: UI_BrainMonitor_3DScene = null
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm == null or not bm.has_cortical_area_visualization(cortical_id):
			continue
		if bm.is_visible_in_tree():
			return bm
		if hidden_match == null:
			hidden_match = bm
	return hidden_match


## Gets the currently active brain monitor (either main or currently focused tab)
func get_active_brain_monitor() -> UI_BrainMonitor_3DScene:
	# First try to find the currently active tab brain monitor
	var active_tab_bm = _find_active_tab_brain_monitor()
	if active_tab_bm != null and active_tab_bm.is_visible_in_tree(): # Main View Only hides the tabs but keeps them
		return active_tab_bm
	
	# Fall back to main brain monitor if no tab is active
	return temp_root_bm

## True when the main split container shows Circuit Builder + Brain Monitor (not single full-width or hidden).
func is_split_view_open() -> bool:
	if not has_node("CB_Holder"):
		return false
	var ts: Node = $CB_Holder
	if ts is TempSplit:
		var split: TempSplit = ts as TempSplit
		return split.visible and split.current_state != TempSplit.STATES.CB_CLOSED
	return false

## Root-viewport occlusion rect for the split dragger lane (the "invisible" slider strip between panes).
## Placement samplers should avoid this region because objects created there appear under/inside the divider area.
func get_split_view_occlusion_rects_in_root_viewport() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not has_node("CB_Holder"):
		return out
	var ts_node: Node = $CB_Holder
	if not (ts_node is TempSplit):
		return out
	var split: TempSplit = ts_node as TempSplit
	if not split.is_visible_in_tree() or split.collapsed:
		return out
	# Only when dragger is shown in interactive split layouts.
	if split.dragger_visibility != SplitContainer.DRAGGER_VISIBLE:
		return out
	var sep: int = 20
	if split.theme != null:
		sep = int(split.get_theme_constant("separation", "SplitContainer"))
	var origin: Vector2 = split.get_global_position()
	var s: Vector2 = split.size
	var lane: Rect2
	if split.vertical:
		# Top/bottom panes: horizontal dragger lane.
		lane = Rect2(
			Vector2(origin.x, origin.y + float(split.split_offset) - float(sep) * 0.5),
			Vector2(maxf(1.0, s.x), maxf(1.0, float(sep)))
		)
	else:
		# Left/right panes: vertical dragger lane.
		lane = Rect2(
			Vector2(origin.x + float(split.split_offset) - float(sep) * 0.5, origin.y),
			Vector2(maxf(1.0, float(sep)), maxf(1.0, s.y))
		)
	# Small safety grow so we don't place exactly at divider edge.
	out.append(lane.grow(3.0))
	return out

## Full split container rect in root viewport space (used when sampling a monitor rendered behind split UI).
func get_split_view_cover_rect_in_root_viewport() -> Rect2:
	if not has_node("CB_Holder") or not is_split_view_open():
		return Rect2()
	if BV == null or BV.WM == null:
		return Rect2()
	var holder := $CB_Holder as Control
	if holder == null or not holder.is_visible_in_tree():
		return Rect2()
	return BV.WM.get_anchor_rect_for_placement(holder)

## Rect behind the split divider line in root viewport space.
## Vertical split (top/bottom panes): blacklist area BELOW divider line.
## Horizontal split (left/right panes): blacklist area RIGHT of divider line.
func get_split_view_behind_line_occlusion_rect_in_root_viewport() -> Rect2:
	if not has_node("CB_Holder") or not is_split_view_open():
		return Rect2()
	var ts_node: Node = $CB_Holder
	if not (ts_node is TempSplit):
		return Rect2()
	var split: TempSplit = ts_node as TempSplit
	if not split.is_visible_in_tree() or split.collapsed:
		return Rect2()
	var viewport_rect: Rect2 = get_viewport().get_visible_rect()
	if not viewport_rect.has_area():
		return Rect2()
	var sep: int = 20
	if split.theme != null:
		sep = int(split.get_theme_constant("separation", "SplitContainer"))
	if split.vertical:
		# top/bottom: divider is horizontal at Y (global in root viewport space).
		var divider_y: float = split.get_global_position().y + float(split.split_offset)
		var start_y: float = divider_y + float(sep) * 0.5
		var h: float = (viewport_rect.position.y + viewport_rect.size.y) - start_y
		if h <= 0.0:
			return Rect2()
		return Rect2(
			Vector2(viewport_rect.position.x, start_y),
			Vector2(viewport_rect.size.x, h)
		)
	# left/right: divider is vertical at X
	var divider_x: float = split.get_global_position().x + float(split.split_offset)
	var start_x: float = divider_x + float(sep) * 0.5
	var w: float = (viewport_rect.position.x + viewport_rect.size.x) - start_x
	if w <= 0.0:
		return Rect2()
	return Rect2(
		Vector2(start_x, viewport_rect.position.y),
		Vector2(w, viewport_rect.size.y)
	)

## Picks a Brain Monitor tab from [param tab_container]; prefers current tab if it is a BM, else first BM tab.
func _pick_brain_monitor_from_tab_container_prefer_current(tab_container: UITabContainer) -> UI_BrainMonitor_3DScene:
	if tab_container == null or tab_container.get_tab_count() < 1:
		return null
	var cur: Control = tab_container.get_tab_control(tab_container.current_tab) as Control
	if cur is UI_BrainMonitor_3DScene:
		return cur as UI_BrainMonitor_3DScene
	var n: int = tab_container.get_tab_count()
	for i in n:
		var c: Control = tab_container.get_tab_control(i) as Control
		if c is UI_BrainMonitor_3DScene:
			return c as UI_BrainMonitor_3DScene
	return null

## When split view is on, finds a BM inside [UIView] (secondary panel first). These nodes draw above [member temp_root_bm]'s tree branch.
func _find_brain_monitor_in_split_layout() -> UI_BrainMonitor_3DScene:
	if _root_UI_view == null or _root_UI_view.mode != UIView.MODE.SPLIT:
		return null
	var secondary: UITabContainer = _root_UI_view.get_secondary_tab_container()
	if secondary != null:
		var bm_sec: UI_BrainMonitor_3DScene = _pick_brain_monitor_from_tab_container_prefer_current(secondary)
		if bm_sec != null:
			return bm_sec
	var primary_child: Control = _root_UI_view._get_primary_child()
	if primary_child is UITabContainer:
		return _pick_brain_monitor_from_tab_container_prefer_current(primary_child as UITabContainer)
	if primary_child is UIView:
		var nested: Array[UITabContainer] = (primary_child as UIView).get_recursive_UITabContainer_children()
		for tc in nested:
			var b: UI_BrainMonitor_3DScene = _pick_brain_monitor_from_tab_container_prefer_current(tc)
			if b != null:
				return b
	return null

## Scans all tab containers under the root [UIView] for any Brain Monitor (e.g. non-split or nested layouts).
func _find_any_brain_monitor_in_root_ui_view_tabs() -> UI_BrainMonitor_3DScene:
	if _root_UI_view == null:
		return null
	var tabs: Array[UITabContainer] = _root_UI_view.get_recursive_UITabContainer_children()
	for tc in tabs:
		var bm: UI_BrainMonitor_3DScene = _pick_brain_monitor_from_tab_container_prefer_current(tc)
		if bm != null:
			return bm
	return null

## True when [param bm] is rendered inside the split container branch (above temp_root/test branch).
func _is_brain_monitor_under_cb_holder(bm: UI_BrainMonitor_3DScene) -> bool:
	if bm == null or not has_node("CB_Holder"):
		return false
	var holder: Node = $CB_Holder
	return holder.is_ancestor_of(bm)

## Visible brain monitor currently rendered inside [CB_Holder]. Prefer this in split mode.
func _find_visible_brain_monitor_under_cb_holder() -> UI_BrainMonitor_3DScene:
	var all_bms: Array[UI_BrainMonitor_3DScene] = _find_all_brain_monitors_in_scene_tree()
	for bm in all_bms:
		if bm != null and bm.is_visible_in_tree() and _is_brain_monitor_under_cb_holder(bm):
			return bm
	return null

## Any brain monitor under [CB_Holder] (visible preferred, then first match).
func _find_any_brain_monitor_under_cb_holder() -> UI_BrainMonitor_3DScene:
	var first_any: UI_BrainMonitor_3DScene = null
	for bm in _find_all_brain_monitors_in_scene_tree():
		if not _is_brain_monitor_under_cb_holder(bm):
			continue
		if first_any == null:
			first_any = bm
		if bm.is_visible_in_tree():
			return bm
	return first_any

func get_active_hover_brain_monitor() -> UI_BrainMonitor_3DScene:
	return _active_hover_bm


## True when the cursor is inside a visible Brain Monitor tab, not [member temp_root_bm].
func is_mouse_over_tab_brain_monitor() -> bool:
	for bm in _find_all_brain_monitors_in_scene_tree():
		if bm == null or not is_instance_valid(bm) or bm == temp_root_bm:
			continue
		if not bm.is_visible_in_tree():
			continue
		if bm.is_mouse_inside_subviewport():
			return true
	return false


func _can_paste_voxels_to_brain_monitor() -> bool:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if KeybindCatalog.focus_blocks_keybinds(focus_owner):
		return false
	if _active_hover_bm == null or not is_instance_valid(_active_hover_bm):
		return false
	return _active_hover_bm.brain_monitor_mouse_context_cortical_id() != &""


## Pastes union of all clipboard voxels into the cortical area currently highlighted by mouseover.
func _try_paste_clipboard_voxels_to_hovered_area() -> bool:
	if not _can_paste_voxels_to_brain_monitor():
		if not KeybindCatalog.focus_blocks_keybinds(get_viewport().gui_get_focus_owner()):
			_notification_system.add_notification("There are no copied neurons to paste. Copy some with Ctrl+C first." \
					if VoxelClipboardPayload.parse_from_clipboard_text(DisplayServer.clipboard_get()).is_empty() \
					else "Point at an area in a 3D view, then press Ctrl+V to paste the neurons there.")
		return false
	var bm: UI_BrainMonitor_3DScene = _active_hover_bm
	var target_area_id: StringName = bm.brain_monitor_mouse_context_cortical_id()
	var clipboard_payload: Dictionary = VoxelClipboardPayload.parse_from_clipboard_text(DisplayServer.clipboard_get())
	if clipboard_payload.is_empty():
		_notification_system.add_notification("There are no copied neurons to paste. Copy some with Ctrl+C first.")
		return false
	var union_voxels: Array[Vector3i] = VoxelClipboardPayload.union_all_voxels(clipboard_payload)
	if union_voxels.is_empty():
		return false
	var copied := union_voxels.size()
	union_voxels = VoxelClipboardPayload.fitting(union_voxels, bm.get_cortical_area_visualization(String(target_area_id)).cortical_area.dimensions_3D)
	if union_voxels.is_empty():
		_notification_system.add_notification("None of the copied neurons fit into this area.")
		return true
	var apply_result: Dictionary = bm.apply_voxels_to_cortical_area_selection(target_area_id, union_voxels)
	var added_count: int = int(apply_result.get("added_count", 0))
	if added_count == 0:
		return false
	var target_area: AbstractCorticalArea = bm.get_cortical_area_visualization(String(target_area_id)).cortical_area
	var area_label: String = String(target_area.friendly_name) if target_area != null and not String(target_area.friendly_name).is_empty() else String(target_area_id)
	if BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification(
			"Pasted %d neuron%s into %s." % [added_count, "" if added_count == 1 else "s", area_label] \
			+ ("" if union_voxels.size() == copied else " %d of %d did not fit." % [copied - union_voxels.size(), copied])
		)
	return true

## Brain monitor to use for new-circuit preview placement: [member temp_root_bm] lives under [code]test[/code] and renders **behind** [CB_Holder], so when split (or any embedded BM) exists, prefer those instances.
func get_brain_monitor_for_new_circuit_preview() -> UI_BrainMonitor_3DScene:
	# Non-split layouts:
	# - If user is interacting with a BM, use that BM (hovered or active BM tab).
	# - Otherwise default to main-scene BM.
	if not is_split_view_open():
		var hovered_any: UI_BrainMonitor_3DScene = get_active_hover_brain_monitor()
		if hovered_any != null and hovered_any.is_visible_in_tree():
			return hovered_any
		var active_tab_bm: UI_BrainMonitor_3DScene = _find_active_tab_brain_monitor()
		if active_tab_bm != null and active_tab_bm.is_visible_in_tree():
			return active_tab_bm
		if temp_root_bm != null and temp_root_bm.is_visible_in_tree():
			return temp_root_bm
		var active_any: UI_BrainMonitor_3DScene = get_active_brain_monitor()
		if active_any != null and active_any.is_visible_in_tree():
			return active_any
		return temp_root_bm

	if is_split_view_open():
		# 1) Best signal: BM currently under mouse in split branch.
		var hovered: UI_BrainMonitor_3DScene = get_active_hover_brain_monitor()
		if hovered != null and _is_brain_monitor_under_cb_holder(hovered):
			return hovered
		# 2) Current tab selection in split layout (secondary-first traversal).
		var split_bm: UI_BrainMonitor_3DScene = _find_brain_monitor_in_split_layout()
		if split_bm != null and _is_brain_monitor_under_cb_holder(split_bm):
			return split_bm
		# 3) Active tab BM if it belongs to split branch.
		var tab_bm: UI_BrainMonitor_3DScene = _find_active_tab_brain_monitor()
		if tab_bm != null and _is_brain_monitor_under_cb_holder(tab_bm):
			return tab_bm
		# 4) Fallbacks inside split branch.
		var split_visible_bm: UI_BrainMonitor_3DScene = _find_visible_brain_monitor_under_cb_holder()
		if split_visible_bm != null:
			return split_visible_bm
		var split_any_bm: UI_BrainMonitor_3DScene = _find_any_brain_monitor_under_cb_holder()
		if split_any_bm != null:
			return split_any_bm
	var active: UI_BrainMonitor_3DScene = get_active_brain_monitor()
	if active != null:
		return active
	return temp_root_bm

## Find the brain monitor that should display this cortical area using EXACT same logic as _add_cortical_area()
func get_brain_monitor_for_cortical_area(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	if cortical_area == null:
		return get_active_brain_monitor()

	# Prefer the brain monitor that directly contains this cortical area (its direct parent region)
	var direct_parent_bm := _find_brain_monitor_for_area_direct_parent(cortical_area)
	if direct_parent_bm != null:
		return direct_parent_bm

	# Fallback: Use the broader acceptance logic (may include root monitor)
	var target_brain_monitor = _find_brain_monitor_using_add_cortical_area_logic(cortical_area)
	if target_brain_monitor != null:
		return target_brain_monitor
	
	# Fallback to active brain monitor
	return get_active_brain_monitor()

## Find brain monitor using the exact same logic as UI_BrainMonitor_3DScene._add_cortical_area()
func _find_brain_monitor_using_add_cortical_area_logic(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	# Check main brain monitor first (root region)
	if temp_root_bm != null and _would_brain_monitor_accept_cortical_area(temp_root_bm, cortical_area):
		return temp_root_bm
	
	# Search all brain monitors in the scene tree
	var all_brain_monitors = _find_all_brain_monitors_in_scene_tree()
	for bm in all_brain_monitors:
		if _would_brain_monitor_accept_cortical_area(bm, cortical_area):
			return bm
	
	return null

## Returns all visible brain monitors in the scene tree
func get_all_visible_brain_monitors() -> Array[UI_BrainMonitor_3DScene]:
	var all_bms: Array[UI_BrainMonitor_3DScene] = _find_all_brain_monitors_in_scene_tree()
	var visible_bms: Array[UI_BrainMonitor_3DScene] = []
	for bm in all_bms:
		if bm != null and bm.is_visible_in_tree():
			visible_bms.append(bm)
	return visible_bms

## Finds a brain monitor whose representing region directly contains the cortical area
func _find_brain_monitor_for_area_direct_parent(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	if cortical_area == null:
		return null
	# Search all visible brain monitors first, prefer a more specific region over root
	var candidates: Array[UI_BrainMonitor_3DScene] = get_all_visible_brain_monitors()
	for bm in candidates:
		var rep = bm._representing_region
		if rep != null and rep.is_cortical_area_in_region_directly(cortical_area):
			return bm
	return null

## Returns the brain monitor that represents the given region (visible preferred)
func get_brain_monitor_for_region(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	if region == null:
		return null
	var all_bms: Array[UI_BrainMonitor_3DScene] = _find_all_brain_monitors_in_scene_tree()
	var region_id_str: String = str(region.region_ID)
	var fallback: UI_BrainMonitor_3DScene = null
	for bm in all_bms:
		if bm == null or bm._representing_region == null:
			continue
		if str(bm._representing_region.region_ID) == region_id_str:
			if bm.is_visible_in_tree():
				return bm
			fallback = bm
	return fallback

## Checks whether the given cortical area is considered I/O of the region
func is_area_io_of_region(area: AbstractCorticalArea, region: BrainRegion) -> bool:
	if area == null or region == null:
		return false
	for partial_mapping in region.partial_mappings:
		if partial_mapping.internal_target_cortical_area == area:
			return true
	return false

## Every 3D scene in the tree (root scene and open tabs), in tree order. Called each frame, so it reads a group instead of
## searching the tree.
func _find_all_brain_monitors_in_scene_tree() -> Array[UI_BrainMonitor_3DScene]:
	var all_brain_monitors: Array[UI_BrainMonitor_3DScene] = []
	if is_inside_tree():
		all_brain_monitors.assign(get_tree().get_nodes_in_group(UI_BrainMonitor_3DScene.GROUP))
	return all_brain_monitors

## Check if a brain monitor would accept this cortical area using the same logic as _add_cortical_area()
func _would_brain_monitor_accept_cortical_area(brain_monitor: UI_BrainMonitor_3DScene, cortical_area: AbstractCorticalArea) -> bool:
	if brain_monitor == null or cortical_area == null:
		return false
	
	var representing_region = brain_monitor._representing_region
	if representing_region == null:
		return false
	
	# Use the EXACT same logic as UI_BrainMonitor_3DScene._add_cortical_area()
	var is_directly_in_region = representing_region.is_cortical_area_in_region_directly(cortical_area)
	var is_io_of_child_region = _is_area_input_output_of_child_region_for_brain_monitor(brain_monitor, cortical_area)
	
	# Same condition as _add_cortical_area(): accept if directly in region OR I/O of child region
	return is_directly_in_region or is_io_of_child_region

## Helper to check if area is I/O of child region (EXACT same logic as brain monitor)
func _is_area_input_output_of_child_region_for_brain_monitor(brain_monitor: UI_BrainMonitor_3DScene, cortical_area: AbstractCorticalArea) -> bool:
	var representing_region = brain_monitor._representing_region
	if representing_region == null:
		return false
	
	# Use EXACT same logic as UI_BrainMonitor_3DScene._is_area_input_output_of_child_region()
	for child_region: BrainRegion in representing_region.contained_regions:
		if _is_area_input_output_of_specific_child_region_for_brain_monitor(cortical_area, child_region):
			return true
	
	return false

## EXACT copy of UI_BrainMonitor_3DScene._is_area_input_output_of_specific_child_region()
func _is_area_input_output_of_specific_child_region_for_brain_monitor(area: AbstractCorticalArea, child_region: BrainRegion) -> bool:
	# Method 1: Check connection chain links first
	for link: ConnectionChainLink in child_region.input_open_chain_links:
		if link.destination == area:
			return true
	
	for link: ConnectionChainLink in child_region.output_open_chain_links:
		if link.source == area:
			return true
	
	# Method 2: Check partial mappings (from FEAGI direct inputs/outputs arrays)
	for partial_mapping in child_region.partial_mappings:
		if partial_mapping.internal_target_cortical_area == area:
			return true
	
	return false





## Recursively searches for the currently active brain monitor tab
func _find_active_tab_brain_monitor() -> UI_BrainMonitor_3DScene:
	return _search_for_active_brain_monitor_in_view(_root_UI_view)

## Brain monitor tab whose [TabContainer] current tab is a BM, or null if the active tab is not a BM.
func get_brain_monitor_for_active_tab() -> UI_BrainMonitor_3DScene:
	return _find_active_tab_brain_monitor()

## Circuit Builder tab whose [TabContainer] current tab is a CB, or null if the active tab is not a CB.
func get_circuit_builder_for_active_tab() -> CircuitBuilder:
	return _find_active_tab_circuit_builder_in_view(_root_UI_view)

## Brings the whole-genome Circuit Schematic tab to the front, opening it beside the main circuit's
## Circuit Builder when it isn't open yet. Shows the circuit panel if it is hidden.
func show_circuit_schematic() -> void:
	if _root_UI_view == null:
		return
	_root_UI_view.show_2d_pane(true)
	_open_split_view()
	var tabs: Array[UITabContainer] = _root_UI_view.get_recursive_UITabContainer_children()
	for tab_container in tabs:
		if tab_container != null and tab_container.show_circuit_schematic_if_open():
			return
	var target: UITabContainer = null
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region != null:
		target = _root_UI_view.return_UITabContainer_holding_CB_of_given_region(root_region)
	if target == null and not tabs.is_empty():
		target = tabs[0]
	if target != null:
		target.spawn_circuit_schematic()


## Circuit Builder that represents the given region, or null if that tab is not open.
func get_circuit_builder_for_region(region: BrainRegion) -> CircuitBuilder:
	if region == null or _root_UI_view == null:
		return null
	var tabs: Array[UITabContainer] = _root_UI_view.get_recursive_UITabContainer_children()
	var fallback: CircuitBuilder = null
	for tab_container in tabs:
		if tab_container == null:
			continue
		var cb: CircuitBuilder = tab_container.return_CB_of_region(region)
		if cb == null:
			continue
		if cb.is_visible_in_tree():
			return cb
		fallback = cb
	return fallback

## Recursively searches a UIView for active brain monitor tabs
func _search_for_active_brain_monitor_in_view(ui_view: UIView) -> UI_BrainMonitor_3DScene:
	if ui_view == null:
		return null
	
	# Check if this UIView contains a TabContainer
	if ui_view.mode == UIView.MODE.TAB:
		var tab_container = ui_view._get_primary_child() as UITabContainer
		if tab_container != null and tab_container.get_tab_count() > 0:
			var active_control = tab_container.get_tab_control(tab_container.current_tab)
			if active_control is UI_BrainMonitor_3DScene:
				return active_control as UI_BrainMonitor_3DScene
	
	# If split mode, check both primary and secondary children
	elif ui_view.mode == UIView.MODE.SPLIT:
		# Check primary child (recursive)
		var primary_child = ui_view._get_primary_child()
		if primary_child is UIView:
			var result = _search_for_active_brain_monitor_in_view(primary_child as UIView)
			if result != null:
				return result
		elif primary_child is UITabContainer:
			var tab_container = primary_child as UITabContainer
			if tab_container.get_tab_count() > 0:
				var active_control = tab_container.get_tab_control(tab_container.current_tab)
				if active_control is UI_BrainMonitor_3DScene:
					return active_control as UI_BrainMonitor_3DScene
		
		# Check secondary child (recursive)
		var secondary_child = ui_view._get_secondary_child()
		if secondary_child is UIView:
			var result = _search_for_active_brain_monitor_in_view(secondary_child as UIView)
			if result != null:
				return result
		elif secondary_child is UITabContainer:
			var tab_container = secondary_child as UITabContainer
			if tab_container.get_tab_count() > 0:
				var active_control = tab_container.get_tab_control(tab_container.current_tab)
				if active_control is UI_BrainMonitor_3DScene:
					return active_control as UI_BrainMonitor_3DScene
	
	return null


## Recursively searches a UIView for active Circuit Builder tabs (same traversal as brain monitor search).
func _find_active_tab_circuit_builder_in_view(ui_view: UIView) -> CircuitBuilder:
	if ui_view == null:
		return null
	if ui_view.mode == UIView.MODE.TAB:
		var tab_container = ui_view._get_primary_child() as UITabContainer
		if tab_container != null and tab_container.get_tab_count() > 0:
			var active_control = tab_container.get_tab_control(tab_container.current_tab)
			if active_control is CircuitBuilder:
				return active_control as CircuitBuilder
	elif ui_view.mode == UIView.MODE.SPLIT:
		var primary_child = ui_view._get_primary_child()
		if primary_child is UIView:
			var result = _find_active_tab_circuit_builder_in_view(primary_child as UIView)
			if result != null:
				return result
		elif primary_child is UITabContainer:
			var tab_container = primary_child as UITabContainer
			if tab_container.get_tab_count() > 0:
				var active_control = tab_container.get_tab_control(tab_container.current_tab)
				if active_control is CircuitBuilder:
					return active_control as CircuitBuilder
		var secondary_child = ui_view._get_secondary_child()
		if secondary_child is UIView:
			var result2 = _find_active_tab_circuit_builder_in_view(secondary_child as UIView)
			if result2 != null:
				return result2
		elif secondary_child is UITabContainer:
			var tab_container2 = secondary_child as UITabContainer
			if tab_container2.get_tab_count() > 0:
				var active_control2 = tab_container2.get_tab_control(tab_container2.current_tab)
				if active_control2 is CircuitBuilder:
					return active_control2 as CircuitBuilder
	return null


#endregion
