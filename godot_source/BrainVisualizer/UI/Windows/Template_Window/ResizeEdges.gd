extends Control
class_name ResizeEdges
## The right edge, the bottom edge and the lower right corner of a window, for changing its size with the mouse.
## Lies over the window's panel, since a container would line the three up as extra rows.

const EDGE: float = 14.0

## [param edge] is "right", "bottom" or "corner". [param start] is the size before the drag, [param delta] how far the pointer went.
signal dragged(start: Vector2, delta: Vector2, edge: String)

var _window: Control
var _held: String = ""
var _start_mouse: Vector2 = Vector2.ZERO
var _start_size: Vector2 = Vector2.ZERO


static func add_to(window: Control, panel: Control) -> ResizeEdges:
	var edges := ResizeEdges.new()
	edges.name = "ResizeOverlay"
	edges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edges._window = window
	panel.add_child(edges)
	edges._add_handle("ResizeHandleRight", "right", Control.CURSOR_HSIZE, Control.PRESET_RIGHT_WIDE, Vector2(-EDGE, 0), Vector2(0, -EDGE))
	edges._add_handle("ResizeHandleBottom", "bottom", Control.CURSOR_VSIZE, Control.PRESET_BOTTOM_WIDE, Vector2(0, -EDGE), Vector2(-EDGE, 0))
	var corner := edges._add_handle("ResizeHandleCorner", "corner", Control.CURSOR_FDIAGSIZE, Control.PRESET_BOTTOM_RIGHT, Vector2(-EDGE, -EDGE), Vector2.ZERO)
	corner.draw.connect(_draw_grip.bind(corner))
	return edges


## The size after a drag, between [param least] and [param most]. A [param most] of zero is no limit.
static func size_after(start: Vector2, delta: Vector2, edge: String, least: Vector2, most: Vector2) -> Vector2:
	var new_size := start
	if edge != "bottom":
		new_size.x += delta.x
	if edge != "right":
		new_size.y += delta.y
	for axis: int in 2:
		var limit: float = most[axis] if most[axis] > 0.0 else INF
		new_size[axis] = clampf(new_size[axis], minf(least[axis], limit), limit)
	return new_size


func _add_handle(handle_name: String, edge: String, cursor: Control.CursorShape, preset: Control.LayoutPreset, offset_min: Vector2, offset_max: Vector2) -> Control:
	var handle := Control.new()
	handle.name = handle_name
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	handle.mouse_default_cursor_shape = cursor
	add_child(handle)
	handle.set_anchors_preset(preset)
	handle.offset_left = offset_min.x
	handle.offset_top = offset_min.y
	handle.offset_right = offset_max.x
	handle.offset_bottom = offset_max.y
	handle.gui_input.connect(_on_handle_input.bind(edge))
	return handle


## The handle that was pressed gets every mouse movement until the button is let go.
func _on_handle_input(event: InputEvent, edge: String) -> void:
	if event is InputEventMouseMotion and _held == edge:
		dragged.emit(_start_size, get_global_mouse_position() - _start_mouse, edge)
		accept_event()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_held = edge if event.is_pressed() else ""
		_start_mouse = get_global_mouse_position()
		_start_size = _window.size
		accept_event()


static func _draw_grip(corner: Control) -> void:
	for inset: float in [0.0, 4.0]:
		corner.draw_line(Vector2(3.0 + inset, EDGE - 3.0), Vector2(EDGE - 3.0, 3.0 + inset), UIColors.GRIP, 1.5)
