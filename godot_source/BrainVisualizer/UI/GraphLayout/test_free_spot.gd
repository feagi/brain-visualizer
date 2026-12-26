extends SceneTree
## A new box takes the nearest free spot and never overlaps another one.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/GraphLayout/test_free_spot.gd

const FREE_SPOT := preload("res://BrainVisualizer/UI/GraphLayout/FreeSpot.gd")
const SIZE := Vector2(250, 78)


func _initialize() -> void:
	var failures := 0
	var none: Array[Rect2] = []
	failures += _expect(FREE_SPOT.find(Vector2(40, 7), SIZE, none, 48), Vector2(40, 7), "an empty view keeps the wanted spot")
	var one: Array[Rect2] = [Rect2(0, 0, 250, 78)]
	failures += _expect(FREE_SPOT.find(Vector2.ZERO, SIZE, one, 48), Vector2(0, 126), "a taken spot moves down by one box and the gap")
	failures += _expect(FREE_SPOT.find(Vector2(400, 0), SIZE, one, 48), Vector2(400, 0), "a box beside it is no obstacle")
	var gap_between: Array[Rect2] = [Rect2(0, 600, 250, 78), Rect2(0, 0, 250, 78), Rect2(100, 130, 250, 78)]
	failures += _expect(FREE_SPOT.find(Vector2.ZERO, SIZE, gap_between, 48), Vector2(0, 256), "the first gap that is large enough is used")
	seed(7)
	var taken: Array[Rect2] = []
	for i in 200:
		var spot: Vector2 = FREE_SPOT.find(Vector2(randi_range(0, 900), randi_range(0, 900)), SIZE, taken, 10)
		var box := Rect2(spot, SIZE)
		if taken.any(func(rect: Rect2) -> bool: return rect.grow(9.9).intersects(box)):
			push_error("box %d overlaps another one" % i)
			failures += 1
		taken.append(box)
	if failures > 0:
		quit(1)
		return
	print("free spot: PASS")
	quit(0)


func _expect(got: Vector2, wanted: Vector2, label: String) -> int:
	if got == wanted:
		return 0
	push_error("%s: got %s, expected %s" % [label, got, wanted])
	return 1
