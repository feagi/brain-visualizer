extends SceneTree
## An area that fired in any burst since the last look counts, not only one in the newest burst. Without it the live
## connections drop in and out at high burst rates.

const VISION: StringName = &"aWltZwkAAAA="
const SPOT: StringName = &"Y3RzdF9fX+o="

var _failed: bool = false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var sink = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/FEAGIVisualizationSink.gd").new()
	root.add_child(sink)
	await process_frame
	_check(sink.last_fired_ms(VISION) == sink.NEVER_FIRED and sink.last_fired_ms(SPOT) == sink.NEVER_FIRED, "nothing fired yet")
	_burst(sink, VISION)
	_burst(sink, SPOT) # the signal needs a burst to arrive
	_burst(sink, &"")
	var now := Time.get_ticks_msec()
	_check(now - sink.last_fired_ms(VISION) < 500, "the source counts though two bursts came after it")
	_check(now - sink.last_fired_ms(SPOT) < 500, "and so does the destination")
	_check(sink.firing_store.firing_now(String(VISION)) == 0, "neither is in the newest burst")
	sink.queue_free()
	await process_frame
	print("Last fired: %s" % ("FAILED" if _failed else "all passed"))
	quit(1 if _failed else 0)


func _burst(sink: Node, id: StringName) -> void:
	sink.firing_store.begin_burst(sink.store_time_ms())
	if id != &"":
		sink.firing_store.push_arrays(String(id), PackedInt32Array([0]), PackedInt32Array([0]), PackedInt32Array([0]))
	sink._note_firing()


func _check(good: bool, what: String) -> void:
	if not good:
		_failed = true
		push_error(what)
