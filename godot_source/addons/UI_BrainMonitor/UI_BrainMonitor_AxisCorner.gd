extends Control
class_name UI_BrainMonitor_AxisCorner
## A voxel in the bottom right corner of a 3D view, turned as the view is. Its edges run on along X, Y and Z of FEAGI.
## A click on a letter looks along that axis.

const CameraStandardView = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const SIDE: float = 96.0
const COLORS: Array[Color] = [Color(0.88, 0.62, 0.60), Color(0.66, 0.82, 0.62), Color(0.62, 0.72, 0.88)] ## Pale: the move handles in the scene have the strong ones
const REACH: float = 3.3 ## From the corner to the letter. The voxel is 2 wide
const LIGHT: Vector3 = Vector3(-0.25, 0.8, 0.55)
const DIRECTIONS: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.FORWARD] # Z of FEAGI points away from the viewer
const VIEWS: Array[int] = [CameraStandardView.VIEW.RIGHT, CameraStandardView.VIEW.TOP, CameraStandardView.VIEW.FRONT]

var _view: UI_BrainMonitor_3DScene
var _turn: Basis = Basis.IDENTITY
var _hovered: int = -1
var _scale: float = 1.0


func _init(view: UI_BrainMonitor_3DScene) -> void:
	_view = view
	name = "AxisCorner"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_exited.connect(func() -> void: _hover(-1))


func _process(_delta: float) -> void:
	var ui_scale: float = BV.UI.loaded_theme_scale.x if BV.UI != null else 1.0
	var room: Vector2 = (get_parent() as Control).size
	var place := Rect2(room - Vector2.ONE * (SIDE + 8.0) * ui_scale, Vector2.ONE * SIDE * ui_scale)
	if get_rect() != place:
		position = place.position
		size = place.size
		_scale = ui_scale
		queue_redraw()
	var camera: Camera3D = _view.get_node("SubViewport/Center/PancakeCam")
	var turn: Basis = camera.global_transform.basis.orthonormalized().inverse()
	if not turn.is_equal_approx(_turn):
		_turn = turn
		queue_redraw()


## Where the letter of an axis is drawn.
func tip(axis: int) -> Vector2:
	return _on_screen(_corner() + DIRECTIONS[axis] * REACH)


## The voxel at the origin of FEAGI: X, Y and Z grow from this corner of the drawn one.
func _corner() -> Vector3:
	return -(DIRECTIONS[0] + DIRECTIONS[1] + DIRECTIONS[2])


func _on_screen(at: Vector3) -> Vector2:
	var turned: Vector3 = _turn * at
	return size * 0.5 + Vector2(turned.x, -turned.y) * size.x * 0.145


func _draw() -> void:
	for axis in 3:
		if (_turn * DIRECTIONS[axis]).z <= 0.0:
			_draw_axis(axis)
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var out: Vector3 = DIRECTIONS[axis] * side
			if (_turn * out).z <= 0.001:
				continue
			var u: Vector3 = DIRECTIONS[(axis + 1) % 3]
			var v: Vector3 = DIRECTIONS[(axis + 2) % 3]
			var face := PackedVector2Array([_on_screen(out - u - v), _on_screen(out + u - v), _on_screen(out + u + v), _on_screen(out - u + v)])
			if absf((face[1] - face[0]).cross(face[3] - face[0])) > 1.0: # seen edge on, there is nothing to fill
				draw_colored_polygon(face, Color.from_hsv(0.0, 0.0, 0.42 + 0.26 * maxf((_turn * out).dot(LIGHT), 0.0)))
			face.append(face[0])
			draw_polyline(face, UIColors.BORDER_STRONG, 1.0, true)
	for axis in 3:
		if (_turn * DIRECTIONS[axis]).z > 0.0:
			_draw_axis(axis)
	var font := get_theme_default_font()
	for axis in 3:
		var points: int = roundi((17 if axis == _hovered else 14) * _scale)
		var text: String = ["X", "Y", "Z"][axis]
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
		var at := tip(axis) + Vector2(-text_size.x * 0.5, font.get_ascent(points) - text_size.y * 0.5)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, roundi(4 * _scale), UIColors.CANVAS)
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, UIColors.TEXT_STRONG if axis == _hovered else COLORS[axis])


## The edge of the voxel, running on to just before the letter.
func _draw_axis(axis: int) -> void:
	var from := _on_screen(_corner())
	var to := tip(axis)
	var room := 9.0 * _scale
	if from.distance_to(to) > room:
		draw_line(from, to.move_toward(from, room), UIColors.TEXT_STRONG if axis == _hovered else COLORS[axis], 1.5 * _scale, true)


func _axis_at(at: Vector2) -> int:
	var found: int = -1
	for axis in 3:
		if at.distance_to(tip(axis)) <= 12.0 * _scale and (found < 0 or (_turn * DIRECTIONS[axis]).z > (_turn * DIRECTIONS[found]).z):
			found = axis
	return found


func _has_point(point: Vector2) -> bool:
	return _axis_at(point) >= 0 # the view behind keeps the rest


func _hover(axis: int) -> void:
	if axis != _hovered:
		_hovered = axis
		tooltip_text = "" if axis < 0 else ["Look from the right (R)", "Look from the top (T)", "Look from the front (F)"][axis]
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_hover(_axis_at(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed and _axis_at(event.position) >= 0:
			_view.apply_standard_view(VIEWS[_axis_at(event.position)])
