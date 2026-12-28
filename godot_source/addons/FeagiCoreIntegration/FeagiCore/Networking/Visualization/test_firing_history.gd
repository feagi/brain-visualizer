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
	var whole := {"eye": {"frames": [frame.call(12.0, [[1.0, 0.0, 0.0]])]}}
	History.add_page(whole, {"eye": {"frames": [frame.call(12.0, [[2.0, 0.0, 0.0]]), frame.call(13.0, [[3.0, 0.0, 0.0]])]}, "late": {"frames": [frame.call(13.0, [])]}})
	var frames: Array = whole.eye.frames
	_check(frames.size() == 2 and frames[0].voxels.size() == 2 and frames[1].voxels.size() == 1 and whole.has("late"), "a burst cut by a page boundary is one burst again")
	_failing_second_page(History)
	_failing_third_page(History)
	await _stop_while_asking(History)
	if _failed == 0:
		print("PASS: the firing history")
	quit(mini(_failed, 1))


## The first page is cut off and asking for the rest fails: what the first page told stays.
func _failing_second_page(History: GDScript) -> void:
	var server := TCPServer.new() # listening only to find a port nobody else has, then closed
	server.listen(0, "127.0.0.1")
	var port := server.get_local_port()
	server.stop()
	var history: Node = History.new(null)
	history._address = "http://127.0.0.1:%d" % port
	var frames := [{"burst": 12.0, "voxels": [[1.0, 0.0, 0.0]]}, {"burst": 13.0, "voxels": []}]
	var answer := {"current_burst": 13.0, "truncated": true, "next_since": 11.0, "areas": {"eye": {"frames": frames.duplicate(true)}}}
	history._follow_pages(HTTPClient.new(), PackedStringArray(), ["eye"], answer, 10)
	_check(answer["areas"]["eye"]["frames"] == frames, "a second page that can't be read keeps the first page's bursts")
	history.free()


## The first page is read again from the older end, and the page after that fails: its newest bursts stay.
func _failing_third_page(History: GDScript) -> void:
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var port := server.get_local_port()
	var older := {"current_burst": 14.0, "truncated": true, "next_since": 12.0, "next_skip": 1, "areas": {"eye": {"frames": [{"burst": 11.0, "voxels": [[0.0, 0.0, 0.0]]}]}}}
	var answering := Thread.new()
	answering.start(_answer_once.bind(server, JSON.stringify(older)))
	var history: Node = History.new(null)
	history._address = "http://127.0.0.1:%d" % port
	var newest := [{"burst": 13.0, "voxels": [[1.0, 0.0, 0.0]]}, {"burst": 14.0, "voxels": [[2.0, 0.0, 0.0]]}]
	var answer := {"current_burst": 14.0, "truncated": true, "next_since": 11.0, "areas": {"eye": {"frames": newest.duplicate(true)}}}
	history._follow_pages(HTTPClient.new(), PackedStringArray(), ["eye"], answer, 10)
	answering.wait_to_finish()
	var bursts: Array = (answer["areas"]["eye"]["frames"] as Array).map(func(frame: Dictionary) -> int: return int(frame["burst"]))
	_check(bursts == [11, 13, 14], "a third page that can't be read keeps the newest bursts (%s)" % str(bursts))
	history.free()


## Answers one question with [param body], then listens no more.
func _answer_once(server: TCPServer, body: String) -> void:
	var until := Time.get_ticks_msec() + 5000
	while not server.is_connection_available() and Time.get_ticks_msec() < until:
		OS.delay_msec(1)
	var open := server.take_connection()
	server.stop()
	if open == null:
		return
	while open.get_available_bytes() == 0 and Time.get_ticks_msec() < until:
		OS.delay_msec(1)
		open.poll()
	OS.delay_msec(20)
	open.get_data(open.get_available_bytes())
	open.put_data(("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s" % [body.to_utf8_buffer().size(), body]).to_utf8_buffer())
	OS.delay_msec(200)
	open.disconnect_from_host()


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
