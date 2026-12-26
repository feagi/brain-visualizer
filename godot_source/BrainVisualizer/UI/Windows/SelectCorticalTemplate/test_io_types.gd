extends SceneTree
## Finding an input or output by typing.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/SelectCorticalTemplate/test_io_types.gd


func _initialize() -> void:
	await process_frame # the autoloads exist from here on
	var ok: bool = load("res://BrainVisualizer/UI/Windows/SelectCorticalTemplate/test_io_types_impl.gd").run()
	print("IO types tests: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
