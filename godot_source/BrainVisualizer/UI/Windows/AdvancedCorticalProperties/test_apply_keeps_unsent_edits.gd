extends "res://tests/support/FakeFeagiTest.gd"
## Applying one section of Advanced Cortical Properties sends and clears only that section. Edits waiting in
## other sections stay in their fields and are sent by their own Apply.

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


func _press(button: Button) -> void:
	feagi.clear()
	button.pressed.emit()
	await settle()


func _sent(method_path: String) -> Array:
	return feagi.bodies("PUT", method_path)


func _other_section_kept() -> void:
	await _open([add_area(&"cAAAAAAA1", "One")])
	var w := _window
	check("opened with every Apply off", w._button_firing_send.disabled and w._button_pspp_send.disabled and w._button_summary_send.disabled)
	_type(w._line_Fire_Threshold, "57")
	_type(w._line_PSP_Max, "321")
	await _press(w._button_pspp_send)
	check("PSP Apply sends its own value only", _sent(PUT).size() == 1 and _sent(PUT)[0].has("neuron_post_synaptic_potential_max") and not _sent(PUT)[0].has("neuron_fire_threshold"), feagi.writes())
	check("unsent threshold stays in its field", w._line_Fire_Threshold.current_float == 57.0, w._line_Fire_Threshold.text)
	check("sent section's Apply is off, the unsent one stays on", w._button_pspp_send.disabled and not w._button_firing_send.disabled)
	await _press(w._button_firing_send)
	check("firing Apply then sends the threshold", _sent(PUT).size() == 1 and _sent(PUT)[0].get("neuron_fire_threshold") == 57.0, feagi.writes())
	check("firing Apply is off once sent", w._button_firing_send.disabled)
	await _close()


func _summary_apply_keeps_firing() -> void:
	await _open([add_area(&"cAAAAAAA2", "Two")])
	var w := _window
	_type(w._line_Fire_Threshold, "58")
	_type(w._line_cortical_name, "Renamed")
	await _press(w._button_summary_send)
	check("Summary Apply sends the name only", _sent(PUT).size() == 1 and _sent(PUT)[0].get("cortical_name") == "Renamed" and not _sent(PUT)[0].has("neuron_fire_threshold"), feagi.writes())
	await _press(w._button_firing_send)
	check("threshold survives a Summary Apply", _sent(PUT).size() == 1 and _sent(PUT)[0].get("neuron_fire_threshold") == 58.0, feagi.writes())
	await _close()


func _typed_while_in_flight() -> void:
	await _open([add_area(&"cAAAAAAA3", "Three")])
	var w := _window
	_type(w._line_PSP_Max, "400")
	feagi.delay = 0.8
	feagi.clear()
	w._button_pspp_send.pressed.emit()
	await get_tree().create_timer(0.25).timeout
	_type(w._line_PSP_Max, "500")
	_type(w._line_cortical_name, "Half typed", false)
	await settle()
	feagi.delay = 0.05
	check("value retyped in flight stays", w._line_PSP_Max.current_float == 500.0, w._line_PSP_Max.text)
	check("its Apply stays on", not w._button_pspp_send.disabled)
	check("half typed name stays", w._line_cortical_name.text == "Half typed", w._line_cortical_name.text)
	await _press(w._button_pspp_send)
	check("Apply then sends the retyped value", _sent(PUT).size() == 1 and _sent(PUT)[0].get("neuron_post_synaptic_potential_max") == 500.0, feagi.writes())
	await _close()


func _several_areas() -> void:
	await _open([add_area(&"cAAAAAAA4", "Four"), add_area(&"cAAAAAAA5", "Five")])
	var w := _window
	_type(w._line_Fire_Threshold, "61")
	_type(w._line_PSP_Max, "77")
	await _press(w._button_pspp_send)
	check("several areas: unsent threshold stays", w._line_Fire_Threshold.current_float == 61.0, w._line_Fire_Threshold.text)
	await _press(w._button_firing_send)
	var sent: Array = _sent(MULTI_PUT)
	check("several areas: firing Apply sends it to both", sent.size() == 1 and sent[0].get("neuron_fire_threshold") == 61.0 and (sent[0].get("cortical_id_list", []) as Array).size() == 2, feagi.writes())
	check("several areas: firing Apply is off once sent", w._button_firing_send.disabled)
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
	check("segmented vision: all nine segments found", w._is_isvi_segment and w._isvi_all_segments.size() == 9, w._isvi_all_segments.size())

	# Move the group, and leave that unsent while applying the firing section
	_type(w._line_Fire_Threshold, "63")
	var moved: Vector3i = center.coordinates_3D + Vector3i(0, 0, 5)
	w._vector_position.current_vector = moved
	w._vector_position.user_updated_vector.emit(moved)
	await settle()
	await _press(w._button_firing_send)
	var sent: Dictionary = _by_area(_sent(PUT))
	check("segmented vision: firing Apply reaches all nine", sent.size() == 9, sent.size())
	check("segmented vision: it sends the threshold, not the unsent move", sent.values().all(func(body: Dictionary) -> bool: return body.get("neuron_fire_threshold") == 63.0 and not body.has("coordinates_3d")), feagi.writes().slice(0, 2))
	check("segmented vision: the move is still pending", w._vector_position.current_vector == moved and not w._button_summary_send.disabled, w._vector_position.current_vector)

	_type(w._line_Fire_Threshold, "64")
	await _press(w._button_summary_send)
	sent = _by_area(_sent(PUT))
	var z_values: Array = sent.values().map(func(body: Dictionary) -> Variant: return body.get("coordinates_3d", {}).get("z"))
	check("segmented vision: Summary Apply moves all nine", sent.size() == 9 and z_values.all(func(z: Variant) -> bool: return z == 5.0), z_values)
	check("segmented vision: unsent threshold survives it", w._line_Fire_Threshold.current_float == 64.0 and not w._button_firing_send.disabled, w._line_Fire_Threshold.text)
	check("segmented vision: Summary Apply is off once sent", w._button_summary_send.disabled)

	# A new size for the centre segment is sent with the new positions, not replaced by them
	var size: Vector3i = Vector3i(16, 16, 1)
	w._vector_dimensions_spin.current_vector = size
	w._vector_dimensions_spin.user_updated_vector.emit(size)
	await settle()
	await _press(w._button_summary_send)
	sent = _by_area(_sent(PUT))
	var center_body: Dictionary = sent.get(String(center.cortical_ID), {})
	check("segmented vision: centre segment's new size is sent", center_body.has("cortical_dimensions"), center_body)
	check("segmented vision: other segments keep their size", sent.values().filter(func(body: Dictionary) -> bool: return body.has("cortical_dimensions")).size() == 1, feagi.writes().slice(0, 2))
	await _close()


func _unit_index() -> void:
	var area: AbstractCorticalArea = _add_input_area("iimg", 0, "Camera", Vector3i.ZERO)
	await _open([area])
	var w := _window
	_type(w._line_Fire_Threshold, "65")
	_type(w._line_cortical_name, "Camera two")
	w._line_unit_id.value = 2
	feagi.clear()
	w._button_summary_send.pressed.emit()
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
	check("unit index: unsent threshold survives", w._line_Fire_Threshold.current_float == 65.0 and not w._button_firing_send.disabled, w._line_Fire_Threshold.text)
	await _close()


## The warning is the question that lets Apply forget memories, so it has to stay with a kept edit.
func _temporal_depth_warning_stays() -> void:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	cache.FEAGI_add_memory_cortical_area(&"mAAAAAAA1", "Memory", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, root)
	feagi.area_properties["mAAAAAAA1"] = {"cortical_group": "MEMORY"}
	await _open([cache.available_cortical_areas[&"mAAAAAAA1"]])
	var w := _window
	_type(w._line_temporal_depth, "4")
	check("temporal depth: warns", w._temporal_depth_warning.visible)
	_type(w._line_cortical_name, "Memory two")
	await _press(w._button_summary_send)
	check("temporal depth: unsent value and its warning survive a Summary Apply", w._line_temporal_depth.text == "4" and w._temporal_depth_warning.visible, w._line_temporal_depth.text)
	await _press(w._button_memory_send)
	check("temporal depth: its Apply lets FEAGI forget", _sent(PUT).size() == 1 and _sent(PUT)[0].get("temporal_depth") == 4.0 and _sent(PUT)[0].get("forget_memories") == true, feagi.writes())
	await _close()
