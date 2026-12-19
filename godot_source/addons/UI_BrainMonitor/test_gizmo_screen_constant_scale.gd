extends SceneTree
## Gizmo axis arrow keeps a constant on-screen length (px) at any depth, scaled by UI scale.

const Gizmo = preload("res://addons/UI_BrainMonitor/Gizmos/UI_BrainMonitor_RuntimeTransformGizmo.gd")
const AXIS_LEN: float = 2.5
const FOV: float = 75.0
const VP_H: float = 1080.0


func _initialize() -> void:
	var failures: int = 0
	failures += _test_px_constant()
	failures += _test_degenerate()
	failures += await _test_pick_at_large_scale()
	if failures == 0:
		print("Gizmo screen constant scale tests: PASS")
		quit(0)
	else:
		push_error("Gizmo screen constant scale tests: FAIL (%d)" % failures)
		quit(1)


func _wupp(depth: float) -> float:
	return 2.0 * depth * tan(deg_to_rad(FOV) / 2.0) / VP_H


func _test_px_constant() -> int:
	var f: int = 0
	for depth in [10.0, 100.0, 1000.0, 10000.0]:
		for pair in [[1.0, 96.0, 0.5], [2.0, 192.0, 1.0]]:
			var wupp: float = _wupp(depth)
			var s: float = Gizmo.screen_constant_scale(AXIS_LEN, Gizmo.AXIS_SCREEN_LENGTH_PX, pair[0], wupp)
			var px: float = AXIS_LEN * s / wupp
			print("depth %s ui %s -> %.3f px" % [depth, pair[0], px])
			if absf(px - pair[1]) > pair[2]:
				push_error("depth %s ui %s: %s px, expected %s" % [depth, pair[0], px, pair[1]])
				f += 1
	return f


func _test_degenerate() -> int:
	var f: int = 0
	for args in [[AXIS_LEN, 96.0, 1.0, 0.0], [AXIS_LEN, 96.0, 1.0, -1.0], [0.0, 96.0, 1.0, 0.1], [AXIS_LEN, 96.0, 0.0, 0.1], [AXIS_LEN, 96.0, 1.0, 1e-12]]:
		var r: float = Gizmo.screen_constant_scale(args[0], args[1], args[2], args[3])
		if is_nan(r) or is_inf(r) or r <= 0.0:
			push_error("degenerate %s -> %s" % [args, r])
			f += 1
	return f


func _test_pick_at_large_scale() -> int:
	var g := Gizmo.new()
	g.setup(Gizmo.MODE.MOVE)
	g.scale = Vector3.ONE * 400.0
	root.add_child(g)
	await physics_frame
	await physics_frame
	var space := g.get_world_3d().direct_space_state
	# X axis arrow tip region: 90 percent along the axis, scaled.
	var tip_x: float = g.get_axis_length() * 0.9 * 400.0
	var q := PhysicsRayQueryParameters3D.create(Vector3(tip_x, 0, 1000.0), Vector3(tip_x, 0, -1000.0))
	q.collision_mask = Gizmo.GIZMO_AXIS_LAYER
	q.collide_with_bodies = true
	var hit := space.intersect_ray(q)
	g.queue_free()
	if hit.is_empty():
		push_error("No axis collider hit near arrow tip at scale 400")
		return 1
	var axis: int = int((hit["collider"] as Node).get_meta(Gizmo.META_AXIS))
	print("pick hit axis %d at scale 400" % axis)
	return 0 if axis == Gizmo.AXIS.X else 1
