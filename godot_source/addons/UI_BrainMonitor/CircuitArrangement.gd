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
## A row may be this much wider than the widest circuit.
const ROW_STRETCH: float = 1.3


## [param boxes]: per circuit, the space it takes up relative to its front left plate corner (Array[AABB]).
## [param genome_x]: per circuit, its left edge in the genome (Array[float]); it sets the order within a row.
## [param front]: the space of the brain's own inputs and outputs. [param plate_y]: height of its plates.
## Returns one position per circuit, for its front left plate corner.
static func arrange(boxes: Array[AABB], genome_x: Array[float], front: AABB, plate_y: float) -> Array[Vector3]:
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
			if candidate["width"] + GAP + boxes[index].size.x <= row_width:
				row = candidate
				break
		if row.is_empty():
			row = {"members": [], "width": -GAP}
			rows.append(row)
		row["members"].append(index)
		row["width"] += GAP + boxes[index].size.x

	rows.reverse()
	var row_front: float = front.position.z - maxf(NAME_ROOM, front.end.y * SIGHT_LINE)
	for row: Dictionary in rows:
		var members: Array = row["members"]
		members.sort_custom(func(a: int, b: int) -> bool:
			return a < b if is_equal_approx(genome_x[a], genome_x[b]) else genome_x[a] < genome_x[b])
		var left: float = front.get_center().x - row["width"] * 0.5
		var deepest: float = 0.0
		var tallest: float = 0.0
		for index: int in members:
			var box: AABB = boxes[index]
			places[index] = Vector3(roundf(left - box.position.x), plate_y, roundf(row_front - box.end.z))
			left += box.size.x + GAP
			deepest = maxf(deepest, box.size.z)
			tallest = maxf(tallest, box.end.y)
		row_front -= deepest + maxf(NAME_ROOM, tallest * SIGHT_LINE)
	return places
