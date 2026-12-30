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


## Where a question of [param size] opens so that its answer, [param button] in it, is right below [param pointer]. Beside it
## where the room ends. Never under it: a double-click must not answer a question that nobody has read.
static func at_pointer(size: Vector2, button: Rect2, room: Rect2, pointer: Vector2, gap: float) -> Vector2:
	var last := (room.end - size).max(room.position)
	var middle := button.get_center()
	for aim: Vector2 in [Vector2(middle.x, button.position.y - gap), Vector2(button.position.x - gap, middle.y), Vector2(button.end.x + gap, middle.y), Vector2(middle.x, button.end.y + gap)]:
		var at := (pointer - aim).clamp(room.position, last)
		if not Rect2(at + button.position, button.size).grow(gap * 0.5).has_point(pointer):
			return at
	return (pointer - middle).clamp(room.position, last)


## Where a window of [param size] opens so that the pointer is on the middle of its title, or as near to that as [param room] lets
## it. In the middle of the room when the pointer is somewhere else, on a side panel or a menu.
static func near_pointer(size: Vector2, room: Rect2, pointer: Vector2, title_middle: float) -> Vector2:
	var at := pointer - Vector2(size.x * 0.5, title_middle) if room.has_point(pointer) else room.get_center() - size * 0.5
	return at.clamp(room.position, (room.end - size).max(room.position)).round()


## The place in [param room] that touches no window in [param windows], then none of [param chosen], then the fewest of
## [param others] and the least of [param ways]. The nearest to [param wanted] of those.
static func clearest_place(size: Vector2, room: Rect2, windows: Array[Rect2], chosen: Array[Rect2], others: Array[Rect2], wanted: Vector2, ways: Array[PackedVector2Array] = []) -> Vector2:
	var last := (room.end - size).max(room.position)
	var best := wanted.clamp(room.position, last)
	var least := INF
	for across in STEPS * 2 + 1:
		for down in STEPS * 2 + 1:
			var at := Vector2(lerpf(room.position.x, last.x, across / (STEPS * 2.0)), lerpf(room.position.y, last.y, down / (STEPS * 2.0)))
			var here := Rect2(at, size)
			var cost: float = at.distance_to(wanted) / maxf(room.size.length(), 1.0) # less than one area
			for way in ways:
				for point in way:
					if here.has_point(point):
						cost += 2.0 / way.size()
			for other in others:
				if here.intersects(other):
					cost += 1.0 + here.intersection(other).get_area() / maxf(other.get_area(), 1.0) # a half covered area can still be clicked
			for other in chosen:
				if here.intersects(other):
					cost += 1.0e4
			cost += covered(here, windows) * 1.0e4
			if cost < least:
				least = cost
				best = at
	return best


const MOST_WAYS: int = 40 ## More would take long to check, and leave no free place anyway

## Where the line of a new connection will be drawn: from each of [param from] to the areas near it.
static func ways_between(from: Array[Rect2], to: Array[Rect2]) -> Array[PackedVector2Array]:
	var ways: Array[PackedVector2Array] = []
	for start in from:
		var ends := to.filter(func(end: Rect2) -> bool: return not start.grow(2.0).intersects(end))
		ends.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.get_center().distance_squared_to(start.get_center()) < b.get_center().distance_squared_to(start.get_center()))
		for end: Rect2 in ends.slice(0, maxi(1, floori(float(MOST_WAYS) / from.size()))):
			var line := QuickConnectLine.arc(start.get_center(), end.get_center())
			var way := PackedVector2Array()
			for i in range(0, line.size(), 4):
				way.append(line[i])
			ways.append(way)
	return ways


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
