extends SceneTree
## A question opens with its answer next to the pointer, inside the view, and never with the answer under the pointer.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/test_question_at_pointer.gd


func _initialize() -> void:
	await process_frame
	var placement: GDScript = load("res://BrainVisualizer/UI/Windows/WindowPlacement.gd")
	var size := Vector2(480, 220)
	var button := Rect2(320, 150, 140, 50)
	var wrong := 0
	for room: Rect2 in [Rect2(300, 40, 900, 800), Rect2(220, 23, 534, 400), Rect2(0, 0, 480, 220)]:
		for x in range(0, 1600, 20):
			for y in range(0, 900, 20):
				var pointer := Vector2(x, y)
				var at: Vector2 = placement.at_pointer(size, button, room, pointer, 14.0)
				var answer := Rect2(at + button.position, button.size)
				if not room.grow(0.5).encloses(Rect2(at, size)) or (answer.has_point(pointer) and room.size != size):
					wrong += 1
				elif room.grow(0.5).encloses(Rect2(pointer - Vector2(390, 136), size)) and absf(answer.position.y - pointer.y - 14.0) > 0.5:
					wrong += 1
	if wrong == 0:
		print("question at pointer: PASS")
	else:
		push_error("%d places are wrong" % wrong)
	quit(1 if wrong > 0 else 0)
