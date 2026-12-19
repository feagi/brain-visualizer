extends SceneTree
## Tests the scene-free entry math the live 3D scene uses (screen-first anchor, near-plane clip, off-screen rule, slot depth).
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_area_name_entry_math.gd

const Math = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")
const Layout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const VP := Rect2(0, 0, 1280, 720)

var _cam: Camera3D
var _label: Label3D
var _unit_px: float


func _initialize() -> void:
	_run()


func _run() -> void:
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.near = 0.05
	root.add_child(_cam)
	_cam.current = true
	_label = SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaName")
	_label.text = "Vision"
	root.add_child(_label)
	await process_frame
	_unit_px = Math.fixed_size_unit_px(_cam, VP.size)
	var vfov := SceneLabel3D.vertical_fov_degrees(_cam.fov, true, VP.size.x / VP.size.y)
	_label.pixel_size = SceneLabel3D.visual_scale_for_screen_px(20.0, vfov, VP.size.y) / float(SceneLabel3D.FONT_SIZE)
	var failures := 0
	failures += _test_off_screen_rule()
	failures += _test_near_plane_box_is_finite_and_placed()
	failures += _test_depth_is_view_axis_not_distance()
	failures += _test_slot_below_visible_box()
	failures += _test_name_world_position_projects_to_slot()
	failures += _test_whole_box_behind_is_unplaced()
	failures += await _test_camera_order()
	print("test_area_name_entry_math: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _check(ok: bool, msg: String) -> int:
	if not ok:
		push_error("FAIL: " + msg)
		return 1
	return 0


func _look(from: Vector3, at: Vector3) -> void:
	_cam.global_position = from
	_cam.look_at(at, Vector3.UP)


func _test_off_screen_rule() -> int:
	var f := 0
	f += _check(not Math.is_on_screen(Rect2(-900, 100, 800, 100), VP), "box fully left of the viewport is off-screen")
	f += _check(not Math.is_on_screen(Rect2(), VP), "empty rect is off-screen")
	f += _check(Math.is_on_screen(Rect2(-900, 100, 1000, 100), VP), "box partly in view is on-screen")
	return f


## Camera inside a long box, and just above one: near corners are behind the camera. The rect must stay finite, the name placed.
func _test_near_plane_box_is_finite_and_placed() -> int:
	var f := 0
	_look(Vector3(0, 0, 0), Vector3(0, 0, -10))
	var cases := {
		"camera inside long box": AABB(Vector3(-3, -0.5, -60), Vector3(6, 1.0, 120)),
		"camera just above long box": AABB(Vector3(-3, -1.0, -60), Vector3(6, 0.9, 120)),
	}
	for label in cases:
		var raw := Math.project_world_aabb_rect(_cam, cases[label])
		var m := Math.measure(_cam, VP.size, _unit_px, _label, cases[label])
		f += _check(raw.size.x > 0.0 and is_finite(raw.size.x) and is_finite(raw.size.y) and is_finite(raw.position.x) and is_finite(raw.position.y), "%s: clipped rect is finite %s" % [label, raw])
		f += _check(not m["unplaced"] and m["on_screen"], "%s: name is placed and on screen" % label)
		if m["unplaced"]:
			continue
		var anchor: Rect2 = m["anchor_rect_px"]
		f += _check(VP.grow(0.5).encloses(anchor), "%s: anchor rect inside the viewport %s" % [label, anchor])
		f += _check(float(m["depth"]) >= _cam.near, "%s: depth %f at or beyond near" % [label, m["depth"]])
		var entry := {"key": 1, "anchor_rect_px": anchor, "default_center_px": m["default_center_px"], "label_size_px": m["label_size_px"],
			"priority": Layout.PRIORITY_OTHER, "depth": m["depth"], "prev_slot": -1, "kind": Layout.KIND_INPUT, "container": "p"}
		var laid := Layout.layout([entry], [], VP)
		f += _check(laid[1]["visible"], "%s: layout names it" % label)
	return f


## Depth is the camera-space z, not the Euclidean distance to the nearest corner.
func _test_depth_is_view_axis_not_distance() -> int:
	_look(Vector3.ZERO, Vector3(0, 0, -10))
	var box := AABB(Vector3(3, -1, -10), Vector3(2, 2, 6))
	var clipped := Math.clip_box_near_plane(_cam, box)
	var d: float = clipped["min_depth"]
	var euclid := Vector3(3, 1, -4).length()
	var f := 0
	f += _check(absf(d - 4.0) < 0.001, "min depth is the view-axis z 4.0, got %f" % d)
	f += _check(euclid - d > 0.5, "Euclidean distance (%f) differs from the z depth" % euclid)
	return f


## Default slot: centered on the visible part, just below its bottom edge; above slot: just above its top edge.
func _test_slot_below_visible_box() -> int:
	_look(Vector3(0, 0, 0), Vector3(0, 0, -10))
	var box := AABB(Vector3(-40, -1, -12), Vector3(60, 2, 4))
	var m := Math.measure(_cam, VP.size, _unit_px, _label, box)
	var f := 0
	if m["unplaced"]:
		return _check(false, "wide box placed")
	var vis: Rect2 = m["anchor_rect_px"]
	var size: Vector2 = m["label_size_px"]
	var c: Vector2 = m["default_center_px"]
	f += _check(absf(c.x - vis.get_center().x) < 0.01, "slot centered on the visible part (x %f vs %f)" % [c.x, vis.get_center().x])
	f += _check(absf((c.y - size.y * 0.5) - vis.end.y - Layout.GAP_PX) < 0.01, "slot top sits GAP below the visible bottom")
	var entry := {"key": 1, "anchor_rect_px": vis, "default_center_px": c, "label_size_px": size,
		"priority": Layout.PRIORITY_OTHER, "depth": m["depth"], "prev_slot": -1, "kind": Layout.KIND_INPUT, "container": "p"}
	var above := Layout.slot_center(entry, Layout.SLOT_ABOVE)
	f += _check(absf((above.y + size.y * 0.5) - (vis.position.y - Layout.GAP_PX)) < 0.01, "above slot bottom sits GAP above the visible top")
	return f


func _test_name_world_position_projects_to_slot() -> int:
	_look(Vector3(2, 3, 9), Vector3(0, 0, 0))
	var px := Vector2(400, 500)
	var world := Math.name_world_position(_cam, px, 7.0)
	var back := _cam.unproject_position(world)
	var z: float = -(_cam.global_transform.affine_inverse() * world).z
	return _check(back.distance_to(px) < 0.01 and absf(z - 7.0) < 0.001, "world point projects back to the slot (%s) at z %f" % [back, z])


func _test_whole_box_behind_is_unplaced() -> int:
	_look(Vector3.ZERO, Vector3(0, 0, -10))
	var m := Math.measure(_cam, VP.size, _unit_px, _label, AABB(Vector3(-1, -1, 3), Vector3(2, 2, 2)))
	return _check(m["unplaced"], "a box wholly behind the camera is unplaced")


class Stepper extends Node:
	var step: Callable
	func _process(_delta: float) -> void:
		step.call()


## The camera moves in its own _process; the layout node must run after it (LAYOUT_PROCESS_PRIORITY), so the name's world point
## matches the camera drawn that frame. An observer after both reads the pixel difference between the name and its slot center.
## Negative control: a camera mover that runs after the layout node must show a difference (so the check can fail).
func _camera_order_diff_px(mover_priority: int) -> float:
	var slot := Vector2(640, 500)
	var state := {"frame": 0, "max_diff": 0.0}
	var mover := Stepper.new()
	mover.process_priority = mover_priority
	mover.step = func():
		state["frame"] += 1
		_cam.global_position = Vector3(0.4 * state["frame"], 2.0, 9.0 - 0.3 * state["frame"])
		_cam.look_at(Vector3(0, 0, 0), Vector3.UP)
	var layout := Stepper.new()
	layout.process_priority = Math.LAYOUT_PROCESS_PRIORITY
	layout.step = func():
		_label.global_position = Math.name_world_position(_cam, slot, 6.0)
	var observer := Stepper.new()
	observer.process_priority = 5000
	observer.step = func():
		if state["frame"] >= 2:
			state["max_diff"] = maxf(state["max_diff"], _cam.unproject_position(_label.global_position).distance_to(slot))
	for n in [mover, layout, observer]:
		root.add_child(n)
	for i in range(6):
		await process_frame
	for n in [mover, layout, observer]:
		n.queue_free()
	await process_frame
	return state["max_diff"]


func _test_camera_order() -> int:
	var ok_diff: float = await _camera_order_diff_px(0)
	var late_diff: float = await _camera_order_diff_px(Math.LAYOUT_PROCESS_PRIORITY + 100)
	print("camera-order: camera before layout %.4f px; camera after layout (negative control) %.1f px" % [ok_diff, late_diff])
	var f := 0
	f += _check(ok_diff < 0.01, "camera moved before the layout node: name sits on its slot (%f px)" % ok_diff)
	f += _check(late_diff > 5.0, "negative control: a camera moved after the layout shows a difference (%f px)" % late_diff)
	return f
