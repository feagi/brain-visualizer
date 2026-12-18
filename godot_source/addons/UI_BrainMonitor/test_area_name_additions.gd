extends SceneTree
## Add-only placement of names that enter the view while the camera moves, and the bulk in-view test with edge hysteresis.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_area_name_additions.gd

const Layout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const EntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")

var _checks: int = 0
var _failures: int = 0
const VP := Rect2(0, 0, 1000, 600)


func _initialize() -> void:
	_test_fits()
	_test_blocked()
	_test_cap_carry_over()
	_test_hysteresis_and_always()
	_test_stateless_and_no_overlap()
	_test_in_view_hysteresis()
	_test_in_view_misc()
	print("Area name additions tests: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _ok(cond: bool, message: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAIL: " + message)


func _eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		push_error("FAIL: %s (got %s, expected %s)" % [message, str(actual), str(expected)])


## An entrant whose area box is [param box] on screen and whose name is [param size], default slot just below the box.
func _entry(key: int, box: Rect2, size: Vector2 = Vector2(80, 20), priority: int = Layout.PRIORITY_OTHER, prev_slot: int = Layout.SLOT_NONE) -> Dictionary:
	return {
		"key": key,
		"anchor_rect_px": box,
		"default_center_px": Vector2(box.get_center().x, box.end.y + Layout.GAP_PX + size.y * 0.5),
		"label_size_px": size,
		"priority": priority,
		"depth": 50.0,
		"prev_slot": prev_slot,
	}


func _name_rect(entry: Dictionary, result: Dictionary) -> Rect2:
	return Rect2((entry["default_center_px"] as Vector2) + (result["offset_px"] as Vector2) - (entry["label_size_px"] as Vector2) * 0.5, entry["label_size_px"])


func _test_fits() -> void:
	var a := _entry(1, Rect2(100, 100, 40, 40))
	var b := _entry(2, Rect2(400, 300, 60, 60))
	var out: Dictionary = Layout.place_additions([a, b], [], VP, 10)
	_eq(out["placed"], 2, "both entrants fit and are placed")
	_eq((out["carried"] as Array).size(), 0, "nothing carried when under the cap")
	for k in [1, 2]:
		var r: Dictionary = out["names"][k]
		_ok(r["visible"], "entrant %d is visible" % k)
		_eq(r["slot"], Layout.SLOT_BELOW, "entrant %d takes its default slot" % k)
		_eq(r["offset_px"], Vector2.ZERO, "entrant %d has no offset in the default slot" % k)
		_ok(VP.encloses(r["rect_px"]), "entrant %d rect is inside the viewport" % k)
	_eq(Layout.place_additions([], [], VP, 10)["placed"], 0, "no entrants, nothing placed")


func _test_blocked() -> void:
	var a := _entry(1, Rect2(100, 100, 40, 40))
	var below_and_above := Rect2(60, 60, 160, 160)
	var out: Dictionary = Layout.place_additions([a], [below_and_above], VP, 10)
	_ok(not out["names"][1]["visible"], "an entrant with both slots occupied is not placed")
	_eq(out["placed"], 0, "blocked entrant is not counted as placed")
	# Only the default slot is occupied: it moves above, and keeps clear of the occupied rect.
	var below_only := Rect2(90, 142, 70, 40)
	var out2: Dictionary = Layout.place_additions([a], [below_only], VP, 10)
	_ok(out2["names"][1]["visible"], "free slot above is used")
	_eq(out2["names"][1]["slot"], Layout.SLOT_ABOVE, "the above slot")
	_ok(not _name_rect(a, out2["names"][1]).intersects(below_only), "placed rect avoids the occupied rect")
	# Two entrants that want the same spot: the larger area wins, the other is blocked or moves.
	var big := _entry(10, Rect2(300, 200, 120, 120))
	var small := _entry(11, Rect2(330, 200, 40, 120), Vector2(80, 20))
	var out3: Dictionary = Layout.place_additions([small, big], [Rect2(0, 0, 1000, 190)], VP, 10)
	_ok(out3["names"][10]["visible"], "the larger area is placed first")
	if out3["names"][11]["visible"]:
		_ok(not _name_rect(small, out3["names"][11]).intersects(_name_rect(big, out3["names"][10])), "second entrant does not overlap the first")
	# A name past the viewport edge is not placed.
	var off := _entry(20, Rect2(980, 100, 100, 40), Vector2(80, 20))
	off["default_center_px"] = Vector2(1100, 150)
	_ok(not Layout.place_additions([off], [], VP, 10)["names"][20]["visible"], "a name wholly outside the viewport is not placed")


func _test_cap_carry_over() -> void:
	var entrants: Array = []
	for i in range(10):
		# Areas of growing size so the rank order is known: the biggest area ranks first.
		entrants.append(_entry(i, Rect2(20 + i * 95, 100, 20 + i * 5, 20 + i * 5)))
	var out: Dictionary = Layout.place_additions(entrants, [], VP, 4)
	_eq(out["placed"], 4, "placement is capped")
	_eq((out["carried"] as Array).size(), 6, "the rest are carried")
	_eq((out["names"] as Dictionary).size(), 4, "only tried entrants have a result")
	for k in [9, 8, 7, 6]:
		_ok((out["names"] as Dictionary).has(k) and out["names"][k]["visible"], "biggest areas are placed first: %d" % k)
	for k in out["carried"]:
		_ok(not (out["names"] as Dictionary).has(k), "carried key %d has no result" % k)
	# Offering the carried ones again places them.
	var again: Array = []
	for e in entrants:
		if (out["carried"] as Array).has(e["key"]):
			again.append(e)
	var out2: Dictionary = Layout.place_additions(again, [], VP, 4)
	_eq(out2["placed"], 4, "the next frame places the next four")
	_eq((out2["carried"] as Array).size(), 2, "and carries the last two")
	# A cap of 0 places nothing and carries everything.
	var out3: Dictionary = Layout.place_additions(entrants, [], VP, 0)
	_eq(out3["placed"], 0, "cap 0 places nothing")
	_eq((out3["carried"] as Array).size(), 10, "cap 0 carries everything")
	# Blocked entrants do not use up the cap.
	var blocked_first := _entry(50, Rect2(500, 300, 200, 200))
	var free_one := _entry(51, Rect2(50, 50, 20, 20))
	var out4: Dictionary = Layout.place_additions([blocked_first, free_one], [Rect2(400, 200, 500, 400)], VP, 1)
	_ok(not out4["names"][50]["visible"], "the blocked entrant is not placed")
	_ok(out4["names"][51]["visible"], "a blocked entrant does not use up the cap")


func _test_hysteresis_and_always() -> void:
	var box := Rect2(300, 300, 60, 60)
	var kept := _entry(1, box, Vector2(80, 20), Layout.PRIORITY_OTHER, Layout.SLOT_ABOVE)
	var out: Dictionary = Layout.place_additions([kept], [], VP, 5)
	_eq(out["names"][1]["slot"], Layout.SLOT_ABOVE, "an entrant that held the slot above keeps it when it is free")
	var above_rect := Rect2(310, 270, 40, 20)
	var moved: Dictionary = Layout.place_additions([kept], [above_rect], VP, 5)
	_eq(moved["names"][1]["slot"], Layout.SLOT_BELOW, "a held slot that is now taken falls back to the default slot")
	# Hovered, selected and context names are never hidden.
	var always := _entry(2, box, Vector2(80, 20), Layout.PRIORITY_ALWAYS)
	var all_taken: Dictionary = Layout.place_additions([always], [Rect2(200, 200, 300, 300)], VP, 5)
	_ok(all_taken["names"][2]["visible"], "an ALWAYS name shows even when nothing is free")
	_eq(all_taken["names"][2]["slot"], Layout.SLOT_BELOW, "in its default slot")


func _test_stateless_and_no_overlap() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var entrants: Array = []
	for i in range(200):
		var w: float = rng.randf_range(10, 60)
		entrants.append(_entry(i, Rect2(rng.randf_range(0, 900), rng.randf_range(0, 520), w, w), Vector2(rng.randf_range(40, 90), 20)))
	var occupied: Array = [Rect2(100, 100, 200, 60), Rect2(600, 300, 120, 80)]
	var first: Dictionary = Layout.place_additions(entrants, occupied, VP, 80)
	var second: Dictionary = Layout.place_additions(entrants, occupied, VP, 80)
	_eq(first["placed"], second["placed"], "same call, same count: no state carries between calls")
	var same := true
	for k in first["names"].keys():
		if first["names"][k]["rect_px"] != second["names"][k]["rect_px"]:
			same = false
	_ok(same, "same call, same rects")
	var rects: Array = []
	for e in entrants:
		var r: Dictionary = first["names"].get(e["key"], {})
		if r.get("visible", false):
			rects.append(r["rect_px"])
	var overlaps := 0
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j]):
				overlaps += 1
		for o in occupied:
			if (rects[i] as Rect2).intersects(o):
				overlaps += 1
	_eq(overlaps, 0, "200 random entrants: no overlaps among them or with occupied rects (%d placed)" % rects.size())
	_ok(rects.size() > 20, "a useful number were placed")
	# Obstacles from one call do not leak into the next.
	var other: Dictionary = Layout.place_additions([entrants[0]], [], VP, 5)
	_ok(other["names"][entrants[0]["key"]]["visible"], "an empty occupied list in a later call is respected")


func _camera_inverse() -> Transform3D:
	return Transform3D.IDENTITY.affine_inverse() # camera at the origin looking down -Z


func _test_in_view_hysteresis() -> void:
	var vp := Vector2(1000, 600)
	var focal: float = EntryMath.view_focal_px(false, 70.0, 1.0, true, vp)
	var depth := 20.0
	var radius := 1.0
	# World x of the sphere centre whose screen x is [param sx].
	var world_x := func(sx: float) -> float:
		return (sx - 500.0) * depth / focal
	var rp: float = radius * focal / (depth - radius)
	var centers := PackedVector3Array([Vector3(0, 0, -depth)])
	var radii := PackedFloat32Array([radius])
	var titled := PackedByteArray([1])
	var flags := PackedByteArray([0])
	var entered: Array = []
	var left: Array = []
	# Just outside the right edge (centre minus its radius is 5 px past the edge): not in view.
	centers[0].x = world_x.call(1000.0 + rp + 5.0)
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(flags[0], 0, "clear of the view: not in view")
	_eq(entered.size() + left.size(), 0, "no event while outside")
	# Touching: enters.
	centers[0].x = world_x.call(1000.0 + rp - 2.0)
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(flags[0], 1, "touching the edge: in view")
	_eq(entered, [0], "reported as entered")
	# Jitter +-10 px around the edge: it stays in once in (leaves only 48 px past).
	entered.clear()
	left.clear()
	for k in range(60):
		centers[0].x = world_x.call(1000.0 + rp + sin(float(k) * 0.7) * 10.0)
		EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(entered.size() + left.size(), 0, "no flicker while jittering 10 px around the edge")
	_eq(flags[0], 1, "still in view after the jitter")
	# 60 px clear: leaves.
	centers[0].x = world_x.call(1000.0 + rp + 60.0)
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(flags[0], 0, "clear of the margin: out of view")
	_eq(left, [0], "reported as left")
	# Having left, it takes touching the view again (no margin) to come back: 30 px clear stays out.
	entered.clear()
	left.clear()
	centers[0].x = world_x.call(1000.0 + rp + 30.0)
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(flags[0], 0, "30 px clear: stays out (re-entering needs touching)")
	# Reset rewrites flags with no hysteresis and no events.
	flags[0] = 1
	centers[0].x = world_x.call(1000.0 + rp + 30.0)
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, true, entered, left)
	_eq(flags[0], 0, "reset: exact test, no margin")
	_eq(entered.size() + left.size(), 0, "reset reports no events")


func _test_in_view_misc() -> void:
	var vp := Vector2(1000, 600)
	var focal: float = EntryMath.view_focal_px(false, 70.0, 1.0, true, vp)
	var centers := PackedVector3Array([Vector3(0, 0, -20), Vector3(0, 0, 20), Vector3(0, 500, -20), Vector3(0, 0, -20), Vector3(0, 0, -0.2)])
	var radii := PackedFloat32Array([1, 1, 1, 1, 3])
	var titled := PackedByteArray([1, 1, 1, 0, 1])
	var flags := PackedByteArray([0, 0, 0, 1, 0])
	var entered: Array = []
	var left: Array = []
	EntryMath.update_in_view(_camera_inverse(), 0.05, false, focal, vp, centers, radii, titled, flags, 48.0, false, entered, left)
	_eq(flags[0], 1, "centre of the view: in view")
	_eq(flags[1], 0, "behind the camera: out")
	_eq(flags[2], 0, "far above the view: out")
	_eq(flags[3], 0, "an area without a title is never in view")
	_eq(flags[4], 1, "the camera inside a big sphere: in view")
	_eq(entered, [0, 4], "entered events")
	_eq(left, [], "an untitled area's flag is cleared without an event (it has no name to hide)")
	# Orthographic: size is the view height; a sphere at the edge.
	var ofocal: float = EntryMath.view_focal_px(true, 70.0, 60.0, true, vp)
	_ok(is_equal_approx(ofocal, 10.0), "orthographic scale is viewport height over size")
	var ocenters := PackedVector3Array([Vector3(0, 0, -5), Vector3(300, 0, -5)])
	var oradii := PackedFloat32Array([1, 1])
	var oflags := PackedByteArray([0, 0])
	EntryMath.update_in_view(_camera_inverse(), 0.05, true, ofocal, vp, ocenters, oradii, PackedByteArray([1, 1]), oflags, 48.0, false, [], [])
	_eq(oflags[0], 1, "orthographic: centre in view")
	_eq(oflags[1], 0, "orthographic: 300 units (3000 px) to the side is out")
