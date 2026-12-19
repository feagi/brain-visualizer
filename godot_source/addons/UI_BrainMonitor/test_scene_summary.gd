extends SceneTree
## Scene summary for assistants: plate rows from drawn nodes, counts, area ids on request only, reply frame.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_scene_summary.gd

const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const SceneSummaryLib = preload("res://addons/UI_BrainMonitor/SceneSummary.gd")

const UUID_A: String = "aaaaaaaa-1111-2222-3333-444444444444"

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_test_plate_rows()
	_test_summarize_and_ids_on_request()
	_test_reply_frame()
	print("Scene summary tests: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		push_error("FAIL: %s (got %s, expected %s)" % [message, str(actual), str(expected)])


func _pairs() -> Array:
	var body: Dictionary = {
		"plates": [{"owner_agent_uuid": UUID_A, "label": "Alpha", "anchor": [10, 20, 30],
			"input_area_ids": ["in1", "in2", "in3"], "output_area_ids": ["out1"], "connected": true}],
		"unassigned": {"input_area_ids": [], "output_area_ids": ["out9"]},
	}
	return IOPlatesLib.parse_response(body)["pairs"]


## A plate node holding [param spec], with [param drawn] ids standing in for built volumes.
func _plate(spec: Dictionary, drawn: Array) -> Node3D:
	var script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var node: Node3D = script.new()
	node._io_pair_spec = spec
	for id in drawn:
		node._cortical_area_visualizations[StringName(id)] = null
	return node


func _test_plate_rows() -> void:
	var pairs: Array = _pairs()
	# in3 is in the plan but not drawn: the summary reports what is drawn.
	var agent: Node3D = _plate(pairs[0], ["in1", "in2", "out1"])
	var un: Node3D = _plate(pairs[1], [])
	var row: Dictionary = SceneSummaryLib.plate_row(agent, false)
	_eq(row["kind"], "agent", "agent kind")
	_eq(row["title"], "Alpha", "title")
	_eq(row["owner_agent_uuid"], UUID_A, "owner uuid")
	_eq(row["connected"], true, "connected")
	_eq(row["in_tree"], false, "node not in tree")
	_eq(row["visible"], false, "not visible when not in tree")
	_eq(row["input_areas"], 2, "only drawn inputs counted")
	_eq(row["output_areas"], 1, "outputs drawn")
	_eq(row["dashed"], [], "agent sides solid")
	_eq(row["anchor"], [10, 20, 30], "anchor")
	_eq(row.has("input_area_ids"), false, "no ids by default")
	var un_row: Dictionary = SceneSummaryLib.plate_row(un, true)
	_eq(un_row["kind"], "unassigned", "unassigned kind")
	_eq(un_row["dashed"], ["input"], "Unassigned with no inputs: input side dashed")
	_eq(un_row["input_area_ids"], [], "ids present when asked")
	agent.free()
	un.free()


func _test_summarize_and_ids_on_request() -> void:
	var pairs: Array = _pairs()
	var agent: Node3D = _plate(pairs[0], ["in1", "in2", "out1"])
	var un: Node3D = _plate(pairs[1], ["out9"])
	var summary: Dictionary = SceneSummaryLib.summarize([agent, un], [], ["scene1", "in1"], false)
	_eq(summary["areas_drawn"], 5, "distinct drawn areas: scene1, in1, in2, out1, out9")
	_eq(summary["regions_drawn"], 0, "no region frames")
	_eq((summary["plates"] as Array).size(), 2, "two plate rows")
	_eq((summary["plates"][0] as Dictionary).has("input_area_ids"), false, "no ids without request")
	var with_ids: Dictionary = SceneSummaryLib.summarize([agent, un], [], [], true)
	_eq(with_ids["plates"][0]["input_area_ids"], ["in1", "in2"], "ids on request")
	var merged: Dictionary = SceneSummaryLib.merge([summary, with_ids])
	_eq(merged["monitors"], 2, "two monitors merged")
	_eq((merged["plates"] as Array).size(), 4, "plates concatenated")
	_eq(merged["plates"][3]["monitor"], 1, "rows say which monitor drew them")
	agent.free()
	un.free()


class FakeMonitor extends Node:
	var seen_include: bool = false
	func scene_summary(include_ids: bool) -> Dictionary:
		seen_include = include_ids
		return {"areas_drawn": 7, "regions_drawn": 1, "plates": [{"title": "P"}], "region_plates": []}


func _test_reply_frame() -> void:
	var monitor := FakeMonitor.new()
	var reply: Dictionary = SceneSummaryLib.build_reply({"type": "scene_summary_request", "id": "scene-4", "include_area_ids": true}, [monitor])
	_eq(reply["type"], "scene_summary", "reply type")
	_eq(reply["id"], "scene-4", "reply echoes the request id")
	_eq(monitor.seen_include, true, "include_area_ids passed through")
	_eq(reply["areas_drawn"], 7, "counts carried")
	_eq(reply["plates"][0]["monitor"], 0, "plate tagged with monitor")
	var empty: Dictionary = SceneSummaryLib.build_reply({"id": "x"}, [])
	_eq(empty["areas_drawn"], 0, "no monitors: zero counts")
	monitor.free()
