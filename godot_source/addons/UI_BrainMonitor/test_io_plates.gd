extends SceneTree
## Per-agent IO plates: response parsing, plate-pair plan, approved wording, 404 = feature absent.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_io_plates.gd

const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")

const UUID_A: String = "aaaaaaaa-1111-2222-3333-444444444444"
const UUID_B: String = "bbbbbbbb-1111-2222-3333-444444444444"

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_test_scripts_parse()
	_test_three_pairs_one_unassigned_dashed_side()
	_test_hover_strings()
	_test_confirm_and_tooltips()
	_test_move_button()
	_test_delete_lock_registry()
	_test_local_indexes()
	_test_404_leaves_no_plates()
	_test_block_layout()
	_test_template_clusters()
	_test_unassigned_anchor()
	_test_template_topology_in_cache()
	_test_scene_404_has_zero_pairs()
	_test_rebuild_check_is_safe_without_pairs()
	_test_trigger_areas_join_circuits()
	_test_base_share()
	print("IO plates tests: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)


func _eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		push_error("FAIL: %s (got %s, expected %s)" % [message, str(actual), str(expected)])


func _fixture() -> Dictionary:
	return {
		"plates": [
			{"owner_agent_uuid": UUID_A, "label": "Arm", "anchor": [10, 20, 30],
				"input_area_ids": ["iarm001", "iarm002"], "output_area_ids": ["oarm001"], "connected": true},
			{"owner_agent_uuid": UUID_B, "label": null, "anchor": [60, 20, 30],
				"input_area_ids": ["ibee001"], "output_area_ids": [], "connected": false},
		],
		"unassigned": {"input_area_ids": [], "output_area_ids": ["ostray1"]},
	}


func _test_scripts_parse() -> void:
	_expect(load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd") != null, "region plate script parses")
	_expect(load("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd") != null, "3D scene script parses")
	_expect(load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd") != null, "quick menu script parses")


func _test_three_pairs_one_unassigned_dashed_side() -> void:
	var parsed: Dictionary = IOPlatesLib.parse_response(_fixture())
	_expect(bool(parsed["valid"]), "fixture is valid")
	var pairs: Array = parsed["pairs"]
	_eq(pairs.size(), 3, "2 agent pairs + 1 Unassigned = 3 plate pairs")
	var unassigned_count: int = 0
	for spec in pairs:
		if spec["kind"] == IOPlatesLib.KIND_UNASSIGNED:
			unassigned_count += 1
	_eq(unassigned_count, 1, "exactly one Unassigned pair")
	var none_unused: Dictionary = _fixture()
	none_unused["unassigned"] = {"input_area_ids": [], "output_area_ids": []}
	_eq(IOPlatesLib.parse_response(none_unused)["pairs"].size(), 2, "no pair when nothing is unused")
	_eq(pairs[2]["kind"], IOPlatesLib.KIND_UNASSIGNED, "Unassigned pair comes last")
	_eq(pairs[0]["title"], "Arm", "agent plate title is the label")
	_eq(pairs[0]["id_line"], "ID …444444", "named robot has its ID on the line below")
	_eq(pairs[1]["id_line"], "ID …444444", "unnamed robot has its ID on the line below")
	_eq(pairs[1]["title"], "Unnamed robot", "null label falls back to Unnamed robot")
	_eq(pairs[2]["title"], "Unused", "Unassigned title")
	_eq(pairs[2]["label"], "Unused", "Unassigned label")
	var wired: Dictionary = _fixture()
	wired["unassigned"]["wired"] = true
	_eq(IOPlatesLib.parse_response(IOPlatesLib.placed_in_circuits(wired, {}))["pairs"][2]["title"], "Inputs and Outputs", "not called unused when wired straight to an output")
	_eq(pairs[0]["anchor"], Vector3i(10, 20, 30), "agent plate sits at its anchor")
	_eq(pairs[2]["input_dashed"], true, "Unassigned with 0 inputs: INPUT side is dashed")
	_eq(pairs[2]["output_dashed"], false, "Unassigned OUTPUT side holds an area")
	_eq(pairs[1]["output_dashed"], true, "agent with no outputs: OUTPUT side dashed")
	_eq(pairs[0]["input_dashed"], false, "agent with inputs: solid")
	_eq(IOPlatesLib.TAG_INPUT, "INPUT", "input tag")
	_eq(IOPlatesLib.TAG_OUTPUT, "OUTPUT", "output tag")
	# Empty side is drawn by the region builder as the dashed placeholder (rods named *_Wireframe).
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var builder: Node3D = region_script.new()
	var dashed: MeshInstance3D = builder._create_wireframe_placeholder_plate(Vector3(5, 1, 5), "InputPlate", Color(0.1, 0.6, 0.4, 0.35))
	_eq(dashed.name, "InputPlate_Wireframe", "empty side uses the existing dashed placeholder builder")
	_eq(dashed.get_child_count(), 12, "placeholder is 12 edge rods")
	dashed.free()
	builder.free()


func _test_hover_strings() -> void:
	var pairs: Array = IOPlatesLib.parse_response(_fixture())["pairs"]
	_eq(IOPlatesLib.hover_text(pairs[0], "INPUT"), "Agent - Arm (INPUT)", "connected agent input hover")
	_eq(IOPlatesLib.hover_text(pairs[0], "OUTPUT"), "Agent - Arm (OUTPUT)", "connected agent output hover")
	_eq(IOPlatesLib.hover_text(pairs[1], "INPUT"), "Agent - Unnamed robot (INPUT, offline)", "offline agent input hover")
	_eq(IOPlatesLib.hover_text(pairs[1], "OUTPUT"), "Agent - Unnamed robot (OUTPUT, offline)", "offline agent output hover")
	_eq(IOPlatesLib.hover_text(pairs[2], "INPUT"), "Inputs that are not part of a circuit yet", "Unassigned input hover")
	_eq(IOPlatesLib.hover_text(pairs[2], "OUTPUT"), "Outputs that are not part of a circuit yet", "Unassigned output hover")
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var frame: Node3D = region_script.new()
	frame._io_pair_spec = pairs[1]
	_eq(frame.io_pair_hover_text("Input plate"), "Agent - Unnamed robot (INPUT, offline)", "plate frame hover uses the lib wording")
	_eq(frame.io_pair_hover_text("Output plate"), "Agent - Unnamed robot (OUTPUT, offline)", "plate frame output hover")
	frame.free()


func _test_confirm_and_tooltips() -> void:
	var pairs: Array = IOPlatesLib.parse_response(_fixture())["pairs"]
	_eq(IOPlatesLib.area_count(pairs[0]), 3, "N counts the agent's input + output areas")
	_eq(IOPlatesLib.confirm_title("Arm"), "Forget Arm?", "confirm title")
	_eq(IOPlatesLib.confirm_text("Arm", 3),
		"Its 3 IO areas move to Unused and all their connections are removed. This cannot be undone. If Arm connects again, it gets new plates without connections.",
		"confirm text")
	_eq(IOPlatesLib.FORGET_MENU_TEXT, "Forget agent", "forget menu text")
	_eq(IOPlatesLib.FORGET_CONFIRM_TEXT, "Forget", "forget confirm text")
	_eq(IOPlatesLib.CANCEL_BUTTON_TEXT, "Cancel", "cancel button text")
	_eq(IOPlatesLib.FORGET_TOOLTIP, "Forget this agent: move its IO areas to Unused and remove their wiring", "forget tooltip")
	_eq(IOPlatesLib.delete_blocked_tooltip("Arm"), "Assigned to Arm. Forget the agent first to delete it.", "greyed delete tooltip")


func _test_move_button() -> void:
	var pairs: Array = IOPlatesLib.parse_response(_fixture())["pairs"]
	_eq(IOPlatesLib.MOVE_TOOLTIP, "Relocate these IO plates", "move tooltip wording")
	_expect(IOPlatesLib.move_available(pairs[0]), "agent plate offers Move")
	_expect(not IOPlatesLib.move_available(pairs[2]), "Unassigned pair does not offer Move")
	var scene: PackedScene = load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.tscn")
	# Not added to the tree: its _ready needs the app's whole UI
	var menu: Node = scene.instantiate()
	var move_btn: TextureButton = menu.get_node_or_null("WindowPanel/WindowMargin/WindowInternals/ToolbarGrid/Move3D") as TextureButton
	_expect(move_btn != null, "prefab has the Move3D button")
	if move_btn != null:
		menu.show_io_plate_move_button(pairs[0], Callable())
		_expect(move_btn.visible, "Move3D visible on an agent plate")
		_eq(move_btn.tooltip_text, "Relocate these IO plates", "Move3D tooltip on an agent plate")
		menu.show_io_plate_move_button(pairs[2], Callable())
		_expect(not move_btn.visible, "Move3D hidden on the Unassigned pair")
	_expect(menu.has_method("show_io_plate_move_button"), "quick menu has the plate Move hook")
	menu.free()


func _test_delete_lock_registry() -> void:
	IOPlatesLib.register_owners(IOPlatesLib.parse_response(_fixture()))
	_eq(IOPlatesLib.owner_label_for_area("iarm001"), "Arm", "agent area is locked to its owner label")
	_eq(IOPlatesLib.owner_label_for_area("ibee001"), "Unnamed robot", "null-label owner uses the fallback label")
	_eq(IOPlatesLib.owner_label_for_area("ostray1"), "", "Unassigned area is deletable")
	var QM: GDScript = load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd")
	var locked := {"cortical_ID": "iarm001"}
	var free_a := {"cortical_ID": "ostray1"}
	_eq(QM.multi_delete_lock_tooltip([free_a, locked]), "Assigned to Arm. Forget the agent first to delete it.", "multi-select: locked + free -> approved tooltip")
	_eq(QM.multi_delete_lock_tooltip([free_a, {"cortical_ID": "ostray2"}]), "", "multi-select: two free -> unchanged")
	IOPlatesLib.register_owners({"valid": false})
	_eq(IOPlatesLib.owner_label_for_area("iarm001"), "", "feature absent: no lock")


func _test_local_indexes() -> void:
	var body: Dictionary = _fixture()
	body["plates"][0]["local_indexes"] = {"iarm002": 0, "oarm001": 3}
	var parsed: Dictionary = IOPlatesLib.parse_response(body)
	_eq(parsed["pairs"][0]["local_indexes"], {"iarm002": 0, "oarm001": 3}, "plate keeps its local_indexes")
	_eq(parsed["pairs"][1]["local_indexes"], {}, "plate without the field has none")
	IOPlatesLib.register_owners(parsed)
	_eq(IOPlatesLib.local_index_for_area("iarm002"), 0, "differing area reports local index 0")
	_eq(IOPlatesLib.local_index_for_area("oarm001"), 3, "differing output area reports local index 3")
	_eq(IOPlatesLib.local_index_for_area("iarm001"), -1, "area on the same index shows no line")
	_eq(IOPlatesLib.local_index_for_area("ostray1"), -1, "unassigned area shows no line")
	_eq(IOPlatesLib.local_index_text(3), "Robot's own index: 3", "approved line text")
	var bad: Dictionary = _fixture()
	bad["plates"][0]["local_indexes"] = "x"
	_eq(IOPlatesLib.parse_response(bad)["pairs"][0]["local_indexes"], {}, "malformed field is ignored")
	IOPlatesLib.register_owners({"valid": false})
	_eq(IOPlatesLib.local_index_for_area("iarm002"), -1, "feature absent: no line")


func _test_404_leaves_no_plates() -> void:
	_eq(IOPlatesLib.parse_response(IOPlatesLib.all_unused([]))["pairs"].size(), 0, "without inputs and outputs there is no Unused pair")
	for body in [null, {}, {"detail": "Not Found"}, "oops", {"plates": 3, "unassigned": {}}]:
		var parsed: Dictionary = IOPlatesLib.parse_response(body)
		_eq(bool(parsed["valid"]), false, "non-contract body %s is feature absent" % str(body))
		_expect(not parsed.has("pairs"), "no plan for %s" % str(body))


func _test_scene_404_has_zero_pairs() -> void:
	var scene_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd")
	var scene: Node = scene_script.new()
	scene.io_plates.apply_io_plates_response(null)
	_eq(scene.io_plates.get_io_plate_pair_count(), 0, "scene after 404: zero agent/Unassigned plate pairs")
	scene.io_plates.apply_io_plates_response({"detail": "Not Found"})
	_eq(scene.io_plates.get_io_plate_pair_count(), 0, "scene after error body: zero pairs")
	_expect(not IOPlatesLib.is_hosted(scene.io_plates.io_plates_parsed, "iarm001"), "scene hosts no area after 404")
	scene.free()


func _test_rebuild_check_is_safe_without_pairs() -> void:
	var scene_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd")
	var scene: Node = scene_script.new()
	scene.io_plates.rebuild_io_plate_pairs_if_volumes_replaced()
	_eq(scene.io_plates.get_io_plate_pair_count(), 0, "re-host check with no pairs leaves zero pairs")
	scene.free()
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var pair: Node = region_script.new()
	_expect(pair.io_pair_volume(&"iarm001") == null, "pair with no hosted volume reports null")
	pair.free()


func _test_trigger_areas_join_circuits() -> void:
	var body: Dictionary = {"plates": [], "circuits": [{"region_id": "r1", "input_area_ids": ["i1"], "output_area_ids": []}], "unassigned": {}}
	var out: Dictionary = IOPlatesLib.with_modulators(body, {"m2": &"r1", "m1": &"r1", "m3": &"r2"})
	_eq(out["circuits"][0]["input_area_ids"], ["i1", "m1", "m2"], "Trigger areas join the inputs of their circuit, in a fixed order")
	_eq(out["circuits"][1]["region_id"], "r2", "A circuit without inputs of its own gets a plate for them")
	_eq(body["circuits"][0]["input_area_ids"], ["i1"], "FEAGI's answer is not changed")
	IOPlatesLib.register_modulators({"a": {"driver_cortical_id": "x"}, "b": {}, "c": null}, {})
	_eq(IOPlatesLib._drivers, {"a": &"x"}, "Modulators without a trigger area are left out")
	IOPlatesLib.register_modulators({}, {})
	_expect(IOPlatesLib.users_of_modulators([]).is_empty(), "No modulators, no users")


func _test_base_share() -> void:
	var share := func(x: float, z: float) -> float: return load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd").base_share(Vector2(x, z))
	_eq(share.call(1900.0, 280.0), 1.0, "A big circuit has the full base")
	_expect(share.call(11.0, 5.0) < 0.05, "An empty one has almost none")
	_expect(share.call(0.0, 0.0) > 0.0, "But never nothing")


func _entry(id: String, subtype: String, unit: int, subunit: int, size: Vector3, rel: Variant) -> Dictionary:
	return {"id": id, "subtype": subtype, "unit": unit, "subunit": subunit, "size": size, "rel": rel}


func _test_block_layout() -> void:
	# Neutral fixture: group A is a 3x3 grid with template offsets sized for big dimensions but real
	# areas much smaller (center 6x6x1, others 4x4x1). Group B is a single area. Group C is unit 1.
	var entries: Array = [
		_entry("c0", "ixxx", 1, 0, Vector3(4, 4, 1), Vector3(0, 0, 0)),
		_entry("b0", "iaaa", 0, 0, Vector3(6, 2, 2), Vector3(0, 0, 0)),
	]
	var xs: Array = [-70, 0, 150]
	var n: int = 0
	for yi in 3:
		for xi in 3:
			var is_center: bool = xi == 1 and yi == 1
			entries.append(_entry("a%d" % n, "ixxx", 0, n, Vector3(6, 6, 1) if is_center else Vector3(4, 4, 1), Vector3(xs[xi], xs[yi], 0)))
			n += 1
	var out: Dictionary = IOPlatesLib.block_layout(entries, 8.0, 2.0, 2.0, 3.0)
	var c: Dictionary = out["corners"]
	_eq(c["b0"], Vector3(2, 3, 2), "single-area group sits at the block origin on the plate")
	# Block A starts at 2 + 6 + 8 = 16. Columns widths 4, 6, 4 with 8 gaps: cells at 0, 12, 26.
	_eq(c["a0"], Vector3(16, 3, 2), "grid corner member at block start (cell-centered)")
	_eq(c["a1"].x - (c["a0"].x + 4.0), 8.0 + 1.0, "gap column0 -> column1 = 8 (+1 half of the wider center cell)")
	_eq(c["a3"].y - (c["a0"].y + 4.0), 8.0 + 1.0, "row gap is 8 between cells (+1: 4-high member centered in the 6-high middle row)")
	# Center member centered in its cell: cell x 12..18 (width 6) holds a 6-wide member at 12.
	_eq(c["a4"], Vector3(16.0 + 12.0, 3.0 + 12.0, 2.0), "center member sits in the middle cell")
	# Equal gaps (cell edges): center right edge 34 to right column left edge 16+26=42 -> 8.
	_eq(c["a2"].x - (c["a4"].x + 6.0), 8.0, "gap center -> right column is exactly 8")
	_eq(c["a4"].x - (c["a0"].x + 4.0), 8.0, "gap left column -> center is exactly 8")
	_eq(c["a1"].x, 16.0 + 12.0 + 1.0, "4-wide middle-column member is centered in the 6-wide column cell")
	# Block spans 4+8+6+8+4 = 30 -> ends at 46; c0 at 46 + 8 = 54.
	_eq(c["c0"].x, 54.0, "next unit's block follows 8 voxels after the previous block")
	_eq(out["plate_width"], 2.0 + 6.0 + 8.0 + 30.0 + 8.0 + 4.0 + 2.0, "plate width fits all blocks, buffers, margins")
	_eq(out["plate_depth"], 2.0 + 2.0 + 2.0, "plate depth fits the deepest block plus margins")
	# No overlap between any two areas (x/y boxes).
	var sizes: Dictionary = {}
	for e in entries:
		sizes[e["id"]] = e["size"]
	var overlap: bool = false
	var ids: Array = c.keys()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var p: Vector3 = c[ids[i]]
			var q: Vector3 = c[ids[j]]
			var sp: Vector3 = sizes[ids[i]]
			var sq: Vector3 = sizes[ids[j]]
			if p.x < q.x + sq.x and q.x < p.x + sp.x and p.y < q.y + sq.y and q.y < p.y + sp.y and p.z < q.z + sq.z and q.z < p.z + sp.z:
				overlap = true
	_expect(not overlap, "no two areas overlap")
	# Single-axis group (template varies only in x) becomes a compact row with 8 gaps.
	var row: Dictionary = IOPlatesLib.block_layout([
		_entry("r0", "izzz", 0, 0, Vector3(4, 4, 1), Vector3(-100, 0, 0)),
		_entry("r1", "izzz", 0, 1, Vector3(4, 4, 1), Vector3(100, 0, 0)),
	], 8.0, 2.0, 2.0, 3.0)
	_eq(row["corners"]["r1"].x - row["corners"]["r0"].x, 12.0, "single-axis group is a compact row (4 + 8)")
	# Missing template for a multi-area group falls back to a row, never stacked.
	var fb: Dictionary = IOPlatesLib.block_layout([
		_entry("p", "iyyy", 0, 0, Vector3(4, 4, 1), null),
		_entry("q", "iyyy", 0, 1, Vector3(4, 4, 1), null),
	], 8.0, 2.0, 2.0, 3.0)
	_expect(fb["corners"]["q"].x >= fb["corners"]["p"].x + 4.0, "group without template falls back to a row")
	_eq(IOPlatesLib.block_layout([], 8.0, 2.0, 2.0, 3.0)["plate_width"], 0.0, "empty input gives zero width")


func _test_unassigned_anchor() -> void:
	# Core plate: world center (100, 5, -40), size (60, 0.4, 30) -> x 70..130, Godot z -55..-25,
	# FEAGI z front = 25 (z negated), back = 55.
	var core_center := Vector3(100, 5, -40)
	var core_size := Vector3(60, 0.4, 30)
	var width: float = 50.0
	var anchor: Vector3i = IOPlatesLib.unassigned_anchor_feagi(core_center, core_size, width)
	var right_edge: float = float(anchor.x) + width
	_eq(70.0 - right_edge, 20.0, "Unassigned right edge sits 20 voxels left of the core plate")
	_eq(anchor.z, 25 + 30 + 20, "Unassigned front edge is set back by core depth + 20")
	# No overlap: x ranges disjoint, and z ranges disjoint too.
	_expect(right_edge < 70.0, "no x overlap with the core plate")
	_expect(float(anchor.z) >= 55.0, "Unassigned starts behind the core plate's back edge")


func _test_template_topology_in_cache() -> void:
	var topo := {"0": {"relative_position": [-70, -70, 0], "dimensions": [32, 32, 1]}, 4: {"relative_position": [0, 0, 0], "dimensions": [1, 1, 1]}}
	_eq(IOPlatesLib.template_relative_position(topo, 0), Vector3(-70, -70, 0), "string-keyed topology read by int index")
	_eq(IOPlatesLib.template_relative_position(topo, 4), Vector3(0, 0, 0), "int-keyed topology read")
	_eq(IOPlatesLib.template_relative_position(topo, 7), null, "unknown subunit gives null")
	var cache_script: Script = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/FEAGILocalCache.gd")
	var cache: Object = cache_script.new()
	cache.update_templates_from_FEAGI({"types": {
		"IPU": {"supported_devices": {"inxt": {"description": "Neutral", "structure": "asymmetric", "resolution": [1, 1, 1], "unit_default_topology": topo}}},
		"OPU": {"supported_devices": {}},
	}})
	var template = cache.IPU_templates.get(&"inxt")
	_expect(template != null, "cache keeps the IPU template")
	if template != null:
		_eq(IOPlatesLib.template_relative_position(template.unit_default_topology, 0), Vector3(-70, -70, 0), "cache keeps the template topology")


func _test_template_clusters() -> void:
	# Real segmented-vision template numbers: min corners and default sizes.
	var cs: Array = [-70, 60, 150]
	var entries: Array = []
	var n: int = 0
	for yi in 3:
		for xi in 3:
			var center: bool = xi == 1 and yi == 1
			var rel := Vector3(0, 0, 0) if center else Vector3(cs[xi] if xi != 1 else 60, cs[yi] if yi != 1 else 60, 0)
			if not center and xi == 1:
				rel.x = 60
			if not center and yi == 1:
				rel.y = 60
			var tdim := Vector3(128, 128, 3) if center else Vector3(32, 32, 1)
			# Real areas are smaller than the template (center 12, others 6).
			var real := Vector3(12, 12, 3) if center else Vector3(6, 6, 1)
			var e: Dictionary = _entry("s%d" % n, "isvi", 0, n, real, rel)
			e["tdim"] = tdim
			entries.append(e)
			n += 1
	# Subunit 4 is the template center (0,0,0); the others use the file's corners.
	var out: Dictionary = IOPlatesLib.block_layout(entries, 8.0, 2.0, 2.0, 3.0)
	var c: Dictionary = out["corners"]
	var xs: Dictionary = {}
	var ys: Dictionary = {}
	for k in c:
		xs[snappedf(c[k].x + (0.0), 0.01)] = true
	# Columns by x: center member sits strictly between the left and right members of its row.
	_expect(c["s4"].x > c["s3"].x + 6.0 and c["s5"].x > c["s4"].x + 12.0, "center member is in the middle column of its row")
	_expect(c["s4"].y > c["s1"].y + 6.0 and c["s7"].y > c["s4"].y + 12.0, "center member is in the middle row of its column")
	_eq(c["s1"].x + 3.0, c["s4"].x + 6.0, "middle-column peripheral is centered over the center member")
	_eq(c["s3"].y + 3.0, c["s4"].y + 6.0, "middle-row peripheral is centered beside the center member")
	var col_starts: Dictionary = {}
	for k in c:
		col_starts[snappedf(c[k].x - (6.0 if k == "s4" else 3.0) * 0.0, 0.01)] = true
	_eq(c["s2"].x - (c["s4"].x + 12.0), 8.0, "right column 8 from center cell")
	_eq(c["s4"].x - (c["s0"].x + 6.0), 8.0, "center cell 8 from left column")
	_eq(out["plate_depth"], 2.0 + 3.0 + 2.0, "one z layer")
	# Touching but not overlapping intervals stay separate: [0,10] and [10,20].
	var t: Dictionary = IOPlatesLib.block_layout([
		_t_entry("u0", 0, Vector3(0, 0, 0), Vector3(10, 4, 1)),
		_t_entry("u1", 1, Vector3(10, 0, 0), Vector3(10, 4, 1)),
		_t_entry("u2", 2, Vector3(5, 20, 0), Vector3(10, 4, 1)),
	], 8.0, 2.0, 2.0, 3.0)
	# u0 and u1 touch (separate columns, 8 apart); u2 overlaps both in x so it shares... it merges
	# [0,10] and [5,15] and then [10,20] overlaps [5,15] -> one column; check u0.x == u1.x then.
	_eq(t["corners"]["u0"].x, t["corners"]["u1"].x, "chain of overlaps merges into one cluster")
	var tt: Dictionary = IOPlatesLib.block_layout([
		_t_entry("v0", 0, Vector3(0, 0, 0), Vector3(10, 4, 1)),
		_t_entry("v1", 1, Vector3(10, 0, 0), Vector3(10, 4, 1)),
	], 8.0, 2.0, 2.0, 3.0)
	_eq(tt["corners"]["v1"].x - tt["corners"]["v0"].x, 18.0, "touching intervals stay separate (10 + 8 gap)")


func _t_entry(id: String, sub: int, rel: Vector3, tdim: Vector3) -> Dictionary:
	var e: Dictionary = _entry(id, "ittt", 0, sub, Vector3(10, 4, 1), rel)
	e["tdim"] = tdim
	return e
