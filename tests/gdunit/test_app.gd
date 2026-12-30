extends "res://tests_gdunit/bv_app.gd"
## The whole app, driven with keys and mouse.

func _add_panel() -> Window:
	var found := get_tree().root.find_children("*", "PopupPanel", true, false).filter(func(p: Node) -> bool: return p is AddPanel)
	return found[0] if not found.is_empty() else null


## What kept Shift+A from opening the Add window.
func _why_shut() -> String:
	var held := range(KEY_A, KEY_Z + 1).filter(func(key: int) -> bool: return Input.is_physical_key_pressed(key)).map(func(key: int) -> String: return OS.get_keycode_string(key))
	return "Shift+A did not open the Add window. Busy elsewhere: %s, keys held: %s, keyboard focus: %s, window in front: %s, FEAGI ready: %s" % [
		SelectionActions._is_working_elsewhere(), held, get_viewport().gui_get_focus_owner(), DisplayServer.window_is_focused(), FeagiCore.can_interact_with_feagi()]


func test_brain_is_loaded() -> void:
	assert_bool(FeagiCore.can_interact_with_feagi()).is_true()
	assert_int(areas().size()).is_greater(3)


func test_add_window_finds_an_input_by_an_everyday_word() -> void:
	await press(KEY_A, true)
	var panel := _add_panel()
	assert_object(panel).override_failure_message(_why_shut()).is_not_null()
	if panel == null:
		return
	assert_bool(panel.visible).override_failure_message(_why_shut()).is_true()
	await wait(1.0) # the kinds come from FEAGI
	await type_text("cam")
	var list: ItemList = panel.find_children("*", "ItemList", true, false)[0]
	assert_str(list.get_item_text(0)).contains("Simple Vision")
	await press(KEY_ESCAPE)
	assert_bool(panel.visible).is_false()


func test_add_window_again_and_again_stays_empty_at_the_start(fuzzer := Fuzzers.rangei(0, 1), fuzzer_iterations := 8) -> void:
	await press(KEY_A, true)
	var panel := _add_panel()
	assert_object(panel).override_failure_message(_why_shut()).is_not_null()
	if panel == null:
		return
	assert_str((panel.find_children("*", "LineEdit", true, false)[0] as LineEdit).text).is_empty()
	await type_text("xy")
	await press(KEY_ESCAPE)
	assert_bool(panel.visible).is_false()


@warning_ignore("unused_parameter")
func test_window_opens_and_closes_without_leftovers(opener: String, test_parameters := [
	["spawn_keybinds"], ["spawn_options"], ["spawn_guide"], ["spawn_genome_change_history"], ["spawn_create_morphology"],
	["spawn_manager_morphology"], ["spawn_create_modulator"], ["spawn_quick_connect"], ["spawn_developer_options"], ["spawn_cortical_view"],
	["spawn_brain_regions_view"], ["spawn_camera_animations"], ["spawn_ipu_opu_config"],
]) -> void:
	BV.WM.force_close_all_windows()
	await wait(0.2)
	var before_opening := get_tree().root.find_children("*", "BaseDraggableWindow", true, false).size()
	BV.WM.call(opener)
	await wait(0.5)
	assert_int(get_tree().root.find_children("*", "BaseDraggableWindow", true, false).size()).is_greater(before_opening)
	BV.WM.force_close_all_windows()
	await wait(0.3)
	assert_int(get_tree().root.find_children("*", "BaseDraggableWindow", true, false).size()).is_equal(before_opening)


func test_properties_of_every_area() -> void:
	for area: AbstractCorticalArea in areas().slice(0, 12):
		var one: Array[AbstractCorticalArea] = [area]
		BV.WM.spawn_adv_cortical_properties(one)
		await wait(0.12)
	assert_bool(FeagiCore.can_interact_with_feagi()).is_true()
	BV.WM.force_close_all_windows()


## Closing the program with unsaved changes asks first. If this ever breaks, the program ends here and the run fails.
func test_closing_with_unsaved_changes_asks() -> void:
	BV.WM.force_close_all_windows()
	BV.UI.genome_saver.unsaved = true
	runner.scene().notification(Node.NOTIFICATION_WM_CLOSE_REQUEST) # the order in which Godot does it
	get_tree().root.close_requested.emit()
	await wait(1.0)
	var cancel := button_with_text(get_tree().root, "Cancel")
	assert_object(cancel).is_not_null()
	assert_object(button_with_text(get_tree().root, "Don't save")).is_not_null()
	await click(cancel)
	await wait(0.5)
	assert_object(button_with_text(get_tree().root, "Don't save")).is_null()
	assert_bool(get_tree().root.is_inside_tree()).is_true()


func test_undo_and_redo_with_nothing_to_undo() -> void:
	for i in 5:
		await press(KEY_Z, false, true)
		await press(KEY_Y, false, true)
	assert_bool(FeagiCore.can_interact_with_feagi()).is_true()


## Clicking another area while a change of modulators is on its way must not leave a step of undo open for good.
func test_leaving_during_a_modulator_change_keeps_undo_working() -> void:
	var some := areas().filter(func(a: AbstractCorticalArea) -> bool: return a.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM)
	assert_int(some.size()).is_greater(1)
	var changed := 0
	for i in 6:
		var one: Array[AbstractCorticalArea] = [some[i % 2]]
		BV.WM.spawn_adv_cortical_properties(one)
		await wait(0.6)
		for panel in get_tree().root.find_children("*", "AdvancedCorticalProperties", true, false):
			var chips: MappingEditorModulatorChips = panel.modulators.modulator_chips()
			if chips._known.is_empty() or panel.is_queued_for_deletion():
				continue
			var id := String(chips._known.keys()[0])
			var had := id in chips.get_ids()
			for again in 2: # the second one comes while the first is being sent
				if had: chips.remove_id(id)
				else: chips.add_id(id)
				had = not had
			changed += 1
	assert_int(changed).is_greater_equal(6)
	await wait(2.0)
	assert_bool(FeagiCore.requests.changes.is_open()).is_false()


## Real clicks on the names in the menu bar.
@warning_ignore("unused_parameter")
func test_menu_opens_with_a_click_and_closes_with_escape(title: String, test_parameters := [["File"], ["Edit"], ["Add"], ["View"], ["Inspect"], ["Help"]]) -> void:
	BV.WM.force_close_all_windows()
	var button: Control = null
	for node: Control in BV.UI.top_bar.find_children("*", "MenuButton", true, false):
		if (node as MenuButton).text.strip_edges() == title:
			button = node
	assert_object(button).is_not_null()
	await click(button)
	var menu := (button as MenuButton).get_popup()
	assert_bool(menu.visible).is_true()
	assert_int(menu.item_count).is_greater(0)
	await press(KEY_ESCAPE)
	assert_bool(menu.visible).is_false()


## Random keys and clicks for a while. Nothing may break, and BV must still answer afterwards.
func test_random_input(fuzzer_key := Fuzzers.rangei(0, 15), fuzzer_x := Fuzzers.rangei(20, 1580), fuzzer_y := Fuzzers.rangei(60, 880), fuzzer_iterations := 60) -> void:
	var keys: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_T, KEY_B, KEY_F, KEY_L, KEY_R, KEY_HOME, KEY_ESCAPE, KEY_O, KEY_N, KEY_TAB, KEY_ESCAPE, KEY_SPACE, KEY_F1]
	await press(keys[fuzzer_key.next_value()])
	runner.set_mouse_position(Vector2(fuzzer_x.next_value(), fuzzer_y.next_value()))
	await runner.await_input_processed()
	runner.simulate_mouse_button_pressed(MOUSE_BUTTON_LEFT if randf() < 0.7 else MOUSE_BUTTON_RIGHT)
	await runner.await_input_processed()
	await press(KEY_ESCAPE)
	assert_object(BV.UI.top_bar).is_not_null()
