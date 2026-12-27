extends SceneTree
## Tests view-size-scaled camera navigation (orbit/turn angle per view height, grab-and-drag pan).
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_camera_view_scaled_nav.gd

const PancakeCameraScript = preload("res://addons/UI_BrainMonitor/Cameras/UI_BrainMonitor_PancakeCamera.gd")
const PIVOT := Vector3(10, 5, -20)


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var failures: int = 0
	for h in [500, 2000]:
		failures += _test_orbit_yaw(h)
		failures += _test_tank_turn(h)
		failures += _test_grab_pan(h)
	if failures == 0:
		print("View-scaled nav tests: PASS")
		quit(0)
	else:
		push_error("View-scaled nav tests: FAIL (%d)" % failures)
		quit(1)


func _make(height: int) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(height * 2, height)
	root.add_child(vp)
	var cam: UI_BrainMonitor_PancakeCamera = PancakeCameraScript.new()
	vp.add_child(cam)
	cam.current = true
	cam.fov = 75.0
	return [vp, cam]


func _press(button: MouseButton, pos: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = pos
	return ev


func _motion(rel: Vector2, mask: int, pos: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.position = pos
	ev.button_mask = mask
	return ev


func _test_orbit_yaw(h: int) -> int:
	var made := _make(h)
	var cam: UI_BrainMonitor_PancakeCamera = made[1]
	cam.global_transform = Transform3D(Basis.IDENTITY, PIVOT + Vector3(0, 0, 30)).looking_at(PIVOT, Vector3.UP)
	cam.orbit_pivot_provider = func() -> Dictionary: return {&"found": true, &"pivot": PIVOT}
	var start: Vector3 = cam.global_position - PIVOT
	cam._begin_orbit(MOUSE_BUTTON_MIDDLE)
	# Four quarter steps so no single step wraps the angle.
	for i in 4:
		cam.orbit_by_mouse_delta(Vector2(h / 4.0, 0))
	var end: Vector3 = cam.global_position - PIVOT
	var turned: float = absf(Vector2(start.x, start.z).angle_to(Vector2(end.x, end.z)))
	# Full circle returns to start; measure with a half-height step instead for an unwrapped angle.
	cam.global_transform = Transform3D(Basis.IDENTITY, PIVOT + Vector3(0, 0, 30)).looking_at(PIVOT, Vector3.UP)
	cam.orbit_by_mouse_delta(Vector2(h / 4.0, 0))
	var quarter: float = absf(Vector2(start.x, start.z).angle_to(Vector2(cam.global_position.x - PIVOT.x, cam.global_position.z - PIVOT.z)))
	var full: float = quarter * 4.0
	print("A h=%d: yaw per full view height = %f (TAU=%f), 4-step return diff=%f" % [h, full, TAU, turned])
	made[0].queue_free()
	if absf(full - TAU) > 1e-3:
		push_error("A failed at h=%d" % h)
		return 1
	return 0


func _test_tank_turn(h: int) -> int:
	var made := _make(h)
	var cam: UI_BrainMonitor_PancakeCamera = made[1]
	cam.rotation = Vector3.ZERO
	var before: Transform3D = cam.global_transform
	cam._unhandled_input(_motion(Vector2(h, 0), MOUSE_BUTTON_MASK_RIGHT))
	if not cam.global_transform.is_equal_approx(before):
		push_error("B: a drag that began outside the view turned the camera at h=%d" % h)
	cam._unhandled_input(_press(MOUSE_BUTTON_RIGHT))
	cam._unhandled_input(_motion(Vector2(h, 0), MOUSE_BUTTON_MASK_RIGHT))
	var turned: float = absf(cam.rotation.y)
	print("B h=%d: tank turn per view height = %f (TAU/3=%f)" % [h, turned, TAU / 3.0])
	made[0].queue_free()
	if absf(turned - TAU / 3.0) > 1e-3:
		push_error("B failed at h=%d" % h)
		return 1
	return 0


func _test_grab_pan(h: int) -> int:
	var made := _make(h)
	var cam: UI_BrainMonitor_PancakeCamera = made[1]
	cam.global_transform = Transform3D.IDENTITY
	var point := Vector3(0, 0, -50)
	cam.pan_point_provider = func(_p: Vector2) -> Dictionary: return {&"found": true, &"position": point}
	var before: Vector2 = cam.unproject_position(point)
	cam._unhandled_input(_press(MOUSE_BUTTON_LEFT, Vector2(300, 300)))
	cam._unhandled_input(_motion(Vector2(100, 0), MOUSE_BUTTON_MASK_LEFT, Vector2(300, 300)))
	var moved: Vector2 = cam.unproject_position(point) - before
	print("C h=%d: point moved on screen by %s px (want +100,0)" % [h, str(moved)])
	made[0].queue_free()
	if absf(moved.x - 100.0) > 1.0 or absf(moved.y) > 1.0:
		push_error("C failed at h=%d" % h)
		return 1
	return 0
