extends SceneTree
## The Circuit Builder shows a circuit whole, with no box under the small map in the corner.


func _initialize() -> void:
	await process_frame
	var builder: GDScript = load("res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.gd") # after the autoloads
	var failures: Array[String] = []
	var boxes: Array[Rect2] = []
	for column: int in 5:
		for row: int in 4:
			boxes.append(Rect2(column * 400.0, row * 200.0, 200.0, 120.0))
	var bounds := Rect2(0.0, 0.0, 1800.0, 720.0)
	for view: Vector2 in [Vector2(990, 400), Vector2(500, 850), Vector2(990, 850), Vector2(300, 850)]:
		var map := Vector2(maxf(120.0, view.x * 0.2), maxf(90.0, view.y * 0.2))
		var fit: Dictionary = builder.fit_beside_map(boxes, bounds, view, map, Vector2(128, 128), Vector2(0.04, 1.0))
		for box: Rect2 in boxes:
			var drawn := Rect2(box.position * fit["zoom"] - fit["scroll"], box.size * fit["zoom"])
			if not Rect2(Vector2.ZERO, view).encloses(drawn):
				failures.append("%s: a box is cut off at %s" % [view, drawn])
			if Rect2(view - map, map).intersects(drawn):
				failures.append("%s: a box is under the small map at %s" % [view, drawn])
	for failure: String in failures:
		push_error(failure)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
