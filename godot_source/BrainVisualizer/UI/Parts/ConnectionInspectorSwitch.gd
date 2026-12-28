extends UIPart
class_name ConnectionInspectorSwitch
## Turns the connection inspector on and off in the 3D views, and shows the button that stops it.


var connection_inspector_stop_layer: CanvasLayer
var _connection_inspector_stop_button: Button

## True while the shared bottom-right Stop Inspector button belongs to live voxel inspector.
var stop_overlay_for_live_inspector: bool = false


## Initializes the global mouse hover label shown in the screen corner.
## Floating bottom-right control so users can exit connection inspector without reaching the top bar.
func setup_connection_inspector_stop_overlay() -> void:
	connection_inspector_stop_layer = CanvasLayer.new()
	connection_inspector_stop_layer.name = "ConnectionInspectorStopLayer"
	connection_inspector_stop_layer.layer = 1 # behind the windows
	connection_inspector_stop_layer.visible = false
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
	_connection_inspector_stop_button.offset_left = -158.0
	_connection_inspector_stop_button.offset_top = STOP_BUTTON_TOP
	_connection_inspector_stop_button.offset_right = -18.0
	_connection_inspector_stop_button.offset_bottom = STOP_BUTTON_TOP + STOP_BUTTON_HEIGHT
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = UIColors.FLOATING
	style_normal.border_color = UIColors.BORDER_STRONG
	style_normal.set_border_width_all(2)
	style_normal.set_corner_radius_all(12)
	style_normal.content_margin_left = 12.0
	style_normal.content_margin_right = 12.0
	style_normal.content_margin_top = 6.0
	style_normal.content_margin_bottom = 6.0
	var style_hover: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = UIColors.BUTTON_HOVER
	style_hover.border_color = UIColors.TEXT_DIM
	var style_pressed: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = UIColors.BUTTON_PRESSED
	_connection_inspector_stop_button.add_theme_stylebox_override(&"normal", style_normal)
	_connection_inspector_stop_button.add_theme_stylebox_override(&"hover", style_hover)
	_connection_inspector_stop_button.add_theme_stylebox_override(&"pressed", style_pressed)
	_connection_inspector_stop_button.add_theme_color_override(&"font_color", UIColors.TEXT)
	_connection_inspector_stop_button.add_theme_color_override(&"font_hover_color", UIColors.TEXT_STRONG)
	_connection_inspector_stop_button.add_theme_color_override(&"font_pressed_color", UIColors.TEXT_ON_LIGHT)
	_connection_inspector_stop_button.pressed.connect(_on_connection_inspector_stop_pressed)
	host.add_child(_connection_inspector_stop_button)
	connection_inspector_stop_layer.add_child(host)
	ui.add_child(connection_inspector_stop_layer)


const STOP_BUTTON_TOP: float = -176.0 ## Above the axes
const STOP_BUTTON_HEIGHT: float = 34.0
const CORNER_BOTTOM: float = 12.0

## The selection capture, the firing recorder and this button share the lower right corner of the view, one above the other.
func place_corner() -> void:
	if _connection_inspector_stop_button == null:
		return
	var stop: float = STOP_BUTTON_HEIGHT + 8.0 if connection_inspector_stop_layer.visible else 0.0
	var reach := ui.firing_recorder.place(ui.voxel_capture.place(CORNER_BOTTOM, ui.firing_recorder.needed_height() + stop))
	var top := STOP_BUTTON_TOP if is_equal_approx(reach, CORNER_BOTTOM) else -reach - STOP_BUTTON_HEIGHT
	_connection_inspector_stop_button.offset_top = top
	_connection_inspector_stop_button.offset_bottom = top + STOP_BUTTON_HEIGHT


## Shows or hides the floating stop control when connection inspector (global neural connection arcs) is active.
func set_connection_inspector_stop_overlay_visible(visible: bool) -> void:
	_stop_wanted = visible
	make_way_for_move()


var _stop_wanted: bool = false


## While something is being moved, its tick and cross may be behind the button, and Escape belongs to the move.
func make_way_for_move() -> void:
	if connection_inspector_stop_layer == null:
		return
	var shown: bool = _stop_wanted and not ui.views.find_all_brain_monitors_in_scene_tree().any(func(view: UI_BrainMonitor_3DScene) -> bool: return view.transforms.is_transform_manipulation_active())
	if shown != connection_inspector_stop_layer.visible:
		connection_inspector_stop_layer.visible = shown
		place_corner()


## The panels that are open in the corner. Other windows open beside them.
func corner_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for rect: Rect2 in [ui.voxel_capture.shown_rect(), ui.firing_recorder.shown_rect()]:
		if rect.has_area():
			rects.append(rect)
	return rects


## Escape uses the same action as the bottom-right Stop Inspector button while it is showing.
func stop_visible_inspector_on_escape(key: InputEventKey) -> bool:
	if key == null:
		return false
	var overlay_visible := connection_inspector_stop_layer != null and connection_inspector_stop_layer.visible
	if not UIManager.EscapeSelectionDismissLib.stops_visible_inspector(key.keycode, key.physical_keycode, key.pressed, key.echo, overlay_visible):
		return false
	_on_connection_inspector_stop_pressed()
	return true


func stop_live_inspector_on_escape(key: InputEventKey) -> bool:
	return stop_overlay_for_live_inspector and stop_visible_inspector_on_escape(key)


func _on_connection_inspector_stop_pressed() -> void:
	if stop_overlay_for_live_inspector:
		var win := ui.inspectors.voxel_inspector_window()
		if win != null:
			win.set_live_inspector_enabled(false)
			win.set_live_synapse_inspector_enabled(false)
		if stop_overlay_for_live_inspector:
			set_live_inspector_stop_overlay(false)
		return
	stop_connection_inspector()


## Shows the shared Stop Inspector button while live neuron or live synapse inspection is on.
func set_live_inspector_stop_overlay(enabled: bool) -> void:
	stop_overlay_for_live_inspector = enabled
	if _connection_inspector_stop_button != null:
		var win := ui.inspectors.voxel_inspector_window()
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
		if _connections_in_every_view and target.lines.is_connection_inspector_latched(): # the Connections button switched it on everywhere
			set_connection_inspector(false)
			return
		show_connection_inspector(target, not target.lines.is_connection_inspector_latched())


## Draws every connection in all views on screen, or stops doing so.
func set_connection_inspector(enable: bool) -> void:
	_connections_in_every_view = enable
	for view in ui.views.find_all_brain_monitors_in_scene_tree():
		if (view.is_visible_in_tree() or not enable) and view.lines.is_connection_inspector_latched() != enable:
			show_connection_inspector(view, enable)


var _connections_in_every_view: bool = false


## A tab that comes to the front draws the connections too, when the switch is on.
func on_view_shown(view: UI_BrainMonitor_3DScene) -> void:
	if _connections_in_every_view and view.is_visible_in_tree() and not view.lines.is_connection_inspector_latched():
		show_connection_inspector(view, true)


func show_connection_inspector(target: UI_BrainMonitor_3DScene, enable: bool) -> void:
	if enable:
		ui.inspectors.clear_live_voxel_inspector()
	_set_connection_inspector_enabled_for_brain_monitor(target, enable)
	refresh_connection_inspector_stop_overlay()


## Shows Stop Inspector while any scene still has the connection inspector latched.
func refresh_connection_inspector_stop_overlay() -> void:
	if stop_overlay_for_live_inspector:
		return
	set_connection_inspector_stop_overlay_visible(_any_connection_inspector_latched())


func _any_connection_inspector_latched() -> bool:
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor == null or not is_instance_valid(brain_monitor):
			continue
		if brain_monitor.lines.is_connection_inspector_latched() or brain_monitor.lines.has_connection_inspector_area_view():
			return true
	return false


## True while the live voxel inspector is hovering a voxel or its Stop button is showing.
func _live_voxel_inspector_is_open() -> bool:
	return ui.inspectors.live_voxel_hovering or stop_overlay_for_live_inspector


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
			ui.inspectors.clear_live_voxel_inspector()
			brain_monitor.lines.clear_connection_inspector_area_view()
			_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, true)
		"area":
			if not brain_monitor is UI_BrainMonitor_3DScene:
				return {"ok": false, "error": "this brain monitor cannot show an area view"}
			closed_voxel = _live_voxel_inspector_is_open()
			ui.inspectors.clear_live_voxel_inspector()
			if not brain_monitor.lines.set_connection_inspector_area_view(StringName(area_id)):
				return {"ok": false, "error": "this brain monitor does not draw area '%s'" % area_id}
		"off":
			brain_monitor.lines.clear_connection_inspector_area_view()
			_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, false)
		_:
			return {"ok": false, "error": "unknown mode '%s': use off, all or area" % mode}
	refresh_connection_inspector_stop_overlay()
	var renderer: Node3D = brain_monitor.lines.mapping_curve_renderer()
	return {
		"ok": true,
		"state": brain_monitor.lines.connection_inspector_state(),
		"suppressed": renderer != null and bool(renderer.suppressed),
		"closed_voxel_inspector": closed_voxel,
	}


## The visible, active Brain Monitor the pointer is on.
## The control under the pointer wins, so a scene behind the split or another view does not.
## The main scene clears its hover flag while the pointer is still on it, so that view uses its rect.
func _brain_monitor_for_connection_inspector_shortcut() -> UI_BrainMonitor_3DScene:
	var ordered: Array[UI_BrainMonitor_3DScene] = []
	var candidates: Array = []
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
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
	if brain_monitor.scene_pointer.is_pointer_over_view() and _pointer_inside_control(brain_monitor):
		return true
	# mouse_exited runs on the main scene while the 3D view is still under the pointer.
	if brain_monitor != ui.temp_root_bm or not _pointer_inside_control(brain_monitor):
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
		if current == ui._top_bar or current is BaseDraggableWindow:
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
	if brain_monitor != ui.temp_root_bm or not ui.views.is_split_view_open():
		return false
	return _pointer_inside_control(ui.get_node_or_null("CB_Holder") as Control)


## Hard-stops Connection inspector regardless of which toolbar instance enabled it.
## This is used by the floating stop button to reliably clear inspector arcs in the active monitor tab.
func stop_connection_inspector() -> void:
	_connections_in_every_view = false
	ui.inspectors.clear_live_voxel_inspector()
	ui.inspectors.brain_monitor_activity_mode = NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE.GLOBAL_NEURAL_CONNECTIONS
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor != null and is_instance_valid(brain_monitor):
			brain_monitor.lines.clear_connection_inspector_area_view()
	_set_connection_inspector_enabled_for_all_brain_monitors(false)
	set_connection_inspector_stop_overlay_visible(false)


## Applies global connection hover state to every known brain monitor instance.
func _set_connection_inspector_enabled_for_all_brain_monitors(enabled: bool) -> void:
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor == null or not is_instance_valid(brain_monitor):
			continue
		_set_connection_inspector_enabled_for_brain_monitor(brain_monitor, enabled)


## Forces one monitor to draw every mapping, or return that scene to pointer hover.
func _set_connection_inspector_enabled_for_brain_monitor(brain_monitor: UI_BrainMonitor_3DScene, enabled: bool) -> void:
	if brain_monitor == null or not is_instance_valid(brain_monitor):
		return
	brain_monitor.lines.set_connection_inspector_latched(enabled)
