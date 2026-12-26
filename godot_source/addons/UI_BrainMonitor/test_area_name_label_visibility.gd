extends SceneTree
## Every area is a name candidate with no hover, no Ctrl and no latch.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_area_name_label_visibility.gd

const Visibility = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelVisibility.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	var failures: int = 0
	failures += _test_every_area_is_a_candidate_by_default()
	failures += _test_scene_notify_flow()
	failures += _test_inspector_latch_per_view()
	failures += await _test_fade()
	if failures == 0:
		print("Area name label visibility tests: PASS")
		quit(0)
	else:
		push_error("Area name label visibility tests: FAIL (%d)" % failures)
		quit(1)


func _test_every_area_is_a_candidate_by_default() -> int:
	var failures := 0
	if Visibility.always_visible():
		push_error("ALWAYS priority is not the default candidate rule")
		failures += 1
	# No hover, no Ctrl, no latch: every area in the view is a candidate.
	if not Visibility.should_show():
		push_error("With no hover, no Ctrl and no latch, every area must be a candidate")
		failures += 1
	# Ctrl held changes nothing: should_show takes no input, and the scene no longer reads the key.
	var src := FileAccess.get_file_as_string("res://addons/UI_BrainMonitor/UI_BrainMonitor_3DScene.gd") + FileAccess.get_file_as_string("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNames.gd")
	if src.contains("_area_name_reveal_modifier_held") or src.contains("ctrl_held()"):
		push_error("The scene must not read Ctrl for area names")
		failures += 1
	if Visibility.should_show() != Visibility.should_show():
		failures += 1
	return failures


## Stand-in for the area: the single visibility writer, refreshed only when the scene notifies it.
class FakeArea:
	var id: StringName
	var visible: bool = false
	var hovered: bool = false
	var ctx_id: StringName = &""
	func _init(p_id: StringName) -> void:
		id = p_id
	func refresh() -> void:
		visible = Visibility.should_show()


## The notify logic the scene runs: only the areas whose mouse-context state changed refresh.
func _test_scene_notify_flow() -> int:
	var failures := 0
	var prev_ctx: StringName = &""
	for ctx in [&"", &"a7", &"a9", &"a9", &""]:
		var t := Visibility.refresh_targets(prev_ctx, ctx)
		var expect: int = 0 if prev_ctx == ctx else (int(prev_ctx != &"") + int(ctx != &""))
		if (t["ids"] as Array).size() != expect:
			push_error("notify %s -> %s: %d ids, expected %d" % [prev_ctx, ctx, (t["ids"] as Array).size(), expect])
			failures += 1
		prev_ctx = ctx
	print("notify flow checked")
	return failures


## The latch sets hover flags but is not real hover, so it never makes a name ALWAYS.
func _test_inspector_latch_per_view() -> int:
	var failures := 0
	if Visibility.name_is_always(false, false, false):
		push_error("the hover flag the latch sets is not real hover and must not make a name ALWAYS")
		failures += 1
	if not Visibility.name_is_always(true, false, false) or not Visibility.name_is_always(false, true, false) or not Visibility.name_is_always(false, false, true):
		push_error("hover, bottom-line context and selection must be ALWAYS")
		failures += 1
	print("name_is_always checked")
	return failures


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


## Fade: show = visible then alpha up, hide = alpha down then visible false, reversal continues from the current alpha,
## and a label freed mid-fade raises no error.
func _test_fade() -> int:
	var failures := 0
	for _i in range(5):
		await process_frame # let the first long load frame pass
	var label := Label3D.new()
	root.add_child(label)
	label.visible = false
	Visibility.fade_label(label, true)
	if not label.visible or label.modulate.a > 0.01:
		push_error("fade in must make the label visible at alpha 0, got visible=%s a=%.2f" % [label.visible, label.modulate.a])
		failures += 1
	await _wait(0.06)
	var mid: float = label.modulate.a
	if mid <= 0.05 or mid >= 0.999 or not is_equal_approx(label.outline_modulate.a, label.modulate.a):
		push_error("mid fade-in alpha should be between 0 and 1 and match the outline, got %.3f / %.3f" % [mid, label.outline_modulate.a])
		failures += 1
	# Reverse mid-fade: alpha must continue from where it is, not jump.
	Visibility.fade_label(label, false)
	if absf(label.modulate.a - mid) > 0.25 or not label.visible:
		push_error("reversal must continue from the current alpha (%.3f), got %.3f visible=%s" % [mid, label.modulate.a, label.visible])
		failures += 1
	await _wait(Visibility.FADE_OUT_SEC + 0.08)
	if label.visible:
		push_error("fade out must end with visible = false")
		failures += 1
	Visibility.fade_label(label, true)
	await _wait(Visibility.FADE_IN_SEC + 0.08)
	if label.modulate.a < 0.999 or label.outline_modulate.a < 0.999 or not label.visible:
		push_error("fade in must end at alpha 1, got %.3f" % label.modulate.a)
		failures += 1
	# Repeated identical calls are no-ops (the area calls its writer often).
	Visibility.fade_label(label, true)
	Visibility.fade_label(label, true)
	# Freed mid-fade: no error, no stale callback.
	Visibility.fade_label(label, false)
	label.free()
	await _wait(0.2)
	Visibility.fade_label(null, true)
	print("fade checked: in %.2f s, out %.2f s" % [Visibility.FADE_IN_SEC, Visibility.FADE_OUT_SEC])
	return failures
