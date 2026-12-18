extends Node
## Render fixture for the mapping curve renderer. Not shipped UI: a measurement and look-check scene.
## Phase 1 draws a 5,000 mapping fixture with the inspector latched and prints build ms, frame ms and
## draw calls added. Phase 2 (desktop only) draws about 6 mappings that cover every style and saves PNGs.
##   desktop: godot --path godot_source res://addons/UI_BrainMonitor/render_mapping_curves.tscn -- /abs/shots_dir
##   web: export with this scene as the main scene; results go to the browser console as "MCR ..." lines.

const Renderer = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")

const AREA_COUNT: int = 600
const MAPPING_COUNT: int = 5000
const WARMUP_FRAMES: int = 30
const MEASURE_FRAMES: int = 180

var _renderer: Node3D
var _cam: Camera3D
var _out_dir: String = ""
var _state: int = 0
var _frames: int = 0
var _frame_usec_total: int = 0
var _last_usec: int = 0
var _base_draw_calls: int = 0
var _big_draw_calls: int = 0
var _big_build_ms: float = 0.0
var _small_nodes: Array[Node] = []
var _shot_index: int = 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.06, 0.07, 0.09)
	add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.far = 4000.0
	add_child(_cam)
	_cam.position = Vector3(0, 380, 640)
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_cam.current = true
	_renderer = Renderer.new()
	add_child(_renderer)
	print("MCR start renderer=%s" % RenderingServer.get_current_rendering_method())


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	_frames += 1
	match _state:
		0:  # baseline: nothing drawn
			if _frames == WARMUP_FRAMES:
				_base_draw_calls = _draw_calls()
				_start_big()
				_state = 1
				_frames = 0
		1:  # let the first frames with the 5k lines settle
			if _frames == WARMUP_FRAMES:
				_big_draw_calls = _draw_calls()
				_state = 2
				_frames = 0
				_frame_usec_total = 0
				_last_usec = now
		2:
			_frame_usec_total += now - _last_usec
			_last_usec = now
			if _frames >= MEASURE_FRAMES:
				var frame_ms: float = float(_frame_usec_total) / float(MEASURE_FRAMES) / 1000.0
				print("MCR RESULT mappings=%d build_ms=%.2f frame_ms=%.2f fps=%.1f draw_calls_base=%d draw_calls_latched=%d draw_calls_added=%d" % [
					MAPPING_COUNT, _big_build_ms, frame_ms, 1000.0 / frame_ms, _base_draw_calls, _big_draw_calls, _big_draw_calls - _base_draw_calls])
				print("MCR instances %s" % str(_renderer.instance_count_summary()))
				if _out_dir != "":
					_save_shot("big")
					_start_small()
					_state = 3
				else:
					print("MCR DONE")
					_state = 99
				_frames = 0
		3:  # small scene: three shots at different animation phases
			if _frames == 20:
				_save_shot("small_a")
			elif _frames == 45:
				_save_shot("small_b")
			elif _frames == 70:
				_cam.position = Vector3(-30, 24, 62)
				_cam.look_at(Vector3(-30, 6, 0), Vector3.UP)
			elif _frames == 95:
				_save_shot("small_close")
				print("MCR DONE")
				get_tree().quit()
				_state = 99
	_last_usec = now


func _draw_calls() -> int:
	return int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))


func _save_shot(tag: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, tag]
	img.save_png(path)
	print("MCR saved %s" % path)


func _polarities(count: int) -> Array:
	var pols: Array = []
	if count == 1:
		pols.append({"inhibitory": false, "episodic": false, "arc_height": 0.4})
		return pols
	pols.append({"inhibitory": false, "episodic": false, "arc_height": 0.46})
	if count == 3:
		pols.append({"inhibitory": false, "episodic": true, "arc_height": 0.40})
	pols.append({"inhibitory": true, "episodic": false, "arc_height": 0.34})
	return pols


func _start_big() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var positions: Array[Vector3] = []
	for i in range(AREA_COUNT):
		positions.append(Vector3(rng.randf_range(-300, 300), rng.randf_range(-40, 40), rng.randf_range(-300, 300)))
	var entries: Array = []
	var used: Dictionary = {}
	while entries.size() < MAPPING_COUNT:
		var a: int = rng.randi_range(0, AREA_COUNT - 1)
		var b: int = rng.randi_range(0, AREA_COUNT - 1)
		var kind: float = rng.randf()
		var style: Dictionary = {}
		if kind < 0.03:
			b = a
			style = {"recursive": true, "polarities": _polarities(rng.randi_range(1, 3)), "plastic": rng.randf() < 0.4}
		elif a == b:
			continue
		elif kind < 0.50:
			style = {"polarities": _polarities(1)}
		elif kind < 0.60:
			style = {"polarities": _polarities(1), "plastic": true}
		elif kind < 0.68:
			style = {"polarities": _polarities(1), "plastic": true, "arc": true, "assoc": true}
		elif kind < 0.78:
			style = {"polarities": _polarities(rng.randi_range(2, 3))}
		elif kind < 0.86:
			style = {"polarities": _polarities(1), "reward": rng.randf() < 0.6, "pain": rng.randf() < 0.5, "count": 3}
		elif kind < 0.95:
			style = {"polarities": _polarities(1), "plastic": true, "arc": true, "reciprocal": true}
		var key: String = "a%d>a%d" % [a, b]
		if used.has(key):
			continue
		used[key] = true
		entries.append(Renderer.make_entry(key, StringName("a%d" % a), StringName("a%d" % b), StringName("a%d" % b), positions[a], positions[b], style))
	_renderer.set_entries(entries)
	_renderer.show_all = true
	_renderer.rebuild_now()
	_big_build_ms = _renderer.last_build_msec()
	print("MCR built %d mappings in %.2f ms" % [entries.size(), _big_build_ms])


func _start_small() -> void:
	_renderer.show_all = false
	_renderer.rebuild_now()
	_cam.position = Vector3(0, 34, 70)
	_cam.look_at(Vector3(0, 6, 0), Vector3.UP)
	var pos: Array[Vector3] = [Vector3(-60, 0, 0), Vector3(-30, 0, 0), Vector3(0, 0, 0), Vector3(30, 0, 0), Vector3(55, 0, 8), Vector3(55, 0, -22)]
	for p in pos:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(6, 6, 6)
		box.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.25, 0.45, 0.65)
		box.material_override = mat
		add_child(box)
		box.position = p
		_small_nodes.append(box)
	var ids: Array[StringName] = [&"A", &"B", &"C", &"D", &"E", &"F"]
	var entries: Array = []
	# 0 A->B solid excitatory
	entries.append(Renderer.make_entry("A>B", ids[0], ids[1], ids[1], pos[0], pos[1], {"polarities": _polarities(1), "count": 4}))
	# 1 B->C solid inhibitory
	entries.append(Renderer.make_entry("B>C", ids[1], ids[2], ids[2], pos[1], pos[2], {"polarities": [{"inhibitory": true, "episodic": false, "arc_height": 0.4}]}))
	# 2 C->D plastic dashes
	entries.append(Renderer.make_entry("C>D", ids[2], ids[3], ids[3], pos[2], pos[3], {"polarities": _polarities(1), "plastic": true}))
	# 3 D->E associative electric arc with red pulses
	entries.append(Renderer.make_entry("D>E", ids[3], ids[4], ids[4], pos[3], pos[4], {"polarities": _polarities(1), "plastic": true, "arc": true, "assoc": true}))
	# 4 E<->F reciprocal plastic pair, two arcs
	entries.append(Renderer.make_entry("E>F", ids[4], ids[5], ids[5], pos[4], pos[5], {"polarities": _polarities(1), "plastic": true, "arc": true, "reciprocal": true}))
	entries.append(Renderer.make_entry("F>E", ids[5], ids[4], ids[4], pos[5], pos[4], {"polarities": _polarities(1), "plastic": true, "arc": true, "reciprocal": true}))
	# 5 mixed polarity (exc + episodic + inh) with reward and punishment taps
	entries.append(Renderer.make_entry("A>C", ids[0], ids[2], ids[2], pos[0], pos[2], {"polarities": _polarities(3), "reward": true, "pain": true}))
	# 6 recursive loops: mixed polarity on B, plastic on D
	entries.append(Renderer.make_entry("B>B", ids[1], ids[1], ids[1], pos[1], pos[1], {"recursive": true, "polarities": _polarities(2)}))
	entries.append(Renderer.make_entry("D>D", ids[3], ids[3], ids[3], pos[3], pos[3], {"recursive": true, "polarities": _polarities(1), "plastic": true}))
	_renderer.set_entries(entries)
	_renderer.show_all = true
	_renderer.rebuild_now()
	print("MCR small scene: %d mappings, instances %s" % [entries.size(), str(_renderer.instance_count_summary())])
