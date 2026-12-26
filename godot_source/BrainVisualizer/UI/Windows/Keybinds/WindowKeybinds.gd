extends ReadingWindow
class_name WindowKeybinds
## Table of keyboard shortcuts. K opens and closes it. Escape closes it.


const WINDOW_NAME: StringName = "keybinds"
const OPENING_PREFERRED: Vector2 = Vector2(720, 560)
const OPENING_MAX: Vector2 = Vector2(900, 760)
const MIN_WINDOW_SIZE: Vector2 = Vector2(480, 300)
const VERTICAL_BIAS: float = 0.18

const _SHORTCUT_WIDTH: float = 190.0
const _CONTEXT_WIDTH: float = 190.0
const _HEADER_COLOR := UIColors.TEXT_FAINT
const _SHORTCUT_COLOR := UIColors.TEXT
const _ACTION_COLOR := UIColors.TEXT
const _CONTEXT_COLOR := UIColors.TEXT_DIM
const _SECTION_COLOR := UIColors.TEXT_STRONG


func setup() -> void:
	_setup_base_window(WINDOW_NAME)
	_titlebar.title = "Keyboard shortcuts"
	_build_table()
	_apply_opening_size()
	_add_resize_edges()


func _least_reading_size() -> Vector2:
	return MIN_WINDOW_SIZE


func _opening_size_in(room: Vector2) -> Vector2:
	return opening_window_size(room)


static func opening_window_size(room: Vector2) -> Vector2:
	return opening_size(room, OPENING_PREFERRED, OPENING_MAX)


func _apply_opening_size() -> void:
	if _opening_applied:
		return
	super._apply_opening_size()
	var room: Rect2 = BV.WM.opening_room()
	position = (room.position + centered_top_left(room.size, _chosen_size)).round()


## Top-left that places the window in the upper center of [param viewport_size].
static func centered_top_left(viewport_size: Vector2, window_size: Vector2) -> Vector2:
	return Vector2(
		maxf(0.0, (viewport_size.x - window_size.x) * 0.5),
		maxf(0.0, (viewport_size.y - window_size.y) * VERTICAL_BIAS)
	)


func _build_table() -> void:
	if _window_internals.get_node_or_null("ShortcutHeader") != null:
		return
	_window_internals.add_theme_constant_override("separation", 6)
	var header := _column_row()
	header.name = "ShortcutHeader"
	header.add_child(_cell("Shortcut", _SHORTCUT_WIDTH * BV.UI.theming.loaded_theme_scale.x, false, true, _HEADER_COLOR))
	header.add_child(_cell("Action", 0.0, true, true, _HEADER_COLOR))
	header.add_child(_cell("Where", _CONTEXT_WIDTH * BV.UI.theming.loaded_theme_scale.x, false, true, _HEADER_COLOR))
	_window_internals.add_child(header)
	var rule := ColorRect.new()
	rule.color = UIColors.BORDER_FAINT
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window_internals.add_child(rule)
	var scroll := ScrollContainer.new()
	scroll.name = "ShortcutScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_window_internals.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.name = "ShortcutRows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 2)
	scroll.add_child(rows)
	var current_section := ""
	for entry in KeybindCatalog.entries():
		var section := String(entry[KeybindCatalog.KEY_SECTION])
		if section != current_section:
			current_section = section
			rows.add_child(_section_label(section))
		var row := _column_row()
		row.add_child(_cell(String(entry[KeybindCatalog.KEY_KEYS]), _SHORTCUT_WIDTH * BV.UI.theming.loaded_theme_scale.x, false, true, _SHORTCUT_COLOR))
		row.add_child(_cell(String(entry[KeybindCatalog.KEY_ACTION]), 0.0, true, false, _ACTION_COLOR))
		row.add_child(_cell(String(entry[KeybindCatalog.KEY_CONTEXT]), _CONTEXT_WIDTH * BV.UI.theming.loaded_theme_scale.x, false, false, _CONTEXT_COLOR))
		rows.add_child(row)


func _section_label(section: String) -> Label:
	var label := Label.new()
	label.set_meta(&"section_title", true)
	label.text = section
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", _SECTION_COLOR)
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_apply_section_title_size(label)
	var base := get_theme_font("font", "Label")
	if base != null:
		var heavy := FontVariation.new()
		heavy.base_font = base
		heavy.variation_embolden = 0.8
		label.add_theme_font_override("font", heavy)
	return label


## Section titles stay larger than the shortcut rows at every UI scale.
func _apply_section_title_size(label: Label) -> void:
	var body_size := get_theme_font_size("font_size", "Label")
	if body_size <= 0:
		body_size = 16
	var title_size := int(round(float(body_size) * 1.5))
	label.add_theme_font_size_override("font_size", title_size)
	label.custom_minimum_size = Vector2(0, title_size + 16)


func _theme_updated(new_theme: Theme) -> void:
	super._theme_updated(new_theme)
	var rows := find_child("ShortcutRows", true, false) as VBoxContainer
	if rows == null:
		return
	for child in rows.get_children():
		if child is Label and (child as Label).has_meta(&"section_title"):
			_apply_section_title_size(child as Label)


func _column_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	return row


func _cell(text: String, min_width: float, expand: bool, bold: bool, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_BEGIN
	label.custom_minimum_size = Vector2(min_width, 0)
	label.add_theme_color_override("font_color", color)
	if bold:
		var base := get_theme_font("font", "Label")
		if base != null:
			var heavy := FontVariation.new()
			heavy.base_font = base
			heavy.variation_embolden = 0.8
			label.add_theme_font_override("font", heavy)
	return label


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and is_visible_in_tree():
		var scroll := _window_internals.get_node("ShortcutScroll") as ScrollContainer
		var to: int = scroll_position(key.keycode, scroll.scroll_vertical, int(scroll.size.y), int(scroll.get_v_scroll_bar().max_value))
		if to >= 0:
			scroll.scroll_vertical = to
			accept_event()
			return
	super._input(event)


## Where Page Up, Page Down, Home and End lead. -1 for every other key.
static func scroll_position(key: Key, now: int, page: int, length: int) -> int:
	match key:
		KEY_PAGEDOWN:
			return mini(now + page, maxi(length - page, 0))
		KEY_PAGEUP:
			return maxi(now - page, 0)
		KEY_HOME:
			return 0
		KEY_END:
			return maxi(length - page, 0)
	return -1


