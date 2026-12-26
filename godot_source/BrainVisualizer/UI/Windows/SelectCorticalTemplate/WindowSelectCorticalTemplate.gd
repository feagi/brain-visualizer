extends BaseDraggableWindow
class_name WindowSelectCorticalTemplate

const WINDOW_NAME: StringName = "select_cortical_template"
const GUIDE_FILE: String = "cortical_areas.md"
const GUIDE_HEADING_INPUT: String = "Input Processing Unit (IPU)"
const GUIDE_HEADING_OUTPUT: String = "Output Processing Unit (OPU)"
const _ICON_SIZE_PX: int = 24
const _LIST_HEIGHT_PX: int = 640

signal template_chosen(template: CorticalTemplate)

var _cancel_button: Button
var _rows: VBoxContainer
var _search: LineEdit
var _nothing_found: Label
var _is_ipu: bool = true
var _context_region: BrainRegion = null
## When set (before add_child), this window opens just below the + Inputs / + Outputs control.
var _placement_anchor: Control = null

## Called by WindowManager before add_child when spawning from the top bar add buttons.
func set_placement_anchor(anchor: Control) -> void:
	_placement_anchor = anchor

func _ready() -> void:
	super()
	_cancel_button = _window_internals.get_node("Buttons/Cancel")
	_rows = _window_internals.get_node("Scroll/Rows")
	_cancel_button.pressed.connect(_on_cancel)
	_search = LineEdit.new()
	_search.name = "Search"
	_search.placeholder_text = "Search"
	_search.clear_button_enabled = true
	_search.text_changed.connect(_show_found)
	_search.text_submitted.connect(func(typed: String) -> void:
		if typed.strip_edges() != "":
			_choose_first_found())
	_window_internals.add_child(_search)
	_window_internals.move_child(_search, 0)
	_nothing_found = Label.new()
	_nothing_found.text = "Nothing found"
	_nothing_found.visible = false
	_window_internals.add_child(_nothing_found)
	_window_internals.move_child(_nothing_found, 1)
	var help_button: Button = _window_internals.get_node("Buttons/Help")
	help_button.pressed.connect(_on_help_pressed)

func setup_for_type(cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE, context_region: BrainRegion = null) -> void:
	_setup_base_window(WINDOW_NAME)
	_context_region = context_region
	_is_ipu = cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
	# Update window title accordingly
	var tb = get_node("TitleBar")
	if tb != null:
		if _is_ipu:
			tb.set("title", "Add Input Cortical Area")
		else:
			tb.set("title", "Add Output Cortical Area")
	_search.grab_focus.call_deferred()
	await _populate_grid(cortical_type)
	if _placement_anchor != null and is_instance_valid(_placement_anchor):
		await _apply_placement_below_anchor()


func _apply_placement_below_anchor() -> void:
	# One layout frame while hidden (WindowManager); then show at final position only.
	await get_tree().process_frame
	var window_size: Vector2i = size
	if window_size.x < 2 or window_size.y < 2:
		window_size = get_combined_minimum_size()
	if window_size.x < 2 or window_size.y < 2:
		visible = true
		return
	position = BV.WM.position_window_below_anchor(self, _placement_anchor, window_size)
	visible = true

func _footer() -> Control:
	return _window_internals.get_node_or_null("Buttons") as Control


func _on_cancel() -> void:
	close_window()

## Open the Cortical Areas guide at the input or output explanation.
func _on_help_pressed() -> void:
	if BV == null or BV.WM == null:
		return
	var heading := GUIDE_HEADING_OUTPUT
	if _is_ipu:
		heading = GUIDE_HEADING_INPUT
	BV.WM.spawn_guide_page(GUIDE_FILE, heading)

func _populate_grid(cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	for child in _rows.get_children():
		child.queue_free()
	for kind in await IOTypes.read(cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU):
		_add_row(kind)
	_show_found("")
	# All rows when they fit. The window keeps this size while the search hides rows.
	await get_tree().process_frame
	var scroll: ScrollContainer = _window_internals.get_node("Scroll")
	scroll.custom_minimum_size.y = minf(_rows.get_combined_minimum_size().y, _LIST_HEIGHT_PX * BV.UI.theming.loaded_theme_scale.x)

## Only the kinds that match what is typed.
func _show_found(typed: String) -> void:
	var rows := {}
	var kinds: Array[Dictionary] = []
	for row in _rows.get_children():
		if not row.is_queued_for_deletion():
			var kind: Dictionary = row.get_meta("kind")
			rows[kind["id"]] = row
			kinds.append(kind)
			row.visible = false
	kinds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["name"].naturalnocasecmp_to(b["name"]) < 0)
	var found := IOTypes.best_first(typed, kinds)
	for place in found.size():
		_rows.move_child(rows[found[place]["id"]], place)
		rows[found[place]["id"]].visible = true
	_nothing_found.visible = found.is_empty()


func _choose_first_found() -> void:
	for row in _rows.get_children():
		if row.visible:
			_choose(row.get_meta("kind"))
			return


func _add_row(kind: Dictionary) -> void:
	var row := Button.new()
	row.set_meta("kind", kind)
	row.text = kind["name"]
	row.icon = AreaIcons.get_icon_texture_by_ID(kind["id"], _is_ipu)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.flat = true
	row.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	row.add_theme_constant_override("icon_max_width", roundi(_ICON_SIZE_PX * BV.UI.theming.loaded_theme_scale.x))
	row.add_theme_constant_override("h_separation", roundi(10 * BV.UI.theming.loaded_theme_scale.x))
	row.pressed.connect(_choose.bind(kind))
	_rows.add_child(row)


func _choose(kind: Dictionary) -> void:
	template_chosen.emit(IOTypes.make_template(kind))
	close_window()
