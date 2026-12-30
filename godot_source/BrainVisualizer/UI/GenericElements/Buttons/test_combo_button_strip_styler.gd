extends SceneTree
## Small strips are drawn two interface sizes below the rest.
## Run: godot --headless -s res://BrainVisualizer/UI/GenericElements/Buttons/test_combo_button_strip_styler.gd

const STYLER_PATH := "res://BrainVisualizer/UI/GenericElements/Buttons/ComboButtonStripStyler.gd"


func _initialize() -> void:
	var failures: int = _test_small_strips_are_two_sizes_down()
	if failures == 0:
		print("Combo button strip styler tests: PASS")
		quit(0)
	else:
		push_error("Combo button strip styler tests: FAIL (%d)" % failures)
		quit(1)


func _test_small_strips_are_two_sizes_down() -> int:
	var styler: Script = load(STYLER_PATH)
	var scales: Array = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
	for pair: Array in [[1.0, 0.5], [1.25, 0.75], [2.0, 1.25], [0.5, 0.5]]:
		if not is_equal_approx(float(styler.scale_steps_below(scales, pair[0])), pair[1]):
			push_error("Interface size %s must give small strips size %s" % pair)
			return 1
	return 0
