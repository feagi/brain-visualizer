extends Node
## Group-label fixture: a region plate, two I/O plate pairs far apart, the core-cluster plate, the modulator plate and
## free root areas in two clusters far apart. At six camera distances it lays out names + group labels with the live
## layout, lists every group (key, member count, true containers of its members, label position against its members)
## and saves <base>_1.png ... <base>_6.png (1 = farthest). Needs a window. Run:
##   godot --path godot_source res://addons/UI_BrainMonitor/render_area_group_fixture.tscn -- /abs/base.png [before]
## "before" gives plates and free areas the old shared container (-1); default is the fixed container mapping.

const Layout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const EntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")

const DISTANCES: Array[float] = [70.0, 46.0, 34.0, 25.0, 17.0, 10.0]
const GROUP_COLOR: Color = Color(0.72, 0.78, 0.86, 1.0)
const NAMES: Array[String] = ["Vision", "Visual Cortex", "Auditory", "Motor Left Hip", "Motor Right Hip", "Proprioception", "Thalamus", "Hippocampus", "Cerebellum Anterior", "Gyro", "Accel", "Battery", "Touch Front Left", "Memory", "Reward", "Pain"]

## {container true id, kind, count, x0, step, z}
const ROWS: Array = [
	["region", 1, 5, -56.0, 1.4, 0.0], ["region", 2, 5, -49.0, 1.4, 0.0],
	["pairA", 1, 7, -38.0, 1.4, -3.0], ["pairA", 2, 6, -38.0, 1.4, 3.0],
	["pairB", 1, 7, 22.0, 1.4, -3.0], ["pairB", 2, 6, 22.0, 1.4, 3.0],
	["core", 0, 7, -14.0, 1.4, 0.0],
	["mod", 0, 5, 4.0, 1.4, 6.0],
	["freeA", 0, 8, -50.0, 1.4, 10.0],
	["freeB", 0, 8, 46.0, 1.4, -8.0],
]
## Container ids the live scene would give (after the fix): region/pair/plate instance ids; free areas stay -1 and are clustered.
const AFTER_IDS: Dictionary = {"region": 101, "pairA": 102, "pairB": 103, "core": 104, "mod": 105, "freeA": -1, "freeB": -1}

var _frames := 0
var _pass := 0
var _out := ""
var _before := false
var _vp: SubViewport
var _cam: Camera3D
var _size := Vector2(1280, 720)
var _pixel_size := 0.0
var _unit_px := 0.0
var _items: Array = []
var _group_labels: Dictionary = {}
var _prev_group_slots: Dictionary = {}
var _prev_slots: Dictionary = {}


func _build() -> void:
	var args := OS.get_cmdline_user_args()
	_out = (args[0] if args.size() > 0 else "/tmp/area_group_fixture.png").trim_suffix(".png")
	_before = args.has("before")
	_vp = SubViewport.new()
	_vp.size = Vector2i(1280, 720)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.own_world_3d = true
	add_child(_vp)
	var shown := TextureRect.new()
	shown.texture = _vp.get_texture()
	add_child(shown)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.06, 0.07, 0.09)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	_vp.add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_vp.add_child(_cam)
	_cam.current = true
	var vfov := SceneLabel3D.vertical_fov_degrees(_cam.fov, true, _size.x / _size.y)
	_pixel_size = SceneLabel3D.visual_scale_for_screen_px(20.0, vfov, _size.y) / float(SceneLabel3D.FONT_SIZE)
	_unit_px = SceneLabel3D.screen_px_for_visual_scale(1.0, vfov, _size.y)
	var n := 0
	for row in ROWS:
		var truth: String = row[0]
		# One plate mesh per true container (one per row group of the same container is enough).
		var x0: float = row[3]
		var cnt: int = row[2]
		var plate := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(cnt * 1.4 + 0.6, 0.08, 2.0)
		plate.mesh = pm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.16, 0.2, 0.26)
		plate.material_override = mat
		_vp.add_child(plate)
		plate.position = Vector3(x0 + (cnt - 1) * 0.7, -0.32, row[5])
		for i in range(cnt):
			var pos := Vector3(x0 + i * float(row[4]), 0, row[5])
			var box := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.8, 0.5, 0.8)
			box.mesh = bm
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = Color(0.25, 0.6, 0.85)
			box.material_override = bmat
			_vp.add_child(box)
			box.position = pos
			var label := SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaName")
			label.pixel_size = _pixel_size
			label.text = NAMES[n % NAMES.size()]
			label.no_depth_test = true
			SceneLabel3D.apply_render_priority(label, 2)
			_vp.add_child(label)
			label.position = pos + Vector3(0, -0.6, 0.45)
			_items.append({"id": n, "truth": truth, "kind": row[1], "label": label, "aabb": AABB(pos - Vector3(0.4, 0.25, 0.4), Vector3(0.8, 0.5, 0.8))})
			n += 1


func _apply() -> void:
	var vp_rect := Rect2(Vector2.ZERO, _size)
	var entries: Array = []
	var info: Dictionary = {}
	for it in _items:
		var m := EntryMath.measure(_cam, _size, _unit_px, it["label"], it["aabb"])
		if m["unplaced"] or not m["on_screen"]:
			continue
		info[it["id"]] = m
		var container: int = -1 if _before else int(AFTER_IDS[it["truth"]])
		entries.append({
			"key": it["id"], "anchor_rect_px": m["anchor_rect_px"], "default_center_px": m["default_center_px"], "label_size_px": m["label_size_px"],
			"priority": Layout.PRIORITY_OTHER, "depth": m["depth"], "prev_slot": int(_prev_slots.get(it["id"], -1)),
			"kind": it["kind"], "container": container,
		})
	if not _before:
		Layout.cluster_free_entries(entries)
	var measure := func(text: String) -> Vector2:
		var t := SceneLabel3D.scene_font().get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, SceneLabel3D.FONT_SIZE)
		return (t + Vector2(SceneLabel3D.OUTLINE_SIZE, SceneLabel3D.OUTLINE_SIZE) * 2.0) * _pixel_size * _unit_px
	Layout.forced_overlap_count = 0
	var names_only: Dictionary = Layout.layout(entries, [], vp_rect)
	var vis_before := 0
	for k in names_only:
		if names_only[k]["visible"]:
			vis_before += 1
	var laid := Layout.layout_with_groups(entries, [], vp_rect, measure, _prev_group_slots)
	var result: Dictionary = laid["names"]
	_prev_slots.clear()
	for it in _items:
		var id: int = it["id"]
		var label: Label3D = it["label"]
		label.offset = Vector2.ZERO
		if not result.has(id) or not result[id]["visible"]:
			label.visible = false
			continue
		_prev_slots[id] = result[id]["slot"]
		label.visible = true
		var m: Dictionary = info[id]
		label.global_position = EntryMath.name_world_position(_cam, (m["default_center_px"] as Vector2) + (result[id]["offset_px"] as Vector2), float(m["depth"]))
	_prev_group_slots.clear()
	var truth_of: Dictionary = {}
	for it in _items:
		truth_of[it["id"]] = it["truth"]
	var vis_after := 0
	for k in result:
		if result[k]["visible"]:
			vis_after += 1
	var shown_groups := 0
	var mixed := 0
	var good := 0
	var rects: Array = []
	var max_y_h := 0.0
	var min_ov := INF
	var lines: Array = []
	for gl in _group_labels.values():
		(gl as Label3D).visible = false
	for gk in laid["groups"]:
		var g: Dictionary = laid["groups"][gk]
		if not g["visible"]:
			continue
		shown_groups += 1
		var gl: Label3D = _group_labels.get(gk) as Label3D
		if gl == null:
			gl = SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaGroupName")
			gl.modulate = GROUP_COLOR
			gl.no_depth_test = true
			SceneLabel3D.apply_render_priority(gl, 2)
			_vp.add_child(gl)
			_group_labels[gk] = gl
		gl.pixel_size = _pixel_size
		gl.visible = true
		gl.text = g["text"]
		var depth := INF
		var truths: Dictionary = {}
		var bbox := Rect2()
		var first := true
		for mem in g["members"]:
			depth = minf(depth, float(info[int(mem)]["depth"]))
			truths[truth_of[int(mem)]] = true
			var ar: Rect2 = info[int(mem)]["anchor_rect_px"]
			bbox = ar if first else bbox.merge(ar)
			first = false
		var rect: Rect2 = g["rect_px"]
		gl.global_position = _cam.project_position(rect.get_center(), depth)
		_prev_group_slots[gk] = g["slot"]
		if truths.size() > 1:
			mixed += 1
		var w := rect.size.x
		var h := rect.size.y
		var ovl: float = (minf(rect.end.x, bbox.end.x) - maxf(rect.position.x, bbox.position.x)) / maxf(1.0, minf(w, bbox.size.x))
		min_ov = minf(min_ov, ovl)
		var x_ok: bool = ovl >= 0.25 - 0.001
		var gap_y: float = maxf(0.0, maxf(bbox.position.y - rect.end.y, rect.position.y - bbox.end.y))
		var y_ok: bool = gap_y <= 3.0 * h
		rects.append(rect)
		max_y_h = maxf(max_y_h, gap_y / h)
		if x_ok and y_ok:
			good += 1
		lines.append("  %s | n=%d | truth=%s | label_cx=%.0f members_x=[%.0f,%.0f] w=%.0f x_ok=%s gap_y=%.0f h=%.0f y_ok=%s" % [gk, g["members"].size(), truths.keys(), rect.get_center().x, bbox.position.x, bbox.end.x, w, x_ok, gap_y, h, y_ok])
	var min_gap := INF
	for a in range(rects.size()):
		for b in range(a + 1, rects.size()):
			var ra: Rect2 = rects[a]
			var rb: Rect2 = rects[b]
			var sx: float = maxf(ra.position.x - rb.end.x, rb.position.x - ra.end.x)
			var sy: float = maxf(ra.position.y - rb.end.y, rb.position.y - ra.end.y)
			min_gap = minf(min_gap, maxf(sx, sy))
			if maxf(sx, sy) < 4.0:
				print("CLOSE %s %s sx=%.1f sy=%.1f slots=%s" % [ra, rb, sx, sy, laid["groups"].values().map(func(g): return g["slot"])])
	print("GAPS min_overlap_frac=%.2f min_group_gap=%.1f max_y_in_heights=%.2f" % [min_ov, min_gap, max_y_h])
	print("DIST %.0f mode=%s on_screen=%d groups_shown=%d mixed_groups=%d placed_ok=%d pct=%.1f forced_overlap=%d evicted=%d" % [DISTANCES[_pass], "before" if _before else "after", info.size(), shown_groups, mixed, good, 100.0 * good / maxf(1.0, shown_groups), Layout.forced_overlap_count, vis_before - vis_after])
	for l in lines:
		if _pass == 0 or "x_ok=false" in l or "y_ok=false" in l:
			print(l)


func _process(_delta: float) -> void:
	_frames += 1
	if _frames == 1:
		_build()
		return
	var f := (_frames - 2) % 12
	if f == 0:
		_cam.position = Vector3(0, 1.5, DISTANCES[_pass])
		_cam.look_at(Vector3(0, 0, 0), Vector3.UP)
	elif f == 2:
		_apply()
	elif f == 10:
		_save()


func _save() -> void:
	await RenderingServer.frame_post_draw
	var path := "%s_%d.png" % [_out, _pass + 1]
	_vp.get_texture().get_image().save_png(path)
	_pass += 1
	if _pass >= DISTANCES.size():
		get_tree().quit(0)
