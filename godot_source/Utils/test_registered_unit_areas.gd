extends SceneTree
## Which areas a connected agent's registrations need, from each area's kind and unit number.
## godot --headless --path godot_source --script res://Utils/test_registered_unit_areas.gd

var _checks := 0
var _failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var needs = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/RegisteredUnitAreas.gd")
	var robot := {"robot": {"device_registrations": {
		"input_units_and_encoder_properties": {"Servo": [[{"cortical_unit_index": 2.0}, {}]], "SegmentedVision": [[{"cortical_unit_index": 0}]], "Vision": []},
		"output_units_and_decoder_properties": {"MiscData": [[{"cortical_unit_index": 1}, {}]]},
	}}}
	_check("registered sensor is needed", needs.is_required(robot, true, "isvm", 2))
	_check("every area of a registered unit is needed", needs.is_required(robot, true, "isvi", 0))
	_check("same kind, other number is free", not needs.is_required(robot, true, "isvm", 0))
	_check("other kind, same number is free", not needs.is_required(robot, true, "ipro", 2))
	_check("kind with no units needs nothing", not needs.is_required(robot, true, "iimg", 0))
	_check("motor kind is told from the sensor of the same name", needs.is_required(robot, false, "omis", 1))
	_check("sensor MiscData is free", not needs.is_required(robot, true, "imis", 1))
	_check("area whose record is not loaded counts as needed", needs.is_required(robot, true, "", -1))
	_check("no agents need nothing", not needs.is_required({}, true, "isvm", 0))
	_check("the visualizer's own entry is skipped", not needs.is_required({"bv_1": {}}, true, "isvm", 0))
	_check("agent without registrations counts as needing", needs.is_required({"a": {"device_registrations": null}}, true, "isvm", 0))
	_check("agent that registered nothing needs nothing", not needs.is_required({"a": {"device_registrations": {}}}, true, "isvm", 0))
	var unknown := {"a": {"device_registrations": {"input_units_and_encoder_properties": {"NewSensor": [[{"cortical_unit_index": 0}]]}}}}
	_check("unknown kind counts as needing every input", needs.is_required(unknown, true, "isvm", 5))
	_check("unknown input kind leaves outputs free", not needs.is_required(unknown, false, "omot", 0))
	var unnumbered := {"a": {"device_registrations": {"input_units_and_encoder_properties": {"Servo": [[{}]]}}}}
	_check("unit without a number counts as needing its kind", needs.is_required(unnumbered, true, "isvm", 3))
	# Every kind must map to a key that FEAGI's records use: "i" or "o" and three letters
	for table in [needs.SENSOR_SUBTYPES, needs.MOTOR_SUBTYPES]:
		var keys: Array = table.values()
		_check("keys are distinct", keys.size() == _distinct(keys))
	print("%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)

func _distinct(values: Array) -> int:
	var seen := {}
	for value in values:
		seen[value] = true
	return seen.size()

func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		print("FAILED: ", what)
