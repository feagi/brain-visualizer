extends SceneTree
## A window that waits for a click on an area covers neither the areas nor the line to them, where there is room for that.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/test_window_off_the_line.gd


func _initialize() -> void:
	await process_frame
	var placement: GDScript = load("res://BrainVisualizer/UI/Windows/WindowPlacement.gd")
	var room := Rect2(225, 23, 997, 854)
	var source := Rect2(720, 420, 50, 50)
	var other := Rect2(1140, 420, 50, 50)
	var from: Array[Rect2] = [source]
	var shown: Array[Rect2] = [source, other]
	var none: Array[Rect2] = []
	var ways: Array[PackedVector2Array] = placement.ways_between(from, shown)
	var wrong := 0
	if ways.size() != 1: # never from an area to itself
		push_error("%d ways instead of 1" % ways.size())
		wrong += 1
	for pointer: Vector2 in [Vector2(655, 332), Vector2(745, 445), Vector2(950, 400), Vector2(1160, 445)]:
		var size := Vector2(590, 215)
		var at: Vector2 = placement.clearest_place(size, room, none, from, shown, pointer - Vector2(size.x * 0.5, 18.0), ways)
		var here := Rect2(at, size)
		if here.intersects(source) or here.intersects(other) or Array(ways[0]).any(func(point: Vector2) -> bool: return here.has_point(point)):
			push_error("from %s it opens over the line or an area, at %s" % [pointer, here])
			wrong += 1
		if not room.grow(0.5).encloses(here):
			push_error("from %s it opens outside the view" % pointer)
			wrong += 1
	if wrong == 0:
		print("window off the line: PASS")
	quit(1 if wrong > 0 else 0)
