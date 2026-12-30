extends "res://tests/support/FakeFeagiTest.gd"
## Composite rules are checked against the rule they map to, and the cache keeps the mapped rule FEAGI accepted.

const RULE := "/v1/morphology/morphology"

var _pattern: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 1), Vector2i(1, 1)]


func _ready() -> void:
	if await boot():
		await _run()
	get_tree().quit(exit_code())


func _run() -> void:
	var cache := FeagiCore.feagi_local_cache.morphologies
	var vectors: Array[Vector3i] = [Vector3i(1, 0, 0)]
	cache.add_defined_vector_morphology("first", vectors, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	cache.add_defined_vector_morphology("second", vectors, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	cache.add_defined_composite_morphology("composite", Vector3i(1, 1, 1), _pattern, "first", BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM)
	var composite: CompositeMorphology = cache.available_morphologies[&"composite"]

	feagi.clear()
	var result: FeagiRequestOutput = await FeagiCore.requests.morphologies.update_composite_morphology("composite", Vector3i(2, 2, 2), _pattern, "second")
	var sent: Array = feagi.bodies("PUT", RULE)
	check("update is sent", result.success and sent.size() == 1 and sent[0]["morphology_parameters"]["composite"]["mapper_morphology"] == "second", result.failed_requirement_key)
	check("cache takes the new mapped rule", composite.mapper_morphology_name == &"second" and composite.source_seed == Vector3i(2, 2, 2), composite.mapper_morphology_name)

	feagi.clear()
	result = await FeagiCore.requests.morphologies.add_composite_morphology("new composite", Vector3i(1, 1, 1), _pattern, "first")
	check("create is sent", result.success and feagi.bodies("POST", RULE).size() == 1 and cache.available_morphologies.has(&"new composite"), result.failed_requirement_key)

	feagi.clear()
	result = await FeagiCore.requests.morphologies.update_composite_morphology("composite", Vector3i(3, 3, 3), _pattern, "no such rule")
	check("unknown mapped rule is not sent", not result.success and result.failed_requirement_key == &"MAPPED_NONEXISTANT" and feagi.requests.is_empty(), result.failed_requirement_key)

	# The new FEAGI core answers "not implemented": that is a failure, and nothing changes
	feagi.failing["PUT " + RULE] = 501
	feagi.failing["POST " + RULE] = 501
	result = await FeagiCore.requests.morphologies.update_composite_morphology("composite", Vector3i(3, 3, 3), _pattern, "first")
	check("refused update is a failure", not result.success and result.has_errored)
	check("refused update leaves the cache alone", composite.mapper_morphology_name == &"second" and composite.source_seed == Vector3i(2, 2, 2), composite.source_seed)
	result = await FeagiCore.requests.morphologies.add_composite_morphology("refused composite", Vector3i(1, 1, 1), _pattern, "first")
	check("refused create is a failure", not result.success and result.has_errored and not cache.available_morphologies.has(&"refused composite"))

	var editor: UIMorphologyOverviews = load("res://BrainVisualizer/UI/GenericElements/Morphology_Views/UIMorphologyOverviews/UIMorphologyOverviews.tscn").instantiate()
	BV.UI.add_child(editor)
	editor.load_morphology(composite)
	await settle()
	feagi.clear()
	editor._update_morphology_button.pressed.emit()
	await settle()
	check("the rule editor sends it and reports the refusal", feagi.bodies("PUT", RULE).size() == 1 and notices().contains("Connectivity rule update failed for composite") and not notices().contains("accepted"), notices())
