extends PanelContainer
class_name TitleBar

signal drag_started(current_window_position: Vector2, current_mouse_position: Vector2)
signal drag_finished(current_window_position: Vector2, current_mouse_position: Vector2)
signal clicked()
signal released()
signal close_pressed()

@export var mouse_normal_click_button: MouseButton = MOUSE_BUTTON_LEFT

## if disabled, hide the close button entirely:
@export var show_close_button: bool = true

## How far out in any direction the title bar can go before it snaps back
@export var screen_edge_buffer: int = 16

## Per-edge controls for the snap-back behavior. When an edge is enforced (default),
## the parent window snaps back to its spawn location if the title bar is dragged past
## that edge of the screen on mouse release. Disable individual edges for windows that
## are intentionally wider than the viewport (e.g. dense table editors that need to
## scroll horizontally without being yanked back). Top-edge enforcement is recommended
## to keep the title bar reachable for re-grabbing.
@export var enforce_top_bound: bool = true
@export var enforce_bottom_bound: bool = true
@export var enforce_left_bound: bool = true
@export var enforce_right_bound: bool = true

## if disabled, will disable (fade) the close button to prevent it from being clicked
@export var enable_close_button: bool = true:
	get: return $HBoxContainer/Close_Button.visible
	set(v):
		$HBoxContainer/Close_Button.visible = v

@export var title: String:
	get: return $HBoxContainer/Title_Text.text
	set(v): 
		$HBoxContainer/Title_Text.text = v

var button_ref: TextureButton:
	get: return $HBoxContainer/Close_Button

var _is_dragging: bool = false
var _prev_window_minus_mouse_position: Vector2
var _window_parent: BaseDraggableWindow
var _viewport: Viewport
var _title: Label
var _tex_button: TextureButton
var _left_gap: Control
## When false, the left spacer that mirrors the close button is removed so the
## window can be only as wide as its content. Other windows keep the spacer.
var _balance_close_button: bool = true

func _ready() -> void:
	_viewport = get_viewport()
	_title = $HBoxContainer/Title_Text
	_tex_button = $HBoxContainer/Close_Button
	_left_gap = $HBoxContainer/gap
	_on_theme_change()
	BV.UI.theme_changed.connect(_on_theme_change)
	

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		# user touched screen
		pass
	if event is InputEventScreenDrag:
		# user dragged on touchscreen
		pass
	if event is InputEventMouseButton:
		_process_mouse_click_event(event as InputEventMouseButton)
	if event is InputEventMouseMotion:
		if !_is_dragging:
			return # If we arent dragging (as decided by _process_mouse_click_event), then dont process this is a drag
		_process_mouse_drag_event(event as InputEventMouseMotion)



## The parent window object calls this to finish setting up this child. Technically not best practice
func setup_from_window(window: BaseDraggableWindow) -> void:
	_window_parent = window

## Returns true when the title bar respects every enforced edge of the screen rect.
## Edges that are disabled via the enforce_*_bound exports are ignored, allowing the
## parent window to extend past those edges without triggering snap-back.
func is_titlebar_within_view_bounds() -> bool:
	var self_rect: Rect2 = get_global_rect().grow(-screen_edge_buffer).abs() # Calculate bounds
	var screen_rect: Rect2 = Rect2(Vector2(0,0), BV.UI.screen_size) # Get Screen Rect
	if enforce_top_bound and self_rect.position.y < screen_rect.position.y:
		return false
	if enforce_left_bound and self_rect.position.x < screen_rect.position.x:
		return false
	if enforce_right_bound and self_rect.end.x > screen_rect.end.x:
		return false
	if enforce_bottom_bound and self_rect.end.y > screen_rect.end.y:
		return false
	return true

func get_minimum_width() -> int:
	var close_width: int = int(_tex_button.custom_minimum_size.x)
	var minimum_width: int = close_width
	if _balance_close_button:
		minimum_width += close_width
	minimum_width += int(_title.get_theme_font(&"font").get_string_size(_title.text, HORIZONTAL_ALIGNMENT_CENTER, -1, _title.get_theme_font_size(&"font_size")).x)
	return minimum_width


## Collapse the centering spacer so this window can match a narrower content row.
## Other title bars stay balanced.
func set_close_button_balanced(balanced: bool) -> void:
	_balance_close_button = balanced
	_apply_title_width()


func _on_theme_change(_new_theme: Theme = null) -> void:
	_apply_title_width()


func _apply_title_width() -> void:
	if _tex_button == null or _left_gap == null or _title == null:
		return
	var min_size: Vector2i = BV.UI.get_minimum_size_from_loaded_theme("TextureButton_WindowClose")
	_tex_button.custom_minimum_size = min_size
	if _balance_close_button:
		_left_gap.visible = true
		_left_gap.custom_minimum_size = min_size
		_title.clip_text = false
		return
	_left_gap.visible = false
	_left_gap.custom_minimum_size = Vector2i.ZERO
	_title.clip_text = true


## Processes Mouse clicks on the title bar
func _process_mouse_click_event(mouse_event: InputEventMouseButton) -> void:
		if mouse_event.button_index != mouse_normal_click_button:
			return
		if mouse_event.pressed:
			_is_dragging = true
			clicked.emit()
			drag_started.emit(_window_parent.position, _viewport.get_mouse_position())
			_prev_window_minus_mouse_position = _window_parent.position - mouse_event.global_position
		else:
			_is_dragging = false
			released.emit()
			_pull_inside()
			drag_finished.emit(_window_parent.position, _viewport.get_mouse_position())
			

## Processes Mouse Dragging (mouse movement while _is_dragging is true)
func _process_mouse_drag_event(mouse_event: InputEventMouseMotion) -> void:
	var to: Vector2 = _prev_window_minus_mouse_position + mouse_event.global_position
	_window_parent.moved_by_user = true
	_window_parent.position = Vector2(to.x, maxf(to.y, BV.WM.window_room().position.y))

func _close_window_from_close_button() -> void:
	close_pressed.emit()
	_window_parent.close_window()

func set_in_bounds_with_window_size_change() -> void:
	_pull_inside()


## A window let go past an edge moves back just far enough to have its title bar in view.
func _pull_inside() -> void:
	if is_titlebar_within_view_bounds():
		return
	var bar := get_global_rect().grow(-screen_edge_buffer).abs()
	var shift := Vector2.ZERO
	if enforce_right_bound:
		shift.x = minf(shift.x, BV.UI.screen_size.x - bar.end.x)
	if enforce_bottom_bound:
		shift.y = minf(shift.y, BV.UI.screen_size.y - bar.end.y)
	if enforce_left_bound:
		shift.x = maxf(shift.x, -bar.position.x)
	if enforce_top_bound:
		shift.y = maxf(shift.y, -bar.position.y)
	_window_parent.position += shift
