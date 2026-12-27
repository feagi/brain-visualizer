extends SceneTree
## Studio assistant tools on the desktop events channel: command parsing, the frame ring window,
## reply shaping, and the one-area inspector view state.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_bv_channel.gd

const RenderStatsLib = preload("res://addons/UI_BrainMonitor/RenderStats.gd")
const Commands = preload("res://addons/UI_BrainMonitor/BvChannelCommands.gd")

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_test_parse_inspector_request()
	_test_ring_window()
	_test_ring_restart_and_cap()
	_test_stats_reply_shape()
	_test_inspector_reply()
	_test_area_view_state()
	_test_area_mode_closes_voxel_inspector()
	print("BV channel tests: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		push_error("FAIL: %s (got %s, expected %s)" % [message, str(actual), str(expected)])


func _test_parse_inspector_request() -> void:
	var one: Array = ["BrainMonitor"]
	var two: Array = ["Main", "Split"]
	var bad: Dictionary = Commands.parse_inspector_request({"mode": "sideways"}, one)
	_eq(bad["ok"], false, "unknown mode refused")
	_eq("unknown mode" in str(bad["error"]), true, "unknown mode says so")
	var missing: Dictionary = Commands.parse_inspector_request({"mode": "area"}, one)
	_eq(missing["ok"], false, "area without area_id refused")
	_eq("area_id" in str(missing["error"]), true, "area_id named in the error")
	_eq(Commands.parse_inspector_request({"mode": "area", "area_id": "  "}, one)["ok"], false, "blank area_id refused")
	var single: Dictionary = Commands.parse_inspector_request({"mode": "all"}, one)
	_eq(single["ok"], true, "all on one monitor")
	_eq(single["monitor"], 0, "the only monitor is the default")
	var ambiguous: Dictionary = Commands.parse_inspector_request({"mode": "off"}, two)
	_eq(ambiguous["ok"], false, "monitor required with two monitors")
	_eq("0 = Main, 1 = Split" in str(ambiguous["error"]), true, "error lists the monitors")
	var picked: Dictionary = Commands.parse_inspector_request({"mode": "area", "area_id": "abc", "monitor": 1.0}, two)
	_eq(picked["ok"], true, "monitor 1 of 2")
	_eq(picked["monitor"], 1, "monitor index kept as int")
	_eq(picked["area_id"], "abc", "area id kept")
	_eq(Commands.parse_inspector_request({"mode": "all", "monitor": 2}, two)["ok"], false, "out of range monitor refused")
	_eq(Commands.parse_inspector_request({"mode": "all", "monitor": "x"}, two)["ok"], false, "non-numeric monitor refused")
	_eq(Commands.parse_inspector_request({"mode": "all"}, [])["ok"], false, "no monitors refused")


func _test_ring_window() -> void:
	var ring = RenderStatsLib.new()
	_eq(ring.snapshot(0.0)["samples"], 0, "empty ring has no samples")
	_eq(ring.snapshot(0.0)["frame_ms_avg"], null, "empty ring has no average")
	# Old samples (slow 100 ms frames) end before the 2 s window; recent ones are 10 and 30 ms.
	ring.push_sample(100.0, 100.0)
	ring.push_sample(200.0, 100.0)
	ring.push_sample(3000.0, 10.0)
	ring.push_sample(3500.0, 30.0)
	var snap: Dictionary = ring.snapshot(4000.0)
	_eq(snap["samples"], 2, "entries older than the window are dropped at read time")
	_eq(snap["frame_ms_avg"], 20.0, "average over the window only")
	_eq(snap["frame_ms_worst"], 30.0, "worst over the window only")
	_eq(snap["fps"], 50.0, "fps from the average")
	_eq(snap["span_ms"], 500, "span between the first and last sample")
	var hidden: Dictionary = ring.snapshot(60000.0)
	_eq(hidden["samples"], 0, "a tab with no frames reports no samples, not stale ones")
	_eq(hidden["fps"], null, "no fps without samples")


func _test_ring_restart_and_cap() -> void:
	var ring = RenderStatsLib.new()
	ring.record_frame(1_000_000)
	ring.record_frame(1_016_000)
	ring.record_frame(1_033_000)
	var snap: Dictionary = ring.snapshot(1034.0)
	_eq(snap["samples"], 2, "first call only starts the clock")
	_eq(snap["frame_ms_worst"], 17.0, "frame ms from tick difference")
	ring.restart()
	_eq(ring.snapshot(1034.0)["samples"], 0, "restart clears the samples")
	ring.record_frame(2_000_000)
	_eq(ring.snapshot(2001.0)["samples"], 0, "after restart the first frame only sets the clock")
	for i in RenderStatsLib.MAX_SAMPLES + 50:
		ring.push_sample(5000.0 + i, 5.0)
	_eq(ring.snapshot(5700.0)["samples"], RenderStatsLib.MAX_SAMPLES, "ring is capped")


func _test_stats_reply_shape() -> void:
	var ring: Dictionary = {"samples": 100, "span_ms": 1990, "frame_ms_avg": 16.7, "frame_ms_worst": 40.0, "fps": 59.9}
	var globals: Dictionary = {"max_fps": 60, "cpu_process_ms": 4.0, "draw_calls": 200, "objects": 900, "nodes": 5000}
	var monitors: Array = [
		{"scene": "A", "areas_drawn": 3, "inspector": "all", "suppressed": false, "curves_drawn": 12, "inspector_build_ms": 1.5},
		{"scene": "B", "areas_drawn": 0, "inspector": "area:x", "suppressed": true, "curves_drawn": 0, "inspector_build_ms": 0.0},
	]
	var reply: Dictionary = Commands.stats_reply({"id": "render_stats-7"}, monitors, ring, globals)
	_eq(reply["type"], "render_stats", "reply type")
	_eq(reply["id"], "render_stats-7", "reply echoes the id")
	var rows: Array = reply["monitors"]
	_eq(rows.size(), 2, "one row per monitor")
	_eq(rows[1]["monitor"], 1, "row carries the monitor index")
	_eq(rows[1]["scene"], "B", "row carries the scene name")
	_eq(rows[0]["fps"], 59.9, "ring facts in every row")
	_eq(rows[0]["max_fps"], 60, "engine facts in every row")
	_eq(rows[1]["inspector"], "area:x", "inspector state per monitor")
	_eq(rows[1]["suppressed"], true, "suppressed per monitor")
	_eq(rows[0]["curves_drawn"], 12, "curves per monitor")
	var empty: Dictionary = Commands.stats_reply({"id": "q"}, [], ring, globals)
	_eq((empty["monitors"] as Array).size(), 0, "no monitors, no rows")


func _test_inspector_reply() -> void:
	var ok: Dictionary = Commands.inspector_reply({"id": "ci-1"}, {"ok": true, "state": "all", "suppressed": true, "closed_voxel_inspector": true}, 1, "Split")
	_eq(ok["type"], "connection_inspector", "reply type")
	_eq(ok["ok"], true, "ok")
	_eq(ok["state"], "all", "state")
	_eq(ok["closed_voxel_inspector"], true, "says the voxel inspector was closed")
	_eq(ok["monitor"], 1, "monitor")
	var refused: Dictionary = Commands.inspector_reply({"id": "ci-2"}, {"ok": false, "error": "no such area"}, 0, "A")
	_eq(refused["ok"], false, "refusal passes through")
	_eq(refused["error"], "no such area", "refusal message")
	_eq(refused["id"], "ci-2", "refusal echoes the id")


func _test_area_view_state() -> void:
	var script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd")
	var scene: Control = script.new()
	var renderer_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")
	scene.lines.mapping_renderer = renderer_script.new()
	scene._cortical_visualizations_by_ID[&"area_a"] = null
	_eq(scene.lines.connection_inspector_state(), "off", "starts off")
	_eq(scene.lines.set_connection_inspector_area_view(&"nope"), false, "unknown area refused")
	_eq(scene.lines.connection_inspector_state(), "off", "refusal changes nothing")
	_eq(scene.lines.set_connection_inspector_area_view(&"area_a"), true, "known area accepted")
	_eq(scene.lines.connection_inspector_state(), "area:area_a", "area state")
	_eq(scene.lines.has_connection_inspector_area_view(), true, "area view flag")
	_eq(scene.lines.set_connection_inspector_area_view(&"area_a"), true, "idempotent")
	_eq(scene.lines.mapping_renderer._area_refcount.get(&"area_a", 0), 1, "one request, not two")
	scene.lines.connection_inspector_latched = true
	_eq(scene.lines.connection_inspector_state(), "all", "latch shows as all")
	scene.lines.connection_inspector_latched = false
	scene.lines.clear_connection_inspector_area_view()
	_eq(scene.lines.connection_inspector_state(), "off", "released")
	_eq(scene.lines.mapping_renderer._area_refcount.is_empty(), true, "renderer request released")
	scene.lines.clear_connection_inspector_area_view()
	_eq(scene.lines.connection_inspector_state(), "off", "releasing twice is harmless")
	scene.lines.mapping_renderer.free()
	scene.free()


## UIManager needs the full app to instantiate, so check the command source: the area branch must
## close the live voxel inspector before it sets the view, like the all branch.
func _test_area_mode_closes_voxel_inspector() -> void:
	var source: String = FileAccess.get_file_as_string("res://BrainVisualizer/UI/Parts/ConnectionInspectorSwitch.gd")
	var start: int = source.find("\t\t\"area\":\n\t\t\tif not brain_monitor is UI_BrainMonitor_3DScene")
	var end: int = source.find("\t\t\"off\":", start)
	_eq(start >= 0 and end > start, true, "area branch found")
	var branch: String = source.substr(start, end - start)
	_eq("closed_voxel = _live_voxel_inspector_is_open()" in branch, true, "area records whether the voxel inspector was open")
	_eq(branch.find("clear_live_voxel_inspector()") >= 0 and branch.find("clear_live_voxel_inspector()") < branch.find("set_connection_inspector_area_view(StringName"), true, "area closes it before setting the view")
