extends SceneTree
## Position undo/redo stack. Does not call FEAGI.
## Run: godot --headless -s res://BrainVisualizer/UI/History/test_genome_history.gd


func _initialize() -> void:
	var failures: int = 0
	failures += _test_equal_coordinates_are_not_stored()
	failures += _test_undo_redo_and_new_gesture_clears_redo()
	failures += _test_history_limit_drops_oldest()
	failures += _test_history_ignores_edits_until_accepting()
	failures += _test_shortcuts()
	failures += _test_text_focus_blocks_shortcut()
	failures += _test_parse_vector3i()
	failures += _test_2d_move_keeps_start_coordinate()
	failures += _test_position_writers_record_history()
	failures += _test_delete_shares_the_history_stack()
	failures += _test_delete_snapshot_keeps_properties_and_mappings()
	failures += _test_memory_replay_edge_is_not_restored()
	failures += _test_learned_results_are_not_sent_back()
	failures += _test_unit_create_keeps_neighbour_sizes()
	failures += _test_unit_create_needs_the_coding_number()
	failures += _test_unrestorable_delete_leaves_earlier_steps()
	failures += _test_restored_areas_are_picked_by_subunit()
	failures += _test_unit_area_gets_name_and_place_back()
	failures += _test_position_scripts_compile()
	failures += _test_undo_sends_settings_only()
	if failures == 0:
		print("Genome history tests: PASS")
		quit(0)
	else:
		push_error("Genome history tests: FAIL (%d)" % failures)
		quit(1)


## Every setting an area had is restored; a value a newer FEAGI adds to the record is not sent.
func _test_undo_sends_settings_only() -> int:
	var record := {"cortical_id": "a", "neuron_count": 4, "some_new_read_only_value": 7, "coding_type": "Linear"}
	var wanted := {}
	for key in DeleteAreaEdit._SETTINGS:
		record[key] = 2
		wanted[key] = 2
	for key in DeleteAreaEdit._OLDER_SETTINGS:
		record[key] = 2
	var payload: Dictionary = DeleteAreaEdit.update_payload(record)
	if payload != wanted:
		push_error("Undo of a delete must send the area's settings and nothing else, not %s" % payload)
		return 1
	# The area made again holds its own value of an older setting: it is set only where that differs
	var created := {"mp_learning_enabled": 2, "mp_change_mode": 1}
	wanted["mp_change_mode"] = 2
	payload = DeleteAreaEdit.update_payload(record, created)
	if payload != wanted:
		push_error("Undo must restore an older setting only where the new area differs, not %s" % payload)
		return 1
	return 0


func _test_equal_coordinates_are_not_stored() -> int:
	var edit := PositionEdit.new()
	edit.add_cortical_3d(&"area", Vector3i(1, 2, 3), Vector3i(1, 2, 3))
	edit.add_region_3d(&"region", Vector3i(4, 5, 6), Vector3i(4, 0, 6))
	if edit.entry_count() != 1:
		push_error("Unchanged coordinates must not become a history step")
		return 1
	if edit.vector_at(0, false) != Vector3i(4, 5, 6) or edit.vector_at(0, true) != Vector3i(4, 0, 6):
		push_error("A stored step must keep the before and after coordinates")
		return 1
	return 0


func _test_undo_redo_and_new_gesture_clears_redo() -> int:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	history.record(_move(&"a", Vector3i.ZERO, Vector3i(1, 0, 0)))
	history.record(_move(&"b", Vector3i.ZERO, Vector3i(0, 2, 0)))
	var latest: PositionEdit = history.peek_undo() as PositionEdit
	if latest.entry_at(0)["id"] != &"b":
		push_error("Undo must return the latest gesture")
		return 1
	history.confirm_undo()
	if history.undo_count() != 1 or history.redo_count() != 1:
		push_error("Confirming undo must move that gesture onto the redo stack")
		return 1
	var redone: PositionEdit = history.peek_redo() as PositionEdit
	if redone.vector_at(0, true) != Vector3i(0, 2, 0):
		push_error("Redo must restore the coordinate that was undone")
		return 1
	history.confirm_redo()
	if history.undo_count() != 2 or history.has_redo():
		push_error("Confirming redo must put the gesture back on the undo stack")
		return 1
	history.confirm_undo()
	history.record(_move(&"c", Vector3i.ZERO, Vector3i(0, 0, 3)))
	if history.has_redo():
		push_error("A new gesture must clear the redo stack")
		return 1
	history.clear()
	if history.has_undo() or history.has_redo():
		push_error("Clearing history must drop undo and redo")
		return 1
	return 0


func _test_history_limit_drops_oldest() -> int:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	for index in GenomeHistory.HISTORY_LIMIT + 1:
		history.record(_move(StringName(str(index)), Vector3i.ZERO, Vector3i(index + 1, 0, 0)))
	if history.undo_count() != GenomeHistory.HISTORY_LIMIT:
		push_error("History must keep only HISTORY_LIMIT gestures")
		return 1
	history.confirm_undo()
	while history.has_undo():
		history.confirm_undo()
	if history.peek_redo() == null:
		push_error("Redo stack must contain the undone gestures")
		return 1
	var oldest_redo: PositionEdit = history.peek_redo() as PositionEdit
	# The newest gesture is confirmed first, so the last peek after draining undo is the oldest remaining one.
	if oldest_redo.entry_at(0)["id"] == &"0":
		push_error("The oldest gesture must be dropped when the history limit is exceeded")
		return 1
	return 0


func _test_history_ignores_edits_until_accepting() -> int:
	var history := GenomeHistory.new()
	history.record(_move(&"a", Vector3i.ZERO, Vector3i.ONE))
	if history.has_undo():
		push_error("History must ignore gestures until the genome is ready")
		return 1
	history.set_accepting(true)
	history.record(PositionEdit.new())
	if history.has_undo():
		push_error("An empty gesture must not be recorded")
		return 1
	return 0


func _test_shortcuts() -> int:
	if GenomeHistory.history_shortcut(KEY_Z, true, false, false, true, false) != &"undo":
		push_error("Ctrl+Z or Cmd+Z must undo")
		return 1
	if GenomeHistory.history_shortcut(KEY_Z, true, true, false, true, false) != &"redo":
		push_error("Shift+Ctrl+Z or Shift+Cmd+Z must redo")
		return 1
	if GenomeHistory.history_shortcut(KEY_Z, true, false, true, true, false) != &"":
		push_error("Alt+Ctrl+Z must not change position history")
		return 1
	if GenomeHistory.history_shortcut(KEY_Z, false, false, false, true, false) != &"":
		push_error("Z without Ctrl or Cmd must not change position history")
		return 1
	if GenomeHistory.history_shortcut(KEY_Z, true, false, false, true, true) != &"":
		push_error("Key repeat must not change position history")
		return 1
	return 0


func _test_text_focus_blocks_shortcut() -> int:
	var text := TextEdit.new()
	var button := Button.new()
	var blocked := GenomeHistory.focus_blocks_history_shortcut(text)
	var button_blocked := GenomeHistory.focus_blocks_history_shortcut(button)
	var empty_blocked := GenomeHistory.focus_blocks_history_shortcut(null)
	text.free()
	button.free()
	if not blocked or button_blocked or empty_blocked:
		push_error("Position history shortcuts must stay out of text fields")
		return 1
	return 0


func _test_parse_vector3i() -> int:
	var from_array: Dictionary = PositionEdit.parse_vector3i([8, 9, 10])
	var from_dict: Dictionary = PositionEdit.parse_vector3i({"x": 1, "y": 2, "z": 3})
	var missing: Dictionary = PositionEdit.parse_vector3i(null)
	if not bool(from_array.get("ok", false)) or from_array["value"] != Vector3i(8, 9, 10):
		push_error("Coordinate arrays from FEAGI must parse")
		return 1
	if not bool(from_dict.get("ok", false)) or from_dict["value"] != Vector3i(1, 2, 3):
		push_error("Coordinate dictionaries from the properties panel must parse")
		return 1
	if bool(missing.get("ok", false)):
		push_error("A missing coordinate must not parse as a position")
		return 1
	return 0


func _test_2d_move_keeps_start_coordinate() -> int:
	var edit := PositionEdit.new()
	edit.label = "Move"
	edit.add_change(&"area-2d", PositionEdit.KIND_CORTICAL_AREA, PositionEdit.SPACE_2D, Vector2i(3, 4), Vector2i(9, 4))
	if edit.entry_count() != 1:
		push_error("A 2D move must store one entry")
		return 1
	if edit.entry_at(0)["kind"] != PositionEdit.KIND_CORTICAL_AREA or edit.entry_at(0)["space"] != PositionEdit.SPACE_2D:
		push_error("A cortical 2D move must be marked as a cortical area on the 2D plane")
		return 1
	if edit.vector_at(0, false) != Vector2i(3, 4) or edit.vector_at(0, true) != Vector2i(9, 4):
		push_error("A 2D move must keep the coordinate from the start of the gesture")
		return 1
	return 0


func _test_position_writers_record_history() -> int:
	var sources: PackedStringArray = PackedStringArray([
		"res://addons/UI_BrainMonitor/UI_BrainMonitor_TransformSession.gd",
		"res://BrainVisualizer/UI/SelectionActions.gd",
		"res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.gd",
		"res://BrainVisualizer/UI/Parts/UndoSteps.gd",
	])
	for path in sources:
		var text := FileAccess.get_file_as_string(path)
		if not text.contains("record_position_edit"):
			push_error("Position changes in %s must record history" % path)
			return 1
	# FEAGIRequests reports what these windows change. Recording it here as well would take two undos.
	for path in ["res://BrainVisualizer/UI/Windows/EditRegion/WindowEditRegion.gd", "res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/AdvancedCorticalProperties.gd"]:
		if FileAccess.get_file_as_string(path).contains("record_position_edit"):
			push_error("%s must leave history to the change log" % path)
			return 1
	var ui_text := FileAccess.get_file_as_string("res://BrainVisualizer/UI/Parts/UndoSteps.gd")
	if not ui_text.contains("GenomeEditApplier.apply"):
		push_error("Ctrl+Z must apply history through GenomeEditApplier")
		return 1
	var dispatch_text := FileAccess.get_file_as_string("res://BrainVisualizer/UI/History/GenomeEditApplier.gd")
	if not dispatch_text.contains("GenomePositionApplier.apply"):
		push_error("Position steps must still apply through GenomePositionApplier")
		return 1
	var confirm_text := FileAccess.get_file_as_string("res://BrainVisualizer/UI/Windows/ConfirmDeletion/WindowConfirmDeletion.gd")
	if not confirm_text.contains("DeleteAreaApplier.capture") or not confirm_text.contains("record_genome_edit"):
		push_error("Area delete must snapshot the area and record one history step")
		return 1
	return 0


## A memory area's record also holds what it has learned. FEAGI works that out and refuses it in an edit.
func _test_learned_results_are_not_sent_back() -> int:
	var record := {
		"cortical_id": "memory",
		"cortical_name": "Memory",
		"neuron_count": 40,
		"synapse_count": 12,
		"incoming_synapse_count": 30,
		"outgoing_synapse_count": 12,
		"temporal_depth": 3,
		"properties": {
			"cortical_mapping_dst": {"other": [{"morphology_id": "projector"}]},
			"modulators": ["reward"],
			"memory_twin_areas": {"source": "twin"},
			"associative_mappings": {"other": {"synapse_count": 12, "synapse_limit": 100}},
		},
	}
	var payload: Dictionary = DeleteAreaEdit.update_payload(record)
	if payload != {"temporal_depth": 3, "modulators": ["reward"]}:
		push_error("Undo of a delete must send a memory area's settings only, not %s" % payload)
		return 1
	return 0


## Three areas; the last has one coding, the others have four, as in a servo unit.
func _several_codings_template() -> Dictionary:
	var four: Array = []
	for coding in [["Absolute", "Linear", 1.0], ["Absolute", "Fractional", 513.0], ["Incremental", "Linear", 257.0], ["Incremental", "Fractional", 769.0]]:
		four.append({"frame_change_handling": coding[0], "percentage_positioning": coding[1], "config_value": coding[2]})
	var one: Array = [{"frame_change_handling": "Absolute", "percentage_positioning": null, "config_value": 9.0}]
	return {"subunits": {"0": {"supported_data_types": four}, "1": {"supported_data_types": four}, "2": {"supported_data_types": one}}}


func _unit_area_record(subunit: int, height: int, number: int = -1) -> Dictionary:
	var record := {
		"cortical_group": "OPU", "cortical_subtype": "opse", "cortical_name": "Elbow %d" % subunit,
		"coordinates_3d": [float(subunit), 2.0, 3.0], "subunit_id": float(subunit), "dev_count": 2.0,
		"neurons_per_voxel": 1.0, "cortical_dimensions_per_device": [1.0, 1.0, float(height)],
	}
	if number >= 0:
		record["data_type_config"] = float(number)
	return record


func _unit_snapshot(record: Dictionary) -> Dictionary:
	return {"original_id": "gone_%d" % int(record["subunit_id"]), "restored_id": "", "unit_id": 4, "properties": record}


func _test_unit_create_keeps_neighbour_sizes() -> int:
	var edit := DeleteAreaEdit.new()
	edit.add_area(_unit_snapshot(_unit_area_record(1, 11, 513)))
	edit.add_area(_unit_snapshot(_unit_area_record(2, 12)))
	var units := edit.pending_units()
	if units.size() != 1 or units.values()[0].size() != 2:
		push_error("Deleted areas of one unit must be restored with one request")
		return 1
	var survivors: Array = [_unit_area_record(0, 7, 513)]
	var plan := DeleteAreaEdit.plan_unit([edit.snapshot_at(0), edit.snapshot_at(1)], survivors, _several_codings_template())
	if not bool(plan.get("ok", false)):
		push_error("A unit with its coding number must be planned: %s" % plan.get("reason", ""))
		return 1
	if plan["sizes"] != {"0": [1, 1, 7], "1": [1, 1, 11], "2": [1, 1, 12]}:
		push_error("The area that stayed must be asked for at its own size, got %s" % plan["sizes"])
		return 1
	if plan["data_types"] != {"0": 513, "1": 513, "2": 9} or plan["device_count"] != 2 or plan["unit_id"] != 4:
		push_error("Wrong coding, channels or unit in %s" % plan)
		return 1
	var other_channels := _unit_area_record(0, 7, 513)
	other_channels["dev_count"] = 3.0
	plan = DeleteAreaEdit.plan_unit([edit.snapshot_at(0), edit.snapshot_at(1)], [other_channels], _several_codings_template())
	if plan.get("device_count", 0) != 3:
		push_error("The channel count of the area that stayed must not change")
		return 1
	return 0


func _test_unit_create_needs_the_coding_number() -> int:
	var snapshot := _unit_snapshot(_unit_area_record(1, 11))
	var plan := DeleteAreaEdit.plan_unit([snapshot], [_unit_area_record(0, 7)], _several_codings_template())
	if bool(plan.get("ok", false)):
		push_error("Without the coding number no create request may be planned")
		return 1
	var single: Array = [{"frame_change_handling": "Absolute", "percentage_positioning": null, "config_value": 9.0}]
	plan = DeleteAreaEdit.plan_unit([snapshot], [_unit_area_record(0, 7)], {"subunits": {"0": {"supported_data_types": single}, "1": {"supported_data_types": single}}})
	if not bool(plan.get("ok", false)) or plan["data_types"] != {"0": 9, "1": 9}:
		push_error("A unit with one coding needs no number in the records")
		return 1
	for lacking in [[_unit_area_record(1, 11), []], [_unit_area_record(1, 11, 513), [_unit_area_record(0, 7)]]]:
		var short: Dictionary = lacking[1][0] if not lacking[1].is_empty() else lacking[0]
		short.erase("cortical_dimensions_per_device")
		var refusal := DeleteAreaEdit.plan_unit([_unit_snapshot(lacking[0])], lacking[1], _several_codings_template())
		if refusal.get("cause") != DeleteAreaEdit.CAUSE_CHANNEL_DETAILS_MISSING or refusal.get("area") != short["cortical_name"] or not refusal.get("never", false):
			push_error("A record without channel details must be named, got %s" % refusal)
			return 1
	if bool(DeleteAreaEdit.plan_unit([snapshot], [], {}).get("ok", false)):
		push_error("Without the template nothing can be planned")
		return 1
	# An older FEAGI names the coding of an area instead of its number
	var old_record := _unit_area_record(1, 11)
	old_record.merge({"coding_behavior": "Absolute", "coding_type": "Linear"})
	var old_neighbour := _unit_area_record(0, 7)
	old_neighbour["properties"] = {"coding_behavior": "Absolute", "coding_type": "Fractional"}
	plan = DeleteAreaEdit.plan_unit([_unit_snapshot(old_record)], [old_neighbour], _several_codings_template())
	if not bool(plan.get("ok", false)) or plan["data_types"] != {"0": 513, "1": 1, "2": 9}:
		push_error("The named coding must give the number, got %s" % plan)
		return 1
	old_record["coding_type"] = "N/A"
	if bool(DeleteAreaEdit.plan_unit([_unit_snapshot(old_record)], [], _several_codings_template()).get("ok", false)):
		push_error("A coding the template does not list gives no number")
		return 1
	return 0


func _test_unrestorable_delete_leaves_earlier_steps() -> int:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	var only_gone := PositionEdit.new()
	only_gone.add_cortical_3d(&"gone_1", Vector3i.ZERO, Vector3i.ONE)
	var both := PositionEdit.new()
	both.add_cortical_3d(&"gone_1", Vector3i.ZERO, Vector3i.ONE)
	both.add_cortical_3d(&"stays", Vector3i.ZERO, Vector3i.ONE)
	var earlier := DeleteAreaEdit.new()
	earlier.add_area({"original_id": "first", "restored_id": "", "unit_id": -1, "properties": {},
		"incoming": [{"source_id": "gone_1", "rules": [{"morphology_id": "projector"}]}, {"source_id": "stays", "rules": [{"morphology_id": "projector"}]}]})
	var unrestorable := DeleteAreaEdit.new()
	unrestorable.add_area(_unit_snapshot(_unit_area_record(1, 11)))
	for edit in [only_gone, both, earlier, unrestorable]:
		history.record(edit)
	history.drop_unrestorable_delete()
	if history.undo_count() != 2 or history.redo_count() != 0:
		push_error("The delete and the move of only its area must go, got %d steps" % history.undo_count())
		return 1
	if both.entry_count() != 1 or both.entry_at(0)["id"] != &"stays":
		push_error("A move must keep the areas that are still there")
		return 1
	var writes := earlier.mapping_writes()
	if writes.size() != 1 or writes[0]["source_id"] != "stays":
		push_error("An earlier delete must not write mappings of the gone area, got %s" % [writes])
		return 1
	return 0


func _test_restored_areas_are_picked_by_subunit() -> int:
	var created: Array = [
		{"cortical_id": "new_0", "subunit_id": 0.0},
		{"cortical_id": "new_2", "subunit_id": 2.0},
		{"cortical_id": "new_1", "subunit_id": 1.0},
	]
	var picked := DeleteAreaEdit.match_created(created, {1: 0, 2: 1})
	if picked["ids"] != {0: "new_1", 1: "new_2"} or picked["extra"] != ["new_0"] or not picked["complete"]:
		push_error("Areas must be picked by sub-unit, got %s" % picked)
		return 1
	if DeleteAreaEdit.match_created([], {1: 0})["complete"]:
		push_error("A reply without the area is not complete")
		return 1
	return 0


func _test_unit_area_gets_name_and_place_back() -> int:
	var payload: Dictionary = DeleteAreaEdit.update_payload(_unit_area_record(1, 11, 513))
	if payload.has("data_type_config"):
		push_error("The coding number is given when the area is created, not edited")
		return 1
	if payload.get("cortical_name") != "Elbow 1" or JSON.stringify(payload.get("coordinates_3d")) != "[1,2,3]" or payload.get("dev_count") != 2.0:
		push_error("A restored sensor or motor area must get its own name, place and channels, got %s" % payload)
		return 1
	return 0


func _test_position_scripts_compile() -> int:
	var sources: PackedStringArray = PackedStringArray([
		"res://BrainVisualizer/UI/History/GenomePositionApplier.gd",
		"res://BrainVisualizer/UI/UIManager.gd",
		"res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd",
		"res://addons/UI_BrainMonitor/UI_BrainMonitor_TransformSession.gd",
		"res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd",
		"res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.gd",
		"res://BrainVisualizer/UI/Windows/EditRegion/WindowEditRegion.gd",
		"res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/AdvancedCorticalProperties.gd",
	])
	for path in sources:
		var compiled: Script = load(path)
		if compiled == null:
			push_error("Position history script failed to compile: %s" % path)
			return 1
	return 0


func _test_delete_shares_the_history_stack() -> int:
	var history := GenomeHistory.new()
	history.set_accepting(true)
	history.record(_move(&"moved", Vector3i.ZERO, Vector3i.ONE))
	var deleted := _delete_edit("A", "A2")
	history.record(deleted)
	history.confirm_undo()
	if not (history.peek_redo() is DeleteAreaEdit):
		push_error("Undo must reverse the delete before the earlier move")
		return 1
	history.record(_move(&"later", Vector3i.ZERO, Vector3i(2, 0, 0)))
	if history.has_redo():
		push_error("A new gesture must clear a delete that was undone")
		return 1
	history.record(DeleteAreaEdit.new())
	if history.peek_undo() is DeleteAreaEdit:
		push_error("An empty delete must not be recorded")
		return 1
	return 0


func _test_delete_snapshot_keeps_properties_and_mappings() -> int:
	var edit := _delete_edit("A", "A2")
	edit.add_area(_area_snapshot("B", "B2", {}))
	var payload: Dictionary = DeleteAreaEdit.update_payload(edit.snapshot_at(0)["properties"])
	if not payload.has("neuron_fire_threshold") or payload["neuron_fire_threshold"] != 1.5:
		push_error("Undo must keep the firing threshold from the property record")
		return 1
	if not payload.has("neuron_leak_coefficient") or payload["neuron_leak_coefficient"] != 0.2:
		push_error("Undo must keep property-bag fields that are not duplicated at the top level")
		return 1
	if payload.has("neuron_count") or payload.has("cortical_mapping_dst") or payload.has("cortical_id"):
		push_error("Undo must not send synapse counts, mappings, or the old id as area properties")
		return 1
	if not DeleteAreaEdit.can_recreate("CUSTOM") or DeleteAreaEdit.can_recreate("CORE"):
		push_error("Only groups FEAGI can create again belong in delete undo")
		return 1
	var writes: Array[Dictionary] = edit.mapping_writes()
	if writes.size() != 3:
		push_error("An edge between two deleted areas must be restored once, plus each incoming edge from an area that stayed")
		return 1
	var restored_internal := false
	var restored_incoming := false
	for write in writes:
		var rules: Array = write["rules"]
		if write["source_id"] == "A2" and write["destination_id"] == "B2":
			restored_internal = rules.size() == 1 and rules[0]["modulators"] == ["A2"]
		if write["source_id"] == "C" and write["destination_id"] == "A2":
			restored_incoming = true
	if not restored_internal or not restored_incoming:
		push_error("Restored mappings must use the new ids, including ids stored inside a rule")
		return 1
	return 0


func _test_memory_replay_edge_is_not_restored() -> int:
	var edit := DeleteAreaEdit.new()
	var snapshot := _area_snapshot("M", "M2", {
		"twin-old": [{"morphology_id": "episodic_memory"}],
		"twin-legacy": [{"morphology_id": "memory_replay"}],
		"other": [{"morphology_id": "associative_memory"}],
	})
	snapshot["properties"]["memory_twin_areas"] = {"field": "twin-old"}
	snapshot["properties"]["cortical_group"] = "MEMORY"
	snapshot["incoming"] = [{"source_id": "sensor", "rules": [{"morphology_id": "episodic_memory"}]}]
	edit.add_area(snapshot)
	var payload: Dictionary = DeleteAreaEdit.update_payload(snapshot["properties"])
	if payload.has("memory_twin_areas"):
		push_error("Undo must let FEAGI recreate the memory twin instead of sending the old twin id")
		return 1
	var writes: Array[Dictionary] = edit.mapping_writes()
	if writes.size() != 2:
		push_error("Undo must restore the inbound memory mapping and real outbound mappings")
		return 1
	if writes[0]["source_id"] != "sensor" or writes[0]["destination_id"] != "M2":
		push_error("The inbound memory mapping must be restored before outbound mappings")
		return 1
	if writes[1]["destination_id"] != "other":
		push_error("A real outbound mapping must still be restored")
		return 1
	for write in writes:
		if write["destination_id"] == "twin-old" or write["destination_id"] == "twin-legacy":
			push_error("The generated memory-to-twin edge must not be written back to the old twin")
			return 1
	return 0


func _delete_edit(original_id: String, restored_id: String) -> DeleteAreaEdit:
	var edit := DeleteAreaEdit.new()
	edit.add_area(_area_snapshot(original_id, restored_id, {
		"B": [{"morphology_id": "block_to_block", "modulators": [original_id]}],
	}))
	return edit


func _area_snapshot(original_id: String, restored_id: String, outgoing: Dictionary) -> Dictionary:
	return {
		"original_id": original_id,
		"restored_id": restored_id,
		"parent_region_id": "root",
		"coordinates_2d": Vector2i(1, 2),
		"coordinates_2d_defined": true,
		"properties": {
			"cortical_name": "Vision",
			"cortical_group": "CUSTOM",
			"cortical_id": original_id,
			"neuron_fire_threshold": 1.5,
			"neuron_count": 10,
			"properties": {
				"cortical_mapping_dst": outgoing,
				"neuron_leak_coefficient": 0.2,
			},
		},
		"incoming": [{"source_id": "C", "rules": [{"morphology_id": "projector"}]}],
	}


func _move(cortical_id: StringName, before: Vector3i, after: Vector3i) -> PositionEdit:
	var ids: Array[StringName] = [cortical_id]
	var befores: Array[Vector3i] = [before]
	var afters: Array[Vector3i] = [after]
	return PositionEdit.cortical_3d_moves("Move", ids, befores, afters)
