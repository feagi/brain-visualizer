extends Node
class_name Workspace
## Places the panels around the 3D view: the menu bar on top, the explorer left, the properties right, the status bar below.
## [member area] is what is left for the views. Everything that floats over a view stays inside it.

signal area_changed(area: Rect2)

enum SIDE { LEFT, RIGHT }
const SIDE_NONE: int = -1

const LEFT_WIDTH: float = 300.0
const RIGHT_WIDTH: float = 455.0
const MIN_WIDTH: float = 220.0
const MOST_WIDTH: float = 640.0 ## A panel does not get wider than this by itself
const GRIP_WIDTH: float = 7.0
const ARROW_SIDE: float = 26.0
## Dragged narrower than this share of the least width, a panel closes.
const CLOSE_SHARE: float = 0.5
## The views keep at least this share of the window. The panels give way, and hide when they would get too narrow.
const MIN_VIEW_SHARE: float = 0.42
const LEAST_PROPERTIES_SHARE: float = 0.85 ## A wide window gets no more of the right panel than this leaves

var area: Rect2:
	get: return _area
var _area: Rect2 = Rect2()
var _panels: Dictionary = {} # SIDE -> Control
var _grips: Dictionary = {} # SIDE -> Control
var _arrows: Dictionary = {} # SIDE -> Button that brings a closed panel back
var _wanted: Dictionary = {SIDE.LEFT: true, SIDE.RIGHT: true}
var _widths: Dictionary = {} # unscaled
var _pull: CircuitPull = null
var _bottom: Control = null
var _dragged: int = -1
var _width_before: float = 0.0 ## of the dragged panel, so that it opens again as wide as it was
var _views: Array[Control] = [] # fill the area
var _needed_view: float = 0.0 ## How wide the open windows need the view to be
var _queued: bool = false


func setup(left: Control, right: Control, bottom: Control) -> void:
	_bottom = bottom
	add_child(bottom)
	for side: SIDE in [SIDE.LEFT, SIDE.RIGHT]:
		var panel: Control = left if side == SIDE.LEFT else right
		_panels[side] = panel
		_wanted[side] = UserLayout.read("workspace", "shown_%d" % side, true)
		_widths[side] = UserLayout.read("workspace", "width_%d" % side, LEFT_WIDTH if side == SIDE.LEFT else RIGHT_WIDTH)
		panel.clip_contents = true
		add_child(panel)
		var grip := Control.new()
		grip.name = "Grip%d" % side
		grip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		grip.gui_input.connect(_on_grip_input.bind(side))
		_grips[side] = grip
		add_child(grip)
	for side: SIDE in [SIDE.LEFT, SIDE.RIGHT]:
		var arrow := Button.new()
		arrow.name = "Fold%d" % side
		arrow.focus_mode = Control.FOCUS_NONE # Space fires neurons
		arrow.z_index = 1
		arrow.pressed.connect(toggle.bind(side))
		arrow.draw.connect(_draw_arrow.bind(side))
		_arrows[side] = arrow
		add_child(arrow)
	_pull = CircuitPull.new()
	add_child(_pull)
	bottom.minimum_size_changed.connect(refresh)
	BV.UI.theming.screen_size_changed.connect(func(_size: Vector2) -> void: refresh())
	BV.UI.theming.theme_changed.connect(func(_theme: Theme) -> void: _apply_theme())
	_apply_theme()


## [param view] fills the area from now on.
func add_view(view: Control) -> void:
	_views.append(view)
	_place_view(view)


func is_shown(side: SIDE) -> bool:
	return _panels.has(side) and (_panels[side] as Control).visible


func set_shown(side: SIDE, shown: bool) -> void:
	_needed_view = 0.0 # what the user asks for comes first
	_wanted[side] = shown
	UserLayout.write("workspace", "shown_%d" % side, shown)
	_place()
	if shown and not is_shown(side): # no room for both in a small window: the one asked for last wins
		_wanted[SIDE.RIGHT if side == SIDE.LEFT else SIDE.LEFT] = false
		_place()


## Windows stand over the view only. Where that is too narrow for [param width], the panels give way until 0 is asked for.
func need_view(width: float) -> void:
	if is_equal_approx(width, _needed_view):
		return
	_needed_view = width
	refresh()


func toggle(side: SIDE) -> void:
	set_shown(side, not is_shown(side))


## Back to the usual width, or to [param needed] when what the panel shows is wider. Not in the middle of a drag.
func reset_width(side: SIDE, needed: float = 0.0) -> void:
	var usual := clampf(needed, LEFT_WIDTH if side == SIDE.LEFT else RIGHT_WIDTH, MOST_WIDTH)
	if _dragged == side or is_equal_approx(_widths[side], usual):
		return
	_widths[side] = usual
	UserLayout.write("workspace", "width_%d" % side, usual)
	refresh()


## The properties show what is selected now.
func follow_selection() -> void:
	(_panels[SIDE.RIGHT] as PropertiesPanel).follow()
	(_panels[SIDE.LEFT] as Explorer).show_selection_again() # a connection window took clicks in it without selecting


## Nothing is selected, and [param text] in the properties says what a window waits for.
func ask_for_selection(text: String) -> void:
	(_panels[SIDE.RIGHT] as PropertiesPanel).ask(text)


func panel_rect(side: SIDE) -> Rect2:
	return (_panels[side] as Control).get_global_rect()


## Where the panel of [param side] is, or would be. For a window that stands in for it.
func dock_rect(side: SIDE) -> Rect2:
	if is_shown(side):
		return panel_rect(side)
	var width: float = minf(float(_widths[side]) * BV.UI.theming.loaded_theme_scale.x, _area.size.x)
	return Rect2(_area.position.x if side == SIDE.LEFT else _area.end.x - width, _area.position.y, width, _area.size.y)


func bottom_height() -> float:
	return _bottom.size.y if _bottom != null and _bottom.is_visible_in_tree() else 0.0


## Several causes in one frame give one layout.
func refresh() -> void:
	if _queued:
		return
	_queued = true
	(func() -> void: _queued = false; _place()).call_deferred()


## Widths of the two panels that leave the views enough room. 0 hides a panel. The left one gives way first.
static func fit_widths(window: float, left: float, right: float, least: float, needed_view: float = 0.0) -> Vector2:
	var room: float = window - clampf(needed_view, window * MIN_VIEW_SHARE, window)
	if left + right > room: # names can be cut, values cannot
		left = maxf(room - right, minf(left, least))
	if left + right > room: # the rest is up to the window, which is drawn smaller: values that nobody can read are of no use
		right = maxf(room - left, minf(right, maxf(least, right * LEAST_PROPERTIES_SHARE)))
	room = window * (1.0 - MIN_VIEW_SHARE)
	if left + right > room:
		right = maxf(room - left, minf(right, least))
	if left + right > room:
		right = 0.0
	if left + right > room:
		left = 0.0
	return Vector2(left, right)


func _apply_theme() -> void:
	for control: Control in _panels.values() + [_bottom]:
		control.theme = BV.UI.theming.loaded_theme
	refresh()


func _place() -> void:
	if _panels.is_empty():
		return
	var window: Vector2 = BV.UI.theming.screen_size
	var bar: Control = BV.UI.top_bar
	bar.size = Vector2(window.x, bar.get_combined_minimum_size().y)
	_bottom.call(&"fit", window.x)
	var top: float = ceilf(bar.position.y + bar.size.y) if bar.visible else 0.0
	var bottom: float = window.y - ceilf(_bottom.get_combined_minimum_size().y)
	var widths := fit_widths(window.x,
		float(_widths[SIDE.LEFT]) * BV.UI.theming.loaded_theme_scale.x if _wanted[SIDE.LEFT] else 0.0,
		float(_widths[SIDE.RIGHT]) * BV.UI.theming.loaded_theme_scale.x if _wanted[SIDE.RIGHT] else 0.0,
		MIN_WIDTH * BV.UI.theming.loaded_theme_scale.x, _needed_view)
	var left_width: float = roundf(widths.x)
	var right_width: float = roundf(widths.y)
	_put(_bottom, Rect2(0.0, bottom, window.x, window.y - bottom))
	_put(_panels[SIDE.LEFT], Rect2(0.0, top, left_width, bottom - top))
	_put(_panels[SIDE.RIGHT], Rect2(window.x - right_width, top, right_width, bottom - top))
	_put(_grips[SIDE.LEFT], Rect2(left_width - GRIP_WIDTH * 0.5, top, GRIP_WIDTH if left_width > 0.0 or _dragged == SIDE.LEFT else 0.0, bottom - top))
	_put(_grips[SIDE.RIGHT], Rect2(window.x - right_width - GRIP_WIDTH * 0.5, top, GRIP_WIDTH if right_width > 0.0 or _dragged == SIDE.RIGHT else 0.0, bottom - top))
	_area = Rect2(left_width, top, window.x - left_width - right_width, bottom - top)
	_place_arrow(SIDE.LEFT, left_width)
	_place_arrow(SIDE.RIGHT, window.x - right_width)
	_pull.place(window.x - right_width, _area, right_width > 0.0)
	for i in range(_views.size() - 1, -1, -1):
		if is_instance_valid(_views[i]):
			_place_view(_views[i])
		else:
			_views.remove_at(i)
	area_changed.emit(_area)


## A round button at the edge of the window while the panel is closed. An open panel has none: drag its edge shut.
func _place_arrow(side: SIDE, edge: float) -> void:
	var arrow: Button = _arrows[side]
	arrow.visible = not is_shown(side)
	var width: float = roundf(ARROW_SIDE * BV.UI.theming.loaded_theme_scale.x)
	var inward: float = 1.0 if side == SIDE.LEFT else -1.0
	var middle: float = edge + inward * (width * 0.5 + 4.0)
	arrow.size = Vector2.ONE * width
	arrow.position = Vector2(middle - width * 0.5, _area.get_center().y - width * 0.5).round()
	arrow.tooltip_text = "Show the %s (%s)" % ["explorer" if side == SIDE.LEFT else "properties", "O" if side == SIDE.LEFT else "N"]
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var disc := StyleBoxFlat.new()
		disc.bg_color = UIColors.BUTTON if state == "normal" else UIColors.BUTTON_HOVER
		disc.border_color = UIColors.BORDER_STRONG
		disc.set_border_width_all(1)
		disc.set_corner_radius_all(ceili(width * 0.5))
		disc.corner_detail = 16
		arrow.add_theme_stylebox_override(state, disc)
	arrow.queue_redraw()


func _draw_arrow(side: SIDE) -> void:
	var arrow: Button = _arrows[side]
	var way: float = 1.0 if side == SIDE.LEFT else -1.0
	var unit: float = arrow.size.x / 26.0
	var middle := arrow.size * 0.5
	arrow.draw_polyline(PackedVector2Array([middle + Vector2(-2.0 * way, -5.0) * unit, middle + Vector2(2.5 * way, 0.0) * unit, middle + Vector2(-2.0 * way, 5.0) * unit]), UIColors.TEXT, 2.0 * unit, true)


func refresh_main_view() -> void:
	if BV.UI.temp_root_bm in _views:
		_place_view(BV.UI.temp_root_bm)


func _put(control: Control, rect: Rect2) -> void:
	control.visible = rect.size.x > 0.0
	control.position = rect.position
	control.size = rect.size


func _place_view(view: Control) -> void:
	if _area.size.x <= 0.0:
		return
	var place := _area
	if view == BV.UI.temp_root_bm: # beside a split, not behind it: then "show everything" shows everything
		place = (BV.UI.get_node("CB_Holder") as TempSplit).free_part(_area)
	view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	view.position = place.position
	view.size = place.size


func _on_grip_input(event: InputEvent, side: SIDE) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_dragged = side if event.is_pressed() else -1
		if event.is_pressed():
			_width_before = _widths[side]
			_needed_view = 0.0
		if not event.is_pressed():
			UserLayout.write("workspace", "width_%d" % side, _widths[side])
			UserLayout.write("workspace", "shown_%d" % side, _wanted[side])
			_place() # the edge of a closed panel goes too
	elif event is InputEventMouseMotion and _dragged == side:
		var x: float = (_grips[side] as Control).get_global_transform().origin.x + (event as InputEventMouseMotion).position.x
		var width: float = x if side == SIDE.LEFT else BV.UI.theming.screen_size.x - x
		width /= BV.UI.theming.loaded_theme_scale.x
		_wanted[side] = width >= MIN_WIDTH * CLOSE_SHARE # still held, the edge can be dragged open again
		_widths[side] = maxf(width, MIN_WIDTH) if _wanted[side] else _width_before
		_place()


## O shows or hides the explorer, N the properties. Returns SIDE_NONE for any other key.
static func panel_for_key(event: InputEventKey) -> int:
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed or event.shift_pressed:
		return SIDE_NONE
	return {KEY_O: SIDE.LEFT, KEY_N: SIDE.RIGHT}.get(event.keycode, SIDE_NONE)
