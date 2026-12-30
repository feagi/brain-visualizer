extends Node
## Classifier internals stay off the Brain Monitor without a sweep over every area on each add.
## Run: FEAGI_DESKTOP_EVENTS_WS_URL= godot --headless --path godot_source res://addons/UI_BrainMonitor/test_classifier_hide_on_add.tscn

var checks: int = 0
var failures: int = 0
var areas: Array = []


func _ok(cond: bool, message: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	FeagiCore._delay_between_bursts = 30.0
	var bv_script := GDScript.new()
	bv_script.source_code = "extends BrainVisualizer\nfunc _ready() -> void:\n\tpass\n"
	bv_script.reload()
	var ui_script := GDScript.new()
	ui_script.source_code = "extends UIManager\nfunc _ready() -> void:\n\t_selection_system = SelectionSystem.new()\n"
	ui_script.reload()
	var bv_node := Node.new()
	bv_node.set_script(bv_script)
	bv_node.name = "BrainVisualizer"
	var ui_node := Node.new()
	ui_node.set_script(ui_script)
	ui_node.name = "UIManager"
	var version_label := Label.new() # UIManager sets its theme
	version_label.name = "VersionLabel"
	ui_node.add_child(version_label)
	bv_node.add_child(ui_node)
	get_tree().root.add_child.call_deferred(bv_node)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run()
	print("Classifier hide on add tests: %d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _mk(i: int, nm: String, region: BrainRegion) -> CustomCorticalArea:
	var id: StringName = StringName(Marshalls.utf8_to_base64("c_%04d" % i))
	var a := CustomCorticalArea.new(id, StringName(nm), Vector3i(4, 4, 1), region)
	a._coordinates_3D = Vector3i(i * 10, 0, 0)
	FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id] = a
	areas.append(a)
	return a


func _run() -> void:
	var region := BrainRegion.new(&"root", &"root", Vector2i(0, 0), Vector3i(0, 0, 0))
	for i in range(6):
		_mk(i, "area_%d" % i, region)
	# One area that already is a class memory when it is added: refused by the per-add check.
	var hidden_area: CustomCorticalArea = _mk(90, "class_mem", region)
	hidden_area.FEAGI_apply_detail_dictionary({"classifier_role": "class_memory"})

	var wrap := Control.new()
	wrap.size = Vector2(1280, 720)
	add_child(wrap)
	var bm: UI_BrainMonitor_3DScene = (load("res://addons/UI_BrainMonitor/BrainMonitor.tscn") as PackedScene).instantiate()
	bm.framing.enable_startup_camera_intro = false
	wrap.add_child(bm)
	await get_tree().process_frame
	await bm.setup(region)
	for _i in range(5):
		await get_tree().process_frame

	_ok(bm._cortical_visualizations_by_ID.size() == 6, "the six ordinary areas are drawn (got %d)" % bm._cortical_visualizations_by_ID.size())
	_ok(hidden_area.cortical_ID not in bm._cortical_visualizations_by_ID, "a class memory is refused when it is added")
	_ok(bm.add_cortical_area(hidden_area) == null, "adding it again is still refused")

	# A flip after the add: details arrive and the area turns out to be a class memory. Only that area is removed.
	var flipped: AbstractCorticalArea = areas[2]
	_ok(flipped.cortical_ID in bm._cortical_visualizations_by_ID, "area 2 is drawn before the flip")
	flipped.FEAGI_apply_detail_dictionary({"classifier_role": "class_memory"})
	_ok(flipped.cortical_ID not in bm._cortical_visualizations_by_ID, "a role change to class_memory removes just that area at once")
	_ok(bm._cortical_visualizations_by_ID.size() == 5, "the other five stay")

	# A role that does not hide the area changes nothing: the sample memory is shown.
	areas[3].FEAGI_apply_detail_dictionary({"classifier_role": "sample_memory"})
	_ok(areas[3].cortical_ID in bm._cortical_visualizations_by_ID, "a sample memory stays drawn")

	# The scan-twin flag arrives with details.
	areas[4].FEAGI_apply_detail_dictionary({"scan_twin": true})
	_ok(areas[4].cortical_ID not in bm._cortical_visualizations_by_ID, "a scan twin flag removes the area")

	# A rename to a leftover twin name.
	areas[1].FEAGI_change_friendly_name(&"thing_scan_twin")
	_ok(areas[1].cortical_ID not in bm._cortical_visualizations_by_ID, "a rename to *_scan_twin removes the area")

	# An add does no sweep: a dead entry placed by hand survives it. The external sweep and the deferred one still prune it.
	var dead_key := StringName("dead_entry")
	bm._cortical_visualizations_by_ID[dead_key] = null
	var extra: CustomCorticalArea = _mk(95, "extra", region)
	bm.add_cortical_area(extra)
	_ok(bm._cortical_visualizations_by_ID.has(dead_key), "an add does not sweep every area (the dead entry is still there)")
	bm.upkeep.strip_classifier_internal_memory_visuals()
	_ok(not bm._cortical_visualizations_by_ID.has(dead_key), "the external sweep prunes dead entries")
	bm._cortical_visualizations_by_ID[dead_key] = null
	bm.upkeep.schedule_classifier_strip_sweep()
	await get_tree().process_frame
	await get_tree().process_frame
	_ok(not bm._cortical_visualizations_by_ID.has(dead_key), "the deferred sweep after adds prunes dead entries")
