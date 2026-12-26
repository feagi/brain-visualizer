extends RefCounted
## Closes the empty stretches between areas, for display. An area placed far away or high up comes in next to the rest.
## The order along every axis stays, and nothing that was apart comes to overlap: only space that is empty all the way
## across is taken out.
##
## Works on plain boxes, so it can be tested without a genome.

const GAP: float = 20.0


## How far to move each box. [param fixed]: index of the box that must stay where it is, or -1.
static func shifts(boxes: Array[AABB], fixed: int = -1) -> Array[Vector3]:
	var by: Array[Vector3] = []
	by.resize(boxes.size())
	for axis in 3:
		var order: Array = range(boxes.size())
		order.sort_custom(func(a: int, b: int) -> bool: return boxes[a].position[axis] < boxes[b].position[axis])
		var reached: float = INF
		var closed: float = 0.0
		for index: int in order:
			if boxes[index].position[axis] - reached > GAP:
				closed += boxes[index].position[axis] - reached - GAP
			by[index][axis] = -closed
			reached = boxes[index].end[axis] if reached == INF else maxf(reached, boxes[index].end[axis])
	if fixed >= 0:
		var stay: Vector3 = by[fixed]
		for index in by.size():
			by[index] -= stay
	return by
