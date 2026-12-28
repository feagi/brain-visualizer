extends RefCounted
class_name GraphEditNav
## Shared mouse/trackpad navigation for the two 2D circuit views (Circuit Builder, Circuit Schematic).
## A view creates one instance and calls [method handle_input] first thing in its [code]_gui_input[/code];
## on true the view calls accept_event() and returns (Control._call_gui_input skips the native
## GraphEdit.gui_input once input is handled, godot 4.7-stable scene/gui/control.cpp).
##
##   Left-drag on empty space      pans, 1:1 with the cursor (grab point stays under the cursor)
##   Shift+left-drag, empty space  selection box (the engine box, forced to its replace-selection mode),
##                                 or nothing when [member shift_box_enabled] is false (read-only view)
##   Click without drag            clears the selection (as the engine did)
##   Wheel, two-finger drag        zoom around the cursor only; horizontal part ignored, nothing pans
##   Pinch, middle-drag, Ctrl+box  left to the engine (zoom, pan, additive box)

signal empty_space_clicked

## Pixels the pointer must travel before a left press becomes a pan (a smaller move is still a click).
const DRAG_THRESHOLD_PX: float = 4.0
## Zoom factor per unit of two-finger vertical delta; the engine uses the same 1.02 for its own
## Ctrl+pan-gesture zoom (godot 4.7-stable view_panner.cpp, pan_zoom_factor).
const PAN_GESTURE_ZOOM_BASE: float = 1.02
## Slack around a node that still counts as the node, so the connection ports on its edge keep working.
const NODE_HIT_MARGIN_PX: float = 14.0

## True: a left press anywhere pans. False: only on space that is not on a node (ports included).
var pan_from_anywhere: bool = false
## True: Shift+left-drag on empty space draws the engine selection box. False: it does nothing.
var shift_box_enabled: bool = true

var _pressing: bool = false
var _panning: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _press_scroll: Vector2 = Vector2.ZERO
var _prev_cursor: int = Control.CURSOR_ARROW


## True once the user moved or zoomed the view. Until then it is fitted again whenever its space changes.
var was_used: bool = false


func is_panning() -> bool:
	return _panning


## Returns true when the event was consumed (the caller must accept_event()).
func handle_input(graph_edit: GraphEdit, event: InputEvent) -> bool:
	if event is InputEventMouseButton or event is InputEventPanGesture or event is InputEventMagnifyGesture:
		was_used = true
	if event is InputEventMouseButton:
		return _on_button(graph_edit, event as InputEventMouseButton)
	if event is InputEventMouseMotion:
		return _on_motion(graph_edit, event as InputEventMouseMotion)
	if event is InputEventPanGesture:
		var gesture: InputEventPanGesture = event as InputEventPanGesture
		# Fingers up (delta.y < 0) zooms in, like wheel up. Horizontal part is dropped.
		if gesture.delta.y != 0.0:
			zoom_at(graph_edit, pow(PAN_GESTURE_ZOOM_BASE, -gesture.delta.y * UI_BrainMonitor_PancakeCamera.scroll_speed()), gesture.position)
		return true
	if event is InputEventMagnifyGesture:
		zoom_at(graph_edit, (event as InputEventMagnifyGesture).factor, (event as InputEventMagnifyGesture).position)
		return true
	return false


## Zoom by [param factor] keeping the graph point under [param pos] (GraphEdit-local px) fixed.
static func zoom_at(graph_edit: GraphEdit, factor: float, pos: Vector2) -> void:
	var old_zoom: float = maxf(graph_edit.zoom, 0.0001)
	var new_zoom: float = clampf(old_zoom * factor, graph_edit.zoom_min, graph_edit.zoom_max)
	if is_equal_approx(new_zoom, old_zoom):
		return
	var anchor: Vector2 = (graph_edit.scroll_offset + pos) / old_zoom
	graph_edit.zoom = new_zoom
	graph_edit.scroll_offset = anchor * new_zoom - pos


func _on_button(graph_edit: GraphEdit, mb: InputEventMouseButton) -> bool:
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var step: float = maxf(graph_edit.zoom_step, 1.0001)
				zoom_at(graph_edit, pow(step if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / step, UI_BrainMonitor_PancakeCamera.notches(mb)), mb.position)
			return true
		MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			return true
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				return _on_left_press(graph_edit, mb)
			return _on_left_release(graph_edit)
	return false


func _on_left_press(graph_edit: GraphEdit, mb: InputEventMouseButton) -> bool:
	_reset(graph_edit)
	if mb.ctrl_pressed or mb.meta_pressed or mb.alt_pressed:
		return false # Ctrl/Cmd+drag: the engine's additive box, unchanged
	if not pan_from_anywhere and not _is_empty_space(graph_edit, mb.position):
		return false # node drag, port drag, node click: unchanged
	if mb.shift_pressed:
		if not shift_box_enabled:
			return true
		# The engine treats Shift as "subtract" and no modifier as "replace selection, then box".
		# Hide the Shift from it so the box replaces the selection (same as the 3D view).
		mb.shift_pressed = false
		return false
	_pressing = true
	_press_pos = mb.position
	_press_scroll = graph_edit.scroll_offset
	return true


func _on_left_release(graph_edit: GraphEdit) -> bool:
	if not _pressing:
		return false
	var was_panning: bool = _panning
	_reset(graph_edit)
	if not was_panning:
		for child in graph_edit.get_children():
			if child is GraphElement and (child as GraphElement).selected:
				(child as GraphElement).selected = false
		empty_space_clicked.emit()
	return true


func _on_motion(graph_edit: GraphEdit, mm: InputEventMouseMotion) -> bool:
	if not _pressing:
		return false
	if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_reset(graph_edit)
		return false
	if not _panning:
		if mm.position.distance_to(_press_pos) < DRAG_THRESHOLD_PX:
			return true
		_panning = true
		_prev_cursor = graph_edit.mouse_default_cursor_shape
		graph_edit.mouse_default_cursor_shape = Control.CURSOR_DRAG
	graph_edit.scroll_offset = _press_scroll - (mm.position - _press_pos)
	return true


func _reset(graph_edit: GraphEdit) -> void:
	if _panning:
		graph_edit.mouse_default_cursor_shape = _prev_cursor as Control.CursorShape
	_pressing = false
	_panning = false


static func _is_empty_space(graph_edit: GraphEdit, pos: Vector2) -> bool:
	for child in graph_edit.get_children():
		if not (child is GraphElement) or not (child as GraphElement).visible:
			continue
		if (child as GraphElement).mouse_filter == Control.MOUSE_FILTER_IGNORE: # a layer of lines
			continue
		if (child as GraphElement).get_rect().grow(NODE_HIT_MARGIN_PX).has_point(pos):
			return false
	return true
