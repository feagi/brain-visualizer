extends SceneTree
## The layer view opens on the side that shows the most neurons. Z where sides are equal, then Y.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/test_neuron_layer_side.gd


func _initialize() -> void:
	await process_frame
	var picker: GDScript = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/NeuronPicker.gd")
	var expected := {
		Vector3i(4, 1, 8): Vector3i.AXIS_Y, # runs backwards
		Vector3i(1, 1, 6): Vector3i.AXIS_Y,
		Vector3i(5, 5, 1): Vector3i.AXIS_Z, # stands upright
		Vector3i(1, 6, 1): Vector3i.AXIS_Z,
		Vector3i(6, 1, 1): Vector3i.AXIS_Z,
		Vector3i(128, 128, 3): Vector3i.AXIS_Z,
		Vector3i(1, 10, 10): Vector3i.AXIS_X, # a wall seen from the side
		Vector3i(1, 1, 1): Vector3i.AXIS_Z,
		Vector3i(4, 4, 4): Vector3i.AXIS_Z,
	}
	var wrong := 0
	for size: Vector3i in expected:
		if picker.default_axis(size) != expected[size]:
			push_error("%s opens on axis %d instead of %d" % [size, picker.default_axis(size), expected[size]])
			wrong += 1
	var grid: GDScript = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/NeuronLayerGrid.gd")
	for case: Array in [[2.9, 128, 2.9], [2.9, 1, 10.0], [40.0, 1, 40.0], [1.0, 128, 10.0]]: # whole cell, cells across the short side, cell
		if not is_equal_approx(grid.fitted_cell(case[0], 1.0, case[1]), case[2]):
			push_error("cells of %s come out as %s" % [case, grid.fitted_cell(case[0], 1.0, case[1])])
			wrong += 1
	if wrong == 0:
		print("neuron layer side: PASS")
	quit(1 if wrong > 0 else 0)
