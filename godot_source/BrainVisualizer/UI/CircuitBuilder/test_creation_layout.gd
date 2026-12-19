extends SceneTree
## New cortical areas must not store a random 2D point, and an unmeasured box must still
## take the authored cortical size so the organizer does not stack every item on one point.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/CircuitBuilder/test_creation_layout.gd

const CREATE_WINDOW := "res://BrainVisualizer/UI/Windows/CreateCorticalArea/WindowCreateCorticalArea.gd"
const BOX := preload("res://BrainVisualizer/UI/GraphLayout/LayoutBoxSize.gd")


func _initialize() -> void:
	var failures := 0
	failures += _test_create_window_does_not_scatter()
	failures += _test_unmeasured_box_uses_authored_size()
	failures += _test_reported_size_wins()
	if failures > 0:
		push_error("creation layout: %d check(s) failed" % failures)
		quit(1)
		return
	print("creation layout: PASS")
	quit(0)


func _test_create_window_does_not_scatter() -> int:
	var text := FileAccess.get_file_as_string(CREATE_WINDOW)
	if text.is_empty():
		push_error("Could not read the create cortical area window")
		return 1
	if text.contains("RandomNumberGenerator") or text.contains("randf_range") or text.contains("randi_range"):
		push_error("Create cortical area still picks a random 2D coordinate")
		return 1
	return 0


func _test_unmeasured_box_uses_authored_size() -> int:
	var size: Vector2 = BOX.measure(Vector2.ZERO, Vector2.ZERO)
	if size != Vector2(250, 78):
		push_error("Unmeasured box size is %s, expected the authored cortical box" % size)
		return 1
	return 0


func _test_reported_size_wins() -> int:
	var size: Vector2 = BOX.measure(Vector2(300, 120), Vector2(250, 78))
	if size != Vector2(300, 120):
		push_error("Measured box size was replaced: %s" % size)
		return 1
	var partial: Vector2 = BOX.measure(Vector2(0, 40), Vector2(250, 0))
	if partial != Vector2(250, 40):
		push_error("Partial box size is %s" % partial)
		return 1
	return 0
