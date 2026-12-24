extends SceneTree
## godot --headless --path . --script res://BrainVisualizer/UI/Windows/AmalgamationRequest/test_circuit_add_wait.gd

var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL ", what)


func _run() -> void:
	await process_frame
	var core: Node = root.get_node("FeagiCore")
	var states: Dictionary = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/FEAGINetworking.gd").CONNECTION_STATE
	var changes: Array = []
	core.circuit_add_changed.connect(func(adding: bool) -> void: changes.append(adding))

	core.set_adding_circuit(true)
	core.set_adding_circuit(true)
	_check(changes == [true], "starting twice is reported once")

	core._end_circuit_add_if_disconnected(states.HEALTHY, states.RETRYING_STREAM)
	_check(core.is_adding_circuit, "a data stream that is reconnecting keeps the wait")

	core._end_circuit_add_if_disconnected(states.RETRYING_STREAM, states.DISCONNECTED)
	_check(not core.is_adding_circuit and changes == [true, false], "a FEAGI that is gone ends the wait")

	print("PASS" if _failures == 0 else "%d failures" % _failures)
	quit(_failures)
