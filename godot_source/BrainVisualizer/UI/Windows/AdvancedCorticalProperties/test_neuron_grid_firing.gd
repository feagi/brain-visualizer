extends SceneTree
## Every neuron of the picked layer fires in the middle of its own cell, and the other layers stay out of the grid.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/test_neuron_grid_firing.gd


func _initialize() -> void:
	await process_frame
	var firing: GDScript = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/NeuronGridFiring.gd")
	var picker: GDScript = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/NeuronPicker.gd")
	var wrong := 0
	for size: Vector3i in [Vector3i(3, 4, 2), Vector3i(1, 5, 3), Vector3i(4, 1, 1), Vector3i(1, 1, 6)]:
		for along in 3:
			for at in size[along]:
				var place: Transform3D = firing.cells_of(along, at, size)
				for i in size.x * size.y * size.z:
					var neuron := Vector3i(i % size.x, i / size.x % size.y, i / (size.x * size.y))
					var there: Vector3 = place * Vector3(neuron)
					if neuron[along] != at:
						wrong += int(absf(there.x) < 1000.0)
					elif not Vector2(there.x, -there.y).is_equal_approx(Vector2(picker.to_cell(neuron, along, size)) + Vector2(0.5, 0.5)):
						wrong += 1
	if wrong > 0:
		push_error("%d neurons fire in the wrong place" % wrong)
	else:
		print("neuron grid firing: PASS")
	quit(1 if wrong > 0 else 0)
