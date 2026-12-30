extends RefCounted
## Where a new circuit is put: on the floor, clear of what stands there.

func run() -> int:
	var failures := 0
	var scene := UI_BrainMonitor_3DScene
	var taken: Array[AABB] = [AABB(Vector3(0, 0, -10), Vector3(20, 90, 10))]
	for check in [
		["floor below a high brain", scene.preview_placement.floor_level(AABB(Vector3(0, 40, 0), Vector3.ONE)), 40.0],
		["floor of a brain on it", scene.preview_placement.floor_level(AABB(Vector3(0, 0, 0), Vector3.ONE)), 0.0],
		["floor of a brain with one low part", scene.preview_placement.floor_level(AABB(Vector3(0, -30, 0), Vector3(1, 60, 1))), 0.0],
		["inside", scene.preview_placement.is_free_spot(Vector3(5, 0, -5), taken, 12.0), false],
		["too close", scene.preview_placement.is_free_spot(Vector3(25, 0, -5), taken, 12.0), false],
		["under something high", scene.preview_placement.is_free_spot(Vector3(5, -50, -5), taken, 12.0), false],
		["beside", scene.preview_placement.is_free_spot(Vector3(40, 0, -5), taken, 12.0), true],
		["nothing there", scene.preview_placement.is_free_spot(Vector3.ZERO, [] as Array[AABB], 12.0), true],
	]:
		if check[1] == check[2]:
			print("ok ", check[0])
		else:
			failures += 1
			print("FAIL ", check[0], ": ", check[1], " instead of ", check[2])
	return failures
