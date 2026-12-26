extends RefCounted
## Where circuits stand while they are shown with their insides. Drawn full size at their genome positions they would run
## through each other, so they are set out like a group photo: on one floor, tall ones at the back, in rows, left to right
## as in the genome, behind the inputs and outputs of the brain itself.
##
## Display only. Works on plain boxes, in Godot world units (the viewer is at +Z).

## Between neighbours in a row.
const GAP: float = 130.0
## At least this much floor in front of a row: its circuits' names and counts stand there.
const NAME_ROOM: float = 380.0
## A row stands back from the one before it by this share of that row's height, so its plates can be seen over it.
const SIGHT_LINE: float = 2.3
## The names of a row lie before it, so they need this share of [constant NAME_ROOM] to be seen over the row in front too.
const NAME_SHARE: float = 0.9
## A row may be this much wider than the widest circuit.
const ROW_STRETCH: float = 1.3
## The distances above suit circuits this wide. Smaller ones stand closer together, or they would be specks far apart.
const FULL_WIDTH: float = 900.0
const LEAST_SCALE: float = 0.12
const MOST_COVERED: float = 0.05
const MOST_HIDDEN: float = 0.5


## Whether box number [param index] shares its floor with another one, or stands mostly hidden right behind one, or on the
## [param name_room] before it.
static func is_covered(boxes: Array[AABB], index: int, name_room: float = 0.0) -> bool:
	var own := Rect2(boxes[index].position.x, boxes[index].position.z, boxes[index].size.x, boxes[index].size.z)
	for other in boxes.size():
		var ground := Rect2(boxes[other].position.x, boxes[other].position.z, boxes[other].size.x, boxes[other].size.z)
		if other != index and own.intersection(ground).get_area() > minf(own.get_area(), ground.get_area()) * MOST_COVERED:
			return true
		var names := Rect2(ground.position.x, ground.end.y, ground.size.x, name_room)
		if other != index and own.intersection(names).get_area() > own.get_area() * MOST_HIDDEN:
			return true
		var deep: float = boxes[other].size.y * SIGHT_LINE
		var behind := Rect2(ground.position - Vector2(0.0, deep), Vector2(ground.size.x, deep))
		if other != index and boxes[other].end.y >= boxes[index].end.y and own.intersection(behind).get_area() > own.get_area() * MOST_HIDDEN:
			return true
	return false


static func scale_for(boxes: Array[AABB], front: AABB) -> float:
	var widest: float = front.size.x
	for box in boxes:
		widest = maxf(widest, box.size.x)
	return clampf(widest / FULL_WIDTH, LEAST_SCALE, 1.0)


## [param boxes]: per circuit, the space it takes up relative to its front left plate corner (Array[AABB]).
## [param genome_x]: per circuit, its left edge in the genome (Array[float]); it sets the order within a row.
## [param front]: the space of the brain's own inputs and outputs. [param floor_y]: height of the floor everything stands on.
## Returns one position per circuit, for its front left plate corner.
static func arrange(boxes: Array[AABB], genome_x: Array[float], front: AABB, floor_y: float, scale: float = 1.0) -> Array[Vector3]:
	var gap: float = GAP * scale
	var name_room: float = NAME_ROOM * scale
	var places: Array[Vector3] = []
	places.resize(boxes.size())
	if boxes.is_empty():
		return places
	var row_width: float = 0.0
	for box in boxes:
		row_width = maxf(row_width, box.size.x)
	row_width *= ROW_STRETCH

	var tall_first: Array = range(boxes.size())
	tall_first.sort_custom(func(a: int, b: int) -> bool:
		return a < b if is_equal_approx(boxes[a].end.y, boxes[b].end.y) else boxes[a].end.y > boxes[b].end.y)
	var rows: Array = [] # back to front: {members, width}
	for index: int in tall_first:
		var row: Dictionary = {}
		for candidate: Dictionary in rows:
			if candidate["width"] + gap + boxes[index].size.x <= row_width:
				row = candidate
				break
		if row.is_empty():
			row = {"members": [], "width": -gap}
			rows.append(row)
		row["members"].append(index)
		row["width"] += gap + boxes[index].size.x

	rows.reverse()
	var row_front: float = front.position.z - maxf(name_room, front.end.y * SIGHT_LINE)
	for row: Dictionary in rows:
		var members: Array = row["members"]
		members.sort_custom(func(a: int, b: int) -> bool:
			return a < b if is_equal_approx(genome_x[a], genome_x[b]) else genome_x[a] < genome_x[b])
		var left: float = front.get_center().x - row["width"] * 0.5
		var deepest: float = 0.0
		var tallest: float = 0.0
		for index: int in members:
			var box: AABB = boxes[index]
			places[index] = Vector3(roundf(left - box.position.x), floor_y - box.position.y, roundf(row_front - box.end.z))
			left += box.size.x + gap
			deepest = maxf(deepest, box.size.z)
			tallest = maxf(tallest, box.end.y)
		row_front -= deepest + maxf(name_room, tallest * SIGHT_LINE + name_room * NAME_SHARE)
	return places
