extends Node
## Camera service test on the real BrainMonitor.tscn with hand-built circuits. No FEAGI connection.
## Run: FEAGI_DESKTOP_EVENTS_WS_URL= godot --headless --path godot_source res://addons/UI_BrainMonitor/test_camera_shot.tscn
## Extra user args (after --): large = 700-area row only, png <dir> = also save fit pictures (needs a window, not --headless).

const CameraShotLib = preload("res://addons/UI_BrainMonitor/CameraShot.gd")
const PartScript = preload("res://BrainVisualizer/UI/Windows/Developer_Options/Parts/WindowDeveloperOptionsPartCameraAnimations.gd")

## The service with the view lookup pointed at this test's views, since the real UI manager is not running.
class TestShot extends CameraShotLib:
	var test: Node
	func _active_view() -> UI_BrainMonitor_3DScene:
		return test.views["main"].bm
	func _region_by_id(region_id: StringName) -> BrainRegion:
		return test.data.get(String(region_id), null) as BrainRegion
	func _find_view(region: BrainRegion) -> UI_BrainMonitor_3DScene:
		for key in test.views:
			var v: Dictionary = test.views[key]
			if is_instance_valid(v.bm) and v.region == region:
				return v.bm
		return null
	func _open_view(region: BrainRegion) -> UI_BrainMonitor_3DScene:
		test.opened += 1
		var v: Dictionary = await test.make_bm(region, test.ui_root, Vector2(0, 0), Vector2i(1280, 720))
		test.views[String(region.region_ID)] = v
		return v.bm

## The service with only the genome lookup pointed at this test: views are found and opened by the real UIView code.
class RealShot extends CameraShotLib:
	var test: Node
	func _region_by_id(region_id: StringName) -> BrainRegion:
		return test.data.get(String(region_id), null) as BrainRegion

var data: Dictionary = {}
var views: Dictionary = {}
var areas: Array = []
var ui_root: Control
var opened: int = 0
var checks: int = 0
var failures: int = 0
var png_dir: String = ""
var large: bool = false
var shot: TestShot
var events: Array = []


func check(name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		failures += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", name, detail])


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	large = "large" in args
	if "png" in args and args.find("png") + 1 < args.size():
		png_dir = args[args.find("png") + 1]
		DirAccess.make_dir_recursive_absolute(png_dir)
	FeagiCore._delay_between_bursts = 30.0
	var bv_script := GDScript.new()
	bv_script.source_code = "extends BrainVisualizer\nfunc _ready() -> void:\n\tpass\n"
	bv_script.reload()
	var ui_script := GDScript.new()
	ui_script.source_code = "extends UIManager\nfunc _ready() -> void:\n\t_selection_system = SelectionSystem.new()\n"
	ui_script.reload()
	var bv_node := Node.new()
	bv_node.set_script(bv_script)
	bv_node.name = "BrainVisualizer"
	var ui_node := Node.new()
	ui_node.set_script(ui_script)
	ui_node.name = "UIManager"
	var version_label := Label.new() # UIManager sets its theme
	version_label.name = "VersionLabel"
	ui_node.add_child(version_label)
	bv_node.add_child(ui_node)
	get_tree().root.add_child.call_deferred(bv_node)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run()
	print("CAMERA SHOT TESTS: %d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _mk(i: int, nm: String, dims: Vector3i, region: BrainRegion, coord := Vector3i.ZERO) -> CustomCorticalArea:
	var id: StringName = StringName(Marshalls.utf8_to_base64("c_%04d" % i))
	var a := CustomCorticalArea.new(id, StringName(nm), dims, region)
	a._coordinates_3D = coord
	FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[id] = a
	areas.append(a)
	return a


func _partial(region: BrainRegion, area: AbstractCorticalArea, is_in: bool) -> void:
	region._partial_mappings.append(PartialMappingSet.new(is_in, [] as Array[SingleMappingDefinition], area, region, &""))


func build_data(extra_root: int) -> void:
	var root := BrainRegion.new(&"root", &"root", Vector2i(0, 0), Vector3i(0, 0, 0))
	var sub1 := BrainRegion.new(&"sub1", &"Sub circuit", Vector2i(0, 0), Vector3i(70, 0, 0))
	sub1.FEAGI_init_parent_relation(root)
	var sub2 := BrainRegion.new(&"sub2", &"Nested circuit", Vector2i(0, 0), Vector3i(40, 0, 0))
	sub2.FEAGI_init_parent_relation(sub1)
	var hid := BrainRegion.new(&"hid", &"Closed circuit", Vector2i(0, 0), Vector3i(90, 0, 0))
	hid.FEAGI_init_parent_relation(sub1)
	hid.is_classifier_circuit = true
	data = {"root": root, "sub1": sub1, "sub2": sub2, "hid": hid}
	var n := 0
	_mk(n, "Vision", Vector3i(8, 8, 8), root, Vector3i(-40, 0, 0)); n += 1
	_mk(n, "Motor", Vector3i(8, 6, 8), root, Vector3i(-20, 0, 0)); n += 1
	_mk(n, "Memory", Vector3i(10, 5, 10), root, Vector3i(0, 0, 0)); n += 1
	var i1 := _mk(n, "S1 in A", Vector3i(6, 6, 6), sub1); n += 1
	var o1 := _mk(n, "S1 out", Vector3i(6, 6, 6), sub1); n += 1
	_mk(n, "S1 inner", Vector3i(8, 8, 8), sub1, Vector3i(10, 0, 0)); n += 1
	var j1 := _mk(n, "S2 in", Vector3i(5, 5, 5), sub2); n += 1
	var p1 := _mk(n, "S2 out", Vector3i(5, 5, 5), sub2); n += 1
	_partial(sub1, i1, true); _partial(sub1, o1, false)
	_partial(sub2, j1, true); _partial(sub2, p1, false)
	for k in extra_root:
		_mk(n, "Area %d" % k, Vector3i(6, 6, 6), root, Vector3i((k % 28) * 14, 0, 14 + (k / 28) * 14)); n += 1


func make_bm(region: BrainRegion, parent: Node, pos: Vector2, size: Vector2i) -> Dictionary:
	var scene: PackedScene = load("res://addons/UI_BrainMonitor/BrainMonitor.tscn")
	var wrap := Control.new()
	wrap.position = pos
	wrap.size = Vector2(size)
	parent.add_child(wrap)
	var bm = scene.instantiate()
	bm.framing.enable_startup_camera_intro = false
	wrap.add_child(bm)
	await get_tree().process_frame
	await bm.setup(region)
	await _wait(20)
	await bm.framing.auto_frame_camera_to_objects()
	await _wait(10)
	return {"bm": bm, "wrap": wrap, "cam": bm.get_pancake_camera(), "region": region}


func _frames(from_x: float, to_x: float, seconds: float) -> Array:
	var rot: Array = [0.0, 0.0, 0.0, 1.0]
	return [
		{"position": [from_x, 0.0, 50.0], "rotation": rot, "time": seconds},
		{"position": [to_x, 0.0, 50.0], "rotation": rot, "time": 0.0},
	]


func _run() -> void:
	build_data(640 if large else 0)
	ui_root = Control.new()
	add_child(ui_root)
	views["root"] = await make_bm(data.root, ui_root, Vector2(0, 0), Vector2i(1280, 720))
	views["main"] = views["root"]
	shot = TestShot.new()
	shot.test = self
	add_child(shot)
	if large:
		await _check_fit(views["root"], "row of 700 areas")
		return
	views["sub1"] = await make_bm(data.sub1, ui_root, Vector2(1300, 0), Vector2i(1280, 720))
	shot.playback_started.connect(func(s, d): events.append(["started", s]))
	shot.playback_stopped.connect(func(s, r): events.append(["stopped", s, r]))
	shot.playback_finished.connect(func(s): events.append(["finished", s]))

	await _test_resolve()
	await _test_play_stop_finish()
	await _test_user_grab()
	await _test_replace()
	await _test_intro()
	await _test_window_controller()
	await _check_fit(views["root"], "main view")
	await _check_fit(views["sub1"], "child circuit")
	await _check_fit(views["root"], "one area", areas[0])
	await _test_real_tabs()
	await _test_orbit()
	await _test_close_view()


#region Resolve

func _test_resolve() -> void:
	var r: Dictionary = await shot.resolve_view(&"")
	check("resolve empty = active view", r.ok and r.view == views["root"].bm)
	r = await shot.resolve_view(&"root")
	check("resolve main circuit by id", r.ok and r.view == views["root"].bm and not r.opened)
	r = await shot.resolve_view(&"sub1")
	check("resolve child circuit", r.ok and r.view == views["sub1"].bm and not r.opened)
	var before: int = opened
	r = await shot.resolve_view(&"sub2")
	check("resolve circuit two levels down opens its view", r.ok and r.opened and opened == before + 1 and r.view == views["sub2"].bm)
	r = await shot.resolve_view(&"sub2")
	check("second resolve reuses the view", r.ok and not r.opened and opened == before + 1)
	var views_before: int = views.size()
	r = await shot.resolve_view(&"hid")
	check("hidden interior is not opened", r.ok and r.hidden_interior and not r.opened and views.size() == views_before and opened == before + 1)
	check("hidden interior is framed from the parent view", r.view == views["sub1"].bm and r.region == data.hid)
	var cam: Camera3D = views["sub1"].cam
	var pos_before: Vector3 = cam.global_position
	var framed: Dictionary = shot.frame(data.hid, {"view": r.view})
	check("hidden circuit frames from the parent", framed.ok and not cam.global_position.is_equal_approx(pos_before), str(framed))
	r = await shot.resolve_view(&"nope")
	check("unknown circuit gives a plain reason", not r.ok and String(r.reason).begins_with("There is no circuit"))

#endregion


#region Playback

func _pancake(key: String) -> UI_BrainMonitor_PancakeCamera:
	return views[key].cam as UI_BrainMonitor_PancakeCamera


func _control_restored(cam: UI_BrainMonitor_PancakeCamera) -> bool:
	return cam.allow_user_control and cam.movement_mode == UI_BrainMonitor_PancakeCamera.MODE.TANK


func _test_play_stop_finish() -> void:
	var cam: UI_BrainMonitor_PancakeCamera = _pancake("sub1")
	var view: UI_BrainMonitor_3DScene = views["sub1"].bm
	events.clear()
	var r: Dictionary = shot.play(_frames(0.0, 10.0, 1.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	check("play starts", r.ok and shot.is_playing() and is_equal_approx(r.duration, 1.0), str(r))
	check("play takes user control", not cam.allow_user_control and cam.movement_mode == UI_BrainMonitor_PancakeCamera.MODE.ANIMATION)
	shot._player.advance(0.5)
	var info: Dictionary = shot.stop(&"stop")
	check("stop ends playback and restores control", info.stopped and not shot.is_playing() and _control_restored(cam))
	check("pose stays where it stopped", cam.position.x > 3.0 and cam.position.x < 7.0, "x=%.2f" % cam.position.x)
	r = shot.play(_frames(0.0, 10.0, 1.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	shot._player.advance(1.5)
	await _wait(2)
	check("finish restores control and ends at the last checkpoint", not shot.is_playing() and _control_restored(cam) and is_equal_approx(cam.position.x, 10.0), "x=%.2f" % cam.position.x)
	var names: Array = events.map(func(e): return e[0])
	check("signals: started, stopped, started, finished", names == ["started", "stopped", "started", "finished"], str(events))


func _test_user_grab() -> void:
	var cam: UI_BrainMonitor_PancakeCamera = _pancake("sub1")
	var view: UI_BrainMonitor_3DScene = views["sub1"].bm
	events.clear()
	shot.play(_frames(0.0, 10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	shot._player.advance(0.5)
	var held: Vector3 = cam.position
	var at_stop: Array = []
	var grab_probe: Callable = func(_s, _r): at_stop.append(cam.position)
	shot.playback_stopped.connect(grab_probe)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(5, 0)
	cam._unhandled_input(drag)
	check("a drag stops assistant playback", not shot.is_playing() and events.back() == ["stopped", &"assistant", &"user_input"], str(events))
	shot.playback_stopped.disconnect(grab_probe)
	check("grab: pose stays where it was and control is back", at_stop.size() == 1 and (at_stop[0] as Vector3).is_equal_approx(held) and _control_restored(cam))
	var hover := InputEventMouseMotion.new()
	check("a hover is not a grab", not UI_BrainMonitor_PancakeCamera.is_camera_move_input(hover))
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	check("the wheel is a grab", UI_BrainMonitor_PancakeCamera.is_camera_move_input(wheel))
	var key := InputEventKey.new()
	key.keycode = KEY_HOME
	key.pressed = true
	check("a camera key is a grab", UI_BrainMonitor_PancakeCamera.is_camera_move_input(key))
	events.clear()
	shot.play(_frames(0.0, 10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"window", {"view": view})
	cam._unhandled_input(drag)
	check("a grab does not stop window playback", shot.is_playing() and not cam.allow_user_control)
	shot.stop(&"stop")
	check("window playback stop restores control", _control_restored(cam))


func _test_replace() -> void:
	var cam: UI_BrainMonitor_PancakeCamera = _pancake("sub1")
	var view: UI_BrainMonitor_3DScene = views["sub1"].bm
	events.clear()
	shot.play(_frames(0.0, 10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	shot.play(_frames(0.0, -10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	var players: int = cam.get_parent().find_children("*", "AnimationPlayer", false, false).size()
	check("a second play replaces the first", events.map(func(e): return e[0]) == ["started", "stopped", "started"] and events[1][2] == &"replaced", str(events))
	check("no leftover player", players == 1, "players=%d" % players)
	shot._player.advance(1.0)
	check("the new path runs", cam.position.x < 0.0, "x=%.2f" % cam.position.x)
	shot.stop(&"stop")
	check("control restored after replace", _control_restored(cam))


func _test_intro() -> void:
	var view: UI_BrainMonitor_3DScene = views["sub1"].bm
	view.framing.startup_intro_animating = true
	var r: Dictionary = shot.play(_frames(0.0, 10.0, 1.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	var f: Dictionary = shot.frame(&"top", {"view": view})
	view.framing.startup_intro_animating = false
	check("play and frame are refused during the startup intro", not r.ok and not f.ok and r.reason == CameraShotLib.INTRO_MESSAGE and not shot.is_playing(), str(r.reason))


func _test_window_controller() -> void:
	var cam: UI_BrainMonitor_PancakeCamera = _pancake("root")
	var part := VBoxContainer.new()
	part.set_script(PartScript)
	var text := TextEdit.new()
	text.name = "AnimationSave"
	var play := Button.new()
	play.name = "Play"
	var row := HBoxContainer.new()
	row.name = "HBoxContainer"
	var counter := IntInput.new()
	counter.name = "num_animation_points"
	row.add_child(counter)
	part.add_child(text)
	part.add_child(play)
	part.add_child(row)
	add_child(part)
	part.configure_from_brain_monitor(views["root"].bm)
	part._has_cached_interp = true
	var start_pos: Vector3 = cam.position
	var start_rot: Quaternion = cam.quaternion
	var frames: Array[Dictionary] = [
		{"position": [1.0, 2.0, 3.0], "rotation": [0.0, 0.0, 0.0, 1.0], "time": 1.0},
		{"position": [11.0, 2.0, 3.0], "rotation": [0.0, 0.0, 0.0, 1.0], "time": 1.0},
		{"position": [21.0, 2.0, 3.0], "rotation": [0.0, 0.0, 0.0, 1.0], "time": 0.0},
	]
	part._enter_presentation_mode(frames)
	part.presentation_toggle_play_pause()
	var svc: CameraShotLib = BV.UI.camera_bar.get_camera_shot()
	check("window plays through the service", svc.is_playing() and part._presentation_is_playing_timed)
	svc._player.advance(1.5)
	part.presentation_toggle_play_pause()
	check("window pause keeps the pose and notes the checkpoint", not svc.is_playing() and cam.position.x > 11.0 and part._presentation_current_index == 1, "x=%.2f idx=%d" % [cam.position.x, part._presentation_current_index])
	part.presentation_toggle_play_pause()
	svc._player.advance(5.0)
	await _wait(2)
	check("window playback finish ends on the last checkpoint", not part._presentation_is_playing_timed and part._presentation_current_index == 2 and is_equal_approx(cam.position.x, 21.0))
	part._apply_presentation_frame(0)
	part.presentation_toggle_play_pause()
	svc._player.advance(0.5)
	part.presentation_close()
	await _wait(2)
	check("closing the presentation restores the starting pose", cam.position.is_equal_approx(start_pos) and cam.quaternion.is_equal_approx(start_rot) and _control_restored(cam) and not svc.is_playing(), "pos=%s want %s" % [cam.position, start_pos])
	part.queue_free()

#endregion


#region Real tabs

## Real UIView and UITabContainer: open two circuits, put the second in front, resolve the first again.
func _test_real_tabs() -> void:
	for id in ["tabA", "tabB"]:
		var region := BrainRegion.new(StringName(id), StringName(id), Vector2i(0, 0), Vector3i(0, 0, 0))
		region.FEAGI_init_parent_relation(data.root)
		data[id] = region
		_mk(900 + areas.size(), "%s area" % id, Vector3i(6, 6, 6), region)
	var holder := Control.new()
	holder.size = Vector2(1280, 720)
	add_child(holder)
	var root_view: UIView = UIView.PREFAB_UI_VIEW.instantiate() as UIView
	root_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(root_view)
	await _wait(2)
	root_view.set_this_as_root_view()
	root_view.setup_as_single_tab([] as Array[Control])
	BV.UI._root_UI_view = root_view
	var real := RealShot.new()
	real.test = self
	add_child(real)
	var container: UITabContainer = root_view.get_recursive_UITabContainer_children()[0]
	var a: Dictionary = await real.resolve_view(&"tabA")
	check("real tabs: opening a circuit with no tab", a.ok and a.opened and container.get_tab_count() == 1, str(a.get("reason")))
	var b: Dictionary = await real.resolve_view(&"tabB")
	check("real tabs: second circuit opens in front", b.ok and b.opened and b.view.is_visible_in_tree() and container.get_tab_count() == 2 and not a.view.is_visible_in_tree(), str(b.get("reason")))
	var again_b: Dictionary = await real.resolve_view(&"tabB")
	check("real tabs: a view already in front is left alone", again_b.ok and not again_b.brought_to_front and not again_b.opened and container.get_tab_count() == 2)
	var a2: Dictionary = await real.resolve_view(&"tabA")
	var size: Vector2 = a2.view.get_pancake_camera().get_viewport().get_visible_rect().size if a2.ok else Vector2.ZERO
	check("real tabs: background tab is brought to the front", a2.ok and a2.brought_to_front and not a2.opened and a2.view == a.view and a2.view.is_visible_in_tree() and not b.view.is_visible_in_tree(), str(a2.get("reason")))
	check("real tabs: it has a real size and content bounds", size.x >= 16 and size.y >= 16 and a2.view.scene_bounds.get_content_world_aabb().size != Vector3.ZERO, "size=%s" % size)
	check("real tabs: tab count and layout unchanged", container.get_tab_count() == 2 and root_view.mode == UIView.MODE.TAB and root_view.get_recursive_UITabContainer_children().size() == 1)
	var empty_region := BrainRegion.new(&"empty", &"empty", Vector2i(0, 0), Vector3i(0, 0, 0))
	empty_region.FEAGI_init_parent_relation(data.root)
	data["empty"] = empty_region
	var started: int = Time.get_ticks_msec()
	var e: Dictionary = await real.resolve_view(&"empty")
	var waited: int = Time.get_ticks_msec() - started
	check("an empty circuit succeeds without the full wait", e.ok and waited < 3000, "ok=%s waited=%d ms %s" % [e.ok, waited, e.get("reason")])
	BV.UI._root_UI_view = null
	holder.queue_free()
	real.queue_free()
	await _wait(2)

#endregion


#region Orbit and closing

func _test_orbit() -> void:
	var view: UI_BrainMonitor_3DScene = views["root"].bm
	var cam: UI_BrainMonitor_PancakeCamera = _pancake("root")
	var r: Dictionary = shot.orbit(null, 10.0, 360.0, {"view": view})
	check("orbit plays", r.ok and is_equal_approx(r.duration, 10.0), str(r))
	var bounds: AABB = shot.target_bounds(view, null)
	var dist_start: float = cam.global_position.distance_to(bounds.get_center())
	shot._player.advance(5.0)
	var dist_mid: float = cam.global_position.distance_to(bounds.get_center())
	shot.stop(&"stop")
	check("orbit keeps its distance to the pivot (within 2 percent)", absf(dist_mid - dist_start) / dist_start < 0.02, "start=%.1f mid=%.1f" % [dist_start, dist_mid])
	check("orbit control restored", _control_restored(cam))


func _test_close_view() -> void:
	var view: UI_BrainMonitor_3DScene = views["sub1"].bm
	events.clear()
	shot.play(_frames(0.0, 10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": view})
	views["sub1"].wrap.queue_free()
	await _wait(3)
	check("closing the view stops playback with a reason", not shot.is_playing() and events.size() == 2 and events[1][2] == &"view_closed", str(events))
	shot.on_brain_replaced()
	check("replacing the brain with nothing playing is harmless", not shot.is_playing())
	var other: UI_BrainMonitor_PancakeCamera = _pancake("root")
	events.clear()
	shot.play(_frames(0.0, 10.0, 2.0), Animation.INTERPOLATION_LINEAR, &"assistant", {"view": views["root"].bm})
	shot.on_brain_replaced()
	check("replacing the brain stops playback", not shot.is_playing() and events.back() == ["stopped", &"assistant", &"brain_replaced"] and _control_restored(other), str(events))

#endregion


#region Fit

func _check_fit(view: Dictionary, label: String, target: Variant = null) -> void:
	for aspect_label in ["16:9", "9:16"]:
		var aspect: float = 16.0 / 9.0 if aspect_label == "16:9" else 9.0 / 16.0
		var pose: Dictionary = shot.fit_pose(view.bm, target, aspect, &"auto")
		var cover: float = maxf(float(pose.get("fill_width", 0.0)), float(pose.get("fill_height", 0.0)))
		var cam: Camera3D = view.cam
		var far_ok: bool = float(pose.get("distance", 0.0)) < cam.far * 0.9
		check("fit %s %s" % [label, aspect_label], bool(pose.get("ok", false)) and bool(pose.inside) and cover >= 0.6 and far_ok,
			"side=%s fill w=%.2f h=%.2f dist=%.1f far=%.0f" % [pose.get("side"), pose.get("fill_width", 0.0), pose.get("fill_height", 0.0), pose.get("distance", 0.0), cam.far])
		if png_dir != "" and bool(pose.get("ok", false)):
			await _save_png(view, pose, aspect, "%s_%s" % [label.replace(" ", "_"), aspect_label.replace(":", "x")])


func _save_png(view: Dictionary, pose: Dictionary, aspect: float, tag: String) -> void:
	var size: Vector2i = Vector2i(1920, 1080) if aspect > 1.0 else Vector2i(1080, 1920)
	var live_cam: Camera3D = view.cam
	var sv := SubViewport.new()
	sv.size = size
	sv.world_3d = live_cam.get_world_3d()
	sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cam := Camera3D.new()
	cam.fov = live_cam.fov
	cam.near = live_cam.near
	cam.far = live_cam.far
	cam.keep_aspect = live_cam.keep_aspect
	cam.cull_mask = live_cam.cull_mask
	cam.environment = live_cam.environment
	sv.add_child(cam)
	add_child(sv)
	cam.global_transform = Transform3D(Basis(pose.rotation), pose.position)
	cam.current = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = sv.get_texture().get_image()
	img.save_png(png_dir.path_join(tag + ".png"))
	sv.queue_free()

#endregion
