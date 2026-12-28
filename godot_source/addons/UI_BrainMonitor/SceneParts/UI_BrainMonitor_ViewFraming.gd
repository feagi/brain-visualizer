extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_ViewFraming
## Where the camera stands: the opening view, standard views, framing what is selected or was just added, and what the mouse turns and zooms around.


const CameraStandardViewLib = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const CameraOrbitLib = preload("res://addons/UI_BrainMonitor/CameraOrbit.gd")

## Startup camera intro configuration and state
@export var enable_startup_camera_intro: bool = true ## If true, plays a brief drop-and-zoom on first scene init
@export var auto_frame_k_height: float = 1.4
@export var auto_frame_k_width: float = 1.5
@export var auto_frame_min_dist: float = 45.0
var opened_at_msec: int = Time.get_ticks_msec() ## The whole brain stays in frame until the first click, scroll or key after this
var startup_intro_animating: bool = false
var startup_intro_center: Vector3 = Vector3.ZERO
var _startup_tween: Tween = null
var _startup_prev_cam_mode: UI_BrainMonitor_PancakeCamera.MODE = UI_BrainMonitor_PancakeCamera.MODE.TANK
var _intro_start_pos: Vector3
var _intro_control_pos: Vector3
var _intro_final_pos: Vector3
var _intro_start_fov: float
var _intro_final_fov: float
var _intro_start_rot: Quaternion
var _intro_target_rot: Quaternion
var last_scene_center: Vector3 = Vector3.ZERO

## Grid floor under everything drawn here. Placed by [method _fit_scene_floor].
var scene_floor: MeshInstance3D = null
var has_auto_framed_once: bool = false


## Focus camera on a cortical area with framing when possible.
func focus_on_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null or _scene._pancake_cam == null:
		return
	var viz := _scene.get_cortical_area_visualization(String(area.cortical_ID))
	if viz != null:
		var volume_aabb := viz.drawn_world_aabb()
		if _scene.scene_bounds.aabb_can_frame_camera(volume_aabb):
			frame_camera_to_aabb(volume_aabb)
			return
		frame_camera_to_aabb(_scene.scene_bounds.aabb_for_cortical_focus(viz))
		return
	if AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID) and not UI_BrainMonitor_CorePlates.is_shown(area):
		return # not in the main view, so there is nothing to go to
	var coords := Vector3(area.coordinates_3D)
	var dims := Vector3(area.dimensions_3D)
	var center_pos := Vector3(coords.x + dims.x * 0.5, coords.y + dims.y * 0.5, -(coords.z + dims.z * 0.5))
	_scene._pancake_cam.teleport_to_look_at_without_changing_angle(center_pos)


func cortical_focus_anchor(viz: Node) -> Vector3:
	if viz is Node3D:
		return (viz as Node3D).global_position
	for child in viz.get_children():
		if child is Node3D:
			return (child as Node3D).global_position
	return Vector3.ZERO


## Focus camera on a brain region with framing when possible.
func focus_on_brain_region(region: BrainRegion) -> void:
	if region == null or _scene._pancake_cam == null:
		return
	var region_frame = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame):
		var aabb: AABB = region_frame.circuit_box()
		aabb.position += region_frame.global_position
		if not _scene.scene_bounds.aabb_can_frame_camera(aabb):
			aabb = _scene.scene_bounds.compute_world_aabb(region_frame)
		if _scene.scene_bounds.aabb_can_frame_camera(aabb):
			_frame_camera_to_aabb_with_padding(aabb, 1.25, 0.0)
			return
		if region_frame is Node3D:
			_scene._pancake_cam.teleport_to_look_at_without_changing_angle((region_frame as Node3D).global_position)
			return
	var members := _scene.scene_bounds.boxes_of_members(region)
	if not members.is_empty():
		_frame_boxes(members)
		return
	var coords := Vector3(region.coordinates_3D)
	_scene._pancake_cam.teleport_to_look_at_without_changing_angle(Vector3(coords.x, coords.y, -coords.z))


## True while the startup camera intro is driving the camera.
func is_startup_intro_running() -> bool:
	return startup_intro_animating


## Applies one of the T, B, F, L, R standard views (see CameraStandardView.gd) to the whole scene.
## [param exact]: straight at that side, also where the front view would look down on rows of circuits.
func apply_standard_view(view_id: int, exact: bool = false) -> void:
	on_camera_standard_view_requested(view_id, exact)


## Plays a brief camera intro that drops from above and gently zooms into the scene
## The camera ends exactly at its current transform, which is assumed to be the intended initial view
func play_startup_camera_intro() -> void:
	if _scene._pancake_cam == null:
		return
	if startup_intro_animating:
		return
	
	# Capture final transform (already positioned and oriented to look at center)
	var final_pos: Vector3 = _scene._pancake_cam.position
	var final_rot: Vector3 = _scene._pancake_cam.rotation
	var final_fov: float = _scene._pancake_cam.fov
	
	# Compute a start transform: slightly higher in Y and farther back along view direction (lowered overall height)
	# Never more than the final distance: from too far away a small circuit is a dot that the turn loses out of the view
	var distance: float = final_pos.distance_to(startup_intro_center)
	var drop_height: float = minf(40.0, distance * 0.17)
	var zoom_back_distance: float = minf(240.0, distance)
	var dir_to_center: Vector3 = (startup_intro_center - final_pos).normalized()
	var start_pos: Vector3 = final_pos - (dir_to_center * zoom_back_distance) + Vector3(0.0, drop_height, 0.0)
	
	# Temporarily lock camera control to animation
	_startup_prev_cam_mode = _scene._pancake_cam.movement_mode
	_scene._pancake_cam.movement_mode = UI_BrainMonitor_PancakeCamera.MODE.ANIMATION
	_scene._pancake_cam.allow_user_control = false
	startup_intro_animating = true
	
	# Apply start transform and widened FOV, keep looking at the center during motion
	_scene._pancake_cam.position = start_pos
	_scene._pancake_cam.look_at(startup_intro_center, Vector3.UP)
	var start_fov: float = clamp(final_fov * 1.25, 20.0, 90.0)
	_scene._pancake_cam.fov = start_fov
	
	# Do not modify final_pos; intro should finish exactly at the framed position
	_intro_start_rot = _scene._pancake_cam.quaternion
	_intro_target_rot = Basis.from_euler(final_rot).get_rotation_quaternion()
	
	# Create tween for smooth curved motion and FOV change (single stage)
	if _startup_tween != null:
		_startup_tween.kill()
	_startup_tween = create_tween()
	_startup_tween.set_trans(Tween.TRANS_SINE)
	_startup_tween.set_ease(Tween.EASE_OUT)
	var duration: float = 3.24 if _scene._monitor_is_root_scene() else 0.9 # a tab was opened to work in it
	
	# Define a quadratic Bézier control point to create a descending curve
	_intro_start_pos = start_pos
	_intro_final_pos = final_pos
	_intro_start_fov = start_fov
	_intro_final_fov = final_fov
	_intro_control_pos = Vector3(
		lerp(start_pos.x, final_pos.x, 0.55),
		lerp(start_pos.y, final_pos.y, 0.25), # keep higher Y early, descend smoothly
		lerp(start_pos.z, final_pos.z, 0.55)
	)
	
	# Drive the animation via a single tweened method from t=0..1
	_startup_tween.tween_method(_update_startup_camera_bezier, 0.0, 1.0, duration)
	
	# Cleanup when finished
	_startup_tween.finished.connect(func():
		startup_intro_animating = false
		_scene._pancake_cam.position = _intro_final_pos
		_scene._pancake_cam.quaternion = _intro_target_rot
		framed_as = _scene._pancake_cam.global_transform
		_scene._pancake_cam.fov = final_fov
		_scene._pancake_cam.movement_mode = _startup_prev_cam_mode
		_scene._pancake_cam.allow_user_control = true
	)


## Circuits and plates can arrive after the first framing. Keeps the whole brain in frame until the user does something.
func refit_opening_view() -> void:
	if not user_has_acted():
		fit_everything()


var framed_as: Transform3D ## Where the camera stood when BV last put everything in frame
var _refit_queued: bool = false
var _settles_until: int = 0
const SETTLE_MSEC: int = 1500 ## Circuits and plates find their places within this after something is added


## Something was added, or the view changed size. Everything stays in frame until the user moves the camera.
func on_area_added_to_brain(_area: AbstractCorticalArea) -> void:
	keep_in_frame() # also when it is inside a circuit, which grows
	_added_since_preview = true


var _previews_open: int = 0
var _view_before_preview: Transform3D
var _was_framed_before_preview: bool = false
var _added_since_preview: bool = false
var _user_moved_since_preview: bool = false


## Call before [param preview] is drawn. It brings itself into view. When it is gone and nothing was added, the user gets back
## the view from before, unless they have moved the camera since.
func return_view_after(preview: Node) -> void:
	if _scene._pancake_cam == null:
		return
	_previews_open += 1
	if _previews_open == 1:
		_view_before_preview = _scene._pancake_cam.global_transform
		_was_framed_before_preview = _view_before_preview.is_equal_approx(framed_as)
		_added_since_preview = false
		_user_moved_since_preview = false
		if not _scene._pancake_cam.camera_user_input.is_connected(_note_user_moving_view):
			_scene._pancake_cam.camera_user_input.connect(_note_user_moving_view)
	preview.tree_exited.connect(func() -> void:
		_previews_open -= 1
		if _previews_open == 0 and is_inside_tree():
			_return_view.call_deferred(), CONNECT_ONE_SHOT) # the compact view and the rows move the camera along first


func _return_view() -> void:
	if not is_inside_tree() or _scene._pancake_cam == null or _previews_open > 0 or _user_moved_since_preview:
		return
	if _added_since_preview: # what is new comes into frame
		framed_as = _scene._pancake_cam.global_transform
		keep_in_frame()
		return
	_scene._pancake_cam.global_transform = _view_before_preview
	if _was_framed_before_preview:
		framed_as = _view_before_preview


## Input over the view can also drag the preview, so only a view that really moves counts. BV moves it as well, without input.
func _note_user_moving_view() -> void:
	if _previews_open == 0 or _user_moved_since_preview:
		return
	var before: Transform3D = _scene._pancake_cam.global_transform
	await get_tree().process_frame
	await get_tree().process_frame
	if is_inside_tree() and _previews_open > 0 and not _scene._pancake_cam.global_transform.is_equal_approx(before):
		_user_moved_since_preview = true


## Nothing is in the circuit yet. What is added from now on comes into frame, until the user moves the camera.
func start_empty() -> void:
	framed_as = _scene._pancake_cam.global_transform
	has_auto_framed_once = true


func keep_in_frame(added := true) -> void:
	if added:
		_settles_until = Time.get_ticks_msec() + SETTLE_MSEC
	if _refit_queued or not has_auto_framed_once or not is_inside_tree():
		return
	_refit_queued = true
	var tree := get_tree() # this view may be out of the tree by the next frame, while its tab moves
	await tree.process_frame
	await tree.process_frame # circuits and plates take their places first
	_refit_queued = false
	if is_inside_tree() and _scene._pancake_cam != null and (startup_intro_animating or _scene._pancake_cam.global_transform.is_equal_approx(framed_as)):
		fit_everything()


func fit_everything() -> void:
	if not has_auto_framed_once or _scene.transforms._manipulation_active or _scene._pancake_cam == null or _scene._isolated_cortical_area != null:
		return
	var own_view: bool = _scene._is_circuit_view() or _scene._brain_region_visualizations_by_ID.is_empty()
	if not own_view and not _scene.circuit_boxes.arranged():
		return
	var fov_now: float = _scene._pancake_cam.fov
	if startup_intro_animating:
		_scene._pancake_cam.fov = _intro_final_fov
	var view := fit_own_view() if own_view else fit_brain_with_names()
	_scene._pancake_cam.fov = fov_now
	if startup_intro_animating:
		_intro_final_pos = view.origin
		_intro_target_rot = view.basis.get_rotation_quaternion()
	else:
		_scene._pancake_cam.global_transform = view
		framed_as = _scene._pancake_cam.global_transform


## No _input() here: with one, this view would get every key before UIManager does.
func user_has_acted() -> bool:
	return BV.UI.last_user_action_msec > opened_at_msec # the click that opened this view can be in the same millisecond


## Updates camera along a quadratic Bézier curve and eases FOV
func _update_startup_camera_bezier(t: float) -> void:
	# Quadratic Bézier interpolation
	var a: Vector3 = _intro_start_pos.lerp(_intro_control_pos, t)
	var b: Vector3 = _intro_control_pos.lerp(_intro_final_pos, t)
	var bezier_pos: Vector3 = a.lerp(b, t)
	_scene._pancake_cam.position = bezier_pos
	# Turn toward the framed view
	_scene._pancake_cam.quaternion = _intro_start_rot.slerp(_intro_target_rot, t)
	# Smooth FOV easing in sync
	_scene._pancake_cam.fov = lerp(_intro_start_fov, _intro_final_fov, t)


## Computes scene bounds and positions camera so all objects fit in view with sensible padding
func auto_frame_camera_to_objects() -> void:
	await _frame_objects()
	if is_inside_tree():
		_scene.transforms.slide_handles_into_view()


func _frame_objects() -> void:
	# Ensure transforms are current
	await get_tree().process_frame
	await get_tree().process_frame
	# Primary: world-space bounds of cortical meshes and brain region plates ([_compute_scene_aabb]).
	# FEAGI cache coords ([_compute_cortical_data_aabb]) reflect genome/load positions and miss
	# on-plate layout; using them first made R reset look like "before regions" or wrong zoom.
	var aabb := _scene.scene_bounds.compute_scene_aabb()
	# Always include any active previews so framing contains in-progress placements
	var previews_aabb := _scene.scene_bounds.compute_previews_aabb()
	if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
		aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
	if aabb.size == Vector3.ZERO:
		# Meshes not ready yet: combine FEAGI-derived cortical bounds with region frame world AABBs
		var cortical_aabb := _scene.scene_bounds.compute_cortical_data_aabb()
		var regions_aabb := _scene.scene_bounds.compute_brain_region_frames_aabb()
		if cortical_aabb.size != Vector3.ZERO or !cortical_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = cortical_aabb
		if regions_aabb.size != Vector3.ZERO or !regions_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = regions_aabb if aabb.size == Vector3.ZERO else aabb.merge(regions_aabb)
		if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
	# Retry a few frames until bounds become valid (meshes may instantiate after load)
	var tries := 0
	while (aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01) and tries < 8:
		await get_tree().process_frame
		aabb = _scene.scene_bounds.compute_scene_aabb()
		if previews_aabb.size != Vector3.ZERO or !previews_aabb.position.is_equal_approx(Vector3.ZERO):
			aabb = previews_aabb if aabb.size == Vector3.ZERO else aabb.merge(previews_aabb)
		tries += 1
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		# Fallback to legacy heuristic using FEAGI coordinates
		if _scene._representing_region and _scene._representing_region.contained_cortical_areas.size() > 0:
			var center_pos := Vector3.ZERO
			for area in _scene._representing_region.contained_cortical_areas:
				center_pos += Vector3(area.coordinates_3D)
			center_pos /= _scene._representing_region.contained_cortical_areas.size()
			last_scene_center = center_pos
			var legacy_cam := center_pos + Vector3(0, 50, 100)
			_scene._pancake_cam.global_position = legacy_cam
			_scene._pancake_cam.look_at(center_pos, Vector3.UP)
			_scene._pancake_cam.current = true
			_scene._pancake_cam.near = 0.05
			has_auto_framed_once = true
		return
	var center := aabb.position + (aabb.size / 2.0)
	last_scene_center = center
	# Choose a straight-on view along +Z, level (no pitch), so we face the circuit
	var up := Vector3.UP
	var dir_hint := Vector3(0, 0, 1) # camera behind +Z looking toward -Z at center
	# Compute FOVs (guard bad/zero FOV)
	var fov_used: float = _scene._pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _scene._pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	if _scene.circuit_boxes.arranged() and not _scene._brain_region_visualizations_by_ID.is_empty():
		# Circuits stand in rows on one floor: look down at them a little, from the left.
		_scene._pancake_cam.global_transform = fit_brain_with_names()
		framed_as = _scene._pancake_cam.global_transform
		_scene._pancake_cam.current = true
		has_auto_framed_once = true
		return
	if _scene._is_circuit_view() or (_scene._isolated_cortical_area == null and _scene._brain_region_visualizations_by_ID.is_empty()):
		_scene._pancake_cam.global_transform = fit_own_view()
		framed_as = _scene._pancake_cam.global_transform
		_scene._pancake_cam.current = true
		has_auto_framed_once = true
		return
	# Compute distance with balanced padding and depth accommodation.
	var distance: float = _compute_frame_distance_for_aabb(aabb, vfov_rad, hfov_rad)
	# Set camera position and orientation (level, centered in Y)
	var cam_pos := center + (dir_hint * distance)
	cam_pos.y = center.y
	_scene._pancake_cam.global_position = cam_pos
	_scene._pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)
	_scene._pancake_cam.current = true
	_scene._pancake_cam.near = 0.05
	framed_as = _scene._pancake_cam.global_transform
	_framed_too_early = _scene._monitor_is_root_scene() and not _scene.circuit_boxes.arranged()
	has_auto_framed_once = true


## Frames the camera to show the entire AABB with appropriate distance
func frame_camera_to_aabb(aabb: AABB) -> void:
	frame_camera_to_aabb_with_plane(aabb, &"xy")


## Frames the camera to show the AABB from a selected world plane.
## plane_name values:
## - "xy": camera normal to XY plane (along +/-Z)
## - "xz": camera normal to XZ plane (along +/-Y)
## - "yz": camera normal to YZ plane (along +/-X)
func frame_camera_to_aabb_with_plane(aabb: AABB, plane_name: StringName) -> void:
	if _scene._pancake_cam == null:
		return
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		# Invalid AABB - cannot frame, caller should handle fallback
		return
	var center := aabb.position + (aabb.size / 2.0)
	var view_dir := _resolve_view_direction_for_plane(center, plane_name)
	var up := _resolve_up_for_plane(plane_name)
	_place_camera_for_frame(aabb, center, view_dir, up)


## Places the camera on [param view_dir] from the volume center, looking back at that center.
func _place_camera_for_frame(aabb: AABB, center: Vector3, view_dir: Vector3, up: Vector3) -> void:
	# Compute FOVs (guard bad/zero FOV)
	var fov_used: float = _scene._pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _scene._pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	# Compute distance with balanced padding and depth accommodation.
	var distance: float = compute_frame_distance_for_aabb_from_orientation(aabb, vfov_rad, hfov_rad, view_dir, up)
	# Set camera position and orientation.
	var cam_pos := center + (view_dir * distance)
	_scene._pancake_cam.global_position = cam_pos
	_scene._pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)


## Frame the camera to an AABB with explicit padding controls.
func _frame_camera_to_aabb_with_padding(aabb: AABB, padding_factor: float, depth_padding_factor: float) -> void:
	_frame_camera_to_aabb_with_padding_and_plane(aabb, padding_factor, depth_padding_factor, &"xy")


## Frame the camera to an AABB with explicit padding controls and plane orientation.
func _frame_camera_to_aabb_with_padding_and_plane(
	aabb: AABB,
	padding_factor: float,
	depth_padding_factor: float,
	plane_name: StringName
) -> void:
	if _scene._pancake_cam == null:
		return
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center := aabb.position + (aabb.size / 2.0)
	var view_dir := _resolve_view_direction_for_plane(center, plane_name)
	var up := _resolve_up_for_plane(plane_name)
	var fov_used: float = _scene._pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _scene._pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	var extents := aabb.size * 0.5
	var right := up.cross(-view_dir).normalized()
	var half_w := max(0.01, extents.dot(Vector3(abs(right.x), abs(right.y), abs(right.z))))
	var half_h := max(0.01, extents.dot(Vector3(abs(up.x), abs(up.y), abs(up.z))))
	var half_d := max(0.01, extents.dot(Vector3(abs(view_dir.x), abs(view_dir.y), abs(view_dir.z))))
	var dist_by_h: float = half_h / max(0.001, tan(vfov_rad * 0.5))
	var dist_by_w: float = half_w / max(0.001, tan(hfov_rad * 0.5))
	var beyond_face: float = max(dist_by_h, dist_by_w) * padding_factor
	beyond_face += half_d * depth_padding_factor
	beyond_face = max(beyond_face, auto_frame_min_dist * 0.5)
	var distance: float = frame_distance_from_center(beyond_face, half_d)
	var cam_pos := center + (view_dir * distance)
	_scene._pancake_cam.global_position = cam_pos
	_scene._pancake_cam.look_at(Vector3(center.x, center.y, center.z), up)


## Distance from the volume center to the camera.
## [param beyond_face] is measured from the surface that faces the camera, not from the midpoint.
static func frame_distance_from_center(beyond_face: float, half_depth: float) -> float:
	return max(half_depth, 0.0) + max(beyond_face, 0.0)


## Compute framing distance with balanced padding and depth.
func _compute_frame_distance_for_aabb(aabb: AABB, vfov_rad: float, hfov_rad: float) -> float:
	return compute_frame_distance_for_aabb_from_orientation(aabb, vfov_rad, hfov_rad, Vector3(0, 0, 1), Vector3.UP)


func compute_frame_distance_for_aabb_from_orientation(
	aabb: AABB,
	vfov_rad: float,
	hfov_rad: float,
	view_dir: Vector3,
	up: Vector3
) -> float:
	var extents := aabb.size * 0.5
	var right := up.cross(-view_dir).normalized()
	var half_w := max(0.01, extents.dot(Vector3(abs(right.x), abs(right.y), abs(right.z))))
	var half_h := max(0.01, extents.dot(Vector3(abs(up.x), abs(up.y), abs(up.z))))
	var half_d := max(0.01, extents.dot(Vector3(abs(view_dir.x), abs(view_dir.y), abs(view_dir.z))))
	var dist_by_h: float = half_h / max(0.001, tan(vfov_rad * 0.5))
	var dist_by_w: float = half_w / max(0.001, tan(hfov_rad * 0.5))
	# Fit the face that points at the camera. That gap starts at the surface.
	var beyond_face: float = max(auto_frame_k_height * dist_by_h, auto_frame_k_width * dist_by_w)
	beyond_face = max(beyond_face, auto_frame_min_dist * 0.5)
	return frame_distance_from_center(beyond_face, half_d)


func _resolve_up_for_plane(plane_name: StringName) -> Vector3:
	match plane_name:
		&"xz":
			# FEAGI +Z maps to Godot -Z; keep FEAGI +Z at the top of screen in top view.
			return Vector3(0, 0, -1)
		&"yz":
			return Vector3.UP
		_:
			return Vector3.UP


func _resolve_view_direction_for_plane(center: Vector3, plane_name: StringName) -> Vector3:
	var to_camera := _scene._pancake_cam.global_position - center
	match plane_name:
		&"xz":
			return Vector3(0, signf(to_camera.y), 0) if abs(to_camera.y) > 0.001 else Vector3(0, 1, 0)
		&"yz":
			return Vector3(signf(to_camera.x), 0, 0) if abs(to_camera.x) > 0.001 else Vector3(1, 0, 0)
		_:
			return Vector3(0, 0, signf(to_camera.z)) if abs(to_camera.z) > 0.001 else Vector3(0, 0, 1)


## Keeps the floor under the lowest area or plate. Runs with the name layout, so only after something moved and the camera is still.
func fit_scene_floor() -> void:
	if scene_floor == null:
		return
	var bounds := AABB()
	var have: bool = false
	for viz in _scene.area_names._geo_vizs:
		if viz == null or not is_instance_valid(viz):
			continue
		var box: AABB = viz.get_volume_world_aabb()
		bounds = bounds.merge(box) if have else box
		have = true
	for region_viz in _scene.area_names._titled_plates():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_circuit_base_world_aabb"):
			var base_box: AABB = region_viz.get_circuit_base_world_aabb()
			if base_box.size != Vector3.ZERO:
				bounds = bounds.merge(base_box) if have else base_box
				have = true
	scene_floor.visible = have
	if have:
		UI_BrainMonitor_3DScene.SceneStyle.fit_floor(scene_floor, bounds)


## Group labels sit a touch quieter than names: the same font, size and depth policy, light gray instead of white.
## Opening view of the root scene while circuits are shown with their insides.
const VIEW_FILL: float = 0.88

## Height of the bars over the top of the view.
const VIEW_TOP_GAP_PX: float = 12.0

## Room for the names under the front row.
const VIEW_BOTTOM_MARGIN_PX: float = 90.0

## A circuit's own view: room under it for the names of the lowest areas, and smaller names, as every area has one.
const OWN_VIEW_BOTTOM_MARGIN_PX: float = 40.0

## The least a circuit's own view takes in, in neurons.
const SMALLEST_VIEW: float = 10.0
const BOXED_VIEW_ANGLES := Vector3(-0.5, -0.26, 0.0)


## Home frames the whole brain from the front. T, B, F, L, and R are the fixed side views.
func on_user_camera_reset_requested() -> void:
	_drop_quick_menu()
	frame_all()


## It stands beside what was clicked, which is elsewhere in the new view.
func _drop_quick_menu() -> void:
	if BV.WM != null and QuickCorticalMenu.WINDOW_NAME in BV.WM.loaded_windows:
		BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)


func frame_all() -> void:
	await auto_frame_camera_to_objects()


## Is the middle of [param viz] somewhere the user can see it, below the top bar?
func shows_area(viz: UI_BrainMonitor_CorticalArea) -> bool:
	var middle: Vector3 = viz.get_volume_world_aabb().get_center()
	return not _scene._pancake_cam.is_position_behind(middle) \
		and _scene._pancake_cam.get_viewport().get_visible_rect().grow_side(SIDE_TOP, -_covered_by_top_bar()).has_point(_scene._pancake_cam.unproject_position(middle))


## T, B, F, L, and R frame the brain from a fixed side. Home remains the front reset.
func on_camera_standard_view_requested(view_id: int, exact: bool = false) -> void:
	if _scene._pancake_cam == null:
		return
	if _scene.transforms._manipulation_dragging or _scene.box_session._box_select.is_active():
		return
	var orient: Dictionary = CameraStandardViewLib.orientation(view_id)
	if orient.is_empty():
		push_error("Brain Monitor camera view %d has no orientation" % view_id)
		return
	var boxes := _scene.scene_bounds.selected_boxes()
	if boxes.is_empty():
		boxes = _scene.scene_bounds.boxes_in_view()
	if boxes.is_empty():
		return
	_drop_quick_menu()
	boxes = _with_surroundings(boxes)
	var basis := Basis.looking_at(-(orient[&"view_dir"] as Vector3), orient[&"up"])
	if view_id == CameraStandardViewLib.VIEW.FRONT and not exact:
		var whole: AABB = boxes.reduce(func(all: AABB, box: AABB) -> AABB: return all.merge(box))
		if whole.size.z > whole.size.y: # rows behind one another: look down on them, or the first hides the rest
			basis = Basis.from_euler(Vector3(BOXED_VIEW_ANGLES.x, 0.0, 0.0))
	_scene._pancake_cam.global_transform = _clear_of_boxes(_fit_view(boxes, basis, (OWN_VIEW_BOTTOM_MARGIN_PX if _scene._is_circuit_view() else VIEW_BOTTOM_MARGIN_PX) * BV.UI.theming.loaded_theme_scale.y))
	_scene.area_names._update_all_cortical_area_label_positions_to_camera_edge()


## World point under the cursor, for grab-and-drag panning. Empty-handed when nothing is hit.
func resolve_pan_point(screen_pos: Vector2) -> Dictionary:
	if _scene._pancake_cam == null or _scene._world_3D == null:
		return {&"found": false}
	var ray := PhysicsRayQueryParameters3D.new()
	ray.from = _scene._pancake_cam.project_ray_origin(screen_pos)
	ray.to = ray.from + _scene._pancake_cam.project_ray_normal(screen_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH
	ray.collision_mask = 0x7FFFFFFF
	ray.collide_with_areas = true
	ray.collide_with_bodies = true
	var hit: Dictionary = _scene.scene_pointer.raycast_first_cortical_renderer_hit(_scene._world_3D.direct_space_state, ray)
	if hit.has(&"position"):
		return {&"found": true, &"position": hit[&"position"] as Vector3}
	return {&"found": false}


## What zooming goes by: the distance to the thing under the cursor, or to the nearest one in front when the cursor is on
## nothing, and the size of the circuit (in a circuit's own view: of all of it) so that the steps get finer close to it.
func resolve_zoom_target(screen_pos: Vector2) -> Dictionary:
	if _scene._pancake_cam == null:
		return {&"found": false}
	var eye: Vector3 = _scene._pancake_cam.global_position
	var forward: Vector3 = -_scene._pancake_cam.global_transform.basis.z.normalized()
	var boxes: Array[AABB] = _scene.scene_bounds.scene_boxes() if not _scene._is_circuit_view() else ([] as Array[AABB])
	if boxes.is_empty():
		boxes = _scene.scene_bounds.boxes_in_view()
	var whole := AABB()
	var nearest: float = INF
	var size: float = 0.0
	for box in boxes:
		whole = box if whole.size == Vector3.ZERO else whole.merge(box)
		var closest: Vector3 = eye.clamp(box.position, box.end)
		if (closest - eye).dot(forward) >= 0.0 and eye.distance_to(closest) < nearest:
			nearest = eye.distance_to(closest)
			size = box.get_longest_axis_size()
	if _scene._is_circuit_view():
		size = whole.get_longest_axis_size()
	# Anything that is there counts, also an area inside a circuit that is only drawn as part of it.
	var ray := PhysicsRayQueryParameters3D.create(_scene._pancake_cam.project_ray_origin(screen_pos), _scene._pancake_cam.project_ray_origin(screen_pos) + _scene._pancake_cam.project_ray_normal(screen_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	ray.collide_with_areas = true
	var hit: Dictionary = _scene._world_3D.direct_space_state.intersect_ray(ray) if _scene._world_3D != null else {}
	if not hit.is_empty():
		var depth: float = ((hit[&"position"] as Vector3) - eye).dot(forward)
		if depth > 0.001:
			return {&"found": true, &"distance": depth, &"size": maxf(size, 1.0), &"under_pointer": true}
	if nearest == INF or nearest < 0.001: # nothing in front, or inside a box: the camera's own way of telling
		return {&"found": false}
	return {&"found": true, &"distance": nearest, &"size": size}


## Orbit pivot for the camera, chosen when an orbit drag starts. See [method CameraOrbitLib.choose_pivot] for the order.
## The isolated inspect view always revolves around that one area.
func resolve_orbit_pivot() -> Dictionary:
	if _scene.is_isolated_cortical_inspect():
		return UI_BrainMonitor_3DScene.IsolatedAreaInspectLib.pivot_for_area(_scene.scene_bounds.isolated_area_world_aabb())
	var center_hit: Dictionary = {}
	if _scene._pancake_cam != null and _scene._world_3D != null:
		var screen_center: Vector2 = Vector2((_scene.get_node("SubViewport") as SubViewport).size) * 0.5
		var ray := PhysicsRayQueryParameters3D.new()
		ray.from = _scene._pancake_cam.project_ray_origin(screen_center)
		ray.to = ray.from + _scene._pancake_cam.project_ray_normal(screen_center) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH
		ray.collision_mask = 0x7FFFFFFF
		ray.collide_with_areas = true
		ray.collide_with_bodies = true
		center_hit = _scene.scene_pointer.raycast_first_cortical_renderer_hit(_scene._world_3D.direct_space_state, ray)
	return CameraOrbitLib.choose_pivot(_scene.scene_bounds.compute_selected_areas_aabb(), center_hit, _scene.scene_bounds.compute_scene_aabb())


func focus_plane_from_held_number_keys() -> StringName:
	if Input.is_physical_key_pressed(KEY_1):
		return &"xy"
	if Input.is_physical_key_pressed(KEY_2):
		return &"xz"
	if Input.is_physical_key_pressed(KEY_3):
		return &"yz"
	return &""


## How far the top bar reaches into this view, with a small gap.
func _covered_by_top_bar() -> float:
	var bar: Control = BV.UI.top_bar
	if bar == null or not bar.is_visible_in_tree():
		return 0.0
	return clampf(bar.get_global_rect().end.y - _scene.global_position.y + VIEW_TOP_GAP_PX, 0.0, _scene.size.y * 0.4)


## Camera placement for a circuit's own view: straight on unless told otherwise, as close as everything in it allows.
func fit_own_view(basis: Basis = Basis.IDENTITY) -> Transform3D:
	var boxes := _scene.scene_bounds.boxes_in_view()
	if boxes.is_empty():
		return _scene._pancake_cam.global_transform
	var whole: AABB = boxes.reduce(func(all: AABB, box: AABB) -> AABB: return all.merge(box))
	var side: float = whole.get_longest_axis_size()
	if side < SMALLEST_VIEW: # a first area of one neuron would fill the whole view
		boxes.append(whole.grow((SMALLEST_VIEW - side) * 0.5))
	return _fit_view(boxes, basis, OWN_VIEW_BOTTOM_MARGIN_PX * BV.UI.theming.loaded_theme_scale.y)


## Brings everything selected into frame, seen from where the camera looks now. Returns false when nothing selected is drawn here.
func frame_selected() -> bool:
	var boxes := _scene.scene_bounds.selected_boxes()
	if boxes.is_empty() or _scene._pancake_cam == null:
		return false
	_frame_boxes(_with_surroundings(boxes))
	return true


## One small area would fill the view with a plain square. Some of what stands around it is shown too.
func _with_surroundings(boxes: Array[AABB]) -> Array[AABB]:
	var whole: AABB = boxes.reduce(func(all: AABB, box: AABB) -> AABB: return all.merge(box))
	var side: float = whole.get_longest_axis_size()
	if side >= SMALLEST_VIEW:
		return boxes
	var wider: Array[AABB] = [whole.grow((SMALLEST_VIEW - side) * 0.5)]
	return wider


func _frame_boxes(boxes: Array[AABB]) -> void:
	_scene._pancake_cam.global_transform = _clear_of_boxes(_fit_view(boxes, _scene._pancake_cam.global_basis.orthonormalized(), OWN_VIEW_BOTTOM_MARGIN_PX * BV.UI.theming.loaded_theme_scale.y))


## Something else can stand where the camera would. It backs up until it is outside, so nobody ends up inside an area.
func _clear_of_boxes(view: Transform3D) -> Transform3D:
	var boxes: Array[AABB] = []
	for viz in _scene._all_cortical_visualizations():
		if viz != null and is_instance_valid(viz) and viz.drawn_world_aabb().size != Vector3.ZERO:
			boxes.append(viz.drawn_world_aabb().grow(1.0))
	boxes.append_array(_scene.scene_bounds.core_plate_boxes())
	for _attempt in 200:
		var inside: Array[AABB] = boxes.filter(func(box: AABB) -> bool: return box.has_point(view.origin))
		if inside.is_empty():
			break
		view.origin += view.basis.z * maxf(inside[0].get_shortest_axis_size() * 0.25, 0.5)
	return view


## Camera placement for the whole brain. Names keep their size on screen and make way for each other downwards, so how much
## room they need below the brain is only known from where they end up.
func fit_brain_with_names() -> Transform3D:
	var boxes := _scene.scene_bounds.scene_boxes() if not _scene.io_plates.io_plate_pairs.is_empty() else _scene.scene_bounds.boxes_in_view() # no plates: inputs and outputs stand by themselves
	boxes.append_array(_scene.scene_bounds.core_plate_boxes())
	var previews := _scene.scene_bounds.compute_previews_aabb()
	if previews.size != Vector3.ZERO:
		boxes.append(previews)
	var basis := Basis.from_euler(BOXED_VIEW_ANGLES)
	var before: Transform3D = _scene._pancake_cam.global_transform
	var height: float = _scene._pancake_cam.get_viewport().get_visible_rect().size.y
	var margin: float = VIEW_BOTTOM_MARGIN_PX * BV.UI.theming.loaded_theme_scale.y
	var view := _fit_view(boxes, basis, margin)
	for _attempt in 5:
		_scene._pancake_cam.global_transform = view
		_scene.area_names._apply_region_title_pixel_size(_scene.area_names._title_pixel_size_matching_top_bar(_scene._pancake_cam.get_viewport()) * UI_BrainMonitor_3DScene.SceneLabel3DLib.REGION_TITLE_SCALE, 0.0) # exact, so the same brain always gets the same view
		_scene.area_names._separate_region_titles()
		var lowest: float = 0.0
		for plate in _scene.area_names._titled_plates():
			if plate != null and is_instance_valid(plate):
				lowest = maxf(lowest, plate.get_region_title_screen_rect(_scene._pancake_cam).end.y)
		if lowest <= height or margin >= height * 0.4:
			break
		margin = minf(margin + lowest - height + 2.0, height * 0.4)
		view = _fit_view(boxes, basis, margin)
	_scene._pancake_cam.global_transform = before
	return view


## Camera placement that just fits all [param boxes] when looking along [param basis].
func _fit_view(boxes: Array[AABB], basis: Basis, bottom_margin_px: float) -> Transform3D:
	var corners := PackedVector3Array()
	for box in boxes:
		for corner in 8:
			corners.append(box.get_endpoint(corner) * basis) # into the camera's axes
	var size: Vector2 = _scene._pancake_cam.get_viewport().get_visible_rect().size
	var tan_v: float = tan(deg_to_rad(_scene._pancake_cam.fov) * 0.5) * VIEW_FILL
	var tan_h: float = tan_v * size.x / maxf(size.y, 1.0)
	var tan_low: float = tan_v - 2.0 * tan(deg_to_rad(_scene._pancake_cam.fov) * 0.5) * bottom_margin_px / maxf(size.y, 1.0)
	var tan_top: float = minf(tan_v, tan(deg_to_rad(_scene._pancake_cam.fov) * 0.5) * (1.0 - 2.0 * _covered_by_top_bar() / maxf(size.y, 1.0)))
	# Each corner bounds the camera's place on both sides, per axis. The two bounds meet at the closest place that fits.
	var left: float = -INF
	var right: float = -INF
	var low: float = -INF
	var high: float = -INF
	for c in corners:
		left = maxf(left, c.z - c.x / tan_h)
		right = maxf(right, c.z + c.x / tan_h)
		low = maxf(low, c.z - c.y / tan_low)
		high = maxf(high, c.z + c.y / tan_top)
	var both: float = (low * tan_low + high * tan_top) / (tan_low + tan_top)
	var away: float = maxf((left + right) * 0.5, both)
	# With depth to spare, the slack is shared between top and bottom.
	var y: float = ((high - away) * tan_top - (low - away) * tan_low) * 0.5
	var place := Vector3((right - left) * 0.5 * tan_h, y, away)
	return Transform3D(basis, basis * place)


var _clip_boxes: Array[AABB] = []
var clip_boxes_until: int = 0


## Depth is stored with limited precision. Clipping just in front of the nearest thing keeps far surfaces from flickering
## through each other, and clipping behind the farthest keeps a large brain whole.
func fit_clip_planes() -> void:
	var nearest: float = INF
	var farthest: float = 0.0
	var eye: Vector3 = _scene._pancake_cam.global_position
	if _clip_boxes.is_empty() or Time.get_ticks_msec() > clip_boxes_until:
		clip_boxes_until = Time.get_ticks_msec() + 500
		_clip_boxes = _scene.scene_bounds.scene_boxes()
		if not _scene._monitor_is_root_scene():
			var content: AABB = _scene.area_names.rough_bounds()
			_clip_boxes.append(content if content.size != Vector3.ZERO else _scene.scene_bounds.get_content_world_aabb())
	for box in _clip_boxes:
		nearest = minf(nearest, _scene.preview_placement.distance_point_to_aabb(eye, box))
		farthest = maxf(farthest, eye.distance_to(box.get_center()) + box.size.length() * 0.5)
	_scene._pancake_cam.set_cull_mask_value(UI_BrainMonitor_3DScene.SceneStyle.GROUND_LAYER, scene_floor == null or eye.y >= scene_floor.global_position.y)
	nearest *= 0.2
	if scene_floor != null and scene_floor.visible: # the floor in front of the camera is not cut off either
		nearest = minf(nearest, absf(eye.y - scene_floor.global_position.y) * 0.6)
	_scene._pancake_cam.near = clampf(nearest, 0.05, 50.0) if nearest != INF else 0.05
	_scene._pancake_cam.far = maxf(4000.0, farthest * 3.0)


var _framed_too_early: bool = false ## Everything was put in frame before the circuits had their places

func on_circuits_arranged() -> void:
	_scene.io_plates.place_circuit_io()
	_scene.io_plates.queue_io_homes() # an area may have moved to another circuit
	_scene.upkeep.drop_moved_out()
	refit_opening_view()
	if _framed_too_early or Time.get_ticks_msec() < _settles_until: # not after a drag: the view would jump under the user's hand
		_framed_too_early = false
		keep_in_frame(false)
	_scene.area_names._mark_name_geometry_membership_changed()
	_scene.lines.refresh_connection_lines()


const SHEET_VIEW_ANGLES: Array[Vector3] = [Vector3(-0.2, -1.0, 0.0), Vector3(-0.9, 0.0, 0.0), Vector3.ZERO] ## Level on X, Y, Z


## Brings a whole circuit back into its own view, once everything stands where it belongs. [param axis]: X, Y or Z, the one
## it is level on. The camera looks at the sheet from its face, not its edge.
func show_whole_circuit(axis: int) -> void:
	if not _scene._is_circuit_view() or _scene._pancake_cam == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_inside_tree() and not startup_intro_animating:
		_scene._pancake_cam.global_transform = fit_own_view(Basis.from_euler(SHEET_VIEW_ANGLES[axis]))


func on_view_compacted() -> void:
	if _scene._monitor_is_root_scene():
		_scene.circuit_boxes.request_arrange() # circuits stand behind the loose areas
	else:
		refit_opening_view()
		if _scene._pancake_cam != null and _scene._pancake_cam.global_transform.is_equal_approx(framed_as):
			keep_in_frame(false) # it has only now placed what was added
		else:
			_look_for_lost_view.call_deferred()
	_scene.area_names._mark_name_geometry_membership_changed()
	_scene.lines.refresh_connection_lines()


## The first connection to something outside brings a plate, and the circuit's areas move next to it: [param moved_by] in the
## world. The view goes along, and shows everything again if the user has not moved the camera.
func on_plates_changed(moved_by: Vector3) -> void:
	if _scene._pancake_cam == null or startup_intro_animating:
		return
	if _scene._pancake_cam.global_transform.is_equal_approx(framed_as):
		keep_in_frame()
	else:
		_scene._pancake_cam.global_position += moved_by


## Areas moved out of sight, for example because Compact was switched while the camera was elsewhere: show them again.
func _look_for_lost_view() -> void:
	if _scene._pancake_cam == null or not is_inside_tree() or _refit_queued: # everything comes into frame anyway
		return
	var boxes := _scene.scene_bounds.boxes_in_view()
	if not boxes.is_empty() and not boxes.any(func(box: AABB) -> bool: return is_in_view(box.get_center())):
		_scene._pancake_cam.global_transform = fit_own_view()


## Call before a position that was typed changes. An area that leaves the picture by it is brought back, with all the others.
func show_after_move(area: AbstractCorticalArea) -> void:
	if not _is_in_picture(place_of(area)):
		return
	await area.coordinates_3D_updated
	if not is_inside_tree():
		return
	for frame in 6: # Compact places it first
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if _scene._pancake_cam != null and place_of(area) != Vector3.INF and not _is_in_picture(place_of(area)):
		_frame_boxes(_scene.scene_bounds.boxes_in_view())


func is_in_view(point: Vector3) -> bool:
	return _scene._pancake_cam != null and _scene._pancake_cam.is_position_in_frustum(point)


func shift_camera(by: Vector3) -> void:
	if _scene._pancake_cam != null:
		_scene._pancake_cam.global_position += by


## The one selected area, when it is in the picture.
func area_looked_at() -> AbstractCorticalArea:
	var selected: Array[AbstractCorticalArea] = BV.UI.selection_system.get_highlighted_cortical_areas()
	return selected[0] if selected.size() == 1 and _is_in_picture(place_of(selected[0])) else null


func place_of(area: AbstractCorticalArea) -> Vector3:
	var place: Vector3 = _scene.lines.mapping_center_of(area.cortical_ID, {}) if area != null else Vector3.ZERO
	return place if place != Vector3.ZERO else Vector3.INF # zero: not drawn here


func _is_in_picture(place: Vector3) -> bool:
	return place.is_finite() and _scene._pancake_cam != null and _scene._pancake_cam.is_position_in_frustum(place)


const RELOAD_SETTLE_SEC: float = 1.0

## The brain is loaded again, and rows and plates are laid out afresh. A circuit tab with nothing
## in the picture after that shows its contents. Never moves a view that still has something in it: this also runs after a circuit is moved.
func refill_emptied_view() -> void:
	if not has_auto_framed_once or not is_inside_tree() or not _scene._is_circuit_view():
		return
	await get_tree().create_timer(RELOAD_SETTLE_SEC).timeout
	if not is_inside_tree() or _scene.transforms._manipulation_active or startup_intro_animating:
		return
	if not _places_of_areas().is_empty() and not _shows_an_area():
		fit_everything()


func _shows_an_area() -> bool:
	return _places_of_areas().values().any(_is_in_picture)


func _places_of_areas() -> Dictionary:
	var places: Dictionary = {}
	var cache: Dictionary = {}
	for viz in _scene._all_cortical_visualizations():
		if is_instance_valid(viz) and viz.cortical_area != null:
			var place: Vector3 = _scene.lines.mapping_center_of(viz.cortical_area.cortical_ID, cache)
			if place != Vector3.ZERO: # not drawn
				places[viz.cortical_area.cortical_ID] = place
	return places


## BV gave [param area] another place, so the camera goes along. Otherwise the user would look at an empty floor.
func follow_area(area: AbstractCorticalArea, stood_at: Vector3) -> void:
	if area == null:
		return
	for frame in 4: # the rest takes its place as well
		await get_tree().process_frame
		if not is_inside_tree():
			return
	var now: Vector3 = place_of(area)
	if now.is_finite() and not _is_in_picture(now) and not _scene.transforms._manipulation_active:
		_scene._pancake_cam.global_position += now - stood_at
