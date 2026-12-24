extends SceneTree
## Which sentence a blocked delete shows: an agent needs the area, or BV can't tell.
## godot --headless --path godot_source --script res://Utils/test_delete_blocked_reason.gd

const CANT_TELL := "This cortical area can't be deleted yet because Brain Visualizer can't tell whether a connected agent needs it."
const NEEDED := "This cortical area cannot be deleted while a connected agent lists it"

var _checks := 0
var _failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var cache = root.get_node("FeagiCore").feagi_local_cache
	var region_script = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/BrainRegions/BrainRegion.gd")
	var area_script = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/CorticalAreas/IPUCorticalArea.gd")
	var area = area_script.new(&"servo", &"Servo", Vector3i.ONE)
	# The record's unit fields are read-only outside the area; set them as a loaded record would
	area._cortical_subtype = "isvm"
	area._unit_id = 0
	cache.cortical_areas.available_cortical_areas[&"servo"] = area

	cache.clear_agent_capabilities_map()
	_blocked("registrations not loaded", area, CANT_TELL)
	cache.set_agent_capabilities_map({"a": {"device_registrations": null}})
	_blocked("a registration that can't be read", area, CANT_TELL)
	var servo_0 := {"input_units_and_encoder_properties": {"Servo": [[{"cortical_unit_index": 0}, {}]]}}
	cache.set_agent_capabilities_map({"robot": {"device_registrations": servo_0}})
	_blocked("an agent needs the area", area, NEEDED)
	cache.set_agent_capabilities_map({"a": {"device_registrations": null}, "robot": {"device_registrations": servo_0}})
	_blocked("needed wins over an unreadable agent", area, NEEDED)
	cache.set_agent_capabilities_map({})
	_check("no agents: free", area.user_can_delete_this_area and area.user_delete_blocked_reason().is_empty())
	print("%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)

func _blocked(what: String, area, sentence: String) -> void:
	_check(what + ": blocked", not area.user_can_delete_this_area)
	_check(what + ": sentence", area.user_delete_blocked_reason().begins_with(sentence))

func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		print("FAILED: ", what)
