extends SceneTree
## Root top bar must not restyle the shared combo. That combo owns category icon size.
## Run: godot --headless -s res://BrainVisualizer/UI/GenericElements/test_scale_theme_applier_skips_excluded_branch.gd


func _initialize() -> void:
	var failures: int = 0
	failures += _test_excluded_branch_is_not_collected()
	if failures == 0:
		print("ScaleThemeApplier exclusion tests: PASS")
		quit(0)
		return
	push_error("ScaleThemeApplier exclusion tests: FAIL (%d)" % failures)
	quit(1)


func _test_excluded_branch_is_not_collected() -> int:
	var applier := ScaleThemeApplier.new()
	var host := Node.new()
	var combo := Node.new()
	var category_icon := TextureRect.new()
	var plus := TextureButton.new()
	var outside_icon := TextureRect.new()
	combo.add_child(category_icon)
	combo.add_child(plus)
	host.add_child(combo)
	host.add_child(outside_icon)
	root.add_child(host)
	applier._nodes_to_not_include_or_search = [combo]
	applier.search_for_matching_children(host)
	var failed: int = 0
	if applier._texture_rects.has(category_icon):
		push_error("Theme scaler must not resize icons inside an excluded combo")
		failed = 1
	if applier._texture_buttons.has(plus):
		push_error("Theme scaler must not resize buttons inside an excluded combo")
		failed = 1
	if not applier._texture_rects.has(outside_icon):
		push_error("Theme scaler must still resize icons outside the excluded combo")
		failed = 1
	host.queue_free()
	return failed
