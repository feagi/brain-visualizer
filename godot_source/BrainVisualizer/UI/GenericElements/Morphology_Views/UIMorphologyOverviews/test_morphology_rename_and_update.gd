extends "res://tests/support/FakeFeagiTest.gd"
## Renaming a rule and editing it in one Update sends nothing until confirmed, then the rename and the edited
## values under the new name. Cancel sends nothing.

const RENAME := "/v1/morphology/rename"
const RULE := "/v1/morphology/morphology"
const MAPPED := [["cCCCCCCC1", "cCCCCCCC2"]]

var _editor: UIMorphologyOverviews


func _ready() -> void:
	if await boot():
		add_area(&"cCCCCCCC1", "Source")
		add_area(&"cCCCCCCC2", "Destination")
		await _cancel()
		for in_use: bool in [true, false]:
			await _rename_and_edit_vectors(in_use)
			await _rename_and_edit_patterns(in_use)
		await _edit_only()
		await _update_refused_after_rename()
		await _rename_refused()
		await _enter_renames_only()
	get_tree().quit(exit_code())


## Puts one rule in FEAGI and the cache and opens it in the editor.
func _open(rule: String, kind: String, in_use: bool) -> void:
	var cache := FeagiCore.feagi_local_cache.morphologies
	for existing in cache.available_morphologies.keys():
		cache.remove_morphology(existing)
	feagi.usage = MAPPED if in_use else []
	feagi.failing.clear()
	if kind == "vectors":
		var vectors: Array[Vector3i] = [Vector3i(1, 0, 0)]
		feagi.morphologies = {rule: {"type": "vectors", "class": "custom", "parameters": {"vectors": [[1, 0, 0]]}}}
		cache.add_defined_vector_morphology(rule, vectors, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	else:
		var raw: Array = [[[1, 0, 0], [0, 0, 0]]]
		feagi.morphologies = {rule: {"type": "patterns", "class": "custom", "parameters": {"patterns": raw}}}
		cache.add_defined_pattern_morphology(rule, PatternVector3Pairs.raw_pattern_nested_array_to_array_of_PatternVector3s(raw), BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	_editor = load("res://BrainVisualizer/UI/GenericElements/Morphology_Views/UIMorphologyOverviews/UIMorphologyOverviews.tscn").instantiate()
	BV.UI.add_child(_editor)
	_editor.load_morphology(cache.available_morphologies[StringName(rule)])
	await settle()
	for card in BV.NOTIF.get_children():
		card.free()


func _close() -> void:
	if _popup() != null:
		_popup().close_window()
	_editor.queue_free()
	await settle()


func _popup() -> Variant:
	for window in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is WindowConfigurablePopup and not window.is_queued_for_deletion():
			return window
	return null


func _vectors() -> Array[Vector3i]:
	return _editor._UI_morphology_definition.vectors_view.get_vector_array()


func _set_vector(value: Vector3i) -> void:
	var view: ElementMorphologyVectorsView = _editor._UI_morphology_definition.vectors_view
	view._vectors_scroll.get_children_as_list()[0].get_node("Vector").current_vector = value


func _set_name(new_name: String) -> void:
	_editor._morphology_name_edit.text = new_name
	_editor._morphology_name_edit.text_changed.emit(new_name)


## Presses Update, answers the warning when there is one, and waits.
func _update(in_use: bool, answer: String = "Update All Mappings") -> void:
	feagi.clear()
	_editor._update_morphology_button.pressed.emit()
	await settle()
	if in_use:
		check("warns before changing mappings, and sends nothing yet", _popup() != null and feagi.writes().is_empty(), feagi.writes())
		if _popup() != null:
			_popup()._press_button_with_text(answer)
			await settle()


func _paths() -> Array:
	return feagi.requests.filter(func(request: Array) -> bool: return request[0] == "PUT").map(func(request: Array) -> String: return request[1])


func _cancel() -> void:
	await _open("kept", "vectors", true)
	_set_name("not this")
	_set_vector(Vector3i(5, 6, 7))
	await _update(true, "Cancel")
	check("Cancel sends nothing", feagi.writes().is_empty(), feagi.writes())
	check("Cancel keeps the rule's name", FeagiCore.feagi_local_cache.morphologies.available_morphologies.has(&"kept"))
	check("Cancel leaves the typed values", _vectors() == [Vector3i(5, 6, 7)] and _editor._morphology_name_edit.text == "not this", _vectors())
	await _close()


func _rename_and_edit_vectors(in_use: bool) -> void:
	var tag: String = "vectors, %s: " % ("in use" if in_use else "unused")
	await _open("old", "vectors", in_use)
	_set_name("new")
	_set_vector(Vector3i(5, 6, 7))
	await _update(in_use)
	var sent: Array = feagi.bodies("PUT", RULE)
	check(tag + "rename goes first, then the update", _paths() == [RENAME, RULE], _paths())
	check(tag + "edited values are sent under the new name", sent.size() == 1 and sent[0]["morphology_name"] == "new" and str(sent[0]["morphology_parameters"]["vectors"]) == str([[5.0, 6.0, 7.0]]), sent)
	check(tag + "the editor shows them", _vectors() == [Vector3i(5, 6, 7)] and _editor._morphology_name_edit.text == "new", _vectors())
	await _close()


func _rename_and_edit_patterns(in_use: bool) -> void:
	var tag: String = "patterns, %s: " % ("in use" if in_use else "unused")
	await _open("old pattern", "patterns", in_use)
	_set_name("new pattern")
	var edited: Array = [[[2, 3, 4], [0, 0, 0]]]
	_editor._UI_morphology_definition.patterns_view._set_pattern_pair_array(PatternVector3Pairs.raw_pattern_nested_array_to_array_of_PatternVector3s(edited), true)
	await settle()
	await _update(in_use)
	var sent: Array = feagi.bodies("PUT", RULE)
	check(tag + "rename goes first, then the update", _paths() == [RENAME, RULE], _paths())
	var values: String = "" if sent.is_empty() else str(sent[0]["morphology_parameters"]["patterns"])
	check(tag + "edited values are sent under the new name", sent.size() == 1 and sent[0]["morphology_name"] == "new pattern" and values.contains("2") and values.contains("3") and values.contains("4"), sent)
	await _close()


func _edit_only() -> void:
	await _open("same", "vectors", true)
	_set_vector(Vector3i(8, 8, 8))
	await _update(true)
	check("edit without rename sends only the update", _paths() == [RULE] and notices().contains("Connectivity rule update request accepted for same"), _paths())
	await _close()


func _update_refused_after_rename() -> void:
	await _open("before", "vectors", false)
	_set_name("after")
	_set_vector(Vector3i(5, 6, 7))
	feagi.failing["PUT " + RULE] = 500
	await _update(false)
	check("says the rename worked and the update did not", notices().contains("The connectivity rule is now called after, but its new values weren't saved") and not notices().contains("accepted"), notices())
	check("keeps the edited values to send again", _vectors() == [Vector3i(5, 6, 7)] and _editor._morphology_name_edit.text == "after", _vectors())
	await _close()


func _rename_refused() -> void:
	await _open("stays", "vectors", false)
	_set_name("taken")
	_set_vector(Vector3i(5, 6, 7))
	feagi.failing["PUT " + RENAME] = 500
	await _update(false)
	check("refused rename: no update is sent", _paths() == [RENAME] and notices().contains("Failed to rename connectivity rule"), _paths())
	check("refused rename: the edited values stay", _vectors() == [Vector3i(5, 6, 7)], _vectors())
	await _close()


func _enter_renames_only() -> void:
	await _open("enter old", "vectors", true)
	_set_vector(Vector3i(5, 6, 7))
	_set_name("enter new")
	feagi.clear()
	_editor._morphology_name_edit.text_submitted.emit("enter new")
	await settle()
	check("Enter in the name field sends only the rename", _paths() == [RENAME] and _popup() == null, _paths())
	await _close()
