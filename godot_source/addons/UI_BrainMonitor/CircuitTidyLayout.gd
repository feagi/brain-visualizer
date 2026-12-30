extends RefCounted
## Sets a circuit's areas out by how signals run through it, for display: columns from left to right, each area right of
## what feeds it, connected areas level with each other, no empty stretches. Areas of one size at the same stage are most
## often copies doing the same job, so they stand together in a grid, in the order given.
##
## Works on plain sizes and links, so it can be tested without a genome. X is right, Y is up.

const GAP: float = 8.0
## Between areas in one grid.
const GRID_GAP: float = 5.0
const COLUMN_GAP: float = 16.0
## Between the columns of a stage that needs more than one.
const FOLD_GAP: float = 8.0
## Between the rows of a long flow.
const ROW_GAP: float = 45.0
const SWEEPS: int = 10
## Width against height of the finished layout.
const ASPECT: float = 2.6


## [param sizes]: width and height per item. [param links]: (from, to) pairs of item indices.
## [param entries]: items that the circuit's inputs feed; they start the flow. [param min_width]: room there is anyway.
## Returns the lower left corner per item.
static func arrange(sizes: Array[Vector2], links: Array[Vector2i], entries: Array[int], min_width: float) -> Array[Vector2]:
	var corners: Array[Vector2] = []
	corners.resize(sizes.size())
	if sizes.is_empty():
		return corners
	var next: Array[Array] = []
	for index in sizes.size():
		next.append([])
	for link in links:
		if link.x != link.y and not next[link.x].has(link.y):
			next[link.x].append(link.y)

	var grids: Array[Array] = [] # per grid, its items
	var grid_sizes: Array[Vector2] = []
	var grid_of := PackedInt32Array()
	grid_of.resize(sizes.size())
	var grid_stages: Array[Array] = []
	for stage in _stages(next, entries):
		var by_size: Dictionary = {}
		for item: int in stage:
			by_size.get_or_add(sizes[item], []).append(item)
		var stage_grids: Array = []
		for size: Vector2 in by_size:
			for item: int in by_size[size]:
				grid_of[item] = grids.size()
			stage_grids.append(grids.size())
			grids.append(by_size[size])
			var across: int = _across(size, by_size[size].size())
			var down: int = ceili(by_size[size].size() / float(across))
			grid_sizes.append(Vector2(across * (size.x + GRID_GAP) - GRID_GAP, down * (size.y + GRID_GAP) - GRID_GAP))
		grid_stages.append(stage_grids)
	var near: Array[Array] = [] # grids linked either way, once per link
	for index in grids.size():
		near.append([])
	for from in sizes.size():
		for to: int in next[from]:
			if grid_of[from] != grid_of[to]:
				near[grid_of[from]].append(grid_of[to])
				near[grid_of[to]].append(grid_of[from])

	var grid_corners: Array[Vector2] = _arrange_stages(grid_stages, grid_sizes, near, min_width)
	for index in grids.size():
		var size: Vector2 = sizes[grids[index][0]]
		var across: int = _across(size, grids[index].size())
		for at in grids[index].size(): # reads from the top left
			corners[grids[index][at]] = grid_corners[index] + Vector2(
				(at % across) * (size.x + GRID_GAP), grid_sizes[index].y - size.y - (at / across) * (size.y + GRID_GAP))
	return corners


## Columns of a grid of [param count] areas that comes out about square.
static func _across(size: Vector2, count: int) -> int:
	return clampi(roundi(sqrt(count * (size.y + GRID_GAP) / (size.x + GRID_GAP))), 1, count)


static func _arrange_stages(stages: Array[Array], sizes: Array[Vector2], near: Array[Array], min_width: float) -> Array[Vector2]:
	var limit: float = _column_height(stages, sizes, min_width)
	var middle: Array[float] = []
	middle.resize(sizes.size())
	for stage in stages:
		_stack(stage, sizes, middle, limit, near, false)
	for sweep in SWEEPS:
		var order: Array = range(stages.size())
		if sweep % 2 == 1:
			order.reverse()
		for at: int in order:
			var wanted: Dictionary = {}
			for item: int in stages[at]:
				wanted[item] = _mean_middle(near[item], middle, middle[item])
			stages[at].sort_custom(func(a: int, b: int) -> bool:
				return a < b if is_equal_approx(wanted[a], wanted[b]) else wanted[a] < wanted[b])
			_stack(stages[at], sizes, middle, limit, near, sweep > 1)

	return _place_in_rows(stages, sizes, middle, limit)


## A long flow continues in a row below, like lines of text, so the layout keeps its shape.
static func _place_in_rows(stages: Array[Array], sizes: Array[Vector2], middle: Array[float], limit: float) -> Array[Vector2]:
	var corners: Array[Vector2] = []
	corners.resize(sizes.size())
	var columns: Array = [] # [items, width, gap after it]
	var total: float = 0.0
	var tallest: float = 1.0
	for stage in stages:
		var folded: Array = _fold(stage, sizes, limit)
		for at in folded.size():
			var width: float = 0.0
			for item: int in folded[at]:
				width = maxf(width, sizes[item].x)
			var gap: float = FOLD_GAP if at < folded.size() - 1 else COLUMN_GAP
			columns.append([folded[at], width, gap])
			total += width + gap
			var span: Vector2 = _span(folded[at], sizes, middle)
			tallest = maxf(tallest, span.y - span.x)
	var row_count: int = maxi(1, roundi(sqrt(total / (ASPECT * tallest))))
	var rows: Array = []
	var x: float = INF
	for column: Array in columns:
		if x + column[1] * 0.5 > total / row_count:
			rows.append([])
			x = 0.0
		rows.back().append([column, x])
		x += column[1] + column[2]
	rows.reverse() # the flow starts at the top; build from the floor up
	var floor_y: float = 0.0
	for row: Array in rows:
		var low: float = INF
		var high: float = -INF
		for placed: Array in row:
			var span: Vector2 = _span(placed[0][0], sizes, middle)
			low = minf(low, span.x)
			high = maxf(high, span.y)
		for placed: Array in row:
			for item: int in placed[0][0]:
				corners[item] = Vector2(
					roundf(placed[1] + (placed[0][1] - sizes[item].x) * 0.5), roundf(floor_y + middle[item] - sizes[item].y * 0.5 - low))
		floor_y += high - low + ROW_GAP
	return corners


## Lowest and highest point of a column.
static func _span(column: Array, sizes: Array[Vector2], middle: Array[float]) -> Vector2:
	var span := Vector2(INF, -INF)
	for item: int in column:
		span = Vector2(minf(span.x, middle[item] - sizes[item].y * 0.5), maxf(span.y, middle[item] + sizes[item].y * 0.5))
	return span


## Items by their longest distance from the start of the flow. Links that close a loop do not count.
static func _stages(next: Array[Array], entries: Array[int]) -> Array[Array]:
	var count: int = next.size()
	var state := PackedInt32Array() # 0 new, 1 on the current path, 2 done
	state.resize(count)
	var finished: Array[int] = []
	var forward: Array[Array] = []
	for index in count:
		forward.append([])
	var is_fed := PackedByteArray()
	is_fed.resize(count)
	for index in count:
		for to: int in next[index]:
			is_fed[to] = 1
	var starts: Array[int] = entries.duplicate()
	for index in count:
		if is_fed[index] == 0:
			starts.append(index)
	starts.append_array(range(count)) # loops nothing leads into
	for start in starts:
		if state[start] != 0:
			continue
		state[start] = 1
		var path: Array = [[start, 0]]
		while not path.is_empty():
			var top: Array = path.back()
			var item: int = top[0]
			if top[1] < next[item].size():
				var to: int = next[item][top[1]]
				top[1] += 1
				if state[to] != 1:
					forward[item].append(to)
				if state[to] == 0:
					state[to] = 1
					path.append([to, 0])
			else:
				state[item] = 2
				finished.append(item)
				path.pop_back()
	var depth := PackedInt32Array()
	depth.resize(count)
	var deepest: int = 0
	finished.reverse()
	for item in finished:
		for to: int in forward[item]:
			depth[to] = maxi(depth[to], depth[item] + 1)
			deepest = maxi(deepest, depth[to])
	# An item that starts a flow of its own moves up to just before what it feeds.
	for item in finished:
		if is_fed[item] == 0 and not entries.has(item) and not forward[item].is_empty():
			var first: int = deepest
			for to: int in forward[item]:
				first = mini(first, depth[to] - 1)
			depth[item] = maxi(first, 0)
	var stages: Array[Array] = []
	for index in deepest + 1:
		stages.append([])
	for index in count:
		stages[depth[index]].append(index)
	return stages.filter(func(stage: Array) -> bool: return not stage.is_empty())


## The column height that gives the layout its shape.
static func _column_height(stages: Array[Array], sizes: Array[Vector2], min_width: float) -> float:
	var tallest: float = 0.0
	for size in sizes:
		tallest = maxf(tallest, size.y)
	var limit: float = tallest
	while true:
		var width: float = 0.0
		for stage in stages:
			for column: Array in _fold(stage, sizes, limit):
				var widest: float = 0.0
				for item: int in column:
					widest = maxf(widest, sizes[item].x)
				width += widest + COLUMN_GAP
		if width <= maxf(limit * ASPECT, min_width) or limit > 100000.0:
			return limit
		limit *= 1.15
	return limit


## Splits a stage, in order, into columns no taller than [param limit].
static func _fold(stage: Array, sizes: Array[Vector2], limit: float) -> Array:
	var columns: Array = [[]]
	var height: float = 0.0
	for item: int in stage:
		if height > 0.0 and height + sizes[item].y > limit:
			columns.append([])
			height = 0.0
		columns.back().append(item)
		height += sizes[item].y + GAP
	return columns


## Stacks each column in order and slides it to be level with what it is linked to.
static func _stack(stage: Array, sizes: Array[Vector2], middle: Array[float], limit: float, near: Array[Array], follow: bool) -> void:
	for column: Array in _fold(stage, sizes, limit):
		var height: float = -GAP
		var pull: float = 0.0
		for item: int in column:
			height += sizes[item].y + GAP
			pull += _mean_middle(near[item], middle, limit * 0.5)
		var y: float = clampf(pull / column.size() - height * 0.5, 0.0, maxf(limit - height, 0.0)) if follow else maxf(limit - height, 0.0) * 0.5
		for item: int in column:
			middle[item] = y + sizes[item].y * 0.5
			y += sizes[item].y + GAP


static func _mean_middle(items: Array, middle: Array[float], otherwise: float) -> float:
	if items.is_empty():
		return otherwise
	var sum: float = 0.0
	for item: int in items:
		sum += middle[item]
	return sum / items.size()
