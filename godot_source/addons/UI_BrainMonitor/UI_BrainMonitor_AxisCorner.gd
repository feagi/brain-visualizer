extends Control
class_name UI_BrainMonitor_AxisCorner
## A voxel in the bottom right corner of a 3D view, turned as the view is. Its edges run on along X, Y and Z of FEAGI.
## A click on a face looks straight at that side, a click on a letter along that axis. Dragging it turns the scene.

const CameraStandardView = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const SIDE: float = 96.0
const COLORS: Array[Color] = [Color(0.88, 0.62, 0.60), Color(0.66, 0.82, 0.62), Color(0.62, 0.72, 0.88)] ## Pale: the move handles in the scene have the strong ones
const REACH: float = 3.3 ## From the corner to the letter. The voxel is 2 wide
const LIGHT: Vector3 = Vector3(-0.25, 0.8, 0.55)
const DIRECTIONS: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.FORWARD] # Z of FEAGI points away from the viewer
const VIEWS: Array[int] = [CameraStandardView.VIEW.RIGHT, CameraStandardView.VIEW.TOP, CameraStandardView.VIEW.FRONT]
const LETTERS: int = 3 ## 0 to 2 are the letters. From here on the faces: both sides of X, of Y and of Z, the negative one first
const FACE_VIEWS: Array[int] = [CameraStandardView.VIEW.LEFT, CameraStandardView.VIEW.RIGHT, CameraStandardView.VIEW.BOTTOM,
	CameraStandardView.VIEW.TOP, CameraStandardView.VIEW.FRONT, CameraStandardView.VIEW.BACK]
const FACE_TIPS: Array[String] = ["Look from the left (L)", "Look from the right (R)", "Look from the bottom (B)",
	"Look from the top (T)", "Look from the front (F)", "Look from the back"]
const DRAG_FROM: float = 4.0 ## Pixels. Less than this is a click

var _view: UI_BrainMonitor_3DScene
var _turn: Basis = Basis.IDENTITY
var _hovered: int = -1
var _pressed_at: Vector2 = Vector2.INF
var _pressed_on: int = -1
var _turning: bool = false
var _scale: float = 1.0


func _init(view: UI_BrainMonitor_3DScene) -> void:
	_view = view
	name = "AxisCorner"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_filter = Control.MOUSE_FILTER_PASS # the wheel and the other buttons are for the view
	mouse_exited.connect(func() -> void: _hover(-1))


func _process(_delta: float) -> void:
	var ui_scale: float = BV.UI.theming.loaded_theme_scale.x if BV.UI != null else 1.0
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
			var number: int = LETTERS + axis * 2 + int(side > 0.0)
			var face := _face(number)
			if absf((face[1] - face[0]).cross(face[3] - face[0])) > 1.0: # seen edge on, there is nothing to fill
				draw_colored_polygon(face, Color.from_hsv(0.0, 0.0, 0.42 + 0.26 * maxf((_turn * out).dot(LIGHT), 0.0) + (0.14 if number == _hovered else 0.0)))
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


## Which way a face looks.
func _out(number: int) -> Vector3:
	@warning_ignore("integer_division")
	return DIRECTIONS[(number - LETTERS) / 2] * (1.0 if (number - LETTERS) % 2 == 1 else -1.0)


func _face(number: int) -> PackedVector2Array:
	var out := _out(number)
	@warning_ignore("integer_division")
	var axis: int = (number - LETTERS) / 2
	var u: Vector3 = DIRECTIONS[(axis + 1) % 3]
	var v: Vector3 = DIRECTIONS[(axis + 2) % 3]
	return PackedVector2Array([_on_screen(out - u - v), _on_screen(out + u - v), _on_screen(out + u + v), _on_screen(out - u + v)])


## Where to click on a face.
func face_center(number: int) -> Vector2:
	return _on_screen(_out(number))


## The letter or the face at this point, or -1.
func _part_at(at: Vector2) -> int:
	var letter := _axis_at(at)
	if letter >= 0:
		return letter
	for number in range(LETTERS, LETTERS + FACE_VIEWS.size()):
		if (_turn * _out(number)).z > 0.001 and Geometry2D.is_point_in_polygon(at, _face(number)):
			return number
	return -1


func _has_point(point: Vector2) -> bool:
	return _turning or (_part_at(point) >= 0 and not _covers_a_move_button(point)) # the view behind keeps the rest


## The check mark and the cross of a move can end up behind this voxel.
func _covers_a_move_button(point: Vector2) -> bool:
	if not _view.transforms.is_transform_manipulation_active():
		return false
	var camera: Camera3D = _view.get_node("SubViewport/Center/PancakeCam")
	var on_screen: Vector2 = get_global_transform() * point
	var query := PhysicsRayQueryParameters3D.create(camera.project_ray_origin(on_screen), camera.project_position(on_screen, camera.far))
	return _view.transforms._raycast_close_handle(query) != null


func _hover(axis: int) -> void:
	if axis != _hovered:
		_hovered = axis
		tooltip_text = "" if axis < 0 else FACE_TIPS[axis - LETTERS] if axis >= LETTERS else ["Look from the right (R)", "Look from the top (T)", "Look from the front (F)"][axis]
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		accept_event()
		if _pressed_on < 0:
			_hover(_part_at(event.position))
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_let_go() # let go outside the window
		else:
			_drag_to(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_pressed_on = _part_at(event.position)
			_pressed_at = event.position
			return
		var clicked: int = -1 if _turning else _pressed_on
		_let_go()
		if clicked >= LETTERS:
			_view.framing.apply_standard_view(FACE_VIEWS[clicked - LETTERS], true)
		elif clicked >= 0:
			_view.framing.apply_standard_view(VIEWS[clicked])


## The voxel turns under the pointer as if held, and the scene with it.
func _drag_to(at: Vector2) -> void:
	var camera: UI_BrainMonitor_PancakeCamera = _view.get_node("SubViewport/Center/PancakeCam")
	if not _turning:
		if at.distance_to(_pressed_at) < DRAG_FROM * _scale:
			return
		_turning = true
		_hover(-1)
		camera.begin_turn()
	camera.turn_by((at - _pressed_at) / (size.x * 0.5)) # a little slower than the pointer, or a small drag throws a large scene around
	_pressed_at = at


func _let_go() -> void:
	_turning = false
	_pressed_on = -1
