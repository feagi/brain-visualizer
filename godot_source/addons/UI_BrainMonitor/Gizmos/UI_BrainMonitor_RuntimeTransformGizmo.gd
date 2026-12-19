extends Node3D
class_name UI_BrainMonitor_RuntimeTransformGizmo
## Runtime transform gizmo for Brain Monitor (not Godot editor gizmo).
##
## This is intentionally simple and deterministic:
## - MOVE mode: 3 colored axis arrows (X/Y/Z) that can be dragged to translate along that axis.
## - RESIZE mode: 3 colored axis handles (X/Y/Z) that can be dragged to scale dimensions along that axis.

enum MODE { MOVE, RESIZE }
enum AXIS { X, Y, Z }

const META_AXIS: StringName = &"bv_gizmo_axis"
const META_KIND: StringName = &"bv_gizmo_kind"

const KIND_MOVE: StringName = &"move"
const KIND_RESIZE: StringName = &"resize"
const KIND_CLOSE: StringName = &"close"
const KIND_ACCEPT: StringName = &"accept"
const CLOSE_LAYER: int = 1 << 20
const GIZMO_AXIS_LAYER: int = 1 << 19

## Uniform scale applied to the hovered axis arrow mesh only (pick collider unchanged).
const AXIS_ARROW_HOVER_SCALE: float = 1.22
const AXIS_ARROW_HOVER_TWEEN_SEC: float = 0.08

## Axis arrow length on screen in pixels at BV UI scale 1.0.
const AXIS_SCREEN_LENGTH_PX: float = 96.0
const _MIN_SCREEN_CONSTANT_SCALE: float = 0.0001

## Uniform gizmo scale that makes the axis arrow span [param axis_length_px] * [param ui_scale] pixels.
static func screen_constant_scale(axis_length_world: float, axis_length_px: float, ui_scale: float, world_units_per_px: float) -> float:
	if axis_length_world <= 0.0 or axis_length_px <= 0.0 or ui_scale <= 0.0 or world_units_per_px <= 0.0:
		return 1.0
	var result: float = axis_length_px * ui_scale * world_units_per_px / axis_length_world
	if is_nan(result) or is_inf(result):
		return 1.0
	return maxf(result, _MIN_SCREEN_CONSTANT_SCALE)

var _mode: MODE = MODE.MOVE
var _axis_length: float = 0.0
## Index matches [enum AXIS]: X=0, Y=1, Z=2. Parent of arrow mesh only (not pick body).
var _axis_visual_roots: Array[Node3D] = []
var _axis_hover_tweens: Array[Tween] = [null, null, null]
var _axis_hovered: int = -1
var _close_root: Node3D = null
var _close_hovered: bool = false
var _close_hover_tween: Tween = null
var _close_sprite: Sprite3D = null
var _accept_root: Node3D = null
var _accept_hovered: bool = false
var _accept_hover_tween: Tween = null
var _accept_sprite: Sprite3D = null

func setup(mode: MODE) -> void:
	_mode = mode
	_clear_children()
	_build_axes()

## Length (world units) used for each axis visual.
func get_axis_length() -> float:
	return _axis_length


## Scalar along [param axis_dir] through [param axis_origin] closest to the mouse ray.
## Returns NAN when the ray is parallel to the axis or does not pass near it.
## A parallel ray must not fall back to the camera's projection on the axis: that
## projection is the camera offset (often a large negative X) and was written into
## the add-area location field.
static func axis_drag_param(axis_origin: Vector3, axis_dir: Vector3, ray_from: Vector3, ray_to: Vector3) -> float:
	var d1 := axis_dir.normalized()
	if d1.length_squared() < 0.000001:
		return NAN
	var ray := ray_to - ray_from
	if ray.length_squared() < 0.000001:
		return NAN
	var d2 := ray.normalized()
	var r := axis_origin - ray_from
	var b := d1.dot(d2)
	var denom := 1.0 - b * b
	if denom < 0.0001:
		return NAN
	var f := d2.dot(r)
	var c := d1.dot(r)
	var along_axis := (b * f - c) / denom
	var along_ray := (f - b * c) / denom
	var gap := (axis_origin + d1 * along_axis).distance_to(ray_from + d2 * along_ray)
	var gap_limit := maxf(2.0, ray_from.distance_to(axis_origin) * 0.02)
	if gap > gap_limit:
		return NAN
	return along_axis

func _clear_children() -> void:
	_axis_visual_roots.clear()
	for i in range(_axis_hover_tweens.size()):
		if _axis_hover_tweens[i] != null and _axis_hover_tweens[i].is_running():
			_axis_hover_tweens[i].kill()
		_axis_hover_tweens[i] = null
	_axis_hovered = -1
	for c in get_children():
		c.queue_free()

func _build_axes() -> void:
	# Visual size (world units). Kept small so it doesn't occlude large cortical volumes.
	var axis_length: float = 2.5
	_axis_length = axis_length
	# Thicker visuals to make interaction easier.
	var shaft_radius: float = 0.10
	var head_length: float = 0.45
	var head_radius: float = 0.22

	_add_axis(AXIS.X, Color(1.0, 0.2, 0.2, 0.9), Vector3.RIGHT, axis_length, shaft_radius, head_length, head_radius)
	_add_axis(AXIS.Y, Color(0.2, 1.0, 0.2, 0.9), Vector3.UP, axis_length, shaft_radius, head_length, head_radius)
	# FEAGI +Z maps to Godot -Z (FORWARD) in this project (see renderer Z flip).
	_add_axis(AXIS.Z, Color(0.2, 0.4, 1.0, 0.9), Vector3.FORWARD, axis_length, shaft_radius, head_length, head_radius)
	_add_close_handle(axis_length)
	_add_accept_handle(axis_length)

func _add_axis(axis: AXIS, color: Color, dir: Vector3, axis_length: float, shaft_radius: float, head_length: float, head_radius: float) -> void:
	var axis_root := Node3D.new()
	axis_root.name = "Axis_%s" % AXIS.keys()[axis]
	add_child(axis_root)

	var shaft_len := axis_length - head_length
	var arrow_body := MeshInstance3D.new()
	arrow_body.name = "ArrowBody"
	arrow_body.mesh = _build_unibody_axis_arrow_mesh(shaft_len, shaft_radius, head_length, head_radius)

	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = color
	shaft_mat.emission_enabled = true
	shaft_mat.emission = color
	shaft_mat.emission_energy = 0.8
	shaft_mat.no_depth_test = true
	arrow_body.material_override = shaft_mat

	# Godot cylinder is oriented along Y. Align Y to axis dir.
	arrow_body.transform.basis = _basis_from_y_axis(dir)
	# Place unibody arrow so it starts at origin and extends outward.
	arrow_body.position = dir.normalized() * (axis_length * 0.5)
	var visual_root := Node3D.new()
	visual_root.name = "AxisVisual"
	visual_root.scale = Vector3.ONE
	axis_root.add_child(visual_root)
	visual_root.add_child(arrow_body)
	_axis_visual_roots.append(visual_root)

	# Collider (use a slightly fatter cylinder around the whole axis)
	var body := StaticBody3D.new()
	body.name = "Pick_%s" % AXIS.keys()[axis]
	body.set_meta(META_AXIS, axis)
	body.set_meta(META_KIND, KIND_MOVE if _mode == MODE.MOVE else KIND_RESIZE)
	body.collision_layer = GIZMO_AXIS_LAYER
	body.collision_mask = GIZMO_AXIS_LAYER

	var shape := CollisionShape3D.new()
	var pick_cyl := CylinderShape3D.new()
	pick_cyl.height = axis_length
	# Make hit area significantly thicker than visuals so it's easy to click/drag.
	pick_cyl.radius = 0.45
	shape.shape = pick_cyl
	body.add_child(shape)

	body.transform.basis = _basis_from_y_axis(dir)
	body.position = dir.normalized() * (axis_length * 0.5)
	axis_root.add_child(body)

func _build_unibody_axis_arrow_mesh(shaft_len: float, shaft_radius: float, head_length: float, head_radius: float) -> ArrayMesh:
	var tip_radius := maxf(0.001, head_radius * 0.06)
	var total_len := shaft_len + head_length
	var bottom_y := -total_len * 0.5
	var shaft_top_y := bottom_y + shaft_len
	var tip_y := total_len * 0.5
	var transition_h := maxf(0.01, head_length * 0.35)

	var profile: Array[Vector2] = [
		Vector2(shaft_radius, bottom_y),
		Vector2(shaft_radius, shaft_top_y - transition_h),
		Vector2(lerpf(head_radius, shaft_radius, 0.55), shaft_top_y - transition_h * 0.55),
		Vector2(head_radius, shaft_top_y),
		Vector2(head_radius * 0.52, shaft_top_y + head_length * 0.48),
		Vector2(head_radius * 0.22, shaft_top_y + head_length * 0.78),
		Vector2(tip_radius, tip_y),
	]
	return _build_revolved_profile_mesh(profile, 14)

func _build_revolved_profile_mesh(profile: Array[Vector2], radial_segments: int) -> ArrayMesh:
	if profile.size() < 2:
		return ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for ring_idx in range(profile.size()):
		var radius := maxf(0.0, profile[ring_idx].x)
		var y := profile[ring_idx].y
		for seg_idx in range(radial_segments):
			var t := float(seg_idx) / float(radial_segments)
			var angle := t * TAU
			var x := cos(angle) * radius
			var z := sin(angle) * radius
			st.set_uv(Vector2(t, float(ring_idx) / float(profile.size() - 1)))
			st.add_vertex(Vector3(x, y, z))

	for ring_idx in range(profile.size() - 1):
		var ring_start := ring_idx * radial_segments
		var next_ring_start := (ring_idx + 1) * radial_segments
		for seg_idx in range(radial_segments):
			var next_seg := (seg_idx + 1) % radial_segments
			var a := ring_start + seg_idx
			var b := ring_start + next_seg
			var c := next_ring_start + seg_idx
			var d := next_ring_start + next_seg
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)

	st.generate_normals()
	return st.commit()

func _add_close_handle(axis_length: float) -> void:
	## Close handle is a camera-facing sprite + collider for click.
	var close_root := Node3D.new()
	close_root.name = "CloseHandle"
	add_child(close_root)
	_close_root = close_root

	var sprite := Sprite3D.new()
	sprite.texture = _create_close_icon_texture()
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.pixel_size = 0.01
	sprite.no_depth_test = true
	close_root.add_child(sprite)
	_close_sprite = sprite

	var body := StaticBody3D.new()
	body.name = "Pick_Close"
	body.set_meta(META_KIND, KIND_CLOSE)
	body.collision_layer = CLOSE_LAYER
	body.collision_mask = CLOSE_LAYER
	body.input_ray_pickable = true
	var shape := CollisionShape3D.new()
	var pick_sphere := SphereShape3D.new()
	pick_sphere.radius = 1.2
	shape.shape = pick_sphere
	body.add_child(shape)
	close_root.add_child(body)

	# Place the close handle below the gizmo center.
	close_root.position = Vector3(0.0, -axis_length * 0.9, 0.0)

func _add_accept_handle(axis_length: float) -> void:
	## Accept handle is a camera-facing sprite + collider for explicit commit.
	var accept_root := Node3D.new()
	accept_root.name = "AcceptHandle"
	add_child(accept_root)
	_accept_root = accept_root

	var sprite := Sprite3D.new()
	sprite.texture = _create_accept_icon_texture()
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.pixel_size = 0.01
	sprite.no_depth_test = true
	accept_root.add_child(sprite)
	_accept_sprite = sprite

	var body := StaticBody3D.new()
	body.name = "Pick_Accept"
	body.set_meta(META_KIND, KIND_ACCEPT)
	body.collision_layer = CLOSE_LAYER
	body.collision_mask = CLOSE_LAYER
	body.input_ray_pickable = true
	var shape := CollisionShape3D.new()
	var pick_sphere := SphereShape3D.new()
	pick_sphere.radius = 1.2
	shape.shape = pick_sphere
	body.add_child(shape)
	accept_root.add_child(body)

	# Initial placement; scene computes final world placement every frame.
	accept_root.position = Vector3(axis_length * 0.5, -axis_length * 0.9, 0.0)

## Update close handle placement to face the camera and remain clickable.
func update_close_handle(world_pos: Vector3, camera_pos: Vector3) -> void:
	## Called by the 3D scene to reposition the close handle.
	if _close_root == null:
		return
	_close_root.global_position = world_pos
	if _accept_root != null:
		# Backward-compatible fallback when only one world point is provided.
		_accept_root.global_position = world_pos - Vector3(0.65, 0.0, 0.0)

## Update both close and accept handle placement to face camera and remain clickable.
func update_action_handles(close_world_pos: Vector3, accept_world_pos: Vector3, camera_pos: Vector3) -> void:
	if _close_root != null:
		_close_root.global_position = close_world_pos
	if _accept_root != null:
		_accept_root.global_position = accept_world_pos

## Grow/shrink close handle on hover so it's clearly interactive.
func set_close_hovered(is_hovered: bool) -> void:
	## Grow/shrink close handle on hover so it's clearly interactive.
	if _close_root == null or _close_hovered == is_hovered:
		return
	_close_hovered = is_hovered
	if _close_hover_tween != null and _close_hover_tween.is_running():
		_close_hover_tween.kill()
	_close_hover_tween = create_tween()
	var target_scale := Vector3.ONE * (1.25 if is_hovered else 1.0)
	_close_hover_tween.tween_property(_close_root, "scale", target_scale, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

## Grow/shrink accept handle on hover so it's clearly interactive.
func set_accept_hovered(is_hovered: bool) -> void:
	if _accept_root == null or _accept_hovered == is_hovered:
		return
	_accept_hovered = is_hovered
	if _accept_hover_tween != null and _accept_hover_tween.is_running():
		_accept_hover_tween.kill()
	_accept_hover_tween = create_tween()
	var target_scale := Vector3.ONE * (1.25 if is_hovered else 1.0)
	_accept_hover_tween.tween_property(_accept_root, "scale", target_scale, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Highlights one axis arrow on hover ([param axis] is [enum AXIS] value) or resets all when [param axis] is -1.
func set_axis_hovered(axis: int) -> void:
	if axis < -1 or axis > AXIS.Z:
		axis = -1
	if _axis_hovered == axis:
		return
	_axis_hovered = axis
	for i in range(3):
		if i >= _axis_visual_roots.size():
			continue
		var vr: Node3D = _axis_visual_roots[i]
		if vr == null or not is_instance_valid(vr):
			continue
		var target_scale: float = AXIS_ARROW_HOVER_SCALE if axis == i else 1.0
		if _axis_hover_tweens[i] != null and _axis_hover_tweens[i].is_running():
			_axis_hover_tweens[i].kill()
		_axis_hover_tweens[i] = create_tween()
		_axis_hover_tweens[i].tween_property(vr, "scale", Vector3.ONE * target_scale, AXIS_ARROW_HOVER_TWEEN_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

## Builds a white X with a circular outline as a Sprite3D texture.
func _create_close_icon_texture() -> Texture2D:
	## Builds a white X with a circular outline as a Sprite3D texture.
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(size / 2, size / 2)
	var radius := 48.0
	var ring_thickness := 3.0
	var x_thickness := 3.0
	var x_max_radius := radius - ring_thickness - 2.0
	for y in size:
		for x in size:
			var p := Vector2(x, y)
			var d := p.distance_to(center)
			var on_ring: bool = abs(d - radius) <= ring_thickness
			var on_diag_a: bool = abs(float(x - y)) <= x_thickness and d <= x_max_radius
			var on_diag_b: bool = abs(float((size - 1 - x) - y)) <= x_thickness and d <= x_max_radius
			if on_ring or on_diag_a or on_diag_b:
				img.set_pixel(x, y, Color(1, 1, 1, 0.95))
	return ImageTexture.create_from_image(img)

## Builds a white checkmark with circular outline as a Sprite3D texture.
func _create_accept_icon_texture() -> Texture2D:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(size / 2, size / 2)
	var radius := 48.0
	var ring_thickness := 3.0
	var line_thickness := 3.2
	# Checkmark segments: lower-left to center, then center to upper-right.
	var p1 := Vector2(36, 68)
	var p2 := Vector2(56, 88)
	var p3 := Vector2(92, 40)
	for y in size:
		for x in size:
			var p := Vector2(x, y)
			var d := p.distance_to(center)
			var on_ring: bool = abs(d - radius) <= ring_thickness
			var on_leg_1: bool = _distance_point_to_segment(p, p1, p2) <= line_thickness
			var on_leg_2: bool = _distance_point_to_segment(p, p2, p3) <= line_thickness
			if on_ring or on_leg_1 or on_leg_2:
				img.set_pixel(x, y, Color(1, 1, 1, 0.95))
	return ImageTexture.create_from_image(img)

func _distance_point_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var ab_len_sq: float = ab.length_squared()
	if ab_len_sq <= 0.000001:
		return p.distance_to(a)
	var t: float = clamp((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
	var projection: Vector2 = a + (ab * t)
	return p.distance_to(projection)

func _basis_from_y_axis(target_dir: Vector3) -> Basis:
	var y := target_dir.normalized()
	var up := Vector3.UP
	if abs(y.dot(up)) > 0.98:
		up = Vector3.FORWARD
	var x := up.cross(y).normalized()
	var z := y.cross(x).normalized()
	return Basis(x, y, z)
