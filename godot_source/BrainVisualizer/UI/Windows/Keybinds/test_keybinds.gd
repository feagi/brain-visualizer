extends SceneTree
## The shortcuts window opens on bare K and lists the real keybinds.
## Run: godot --headless --path godot_source --script res://BrainVisualizer/UI/Windows/Keybinds/test_keybinds.gd
##
## Scripts are loaded inside [_initialize] so autoload names exist before they compile.

const _CATALOG_PATH := "res://BrainVisualizer/UI/Windows/Keybinds/KeybindCatalog.gd"
const _WINDOW_PATH := "res://BrainVisualizer/UI/Windows/Keybinds/WindowKeybinds.gd"

var _catalog: GDScript
var _window: GDScript


func _initialize() -> void:
	_catalog = load(_CATALOG_PATH) as GDScript
	_window = load(_WINDOW_PATH) as GDScript
	if _catalog == null or not _catalog.can_instantiate():
		push_error("Keybind catalog did not compile")
		quit(1)
		return
	if _window == null or not _window.can_instantiate():
		push_error("Keybinds window did not compile")
		quit(1)
		return
	var failures := 0
	failures += _test_shortcut()
	failures += _test_connection_inspector_shortcut()
	failures += _test_connection_inspector_target()
	failures += _test_split_layout_shortcut()
	failures += _test_interface_size_shortcut()
	failures += _test_text_focus()
	failures += _test_catalog()
	failures += _test_download_row()
	failures += _test_window_placement()
	failures += _test_resize()
	if failures == 0:
		print("Keybind tests: PASS")
		quit(0)
	else:
		push_error("Keybind tests: FAIL (%d)" % failures)
		quit(1)


func _test_shortcut() -> int:
	if not _catalog.is_keybinds_shortcut(KEY_K, KEY_NONE, false, false, false, true, false):
		push_error("K should open the shortcuts window")
		return 1
	if not _catalog.is_keybinds_shortcut(KEY_NONE, KEY_K, false, false, false, true, false):
		push_error("physical K should open the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_K, KEY_K, true, false, false, true, false):
		push_error("Ctrl/Cmd+K should not open the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_K, KEY_K, false, true, false, true, false):
		push_error("Shift+K should not open the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_K, KEY_K, false, false, true, true, false):
		push_error("Alt+K should not open the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_K, KEY_K, false, false, false, true, true):
		push_error("a key repeat should not toggle the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_K, KEY_K, false, false, false, false, false):
		push_error("releasing K should not toggle the shortcuts window")
		return 1
	if _catalog.is_keybinds_shortcut(KEY_S, KEY_S, false, false, false, true, false):
		push_error("S should not open the shortcuts window")
		return 1
	return 0


func _test_connection_inspector_shortcut() -> int:
	if not _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_NONE, false, false, false, true, false):
		push_error("backtick should show the connection inspector")
		return 1
	if not _catalog.is_connection_inspector_shortcut(KEY_NONE, KEY_QUOTELEFT, false, false, false, true, false):
		push_error("physical backtick should show the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_QUOTELEFT, true, false, false, true, false):
		push_error("Ctrl/Cmd+backtick should not show the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_QUOTELEFT, false, true, false, true, false):
		push_error("Shift+backtick should not show the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_QUOTELEFT, false, false, true, true, false):
		push_error("Alt+backtick should not show the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_QUOTELEFT, false, false, false, true, true):
		push_error("a key repeat should not toggle the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_QUOTELEFT, KEY_QUOTELEFT, false, false, false, false, false):
		push_error("releasing backtick should not toggle the connection inspector")
		return 1
	if _catalog.is_connection_inspector_shortcut(KEY_K, KEY_K, false, false, false, true, false):
		push_error("K should not show the connection inspector")
		return 1
	return 0


func _scene(visible: bool, pointer_inside: bool, active: bool, covered: bool, area: float) -> Dictionary:
	return {
		_catalog.SCENE_VISIBLE: visible,
		_catalog.SCENE_POINTER_INSIDE: pointer_inside,
		_catalog.SCENE_ACTIVE: active,
		_catalog.SCENE_COVERED: covered,
		_catalog.SCENE_AREA: area,
	}


func _test_connection_inspector_target() -> int:
	var main_only: Array = [_scene(true, true, true, false, 1000.0)]
	if _catalog.connection_inspector_target_index(main_only) != 0:
		push_error("backtick should use the active scene under the pointer")
		return 1
	var covered_main: Array = [
		_scene(true, true, true, true, 2000.0),
		_scene(true, true, true, false, 800.0),
	]
	if _catalog.connection_inspector_target_index(covered_main) != 1:
		push_error("a scene under the open split should not take the connection inspector")
		return 1
	var inactive: Array = [_scene(true, true, false, false, 500.0)]
	if _catalog.connection_inspector_target_index(inactive) != -1:
		push_error("an inactive scene should not take the connection inspector")
		return 1
	var hidden: Array = [_scene(false, true, true, false, 500.0)]
	if _catalog.connection_inspector_target_index(hidden) != -1:
		push_error("a hidden scene should not take the connection inspector")
		return 1
	var elsewhere: Array = [
		_scene(true, false, true, false, 2000.0),
		_scene(true, false, true, false, 800.0),
	]
	if _catalog.connection_inspector_target_index(elsewhere) != -1:
		push_error("backtick should do nothing when the pointer is not on a 3D scene")
		return 1
	var front_view: Array = [
		_scene(true, true, true, false, 2000.0),
		_scene(true, true, true, false, 400.0),
	]
	if _catalog.connection_inspector_target_index(front_view) != 1:
		push_error("the smaller scene in front should take the connection inspector")
		return 1
	return 0


func _test_split_layout_shortcut() -> int:
	if _catalog.split_layout_digit(KEY_1, KEY_NONE, false, false, false, true, false) != 1:
		push_error("1 should show the main 3D scene")
		return 1
	if _catalog.split_layout_digit(KEY_NONE, KEY_2, false, false, false, true, false) != 2:
		push_error("physical 2 should open a vertical split")
		return 1
	if _catalog.split_layout_digit(KEY_KP_3, KEY_NONE, false, false, false, true, false) != 3:
		push_error("keypad 3 should open a horizontal split")
		return 1
	if _catalog.split_layout_digit(KEY_1, KEY_1, true, false, false, true, false) != 0:
		push_error("Ctrl/Cmd+1 should stay a camera framing chord")
		return 1
	if _catalog.split_layout_digit(KEY_2, KEY_2, false, true, false, true, false) != 0:
		push_error("Shift+2 should not change the split")
		return 1
	if _catalog.split_layout_digit(KEY_3, KEY_3, false, false, false, true, true) != 0:
		push_error("a key repeat should not change the split")
		return 1
	if _catalog.split_state_for_digit(1) != 1:
		push_error("1 should close the split")
		return 1
	if _catalog.split_state_for_digit(2) != 2:
		push_error("2 should select the vertical split state")
		return 1
	if _catalog.split_state_for_digit(3) != 3:
		push_error("3 should select the horizontal split state")
		return 1
	if _catalog.split_state_for_digit(0) != -1:
		push_error("an unknown digit should not select a split")
		return 1
	return 0


func _test_interface_size_shortcut() -> int:
	# keycode, physical keycode, Ctrl/Cmd, Shift, Alt, pressed, echo, expected
	var cases: Array = [
		[KEY_PLUS, KEY_NONE, true, false, false, true, false, &"larger"],
		[KEY_EQUAL, KEY_EQUAL, true, false, false, true, false, &"larger"],
		[KEY_EQUAL, KEY_EQUAL, true, true, false, true, false, &"larger"],
		[KEY_PLUS, KEY_EQUAL, true, true, false, true, false, &"larger"],
		[KEY_KP_ADD, KEY_KP_ADD, true, false, false, true, false, &"larger"],
		[KEY_KP_ADD, KEY_KP_ADD, true, true, false, true, false, &"larger"],
		[KEY_MINUS, KEY_MINUS, true, false, false, true, false, &"smaller"],
		[KEY_KP_SUBTRACT, KEY_NONE, true, false, false, true, false, &"smaller"],
		[KEY_MINUS, KEY_MINUS, true, true, false, true, false, &""],
		[KEY_0, KEY_NONE, true, false, false, true, false, &"automatic"],
		[KEY_NONE, KEY_0, true, false, false, true, false, &"automatic"],
		[KEY_KP_0, KEY_NONE, true, false, false, true, false, &"automatic"],
		[KEY_NONE, KEY_KP_0, true, false, false, true, false, &"automatic"],
		[KEY_0, KEY_0, true, true, false, true, false, &""],
		[KEY_PLUS, KEY_NONE, false, false, false, true, false, &""],
		[KEY_MINUS, KEY_MINUS, false, false, false, true, false, &""],
		[KEY_0, KEY_0, false, false, false, true, false, &""],
		[KEY_PLUS, KEY_NONE, true, false, true, true, false, &""],
		[KEY_MINUS, KEY_MINUS, true, false, true, true, false, &""],
		[KEY_0, KEY_0, true, false, true, true, false, &""],
		[KEY_PLUS, KEY_NONE, true, false, false, true, true, &""],
		[KEY_MINUS, KEY_MINUS, true, false, false, true, true, &""],
		[KEY_0, KEY_0, true, false, false, true, true, &""],
		[KEY_PLUS, KEY_NONE, true, false, false, false, false, &""],
		[KEY_1, KEY_1, true, false, false, true, false, &""],
	]
	for case: Array in cases:
		var got: StringName = _catalog.interface_size_shortcut(case[0], case[1], case[2], case[3], case[4], case[5], case[6])
		if got != case[7]:
			push_error("interface size shortcut %s gave '%s'" % [case, got])
			return 1
	var wanted := {
		"Ctrl/Cmd + +": "Make the interface larger",
		"Ctrl/Cmd + -": "Make the interface smaller",
		"Ctrl/Cmd + 0": "Set the interface size back to automatic",
	}
	for entry: Dictionary in _catalog.entries():
		var keys: String = entry[_catalog.KEY_KEYS]
		if wanted.get(keys, "") == entry[_catalog.KEY_ACTION] and entry[_catalog.KEY_SECTION] == "App" and entry[_catalog.KEY_CONTEXT] == "Anywhere":
			wanted.erase(keys)
	if not wanted.is_empty():
		push_error("the table is missing %s" % [wanted.keys()])
		return 1
	return 0


func _test_text_focus() -> int:
	if not _catalog.focus_blocks_keybinds(TextEdit.new()):
		push_error("a text edit should keep the letter K")
		return 1
	if _catalog.focus_blocks_keybinds(null):
		push_error("no focus owner should still allow K")
		return 1
	if _catalog.focus_blocks_keybinds(Control.new()):
		push_error("a plain control should still allow K")
		return 1
	return 0


func _test_catalog() -> int:
	var rows: Array = _catalog.entries()
	if rows.is_empty():
		push_error("the shortcuts table is empty")
		return 1
	var seen: Dictionary = {}
	var sections: Array[String] = []
	var has_open := false
	var has_connection_inspector := false
	var has_search := false
	var has_undo := false
	var has_views := false
	var has_main_scene := false
	var has_vertical_split := false
	var has_horizontal_split := false
	for entry in rows:
		var keys := String(entry.get(_catalog.KEY_KEYS, "")).strip_edges()
		var action := String(entry.get(_catalog.KEY_ACTION, "")).strip_edges()
		var context := String(entry.get(_catalog.KEY_CONTEXT, "")).strip_edges()
		var section := String(entry.get(_catalog.KEY_SECTION, "")).strip_edges()
		if keys == "" or action == "" or context == "" or section == "":
			push_error("a shortcut row is missing a column")
			return 1
		var identity := "%s|%s" % [keys, context]
		if seen.has(identity):
			push_error("duplicate shortcut row: %s" % identity)
			return 1
		seen[identity] = true
		if sections.is_empty() or sections[sections.size() - 1] != section:
			if section in sections:
				push_error("section %s is split across the table" % section)
				return 1
			sections.append(section)
		if keys == "K":
			has_open = true
		if keys == "`" and action.find("connection inspector") >= 0:
			has_connection_inspector = true
			if context.find("active 3D scene") < 0:
				push_error("backtick should be limited to the active 3D scene")
				return 1
		if keys == "Ctrl/Cmd + F":
			has_search = true
		if keys == "Ctrl/Cmd + Z":
			has_undo = true
		if keys == "T":
			has_views = true
		if keys == "1" and action.find("main 3D scene") >= 0:
			has_main_scene = true
		if keys == "2" and action.find("vertical split") >= 0:
			has_vertical_split = true
		if keys == "3" and action.find("horizontal split") >= 0:
			has_horizontal_split = true
	if not has_open or not has_connection_inspector or not has_search or not has_undo or not has_views:
		push_error("the table is missing K, the connection inspector, search, undo, or the top view")
		return 1
	if not has_main_scene or not has_vertical_split or not has_horizontal_split:
		push_error("the table is missing the 1, 2, or 3 split layout shortcuts")
		return 1
	if sections != ["App", "Selection", "Camera"]:
		push_error("shortcut sections are out of order: %s" % str(sections))
		return 1
	return 0


func _test_download_row() -> int:
	var download := false
	for entry: Dictionary in _catalog.entries():
		var keys: String = entry[_catalog.KEY_KEYS]
		if keys == "Shift + Ctrl/Cmd + S":
			push_error("Shift+Ctrl/Cmd+S does nothing and should not be listed")
			return 1
		if keys == "Ctrl/Cmd + S":
			download = String(entry[_catalog.KEY_ACTION]).begins_with("Download the brain")
	if not download:
		push_error("Ctrl/Cmd+S should be listed as downloading the brain")
		return 1
	return 0


func _test_window_placement() -> int:
	var desktop := Vector2(1440, 900)
	var size: Vector2 = _window.opening_window_size(desktop)
	if size.x > desktop.x or size.y > desktop.y:
		push_error("the shortcuts window is larger than the desktop")
		return 1
	if size.x < 640.0 or size.y < 360.0:
		push_error("the shortcuts window is smaller than its minimum on a desktop")
		return 1
	var tiny := Vector2(400, 300)
	var tiny_size: Vector2 = _window.opening_window_size(tiny)
	if tiny_size.x > tiny.x or tiny_size.y > tiny.y:
		push_error("the shortcuts window does not fit a small viewport")
		return 1
	var top_left: Vector2 = _window.centered_top_left(desktop, size)
	if top_left.x < 0.0 or top_left.y < 0.0:
		push_error("the shortcuts window opens off screen")
		return 1
	if top_left.x + size.x > desktop.x or top_left.y + size.y > desktop.y:
		push_error("the shortcuts window extends past the desktop")
		return 1
	return 0


func _test_resize() -> int:
	var led_to := [_window.scroll_position(KEY_PAGEDOWN, 100, 300, 1000), _window.scroll_position(KEY_PAGEDOWN, 600, 300, 1000),
			_window.scroll_position(KEY_PAGEUP, 100, 300, 1000), _window.scroll_position(KEY_END, 0, 300, 1000), _window.scroll_position(KEY_A, 5, 300, 1000)]
	if led_to != [400, 700, 0, 700, -1]:
		push_error("Page Up, Page Down and End should scroll the list, got %s" % [led_to])
		return 1
	var viewport := Vector2(1440, 900)
	var start: Vector2 = _window.opening_window_size(viewport)
	var grown: Vector2 = ResizeEdges.size_after(start, Vector2(180, 90), "corner", _window.MIN_WINDOW_SIZE, viewport)
	if grown.x <= start.x or grown.y <= start.y:
		push_error("a corner drag should grow the shortcuts window")
		return 1
	var wider: Vector2 = ResizeEdges.size_after(start, Vector2(40, 80), "right", _window.MIN_WINDOW_SIZE, viewport)
	if wider.x <= start.x or wider.y != start.y:
		push_error("the right edge should change width only")
		return 1
	var taller: Vector2 = ResizeEdges.size_after(start, Vector2(40, 80), "bottom", _window.MIN_WINDOW_SIZE, viewport)
	if taller.y <= start.y or taller.x != start.x:
		push_error("the bottom edge should change height only")
		return 1
	var shrunk: Vector2 = ResizeEdges.size_after(start, Vector2(-2000, -2000), "corner", _window.MIN_WINDOW_SIZE, viewport)
	if shrunk.x != _window.MIN_WINDOW_SIZE.x or shrunk.y != _window.MIN_WINDOW_SIZE.y:
		push_error("a shrink should stop at the minimum size, got %s" % shrunk)
		return 1
	var capped: Vector2 = ResizeEdges.size_after(start, Vector2(5000, 5000), "corner", _window.MIN_WINDOW_SIZE, viewport)
	if capped.x > viewport.x or capped.y > viewport.y:
		push_error("a drag should stay inside the viewport")
		return 1
	return 0
