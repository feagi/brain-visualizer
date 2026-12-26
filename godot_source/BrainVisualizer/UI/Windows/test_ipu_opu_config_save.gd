extends SceneTree
## The device window saves only what was edited, and at the place where FEAGI has it.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/test_ipu_opu_config_save.gd


func _initialize() -> void:
	await process_frame # the autoloads exist from here on
	var failures: int = load("res://BrainVisualizer/UI/Windows/test_ipu_opu_config_save_impl.gd").run()
	print("Device window save tests: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
