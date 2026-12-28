extends Button
class_name CircuitPull
## A small grip on the edge of the properties while they show one circuit. Dragged out, it opens the 3D view of that circuit
## as wide as it was pulled. The panel keeps its width: the rest of its edge changes that.

const WIDTH: float = 14.0
const HEIGHT: float = 56.0
const LEAST_PULL: float = 24.0 ## A shorter drag opens nothing
const PREVIEW_COLOR: Color = Color(1.0, 1.0, 1.0, 0.07)

var _circuit: BrainRegion = null
var _held: bool = false
var _pulled: float = 0.0
var _preview: Panel = null


func _init() -> void:
	name = "CircuitPull"
	focus_mode = Control.FOCUS_NONE # Space fires neurons
	z_index = 1
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	visible = false


func _ready() -> void:
	_preview = Panel.new()
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.visible = false
	var look := StyleBoxFlat.new()
	look.bg_color = PREVIEW_COLOR
	look.border_color = UIColors.BORDER_STRONG
	look.set_border_width_all(1)
	_preview.add_theme_stylebox_override("panel", look)
	add_sibling.call_deferred(_preview)
	BV.UI.selection_system.highlighted_objects_changed.connect(func(_objects: Array[GenomeObject]) -> void: BV.UI.workspace.refresh())


## Puts the grip on the edge at [param edge], if there is a circuit to pull out.
func place(edge: float, area: Rect2, panel_shown: bool) -> void:
	_circuit = _circuit_to_pull() if panel_shown else null
	visible = _circuit != null
	if not visible:
		_let_go()
		return
	var zoom: float = BV.UI.theming.loaded_theme_scale.x
	size = (Vector2(WIDTH, HEIGHT) * zoom).round()
	position = Vector2(edge - size.x, area.get_center().y - size.y * 0.5).round()
	tooltip_text = "Drag out to open %s in 3D" % _circuit.friendly_name
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var tab := StyleBoxFlat.new()
		tab.bg_color = UIColors.BUTTON if state == "normal" else UIColors.BUTTON_HOVER
		tab.border_color = UIColors.BORDER_STRONG
		tab.set_border_width_all(1)
		tab.border_width_right = 0
		tab.corner_radius_top_left = roundi(5.0 * zoom)
		tab.corner_radius_bottom_left = roundi(5.0 * zoom)
		add_theme_stylebox_override(state, tab)
	queue_redraw()


func _circuit_to_pull() -> BrainRegion:
	var selected: Array[GenomeObject] = BV.UI.selection_system.get_highlighted()
	if selected.size() != 1 or not selected[0] is BrainRegion:
		return null
	var circuit := selected[0] as BrainRegion
	return null if circuit.is_root_region() or circuit.is_display_only or GenomeClassifier.region_hides_interior(circuit) else circuit


func _draw() -> void:
	for step in [-1, 0, 1]:
		draw_circle(size * 0.5 + Vector2(0.0, step * size.y * 0.16), size.x * 0.11, UIColors.TEXT, true, -1.0, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if event.is_pressed():
			_held = true
			_pulled = 0.0
		elif _held:
			var pulled := _pulled
			var circuit := _circuit
			_let_go()
			if pulled >= LEAST_PULL * BV.UI.theming.loaded_theme_scale.x and circuit != null:
				BV.UI.views.open_circuit_in_3d(circuit, pulled)
	elif event is InputEventMouseMotion and _held:
		var area: Rect2 = BV.UI.workspace.area
		_pulled = clampf(area.end.x - get_global_mouse_position().x, 0.0, area.size.x)
		_preview.visible = _pulled >= LEAST_PULL * BV.UI.theming.loaded_theme_scale.x
		var place := Rect2(area.end.x - _pulled, area.position.y, _pulled, area.size.y)
		if (BV.UI.get_node("CB_Holder") as TempSplit).is_stacked(): # it opens below then
			place = Rect2(area.position.x, area.get_center().y, area.size.x, area.size.y * 0.5)
		_preview.position = place.position
		_preview.size = place.size


func _input(event: InputEvent) -> void:
	if _held and event is InputEventKey and event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE:
		_let_go()
		get_viewport().set_input_as_handled()


func _let_go() -> void:
	_held = false
	if _preview != null:
		_preview.visible = false
