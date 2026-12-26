extends RefCounted
## Map-style placement of cortical area names on screen. Pure geometry: no scene access.
##
## "Show only what fits": a name may sit in its default slot (just below its area) or just above it.
## If neither is free of names already placed, region titles and I/O arrows, the name is hidden.
## There are no rows, no slides and no leader lines. Names are placed greedily by priority.
## All units are viewport pixels with Y pointing down.
##
## Entry: { key, anchor_rect_px: Rect2, default_center_px: Vector2, label_size_px: Vector2,
##          priority: int (see PRIORITY_*), depth: float, prev_slot: int (slot shown last layout, or SLOT_NONE),
##          kind: int (KIND_*, optional), container: Variant (plate / region id, optional) }
## Result per key: { visible: bool, slot: int, offset_px: Vector2, rect_px: Rect2 }
## offset_px is the shift from the default slot.
##
## Group labels ([method layout_with_groups]): names that do not fit are counted in one label per (kind, container),
## for example "12 input areas". Pass 1 places the names. Hidden names form groups. Pass 2 re-runs with each group
## ranked after FIRING and before OTHER, so a group claims its spot before ordinary names do. Names pass 2 displaces
## join their group's count. A group label is never hidden: it tries candidate spots below and above its members'
## bbox at several x positions; if none is free it takes the best one and evicts the non-ALWAYS names it overlaps
## (they join their own group's count).


## Never hidden, placed first: hovered area, the area named on the bottom line, selected areas.
## When neither slot is free they still show in the default slot.
const PRIORITY_ALWAYS: int = 0
## Held by a focus indicator (Connection Inspector). Hideable.
const PRIORITY_HELD: int = 1
const PRIORITY_FIRING: int = 2
const PRIORITY_OTHER: int = 3
## Never named, only counted in its group. For areas with no reason to show a name (see AreaNameLabelVisibility.name_has_reason).
const PRIORITY_COUNT_ONLY: int = 4
## Group labels rank after FIRING and before OTHER names.
const PRIORITY_GROUP: float = 2.5

## What an area is, for grouping. An output twin counts as output.
const KIND_AREA: int = 0
const KIND_INPUT: int = 1
const KIND_OUTPUT: int = 2
const GROUP_KEY_PREFIX: String = "@group|"
## Group candidate x positions: center, then +w, -w, +2w, -2w ... (w = group label width), each below then above.
## Only candidates whose x-range overlaps the members' bbox x-span enough are allowed (see [method _group_allowed]);
## the centre column always is, so a group always has at least centre in 3 rows.
## A group's slot is candidate index = x_index * GROUP_SIDES + side (side 0 below, 1 above, 2 below 2: one label height
## plus NEW_PAD_PX under the normal below row). Candidates are tried x-major: per x position below, above, below 2.
const GROUP_SIDES: int = 3
const GROUP_X_CANDIDATES: int = 7
## How many groups had to overlap an ALWAYS name or an obstacle (no candidate avoided them). Test counter.
static var forced_overlap_count: int = 0
## How many groups used the fallback branch (no free allowed candidate). Test counter.
static var fallback_count: int = 0

const SLOT_BELOW: int = 0
const SLOT_ABOVE: int = 1
const SLOT_NONE: int = -1
## Space between a label and its area.
const GAP_PX: float = 3.0
## Clearance a name that was not visible before needs around it.
const NEW_PAD_PX: float = 4.0
## A name that was visible keeps its spot while it is still free with no padding (hysteresis).
const KEEP_PAD_PX: float = 0.0
const CELL_PX: float = 64.0
const _INV_CELL: float = 1.0 / 64.0
const _HIDDEN: Dictionary = {"visible": false, "slot": SLOT_NONE, "offset_px": Vector2.ZERO, "rect_px": Rect2()}


## Screen center of [param slot] for one entry.
static func slot_center(entry: Dictionary, slot: int) -> Vector2:
	var base: Vector2 = entry["default_center_px"]
	if slot == SLOT_ABOVE:
		var size: Vector2 = entry["label_size_px"]
		var anchor: Rect2 = entry["anchor_rect_px"]
		return Vector2(base.x, anchor.position.y - GAP_PX - size.y * 0.5)
	return base


## "N input areas", "N output areas", "N areas"; a count of 1 is singular.
static func group_text(kind: int, count: int) -> String:
	var noun: String = "area" if count == 1 else "areas"
	match kind:
		KIND_INPUT:
			return "%d input %s" % [count, noun]
		KIND_OUTPUT:
			return "%d output %s" % [count, noun]
	return "%d %s" % [count, noun]


## Input = IPU, output = OPU, otherwise area. An output twin (the Outputs-plate copy of a both-way area) counts as output.
static func kind_of(is_ipu: bool, is_opu: bool, is_output_twin: bool) -> int:
	if is_output_twin or is_opu:
		return KIND_OUTPUT
	if is_ipu:
		return KIND_INPUT
	return KIND_AREA


## Container id of areas that sit on no region, I/O pair or plate. [method cluster_free_entries] replaces it per cluster.
const FREE_CONTAINER: int = -1
## Free areas whose anchor rects are within this many px of each other (single link) share one group.
const FREE_CLUSTER_GAP_PX: float = 48.0


## The container an area counts in: its region or I/O pair (BrainRegion3D ancestor id), else its plate id
## (core-cluster or modulator plate), else [constant FREE_CONTAINER]. Ids of 0 mean "none".
static func resolve_container(region_id: int, plate_id: int) -> int:
	if region_id != 0:
		return region_id
	if plate_id != 0:
		return plate_id
	return FREE_CONTAINER


## Gives every entry whose container is [constant FREE_CONTAINER] a cluster container "free:<smallest member key>".
## Clusters are per kind and single-link: anchor rects within [param gap_px] of each other join. The container is
## the smallest member key, so it does not change from frame to frame while the cluster's membership holds.
## Edits [param entries] in place. Pure: no scene access.
static func cluster_free_entries(entries: Array, gap_px: float = FREE_CLUSTER_GAP_PX) -> void:
	var by_kind: Dictionary = {}
	for i in range(entries.size()):
		var ed: Dictionary = entries[i]
		if ed.get("container", FREE_CONTAINER) != FREE_CONTAINER:
			continue
		var kind: int = int(ed.get("kind", KIND_AREA))
		if not by_kind.has(kind):
			by_kind[kind] = []
		(by_kind[kind] as Array).append(i)
	for kind in by_kind.keys():
		var idx: Array = by_kind[kind]
		var n: int = idx.size()
		var rects: Array = []
		var order: Array = []
		var max_w: float = 0.0
		for a in range(n):
			var r: Rect2 = (entries[idx[a]] as Dictionary)["anchor_rect_px"]
			rects.append(r)
			order.append(a)
			max_w = maxf(max_w, r.size.x)
		order.sort_custom(func(p: int, q: int) -> bool: return (rects[p] as Rect2).position.x < (rects[q] as Rect2).position.x)
		var parent := PackedInt32Array()
		parent.resize(n)
		for a in range(n):
			parent[a] = a
		for oi in range(n):
			var a: int = order[oi]
			var ra: Rect2 = rects[a]
			var oj: int = oi - 1
			while oj >= 0:
				var b: int = order[oj]
				var rb: Rect2 = rects[b]
				if ra.position.x - rb.position.x > gap_px + max_w:
					break
				if ra.grow(gap_px).intersects(rb, true):
					var root_a: int = a
					while parent[root_a] != root_a:
						root_a = parent[root_a]
					var root_b: int = b
					while parent[root_b] != root_b:
						root_b = parent[root_b]
					if root_a != root_b:
						parent[root_a] = root_b
				oj -= 1
		var min_key: Dictionary = {}
		for a in range(n):
			var root: int = a
			while parent[root] != root:
				root = parent[root]
			var key: Variant = (entries[idx[a]] as Dictionary)["key"]
			if not min_key.has(root) or key < min_key[root]:
				min_key[root] = key
		for a in range(n):
			var root: int = a
			while parent[root] != root:
				root = parent[root]
			(entries[idx[a]] as Dictionary)["container"] = "free:%s" % str(min_key[root])


static func group_key(kind: int, container: Variant) -> String:
	return "%s%d|%s" % [GROUP_KEY_PREFIX, kind, str(container)]


## Names only: one pass, no groups.
static func layout(entries: Array, obstacles: Array, viewport_rect: Rect2) -> Dictionary:
	return _run(entries, obstacles, viewport_rect, Callable(), {})["names"]


## Names and group labels. [param group_size_px] maps a group text to its on-screen size (Callable(String) -> Vector2).
## [param prev_group_slots] maps a group key to the slot it held last layout.
## Returns { "names": {key: result}, "groups": {group_key: { visible, slot, offset_px, rect_px, kind, container, count, text, members }} }.
## A group's rect_px is sized for the largest count it could show, so a count change never moves it.
static func layout_with_groups(entries: Array, obstacles: Array, viewport_rect: Rect2, group_size_px: Callable, prev_group_slots: Dictionary) -> Dictionary:
	return _run(entries, obstacles, viewport_rect, group_size_px, prev_group_slots)


## Flat per-entry arrays: the placement loops never touch a Dictionary.
class _Rows:
	var n: int = 0
	var keys: Array = []
	var cx := PackedFloat32Array()
	var cy := PackedFloat32Array()
	var w := PackedFloat32Array()
	var h := PackedFloat32Array()
	var ay := PackedFloat32Array() # top of the area box the label hangs from
	var prio := PackedFloat32Array()
	var prev := PackedInt32Array()
	var gid := PackedInt32Array()
	var group_area := PackedFloat32Array() # anchor box area of group rows, for ranking, indexed by row
	var gx0 := PackedFloat32Array() # members' bbox x-span of group rows, indexed by row
	var gx1 := PackedFloat32Array()

	func size_to(count: int) -> void:
		n = count
		keys.resize(count)
		cx.resize(count)
		cy.resize(count)
		w.resize(count)
		h.resize(count)
		ay.resize(count)
		prio.resize(count)
		prev.resize(count)

	## Appends one group row.
	func add_group(key: Variant, anchor: Rect2, center: Vector2, size: Vector2, prev_slot: int) -> void:
		keys.append(key)
		cx.append(center.x)
		cy.append(center.y)
		w.append(size.x)
		h.append(size.y)
		ay.append(anchor.position.y)
		prio.append(PRIORITY_GROUP)
		prev.append(prev_slot)
		group_area.resize(n + 1)
		group_area[n] = anchor.size.x * anchor.size.y
		gx0.resize(n + 1)
		gx1.resize(n + 1)
		gx0[n] = anchor.position.x
		gx1[n] = anchor.end.x
		n += 1


## Uniform grid of CELL_PX cells holding rect ids as linked nodes in flat packed arrays (no per-cell allocation).
## Each rect carries the rank order of the name that owns it (-1 for obstacles and groups). A query at order K only
## sees rects with order below K, which is what lets pass 2 reuse the pass-1 grid instead of rebuilding it.
class _Grid:
	var head := PackedInt32Array()
	var node_rect := PackedInt32Array()
	var node_next := PackedInt32Array()
	var rects := PackedFloat32Array()
	var rect_order := PackedInt32Array()
	var ox: float = 0.0
	var oy: float = 0.0
	var gw: int = 1
	var gh: int = 1

	func setup(origin: Vector2, size: Vector2) -> void:
		ox = origin.x
		oy = origin.y
		gw = maxi(1, ceili(size.x * 0.015625) + 1)
		gh = maxi(1, ceili(size.y * 0.015625) + 1)
		head.resize(gw * gh)
		head.fill(-1)

	func insert(x0: float, y0: float, x1: float, y1: float, order: int) -> void:
		var idx: int = rect_order.size()
		rect_order.append(order)
		rects.append(x0)
		rects.append(y0)
		rects.append(x1)
		rects.append(y1)
		var cx0: int = clampi(floori((x0 - ox) * 0.015625), 0, gw - 1)
		var cx1: int = clampi(floori((x1 - ox) * 0.015625), 0, gw - 1)
		var cy0: int = clampi(floori((y0 - oy) * 0.015625), 0, gh - 1)
		var cy1: int = clampi(floori((y1 - oy) * 0.015625), 0, gh - 1)
		for cy in range(cy0, cy1 + 1):
			var row: int = cy * gw
			for cx in range(cx0, cx1 + 1):
				var c: int = row + cx
				node_rect.append(idx)
				node_next.append(head[c])
				head[c] = node_rect.size() - 1

	## True when the padded rect overlaps no stored rect with order below [param below_order].
	func is_free(x0: float, y0: float, x1: float, y1: float, below_order: int) -> bool:
		var cx0: int = clampi(floori((x0 - ox) * 0.015625), 0, gw - 1)
		var cx1: int = clampi(floori((x1 - ox) * 0.015625), 0, gw - 1)
		var cy0: int = clampi(floori((y0 - oy) * 0.015625), 0, gh - 1)
		var cy1: int = clampi(floori((y1 - oy) * 0.015625), 0, gh - 1)
		for cy in range(cy0, cy1 + 1):
			var row: int = cy * gw
			for cx in range(cx0, cx1 + 1):
				var n: int = head[row + cx]
				while n >= 0:
					var ri: int = node_rect[n]
					if rect_order[ri] < below_order:
						var o: int = ri * 4
						if x0 < rects[o + 2] and x1 > rects[o] and y0 < rects[o + 3] and y1 > rects[o + 1]:
							return false
					n = node_next[n]
		return true


class _Out:
	var vis := PackedByteArray()
	var slot := PackedInt32Array()
	var rx := PackedFloat32Array()
	var ry := PackedFloat32Array()
	var ridx := PackedInt32Array() # id of the rect the row put in the grid

	func fit(n: int) -> void:
		vis.resize(n)
		slot.resize(n)
		rx.resize(n)
		ry.resize(n)
		ridx.resize(n)

	func dup() -> _Out:
		var o := _Out.new()
		# Packed arrays are shared by reference in GDScript, so each one is duplicated.
		o.vis = vis.duplicate()
		o.slot = slot.duplicate()
		o.rx = rx.duplicate()
		o.ry = ry.duplicate()
		o.ridx = ridx.duplicate()
		return o


const _ALL_ORDERS: int = 1 << 30
## _place_range modes: what a row sees in the grid and the order its own rect is stored with.
const _MODE_FIRST_PASS: int = 0 # sees every rect; own order = its position
const _MODE_REDO: int = 1 # sees rects of earlier positions; own order = its position
const _MODE_GROUP: int = 2 # sees rects below [param see_fixed]; own order = -1 (before every name)


## Places the rows ids[from:to] greedily into [param grid] and records the results in [param out].
## The grid query is written out inline: this is the hot loop.
static func _place_range(rows: _Rows, grid: _Grid, out: _Out, ids: PackedInt32Array, from: int, to: int, vx0: float, vy0: float, vx1: float, vy1: float, mode: int, see_fixed: int) -> void:
	var head: PackedInt32Array = grid.head
	var node_rect: PackedInt32Array = grid.node_rect
	var node_next: PackedInt32Array = grid.node_next
	var rects: PackedFloat32Array = grid.rects
	var rect_order: PackedInt32Array = grid.rect_order
	var gox: float = grid.ox
	var goy: float = grid.oy
	var gw: int = grid.gw
	var gh: int = grid.gh
	# Local aliases: packed arrays are shared by reference, so these read and write the same data without member lookups.
	var r_cx: PackedFloat32Array = rows.cx
	var r_cy: PackedFloat32Array = rows.cy
	var r_w: PackedFloat32Array = rows.w
	var r_h: PackedFloat32Array = rows.h
	var r_ay: PackedFloat32Array = rows.ay
	var r_prev: PackedInt32Array = rows.prev
	var r_prio: PackedFloat32Array = rows.prio
	var o_vis: PackedByteArray = out.vis
	var o_slot: PackedInt32Array = out.slot
	var o_rx: PackedFloat32Array = out.rx
	var o_ry: PackedFloat32Array = out.ry
	var o_ridx: PackedInt32Array = out.ridx
	for pos in range(from, to):
		var i: int = ids[pos]
		var see: int = _ALL_ORDERS
		var own: int = pos
		if mode == _MODE_REDO:
			see = pos
		elif mode == _MODE_GROUP:
			see = see_fixed
			own = -1
		var w: float = r_w[i]
		var h: float = r_h[i]
		var bx: float = r_cx[i] - w * 0.5
		var by: float = r_cy[i] - h * 0.5
		var ay: float = r_ay[i] - GAP_PX - h
		var prev: int = r_prev[i]
		var chosen: int = SLOT_NONE
		var cy: float = by
		if bx < vx1 and bx + w > vx0:
			# Attempt 0: the slot held last time, with no padding (hysteresis). 1: below. 2: above.
			for attempt in range(3):
				var ty: float
				var pad: float = NEW_PAD_PX
				var slot_try: int
				if attempt == 0:
					if prev != SLOT_BELOW and prev != SLOT_ABOVE:
						continue
					slot_try = prev
					ty = by if prev == SLOT_BELOW else ay
					pad = KEEP_PAD_PX
				elif attempt == 1:
					if prev == SLOT_BELOW:
						continue
					slot_try = SLOT_BELOW
					ty = by
				else:
					if prev == SLOT_ABOVE:
						continue
					slot_try = SLOT_ABOVE
					ty = ay
				if not (ty < vy1 and ty + h > vy0):
					continue
				var x0: float = bx - pad
				var y0: float = ty - pad
				var x1: float = bx + w + pad
				var y1: float = ty + h + pad
				var cx0: int = clampi(floori((x0 - gox) * 0.015625), 0, gw - 1)
				var cx1: int = clampi(floori((x1 - gox) * 0.015625), 0, gw - 1)
				var cy0: int = clampi(floori((y0 - goy) * 0.015625), 0, gh - 1)
				var cy1: int = clampi(floori((y1 - goy) * 0.015625), 0, gh - 1)
				var blocked: bool = false
				var gy: int = cy0
				while gy <= cy1 and not blocked:
					var gx: int = cx0
					while gx <= cx1:
						var n: int = head[gy * gw + gx]
						while n >= 0:
							var ri: int = node_rect[n]
							if rect_order[ri] < see:
								var o: int = ri * 4
								if x0 < rects[o + 2] and x1 > rects[o] and y0 < rects[o + 3] and y1 > rects[o + 1]:
									blocked = true
									break
							n = node_next[n]
						if blocked:
							break
						gx += 1
					gy += 1
				if not blocked:
					chosen = slot_try
					cy = ty
					break
		if chosen == SLOT_NONE and r_prio[i] == 0.0:
			# Hovered, bottom-line and selected names are never hidden, even when nothing is free.
			chosen = SLOT_BELOW
			cy = by
		if chosen == SLOT_NONE:
			o_vis[i] = 0
			o_slot[i] = SLOT_NONE
			o_ridx[i] = -1
			continue
		# Insert the rect (same as _Grid.insert, written out here).
		var new_idx: int = rect_order.size()
		o_ridx[i] = new_idx
		rect_order.append(own)
		rects.append(bx)
		rects.append(cy)
		rects.append(bx + w)
		rects.append(cy + h)
		var ix0: int = clampi(floori((bx - gox) * 0.015625), 0, gw - 1)
		var ix1: int = clampi(floori((bx + w - gox) * 0.015625), 0, gw - 1)
		var iy0: int = clampi(floori((cy - goy) * 0.015625), 0, gh - 1)
		var iy1: int = clampi(floori((cy + h - goy) * 0.015625), 0, gh - 1)
		for iy in range(iy0, iy1 + 1):
			for ix in range(ix0, ix1 + 1):
				var cell: int = iy * gw + ix
				node_rect.append(new_idx)
				node_next.append(head[cell])
				head[cell] = node_rect.size() - 1
		o_vis[i] = 1
		o_slot[i] = chosen
		o_rx[i] = bx
		o_ry[i] = cy


## Rect of group row [param gi] at candidate [param idx] (x_index * GROUP_SIDES + side), clamped into the viewport.
static func _group_rect(rows: _Rows, gi: int, idx: int, vx0: float, vy0: float, vx1: float, vy1: float) -> Rect2:
	var w: float = rows.w[gi]
	var h: float = rows.h[gi]
	var xi: int = idx / GROUP_SIDES
	var side: int = idx % GROUP_SIDES
	var step: int = 0
	if xi > 0:
		step = ((xi + 1) >> 1) if (xi & 1) == 1 else -(xi >> 1)
	var x: float = rows.cx[gi] + float(step) * w - w * 0.5
	var ty: float = rows.cy[gi] - h * 0.5
	if side == 1:
		ty = rows.ay[gi] - GAP_PX - h
	elif side == 2:
		# NEW_PAD_PX (not GAP_PX): a row with a smaller gap could never pass the padded free check next to the below row.
		ty = rows.cy[gi] + h * 0.5 + NEW_PAD_PX
	x = clampf(x, vx0, maxf(vx0, vx1 - w))
	ty = clampf(ty, vy0, maxf(vy0, vy1 - h))
	return Rect2(x, ty, w, h)


## True when the candidate rect's x-range overlaps the members' bbox x-span by at least a quarter of the smaller of
## the label width and the span width, so part of the label sits directly under or over its own areas. The centre
## column (candidates 0 to GROUP_SIDES - 1, centred on the bbox centre) is always allowed.
static func _group_allowed(rows: _Rows, gi: int, rect: Rect2, idx: int = -1) -> bool:
	if idx >= 0 and idx < GROUP_SIDES:
		return true
	var w: float = rows.w[gi]
	var x0: float = rows.gx0[gi]
	var x1: float = rows.gx1[gi]
	var overlap: float = minf(rect.end.x, x1) - maxf(rect.position.x, x0)
	return overlap >= minf(w, x1 - x0) * 0.25 - 0.01


static func _overlap_area(a: Rect2, x0: float, y0: float, x1: float, y1: float) -> float:
	var ow: float = minf(a.end.x, x1) - maxf(a.position.x, x0)
	var oh: float = minf(a.end.y, y1) - maxf(a.position.y, y0)
	return ow * oh if ow > 0.0 and oh > 0.0 else 0.0


## Places group row [param gi]. Never hides it. Order: the held candidate, then free candidates (padded), then the
## fallback over the allowed candidates only: the one with the least overlap on unevictable rects (obstacles, groups, ALWAYS names), fewest
## evicted names, earliest; names of order [always_prefix, see_fixed) it overlaps are evicted.
static func _place_group(rows: _Rows, grid: _Grid, out: _Out, gi: int, vx0: float, vy0: float, vx1: float, vy1: float, see_fixed: int, always_prefix: int, order: PackedInt32Array, fixed: PackedFloat32Array, evicted: PackedInt32Array, delta: PackedFloat32Array, removed: PackedFloat32Array) -> void:
	var n_cand: int = GROUP_X_CANDIDATES * GROUP_SIDES
	var prev: int = rows.prev[gi]
	var chosen: int = -1
	var rect := Rect2()
	if prev >= 0 and prev < n_cand:
		rect = _group_rect(rows, gi, prev, vx0, vy0, vx1, vy1)
		if _group_allowed(rows, gi, rect, prev) and grid.is_free(rect.position.x, rect.position.y, rect.end.x, rect.end.y, see_fixed):
			chosen = prev
	if chosen < 0:
		for idx in range(n_cand):
			if idx == prev:
				continue
			rect = _group_rect(rows, gi, idx, vx0, vy0, vx1, vy1)
			if not _group_allowed(rows, gi, rect, idx):
				continue
			var p: float = NEW_PAD_PX
			if grid.is_free(rect.position.x - p, rect.position.y - p, rect.end.x + p, rect.end.y + p, see_fixed):
				chosen = idx
				break
	if chosen < 0:
		var best: int = -1
		var best_hard: float = INF
		var best_evict: int = 1 << 30
		for idx in range(n_cand):
			var r: Rect2 = _group_rect(rows, gi, idx, vx0, vy0, vx1, vy1)
			if not _group_allowed(rows, gi, r, idx):
				continue
			var hard: float = 0.0
			# Obstacles and other group labels count as hard when closer than NEW_PAD_PX, so a clear row beats touching.
			var rp: Rect2 = r.grow(NEW_PAD_PX)
			for f in range(0, fixed.size(), 4):
				hard += _overlap_area(rp, fixed[f], fixed[f + 1], fixed[f + 2], fixed[f + 3])
			var n_ev: int = 0
			for pos in range(0, see_fixed):
				var i: int = order[pos]
				if out.vis[i] == 0:
					continue
				var ov: float = _overlap_area(r, out.rx[i], out.ry[i], out.rx[i] + rows.w[i], out.ry[i] + rows.h[i])
				if ov <= 0.0:
					continue
				if pos < always_prefix:
					hard += ov
				else:
					n_ev += 1
			if hard < best_hard - 0.001 or (absf(hard - best_hard) <= 0.001 and n_ev < best_evict):
				best = idx
				best_hard = hard
				best_evict = n_ev
		fallback_count += 1
		chosen = maxi(best, 0) # no allowed candidate at all (viewport clamp): the centre slot, never further out
		rect = _group_rect(rows, gi, chosen, vx0, vy0, vx1, vy1)
		var true_overlap: float = 0.0
		for f in range(0, fixed.size(), 4):
			true_overlap += _overlap_area(rect, fixed[f], fixed[f + 1], fixed[f + 2], fixed[f + 3])
		for pos in range(0, always_prefix):
			var ia: int = order[pos]
			if out.vis[ia] != 0:
				true_overlap += _overlap_area(rect, out.rx[ia], out.ry[ia], out.rx[ia] + rows.w[ia], out.ry[ia] + rows.h[ia])
		if true_overlap > 0.001:
			forced_overlap_count += 1
		for pos in range(always_prefix, see_fixed):
			var i2: int = order[pos]
			if out.vis[i2] == 0:
				continue
			var nr := Rect2(out.rx[i2], out.ry[i2], rows.w[i2], rows.h[i2])
			if _overlap_area(rect, nr.position.x, nr.position.y, nr.end.x, nr.end.y) <= 0.0:
				continue
			grid.rect_order[out.ridx[i2]] = _ALL_ORDERS
			for v in [nr.position.x, nr.position.y, nr.end.x, nr.end.y]:
				delta.append(v)
				removed.append(v)
			out.vis[i2] = 0
			out.slot[i2] = SLOT_NONE
			out.ridx[i2] = -1
			evicted.append(i2)
	grid.insert(rect.position.x, rect.position.y, rect.end.x, rect.end.y, -1)
	out.ridx[gi] = grid.rect_order.size() - 1
	out.vis[gi] = 1
	out.slot[gi] = chosen
	out.rx[gi] = rect.position.x
	out.ry[gi] = rect.position.y
	fixed.append(rect.position.x)
	fixed.append(rect.position.y)
	fixed.append(rect.end.x)
	fixed.append(rect.end.y)


static func _rank_key(prio: float, area: float, depth: float, index: int) -> int:
	var rank: float = prio * 1000.0 + (1.0 - area / (area + 4000.0)) * 500.0 + depth / (depth + 100.0)
	return (int(rank * 1024.0) << 16) | index


## Group id of row [param i]: one per (kind, container). Created on first sight.
static func _gid_of(entries: Array, i: int, per_kind: Array, g_kind: Array, g_container: Array) -> int:
	var ed: Dictionary = entries[i]
	var kind: int = clampi(int(ed.get("kind", KIND_AREA)), 0, 2)
	var container: Variant = ed.get("container", "")
	var d: Dictionary = per_kind[kind]
	var g: int = d.get(container, -1)
	if g < 0:
		g = g_kind.size()
		d[container] = g
		g_kind.append(kind)
		g_container.append(container)
	return g


static func _run(entries: Array, obstacles: Array, viewport_rect: Rect2, group_size_px: Callable, prev_group_slots: Dictionary) -> Dictionary:
	var count: int = entries.size()
	var rows := _Rows.new()
	rows.size_to(count)
	var grouping: bool = group_size_px.is_valid()
	# Rank: priority, then larger on-screen area box, then nearer camera. Sorted natively as (rank << 16 | index).
	var keys := PackedInt64Array()
	keys.resize(count)
	var prefix: int = 0
	var always_prefix: int = 0
	for i in range(count):
		var ed: Dictionary = entries[i]
		var anchor: Rect2 = ed["anchor_rect_px"]
		var center: Vector2 = ed["default_center_px"]
		var size: Vector2 = ed["label_size_px"]
		var p: float = float(int(ed["priority"]))
		rows.keys[i] = ed["key"]
		# A count-only entry is put beyond the viewport, so no slot can ever take it and it lands in its group.
		rows.cx[i] = center.x if p < float(PRIORITY_COUNT_ONLY) else viewport_rect.end.x + size.x + 1.0e6
		rows.cy[i] = center.y
		rows.w[i] = size.x
		rows.h[i] = size.y
		rows.ay[i] = anchor.position.y
		rows.prio[i] = p
		rows.prev[i] = int(ed.get("prev_slot", SLOT_NONE))
		var area: float = anchor.size.x * anchor.size.y
		var depth: float = float(ed.get("depth", 0.0))
		keys[i] = (int((p * 1000.0 + (1.0 - area / (area + 4000.0)) * 500.0 + depth / (depth + 100.0)) * 1024.0) << 16) | i
	keys.sort()
	var order := PackedInt32Array()
	order.resize(count)
	for k in range(count):
		var idx: int = int(keys[k] & 0xFFFF)
		order[k] = idx
		if rows.prio[idx] < float(PRIORITY_OTHER):
			prefix = k + 1
		if rows.prio[idx] == 0.0:
			always_prefix = k + 1

	var grid := _Grid.new()
	grid.setup(viewport_rect.position, viewport_rect.size)
	for ob in obstacles:
		var r: Rect2 = ob
		if r.size.x > 0.0 and r.size.y > 0.0:
			grid.insert(r.position.x, r.position.y, r.end.x, r.end.y, -1)

	var vx0: float = viewport_rect.position.x
	var vy0: float = viewport_rect.position.y
	var vx1: float = viewport_rect.end.x
	var vy1: float = viewport_rect.end.y
	var out1 := _Out.new()
	out1.fit(count)
	_place_range(rows, grid, out1, order, 0, count, vx0, vy0, vx1, vy1, _MODE_FIRST_PASS, 0)

	# Pass-1 hidden names (only when grouping).
	var hidden1 := PackedInt32Array()
	if grouping:
		for i in range(count):
			if out1.vis[i] == 0:
				hidden1.append(i)
	var hidden_total: int = hidden1.size()
	var out: _Out = out1
	var groups: Dictionary = {}
	var g_kind: Array = []
	var g_container: Array = []
	var g_row := PackedInt32Array()
	var final_count := PackedInt32Array()
	var final_hidden := PackedInt32Array()
	if hidden_total > 0:
		var per_kind: Array = [{}, {}, {}]
		rows.gid.resize(count)
		rows.gid.fill(-1)
		for i in hidden1:
			rows.gid[i] = _gid_of(entries, i, per_kind, g_kind, g_container)
		# Bbox of the pass-1 hidden members' anchors, per group. Groups can still appear in later passes.
		var g_has := PackedByteArray()
		var g_x0 := PackedFloat32Array()
		var g_y0 := PackedFloat32Array()
		var g_x1 := PackedFloat32Array()
		var g_y1 := PackedFloat32Array()
		# State to undo pass 2's changes to the shared grid when a later pass has to start over.
		var saved_head: PackedInt32Array = grid.head.duplicate()
		var saved_order: PackedInt32Array = grid.rect_order.duplicate()
		var saved_nodes: int = grid.node_rect.size()
		# Rows to take into the group bboxes: pass 0 every pass-1 hidden name, later passes the names pass 2 displaced.
		var pending: PackedInt32Array = hidden1
		out = out1
		# Every pass that goes on makes at least one new group, so count + 2 passes always reach a stable state.
		for pass_index in range(count + 2):
			var group_count: int = g_kind.size()
			g_has.resize(group_count)
			g_x0.resize(group_count)
			g_y0.resize(group_count)
			g_x1.resize(group_count)
			g_y1.resize(group_count)
			var old_rows: int = g_row.size()
			g_row.resize(group_count)
			for g in range(old_rows, group_count):
				g_row[g] = -1
			var changed: bool = false
			for i in pending:
				var g: int = rows.gid[i]
				if g_row[g] >= 0:
					continue
				var anchor: Rect2 = (entries[i] as Dictionary)["anchor_rect_px"]
				if g_has[g] == 0:
					g_has[g] = 1
					g_x0[g] = anchor.position.x
					g_y0[g] = anchor.position.y
					g_x1[g] = anchor.end.x
					g_y1[g] = anchor.end.y
				else:
					g_x0[g] = minf(g_x0[g], anchor.position.x)
					g_y0[g] = minf(g_y0[g], anchor.position.y)
					g_x1[g] = maxf(g_x1[g], anchor.end.x)
					g_y1[g] = maxf(g_y1[g], anchor.end.y)
				changed = true
			if not changed:
				break
			for g in range(group_count):
				if g_has[g] == 0 or g_row[g] >= 0:
					continue
				# Sized for the largest count it could show (every name), so a count change never moves it.
				var gsize: Vector2 = group_size_px.call(group_text(g_kind[g], count))
				var bbox := Rect2(g_x0[g], g_y0[g], g_x1[g] - g_x0[g], g_y1[g] - g_y0[g])
				var gcenter := Vector2(bbox.get_center().x, bbox.end.y + GAP_PX + gsize.y * 0.5)
				var gkey: String = group_key(g_kind[g], g_container[g])
				g_row[g] = rows.n
				rows.add_group(gkey, bbox, gcenter, gsize, int(prev_group_slots.get(gkey, SLOT_NONE)))
				rows.gid.append(g)
			# Pass 2 on the same grid: groups go in first, then the OTHER names. A name whose slots touch nothing that
			# differs from pass 1 keeps its pass-1 decision, so only the affected names are placed again.
			if pass_index > 0:
				grid.head = saved_head.duplicate()
				grid.rect_order = saved_order.duplicate()
				grid.node_rect.resize(saved_nodes)
				grid.node_next.resize(saved_nodes)
				grid.rects.resize(saved_order.size() * 4)
			out1.fit(rows.n)
			out = out1.dup()
			var gorder := PackedInt64Array()
			for g in range(group_count):
				var gr2: int = g_row[g]
				if gr2 >= 0:
					gorder.append(_rank_key(PRIORITY_GROUP, rows.group_area[gr2], 0.0, gr2))
			gorder.sort()
			var gids := PackedInt32Array()
			for gk in gorder:
				gids.append(int(gk & 0xFFFF))
			# delta: every rect that differs from pass 1 (groups, moved names' old and new rects). removed: only the old
			# rects, which are the only thing that can free a spot for a name that pass 1 hid.
			var delta := PackedFloat32Array()
			var removed := PackedFloat32Array()
			var fixed := PackedFloat32Array()
			for ob in obstacles:
				var obr: Rect2 = ob
				if obr.size.x > 0.0 and obr.size.y > 0.0:
					fixed.append(obr.position.x)
					fixed.append(obr.position.y)
					fixed.append(obr.end.x)
					fixed.append(obr.end.y)
			var evicted := PackedInt32Array()
			for gp in range(gids.size()):
				var gi: int = gids[gp]
				_place_group(rows, grid, out, gi, vx0, vy0, vx1, vy1, prefix, always_prefix, order, fixed, evicted, delta, removed)
				delta.append(out.rx[gi])
				delta.append(out.ry[gi])
				delta.append(out.rx[gi] + rows.w[gi])
				delta.append(out.ry[gi] + rows.h[gi])
			var dn: int = delta.size()
			var rn: int = removed.size()
			# Union of every changed rect, padded: a visible name away from it keeps its pass-1 decision.
			var ux0: float = INF
			var uy0: float = INF
			var ux1: float = -INF
			var uy1: float = -INF
			for d in range(0, dn, 4):
				ux0 = minf(ux0, delta[d] - 4.0)
				uy0 = minf(uy0, delta[d + 1] - 4.0)
				ux1 = maxf(ux1, delta[d + 2] + 4.0)
				uy1 = maxf(uy1, delta[d + 3] + 4.0)
			pending = PackedInt32Array()
			for ev in evicted:
				pending.append(ev)
				if rows.gid[ev] < 0:
					rows.gid[ev] = _gid_of(entries, ev, per_kind, g_kind, g_container)
			var r_w: PackedFloat32Array = rows.w
			var r_h: PackedFloat32Array = rows.h
			var r_cx: PackedFloat32Array = rows.cx
			var r_cy: PackedFloat32Array = rows.cy
			var r_ay: PackedFloat32Array = rows.ay
			var o1_vis: PackedByteArray = out1.vis
			for k in range(prefix, count):
				var i: int = order[k]
				var hidden_before: bool = o1_vis[i] == 0
				if hidden_before and rn == 0:
					continue
				var w: float = r_w[i]
				var h: float = r_h[i]
				var bx: float = r_cx[i] - w * 0.5
				var by: float = r_cy[i] - h * 0.5
				var ay: float = r_ay[i] - GAP_PX - h
				var affected: bool = false
				var d: int = 0
				if not hidden_before:
					if bx > ux1 or bx + w < ux0:
						continue
					# Both slots lie above/below the union: skip (below slot is lower, above slot is higher).
					if (ay + h < uy0 and by + h < uy0) or (ay > uy1 and by > uy1):
						continue
				var dl: PackedFloat32Array = removed if hidden_before else delta
				var dlen: int = rn if hidden_before else dn
				while d < dlen:
					var dx0: float = dl[d]
					var dy0: float = dl[d + 1]
					var dx1: float = dl[d + 2]
					var dy1: float = dl[d + 3]
					d += 4
					if bx - 4.0 < dx1 and bx + w + 4.0 > dx0 and ((by - 4.0 < dy1 and by + h + 4.0 > dy0) or (ay - 4.0 < dy1 and ay + h + 4.0 > dy0)):
						affected = true
						break
				if not affected:
					continue
				_place_range(rows, grid, out, order, k, k + 1, vx0, vy0, vx1, vy1, _MODE_REDO, 0)
				if out.vis[i] != out1.vis[i] or out.slot[i] != out1.slot[i]:
					if out1.vis[i] != 0:
						# The old rect no longer exists in pass 2.
						grid.rect_order[out1.ridx[i]] = _ALL_ORDERS
						removed.append(out1.rx[i])
						removed.append(out1.ry[i])
						removed.append(out1.rx[i] + w)
						removed.append(out1.ry[i] + h)
						rn = removed.size()
						delta.append(out1.rx[i])
						delta.append(out1.ry[i])
						delta.append(out1.rx[i] + w)
						delta.append(out1.ry[i] + h)
						ux0 = minf(ux0, out1.rx[i] - 4.0)
						uy0 = minf(uy0, out1.ry[i] - 4.0)
						ux1 = maxf(ux1, out1.rx[i] + w + 4.0)
						uy1 = maxf(uy1, out1.ry[i] + h + 4.0)
					if out.vis[i] != 0:
						delta.append(out.rx[i])
						delta.append(out.ry[i])
						delta.append(out.rx[i] + w)
						delta.append(out.ry[i] + h)
						ux0 = minf(ux0, out.rx[i] - 4.0)
						uy0 = minf(uy0, out.ry[i] - 4.0)
						ux1 = maxf(ux1, out.rx[i] + w + 4.0)
						uy1 = maxf(uy1, out.ry[i] + h + 4.0)
					dn = delta.size()
					if out.vis[i] == 0 and out1.vis[i] != 0:
						# Displaced by a group: it joins its group's count.
						pending.append(i)
						if rows.gid[i] < 0:
							rows.gid[i] = _gid_of(entries, i, per_kind, g_kind, g_container)
		final_count.resize(g_kind.size())
		g_row.resize(g_kind.size())
		# Hidden at the end: the pass-1 hidden names that stayed hidden and the names the last pass displaced.
		for i in hidden1:
			if out.vis[i] == 0:
				final_hidden.append(i)
		final_hidden.append_array(pending)

	var names: Dictionary = {}
	for i in range(count):
		if out.vis[i] == 0:
			names[rows.keys[i]] = _HIDDEN
			continue
		var rect := Rect2(out.rx[i], out.ry[i], rows.w[i], rows.h[i])
		names[rows.keys[i]] = {
			"visible": true,
			"slot": out.slot[i],
			"offset_px": rect.get_center() - Vector2(rows.cx[i], rows.cy[i]),
			"rect_px": rect,
		}
	if hidden_total == 0:
		return {"names": names, "groups": groups}

	# Final tally: every hidden name is counted in its group.
	var group_n: int = g_kind.size()
	var members: Array = []
	members.resize(group_n)
	for g in range(group_n):
		members[g] = []
	for i in final_hidden:
		final_count[rows.gid[i]] += 1
		(members[rows.gid[i]] as Array).append(rows.keys[i])
	for g in range(group_n):
		var gr3: int = g_row[g]
		if gr3 < 0:
			continue
		var n_hidden: int = final_count[g]
		var shown: bool = out.vis[gr3] != 0 and n_hidden > 0
		var res: Dictionary = {
			"visible": shown,
			"slot": out.slot[gr3] if shown else SLOT_NONE,
			"kind": g_kind[g],
			"container": g_container[g],
			"count": n_hidden,
			"text": group_text(g_kind[g], n_hidden),
			"members": members[g],
			"offset_px": Vector2.ZERO,
			"rect_px": Rect2(),
		}
		if shown:
			var grect := Rect2(out.rx[gr3], out.ry[gr3], rows.w[gr3], rows.h[gr3])
			res["rect_px"] = grect
			res["offset_px"] = grect.get_center() - Vector2(rows.cx[gr3], rows.cy[gr3])
		groups[rows.keys[gr3]] = res
	return {"names": names, "groups": groups}


## Add-only placement, for names that enter the view while the camera is moving. Nothing already on screen moves:
## [param occupied] holds the rects of the names, group labels and region titles that are shown now (the caller projects
## them fresh each frame), and every entrant is tried against them and against the entrants placed before it.
## Stateless: the grid lives only for this call, so no grid state carries between frames.
## [param entrants] are layout entries (see the file header). Each is placed in its default slot (just below its area) or
## just above it, in the same rank order and with the same rules as [method layout] ([constant _MODE_FIRST_PASS]).
## At most [param max_placements] entrants are placed per call. Once that many are placed, the entrants not yet tried are
## returned in "carried" (their keys, in rank order) for the caller to offer again next frame.
## Returns { "names": { key: { visible, slot, offset_px, rect_px } } for every entrant tried,
##           "carried": Array of keys not tried, "placed": int }.
static func place_additions(entrants: Array, occupied: Array, viewport_rect: Rect2, max_placements: int) -> Dictionary:
	var count: int = entrants.size()
	var names: Dictionary = {}
	var carried: Array = []
	if count == 0:
		return {"names": names, "carried": carried, "placed": 0}
	var rows := _Rows.new()
	rows.size_to(count)
	var keys := PackedInt64Array()
	keys.resize(count)
	for i in range(count):
		var ed: Dictionary = entrants[i]
		var anchor: Rect2 = ed["anchor_rect_px"]
		var center: Vector2 = ed["default_center_px"]
		var size: Vector2 = ed["label_size_px"]
		var p: float = float(int(ed["priority"]))
		rows.keys[i] = ed["key"]
		rows.cx[i] = center.x
		rows.cy[i] = center.y
		rows.w[i] = size.x
		rows.h[i] = size.y
		rows.ay[i] = anchor.position.y
		rows.prio[i] = p
		rows.prev[i] = int(ed.get("prev_slot", SLOT_NONE))
		var area: float = anchor.size.x * anchor.size.y
		var depth: float = float(ed.get("depth", 0.0))
		keys[i] = (int((p * 1000.0 + (1.0 - area / (area + 4000.0)) * 500.0 + depth / (depth + 100.0)) * 1024.0) << 16) | i
	keys.sort()
	var order := PackedInt32Array()
	order.resize(count)
	for k in range(count):
		order[k] = int(keys[k] & 0xFFFF)
	var grid := _Grid.new()
	grid.setup(viewport_rect.position, viewport_rect.size)
	for ob in occupied:
		var r: Rect2 = ob
		if r.size.x > 0.0 and r.size.y > 0.0:
			grid.insert(r.position.x, r.position.y, r.end.x, r.end.y, -1)
	var out := _Out.new()
	out.fit(count)
	var vx0: float = viewport_rect.position.x
	var vy0: float = viewport_rect.position.y
	var vx1: float = viewport_rect.end.x
	var vy1: float = viewport_rect.end.y
	var placed: int = 0
	for pos in range(count):
		var i: int = order[pos]
		if placed >= max_placements:
			carried.append(rows.keys[i])
			continue
		_place_range(rows, grid, out, order, pos, pos + 1, vx0, vy0, vx1, vy1, _MODE_FIRST_PASS, 0)
		if out.vis[i] == 0:
			names[rows.keys[i]] = _HIDDEN
			continue
		placed += 1
		var rect := Rect2(out.rx[i], out.ry[i], rows.w[i], rows.h[i])
		names[rows.keys[i]] = {
			"visible": true,
			"slot": out.slot[i],
			"offset_px": rect.get_center() - Vector2(rows.cx[i], rows.cy[i]),
			"rect_px": rect,
		}
	return {"names": names, "carried": carried, "placed": placed}
