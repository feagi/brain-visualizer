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


## Measures one label from its area box alone (screen-first: no renderer target). Returns {"unplaced": true} when it cannot
## be placed (box wholly behind the camera, no scale), else {"unplaced": false, "on_screen", "default_center_px" (centered on the
## visible part of the box, just below its bottom edge), "anchor_rect_px" (the box clipped at the near plane, then to the viewport),
## "label_size_px", "px_per_label_unit", "depth"} where depth is the camera-space z every slot of this name is placed at.
static func measure(cam: Camera3D, vp_size: Vector2, unit_px: float, label: Label3D, anchor_box: AABB) -> Dictionary:
	if unit_px <= 0.0 or label.pixel_size <= 0.0:
		return {"unplaced": true}
	var clipped := clip_box_near_plane(cam, anchor_box)
	var full_rect := FEAGIUtils.axis_aligned_rect_from_points(clipped["points"])
	if full_rect.size == Vector2.ZERO:
		return {"unplaced": true}
	var text_px: Vector2 = label.font.get_multiline_string_size(label.text, label.horizontal_alignment, -1.0, label.font_size)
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
		"depth": clipped["min_depth"],
		"px_per_label_unit": Vector2(label.pixel_size * unit_px * label_scale.x, label.pixel_size * unit_px * label_scale.y),
	}


## World point a name is drawn at so it projects to [param slot_center_px]. One depth for every slot of the name.
static func name_world_position(cam: Camera3D, slot_center_px: Vector2, depth: float) -> Vector3:
	return cam.project_position(slot_center_px, maxf(depth, cam.near + NEAR_EPSILON))


## Screen size of a plain scene-font text (group labels) at [param pixel_size].
static func measure_text_px(text: String, pixel_size: float, unit_px: float) -> Vector2:
	var text_px: Vector2 = SceneLabel3DLib.scene_font().get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, SceneLabel3DLib.FONT_SIZE)
	return FEAGIUtils.fixed_size_label_glyph_mesh_xy(text_px, pixel_size, float(SceneLabel3DLib.OUTLINE_SIZE)) * unit_px
