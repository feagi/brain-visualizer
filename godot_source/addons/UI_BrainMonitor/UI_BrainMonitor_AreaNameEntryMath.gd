extends RefCounted
## Scene-free math that turns one area name label into a layout entry (screen rects and sizes).
## The live 3D scene and the render harness both call this, so tests measure the live numbers.

const SceneLabel3DLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameLabelLayoutLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")


## Screen pixels one world unit spans at "unit distance" for a fixed-size label.
## Godot draws fixed-size labels as if 1 unit from a perspective camera; orthographic uses the 90 degree equivalent.
static func fixed_size_unit_px(cam: Camera3D, viewport_size: Vector2) -> float:
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return viewport_size.y * 0.5
	var vfov := SceneLabel3DLib.vertical_fov_degrees(cam.fov, cam.keep_aspect == Camera3D.KEEP_HEIGHT, viewport_size.x / maxf(viewport_size.y, 1.0))
	return SceneLabel3DLib.screen_px_for_visual_scale(1.0, vfov, viewport_size.y)


## Process priority of the node that lays names out: above every default-priority node (the camera, the renderers), so the
## name's world point is computed from the camera that is drawn this frame.
const LAYOUT_PROCESS_PRIORITY: int = 1000

## Smallest distance in front of the camera (along its view axis) that still counts as inside the view.
const NEAR_EPSILON: float = 0.001

const _BOX_EDGES: Array = [[0, 1], [0, 2], [0, 4], [1, 3], [1, 5], [2, 3], [2, 6], [3, 7], [4, 5], [4, 6], [5, 7], [6, 7]]


## The world box clipped at the camera near plane: {"points": PackedVector2Array (screen px), "min_depth": float}.
## Corners behind the near plane are not dropped; each edge that crosses it is cut where it crosses, so a camera inside or
## just above a long box still gets a finite rect. "min_depth" is the smallest camera-space z (depth along the view axis,
## not Euclidean distance) of the clipped box, never below near + [constant NEAR_EPSILON]. Empty points: the box is wholly behind.
static func clip_box_near_plane(cam: Camera3D, box: AABB) -> Dictionary:
	var out := {"points": PackedVector2Array(), "min_depth": 0.0}
	if box.size == Vector3.ZERO:
		return out
	var inv := cam.global_transform.affine_inverse()
	var near_z: float = cam.near + NEAR_EPSILON
	var cs: Array = []
	for i in range(8):
		cs.append(inv * box.get_endpoint(i))
	var pts: Array = []
	for c in cs:
		if -(c as Vector3).z >= near_z:
			pts.append(c)
	for e in _BOX_EDGES:
		var p: Vector3 = cs[e[0]]
		var q: Vector3 = cs[e[1]]
		var dp: float = -p.z - near_z
		var dq: float = -q.z - near_z
		if (dp < 0.0) != (dq < 0.0):
			var t: float = dp / (dp - dq)
			var hit := p.lerp(q, t)
			hit.z = -near_z
			pts.append(hit)
	if pts.is_empty():
		return out
	var min_depth: float = INF
	var screen := PackedVector2Array()
	var w2c := cam.global_transform
	for c in pts:
		min_depth = minf(min_depth, -(c as Vector3).z)
		screen.append(cam.unproject_position(w2c * (c as Vector3)))
	out["points"] = screen
	out["min_depth"] = maxf(min_depth, near_z)
	return out


## Screen rect of a world box clipped at the camera near plane; empty when the whole box is behind the camera.
static func project_world_aabb_rect(cam: Camera3D, box: AABB) -> Rect2:
	return FEAGIUtils.axis_aligned_rect_from_points(clip_box_near_plane(cam, box)["points"])


## True when the area's box touches the viewport. An area entirely outside it is not a candidate and is not counted in a group.
static func is_on_screen(anchor_rect_px: Rect2, viewport_rect: Rect2) -> bool:
	return anchor_rect_px.size != Vector2.ZERO and anchor_rect_px.intersects(viewport_rect)


## What projecting many boxes with one camera has in common.
class View:
	var _to_camera: Transform3D
	var _near_z: float
	var _ortho: bool
	var _half: Vector2
	var _focal: float

	func _init(cam: Camera3D, vp_size: Vector2, focal: float) -> void:
		_to_camera = cam.global_transform.affine_inverse()
		_near_z = cam.near + NEAR_EPSILON
		_ortho = cam.projection == Camera3D.PROJECTION_ORTHOGONAL
		_half = vp_size * 0.5
		_focal = focal

	## [left, top, right, bottom, smallest depth] in pixels, or empty when the box is empty or not wholly in front of the camera.
	func project(box: AABB) -> PackedFloat32Array:
		if box.size == Vector3.ZERO:
			return PackedFloat32Array()
		var at: Vector3 = _to_camera * box.position
		var x: Vector3 = _to_camera.basis.x * box.size.x
		var y: Vector3 = _to_camera.basis.y * box.size.y
		var z: Vector3 = _to_camera.basis.z * box.size.z
		var from := Vector2(INF, INF)
		var to := Vector2(-INF, -INF)
		var min_depth: float = INF
		for corner: Vector3 in [at, at + x, at + y, at + z, at + x + y, at + x + z, at + y + z, at + x + y + z]:
			var depth: float = -corner.z
			if depth < _near_z:
				return PackedFloat32Array()
			min_depth = minf(min_depth, depth)
			var px: float = _focal if _ortho else _focal / depth
			var point := Vector2(_half.x + corner.x * px, _half.y - corner.y * px)
			from = from.min(point)
			to = to.max(point)
		return PackedFloat32Array([from.x, from.y, to.x, to.y, min_depth])


static func view_of(cam: Camera3D, vp_size: Vector2) -> View:
	return View.new(cam, vp_size, view_focal_px(cam.projection == Camera3D.PROJECTION_ORTHOGONAL, cam.fov, cam.size, cam.keep_aspect == Camera3D.KEEP_HEIGHT, vp_size))


const TEXT_SIZES_KEPT: int = 4000
static var _text_sizes: Dictionary = {} # text -> [font, font size, alignment, size]

## Shaping a text is slow and names rarely change, so the size of each is kept.
static func _text_size(label: Label3D) -> Vector2:
	var kept: Variant = _text_sizes.get(label.text)
	if kept != null and is_same(kept[0], label.font) and kept[1] == label.font_size and kept[2] == label.horizontal_alignment:
		return kept[3]
	var size: Vector2 = label.font.get_multiline_string_size(label.text, label.horizontal_alignment, -1.0, label.font_size)
	if _text_sizes.size() >= TEXT_SIZES_KEPT:
		_text_sizes.clear()
	_text_sizes[label.text] = [label.font, label.font_size, label.horizontal_alignment, size]
	return size


## Measures one label from its area box alone (screen-first: no renderer target). Returns {"unplaced": true} when it cannot
## be placed (box wholly behind the camera, no scale), else {"unplaced": false, "on_screen", "default_center_px" (centered on the
## visible part of the box, just below its bottom edge), "anchor_rect_px" (the box clipped at the near plane, then to the viewport),
## "label_size_px", "px_per_label_unit", "depth"} where depth is the camera-space z every slot of this name is placed at.
## With a [param view], a box wholly in front of the camera is projected directly, which is much faster for many areas.
static func measure(cam: Camera3D, vp_size: Vector2, unit_px: float, label: Label3D, anchor_box: AABB, view: View = null) -> Dictionary:
	if unit_px <= 0.0 or label.pixel_size <= 0.0:
		return {"unplaced": true}
	var full_rect: Rect2
	var depth: float
	var direct := view.project(anchor_box) if view != null else PackedFloat32Array()
	if direct.is_empty():
		var clipped := clip_box_near_plane(cam, anchor_box)
		full_rect = FEAGIUtils.axis_aligned_rect_from_points(clipped["points"])
		depth = clipped["min_depth"]
	else:
		full_rect = Rect2(direct[0], direct[1], direct[2] - direct[0], direct[3] - direct[1])
		depth = direct[4]
	if full_rect.size == Vector2.ZERO:
		return {"unplaced": true}
	var text_px: Vector2 = _text_size(label)
	# Label3D scale grows a fixed-size title on screen too (measured in the render harness), as plates scale their titles.
	var label_scale := label.global_transform.basis.get_scale()
	var size_px: Vector2 = FEAGIUtils.fixed_size_label_glyph_mesh_xy(text_px, label.pixel_size, float(label.outline_size)) * unit_px * Vector2(label_scale.x, label_scale.y)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var vis: Rect2 = full_rect.intersection(vp_rect)
	var on_screen := vis.size.x > 0.0 and vis.size.y > 0.0
	var center := Vector2.ZERO
	if on_screen:
		center = Vector2(vis.get_center().x, vis.end.y + AreaNameLabelLayoutLib.GAP_PX + size_px.y * 0.5)
	else:
		vis = full_rect
	return {
		"unplaced": false,
		"on_screen": on_screen,
		"default_center_px": center,
		"anchor_rect_px": vis,
		"label_size_px": size_px,
		"depth": depth,
		"px_per_label_unit": Vector2(label.pixel_size * unit_px * label_scale.x, label.pixel_size * unit_px * label_scale.y),
	}


## World point a name is drawn at so it projects to [param slot_center_px]. One depth for every slot of the name.
static func name_world_position(cam: Camera3D, slot_center_px: Vector2, depth: float) -> Vector3:
	return cam.project_position(slot_center_px, maxf(depth, cam.near + NEAR_EPSILON))


## Screen size of a plain scene-font text (group labels) at [param pixel_size].
static func measure_text_px(text: String, pixel_size: float, unit_px: float) -> Vector2:
	var text_px: Vector2 = SceneLabel3DLib.scene_font().get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, SceneLabel3DLib.FONT_SIZE)
	return FEAGIUtils.fixed_size_label_glyph_mesh_xy(text_px, pixel_size, float(SceneLabel3DLib.OUTLINE_SIZE)) * unit_px


## Pixels one world unit spans at unit depth: the perspective focal length, or the orthographic scale.
static func view_focal_px(ortho: bool, fov: float, size: float, keep_height: bool, vp_size: Vector2) -> float:
	if ortho:
		return vp_size.y / maxf(size, 0.0001) if keep_height else vp_size.x / maxf(size, 0.0001)
	var vfov: float = SceneLabel3DLib.vertical_fov_degrees(fov, keep_height, vp_size.x / maxf(vp_size.y, 1.0))
	return vp_size.y * 0.5 / tan(deg_to_rad(vfov) * 0.5)


## Conservative in-view test for many areas at once: each area's bounding sphere (centre and radius, world space) against the
## viewport. An area enters the view on touching it and leaves only when it is clear of it by [param leave_margin] px, so an
## area on the edge does not flip each frame. [param in_view] holds the flag per area (1 in view) and is updated in place;
## [param has_title] marks the areas worth testing (the others are forced to 0). Geometry indices that changed state are
## appended to [param entered] and [param left], unless [param reset] is set (flags are rewritten from scratch, no hysteresis).
## [param cam_inverse] is the camera's global transform inverted. A camera inside a sphere counts as in view.
static func update_in_view(cam_inverse: Transform3D, near: float, ortho: bool, focal: float, vp_size: Vector2, centers: PackedVector3Array, radii: PackedFloat32Array, has_title: PackedByteArray, in_view: PackedByteArray, leave_margin: float, reset: bool, entered: Array, left: Array) -> void:
	var n: int = centers.size()
	if n == 0:
		return
	var cs: PackedVector3Array = cam_inverse * centers
	var hx: float = vp_size.x * 0.5
	var hy: float = vp_size.y * 0.5
	for i in range(n):
		if has_title[i] == 0:
			if in_view[i] != 0:
				in_view[i] = 0
			continue
		var c: Vector3 = cs[i]
		var r: float = radii[i]
		var depth: float = -c.z
		var inside: bool
		if not ortho and depth - r <= near + 0.001:
			inside = depth + r > near # the camera is inside or at the sphere: in view unless the sphere is wholly behind
		elif ortho and depth + r < near:
			inside = false
		else:
			var margin: float = leave_margin if (in_view[i] != 0 and not reset) else 0.0
			var sx: float
			var sy: float
			var rp: float
			if ortho:
				sx = hx + c.x * focal
				sy = hy - c.y * focal
				rp = r * focal
			else:
				var inv_d: float = focal / depth
				sx = hx + c.x * inv_d
				sy = hy - c.y * inv_d
				rp = r * focal / (depth - r)
			inside = sx + rp >= -margin and sx - rp <= vp_size.x + margin and sy + rp >= -margin and sy - rp <= vp_size.y + margin
		var was: bool = in_view[i] != 0
		if inside != was:
			in_view[i] = 1 if inside else 0
			if not reset:
				if inside:
					entered.append(i)
				else:
					left.append(i)
