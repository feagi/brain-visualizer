extends Node
## Renders a row of 20 areas (inputs and outputs interleaved) on one plate, with a region title, using the "show only
## what fits" layout (reveal-all) plus group labels ("N input areas"), at six camera distances far to near.
## Saves <base>_1.png ... <base>_6.png (1 = farthest). Needs a window (not headless). Run:
##   godot --path godot_source res://addons/UI_BrainMonitor/render_area_name_layout.tscn -- /abs/base.png

const Layout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")

const NAMES: Array[String] = [
	"Vision", "Visual Cortex", "Auditory", "Motor Left Hip", "Motor Right Hip", "Proprioception",
	"Supercalifragilisticexpialidocious_Association", "Thalamus", "Hippocampus", "Cerebellum Anterior Lobe Vermis",
	"視覚野", "Córtex Motor 🧠", "Gyro", "Accel", "Battery", "Touch Sensor Front Left Paw", "Memory", "Reward", "Pain", "Power",
]

const DISTANCES: Array[float] = [70.0, 46.0, 34.0, 25.0, 17.0, 10.0]
const DISTANCE_NAMES: Array[String] = ["1", "2", "3", "4", "5", "6"]
const EntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")
const GROUP_COLOR: Color = Color(0.72, 0.78, 0.86, 1.0)

var _frames := 0
var _closeup: bool = false
var _plate_scale: float = 1.0
var _cu_areas: Array = []
var _out := ""
var _pass: int = 0
var _cam: Camera3D
var _size: Vector2
var _vp: SubViewport
var _labels: Array
var _boxes: Array
var _pixel_size: float
var _unit_px: float
var _title: Label3D
var _group_labels: Dictionary = {}
var _prev_group_slots: Dictionary = {}


func _build() -> void:
	var args := OS.get_cmdline_user_args()
	_closeup = args.has("closeup")
	_out = args[0] if args.size() > 0 else "/tmp/area_name_layout.png"
	_out = _out.trim_suffix(".png")
	_vp = SubViewport.new()
	_size = Vector2(1280, 720)
	_vp.size = Vector2i(1280, 720)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.own_world_3d = true
	add_child(_vp)
	var shown := TextureRect.new()
	shown.texture = _vp.get_texture()
	add_child(shown)
	var win: Node = _vp
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.06, 0.07, 0.09)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	win.add_child(env)
	var cam := Camera3D.new()
	cam.fov = 60.0
	win.add_child(cam)
	cam.position = Vector3(0, 1.5, 16)
	cam.look_at(Vector3(0, 0, 0), Vector3.UP)
	cam.current = true

	var vfov := SceneLabel3D.vertical_fov_degrees(cam.fov, true, _size.x / _size.y)
	var pixel_size := SceneLabel3D.visual_scale_for_screen_px(20.0, vfov, _size.y) / float(SceneLabel3D.FONT_SIZE)
	var unit_px := SceneLabel3D.screen_px_for_visual_scale(1.0, vfov, _size.y)
	var entries: Array = []
	var labels: Array = []
	var boxes: Array = []
	var count := NAMES.size()
	var plate := MeshInstance3D.new()
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(count * 1.1 + 1.0, 0.08, 3.0)
	plate.mesh = plate_mesh
	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.16, 0.2, 0.26)
	plate.material_override = plate_mat
	win.add_child(plate)
	plate.position = Vector3(0, -0.32, 0)
	var title := SceneLabel3D.create(SceneLabel3D.ROLE.REGION_TITLE, &"RegionTitle")
	title.pixel_size = pixel_size
	title.text = "Mixed I/O plate"
	win.add_child(title)
	title.position = Vector3(-(count - 1) * 0.55, 3.2, 0.35)
	_title = title
	for i in range(count):
		var x := (i - (count - 1) * 0.5) * 1.1
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.7, 0.5, 0.7)
		box.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.25, 0.6, 0.85)
		box.material_override = mat
		win.add_child(box)
		box.position = Vector3(x, 0, 0)
		var label := SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaName")
		label.pixel_size = pixel_size
		label.text = _wrap(NAMES[i])
		label.set_meta("kind", Layout.KIND_INPUT if i % 2 == 0 else Layout.KIND_OUTPUT)
		# Same depth policy as live plate labels (UI_BrainMonitor_CorticalArea._apply_friendly_name_label_depth_policy).
		label.no_depth_test = true
		SceneLabel3D.apply_render_priority(label, 2)
		win.add_child(label)
		label.position = Vector3(x, -0.5 - 0.1, 0.35)
		labels.append(label)
		boxes.append(box)
	_cam = cam
	_labels = labels
	_boxes = boxes
	_pixel_size = pixel_size
	_unit_px = unit_px


var _prev_slots: Dictionary = {}


func _prev_slot(i: int) -> int:
	return int(_prev_slots.get(i, -1))


func _apply() -> void:
	var cam := _cam
	var labels := _labels
	var boxes := _boxes
	var pixel_size := _pixel_size
	var unit_px := _unit_px
	var win: Node = _vp
	var count := labels.size()
	var vp_rect := Rect2(Vector2.ZERO, _size)
	var entries: Array = []
	var info: Dictionary = {}
	for i in range(count):
		var label: Label3D = labels[i]
		var box: MeshInstance3D = boxes[i]
		var aabb := AABB(box.position - Vector3(0.35, 0.25, 0.35), Vector3(0.7, 0.5, 0.7))
		var m := EntryMath.measure(cam, _size, unit_px, label, aabb)
		if m["unplaced"] or not m["on_screen"]:
			continue
		info[i] = m
		entries.append({
			"key": i, "anchor_rect_px": m["anchor_rect_px"], "default_center_px": m["default_center_px"], "label_size_px": m["label_size_px"],
			"priority": Layout.PRIORITY_OTHER, "depth": m["depth"], "prev_slot": _prev_slot(i),
			"kind": label.get_meta("kind"), "container": "plate",
		})
	var title_ink := Vector2(_title.outline_size, _title.outline_size) * 2.0
	var title_px := (_title.font.get_multiline_string_size(_title.text, _title.horizontal_alignment, -1.0, _title.font_size) + title_ink) * pixel_size * unit_px
	var title_rect := Rect2(cam.unproject_position(_title.global_position) - title_px * 0.5, title_px)
	var measure := func(text: String) -> Vector2:
		var t := SceneLabel3D.scene_font().get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, SceneLabel3D.FONT_SIZE)
		return (t + Vector2(SceneLabel3D.OUTLINE_SIZE, SceneLabel3D.OUTLINE_SIZE) * 2.0) * pixel_size * unit_px
	var laid := Layout.layout_with_groups(entries, [title_rect], vp_rect, measure, _prev_group_slots)
	var result: Dictionary = laid["names"]
	_prev_slots.clear()
	for i in range(count):
		if result.has(i) and result[i]["visible"]:
			_prev_slots[i] = result[i]["slot"]
	_prev_group_slots.clear()
	var group_texts: Array = []
	for gk in laid["groups"]:
		var g: Dictionary = laid["groups"][gk]
		var gl: Label3D = _group_labels.get(gk) as Label3D
		if gl == null:
			gl = SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaGroupName")
			gl.modulate = GROUP_COLOR
			gl.no_depth_test = true
			SceneLabel3D.apply_render_priority(gl, 2)
			win.add_child(gl)
			_group_labels[gk] = gl
		gl.pixel_size = pixel_size
		gl.visible = g["visible"]
		if g["visible"]:
			gl.text = g["text"]
			var depth := INF
			for mem in g["members"]:
				depth = minf(depth, float(info[int(mem)]["depth"]))
			gl.global_position = cam.project_position((g["rect_px"] as Rect2).get_center(), depth)
			_prev_group_slots[gk] = g["slot"]
			group_texts.append(g["text"])
	print("groups: %s" % [group_texts])
	var shown := 0
	var placed_rects: Array = []
	for i in range(count):
		var label: Label3D = labels[i]
		label.offset = Vector2.ZERO
		if not result.has(i) or not result[i]["visible"]:
			label.visible = false
			continue
		label.visible = true
		shown += 1
		var m: Dictionary = info[i]
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (result[i]["offset_px"] as Vector2)
		label.global_position = EntryMath.name_world_position(cam, slot_center, float(m["depth"]))
		var size: Vector2 = m["label_size_px"]
		var c := cam.unproject_position(label.global_position)
		placed_rects.append({"rect": Rect2(c - size * 0.5, size), "box": m["anchor_rect_px"]})
	print("view %s (camera %.0f): named %d of %d (on screen %d) %s" % [DISTANCE_NAMES[_pass], DISTANCES[_pass], shown, count, info.size(), _metrics(placed_rects)])


## Max gap from each name rect to its visible box (below: rect top - box bottom; above: box top - rect bottom) and overlap count.
func _metrics(items: Array) -> String:
	var max_gap := 0.0
	var overlaps := 0
	for a in range(items.size()):
		var r: Rect2 = items[a]["rect"]
		var b: Rect2 = items[a]["box"]
		var gap: float = r.position.y - b.end.y if r.get_center().y > b.get_center().y else b.position.y - r.end.y
		max_gap = maxf(max_gap, gap)
		for c in range(a + 1, items.size()):
			if r.grow(-0.5).intersects((items[c]["rect"] as Rect2).grow(-0.5)):
				overlaps += 1
	return "max_name_to_box_gap=%.1fpx overlaps=%d" % [max_gap, overlaps]


func FEAGIUtils_rect(points: PackedVector2Array) -> Rect2:
	var mn := points[0]
	var mx := points[0]
	for p in points:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	return Rect2(mn, mx - mn)


func _wrap(text: String) -> String:
	if text.length() > 22 and text.contains(" "):
		var i := text.find(" ", text.length() / 2 - 4)
		if i > 0:
			return text.substr(0, i) + "\n" + text.substr(i + 1)
	return text


func _process(_delta: float) -> void:
	_frames += 1
	_closeup = OS.get_cmdline_user_args().has("closeup")
	if _closeup:
		_process_closeup()
		return
	if _frames == 1:
		_build()
		return
	# Per pass: place the camera, wait for the transform, lay out, wait for a draw, save.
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
	var img := _vp.get_texture().get_image()
	var path := "%s_%s.png" % [_out, DISTANCE_NAMES[_pass]]
	img.save_png(path)
	print("saved ", path, " ", img.get_size())
	_pass += 1
	if _pass >= DISTANCES.size():
		get_tree().quit(0)


# ---- Close-up case: live label rule, live entry math (EntryMath), labels parented like live renderers ----
const CU_NAMES: Array[String] = ["Left Far A", "Left Far B", "Left Far C", "Left Far D", "Vision", "Visual Cortex", "Auditory Input", "Motor Left Hip", "Motor Right Hip", "Proprioception", "Touch Sensor Front", "Right Far A", "Right Far B"]
var _cu_cam: Camera3D
var _cu_box: float = 1.5


## Builds the plate: Node3D plate (optional scale) > Node3D area > Node renderer > Label3D (as live renderers do),
## next to a StaticBody3D whose scale is the box size. The label target comes from the live renderer rule.
func _build_closeup() -> void:
	_build()
	# _build() made the 20-box row; drop it and build the close-up scene in the same viewport.
	for n in _vp.get_children():
		if n is MeshInstance3D or (n is Label3D):
			n.queue_free()
	_labels = []
	_boxes = []
	var plate := Node3D.new()
	plate.name = "Plate"
	plate.scale = Vector3.ONE * _plate_scale
	_vp.add_child(plate)
	var floor_mesh := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(80, 0.1, 10)
	floor_mesh.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.1, 0.3, 0.7)
	floor_mesh.material_override = fmat
	plate.add_child(floor_mesh)
	floor_mesh.position = Vector3(0, -0.3, 0)
	_cu_cam = _cam
	var cp := Vector3(0, 0.8, 3.5)
	var ct := Vector3(0, -0.3, -1)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("cam="):
			var v := a.substr(4).split(",")
			cp = Vector3(float(v[0]), float(v[1]), float(v[2]))
			if v.size() >= 6:
				ct = Vector3(float(v[3]), float(v[4]), float(v[5]))
		elif a.begins_with("box="):
			_cu_box = float(a.substr(4))
		elif a.begins_with("scale="):
			plate.scale = Vector3.ONE * float(a.substr(6))
			_plate_scale = float(a.substr(6))
	_cu_cam.position = cp
	_cu_cam.look_at(ct, Vector3.UP)
	var pixel_size := SceneLabel3D.visual_scale_for_screen_px(20.0, SceneLabel3D.vertical_fov_degrees(_cu_cam.fov, true, _size.x / _size.y), _size.y) / float(SceneLabel3D.FONT_SIZE)
	for i in range(CU_NAMES.size()):
		var area := Node3D.new()
		plate.add_child(area)
		var body := StaticBody3D.new()
		area.add_child(body)
		body.scale = Vector3(_cu_box, _cu_box * 0.14, _cu_box)
		body.position = Vector3((i - 6) * _cu_box * 1.15, 0.0, 0.0)
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		mesh.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.25, 0.8, 0.9)
		mesh.material_override = mat
		body.add_child(mesh)
		var renderer := Node.new()
		area.add_child(renderer)
		var label := SceneLabel3D.create(SceneLabel3D.ROLE.AREA_NAME, &"AreaName")
		label.pixel_size = pixel_size
		label.text = _wrap(CU_NAMES[i])
		label.no_depth_test = true
		SceneLabel3D.apply_render_priority(label, 2)
		renderer.add_child(label)
		_labels.append(label)
		_boxes.append(body)
		_cu_areas.append({"body": body, "label": label})
	_pixel_size = pixel_size


func _apply_closeup() -> void:
	var cam := _cu_cam
	var vp_rect := Rect2(Vector2.ZERO, _size)
	var unit_px := EntryMath.fixed_size_unit_px(cam, _size)
	var entries: Array = []
	var on_screen := 0
	var info: Dictionary = {}
	for i in range(_cu_areas.size()):
		var body: StaticBody3D = _cu_areas[i]["body"]
		var label: Label3D = _cu_areas[i]["label"]
		var xf := body.global_transform
		var aabb := AABB(xf.origin - xf.basis.get_scale() * 0.5, xf.basis.get_scale())
		var m := EntryMath.measure(cam, _size, unit_px, label, aabb)
		print("area %d unplaced=%s on_screen=%s default_center=%s anchor=%s label_px=%s depth=%s" % [i, m["unplaced"], m.get("on_screen"), m.get("default_center_px"), m.get("anchor_rect_px"), m.get("label_size_px"), m.get("depth")])
		if m["unplaced"] or not m["on_screen"]:
			label.visible = false
			continue
		on_screen += 1
		info[i] = m
		entries.append({"key": i, "anchor_rect_px": m["anchor_rect_px"], "default_center_px": m["default_center_px"], "label_size_px": m["label_size_px"],
			"priority": Layout.PRIORITY_OTHER, "depth": m["depth"], "prev_slot": -1, "kind": Layout.KIND_INPUT, "container": "plate"})
	var measure := func(text: String) -> Vector2:
		return EntryMath.measure_text_px(text, _pixel_size, unit_px)
	var laid := Layout.layout_with_groups(entries, [], vp_rect, measure, {})
	var shown := 0
	var placed_rects: Array = []
	for i in info.keys():
		var label: Label3D = _cu_areas[i]["label"]
		var r: Dictionary = laid["names"][i]
		label.visible = r["visible"]
		label.offset = Vector2.ZERO
		if not r["visible"]:
			print("  entry %d NOT NAMED" % i)
			continue
		var m: Dictionary = info[i]
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (r["offset_px"] as Vector2)
		label.global_position = EntryMath.name_world_position(cam, slot_center, float(m["depth"]))
		var size: Vector2 = m["label_size_px"]
		var c := cam.unproject_position(label.global_position)
		var rect := Rect2(c - size * 0.5, size)
		placed_rects.append({"rect": rect, "box": m["anchor_rect_px"]})
		shown += 1
		print("  entry %d visible=%s slot=%s rect=%s box=%s" % [i, r["visible"], r["slot"], rect, m["anchor_rect_px"]])
	var groups: Array = []
	for gk in laid["groups"]:
		var g: Dictionary = laid["groups"][gk]
		if g["visible"]:
			groups.append(g["text"])
	print("CLOSEUP plate_scale=%.2f on_screen=%d named=%d groups=%s %s" % [_plate_scale, on_screen, shown, groups, _metrics(placed_rects)])


func _process_closeup() -> void:
	if _frames == 1:
		_build_closeup()
		return
	var f := _frames - 2
	if f == 3:
		_apply_closeup()
	elif f == 12:
		await RenderingServer.frame_post_draw
		var path := "%s_closeup.png" % _out
		_vp.get_texture().get_image().save_png(path)
		print("saved ", path)
		get_tree().quit(0)
