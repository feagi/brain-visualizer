extends RefCounted
class_name WindowPlacement
## Where a window opens so that it covers no other.

const STEPS: int = 6 ## Between the full and the least size of a window

## The place in [param room] nearest to [param wanted] where a window of [param size] covers none of [param taken]. Where there
## is no such place, the one that covers least.
static func free_place(size: Vector2, room: Rect2, taken: Array[Rect2], wanted: Vector2, gap: float) -> Vector2:
	var last := (room.end - size).max(room.position)
	wanted = wanted.clamp(room.position, last)
	var across: Array[float] = [wanted.x, room.position.x, last.x]
	var down: Array[float] = [wanted.y, room.position.y, last.y]
	for other in taken:
		across.append_array([other.end.x + gap, other.position.x - gap - size.x])
		down.append_array([other.end.y + gap, other.position.y - gap - size.y])
	var best := wanted
	var least := INF
	var nearest := INF
	for x in across:
		for y in down:
			var at := Vector2(x, y).clamp(room.position, last)
			var covered := 0.0
			for other in taken:
				covered += Rect2(at, size).intersection(other).get_area()
			var away := at.distance_squared_to(wanted)
			if covered < least - 1.0 or (covered <= least + 1.0 and away < nearest):
				best = at
				least = minf(least, covered)
				nearest = away
	return best


## How much of [param at] lies on [param taken].
static func covered(at: Rect2, taken: Array[Rect2]) -> float:
	var area := 0.0
	for other in taken:
		area += at.intersection(other).get_area()
	return area


## The sizes to try for a window that may shrink from [param full] to [param least], the largest first.
static func smaller_sizes(full: Vector2, least: Vector2) -> Array[Vector2]:
	least = least.min(full)
	var sizes: Array[Vector2] = []
	for across in STEPS + 1:
		for down in STEPS + 1:
			sizes.append(Vector2(lerpf(full.x, least.x, float(across) / STEPS), lerpf(full.y, least.y, float(down) / STEPS)))
	sizes.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x * a.y > b.x * b.y)
	return sizes
