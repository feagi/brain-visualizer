extends RefCounted
## What edits report for undo, and how steps are kept. Does not call FEAGI. Run through test_genome_changes.gd.

const AREA := GenomeChangeLog.AREA

var _failures: int = 0
var _seen: Array = []


func run() -> int:
	_test_numbers()
	_test_settings_before()
	_test_reports()
	_test_groups()
	_test_abandoned_group()
	_test_merge()
	_test_permanent()
	_test_new_ids()
	_test_order()
	_test_twins()
	if _failures == 0:
		print("Genome change tests: PASS")
	else:
		push_error("Genome change tests: FAIL (%d)" % _failures)
	return _failures


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		push_error(what)


func _log() -> GenomeChangeLog:
	_seen = []
	var changes := GenomeChangeLog.new()
	changes.active = true
	changes.edited.connect(func(label: String, parts: Array[Dictionary]) -> void: _seen.append([label, parts]))
	return changes


func _edit(kind: StringName, id: StringName, before: Variant, after: Variant) -> GenomeChangeEdit:
	var parts: Array[Dictionary] = [{"kind": kind, "id": id, "before": before, "after": after}]
	return GenomeChangeEdit.new("change", parts)


func _test_numbers() -> void:
	_check(JSON.stringify(GenomeChangeLog.whole_numbers({"a": 5.0, "b": [1.0, 0.5], "c": "x"})) == '{"a":5,"b":[1,0.5],"c":"x"}', "Whole numbers must be sent without a decimal point")
	_check(GenomeChangeLog.same_value({"a": [1, 0.1]}, {"a": [1.0, 0.1]}), "5 and 5.0 are the same value")
	_check(not GenomeChangeLog.same_value({"a": 1}, {"b": 1}), "Different keys are a difference")
	var source := FileAccess.get_file_as_string("res://BrainVisualizer/UI/History/DeleteAreaApplier.gd")
	_check(source.count("whole_numbers(") >= 3, "Undo of a delete must send counts, rules and channel configs as whole numbers")


func _test_settings_before() -> void:
	_check(ModulatorSnapshot.modulators_of({"properties": {"modulators": ["a", "b"]}}) == ["a", "b"] and ModulatorSnapshot.modulators_of({}) == [], "Undo of a deleted modulator must keep the area's other modulators")
	var record := {"cortical_id": "old", "visible": true, "neurons_per_voxel": 2.0, "neuron_refractory_period": 3.0, "properties": {"burst": 4.0, "neuron_refractory_period": 9.0}}
	var before := AreaRequests.settings_before(record, {
		"cortical_visibility": false, "cortical_neuron_per_vox_count": 1, "neuron_refractory_period": 5, "burst": 1,
		"new_cortical_id": "new", "visualization_voxel_granularity": [2, 2, 2], "unit_id": 1, "unheard_of": 1,
		"rate_modulated_leak": {"enabled": true, "gain": 0.2}})
	_check(before.get("cortical_visibility") == true and before.get("cortical_neuron_per_vox_count") == 2.0, "Settings FEAGI reads under another name must be found")
	_check(before.get("neuron_refractory_period") == 3.0 and before.get("burst") == 4.0, "The top level counts before the nested record")
	_check(before.get("new_cortical_id") == "old", "Undo of a new coding asks for the old id")
	_check(before.get("rate_modulated_leak") == {"enabled": false, "gain": 0.2} and before.get("visualization_voxel_granularity") == [1, 1, 1], "Settings left out of the record have their default")
	_check(not before.has("unit_id") and not before.has("unheard_of"), "What cannot be put back must not look known")


func _test_reports() -> void:
	var changes := _log()
	changes.report_values(AREA, &"a", "Vision", {"neuron_fire_threshold": 1.0, "neuron_snooze_period": 2.0}, {"neuron_fire_threshold": 7.5, "neuron_snooze_period": 2})
	_check(_seen.size() == 1 and _seen[0][0] == "firing threshold change of Vision", "Only what changed is named")
	_check(_seen[0][1][0]["before"] == {"neuron_fire_threshold": 1} and _seen[0][1][0]["after"] == {"neuron_fire_threshold": 7.5}, "Only what changed is stored")
	changes.report_values(AREA, &"a", "Vision", {"x": 1}, {"x": 1.0})
	_check(_seen.size() == 1, "An edit that changes nothing is no step")
	changes.report_values(AREA, &"a", "Vision", {}, {"x": 1.0})
	_check(_seen.size() == 2 and _seen[1][1][0]["kind"] == GenomeChangeLog.PERMANENT, "An unknown old value makes the step permanent")
	changes.active = false
	changes.report_permanent("import")
	_check(_seen.size() == 2, "Nothing is reported while undo itself writes")


func _test_groups() -> void:
	var changes := _log()
	changes.begin()
	changes.begin("inner")
	changes.report("first", {"kind": AREA})
	changes.end()
	_check(_seen.is_empty(), "The outer group is still open")
	changes.report("second", {"kind": AREA})
	changes.end()
	_check(_seen.size() == 1 and _seen[0][0] == "first" and _seen[0][1].size() == 2, "A group is one step")
	changes.begin("empty")
	changes.end()
	_check(_seen.size() == 1, "An empty group is no step")


func _test_abandoned_group() -> void:
	var changes := _log()
	var window := Node.new()
	changes.begin("window", window)
	changes.report("a", {"kind": AREA})
	window.free()
	changes.report("b", {"kind": AREA})
	_check(_seen.size() == 2 and _seen[0][0] == "window" and _seen[1][0] == "b", "A window closed while waiting must not swallow later edits")


func _test_merge() -> void:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	history.record(_edit(AREA, &"a", {"x": 1}, {"x": 2}))
	history.record(_edit(AREA, &"a", {"x": 2}, {"x": 3}))
	var step := history.peek_undo() as GenomeChangeEdit
	_check(history.undo_count() == 1 and step.parts[0]["before"] == {"x": 1} and step.parts[0]["after"] == {"x": 3}, "Dragging a slider is one step")
	history.record(_edit(AREA, &"b", {"x": 2}, {"x": 3}))
	history.record(_edit(AREA, &"b", {"y": 2}, {"y": 3}))
	_check(history.undo_count() == 3, "Other areas and other settings are steps of their own")
	var late := _edit(AREA, &"b", {"y": 3}, {"y": 4})
	late._last_msec += GenomeChangeEdit.SAME_GESTURE_MSEC + 50
	history.record(late)
	_check(history.undo_count() == 4, "A later change is a step of its own")


func _test_permanent() -> void:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	history.record(_edit(AREA, &"a", {"x": 1}, {"x": 2}))
	history.record(_edit(GenomeChangeLog.PERMANENT, &"", null, null))
	_check(not history.peek_undo().can_undo(), "An import is in the history, but cannot be undone")
	history.drop_undo()
	_check(history.undo_count() == 1 and not history.has_redo() and history.peek_undo().can_undo(), "The step before it can be undone")


func _test_new_ids() -> void:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	history.record(PositionEdit.cortical_3d_moves("Move", [&"A"], [Vector3i.ZERO], [Vector3i.ONE]))
	history.record(_edit(GenomeChangeLog.MEMBERSHIP, &"circuit", {"A": "root"}, {"A": "circuit"}))
	history.record(_edit(AREA, &"A", {"new_cortical_id": "A"}, {"new_cortical_id": "Z"}))
	var deleted := DeleteAreaEdit.new()
	deleted.add_area({"original_id": "A", "restored_id": "A2", "properties": {"watch": ["A"]}, "incoming": [{"source_id": "A"}]})
	history.record(deleted)
	history.remap_areas({"A": "A2"})
	_check(deleted.original_id_at(0) == "A2" and deleted.restored_id_at(0) == "A2" and deleted.snapshot_at(0)["properties"]["watch"] == ["A2"], "The delete itself follows the new id")
	history.confirm_undo()
	var coded := history.peek_undo() as GenomeChangeEdit
	_check(coded.parts[0]["id"] == &"A2" and coded.parts[0]["before"]["new_cortical_id"] == "A", "The id an edit asks for stays")
	history.confirm_undo()
	_check((history.peek_undo() as GenomeChangeEdit).parts[0]["before"] == {"A2": "root"}, "Members follow the new id")
	history.confirm_undo()
	_check((history.peek_undo() as PositionEdit).entry_at(0)["id"] == &"A2", "Move A, delete A, undo, undo must move the area FEAGI made anew")


func _test_order() -> void:
	var parts: Array[Dictionary] = [
		{"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": &"c", "before": null, "after": {}},
		{"kind": GenomeChangeLog.MEMBERSHIP, "id": &"c", "before": {}, "after": {}},
		{"kind": GenomeChangeLog.CIRCUIT, "id": &"c", "before": {"designated_inputs": []}, "after": {"designated_inputs": ["a"]}},
	]
	var kinds := func(list: Array[Dictionary]) -> Array: return list.map(func(part: Dictionary) -> String: return String(part["kind"]))
	_check(kinds.call(GenomeChangeApplier.in_writing_order(parts, false)) == ["membership", "circuit created", "circuit"], "Undo empties a circuit before deleting it, and sets ports last")
	_check(kinds.call(GenomeChangeApplier.in_writing_order(parts, true)) == ["circuit created", "membership", "circuit"], "Redo creates the circuit first")


func _test_twins() -> void:
	var twin := {"memory": "M", "upstream": "A", "twin": "T", "outgoing": {"D": [{"morphology_id": "projector"}]}}
	var edit := DeleteAreaEdit.new()
	edit.add_area({"original_id": "M", "restored_id": "M2", "properties": {}, "incoming": []})
	edit.add_area({"original_id": "D", "restored_id": "D2", "properties": {}, "incoming": [{"source_id": "T", "rules": twin["outgoing"]["D"]}]})
	edit.add_twin(twin)
	edit.add_twin(twin.duplicate())
	_check(edit.mapping_writes().is_empty(), "The old replay twin is gone, so nothing can be connected from it")
	var twins := edit.twins()
	_check(twins.size() == 1 and twins[0]["memory"] == "M2" and twins[0]["outgoing"].has("D2"), "Connections from a replay twin are drawn again, once, from the new twin")
	for gone: String in ["M", "A"]:
		var without := DeleteAreaEdit.new()
		without.add_twin(twin.duplicate())
		without.forget_areas({gone: true})
		_check(without.twins().is_empty(), "A twin of an area that can never come back is left out")
