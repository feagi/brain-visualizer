extends SceneTree
## Modulators block in cortical area properties uses the shared collapsible panel and lists modulators as chips.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/test_modulations_section_layout.gd


func _initialize() -> void:
	await process_frame # the autoloads exist from here on
	var failures: int = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/test_modulations_section_layout_impl.gd").run()
	print("Modulations section layout tests: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
