extends SceneTree
## Run: godot --headless --path godot_source -s res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/test_firing_history.gd

var _failed: int = 0

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var History: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/FiringHistory.gd")
	var frame := func(burst: float, voxels: Array, memory: Array = []) -> Dictionary:
		return {"burst": burst, "voxels": voxels, "memory_neuron_ids": memory}
	var areas := {
		"eye": {"frames": [frame.call(10.0, [[9.0, 9.0, 9.0]]), frame.call(11.0, [[1.0, 2.0, 3.0]]), frame.call(12.0, []), frame.call(13.0, [[4.0, 5.0, 6.0], [7.0, 8.0, 9.0]])]},
		"quiet": {"frames": [frame.call(10.0, []), frame.call(11.0, []), frame.call(12.0, []), frame.call(13.0, [])]},
		"memory": {"frames": [frame.call(10.0, []), frame.call(11.0, []), frame.call(12.0, [], [5.0, 6.0]), frame.call(13.0, [])]},
	}
	var fired: Dictionary = History.what_fired(areas, 10)
	var eye: Dictionary = fired.areas.eye
	_check(eye.x == PackedInt32Array([1, 4, 7]) and eye.y == PackedInt32Array([2, 5, 8]) and eye.z == PackedInt32Array([3, 6, 9]), "every new firing is in, the burst seen before is not")
	_check(eye.most == 2, "the busiest burst counts, not the sum")
	_check(not fired.areas.has("quiet"), "an area that did not fire is left out")
	_check(fired.areas.memory.most == 2 and fired.areas.memory.x.is_empty(), "memory neurons have no place but count")
	_check(fired.missed == 0, "nothing was missed")
	_check(History.what_fired(areas, 5).missed == 4, "bursts that FEAGI no longer has are counted")
	_check(History.stream_leaves_out(22.0, 40.0, false), "22 of 40 leaves bursts out")
	_check(not History.stream_leaves_out(40.0, 40.0, false) and not History.stream_leaves_out(14.0, 15.0, false), "a full stream does not")
	_check(History.stream_leaves_out(38.0, 41.0, true) and not History.stream_leaves_out(38.0, 41.0, false), "once on, it stays on until the stream is clearly full")
	await _stop_while_asking(History)
	if _failed == 0:
		print("PASS: the firing history")
	quit(mini(_failed, 1))


## FEAGI accepts the question and never answers. Stopping then must not hold up the app.
func _stop_while_asking(History: GDScript) -> void:
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var history: Node = History.new(null)
	root.add_child(history)
	history.set_process(false) # it would end the thread itself: no brain is loaded here
	history._areas = PackedStringArray(["eye"])
	history._thread = Thread.new()
	history._thread.start(history._ask_on_and_on.bind("http://127.0.0.1:%d" % server.get_local_port(), PackedStringArray()))
	var until := Time.get_ticks_msec() + 5000
	while not server.is_connection_available() and Time.get_ticks_msec() < until:
		await process_frame
	var open := server.take_connection()
	await create_timer(0.2).timeout
	var began := Time.get_ticks_msec()
	history.stop()
	_check(open != null and Time.get_ticks_msec() - began < 50 and not history.is_running, "stopping does not wait for an answer")
	while history._thread.is_alive() and Time.get_ticks_msec() < until:
		await process_frame
	_check(Time.get_ticks_msec() - began < 1500, "and the thread ends soon (%d ms)" % (Time.get_ticks_msec() - began))
	history.queue_free()
	await process_frame


func _check(ok: bool, what: String) -> void:
	print("ok   " + what if ok else "FAIL " + what)
	_failed += int(not ok)
