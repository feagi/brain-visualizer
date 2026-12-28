extends SceneTree
## Rules that place circuits on the root view (CircuitArrangement) and areas inside a circuit (CircuitTidyLayout).

const Arrangement = preload("res://addons/UI_BrainMonitor/CircuitArrangement.gd")
const Compact = preload("res://addons/UI_BrainMonitor/CircuitCompact.gd")
const Tidy = preload("res://addons/UI_BrainMonitor/CircuitTidyLayout.gd")

var _failed: int = 0
var _checks: int = 0


func _init() -> void:
	_test_arrangement()
	_test_compact()
	_test_held()
	_test_flow()
	_test_loops_and_strays()
	_test_random()
	_test_empty()
	print("circuit layouts: %d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		push_error("FAILED: " + what)


func _test_compact() -> void:
	var boxes: Array[AABB] = [AABB(Vector3(0, 0, 0), Vector3(10, 10, 10)), AABB(Vector3(15, 0, 0), Vector3(10, 10, 10)),
		AABB(Vector3(0, 2000, 0), Vector3(10, 10, 10)), AABB(Vector3(9000, 0, -7000), Vector3(4, 4, 4))]
	var by: Array[Vector3] = Compact.shifts(boxes, 0)
	_check(by[0] == Vector3.ZERO, "the fixed box stays")
	_check(by[1] == Vector3.ZERO, "neighbours keep their distance")
	_check(by[2] == Vector3(0, -1970, 0), "an area high up comes down to one gap above the rest")
	_check(boxes[3].position + by[3] == Vector3(45, 0, -24), "an area far away comes close, on every axis")
	by = Compact.shifts(boxes, 3)
	_check(by[3] == Vector3.ZERO and boxes[0].position.x + by[0].x == 8955.0, "or the rest comes to the far one when that is fixed")
	_check(Compact.shifts([] as Array[AABB]).is_empty(), "nothing in, nothing out")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for _round in 40:
		var many: Array[AABB] = []
		for i in 40:
			many.append(AABB(Vector3(rng.randi_range(-900, 900), rng.randi_range(-900, 900), rng.randi_range(-900, 900)), Vector3.ONE * rng.randi_range(1, 60)))
		var moved: Array[AABB] = []
		by = Compact.shifts(many)
		for i in many.size():
			moved.append(AABB(many[i].position + by[i], many[i].size))
		for a in many.size():
			for b in a:
				_check(many[a].intersects(many[b]) or not moved[a].intersects(moved[b]), "nothing comes to overlap")


func _test_arrangement() -> void:
	var boxes: Array[AABB] = [
		AABB(Vector3(-70, -14, -270), Vector3(1900, 800, 280)), AABB(Vector3(-8, -3, -90), Vector3(280, 215, 98)),
		AABB(Vector3(-8, -14, -86), Vector3(590, 346, 94)), AABB(Vector3(-8, -14, -355), Vector3(1190, 431, 363))]
	var genome_x: Array[float] = [124.0, 680.0, 0.0, -196.0]
	var front := AABB(Vector3(-120, -15, -170), Vector3(468, 15, 190))
	var places: Array[Vector3] = Arrangement.arrange(boxes, genome_x, front, -15.0)
	_check(places == Arrangement.arrange(boxes, genome_x, front, -15.0), "same input, same places")
	var known: Dictionary = {}
	var ids: Array[StringName] = [&"a", &"b"]
	var two: Array[AABB] = [AABB(Vector3.ZERO, Vector3(30, 5, 10)), AABB(Vector3.ZERO, Vector3(30, 4, 10))]
	Arrangement.lasting_heights(two, ids, known)
	two[1].size.y = 9.0
	_check(Arrangement.lasting_heights(two, ids, known) == ([5.0, 4.0] as Array[float]), "a small edit does not change the order")
	two[1].size.y = 90.0
	_check(Arrangement.lasting_heights(two, ids, known) == ([5.0, 90.0] as Array[float]), "a circuit that became much taller goes to the back")
	var small: Array[AABB] = [AABB(Vector3.ZERO, Vector3(27, 14, 21))]
	_check(is_equal_approx(Arrangement.scale_for(small, AABB()), Arrangement.LEAST_SCALE), "a small circuit stands close by")
	var near: Vector3 = Arrangement.arrange(small, [0.0] as Array[float], AABB(), 0.0, Arrangement.scale_for(small, AABB()))[0]
	_check(near.z > -100.0, "and not far back (%s)" % near)
	_check(Arrangement.scale_for([AABB(Vector3.ZERO, Vector3(2000, 14, 21))] as Array[AABB], AABB()) == 1.0, "large ones keep their distances")
	for a in boxes.size():
		var box := AABB(boxes[a].position + places[a], boxes[a].size)
		_check(box.end.z < front.position.z, "circuits stand behind the brain's own inputs and outputs")
		_check(box.position.y == -15.0, "all circuits stand on one floor, also when one base is thinner")
		for b in a:
			_check(not box.intersects(AABB(boxes[b].position + places[b], boxes[b].size)), "circuits do not overlap")
	var hidden: Array[AABB] = [AABB(Vector3(10, 0, -60), Vector3(20, 10, 20)), AABB(Vector3.ZERO, Vector3(100, 80, 50))]
	_check(Arrangement.is_covered(hidden, 0) and not Arrangement.is_covered(hidden, 1), "a small one right behind a wall can't be seen")
	hidden[0].position.z = -230.0
	_check(not Arrangement.is_covered(hidden, 0), "farther back it can")
	hidden[0].position.z = 60.0
	_check(Arrangement.is_covered(hidden, 0, 40.0) and not Arrangement.is_covered(hidden, 0), "nor may it stand on another's name")
	var apart: Array[AABB] = [AABB(Vector3.ZERO, Vector3(100, 5, 50)), AABB(Vector3(98, 0, 0), Vector3(100, 5, 50)), AABB(Vector3(150, 0, 10), Vector3(20, 5, 20))]
	_check(not Arrangement.is_covered(apart, 0), "a circuit that only touches its neighbour keeps the place it was moved to")
	_check(Arrangement.is_covered(apart, 2) and Arrangement.is_covered(apart, 1), "one that stands on another does not")
	var way: Vector3 = Arrangement.way_to_free_place(apart, 2)
	apart[2].position += way
	_check(way != Vector3.INF and way.y == 0.0 and way.length() < 150.0 and not Arrangement.is_covered(apart, 2) and not Arrangement.is_covered(apart, 1), "a circuit dropped on another stands beside it")
	_check(places[0].z < places[3].z, "the tallest circuit stands behind lower ones")
	_check(places[3].x < places[2].x, "a row keeps the genome's order from left to right")


func _test_held() -> void:
	var View := load("res://addons/UI_BrainMonitor/UI_BrainMonitor_CompactView.gd")
	var place := {"home": Vector3i(0, 0, 0), "shift": Vector3i(5, 0, 2), "known": [Vector3i(30, 0, 0)]}
	_check(View.held_shift(place, Vector3(10, 0, 0)) == Vector3(5, 0, -2), "a moved area stays where it was dropped")
	_check(View.held_shift(place, Vector3(-30, 0, 0)) == Vector3(-35, 0, -2), "and goes with its surroundings when a plate comes")
	_check(View.held_shift(place, Vector3(10, 0, 0)) == Vector3(5, 0, -2), "and back when it goes")


func _test_flow() -> void:
	var sizes: Array[Vector2] = [Vector2(10, 10), Vector2(12, 8), Vector2(9, 30)]
	var links: Array[Vector2i] = [Vector2i(2, 0), Vector2i(0, 1)]
	var at: Array[Vector2] = Tidy.arrange(sizes, links, [2] as Array[int], 0.0)
	_check(at[2].x < at[0].x and at[0].x < at[1].x, "signals run from left to right")
	var copies: Array[Vector2] = []
	copies.resize(9)
	copies.fill(Vector2(5, 5))
	at = Tidy.arrange(copies, [] as Array[Vector2i], [] as Array[int], 0.0)
	_check(at[0].y == at[2].y and at[0].x == at[6].x and at[0].y > at[8].y, "equal areas of one stage form a grid read from the top left")


func _test_loops_and_strays() -> void:
	var sizes: Array[Vector2] = [Vector2(4, 4), Vector2(5, 5), Vector2(6, 6), Vector2(7, 7)]
	var links: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 0), Vector2i(1, 1)]
	_check(_overlaps(sizes, Tidy.arrange(sizes, links, [] as Array[int], 0.0)) == 0, "loops, self links and unlinked areas are placed apart")


func _test_random() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for count in [1, 2, 30, 400]:
		var sizes: Array[Vector2] = []
		var links: Array[Vector2i] = []
		for index in count:
			sizes.append(Vector2(random.randi_range(1, 64), random.randi_range(1, 64)))
			for link in 3:
				links.append(Vector2i(random.randi_range(0, count - 1), index))
		var at: Array[Vector2] = Tidy.arrange(sizes, links, [0] as Array[int], 300.0)
		_check(at.size() == count and _overlaps(sizes, at) == 0, "%d areas do not overlap" % count)
		_check(at.all(func(corner: Vector2) -> bool: return corner.is_finite() and corner.y >= -1.0), "%d areas have a place above the floor" % count)


func _test_empty() -> void:
	_check(Tidy.arrange([] as Array[Vector2], [] as Array[Vector2i], [] as Array[int], 0.0).is_empty(), "nothing in, nothing out")
	_check(Arrangement.arrange([] as Array[AABB], [] as Array[float], AABB(), 0.0).is_empty(), "no circuits, no places")


static func _overlaps(sizes: Array[Vector2], at: Array[Vector2]) -> int:
	var found: int = 0
	for a in sizes.size():
		for b in a:
			if Rect2(at[a], sizes[a]).intersects(Rect2(at[b], sizes[b])):
				found += 1
	return found
