extends SceneTree
## A brain reload frees the old areas' label and viz nodes while the name-layout dictionary still holds them.
## The reset of dropped titles must skip freed entries (no cast of a freed object) and still reset the live ones.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_area_name_label_freed_nodes.gd


func _initialize() -> void:
	_run()


func _run() -> void:
	var failures: int = _test_freed_entry_does_not_block_live_reset()
	if failures == 0:
		print("Area name label freed nodes tests: PASS")
		quit(0)
	else:
		push_error("Area name label freed nodes tests: FAIL (%d)" % failures)
		quit(1)


func _test_freed_entry_does_not_block_live_reset() -> int:
	var scene_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNames.gd")
	var failures := 0
	var freed_label := Label3D.new()
	freed_label.offset = Vector2(3, 4)
	var freed_viz := Node3D.new()
	var live_label := Label3D.new()
	live_label.offset = Vector2(5, 6)
	var kept_label := Label3D.new()
	kept_label.offset = Vector2(7, 8)
	# Order matters: the freed entry comes first, so an error there would skip the live one.
	var active: Dictionary = {
		&"freed": {"label": freed_label, "viz": freed_viz},
		&"live": {"label": live_label, "viz": null},
		&"kept": {"label": kept_label, "viz": null},
	}
	freed_label.free()
	freed_viz.free()
	scene_script._reset_dropped_name_layouts(active, {&"kept": true})
	if live_label.offset != Vector2.ZERO:
		push_error("Live label that left the candidate set was not reset (offset %s)" % live_label.offset)
		failures += 1
	if kept_label.offset != Vector2(7, 8):
		push_error("Label still in next_active must be left alone (offset %s)" % kept_label.offset)
		failures += 1
	live_label.free()
	kept_label.free()
	return failures
