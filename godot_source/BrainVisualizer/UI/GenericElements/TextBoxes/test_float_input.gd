extends SceneTree
## A number below the lowest is raised to it, or refused where that would do something nobody asked for.
## Run: godot --headless -s res://BrainVisualizer/UI/GenericElements/TextBoxes/test_float_input.gd

var _failures: int = 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for refuses: bool in [false, true]:
		var field := FloatInput.new()
		field.min_value = 0.1
		field.max_value = 1000.0
		field.number_decimal_places = 2
		field.refuses_below_min = refuses
		root.add_child(field)
		var sent: Array[float] = []
		field.float_confirmed.connect(func(value: float) -> void: sent.append(value))
		field.current_float = 25.0
		for typed: String in ["-5", "0", "0.05"]:
			_type(field, typed)
			_check("%s is %s" % [typed, "refused" if refuses else "raised"], field.text, "25.00" if refuses else "0.10")
		_check("what was sent for them", sent, [] as Array[float] if refuses else [0.1, 0.1, 0.1] as Array[float])
		_type(field, "0.1")
		_check("the lowest is allowed", field.text, "0.10")
		_type(field, "5000")
		_check("above the highest", field.text, "1000.00")
		_check("both were sent", sent.slice(-2), [0.1, 1000.0] as Array[float])
		field.current_float = 0.05
		_check("a value that BV sets", field.text, "0.05" if refuses else "0.10")
		field.queue_free()
	var rate := FloatInput.new()
	rate.min_value = 0.1
	rate.refuses_below_min = true
	_check("says why", rate._note_for("-5", ""), "0.1 is the lowest value allowed here. The old value stays.")
	_check("not a number", rate._note_for("abc", ""), "\"abc\" is not a number. The old value stays.")
	rate.free()
	print("PASS" if _failures == 0 else "FAIL")
	quit(1 if _failures > 0 else 0)


func _type(field: FloatInput, typed: String) -> void:
	field.text = typed
	field.text_changed.emit(typed)
	field.text_submitted.emit(typed)


func _check(what: String, got: Variant, wanted: Variant) -> void:
	if got != wanted:
		_failures += 1
		push_error("FAIL %s: got %s, wanted %s" % [what, got, wanted])
