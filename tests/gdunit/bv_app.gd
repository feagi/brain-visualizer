extends GdUnitTestSuite
## Base of the suites that use the whole app: starts it once, with a brain from the FEAGI at FEAGI_API_URL, and drives it with keys and mouse.
const LOAD_SECONDS := 40.0

var runner: GdUnitSceneRunner


func before() -> void:
	runner = scene_runner("res://BrainVisualizer/BrainVisualizer.tscn")
	get_tree().root.gui_embed_subwindows = true # menus get keys too, whatever window the desktop has in front
	get_tree().root.size = Vector2i(1600, 900)
	var waited := 0.0
	while waited < LOAD_SECONDS and not (FeagiCore.can_interact_with_feagi() and BV.UI != null and BV.UI.top_bar != null and not areas().is_empty()):
		await wait(0.25)
		waited += 0.25
	await wait(1.5) # the first view is framed


func after() -> void:
	runner = null


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func areas() -> Array:
	return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()


func area_of_kind(kind: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> AbstractCorticalArea:
	for area: AbstractCorticalArea in areas():
		if area.cortical_type == kind:
			return area
	return null


func windows() -> Array[Node]:
	return BV.WM.get_children()


func press(key: Key, shift := false, ctrl := false) -> void:
	for down: bool in [true, false]: # gdUnit's own key press keeps Shift held for the next key
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.shift_pressed = shift
		event.ctrl_pressed = ctrl
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	await wait(0.15)


func type_text(text: String) -> void:
	for i in text.length():
		for down: bool in [true, false]:
			var event := InputEventKey.new()
			event.unicode = text.unicode_at(i) if down else 0
			event.keycode = OS.find_keycode_from_string(text[i].to_upper())
			event.pressed = down
			Input.parse_input_event(event)
	Input.flush_buffered_events()
	await wait(0.15)


func click(control: Control) -> void:
	runner.set_mouse_position(control.get_global_rect().get_center())
	await runner.await_input_processed()
	runner.simulate_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	await runner.await_input_processed()
	await wait(0.15)


func button_with_text(root: Node, text: String) -> Button:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.text.strip_edges() == text and button.is_visible_in_tree():
			return button
	return null
