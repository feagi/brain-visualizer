extends SceneTree
## Align and distribute planning, plus the Arrange dropdown on the multi-select quick menu.
## Run: godot --headless -s res://BrainVisualizer/UI/Windows/QuickMenu/test_selection_arrange.gd

const QUICK_MENU_SCENE := "res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.tscn"


func _initialize() -> void:
	var failures: int = 0
	failures += _test_align_uses_lowest_axis_value()
	failures += _test_align_leaves_other_axes()
	failures += _test_organize()
	failures += _test_align_short_selection_is_unchanged()
	failures += _test_distribute_spaces_between_endpoints()
	failures += _test_distribute_preserves_input_order_and_other_axes()
	failures += _test_distribute_ties_keep_earlier_index_first()
	failures += _test_distribute_zero_span_and_short_selection()
	failures += _test_negative_axis_values()
	failures += _test_quick_menu_scene_has_hidden_arrange_button()
	failures += _test_quick_menu_icons_have_tooltips()
	failures += _test_quick_menu_script_compiles()
	failures += _test_arrange_dropdown_actions()
	failures += _test_quick_menu_never_covers_the_click()
	if failures == 0:
		print("Selection arrange tests: PASS")
		quit(0)
	else:
		push_error("Selection arrange tests: FAIL (%d)" % failures)
		quit(1)


func _test_align_uses_lowest_axis_value() -> int:
	var positions: Array[Vector3i] = [Vector3i(4, 9, 1), Vector3i(1, 3, 8), Vector3i(7, 3, 2)]
	var aligned_x: Array[Vector3i] = SelectionArrange.align_positions(positions, SelectionArrange.Axis.X)
	if aligned_x != [Vector3i(1, 9, 1), Vector3i(1, 3, 8), Vector3i(1, 3, 2)]:
		push_error("Align X must snap every area to the lowest X")
		return 1
	var aligned_y: Array[Vector3i] = SelectionArrange.align_positions(positions, SelectionArrange.Axis.Y)
	if aligned_y[0].y != 3 or aligned_y[1].y != 3 or aligned_y[2].y != 3:
		push_error("Align Y must snap every area to the lowest Y")
		return 1
	var aligned_z: Array[Vector3i] = SelectionArrange.plan_positions(SelectionArrange.ACTION_ALIGN, positions, SelectionArrange.Axis.Z)
	var keys: GDScript = load("res://BrainVisualizer/UI/SelectionActions.gd")
	if keys.next_line_up("", KEY_S) != "S" or keys.next_line_up("S", KEY_Z) != "SZ" or keys.next_line_up("SZ", KEY_X) != "SX" or keys.next_line_up("SZ", KEY_KP_0) != "SZ0" \
			or keys.next_line_up("", KEY_Z) != "" or keys.next_line_up("S", KEY_0) != "" or keys.next_line_up("SZ", KEY_ESCAPE) != "":
		push_error("S, axis, 0 must be typed in that order")
		return 1
	if aligned_z[0].z != 1 or aligned_z[1].z != 1 or aligned_z[2].z != 1:
		push_error("Align Z must snap every area to the lowest Z")
		return 1
	return 0


func _test_organize() -> int:
	var failed := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for count: int in [2, 3, 8, 9, 60, 650]:
		var corners: Array[Vector3i] = []
		var sizes: Array[Vector3i] = []
		for index in count:
			corners.append(Vector3i(rng.randi_range(-300, 300), rng.randi_range(-300, 300), rng.randi_range(-9, 9)))
			sizes.append(Vector3i(rng.randi_range(1, 60), rng.randi_range(1, 60), rng.randi_range(1, 9)))
		if count > 8: # far away and high up
			corners[0] = Vector3i(90000, 50000, -70000)
		for axes: Array in [[0], [1], [2], [0, 2], [2, 0, 1]]:
			var placed: Array[Vector3i] = corners
			for axis: int in axes:
				placed = SelectionArrange.organize(placed, sizes, axis)
			var last: int = axes[-1]
			var low := placed[0]
			var high := placed[0] + sizes[0]
			for a in count:
				low = low.min(placed[a])
				high = high.max(placed[a] + sizes[a])
				if placed[a][last] != placed[0][last]:
					push_error("Organize must level the axis (%d, %s)" % [count, axes])
					failed = 1
				for b in a:
					if AABB(placed[a], sizes[a]).intersects(AABB(placed[b], sizes[b])):
						push_error("Organize must not overlap areas (%d, %s)" % [count, axes])
						failed = 1
			var span := high - low
			span[last] = 0
			if count > 8 and maxi(span.x, maxi(span.y, span.z)) > 220 * sqrt(count):
				push_error("Organize must bring far areas in and not make a tower (%d, %s): %s" % [count, axes, span])
				failed = 1
			if SelectionArrange.organize(placed, sizes, last) != placed:
				push_error("Organizing twice must change nothing (%d, %s)" % [count, axes])
				failed = 1
	var row: Array[Vector3i] = [Vector3i(50, 0, 3), Vector3i(0, 1, -4), Vector3i(400, 2, 9)]
	var same: Array[Vector3i] = [Vector3i(10, 5, 1), Vector3i(10, 5, 1), Vector3i(10, 5, 1)]
	if SelectionArrange.organize(row, same, SelectionArrange.Axis.Z) != ([Vector3i(50, 1, 3), Vector3i(20, 1, 3), Vector3i(80, 1, 3)] as Array[Vector3i]):
		push_error("A row stays a row, in order, with even gaps: %s" % [SelectionArrange.organize(row, same, SelectionArrange.Axis.Z)])
		failed = 1
	return failed


func _test_align_leaves_other_axes() -> int:
	var positions: Array[Vector3i] = [Vector3i(4, 9, 1), Vector3i(1, 3, 8)]
	var aligned: Array[Vector3i] = SelectionArrange.align_positions(positions, SelectionArrange.Axis.X)
	if aligned[0].y != 9 or aligned[0].z != 1 or aligned[1].y != 3 or aligned[1].z != 8:
		push_error("Align must leave the other axes unchanged")
		return 1
	return 0


func _test_align_short_selection_is_unchanged() -> int:
	var positions: Array[Vector3i] = [Vector3i(2, 2, 2)]
	var aligned: Array[Vector3i] = SelectionArrange.align_positions(positions, SelectionArrange.Axis.Y)
	if aligned != positions:
		push_error("Align of a single area must leave it in place")
		return 1
	return 0


func _test_distribute_spaces_between_endpoints() -> int:
	var positions: Array[Vector3i] = [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(2, 0, 0), Vector3i(9, 0, 0)]
	var distributed: Array[Vector3i] = SelectionArrange.distribute_positions(positions, SelectionArrange.Axis.X)
	var expected: Array[Vector3i] = [Vector3i(0, 0, 0), Vector3i(3, 0, 0), Vector3i(6, 0, 0), Vector3i(9, 0, 0)]
	if distributed != expected:
		push_error("Distribute X must keep endpoints and space the interior. Got %s" % [distributed])
		return 1
	return 0


func _test_distribute_preserves_input_order_and_other_axes() -> int:
	var positions: Array[Vector3i] = [Vector3i(100, 1, 4), Vector3i(0, 2, 5), Vector3i(40, 3, 6)]
	var distributed: Array[Vector3i] = SelectionArrange.plan_positions(SelectionArrange.ACTION_DISTRIBUTE, positions, SelectionArrange.Axis.X)
	var expected: Array[Vector3i] = [Vector3i(100, 1, 4), Vector3i(0, 2, 5), Vector3i(50, 3, 6)]
	if distributed != expected:
		push_error("Distribute must write results back in selection order. Got %s" % [distributed])
		return 1
	return 0


func _test_distribute_ties_keep_earlier_index_first() -> int:
	var positions: Array[Vector3i] = [Vector3i(5, 0, 0), Vector3i(5, 1, 0), Vector3i(1, 2, 0)]
	var distributed: Array[Vector3i] = SelectionArrange.distribute_positions(positions, SelectionArrange.Axis.X)
	var expected: Array[Vector3i] = [Vector3i(3, 0, 0), Vector3i(5, 1, 0), Vector3i(1, 2, 0)]
	if distributed != expected:
		push_error("Equal axis values must keep the earlier selection index first. Got %s" % [distributed])
		return 1
	return 0


func _test_distribute_zero_span_and_short_selection() -> int:
	var stacked: Array[Vector3i] = [Vector3i(4, 0, 0), Vector3i(4, 1, 0), Vector3i(4, 2, 0)]
	if SelectionArrange.distribute_positions(stacked, SelectionArrange.Axis.X) != stacked:
		push_error("Distribute with no span must leave positions unchanged")
		return 1
	var pair: Array[Vector3i] = [Vector3i(0, 0, 0), Vector3i(8, 0, 0)]
	if SelectionArrange.distribute_positions(pair, SelectionArrange.Axis.Z) != pair:
		push_error("Distribute needs at least 3 areas")
		return 1
	return 0


func _test_negative_axis_values() -> int:
	var positions: Array[Vector3i] = [Vector3i(0, -10, 0), Vector3i(0, 0, 0), Vector3i(0, 10, 0)]
	var distributed: Array[Vector3i] = SelectionArrange.distribute_positions(positions, SelectionArrange.Axis.Y)
	if distributed != positions:
		push_error("Already even negative span must stay put. Got %s" % [distributed])
		return 1
	var aligned: Array[Vector3i] = SelectionArrange.align_positions(positions, SelectionArrange.Axis.Y)
	if aligned[0].y != -10 or aligned[1].y != -10 or aligned[2].y != -10:
		push_error("Align must use the lowest value when coordinates are negative")
		return 1
	return 0


func _test_quick_menu_scene_has_hidden_arrange_button() -> int:
	var packed: PackedScene = load(QUICK_MENU_SCENE)
	var state: SceneState = packed.get_state()
	for index in range(state.get_node_count()):
		if str(state.get_node_name(index)) != "Arrange":
			continue
		var visible_hidden := false
		var has_arrange_script := false
		var tooltip_ok := false
		for property_index in range(state.get_node_property_count(index)):
			var property_name := str(state.get_node_property_name(index, property_index))
			var property_value: Variant = state.get_node_property_value(index, property_index)
			if property_name == "visible" and bool(property_value) == false:
				visible_hidden = true
			if property_name == "tooltip_text" and str(property_value) == "Arrange":
				tooltip_ok = true
			if property_name == "script":
				var script_path := ""
				if property_value is Script:
					script_path = (property_value as Script).resource_path
				elif property_value is Resource:
					script_path = (property_value as Resource).resource_path
				has_arrange_script = script_path.ends_with("ArrangeDropDown.gd")
		if not visible_hidden or not has_arrange_script or not tooltip_ok:
			push_error("Quick menu Arrange button must be hidden, scripted, and labeled Arrange")
			return 1
		return 0
	push_error("Quick menu is missing the Arrange button")
	return 1


func _test_quick_menu_icons_have_tooltips() -> int:
	var packed: PackedScene = load(QUICK_MENU_SCENE)
	var state: SceneState = packed.get_state()
	var missing: PackedStringArray = []
	for index in range(state.get_node_count()):
		var node_path := str(state.get_node_path(index))
		if not node_path.begins_with("WindowPanel/WindowMargin/WindowInternals/ToolbarGrid/"):
			continue
		if str(state.get_node_type(index)) != "TextureButton":
			continue
		var tooltip := ""
		for property_index in range(state.get_node_property_count(index)):
			if str(state.get_node_property_name(index, property_index)) == "tooltip_text":
				tooltip = str(state.get_node_property_value(index, property_index)).strip_edges()
		if tooltip.is_empty():
			missing.append(str(state.get_node_name(index)))
	if not missing.is_empty():
		push_error("Quick menu icons missing tooltips: %s" % ", ".join(missing))
		return 1
	return 0


func _test_quick_menu_script_compiles() -> int:
	var menu_script: Script = load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd")
	if menu_script == null or not menu_script.can_instantiate():
		push_error("Quick menu script must compile with the Arrange action")
		return 1
	return 0


func _test_arrange_dropdown_actions() -> int:
	var dropdown_script: Script = load("res://BrainVisualizer/UI/Windows/QuickMenu/ArrangeDropDown.gd")
	if dropdown_script == null or not dropdown_script.can_instantiate():
		push_error("Arrange dropdown script must compile")
		return 1
	var dropdown: ArrangeDropDown = dropdown_script.new() as ArrangeDropDown
	root.add_child(dropdown)
	var received: Array[String] = []
	dropdown.arrange_requested.connect(func(action: StringName, axis: int) -> void:
		received.append("%s:%d" % [String(action), axis])
	)
	var align_x: Button = dropdown.get_axis_button(SelectionArrange.ACTION_ALIGN, SelectionArrange.Axis.X)
	var distribute_z: Button = dropdown.get_axis_button(SelectionArrange.ACTION_DISTRIBUTE, SelectionArrange.Axis.Z)
	if align_x == null or align_x.text != "X" or distribute_z == null or distribute_z.text != "Z":
		push_error("Arrange menu must offer Align and Distribute on X, Y, and Z")
		dropdown.queue_free()
		return 1
	if align_x.tooltip_text != "Align to the lowest X":
		push_error("Align X must describe snapping to the lowest X")
		dropdown.queue_free()
		return 1
	if distribute_z.tooltip_text != "Distribute evenly on Z":
		push_error("Distribute Z must describe even spacing on Z")
		dropdown.queue_free()
		return 1
	dropdown.set_action_availability(true, false)
	if not distribute_z.disabled or distribute_z.tooltip_text != "Select at least 3 areas to distribute them":
		push_error("Distribute must stay disabled until 3 areas are selected")
		dropdown.queue_free()
		return 1
	if float(dropdown_script.MENU_HOVER_OPEN_DELAY_SEC) < 0.25:
		push_error("Arrange must wait for a brief hover pause before opening")
		dropdown.queue_free()
		return 1
	if bool(dropdown_script.should_open_menu_after_hover_pause(false, true, 0.05)):
		push_error("A passing drag must not open Arrange")
		dropdown.queue_free()
		return 1
	if not bool(dropdown_script.should_open_menu_after_hover_pause(false, true, float(dropdown_script.MENU_HOVER_OPEN_DELAY_SEC))):
		push_error("A paused pointer must open Arrange")
		dropdown.queue_free()
		return 1
	dropdown.disabled = true
	dropdown._open_menu_from_pointer()
	if dropdown.is_menu_open():
		push_error("A disabled Arrange button must not open its menu")
		dropdown.queue_free()
		return 1
	dropdown.disabled = false
	align_x.pressed.emit()
	if received.size() != 1 or received[0] != "align:0":
		push_error("Align X must emit the align action on axis 0")
		dropdown.queue_free()
		return 1
	dropdown.queue_free()
	return 0


func _test_quick_menu_never_covers_the_click() -> int:
	var menu: Script = load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd")
	var room := Rect2(0, 31, 1920, 1018)
	var size := Vector2(244, 100)
	for x in range(0, 1921, 60):
		for y in range(31, 1050, 7):
			var at: Vector2 = menu.call("place_near", Vector2(x, y), size, room)
			if Rect2(at, size).has_point(Vector2(x, y)) or not room.encloses(Rect2(at, size)):
				push_error("The quick menu opens at %s for a click at %s" % [at, Vector2(x, y)])
				return 1
	# Between the side panels, and beside a window that is already open there.
	var view := Rect2(260, 31, 1240, 1018)
	var open: Array[Rect2] = [Rect2(300, 40, 400, 600)]
	for wanted: Vector2 in [Vector2(0, 0), Vector2(320, 60), Vector2(600, 500), Vector2(1900, 1000)]:
		var place := Rect2(WindowPlacement.free_place(size, view, open, wanted, 8.0), size)
		if not view.encloses(place) or place.intersects(open[0]):
			push_error("A window that wanted %s opened at %s" % [wanted, place])
			return 1
	var kept := WindowPlacement.free_place(size, view, open, Vector2(900, 300), 8.0)
	if kept != Vector2(900, 300):
		push_error("A free place was not kept: %s" % kept)
		return 1
	# No free place: still over the view, and as little on top as possible.
	open = [Rect2(260, 31, 1100, 1018)]
	var tight := Rect2(WindowPlacement.free_place(size, view, open, Vector2(500, 300), 8.0), size)
	if not view.encloses(tight) or tight.position.x != 1500 - size.x:
		push_error("Without a free place the window opened at %s" % tight)
		return 1
	# A window that may shrink is tried at its full size first and never below its least.
	var sizes := WindowPlacement.smaller_sizes(Vector2(400, 640), Vector2(320, 280))
	if sizes[0] != Vector2(400, 640) or sizes[-1] != Vector2(320, 280):
		push_error("The sizes to try run from %s to %s" % [sizes[0], sizes[-1]])
		return 1
	if WindowPlacement.covered(Rect2(0, 0, 10, 10), [Rect2(5, 5, 10, 10), Rect2(50, 0, 10, 10)]) != 25.0:
		push_error("The covered part is wrong")
		return 1
	return 0
