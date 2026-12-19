extends SceneTree
## Entry point: run with
##   Godot --headless --path godot_source --script res://addons/FeagiCoreIntegration/FeagiCore/Networking/test_response_values.gd
## Single values read the same from the new core (named in an object) and the older one (bare).

var _failures: int = 0


func _initialize() -> void:
	_number("new core", '{"simulation_timestep":0.05}', "simulation_timestep", 0.05)
	_number("older core", "0.05", "simulation_timestep", 0.05)
	_number("whole number", '{"skip_rate":1}', "skip_rate", 1.0)
	_number("older core, whole number", "1", "skip_rate", 1.0)
	_number("trailing null byte", "0.05\u0000", "simulation_timestep", 0.05)
	_number("other field", '{"message":"x"}', "skip_rate", NAN)
	_number("not a number", '{"skip_rate":"1"}', "skip_rate", NAN)
	_number("error text", "NotImplemented", "skip_rate", NAN)
	_number("empty", "", "skip_rate", NAN)
	_check("rules, new core", _output('{"rules":[{"morphology_id":"a"}]}').decode_response_as_value("rules") == [{"morphology_id": "a"}])
	_check("rules, older core", _output('[{"morphology_id":"a"}]').decode_response_as_value("rules") == [{"morphology_id": "a"}])
	_check("no rules is an empty list", _output('{"rules":[]}').decode_response_as_value("rules") == [])
	_check("unreadable rules are not an empty list", _output('{"message":"x"}').decode_response_as_value("rules") == null)
	print("test_response_values: %d failures" % _failures)
	quit(1 if _failures > 0 else 0)


func _output(body: String) -> FeagiRequestOutput:
	return FeagiRequestOutput.response_success(body.to_utf8_buffer(), false)


func _number(what: String, body: String, field: String, expected: float) -> void:
	var got: float = _output(body).decode_response_as_number(field)
	_check("%s: got %s" % [what, got], is_nan(got) if is_nan(expected) else is_equal_approx(got, expected))


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["PASS" if ok else "FAIL", what])
