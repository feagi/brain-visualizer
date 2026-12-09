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
	_test_delete_lock_registry()
	_test_404_leaves_no_plates()
	_test_scene_404_has_zero_pairs()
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
	_eq(pairs[2]["kind"], IOPlatesLib.KIND_UNASSIGNED, "Unassigned pair comes last")
	_eq(pairs[0]["title"], "Arm", "agent plate title is the label")
	_eq(pairs[1]["title"], "Agent bbbbbbbb", "null label falls back to Agent + 8 chars of uuid")
	_eq(pairs[2]["title"], "Unassigned", "Unassigned title")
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
	_eq(IOPlatesLib.hover_text(pairs[1], "INPUT"), "Agent - Agent bbbbbbbb (INPUT, offline)", "offline agent input hover")
	_eq(IOPlatesLib.hover_text(pairs[1], "OUTPUT"), "Agent - Agent bbbbbbbb (OUTPUT, offline)", "offline agent output hover")
	_eq(IOPlatesLib.hover_text(pairs[2], "INPUT"), "Unassigned IO (INPUT)", "Unassigned input hover")
	_eq(IOPlatesLib.hover_text(pairs[2], "OUTPUT"), "Unassigned IO (OUTPUT)", "Unassigned output hover")
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var frame: Node3D = region_script.new()
	frame._io_pair_spec = pairs[1]
	_eq(frame.io_pair_hover_text("Input plate"), "Agent - Agent bbbbbbbb (INPUT, offline)", "plate frame hover uses the lib wording")
	_eq(frame.io_pair_hover_text("Output plate"), "Agent - Agent bbbbbbbb (OUTPUT, offline)", "plate frame output hover")
	frame.free()


func _test_confirm_and_tooltips() -> void:
	var pairs: Array = IOPlatesLib.parse_response(_fixture())["pairs"]
	_eq(IOPlatesLib.area_count(pairs[0]), 3, "N counts the agent's input + output areas")
	_eq(IOPlatesLib.confirm_title("Arm"), "Unlock Arm's IO areas?", "confirm title")
	_eq(IOPlatesLib.confirm_text("Arm", 3),
		"Its 3 IO areas move to the Unassigned plates and all their connections are removed. This cannot be undone. If Arm connects again, it takes these areas back without their connections.",
		"confirm text")
	_eq(IOPlatesLib.UNLOCK_BUTTON_TEXT, "Unlock", "unlock button text")
	_eq(IOPlatesLib.CANCEL_BUTTON_TEXT, "Cancel", "cancel button text")
	_eq(IOPlatesLib.UNLOCK_TOOLTIP, "Move these IO areas to Unassigned and remove their wiring", "unlock tooltip")
	_eq(IOPlatesLib.delete_blocked_tooltip("Arm"), "Assigned to Arm. Unlock its plates first to delete it.", "greyed delete tooltip")


func _test_delete_lock_registry() -> void:
	IOPlatesLib.register_owners(IOPlatesLib.parse_response(_fixture()))
	_eq(IOPlatesLib.owner_label_for_area("iarm001"), "Arm", "agent area is locked to its owner label")
	_eq(IOPlatesLib.owner_label_for_area("ibee001"), "Agent bbbbbbbb", "null-label owner uses the fallback label")
	_eq(IOPlatesLib.owner_label_for_area("ostray1"), "", "Unassigned area is deletable")
	var QM: GDScript = load("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.gd")
	var locked := {"cortical_ID": "iarm001"}
	var free_a := {"cortical_ID": "ostray1"}
	_eq(QM.multi_delete_lock_tooltip([free_a, locked]), "Assigned to Arm. Unlock its plates first to delete it.", "multi-select: locked + free -> approved tooltip")
	_eq(QM.multi_delete_lock_tooltip([free_a, {"cortical_ID": "ostray2"}]), "", "multi-select: two free -> unchanged")
	IOPlatesLib.register_owners({"valid": false})
	_eq(IOPlatesLib.owner_label_for_area("iarm001"), "", "feature absent: no lock")


func _test_404_leaves_no_plates() -> void:
	for body in [null, {}, {"detail": "Not Found"}, "oops", {"plates": 3, "unassigned": {}}]:
		var parsed: Dictionary = IOPlatesLib.parse_response(body)
		_eq(bool(parsed["valid"]), false, "non-contract body %s is feature absent" % str(body))
		_expect(not parsed.has("pairs"), "no plan for %s" % str(body))


func _test_scene_404_has_zero_pairs() -> void:
	var scene_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd")
	var scene: Node = scene_script.new()
	scene.apply_io_plates_response(null)
	_eq(scene.get_io_plate_pair_count(), 0, "scene after 404: zero agent/Unassigned plate pairs")
	scene.apply_io_plates_response({"detail": "Not Found"})
	_eq(scene.get_io_plate_pair_count(), 0, "scene after error body: zero pairs")
	_expect(not IOPlatesLib.is_hosted(scene._io_plates_parsed, "iarm001"), "scene hosts no area after 404")
	scene.free()
