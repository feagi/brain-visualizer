extends BaseDraggableWindow
class_name WindowGuide

const WINDOW_NAME: StringName = "guide_window"
## Smallest size the user can drag to. Wide enough for the chapter list and the article.
const MIN_WINDOW_SIZE: Vector2 = Vector2(600, 400)
## Size used on a normal display: chapter list plus a readable article column.
const OPENING_PREFERRED: Vector2 = Vector2(1000, 760)
## Cap so a very large display does not open the guide across the whole screen.
const OPENING_MAX: Vector2 = Vector2(1280, 900)
const OPENING_WIDTH_RATIO: float = 0.62
const OPENING_HEIGHT_RATIO: float = 0.70
const READING_WIDTH: float = 760.0
const OPENING_EDGE_MARGIN: float = 48.0
const _RESIZE_EDGE: float = 14.0

const _COLLAPSIBLE_PREFAB: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Collapsable/VerticalCollapsibleHiding.tscn")
const _SECTION_TOGGLE_SIZE: int = 22
## Left inset so section labels sit inside the chapter, not on the chapter title.
const SUBCHAPTER_INDENT: int = 20

@export var guides_directory: String = "res://BrainVisualizer/Guides"

var _search_bar: LineEdit
var _topic_container: VBoxContainer
var _markdown_view: GuideMarkdownView
var _sidebar: VBoxContainer
var _font_size_decrease_btn: Button
var _font_size_increase_btn: Button
var _groups: Array[Dictionary] = []
var _active_button: GuideTopicButton
var _active_path: String = ""
var _active_heading: String = ""
var _nothing_found: Label
var _back_button: Button = null
var _visited: Array = [] ## [path, heading] of what was open before
var _going_back: bool = false
var _font_size_scale: float = 1.0  # User-adjustable font scale multiplier

# Window resizing
var _resizing: bool = false
var _resize_start_mouse: Vector2 = Vector2.ZERO
var _resize_start_size: Vector2 = Vector2.ZERO
var _resize_edge: String = ""
var _opening_applied: bool = false
## All text of the guide in small letters, and its words as the search takes them.
var _guide_text: String = ""
var _guide_words: Dictionary = {}

## Say nothing about what is looked for.
const FILLER_WORDS: PackedStringArray = ["how", "do", "does", "i", "a", "an", "the", "my", "to", "of", "is", "it", "in", "on", "and", "for", "can", "what", "where", "something", "make", "dont", "not", "with", "me", "you", "two", "change", "area", "areas"]
## What people type, and what the guide calls it.
const OTHER_WORDS: Dictionary = {"colour": "color", "colours": "color", "remove": "delete", "erase": "delete", "resize": "size", "wire": "connect", "link": "connect", "rename": "name", "hotkeys": "shortcuts"}

## Where these lead is no matter of which section has the word most often. The keys are what [method search_words] makes of it.
const MEANT: Dictionary = {
	"zoom": ["camera_controls.md", "Moving the Camera"],
	"webcam": ["getting_started.md", "Connect a Robot or Sensor"],
	"delet": ["quick_menu.md", "One Area"],
	"copy": ["quick_menu.md", "One Area"],
	"nam": ["cortical_area_details.md", "Summary"],
	"connect": ["mapping_connections.md", "Quick Connect"],
	"connect neuron": ["mapping_connections.md", "Quick Connect"],
	"learn": ["mapping_connections.md", "Learning"],
	"neuron fir": ["navigation.md", "Picking and Firing Neurons"],
	"fir neuron": ["navigation.md", "Picking and Firing Neurons"],
	"mov": ["navigation.md", "Tidying Up a Circuit"],
	"speed": ["ui_controls.md", "Status Bar"],
}

## Initialize and setup the guide window.
func setup() -> void:
	_setup_base_window(WINDOW_NAME)
	_apply_opening_size()
	call_deferred("_apply_opening_size")
	
	# Toolbar references
	_search_bar = $WindowPanel/WindowMargin/WindowInternals/GuideToolbar/SearchBar
	_font_size_decrease_btn = $WindowPanel/WindowMargin/WindowInternals/GuideToolbar/FontSizeDecrease
	_font_size_increase_btn = $WindowPanel/WindowMargin/WindowInternals/GuideToolbar/FontSizeIncrease
	
	# Content references
	_topic_container = $WindowPanel/WindowMargin/WindowInternals/GuideContent/GuideSidebar/TopicsScroll/TopicsList
	_markdown_view = $WindowPanel/WindowMargin/WindowInternals/GuideContent/GuideBody/ContentScroll/ContentMargin/GuideMarkdownView
	_sidebar = $WindowPanel/WindowMargin/WindowInternals/GuideContent/GuideSidebar
	
	# Wire signals
	_search_bar.text_changed.connect(_on_search_changed)
	_search_bar.text_submitted.connect(_open_best_match)
	_search_bar.keep_editing_on_text_submit = true
	_search_bar.grab_focus.call_deferred() # what is typed would work as shortcuts otherwise
	_markdown_view.markdown_link_clicked.connect(_on_markdown_link_clicked)
	_font_size_decrease_btn.pressed.connect(_on_decrease_font_size)
	_font_size_increase_btn.pressed.connect(_on_increase_font_size)
	
	_back_button = Button.new()
	_back_button.text = "Back"
	_back_button.tooltip_text = "Back to what you read before"
	_back_button.disabled = true
	_back_button.pressed.connect(_go_back)
	_search_bar.get_parent().add_child(_back_button)
	_search_bar.get_parent().move_child(_back_button, 0)

	# Style the font size buttons to show A at different sizes
	_apply_font_size_button_styles()
	
	_setup_resize_handle()
	
	_font_size_scale = float(UserLayout.read("guide", "text_size", 1.0))
	_apply_text_size()
	_nothing_found = Label.new()
	_nothing_found.text = "Nothing found"
	_nothing_found.visible = false
	_topic_container.get_parent().get_parent().add_child(_nothing_found)
	_topic_container.get_parent().get_parent().move_child(_nothing_found, 0)
	_refresh_topics()
	call_deferred("_update_sidebar_width")
	resized.connect(_update_sidebar_width)
	BV.UI.theme_changed.connect(func(_theme: Theme) -> void:
		_apply_text_size()
		_refresh_topics())

## Keep the size the user chose. The base window would otherwise collapse this control.
func _delay_shrink_window() -> void:
	if _chosen_size.x <= 0.0 or _chosen_size.y <= 0.0:
		_apply_opening_size()
		return
	_apply_window_size(_chosen_size)


func _input(event: InputEvent) -> void:
	if _resizing:
		if event is InputEventMouseMotion:
			_apply_resize_drag()
			accept_event()
			return
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
			_resizing = false
			_resize_edge = ""
			accept_event()
			return
	super._input(event)


## The chapter list beside an article.
func wanted_view_width() -> float:
	return READING_WIDTH * BV.UI.loaded_theme_scale.x


## Open at a reading size. A later drag replaces it.
func _apply_opening_size() -> void:
	if _resizing or _opening_applied:
		return
	var viewport_size: Vector2 = BV.WM.opening_room().size / BV.UI.loaded_theme_scale
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	viewport_size.x = maxf(viewport_size.x, READING_WIDTH + OPENING_EDGE_MARGIN) # the side panels give way
	var target := opening_window_size(viewport_size) * BV.UI.loaded_theme_scale
	_apply_window_size(target)
	_opening_applied = true


func _apply_window_size(new_size: Vector2) -> void:
	_chosen_size = new_size
	custom_minimum_size = Vector2(
		minf(MIN_WINDOW_SIZE.x * BV.UI.loaded_theme_scale.x, new_size.x),
		minf(MIN_WINDOW_SIZE.y * BV.UI.loaded_theme_scale.y, new_size.y),
	)
	size = new_size


func _viewport_size() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2.ZERO
	return viewport.get_visible_rect().size


## Preferred guide size for a viewport. Stays inside the screen, and wider than a single column.
static func opening_window_size(viewport_size: Vector2) -> Vector2:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return OPENING_PREFERRED
	var max_width := minf(viewport_size.x, maxf(viewport_size.x - OPENING_EDGE_MARGIN, 1.0))
	var max_height := minf(viewport_size.y, maxf(viewport_size.y - OPENING_EDGE_MARGIN, 1.0))
	var width := minf(maxf(OPENING_PREFERRED.x, viewport_size.x * OPENING_WIDTH_RATIO), OPENING_MAX.x)
	var height := minf(maxf(OPENING_PREFERRED.y, viewport_size.y * OPENING_HEIGHT_RATIO), OPENING_MAX.y)
	return Vector2(minf(width, max_width), minf(height, max_height))


## Size after a drag. `edge` is "right", "bottom", or "corner".
static func resized_window_size(start: Vector2, delta: Vector2, edge: String, viewport_size: Vector2) -> Vector2:
	var new_size := start
	if edge == "right" or edge == "corner":
		new_size.x += delta.x
	if edge == "bottom" or edge == "corner":
		new_size.y += delta.y
	var max_width := viewport_size.x if viewport_size.x > 0.0 else new_size.x
	var max_height := viewport_size.y if viewport_size.y > 0.0 else new_size.y
	new_size.x = clampf(new_size.x, minf(MIN_WINDOW_SIZE.x, max_width), max_width)
	new_size.y = clampf(new_size.y, minf(MIN_WINDOW_SIZE.y, max_height), max_height)
	return new_size

## Style the font size buttons with different A sizes (small and large).
func _apply_font_size_button_styles() -> void:
	# Small A for decrease button
	_font_size_decrease_btn.add_theme_font_size_override("font_size", 14)
	
	# Large A for increase button
	_font_size_increase_btn.add_theme_font_size_override("font_size", 24)

## Edges sit on an overlay inside the panel. The window itself is a box container, which would stack handles as extra rows.
func _setup_resize_handle() -> void:
	var overlay := Control.new()
	overlay.name = "ResizeOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window_panel.add_child(overlay)
	_add_resize_edge(overlay, "ResizeHandleRight", "right", Control.CURSOR_HSIZE, Control.PRESET_RIGHT_WIDE, Vector2(-_RESIZE_EDGE, 0), Vector2(0, -_RESIZE_EDGE))
	_add_resize_edge(overlay, "ResizeHandleBottom", "bottom", Control.CURSOR_VSIZE, Control.PRESET_BOTTOM_WIDE, Vector2(0, -_RESIZE_EDGE), Vector2(-_RESIZE_EDGE, 0))
	var corner := _add_resize_edge(overlay, "ResizeHandleCorner", "corner", Control.CURSOR_FDIAGSIZE, Control.PRESET_BOTTOM_RIGHT, Vector2(-_RESIZE_EDGE, -_RESIZE_EDGE), Vector2.ZERO)
	var grip := Control.new()
	grip.name = "GripIconCorner"
	grip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip.set_anchors_preset(Control.PRESET_FULL_RECT)
	grip.draw.connect(_draw_resize_grip_corner.bind(grip))
	corner.add_child(grip)


func _add_resize_edge(overlay: Control, edge_name: String, edge: String, cursor: Control.CursorShape, preset: Control.LayoutPreset, offset_min: Vector2, offset_max: Vector2) -> Control:
	var handle := Control.new()
	handle.name = edge_name
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	handle.mouse_default_cursor_shape = cursor
	overlay.add_child(handle)
	handle.set_anchors_preset(preset)
	handle.offset_left = offset_min.x
	handle.offset_top = offset_min.y
	handle.offset_right = offset_max.x
	handle.offset_bottom = offset_max.y
	handle.gui_input.connect(_on_resize_edge_gui_input.bind(edge))
	return handle


func _on_resize_edge_gui_input(event: InputEvent, edge: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse_event.pressed:
		_resizing = true
		_resize_edge = edge
		_resize_start_mouse = get_global_mouse_position()
		_resize_start_size = size
		accept_event()
		return
	_resizing = false
	_resize_edge = ""
	accept_event()


func _apply_resize_drag() -> void:
	var delta := get_global_mouse_position() - _resize_start_mouse
	_apply_window_size(resized_window_size(_resize_start_size, delta, _resize_edge, _viewport_size()))


## Draw resize grip indicator in bottom-right corner.
func _draw_resize_grip_corner(control: Control) -> void:
	var grip_color := UIColors.GRIP
	var inset := 3.0
	control.draw_line(Vector2(inset, _RESIZE_EDGE - inset), Vector2(_RESIZE_EDGE - inset, inset), grip_color, 1.5)
	control.draw_line(Vector2(inset + 4.0, _RESIZE_EDGE - inset), Vector2(_RESIZE_EDGE - inset, inset + 4.0), grip_color, 1.5)

## Load markdown topics from disk and populate the sidebar.
## Each file is one collapsible topic. Each `##` section is a child button.
func _refresh_topics() -> void:
	_groups.clear()
	_active_button = null
	_active_path = ""
	for child in _topic_container.get_children():
		child.queue_free()
	var markdown_files := _collect_markdown_files(guides_directory)
	for markdown_path in markdown_files:
		var content := _read_file_content(markdown_path)
		var outline: Dictionary = GuideMarkdownView.extract_outline(content)
		var group := _add_topic_group(str(outline["title"]), markdown_path)
		var sections: Array[Dictionary] = []
		for section in outline["sections"]:
			var button := GuideTopicButton.new()
			var heading := str(section["heading"])
			group["holder"].add_child(button)
			button.setup(str(section["title"]), markdown_path, heading, true)
			button.topic_selected.connect(_on_section_selected)
			sections.append({
				"title": str(section["title"]),
				"heading": heading,
				"body": str(section["body"]).to_lower(),
				"button": button,
			})
		group["sections"] = sections
		_groups.append(group)
	_collect_words()
	if _groups.is_empty():
		_markdown_view.show_message("No guide topics found.")
		return
	var first_sections: Array = _groups[0]["sections"]
	if first_sections.is_empty():
		_open_markdown(_groups[0]["path"])
		return
	var first_section: Dictionary = first_sections[0]
	_activate_section(_groups[0]["path"], str(first_section["heading"]))


func _collect_words() -> void:
	_guide_text = ""
	_guide_words.clear()
	for group in _groups:
		_guide_text += " " + str(group["title"]).to_lower()
		for section in group["sections"]:
			_guide_text += " %s %s" % [str(section["title"]).to_lower(), section["body"]]
	for one in RegEx.create_from_string("[a-z]{4,}").search_all(_guide_text):
		for word in search_words(one.get_string()):
			_guide_words[word] = true


## Build one cortical-style expander for a guide file.
func _add_topic_group(title: String, markdown_path: String) -> Dictionary:
	var collapsible: VerticalCollapsibleHiding = _COLLAPSIBLE_PREFAB.instantiate()
	collapsible.section_text = StringName(title)
	collapsible.start_open = false
	collapsible.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collapsible.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var title_label: Label = collapsible.get_node("VerticalCollapsible/HBoxContainer/Section_Title")
	title_label.text = title
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var toggle: TextureButton = collapsible.get_node("VerticalCollapsible/HBoxContainer/Collapsible_Toggle")
	toggle.custom_minimum_size = Vector2(_SECTION_TOGGLE_SIZE, _SECTION_TOGGLE_SIZE)
	_topic_container.add_child(collapsible)
	for part in ["VerticalCollapsible/HBoxContainer", "VerticalCollapsible/HBoxContainer/Section_Title"]:
		collapsible.get_node(part).gui_input.connect(_on_page_name_input.bind(collapsible, markdown_path))
	var header_size := title_label.get_theme_font_size("font_size", "Label_Header")
	if header_size > 0:
		title_label.add_theme_font_size_override("font_size", header_size)
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("separation", 2)
	var section_body := collapsible.get_control() as MarginContainer
	indent_subchapter_list(section_body)
	section_body.add_child(holder)
	return {
		"title": title,
		"path": markdown_path,
		"section": collapsible,
		"holder": holder,
		"sections": [],
	}


## A click on a page's name unfolds its sections, and shows the page.
func _on_page_name_input(event: InputEvent, section: VerticalCollapsibleHiding, markdown_path: String) -> void:
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT or not click.pressed or markdown_path == _active_path:
		return
	section.is_open = true
	_activate_section(markdown_path, "")


## Inset the expanded section list so its labels read as children of the chapter.
static func indent_subchapter_list(body: MarginContainer) -> void:
	body.add_theme_constant_override("margin_left", SUBCHAPTER_INDENT)

## Update sidebar width to be exactly 25% of the window width.
func _update_sidebar_width() -> void:
	if _sidebar == null:
		return
	await get_tree().process_frame
	var window_panel: PanelContainer = $WindowPanel
	if window_panel == null:
		return
	var total_width: float = window_panel.size.x
	if total_width <= 10.0:
		return
	var sidebar_width := int(total_width * 0.25)
	_sidebar.custom_minimum_size.x = sidebar_width

## Shows the sections that have the typed words in their page title, title or text. Enter opens the best one.
func _on_search_changed(query: String) -> void:
	var words := _words_in_guide(query)
	var most := _most_words_found(words)
	for group in _groups:
		var any_section := false
		for section in group["sections"]:
			var shown := words.is_empty() or (most > 0 and match_rank(words, group["title"], section["title"], section["body"]).x == most)
			section["button"].visible = shown
			any_section = any_section or shown
		var section_node: VerticalCollapsibleHiding = group["section"]
		section_node.visible = any_section
		section_node.is_open = any_section if not words.is_empty() else str(group["path"]) == _active_path
	_nothing_found.visible = most == 0 and not words.is_empty()


## The typed words that say what is looked for, without their endings: the text may have another form of them.
static func search_words(query: String) -> PackedStringArray:
	var words := PackedStringArray()
	var typed := query.to_lower().replace("'", "").replace("?", " ").split(" ", false)
	for word in typed:
		if word in FILLER_WORDS and typed.size() > 1:
			continue
		word = OTHER_WORDS.get(word, word)
		if word.length() > 3:
			word = word.trim_suffix("s")
		for ending in ["ing", "ed", "e"]:
			if word.length() > ending.length() + (2 if ending == "e" else 3) and word.ends_with(ending):
				word = word.trim_suffix(ending)
				break
		if not words.has(word):
			words.append(word)
	return words


## [method search_words], where a word the guide does not have is taken for the most similar one it has.
func _words_in_guide(query: String) -> PackedStringArray:
	var words := search_words(query)
	for i in words.size():
		if words[i].length() >= 4 and not _guide_words.is_empty() and not _guide_text.contains(words[i]):
			words[i] = nearest_word(words[i], _guide_words)
	return words


## [param word] itself when nothing is similar enough to be meant.
static func nearest_word(word: String, known: Dictionary) -> String:
	var best := word
	var most := 0.7
	for other: String in known:
		if absi(other.length() - word.length()) > 2:
			continue
		var similar := word.similarity(other)
		if similar > most:
			most = similar
			best = other
	return best


## x: how many of the words the section has. y: the higher, the more of them stand in a title.
static func match_rank(words: PackedStringArray, page: String, section: String, body: String) -> Vector2i:
	var rank := Vector2i.ZERO
	for word in words:
		if section.to_lower().contains(word):
			rank += Vector2i(1, 2)
		elif page.to_lower().contains(word):
			rank += Vector2i(1, 1)
		elif body.to_lower().contains(word):
			rank += Vector2i(1, 0)
	return rank


## Sections with all words are shown. When there are none, those that have the most of them.
func _most_words_found(words: PackedStringArray) -> int:
	var most := 0
	for group in _groups:
		for section in group["sections"]:
			most = maxi(most, match_rank(words, group["title"], section["title"], section["body"]).x)
	return most


func _open_best_match(query: String) -> void:
	var best := best_match(query)
	if not best.is_empty():
		_activate_section(best["path"], best["heading"])


## The section that has the most of the typed words, best in its title. Of several, the one that has them most often for its length.
func best_match(query: String) -> Dictionary:
	var words := _words_in_guide(query)
	var meant: Array = MEANT.get(" ".join(search_words(query)), [])
	for group in _groups:
		for section in group["sections"]:
			if not meant.is_empty() and str(group["path"]).get_file() == meant[0] and str(section["heading"]) == meant[1]:
				return {"page": group["title"], "title": section["title"], "path": group["path"], "heading": section["heading"]}
	var best_rank := Vector2i.ZERO
	var best_density := 0.0
	var best := {}
	for group in _groups:
		for section in group["sections"]:
			var rank := match_rank(words, group["title"], section["title"], section["body"])
			if rank.x == 0 or rank < best_rank:
				continue
			var count := 0
			for word in words:
				count += (str(section["title"]).to_lower() + " " + section["body"]).count(word)
			var density := count / sqrt(100.0 + section["body"].length())
			if rank > best_rank or density > best_density:
				best_rank = rank
				best_density = density
				best = {"page": group["title"], "title": section["title"], "path": group["path"], "heading": section["heading"]}
	return best


## Open the selected guide section.
func _on_section_selected(markdown_path: String, heading: String) -> void:
	_activate_section(markdown_path, heading)

## Resolve markdown links to other guide files.
func _on_markdown_link_clicked(target_path: String) -> void:
	var page := target_path.get_slice("#", 0) # page.md#a-heading
	if _is_markdown_path(page):
		var heading := target_path.get_slice("#", 1).replace("-", " ") if target_path.contains("#") else ""
		for group in _groups:
			for section in group["sections"]:
				if str(group["path"]) == page and str(section["heading"]).to_lower() == heading.to_lower():
					heading = str(section["heading"])
		_activate_section(page, heading)

## Open a guide file by filename (e.g. ``pattern_connectivity.md``).
## `heading` scrolls the page to that markdown heading after it loads.
func open_guide_file(guide_filename: String, heading: String = "") -> void:
	var file_name := guide_filename.get_file()
	if file_name.get_extension() == "":
		file_name = file_name + ".md"
	var markdown_path := guides_directory.path_join(file_name)
	# Help jumps here after setup has already expanded the first topic.
	# Leave only the requested topic open.
	for group in _groups:
		if str(group["path"]) == markdown_path:
			continue
		var section_node: VerticalCollapsibleHiding = group["section"]
		section_node.is_open = false
	_activate_section(markdown_path, heading)

func _go_back() -> void:
	if _visited.is_empty():
		return
	var last: Array = _visited.pop_back()
	_going_back = true
	_activate_section(last[0], last[1])
	_going_back = false


## Expand the topic and show `heading`. An empty heading shows the top of the page.
func _activate_section(markdown_path: String, heading: String) -> void:
	if not _going_back and not _active_path.is_empty() and (markdown_path != _active_path or heading != _active_heading):
		_visited.append([_active_path, _active_heading])
	if _back_button != null:
		_back_button.disabled = _visited.is_empty()
	_active_heading = heading
	_active_path = markdown_path
	for group in _groups:
		if str(group["path"]) != markdown_path:
			continue
		var section_node: VerticalCollapsibleHiding = group["section"]
		section_node.visible = true
		section_node.is_open = true
		var sidebar_heading := GuideMarkdownView.enclosing_section_heading(group["sections"], heading)
		var matched := false
		for section in group["sections"]:
			if sidebar_heading == "" or str(section["heading"]) != sidebar_heading:
				continue
			_set_active_button(section["button"])
			_reveal_sidebar_button(section["button"])
			matched = true
			break
		if not matched:
			_set_active_button(null)
		_open_markdown(markdown_path, heading)
		return
	_set_active_button(null)
	_open_markdown(markdown_path, heading)


## Keep the highlighted chapter inside the sidebar scroll area.
func _reveal_sidebar_button(button: Control) -> void:
	var scroll := _topic_container.get_parent()
	if scroll is ScrollContainer:
		(scroll as ScrollContainer).ensure_control_visible.call_deferred(button)


func _set_active_button(button: GuideTopicButton) -> void:
	if _active_button != null and is_instance_valid(_active_button):
		_active_button.set_selected(false)
	_active_button = button
	if button != null:
		button.set_selected(true)

## Load and display a markdown file.
func _open_markdown(markdown_path: String, heading: String = "") -> void:
	if markdown_path == "":
		push_error("WindowGuide: Empty markdown path")
		return
	if not FileAccess.file_exists(markdown_path):
		push_error("WindowGuide: Markdown path not found: %s" % markdown_path)
		_markdown_view.show_message("Guide file not found: %s" % markdown_path)
		return
	_markdown_view.load_markdown(markdown_path, heading)

## Load guide order from the _guide_order.txt file
func _load_guide_order(base_dir: String) -> Array[String]:
	var order_file_path := base_dir.path_join("_guide_order.txt")
	var ordered_filenames: Array[String] = []
	
	if not FileAccess.file_exists(order_file_path):
		push_warning("WindowGuide: Order file not found at %s. Using alphabetical order." % order_file_path)
		return ordered_filenames
	
	var file := FileAccess.open(order_file_path, FileAccess.READ)
	if file == null:
		push_error("WindowGuide: Unable to read order file at %s." % order_file_path)
		return ordered_filenames
	
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		# Skip empty lines and comments
		if line == "" or line.begins_with("#"):
			continue
		ordered_filenames.append(line)
	
	return ordered_filenames

## Collect all markdown files within the guides directory.
## Uses ResourceLoader.list_directory() so guides are found in the exported app (.pck);
## DirAccess.open(res://...) does not list files correctly in exported builds.
func _collect_markdown_files(base_dir: String) -> Array[String]:
	# Load the desired order from _guide_order.txt
	var ordered_filenames := _load_guide_order(base_dir)

	var results: Array[String] = []
	# ResourceLoader.list_directory() works in exported games (pck); DirAccess does not.
	var names: PackedStringArray = ResourceLoader.list_directory(base_dir)
	if names.is_empty():
		# Fallback for editor or older engine: try DirAccess (editor only)
		var dir := DirAccess.open(base_dir)
		if dir == null:
			push_error("WindowGuide: Unable to open guides directory at %s." % base_dir)
			return results
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if name == "." or name == "..":
				name = dir.get_next()
				continue
			var path := base_dir.path_join(name)
			if dir.current_is_dir():
				results.append_array(_collect_markdown_files(path))
			elif _is_markdown_path(path):
				results.append(path)
			name = dir.get_next()
		dir.list_dir_end()
	else:
		for name in names:
			if name == "." or name == "..":
				continue
			var path := base_dir.path_join(name)
			# list_directory returns both files and dirs; skip dirs (no extension or not .md)
			if _is_markdown_path(path):
				results.append(path)

	# Sort by custom order, then alphabetically for any not in the list
	results.sort_custom(func(a: String, b: String) -> bool:
		var a_name := a.get_file()
		var b_name := b.get_file()
		var a_index := ordered_filenames.find(a_name)
		var b_index := ordered_filenames.find(b_name)

		# If both are in the ordered list, sort by their position
		if a_index >= 0 and b_index >= 0:
			return a_index < b_index
		# If only a is in the ordered list, it comes first
		if a_index >= 0:
			return true
		# If only b is in the ordered list, it comes first
		if b_index >= 0:
			return false
		# If neither are in the ordered list, sort alphabetically
		return a_name < b_name
	)

	return results

## Read the full content of a markdown file.
func _read_file_content(markdown_path: String) -> String:
	var file := FileAccess.open(markdown_path, FileAccess.READ)
	if file == null:
		push_error("WindowGuide: Unable to read markdown content at %s." % markdown_path)
		return ""
	var content := file.get_as_text()
	file.close()
	return content

## Check if a path points to a markdown file.
func _is_markdown_path(path: String) -> bool:
	var extension := path.get_extension().to_lower()
	return extension == "md" or extension == "markdown"

## Increase the font size scale for markdown content.
func _on_increase_font_size() -> void:
	_font_size_scale += 0.1
	_font_size_scale = min(_font_size_scale, 2.0)  # Max 2x scale
	_apply_text_size()
	UserLayout.write("guide", "text_size", _font_size_scale)

## Decrease the font size scale for markdown content.
func _on_decrease_font_size() -> void:
	_font_size_scale -= 0.1
	_font_size_scale = max(_font_size_scale, 0.5)  # Min 0.5x scale
	_apply_text_size()
	UserLayout.write("guide", "text_size", _font_size_scale)


## The page follows a large interface. A small one leaves it readable.
func _apply_text_size() -> void:
	_markdown_view.set_font_scale(_font_size_scale * maxf(BV.UI.loaded_theme_scale.x, 1.0))
