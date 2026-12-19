extends SceneTree
## The creation blink is 1 Hz for 3 seconds, bright first, and keys a mapping by its two cortical ids.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/CircuitSchematic/test_schematic_blink.gd


func _initialize() -> void:
	var failures: int = 0
	if CircuitSchematic.blink_cycle_is_dim(0) or CircuitSchematic.blink_cycle_is_dim(499):
		push_error("a blink starts bright for 500 ms")
		failures += 1
	if not CircuitSchematic.blink_cycle_is_dim(500) or not CircuitSchematic.blink_cycle_is_dim(999):
		push_error("the second 500 ms are dim")
		failures += 1
	if CircuitSchematic.blink_cycle_is_dim(1000):
		push_error("the next second starts bright again")
		failures += 1
	if CircuitSchematic.BLINK_DURATION_MS != 3000 or CircuitSchematic.BLINK_PERIOD_MS != 1000:
		push_error("blink is 1 Hz for 3 seconds")
		failures += 1
	if CircuitSchematic.blink_pair_key("a", "b") != "a->b":
		push_error("mapping blink key is source then destination")
		failures += 1
	if failures == 0:
		print("schematic blink: PASS")
		quit(0)
	else:
		push_error("schematic blink: FAIL (%d)" % failures)
		quit(1)
