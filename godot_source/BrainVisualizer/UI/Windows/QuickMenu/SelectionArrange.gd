extends RefCounted
class_name SelectionArrange
## Plans align and distribute moves for selected cortical-area positions.
## Positions are FEAGI coordinates_3d. Only the chosen axis changes.
## Align snaps every position to the lowest value on that axis.
## Distribute keeps the lowest and highest values fixed and spaces the rest evenly.
## Even spacing uses integer division, so gaps differ by at most one voxel.
## Organize lays everything out as one even, level sheet, see [method organize].

const ACTION_ALIGN: StringName = &"align"
const ACTION_DISTRIBUTE: StringName = &"distribute"
const ALIGN_MINIMUM_COUNT: int = 2
const DISTRIBUTE_MINIMUM_COUNT: int = 3

enum Axis { X, Y, Z }


## True when [param axis] is X, Y, or Z.
static func is_axis(axis: int) -> bool:
	return axis == Axis.X or axis == Axis.Y or axis == Axis.Z


## "X", "Y", or "Z". Empty when [param axis] is not an axis.
static func axis_label(axis: int) -> String:
	match axis:
		Axis.X:
			return "X"
		Axis.Y:
			return "Y"
		Axis.Z:
			return "Z"
		_:
			return ""


## Planned coordinates for [param action] along [param axis], in the same order as [param positions].
static func plan_positions(action: StringName, positions: Array[Vector3i], axis: int) -> Array[Vector3i]:
	if action == ACTION_ALIGN:
		return align_positions(positions, axis)
	if action == ACTION_DISTRIBUTE:
		return distribute_positions(positions, axis)
	push_error("SelectionArrange: unknown action %s" % String(action))
	return _copy_positions(positions)


## Sets every position's [param axis] component to the lowest value in [param positions].
static func align_positions(positions: Array[Vector3i], axis: int) -> Array[Vector3i]:
	if not is_axis(axis):
		push_error("SelectionArrange: axis must be X, Y, or Z")
		return _copy_positions(positions)
	if positions.size() < ALIGN_MINIMUM_COUNT:
		return _copy_positions(positions)
	var target: int = _component(positions[0], axis)
	for position in positions:
		target = mini(target, _component(position, axis))
	var aligned: Array[Vector3i] = []
	for position in positions:
		aligned.append(_with_component(position, axis, target))
	return aligned


const ORGANIZE_GAP: int = 20 ## Empty space between neighbours
const ORGANIZE_KEEP_ROWS: int = 8 ## Up to this many keep the rows they are in, however long
const ORGANIZE_LONGEST: float = 3.0 ## More than this many times longer than wide is laid out in new rows


## Puts boxes on one level of [param axis] and spaces them evenly in rows there, without overlap. Returns their new corners.
## The order along both other axes stays. The middle one sets the place, so a few that are far away do not drag the rest along.
## Doing it again changes nothing, and doing it on another axis gives a sheet there, never a pile.
static func organize(corners: Array[Vector3i], sizes: Array[Vector3i], axis: int) -> Array[Vector3i]:
	var placed: Array[Vector3i] = _copy_positions(corners)
	if not is_axis(axis) or corners.size() < ALIGN_MINIMUM_COUNT:
		return placed
	var along: int = Axis.Z if axis == Axis.X else Axis.X
	var across: int = Axis.Z if axis == Axis.Y else Axis.Y
	var order: Array = range(corners.size())
	order.sort_custom(func(a: int, b: int) -> bool: return _precedes(corners, [across, along, axis], a, b))
	var rows: Array[Array] = _rows_as_they_stand(corners, sizes, across, order)
	if corners.size() > ORGANIZE_KEEP_ROWS:
		var span := _rows_size(rows, sizes, along, across)
		if maxf(span.x, span.y) > ORGANIZE_LONGEST * minf(span.x, span.y):
			rows = _new_rows(sizes, along, across, order)
	var row_at := 0
	for row in rows:
		row.sort_custom(func(a: int, b: int) -> bool: return _precedes(corners, [along, axis, across], a, b))
		var at := 0
		var height := 0
		for index: int in row:
			placed[index][along] = at
			placed[index][across] = row_at
			at += sizes[index][along] + ORGANIZE_GAP
			height = maxi(height, sizes[index][across])
		row_at += height + ORGANIZE_GAP
	for index in placed.size():
		placed[index][axis] = 0
	for each in 3:
		var by: int = _middle(corners, each) - _middle(placed, each)
		for index in placed.size():
			placed[index][each] += by
	return placed


## A new row starts where nothing of the row before reaches.
static func _rows_as_they_stand(corners: Array[Vector3i], sizes: Array[Vector3i], across: int, order: Array) -> Array[Array]:
	var rows: Array[Array] = []
	var reached := 0
	for index: int in order:
		if rows.is_empty() or corners[index][across] >= reached:
			rows.append([])
			reached = corners[index][across] + sizes[index][across]
		rows[-1].append(index)
		reached = maxi(reached, corners[index][across] + sizes[index][across])
	return rows


## Fills rows in [param order], as long as it takes to end up about as wide as high.
static func _new_rows(sizes: Array[Vector3i], along: int, across: int, order: Array) -> Array[Array]:
	var surface := 0.0
	var longest := 0
	for size in sizes:
		surface += float(size[along] + ORGANIZE_GAP) * float(size[across] + ORGANIZE_GAP)
		longest = maxi(longest, size[along] + ORGANIZE_GAP)
	var room: float = maxf(longest, sqrt(surface) * 1.3)
	var rows: Array[Array] = [[]]
	var used := 0
	for index: int in order:
		var length: int = sizes[index][along] + ORGANIZE_GAP
		if used + length > room and not rows[-1].is_empty():
			rows.append([])
			used = 0
		rows[-1].append(index)
		used += length
	return rows


static func _rows_size(rows: Array[Array], sizes: Array[Vector3i], along: int, across: int) -> Vector2:
	var span := Vector2.ZERO
	for row in rows:
		var length := 0
		var height := 0
		for index: int in row:
			length += sizes[index][along] + ORGANIZE_GAP
			height = maxi(height, sizes[index][across])
		span = Vector2(maxf(span.x, length), span.y + height + ORGANIZE_GAP)
	return span


static func _precedes(corners: Array[Vector3i], axes: Array, a: int, b: int) -> bool:
	for axis: int in axes:
		if corners[a][axis] != corners[b][axis]:
			return corners[a][axis] < corners[b][axis]
	return a < b


static func _middle(corners: Array[Vector3i], axis: int) -> int:
	var values: Array[int] = []
	for corner in corners:
		values.append(corner[axis])
	values.sort()
	return values[(values.size() - 1) / 2]


## Spaces [param positions] evenly on [param axis]. Endpoints stay put.
## Fewer than 3 positions, or a zero span, returns the input unchanged.
static func distribute_positions(positions: Array[Vector3i], axis: int) -> Array[Vector3i]:
	var distributed: Array[Vector3i] = _copy_positions(positions)
	if not is_axis(axis):
		push_error("SelectionArrange: axis must be X, Y, or Z")
		return distributed
	var count: int = positions.size()
	if count < DISTRIBUTE_MINIMUM_COUNT:
		return distributed
	var order: Array[int] = _order_by_axis(positions, axis)
	var lowest: int = _component(positions[order[0]], axis)
	var highest: int = _component(positions[order[count - 1]], axis)
	if lowest == highest:
		return distributed
	var span: int = highest - lowest
	var slots: int = count - 1
	for rank in count:
		var value: int = lowest + int((rank * span) / slots)
		var index: int = order[rank]
		distributed[index] = _with_component(positions[index], axis, value)
	return distributed


static func _component(position: Vector3i, axis: int) -> int:
	match axis:
		Axis.X:
			return position.x
		Axis.Y:
			return position.y
		Axis.Z:
			return position.z
		_:
			return 0


static func _with_component(position: Vector3i, axis: int, value: int) -> Vector3i:
	var updated := position
	match axis:
		Axis.X:
			updated.x = value
		Axis.Y:
			updated.y = value
		Axis.Z:
			updated.z = value
		_:
			pass
	return updated


static func _copy_positions(positions: Array[Vector3i]) -> Array[Vector3i]:
	var copied: Array[Vector3i] = []
	for position in positions:
		copied.append(position)
	return copied


## Ascending axis value. Equal values keep the earlier input index first.
static func _order_by_axis(positions: Array[Vector3i], axis: int) -> Array[int]:
	var order: Array[int] = []
	for index in positions.size():
		order.append(index)
	for index in range(1, order.size()):
		var key: int = order[index]
		var previous: int = index - 1
		while previous >= 0 and _comes_before(positions, axis, key, order[previous]):
			order[previous + 1] = order[previous]
			previous -= 1
		order[previous + 1] = key
	return order


static func _comes_before(positions: Array[Vector3i], axis: int, index_a: int, index_b: int) -> bool:
	var value_a: int = _component(positions[index_a], axis)
	var value_b: int = _component(positions[index_b], axis)
	if value_a == value_b:
		return index_a < index_b
	return value_a < value_b
