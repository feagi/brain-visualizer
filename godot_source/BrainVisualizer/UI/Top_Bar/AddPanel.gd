extends PopupPanel
class_name AddPanel
## The Add menu as a small window at the pointer, with a search that also finds each kind of input and output.

const ICON_SIZE: int = 20
const ROWS_SHOWN: int = 14

var _menu: PopupMenu ## the Add menu of the bar: its rows are shown here too
var _core_menu: PopupMenu
var _run_row: Callable ## (menu, row)
var _search: LineEdit
var _list: ItemList
var _kinds: Array[Dictionary] = []
var _in_core_areas: bool = false


func setup(menu: PopupMenu, core_menu: PopupMenu, run_row: Callable) -> void:
	name = "AddPanel"
	_menu = menu
	_core_menu = core_menu
	_run_row = run_row
	var column := VBoxContainer.new()
	add_child(column)
	var title := Label.new()
	title.text = "Add"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	_search = LineEdit.new()
	_search.placeholder_text = "Search inputs, outputs..."
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_text: String) -> void: _in_core_areas = false; _fill())
	_search.gui_input.connect(_on_search_key)
	column.add_child(_search)
	_list = ItemList.new()
	_list.focus_mode = Control.FOCUS_NONE
	_list.add_theme_color_override("guide_color", Color.TRANSPARENT)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_clicked.connect(func(row: int, _at: Vector2, button: int) -> void:
		if button == MOUSE_BUTTON_LEFT:
			_choose(row))
	_list.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var row := _list.get_item_at_position(event.position, true)
			if row >= 0 and _list.is_item_selectable(row):
				_list.select(row))
	column.add_child(_list)


func open_at(pointer: Vector2i) -> void:
	_in_core_areas = false
	_search.text = ""
	_fill()
	popup(Rect2i(_inside_window(pointer), size))
	_search.grab_focus()
	var kinds: Array[Dictionary] = await IOTypes.read(true)
	kinds.append_array(await IOTypes.read(false))
	if not kinds.is_empty():
		_kinds = kinds
		if visible and _search.text != "":
			_fill()


func _fill() -> void:
	_list.clear()
	var typed := _search.text.strip_edges()
	if _in_core_areas or typed != "":
		_core_menu.about_to_popup.emit() # lists them
	if _in_core_areas:
		_add_rows_of(_core_menu, "", "")
	else:
		_add_rows_of(_menu, typed, "")
	if typed != "":
		for kind in IOTypes.best_first(typed, _kinds):
			_add_row(kind["name"], "Input" if kind["is_input"] else "Output", _picture_of(kind), _create.bind(kind))
		_add_rows_of(_core_menu, typed, "Core Area")
	if _list.item_count == 0:
		_list.add_item("Nothing found", null, false)
	for row in _list.item_count:
		if _list.is_item_selectable(row):
			if typed != "":
				_list.select(row)
			break
	_fit()


func _add_rows_of(menu: PopupMenu, typed: String, note: String) -> void:
	for row in menu.item_count:
		var text := menu.get_item_text(row)
		if menu.is_item_separator(row) or (typed != "" and not IOTypes.matches(typed, "%s %s" % [text, note])):
			continue
		var opens_core := menu == _menu and menu.get_item_submenu_node(row) != null
		var action := _open_core_areas if opens_core else _run_row.bind(menu, row)
		if menu.get_item_tooltip(row) == TopBar.REMOVES_CORE_AREA:
			text = "Remove " + text
		var item := _add_row(text + ("  ›" if opens_core else ""), note, menu.get_item_icon(row), action, menu.get_item_tooltip(row))
		if menu.is_item_disabled(row):
			_list.set_item_disabled(item, true)
			_list.set_item_selectable(item, false)


func _add_row(text: String, note: String, picture: Texture2D, action: Callable, tooltip: String = "") -> int:
	var item := _list.add_item(text if note == "" else "%s   (%s)" % [text, note], picture)
	_list.set_item_metadata(item, action)
	_list.set_item_tooltip(item, tooltip)
	_list.set_item_tooltip_enabled(item, tooltip != "")
	return item


func _picture_of(kind: Dictionary) -> Texture2D:
	return AreaIcons.get_icon_texture_by_ID(kind["id"], kind["is_input"])


func _fit() -> void:
	var zoom: float = BV.UI.theming.loaded_theme_scale.x
	_list.fixed_icon_size = Vector2i.ONE * roundi(ICON_SIZE * zoom)
	_list.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var row_height := maxf(ICON_SIZE * zoom, _list.get_theme_font("font").get_height(_list.get_theme_font_size("font_size"))) + _list.get_theme_constant("v_separation") + 4.0 * zoom
	_list.custom_minimum_size = Vector2(350.0 * zoom, row_height * clampi(maxi(_list.item_count, _menu.item_count - 2), 1, ROWS_SHOWN))
	size = Vector2i(get_contents_minimum_size())
	if visible:
		position = _inside_window(position)


## Over the view like every window, not over a side panel. A view too small for it gets as much as it can hold.
func _inside_window(place: Vector2i) -> Vector2i:
	var root := get_tree().root
	var view := Rect2i(BV.WM.opening_room())
	if not root.gui_embed_subwindows:
		view.position += root.position
	place = place.clamp(view.position, (view.end - size).max(view.position))
	var room := Rect2i(Vector2i.ZERO, get_tree().root.size) if get_tree().root.gui_embed_subwindows else DisplayServer.screen_get_usable_rect(get_tree().root.current_screen)
	return place.clamp(room.position, (room.end - size).max(room.position))


func _open_core_areas() -> void:
	_in_core_areas = true
	_fill()


func _on_search_key(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	match event.keycode:
		KEY_DOWN:
			_move_mark(1)
		KEY_UP:
			_move_mark(-1)
		KEY_ENTER, KEY_KP_ENTER:
			if not _list.get_selected_items().is_empty():
				_choose(_list.get_selected_items()[0])
		KEY_BACKSPACE:
			if not _in_core_areas:
				return
			_in_core_areas = false
			_fill()
		_:
			return
	_search.accept_event()


func _move_mark(step: int) -> void:
	var rows := range(_list.item_count).filter(func(row: int) -> bool: return _list.is_item_selectable(row))
	if rows.is_empty():
		return
	var marked := _list.get_selected_items()
	var next: int = rows[0] if step > 0 else rows[-1]
	if not marked.is_empty():
		next = rows[posmod(rows.find(marked[0]) + step, rows.size())]
	_list.select(next)
	_list.ensure_current_is_visible()


func _choose(row: int) -> void:
	if not _list.is_item_selectable(row):
		return
	var action: Callable = _list.get_item_metadata(row)
	if action != _open_core_areas:
		hide()
	action.call()


func _create(kind: Dictionary) -> void:
	TopBar.say_where_inputs_go()
	BV.WM.spawn_create_input_or_output(IOTypes.make_template(kind), IOTypes.area_type(kind))
