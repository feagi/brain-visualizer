extends SceneTree
## When the user is asked whether to go on and says no, nothing is reported as failed: not by a drag resize,
## not by the classifier window, and an undo step stays to be tried again.


## Answers every area write with the same result.
class FakeAreas extends AreaRequests:
	var answer: FeagiRequestOutput = null
	var first: Array[FeagiRequestOutput] = [] ## Given one by one, before [member answer]

	func update_cortical_area(_editing_ID: StringName, _properties: Dictionary, _refresh_cache_from_server: bool = true) -> FeagiRequestOutput:
		return answer if first.is_empty() else first.pop_front()


class FakeMappings extends MappingRequests:
	var answer: FeagiRequestOutput = null

	func set_mappings_between_corticals(_source_area: AbstractCorticalArea, _destination_area: AbstractCorticalArea, _mappings: Array[SingleMappingDefinition], _say_if_refused: bool = true) -> FeagiRequestOutput:
		return answer


class FakeMappingSet:
	var mappings: Array = []


class FakeWindowManager extends Node:
	var popups: int = 0

	func spawn_popup(_definition: ConfigurablePopupDefinition) -> void:
		popups += 1


class FakeClassifierWindow extends WindowEditClassifier:
	var said: PackedStringArray = []
	var area: AbstractCorticalArea = CustomCorticalArea.new(&"a", &"A", Vector3i.ONE, null)

	func _cached_area(_area_id: StringName) -> AbstractCorticalArea:
		return area

	func _associative_mapping_set() -> Array[SingleMappingDefinition]:
		var mapping := SingleMappingDefinition.new(null, Vector3i.ONE, 1.0, true, 1.0, 1.0, 1.0, 0)
		return [mapping]

	func _notify_failure(message: String) -> void:
		said.append(message)


var _failed: int = 0


func _initialize() -> void:
	await process_frame
	var core: Node = root.get_node("FeagiCore")
	var areas := FakeAreas.new()
	var mappings := FakeMappings.new()
	core.requests.areas = areas
	core.requests.mappings = mappings
	var window_manager := _fake_window_manager()

	var no_resize := FeagiRequestOutput.requirement_fail("USER_CANCELLED_RESIZE")
	var no_all_to_all := FeagiRequestOutput.requirement_fail(&"USER_CANCELLED_ALL_TO_ALL")
	var refused := FeagiRequestOutput.requirement_fail("NOT_READY")
	_check("saying no to a resize is the user's answer", no_resize.user_declined)
	_check("saying no to all to all is the user's answer", no_all_to_all.user_declined)
	_check("a refusal is not", not refused.user_declined)

	await _test_undo(areas, no_resize, refused)
	await _test_drag_resize(areas, window_manager, no_resize, refused)
	await _test_classifier(mappings, no_all_to_all, refused)
	await _test_half_done_step(areas, no_resize, refused)
	await _test_copy(mappings, no_all_to_all, refused)

	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _test_undo(areas: FakeAreas, declined: FeagiRequestOutput, refused: FeagiRequestOutput) -> void:
	var parts: Array[Dictionary] = [{"kind": GenomeChangeLog.AREA, "id": "a", "before": {"cortical_dimensions": [1, 1, 1]}, "after": {"cortical_dimensions": [2, 2, 2]}}]
	var edit := GenomeChangeEdit.new("resize of A", parts)

	areas.answer = refused
	var outcome: Dictionary = await GenomeChangeApplier.apply(edit, false)
	_check("a refused undo fails", not outcome["ok"] and not outcome["declined"])

	areas.answer = declined
	outcome = await GenomeChangeApplier.apply(edit, false)
	_check("a declined undo says so", not outcome["ok"] and outcome["declined"])

	var ui := UIManager.new()
	ui.genome_history.set_accepting(true)
	ui.genome_history.record(edit)
	_check("the step is in the history", ui.genome_history.peek_undo() == edit)
	for attempt in 2: # a second failure drops a step
		await ui.undo.run_position_history(false)
	_check("a step declined twice stays", ui.genome_history.peek_undo() == edit)
	ui.undo._waiting_history.assign([false, true])
	await ui.undo.run_position_history(false)
	_check("keys pressed meanwhile are dropped with the no", ui.undo._waiting_history.is_empty())
	ui.free()


func _test_drag_resize(areas: FakeAreas, window_manager: FakeWindowManager, declined: FeagiRequestOutput, refused: FeagiRequestOutput) -> void:
	var scene := UI_BrainMonitor_3DScene.new()
	var session := UI_BrainMonitor_TransformSession.new(scene)
	for answer: FeagiRequestOutput in [declined, refused]:
		var area := CustomCorticalArea.new(&"a", &"A", Vector3i.ONE, null)
		areas.answer = answer
		session._manipulation_area = area
		await session._apply_resize(Vector3i(2, 2, 2))
		_check("the old size is back after %s" % answer.failed_requirement_key, area.dimensions_3D == Vector3i.ONE)
		_check("only a refusal is reported (%s)" % answer.failed_requirement_key, window_manager.popups == (0 if answer.user_declined else 1))
	session.free()
	scene.free()


func _test_classifier(mappings: FakeMappings, declined: FeagiRequestOutput, refused: FeagiRequestOutput) -> void:
	var window := FakeClassifierWindow.new()
	window._editing_classifier = GenomeClassifier.new(&"c", &"C", Vector2i.ZERO, Vector3i.ZERO)
	mappings.answer = declined
	var applied: bool = await window._apply_associative_section()
	_check("a declined change is not applied", not applied)
	_check("and not reported", window.said.is_empty())
	mappings.answer = refused
	await window._apply_associative_section()
	_check("a refusal is reported", window.said.size() == 1)
	window.free()


## A step of two areas where the second is declined after the first was written.
func _test_half_done_step(areas: FakeAreas, declined: FeagiRequestOutput, refused: FeagiRequestOutput) -> void:
	var parts: Array[Dictionary] = []
	for id: String in ["a", "b"]:
		parts.append({"kind": GenomeChangeLog.AREA, "id": id, "before": {"cortical_dimensions": [1, 1, 1]}, "after": {"cortical_dimensions": [2, 2, 2]}})
	var edit := GenomeChangeEdit.new("resize of 2 areas", parts)
	var written := FeagiRequestOutput.response_success(PackedByteArray(), false)

	areas.first = [written, declined, written]
	var outcome: Dictionary = await GenomeChangeApplier.apply(edit, false)
	_check("the written area was put back, so the no is all there is", outcome["declined"] and areas.first.is_empty())

	areas.first = [written, declined, refused]
	outcome = await GenomeChangeApplier.apply(edit, false)
	_check("an area that could not be put back is a failed step", not outcome["ok"] and not outcome["declined"])


func _test_copy(mappings: FakeMappings, declined: FeagiRequestOutput, refused: FeagiRequestOutput) -> void:
	var original := CustomCorticalArea.new(&"a", &"A", Vector3i.ONE, null)
	var copy := CustomCorticalArea.new(&"b", &"B", Vector3i.ONE, null)
	original._recursive_mappings[original] = FakeMappingSet.new()
	mappings.answer = declined
	_check("a declined connection is not one that failed to copy", await CircuitCopy.connect_missing({original: copy}) == 0)
	mappings.answer = refused
	_check("a refused one is", await CircuitCopy.connect_missing({original: copy}) == 1)


func _fake_window_manager() -> FakeWindowManager:
	var parent: Node = root
	for node_name in ["BrainVisualizer", "UIManager", "FloatingWindowsLayer"]:
		var node := Node.new()
		node.name = node_name
		parent.add_child(node)
		parent = node
	var fake := FakeWindowManager.new()
	fake.name = "WindowManager"
	parent.add_child(fake)
	return fake


func _check(what: String, condition: bool) -> void:
	if condition:
		print("ok   " + what)
		return
	print("FAIL " + what)
	_failed += 1
