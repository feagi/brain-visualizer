extends SceneTree
## A window opens with its title under the pointer, inside the view, and in the middle of it when the pointer is elsewhere.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/test_window_near_pointer.gd


func _initialize() -> void:
	await process_frame
	var placement: GDScript = load("res://BrainVisualizer/UI/Windows/WindowPlacement.gd")
	var size := Vector2(360, 390)
	var wrong := 0
	for room: Rect2 in [Rect2(225, 23, 997, 854), Rect2(220, 23, 534, 400), Rect2(0, 0, 200, 100)]:
		for x in range(0, 1600, 20):
			for y in range(0, 900, 20):
				var pointer := Vector2(x, y)
				var at: Vector2 = placement.near_pointer(size, room, pointer, 18.0)
				var middle := (room.get_center() - size * 0.5).round()
				if room.encloses(Rect2(room.position, size)):
					if not room.grow(0.5).encloses(Rect2(at, size)):
						wrong += 1
					elif not room.has_point(pointer) and at.distance_to(middle) > 1.0:
						wrong += 1
					elif room.encloses(Rect2(pointer - Vector2(180, 18), size)) and at.distance_to(pointer - Vector2(180, 18)) > 1.0:
						wrong += 1
				elif at != room.position: # too big: its title stays in reach
					wrong += 1
	if wrong == 0:
		print("window near pointer: PASS")
	else:
		push_error("%d places are wrong" % wrong)
	quit(1 if wrong > 0 else 0)
