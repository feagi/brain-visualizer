extends "res://tests/support/FakeFeagiTest.gd"
## Sending one section of Advanced Cortical Properties sends and clears only that section. Edits waiting in
## other sections stay in their fields and are sent by their own Apply. The window sends edits by itself, so a
## test that needs one to wait holds the queue back (see [method _hold]).

const MULTI_PUT := "/v1/cortical_area/multi/cortical_area"
const PUT := "/v1/cortical_area/cortical_area"

var _window: AdvancedCorticalProperties


func _ready() -> void:
	if await boot():
		await _other_section_kept()
		await _summary_apply_keeps_firing()
		await _typed_while_in_flight()
		await _several_areas()
		await _segmented_vision()
		await _unit_index()
		await _temporal_depth_warning_stays()
		await _waiting_depth()
		await _applied_depth()
	get_tree().quit(exit_code())


func _open(areas: Array[AbstractCorticalArea]) -> void:
	BV.WM.spawn_adv_cortical_properties(areas)
	await settle()
	_window = window_of(AdvancedCorticalProperties.WINDOW_NAME)
	feagi.clear()


func _close() -> void:
	_window.close_window()
	await settle()


## Types into a field. [param confirm] also presses Enter.
func _type(field: LineEdit, text: String, confirm: bool = true) -> void:
	field.text = text
	field.text_changed.emit(text)
	if confirm:
		field.text_submitted.emit(text)


## Keeps what was entered so far from being sent by itself, as when the user is not done yet.
func _hold() -> void:
	_window.edits._apply_timer.stop()
	_window.edits._to_apply.clear()


func _waiting(button: Button) -> bool:
	return _window.edits.has_unsent_edits(button)


func _press(button: Button) -> void:
	feagi.clear()
	button.pressed.emit()
	await settle()


func _sent(method_path: String) -> Array:
	return feagi.bodies("PUT", method_path)


func _other_section_kept() -> void:
	await _open([add_area(&"cAAAAAAA1", "One")])
	var w := _window
	check("opened with no Apply shown", not w.firing.button_firing_send.visible and not w.psp.button_pspp_send.visible and not w.summary.button_summary_send.visible)
	_type(w.firing.line_Fire_Threshold, "57")
	_hold()
	_type(w.psp.line_PSP_Max, "321")
	await _press(w.psp.button_pspp_send)
	check("PSP Apply sends its own value only", _sent(PUT).size() == 1 and _sent(PUT)[0].has("neuron_post_synaptic_potential_max") and not _sent(PUT)[0].has("neuron_fire_threshold"), feagi.writes())
	check("unsent threshold stays in its field", w.firing.line_Fire_Threshold.current_float == 57.0, w.firing.line_Fire_Threshold.text)
	check("the sent section has nothing waiting, the unsent one still does", not _waiting(w.psp.button_pspp_send) and _waiting(w.firing.button_firing_send))
	await _press(w.firing.button_firing_send)
	check("firing Apply then sends the threshold", _sent(PUT).size() == 1 and _sent(PUT)[0].get("neuron_fire_threshold") == 57.0, feagi.writes())
	check("firing has nothing waiting once sent", not _waiting(w.firing.button_firing_send))
	await _close()


func _summary_apply_keeps_firing() -> void:
	await _open([add_area(&"cAAAAAAA2", "Two")])
	var w := _window
	_type(w.firing.line_Fire_Threshold, "58")
	_hold()
	_type(w.summary.line_cortical_name, "Renamed")
	await _press(w.summary.button_summary_send)
	check("Summary Apply sends the name only", _sent(PUT).size() == 1 and _sent(PUT)[0].get("cortical_name") == "Renamed" and not _sent(PUT)[0].has("neuron_fire_threshold"), feagi.writes())
	await _press(w.firing.button_firing_send)
	check("threshold survives a Summary Apply", _sent(PUT).size() == 1 and _sent(PUT)[0].get("neuron_fire_threshold") == 58.0, feagi.writes())
	await _close()


func _typed_while_in_flight() -> void:
	await _open([add_area(&"cAAAAAAA3", "Three")])
	var w := _window
	_type(w.psp.line_PSP_Max, "400")
	feagi.delay = 0.8
	feagi.clear()
	w.psp.button_pspp_send.pressed.emit()
	await get_tree().create_timer(0.25).timeout
	_type(w.psp.line_PSP_Max, "500")
	w.summary.line_cortical_name.grab_focus()
	_type(w.summary.line_cortical_name, "Half typed", false)
	await settle()
	feagi.delay = 0.05
	check("value retyped in flight stays", w.psp.line_PSP_Max.current_float == 500.0, w.psp.line_PSP_Max.text)
	var values: Array = _sent(PUT).map(func(body: Dictionary) -> Variant: return body.get("neuron_post_synaptic_potential_max"))
	check("the retyped value is sent after the first", values == [400.0, 500.0], feagi.writes())
	check("nothing is left waiting", not _waiting(w.psp.button_pspp_send))
	check("half typed name stays", w.summary.line_cortical_name.text == "Half typed", w.summary.line_cortical_name.text)
	await _close()


func _several_areas() -> void:
	await _open([add_area(&"cAAAAAAA4", "Four"), add_area(&"cAAAAAAA5", "Five")])
	var w := _window
	_type(w.firing.line_Fire_Threshold, "61")
	_hold()
	_type(w.psp.line_PSP_Max, "77")
	await _press(w.psp.button_pspp_send)
	check("several areas: unsent threshold stays", w.firing.line_Fire_Threshold.current_float == 61.0, w.firing.line_Fire_Threshold.text)
	await _press(w.firing.button_firing_send)
	var sent: Array = _sent(MULTI_PUT)
	check("several areas: firing Apply sends it to both", sent.size() == 1 and sent[0].get("neuron_fire_threshold") == 61.0 and (sent[0].get("cortical_id_list", []) as Array).size() == 2, feagi.writes())
	check("several areas: firing has nothing waiting once sent", not _waiting(w.firing.button_firing_send))
	await _close()


func _io_id(subtype: String, subunit: int, unit: int) -> StringName:
	var raw: PackedByteArray = subtype.to_ascii_buffer()
	raw.append_array([subunit << 4, 0, unit, 0])
	return StringName(Marshalls.raw_to_base64(raw))


func _add_input_area(subtype: String, subunit: int, area_name: StringName, position_3d: Vector3i) -> AbstractCorticalArea:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	var id: StringName = _io_id(subtype, subunit, 0)
	cache.FEAGI_add_input_cortical_area_without_template(id, area_name, position_3d, Vector3i(8, 8, 1), false, Vector2i.ZERO)
	var record: Dictionary = {"cortical_group": "IPU", "cortical_dimensions": [8, 8, 1], "cortical_subtype": subtype, "unit_id": 0, "subunit_id": subunit}
	feagi.area_properties[String(id)] = record
	var area: AbstractCorticalArea = cache.available_cortical_areas[id]
	area.FEAGI_apply_detail_dictionary({"cortical_subtype": subtype, "unit_id": 0, "subunit_id": subunit})
	return area


func _by_area(sent: Array) -> Dictionary:
	var out: Dictionary = {}
	for body: Dictionary in sent:
		out[body["cortical_id"]] = body
	return out


func _segmented_vision() -> void:
	var segments: Array[AbstractCorticalArea] = []
	for subunit in 9:
		segments.append(_add_input_area("isvi", subunit, "Vision %d" % subunit, Vector3i(subunit * 10, 0, 0)))
	var center: AbstractCorticalArea = segments[4]
	await _open([center])
	var w := _window
	check("segmented vision: all nine segments found", w.vision.is_isvi_segment and w.vision.isvi_all_segments.size() == 9, w.vision.isvi_all_segments.size())

	# Move the group, and leave that unsent while applying the firing section
	_type(w.firing.line_Fire_Threshold, "63")
	var moved: Vector3i = center.coordinates_3D + Vector3i(0, 0, 5)
	w.summary.vector_position.current_vector = moved
	w.summary.vector_position.user_updated_vector.emit(moved)
	_hold()
	await settle()
	await _press(w.firing.button_firing_send)
	var sent: Dictionary = _by_area(_sent(PUT))
	check("segmented vision: firing Apply reaches all nine", sent.size() == 9, sent.size())
	check("segmented vision: it sends the threshold, not the unsent move", sent.values().all(func(body: Dictionary) -> bool: return body.get("neuron_fire_threshold") == 63.0 and not body.has("coordinates_3d")), feagi.writes().slice(0, 2))
	check("segmented vision: the move is still pending", w.summary.vector_position.current_vector == moved and _waiting(w.summary.button_summary_send), w.summary.vector_position.current_vector)

	_type(w.firing.line_Fire_Threshold, "64")
	_hold()
	await _press(w.summary.button_summary_send)
	sent = _by_area(_sent(PUT))
	var z_values: Array = sent.values().map(func(body: Dictionary) -> Variant: return body.get("coordinates_3d", {}).get("z"))
	check("segmented vision: Summary Apply moves all nine", sent.size() == 9 and z_values.all(func(z: Variant) -> bool: return z == 5.0), z_values)
	check("segmented vision: unsent threshold survives it", w.firing.line_Fire_Threshold.current_float == 64.0 and _waiting(w.firing.button_firing_send), w.firing.line_Fire_Threshold.text)
	check("segmented vision: Summary has nothing waiting once sent", not _waiting(w.summary.button_summary_send))

	# A new size for the centre segment is sent with the new positions, not replaced by them
	var size: Vector3i = Vector3i(16, 16, 1)
	w.summary.vector_dimensions_spin.current_vector = size
	w.summary.vector_dimensions_spin.user_updated_vector.emit(size)
	await settle()
	await _press(w.summary.button_summary_send)
	sent = _by_area(_sent(PUT))
	var center_body: Dictionary = sent.get(String(center.cortical_ID), {})
	check("segmented vision: centre segment's new size is sent", center_body.has("cortical_dimensions"), center_body)
	check("segmented vision: other segments keep their size", sent.values().filter(func(body: Dictionary) -> bool: return body.has("cortical_dimensions")).size() == 1, feagi.writes().slice(0, 2))
	await _close()


func _unit_index() -> void:
	var area: AbstractCorticalArea = _add_input_area("iimg", 0, "Camera", Vector3i.ZERO)
	await _open([area])
	var w := _window
	_type(w.firing.line_Fire_Threshold, "65")
	_hold()
	_type(w.summary.line_cortical_name, "Camera two")
	w.summary.line_unit_id.value = 2
	feagi.clear()
	w.summary.button_summary_send.pressed.emit()
	await settle()
	var popup: Variant = null
	for window in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is WindowConfigurablePopup:
			popup = window
	check("unit index: asks before changing it", popup != null)
	if popup == null:
		return
	popup._press_button_with_text("Apply")
	await settle()
	var single: Array = _sent(PUT)
	check("unit index: the group gets the new index", _sent(MULTI_PUT).size() == 1 and _sent(MULTI_PUT)[0].get("group_id") == 2.0, feagi.writes())
	check("unit index: the rest goes to the same area", single.size() == 1 and single[0].get("cortical_id") == String(area.cortical_ID) and single[0].get("cortical_name") == "Camera two", feagi.writes())
	check("unit index: unsent threshold survives", w.firing.line_Fire_Threshold.current_float == 65.0 and _waiting(w.firing.button_firing_send), w.firing.line_Fire_Threshold.text)
	await _close()


## The warning is the question that lets Apply forget memories, so it has to stay with a kept edit.
func _temporal_depth_warning_stays() -> void:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	cache.FEAGI_add_memory_cortical_area(&"mAAAAAAA1", "Memory", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, root)
	feagi.area_properties["mAAAAAAA1"] = {"cortical_group": "MEMORY"}
	await _open([cache.available_cortical_areas[&"mAAAAAAA1"]])
	var w := _window
	_type(w.memory.line_temporal_depth, "4")
	check("temporal depth: warns", w.memory._temporal_depth_warning.visible)
	await get_tree().create_timer(1.2).timeout
	await settle()
	check("temporal depth: not sent by itself, its Apply shows", _sent(PUT).is_empty() and w.memory.button_memory_send.visible, feagi.writes())
	_type(w.summary.line_cortical_name, "Memory two")
	await _press(w.summary.button_summary_send)
	check("temporal depth: unsent value and its warning survive a Summary Apply", w.memory.line_temporal_depth.text == "4" and w.memory._temporal_depth_warning.visible, w.memory.line_temporal_depth.text)
	await _press(w.memory.button_memory_send)
	check("temporal depth: its Apply lets FEAGI forget", _sent(PUT).size() == 1 and _sent(PUT)[0].get("temporal_depth") == 4.0 and _sent(PUT)[0].get("forget_memories") == true, feagi.writes())
	await _close()


## A depth that waits for its Apply stays usable and is not lost without a question.
func _waiting_depth() -> void:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	cache.FEAGI_add_memory_cortical_area(&"mAAAAAAA2", "Memory three", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, root)
	feagi.area_properties["mAAAAAAA2"] = {"cortical_group": "MEMORY"}
	await _open([cache.available_cortical_areas[&"mAAAAAAA2"]])
	var w := _window
	_type(w.memory.line_temporal_depth, "4")
	await get_tree().create_timer(1.2).timeout
	await settle()
	check("waiting depth: the window has unsaved changes", w.has_unsaved_changes())
	check("waiting depth: not being edited, so the window still refreshes", not w.edits.is_being_edited())
	w.refresh_all_relevant()
	check("waiting depth: survives a refresh", w.memory.line_temporal_depth.text == "4", w.memory.line_temporal_depth.text)
	feagi.clear()
	_type(w.memory.line_longterm_memory_threshold, "7")
	await get_tree().create_timer(1.2).timeout
	await settle()
	check("waiting depth: the other memory field is sent without it", _sent(PUT).size() == 1 and not _sent(PUT)[0].has("temporal_depth"), feagi.writes())
	check("waiting depth: its Apply is still shown and enabled", w.memory.button_memory_send.visible and not w.memory.button_memory_send.disabled)
	w.request_close_window()
	await settle()
	check("waiting depth: closing asks first", is_instance_valid(w) and w.visible and BV.WM.has_open_popup())
	BV.WM.spawn_adv_cortical_properties([add_area(&"cAAAAAAA9", "Other")] as Array[AbstractCorticalArea])
	await settle()
	check("waiting depth: another area asks first", window_of(AdvancedCorticalProperties.WINDOW_NAME) == w)
	await _press(w.memory.button_memory_send)
	check("waiting depth: its Apply sends it", _sent(PUT).size() == 1 and _sent(PUT)[0].get("temporal_depth") == 4.0, feagi.writes())
	check("waiting depth: nothing unsaved afterwards", not w.has_unsaved_changes())
	await _close()


## An applied depth is not asked about while FEAGI has it; a refused one waits again.
func _applied_depth() -> void:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	cache.FEAGI_add_memory_cortical_area(&"mAAAAAAA3", "Memory four", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, root)
	feagi.area_properties["mAAAAAAA3"] = {"cortical_group": "MEMORY"}
	await _open([cache.available_cortical_areas[&"mAAAAAAA3"]])
	var w := _window
	feagi.delay = 0.6
	feagi.failing["PUT " + PUT] = 500
	_type(w.memory.line_temporal_depth, "4")
	await get_tree().create_timer(1.2).timeout
	feagi.clear()
	w.memory.button_memory_send.pressed.emit()
	check("applied depth: nothing to ask about before it is sent", not w.has_unsaved_changes())
	await get_tree().create_timer(0.4).timeout
	check("applied depth: nothing to ask about before the answer", w.edits.has_edits_on_the_way() and not w.has_unsaved_changes())
	await settle()
	check("refused depth: waits again", w.memory.line_temporal_depth.text == "4" and w.has_unsaved_changes(), w.memory.line_temporal_depth.text)
	check("refused depth: its Apply is shown and enabled", w.memory.button_memory_send.visible and not w.memory.button_memory_send.disabled)
	feagi.failing.erase("PUT " + PUT)
	await _press(w.memory.button_memory_send)
	check("applied depth: nothing left to ask about", not w.has_unsaved_changes())
	feagi.delay = 0.05
	feagi.clear()
	_type(w.memory.line_temporal_depth, "5")
	await get_tree().create_timer(1.2).timeout
	await settle()
	check("next depth: waits for Apply again", _sent(PUT).is_empty() and w.has_unsaved_changes() and w.memory.button_memory_send.visible, feagi.writes())
	await _close()
