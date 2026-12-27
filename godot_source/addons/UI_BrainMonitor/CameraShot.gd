extends Node
## Camera service for the Brain Monitor views.
## One entry point to find the view of any circuit, frame a target, fit a picture pose, orbit, and play camera paths.
## One player, one playback at a time. The Camera Animations window and the assistant both play through it.

const CameraOrbitLib = preload("res://addons/UI_BrainMonitor/CameraOrbit.gd")
const CameraStandardViewLib = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")

const SOURCE_WINDOW: StringName = &"window"
const SOURCE_ASSISTANT: StringName = &"assistant"

const REASON_STOP: StringName = &"stop"
const REASON_USER_INPUT: StringName = &"user_input"
const REASON_VIEW_CLOSED: StringName = &"view_closed"
const REASON_BRAIN_REPLACED: StringName = &"brain_replaced"
const REASON_REPLACED: StringName = &"replaced"
const REASON_FRAMED: StringName = &"framed"
const REASON_WINDOW_PAUSE: StringName = &"window_pause"
const REASON_WINDOW_CLOSE: StringName = &"window_close"

const ANIMATION_NAME: StringName = &"DEV_CAM_PATH"
const INTRO_MESSAGE: String = "The camera is still doing its opening move. Try again in a moment."
## A view smaller than this on either side is hidden or not laid out yet.
const MIN_VIEW_PX: int = 16
const VIEW_WAIT_SECONDS: float = 5.0
const ORBIT_STEP_DEGREES: float = 10.0
const ORBIT_MAX_STEPS: int = 72
const FIT_MARGIN: float = 1.06
const DEFAULT_FOV: float = 75.0
const EXTERNAL_TARGET: StringName = &"external"

signal playback_started(source: StringName, duration: float)
signal playback_stopped(source: StringName, reason: StringName)
signal playback_finished(source: StringName)

var _camera: Camera3D = null
var _player: AnimationPlayer = null
var _playing: bool = false
var _source: StringName = &""
var _frames: Array[Dictionary] = []
var _start_index: int = 0
var _duration: float = 0.0
var _locked: bool = false
var _prev_mode: UI_BrainMonitor_PancakeCamera.MODE = UI_BrainMonitor_PancakeCamera.MODE.TANK
var _prev_allow_user_control: bool = true


func _exit_tree() -> void:
	if _playing:
		stop(REASON_VIEW_CLOSED)
	_unlock()


#region Views

## Finds the view of a circuit. An empty id means the active view. A circuit with no open view gets one opened.
## Waits (with a limit) until the view has a real size. A circuit whose interior is hidden is not opened: the result
## carries the parent circuit's view, [code]hidden_interior[/code] true and the circuit as [code]region[/code].
## Result: {ok, reason, view, region, region_id, opened, brought_to_front, hidden_interior}.
func resolve_view(region_id: StringName = &"") -> Dictionary:
	var result: Dictionary = {&"ok": false, &"reason": "", &"view": null, &"region": null, &"region_id": region_id, &"opened": false, &"brought_to_front": false, &"hidden_interior": false}
	if region_id == &"":
		var active: UI_BrainMonitor_3DScene = _active_view()
		if active == null:
			result[&"reason"] = "No circuit view is open."
			return result
		return await _finish_resolve(result, active, null)
	var region: BrainRegion = _region_by_id(region_id)
	if region == null:
		result[&"reason"] = "There is no circuit with id %s." % region_id
		return result
	result[&"region"] = region
	if GenomeClassifier.region_hides_interior(region):
		var parent: BrainRegion = region.current_parent_region
		if parent == null:
			result[&"reason"] = "This circuit's inside is hidden and it has no parent circuit to show it in."
			return result
		var parent_result: Dictionary = await resolve_view(parent.region_ID)
		parent_result[&"hidden_interior"] = true
		parent_result[&"region"] = region
		parent_result[&"region_id"] = region_id
		return parent_result
	var view: UI_BrainMonitor_3DScene = _find_view(region)
	if view != null and not view.is_visible_in_tree():
		result[&"brought_to_front"] = _bring_to_front(region)
	if view == null:
		view = await _open_view(region)
		result[&"opened"] = view != null
	if view == null:
		result[&"reason"] = "The view of this circuit could not be opened."
		return result
	return await _finish_resolve(result, view, region)


func _finish_resolve(result: Dictionary, view: UI_BrainMonitor_3DScene, region: BrainRegion) -> Dictionary:
	var ready: bool = await _wait_until_ready(view, region)
	result[&"view"] = view
	if not ready:
		result[&"reason"] = "The circuit view did not get a size in time."
		return result
	result[&"ok"] = true
	return result


## True when the view has a camera, a real size and its content drawn. Waits up to [constant VIEW_WAIT_SECONDS], also for the startup intro.
func _wait_until_ready(view: UI_BrainMonitor_3DScene, region: BrainRegion = null) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(VIEW_WAIT_SECONDS * 1000.0)
	while true:
		if view == null or not is_instance_valid(view):
			return false
		if _view_is_ready(view, region) and not view.framing.is_startup_intro_running():
			return true
		if Time.get_ticks_msec() > deadline or not is_inside_tree():
			return false
		await get_tree().process_frame
	return false


## A new view runs its setup a frame late, so a camera and size can exist before the areas are drawn.
## An empty circuit (no areas, no child circuits) is ready as soon as it is set up.
func _view_is_ready(view: UI_BrainMonitor_3DScene, region: BrainRegion = null) -> bool:
	var cam: UI_BrainMonitor_PancakeCamera = view.get_pancake_camera()
	if cam == null or not is_instance_valid(cam) or not cam.is_inside_tree():
		return false
	var size: Vector2 = cam.get_viewport().get_visible_rect().size
	if size.x < MIN_VIEW_PX or size.y < MIN_VIEW_PX:
		return false
	var represented: BrainRegion = view.representing_region
	if represented == null or (region != null and represented.region_ID != region.region_ID):
		return false
	if represented.contained_cortical_areas.is_empty() and represented.contained_regions.is_empty():
		return true
	return view.scene_bounds.get_content_world_aabb().size != Vector3.ZERO


func _active_view() -> UI_BrainMonitor_3DScene:
	return BV.UI.views.get_active_brain_monitor()


func _region_by_id(region_id: StringName) -> BrainRegion:
	return FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(region_id, null) as BrainRegion


func _find_view(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	return BV.UI.views.get_brain_monitor_for_region(region)


## Brings the tab that holds the region's view to the front. The layout is not split or moved.
func _bring_to_front(region: BrainRegion) -> bool:
	var root_view: UIView = BV.UI.root_UI_view
	if root_view == null:
		return false
	var container: UITabContainer = root_view.return_UITabContainer_holding_BM_of_given_region(region)
	if container == null:
		return false
	container.bring_existing_region_BM_to_top(region)
	return true


## Opens the view in a tab container that already holds a Brain Monitor, so the layout does not split or move.
func _open_view(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	var root_view: UIView = BV.UI.root_UI_view
	if root_view == null:
		return null
	var containers: Array[UITabContainer] = root_view.get_recursive_UITabContainer_children()
	var target: UITabContainer = null
	for container in containers:
		for child in container.get_children():
			if child is UI_BrainMonitor_3DScene:
				target = container
				break
		if target != null:
			break
	if target == null and not containers.is_empty():
		target = containers[0]
	if target == null:
		return null
	return root_view.show_or_create_BM_of_region(region, target)

#endregion


#region Framing

## Frames a target in a view with the view's own framing. [param target] is a cortical area, a circuit, a standard
## view (CameraStandardView.VIEW value or "top", "bottom", "front", "left", "right"), or a pose {position, rotation}.
## [param options]: view (default the active view). Stops a running playback first.
func frame(target: Variant, options: Dictionary = {}) -> Dictionary:
	var view: UI_BrainMonitor_3DScene = _view_from_options(options)
	var refusal: String = _view_refusal(view)
	if not refusal.is_empty():
		return _failure(refusal)
	var cam: UI_BrainMonitor_PancakeCamera = view.get_pancake_camera()
	if _playing:
		stop(REASON_FRAMED)
	if target is AbstractCorticalArea:
		view.framing.focus_on_cortical_area(target as AbstractCorticalArea)
	elif target is BrainRegion:
		view.framing.focus_on_brain_region(target as BrainRegion)
	elif target is int or target is String or target is StringName:
		var view_id: int = _standard_view_id(target)
		if view_id < 0:
			return _failure("Unknown standard view.")
		view.framing.apply_standard_view(view_id)
	elif target is Dictionary and (target as Dictionary).has("position") and (target as Dictionary).has("rotation"):
		cam.position = FEAGIUtils.untyped_array_to_vector3((target as Dictionary)["position"])
		cam.quaternion = FEAGIUtils.untyped_array_to_quaternion((target as Dictionary)["rotation"])
	else:
		return _failure("Nothing to frame.")
	return {&"ok": true, &"reason": ""}


func _standard_view_id(target: Variant) -> int:
	if target is int:
		var id: int = target
		return id if id >= 0 and id < CameraStandardViewLib.VIEW.size() else -1
	var key: String = String(target).to_lower()
	for view_name in CameraStandardViewLib.VIEW.keys():
		if String(view_name).to_lower() == key:
			return int(CameraStandardViewLib.VIEW[view_name])
	return -1


## A pose that fits the target's own bounds for a picture of [param aspect] (width over height).
## Pure: no view or camera needed. [param side] is "auto", "top", "bottom", "front", "left" or "right".
## "auto" picks the side that fills the frame best and never looks along the longest side of a long row.
## Result: {ok, position, rotation, side, distance, view_dir, up, fill_width, fill_height, inside}. Fill is the share of
## the frame width and height the bounds cover; [code]inside[/code] is true when all of them is in the frame.
static func fit_pose_for_bounds(bounds: AABB, aspect: float, side: StringName = &"auto", vfov_deg: float = DEFAULT_FOV, margin: float = FIT_MARGIN) -> Dictionary:
	var failed: Dictionary = {&"ok": false}
	if bounds.size == Vector3.ZERO or (bounds.size.x + bounds.size.y + bounds.size.z) < 0.01 or aspect <= 0.0:
		return failed
	var fov: float = vfov_deg if vfov_deg >= 5.0 else DEFAULT_FOV
	var sides: Array[StringName] = _candidate_sides(bounds, side)
	if sides.is_empty():
		return failed
	var best: Dictionary = {}
	var best_score: float = -1.0
	for candidate in sides:
		var pose: Dictionary = _fit_for_side(bounds, aspect, candidate, fov, margin)
		var score: float = float(pose[&"fill_width"]) * float(pose[&"fill_height"])
		if score > best_score + 1e-6:
			best_score = score
			best = pose
	best[&"ok"] = true
	return best


static func _candidate_sides(bounds: AABB, side: StringName) -> Array[StringName]:
	var all_sides: Array[StringName] = [&"front", &"top", &"left", &"right", &"bottom"]
	if side != &"auto":
		return [side] if side in all_sides else ([] as Array[StringName])
	var longest: float = maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	var second: float = 0.0
	var equal_count: int = 0
	for extent in [bounds.size.x, bounds.size.y, bounds.size.z]:
		if is_equal_approx(extent, longest):
			equal_count += 1
		else:
			second = maxf(second, extent)
	# Two axes of equal length: no axis is a long row.
	if equal_count > 1:
		second = longest
	var long_row: bool = longest > 1.5 * maxf(second, 0.001)
	var long_axis: int = 0
	if bounds.size.y >= longest:
		long_axis = 1
	if bounds.size.z >= longest:
		long_axis = 2
	var candidates: Array[StringName] = []
	for candidate in [&"front", &"top", &"left", &"right"]:
		var view_axis: int = _view_axis(candidate)
		if long_row and view_axis == long_axis:
			continue
		candidates.append(candidate)
	return candidates


static func _view_axis(side: StringName) -> int:
	match side:
		&"left", &"right":
			return 0
		&"top", &"bottom":
			return 1
		_:
			return 2


static func _side_orientation(side: StringName) -> Dictionary:
	match side:
		&"top":
			return CameraStandardViewLib.orientation(CameraStandardViewLib.VIEW.TOP)
		&"bottom":
			return CameraStandardViewLib.orientation(CameraStandardViewLib.VIEW.BOTTOM)
		&"left":
			return CameraStandardViewLib.orientation(CameraStandardViewLib.VIEW.LEFT)
		&"right":
			return CameraStandardViewLib.orientation(CameraStandardViewLib.VIEW.RIGHT)
		_:
			return CameraStandardViewLib.orientation(CameraStandardViewLib.VIEW.FRONT)


static func _fit_for_side(bounds: AABB, aspect: float, side: StringName, vfov_deg: float, margin: float) -> Dictionary:
	var orient: Dictionary = _side_orientation(side)
	var view_dir: Vector3 = (orient[&"view_dir"] as Vector3).normalized()
	var up: Vector3 = orient[&"up"] as Vector3
	var center: Vector3 = bounds.get_center()
	var right: Vector3 = up.cross(view_dir).normalized()
	var true_up: Vector3 = view_dir.cross(right).normalized()
	var tan_v: float = tan(deg_to_rad(vfov_deg) * 0.5) / margin
	var tan_h: float = tan_v * aspect
	# The camera sits at center + view_dir * d. A corner q (from the center) is in frame when
	# |q.right| <= (d - q.view_dir) * tan_h and |q.up| <= (d - q.view_dir) * tan_v.
	var distance: float = 0.0
	for corner in _corners(bounds):
		var q: Vector3 = corner - center
		var along: float = q.dot(view_dir)
		distance = maxf(distance, along + absf(q.dot(right)) / tan_h)
		distance = maxf(distance, along + absf(q.dot(true_up)) / tan_v)
	distance = maxf(distance, 0.01)
	var position: Vector3 = center + view_dir * distance
	var basis: Basis = Basis.looking_at(-view_dir, up)
	var fill: Dictionary = _fill_of(bounds, position, basis, aspect, vfov_deg)
	return {
		&"position": position,
		&"rotation": basis.get_rotation_quaternion(),
		&"side": side,
		&"distance": distance,
		&"view_dir": view_dir,
		&"up": up,
		&"fill_width": fill[&"width"],
		&"fill_height": fill[&"height"],
		&"inside": fill[&"inside"],
	}


## Share of the frame width and height the projected bounds cover, and whether every corner is in front of the camera and inside the frame.
static func _fill_of(bounds: AABB, position: Vector3, basis: Basis, aspect: float, vfov_deg: float) -> Dictionary:
	var tan_v: float = tan(deg_to_rad(vfov_deg) * 0.5)
	var tan_h: float = tan_v * aspect
	var min_x: float = INF
	var max_x: float = -INF
	var min_y: float = INF
	var max_y: float = -INF
	var inside: bool = true
	var inverse: Transform3D = Transform3D(basis, position).affine_inverse()
	for corner in _corners(bounds):
		var local: Vector3 = inverse * corner
		if local.z >= -0.001:
			inside = false
			continue
		var nx: float = local.x / (-local.z) / tan_h
		var ny: float = local.y / (-local.z) / tan_v
		min_x = minf(min_x, nx)
		max_x = maxf(max_x, nx)
		min_y = minf(min_y, ny)
		max_y = maxf(max_y, ny)
	if not inside:
		return {&"width": 0.0, &"height": 0.0, &"inside": false}
	if min_x < -1.0 - 1e-4 or max_x > 1.0 + 1e-4 or min_y < -1.0 - 1e-4 or max_y > 1.0 + 1e-4:
		inside = false
	return {&"width": (max_x - min_x) * 0.5, &"height": (max_y - min_y) * 0.5, &"inside": inside}


static func _corners(bounds: AABB) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for ix in 2:
		for iy in 2:
			for iz in 2:
				out.append(bounds.position + bounds.size * Vector3(ix, iy, iz))
	return out


## Fit pose for a target in a view. [param target]: null or "scene" is the circuit's own content (no External
## Connections plate), "external" is that plate, a cortical area, a circuit shown in the view, or an AABB.
func fit_pose(view: UI_BrainMonitor_3DScene, target: Variant, aspect: float, side: StringName = &"auto") -> Dictionary:
	if view == null or not is_instance_valid(view):
		return {&"ok": false, &"reason": "No circuit view."}
	var bounds: AABB = target_bounds(view, target)
	var cam: Camera3D = view.get_pancake_camera()
	var fov: float = cam.fov if cam != null else DEFAULT_FOV
	var pose: Dictionary = fit_pose_for_bounds(bounds, aspect, side, fov)
	if not bool(pose.get(&"ok", false)):
		pose[&"reason"] = "The target has no bounds to fit."
	pose[&"bounds"] = bounds
	return pose


## World bounds of a target in a view. Empty when the view has nothing for it.
func target_bounds(view: UI_BrainMonitor_3DScene, target: Variant) -> AABB:
	if target is AABB:
		return target
	if target is AbstractCorticalArea:
		return view.scene_bounds.get_area_world_aabb(target as AbstractCorticalArea)
	if target is BrainRegion:
		var frame_bounds: AABB = view.scene_bounds.get_region_frame_world_aabb(target as BrainRegion)
		if frame_bounds.size != Vector3.ZERO:
			return frame_bounds
		return view.scene_bounds.get_content_world_aabb()
	if (target is String or target is StringName) and StringName(target) == EXTERNAL_TARGET:
		return view.scene_bounds.get_external_plates_world_aabb()
	return view.scene_bounds.get_content_world_aabb()

#endregion


#region Playback

## Orbits the camera around the target's bounds center through [param degrees] in [param seconds].
## The path starts at the camera's current pose, after framing the target when [code]frame_first[/code] is true (default).
## [param options]: view (default the active view), frame_first, source.
func orbit(target: Variant, seconds: float, degrees: float, options: Dictionary = {}) -> Dictionary:
	var view: UI_BrainMonitor_3DScene = _view_from_options(options)
	var refusal: String = _view_refusal(view)
	if not refusal.is_empty():
		return _failure(refusal)
	if seconds <= 0.0 or is_zero_approx(degrees):
		return _failure("An orbit needs a time and an angle.")
	if target != null and bool(options.get(&"frame_first", true)):
		var framed: Dictionary = frame(target, {&"view": view})
		if not bool(framed[&"ok"]):
			return framed
	var bounds: AABB = target_bounds(view, target)
	var cam: Camera3D = view.get_pancake_camera()
	var pivot: Vector3 = bounds.get_center() if bounds.size != Vector3.ZERO else cam.global_position - cam.global_transform.basis.z * 50.0
	var frames: Array[Dictionary] = orbit_frames(cam.global_transform, cam.get_parent() as Node3D, pivot, seconds, degrees)
	return play(frames, Animation.INTERPOLATION_LINEAR, StringName(options.get(&"source", SOURCE_ASSISTANT)), {&"camera": cam})


## Checkpoints for an orbit, in the camera parent's space, with [param seconds] spread over the steps.
static func orbit_frames(start: Transform3D, camera_parent: Node3D, pivot: Vector3, seconds: float, degrees: float) -> Array[Dictionary]:
	var steps: int = clampi(int(ceil(absf(degrees) / ORBIT_STEP_DEGREES)), 2, ORBIT_MAX_STEPS)
	var to_local: Transform3D = Transform3D.IDENTITY
	if camera_parent != null and camera_parent.is_inside_tree():
		to_local = camera_parent.global_transform.affine_inverse()
	var out: Array[Dictionary] = []
	for i in steps + 1:
		var yaw: float = deg_to_rad(degrees) * float(i) / float(steps)
		var xf: Transform3D = to_local * CameraOrbitLib.orbit_transform(pivot, start, yaw, 0.0)
		out.append({
			"position": FEAGIUtils.vector3_to_array(xf.origin),
			"rotation": FEAGIUtils.quaternion_to_array(xf.basis.get_rotation_quaternion()),
			"time": seconds / float(steps) if i < steps else 0.0,
		})
	return out


## Plays camera checkpoints on one camera. Replaces any playback that is running.
## [param frames]: {position, rotation, time} entries as the Camera Animations window stores them.
## [param interpolation]: one Animation.InterpolationType for both tracks, or {position, rotation}.
## [param source]: "window" or "assistant". [param options]: camera, view (default the active view's camera), start_index.
## Result: {ok, reason, duration}.
func play(frames: Array, interpolation: Variant, source: StringName = SOURCE_ASSISTANT, options: Dictionary = {}) -> Dictionary:
	var cam: Camera3D = options.get(&"camera", null) as Camera3D
	if cam == null:
		var view: UI_BrainMonitor_3DScene = _view_from_options(options)
		if view != null:
			cam = view.get_pancake_camera()
	if cam == null or not is_instance_valid(cam):
		return _failure("No camera to play on.")
	var owner_view: UI_BrainMonitor_3DScene = _view_of_camera(cam)
	if owner_view != null and owner_view.framing.is_startup_intro_running():
		return _failure(INTRO_MESSAGE)
	var parsed: Array[Dictionary] = []
	for i in frames.size():
		var entry: Variant = frames[i]
		if not (entry is Dictionary) or not (entry as Dictionary).has("position") or not (entry as Dictionary).has("rotation") or not (entry as Dictionary).has("time"):
			return _failure("Invalid camera checkpoint at index %d." % i)
		parsed.append((entry as Dictionary).duplicate())
	var start_index: int = clampi(int(options.get(&"start_index", 0)), 0, maxi(parsed.size() - 1, 0))
	if parsed.size() - start_index < 2:
		return _failure("A camera path needs at least two checkpoints.")
	if _playing:
		stop(REASON_REPLACED)
	var lin_interp: Animation.InterpolationType = Animation.INTERPOLATION_LINEAR
	var rot_interp: Animation.InterpolationType = Animation.INTERPOLATION_LINEAR
	if interpolation is Dictionary:
		lin_interp = int((interpolation as Dictionary).get(&"position", Animation.INTERPOLATION_LINEAR)) as Animation.InterpolationType
		rot_interp = int((interpolation as Dictionary).get(&"rotation", Animation.INTERPOLATION_LINEAR)) as Animation.InterpolationType
	elif interpolation is int:
		lin_interp = int(interpolation) as Animation.InterpolationType
		rot_interp = lin_interp
	_camera = cam
	var player: AnimationPlayer = _ensure_player(cam)
	var track_path: NodePath = resolve_camera_track_path(player, cam)
	if track_path.is_empty():
		return _failure("Unable to resolve the camera animation path.")
	var animation: Animation = build_camera_transform_animation(parsed, start_index, track_path, lin_interp, rot_interp)
	_set_player_animation(player, animation)
	if not player.has_animation(ANIMATION_NAME):
		return _failure("The camera animation failed to register.")
	_player = player
	_frames = parsed
	_start_index = start_index
	_source = source
	_duration = animation.length
	_lock(cam)
	_connect_camera(cam)
	_playing = true
	player.play(ANIMATION_NAME)
	playback_started.emit(source, _duration)
	return {&"ok": true, &"reason": "", &"duration": _duration}


## Stops the playback. The camera stays where it stopped. Returns the state at that moment:
## {stopped, source, index, elapsed, duration}; [code]index[/code] is the checkpoint the path had reached.
func stop(reason: StringName = REASON_STOP) -> Dictionary:
	if not _playing:
		return {&"stopped": false}
	var info: Dictionary = status()
	var source: StringName = _source
	var cam: Camera3D = _camera
	var paused_position: Vector3 = Vector3.ZERO
	var paused_rotation: Quaternion = Quaternion.IDENTITY
	var has_camera: bool = cam != null and is_instance_valid(cam)
	if has_camera:
		paused_position = cam.position
		paused_rotation = cam.quaternion
	_playing = false
	if _player != null and is_instance_valid(_player):
		_player.pause()
		_player.stop()
	if has_camera:
		cam.position = paused_position
		cam.quaternion = paused_rotation
	_unlock()
	_disconnect_camera()
	info[&"stopped"] = true
	playback_stopped.emit(source, reason)
	return info


## {playing, source, index, elapsed, duration}.
func status() -> Dictionary:
	var elapsed: float = 0.0
	if _playing and _player != null and is_instance_valid(_player):
		elapsed = _player.current_animation_position
	return {
		&"playing": _playing,
		&"source": _source if _playing else &"",
		&"index": checkpoint_index_for_elapsed(_frames, _start_index, elapsed),
		&"elapsed": elapsed,
		&"duration": _duration if _playing else 0.0,
	}


func is_playing() -> bool:
	return _playing


## Checkpoint a path reached [param elapsed] seconds after starting at [param start_index].
static func checkpoint_index_for_elapsed(frames: Array[Dictionary], start_index: int, elapsed: float) -> int:
	if frames.is_empty():
		return 0
	var idx: int = start_index
	var consumed: float = 0.0
	while idx < frames.size() - 1:
		var segment_time: float = float(frames[idx].get("time", 0.0))
		if elapsed < consumed + segment_time:
			break
		consumed += segment_time
		idx += 1
	return clampi(idx, 0, frames.size() - 1)


## Builds a position/rotation animation targeting [param track_path] from the AnimationMixer root.
static func build_camera_transform_animation(
	frames: Array[Dictionary],
	start_index: int,
	track_path: NodePath,
	lin_interp: Animation.InterpolationType,
	rot_interp: Animation.InterpolationType
) -> Animation:
	var generated_animation: Animation = Animation.new()
	generated_animation.add_track(Animation.TrackType.TYPE_POSITION_3D, 0)
	generated_animation.add_track(Animation.TrackType.TYPE_ROTATION_3D, 1)
	generated_animation.track_set_path(0, track_path)
	generated_animation.track_set_path(1, track_path)

	var frame_time: float = 0.0
	for i in range(start_index, frames.size()):
		var frame: Dictionary = frames[i]
		var frame_pos: Vector3 = FEAGIUtils.untyped_array_to_vector3(frame["position"])
		var frame_rot: Quaternion = FEAGIUtils.untyped_array_to_quaternion(frame["rotation"])
		generated_animation.position_track_insert_key(0, frame_time, frame_pos)
		generated_animation.rotation_track_insert_key(1, frame_time, frame_rot)
		frame_time += float(frame["time"])

	generated_animation.length = frame_time
	generated_animation.track_set_interpolation_type(0, lin_interp)
	generated_animation.track_set_interpolation_type(1, rot_interp)
	return generated_animation


## Resolves the camera path from the mixer's configured root. Empty if the root is missing.
static func resolve_camera_track_path(player: AnimationPlayer, camera: Node3D) -> NodePath:
	if player == null or camera == null:
		return NodePath()
	var root: Node = player.get_node_or_null(player.root_node)
	if root == null:
		return NodePath()
	return root.get_path_to(camera)


func _animation_host(cam: Camera3D) -> Node:
	return cam.get_parent() if cam.get_parent() != null else cam


func _ensure_player(cam: Camera3D) -> AnimationPlayer:
	var host: Node = _animation_host(cam)
	var player: AnimationPlayer = host.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player == null and cam.has_node("AnimationPlayer"):
		player = cam.get_node("AnimationPlayer") as AnimationPlayer
	if player == null:
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		host.add_child(player)
	if not player.animation_finished.is_connected(_on_animation_finished):
		player.animation_finished.connect(_on_animation_finished)
	player.root_node = NodePath("..")
	player.active = true
	return player


func _set_player_animation(player: AnimationPlayer, animation: Animation) -> void:
	var default_lib_name: StringName = &""
	var lib: AnimationLibrary = null
	if player.has_animation_library(default_lib_name):
		lib = player.get_animation_library(default_lib_name)
	if lib == null:
		lib = AnimationLibrary.new()
		player.add_animation_library(default_lib_name, lib)
	if lib.has_animation(ANIMATION_NAME):
		lib.remove_animation(ANIMATION_NAME)
	lib.add_animation(ANIMATION_NAME, animation)
	player.clear_caches()


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name != ANIMATION_NAME or not _playing:
		return
	var source: StringName = _source
	var cam: Camera3D = _camera
	_playing = false
	if cam != null and is_instance_valid(cam) and not _frames.is_empty():
		var last: Dictionary = _frames[_frames.size() - 1]
		cam.position = FEAGIUtils.untyped_array_to_vector3(last["position"])
		cam.quaternion = FEAGIUtils.untyped_array_to_quaternion(last["rotation"])
	_unlock()
	_disconnect_camera()
	playback_finished.emit(source)


## Takes the camera from the user for the playback. Remembers the first state only, so every way out restores it.
func _lock(cam: Camera3D) -> void:
	if not (cam is UI_BrainMonitor_PancakeCamera):
		return
	var pancake: UI_BrainMonitor_PancakeCamera = cam as UI_BrainMonitor_PancakeCamera
	if not _locked:
		_prev_mode = pancake.movement_mode
		_prev_allow_user_control = pancake.allow_user_control
		_locked = true
	pancake.movement_mode = UI_BrainMonitor_PancakeCamera.MODE.ANIMATION
	pancake.allow_user_control = false


func _unlock() -> void:
	if not _locked:
		return
	if _camera != null and is_instance_valid(_camera) and _camera is UI_BrainMonitor_PancakeCamera:
		var pancake: UI_BrainMonitor_PancakeCamera = _camera as UI_BrainMonitor_PancakeCamera
		pancake.movement_mode = _prev_mode
		pancake.allow_user_control = _prev_allow_user_control
	_locked = false


func _connect_camera(cam: Camera3D) -> void:
	if not cam.tree_exiting.is_connected(_on_camera_leaving):
		cam.tree_exiting.connect(_on_camera_leaving)
	if cam is UI_BrainMonitor_PancakeCamera:
		var pancake: UI_BrainMonitor_PancakeCamera = cam as UI_BrainMonitor_PancakeCamera
		if not pancake.camera_user_input.is_connected(_on_camera_user_input):
			pancake.camera_user_input.connect(_on_camera_user_input)


func _disconnect_camera() -> void:
	var cam: Camera3D = _camera
	if cam == null or not is_instance_valid(cam):
		return
	if cam.tree_exiting.is_connected(_on_camera_leaving):
		cam.tree_exiting.disconnect(_on_camera_leaving)
	if cam is UI_BrainMonitor_PancakeCamera:
		var pancake: UI_BrainMonitor_PancakeCamera = cam as UI_BrainMonitor_PancakeCamera
		if pancake.camera_user_input.is_connected(_on_camera_user_input):
			pancake.camera_user_input.disconnect(_on_camera_user_input)


## A user grab stops assistant playback only. Window playback ignores input, as it did before.
func _on_camera_user_input() -> void:
	if _playing and _source == SOURCE_ASSISTANT:
		stop(REASON_USER_INPUT)


func _on_camera_leaving() -> void:
	if _playing:
		stop(REASON_VIEW_CLOSED)


## The brain is being replaced: every playback ends.
func on_brain_replaced() -> void:
	if _playing:
		stop(REASON_BRAIN_REPLACED)

#endregion


func _view_from_options(options: Dictionary) -> UI_BrainMonitor_3DScene:
	var view: UI_BrainMonitor_3DScene = options.get(&"view", null) as UI_BrainMonitor_3DScene
	return view if view != null else _active_view()


func _view_refusal(view: UI_BrainMonitor_3DScene) -> String:
	if view == null or not is_instance_valid(view):
		return "No circuit view is open."
	var cam: UI_BrainMonitor_PancakeCamera = view.get_pancake_camera()
	if cam == null or not is_instance_valid(cam):
		return "The circuit view is not ready."
	if view.framing.is_startup_intro_running():
		return INTRO_MESSAGE
	return ""


func _view_of_camera(cam: Camera3D) -> UI_BrainMonitor_3DScene:
	var walker: Node = cam
	while walker != null:
		if walker is UI_BrainMonitor_3DScene:
			return walker as UI_BrainMonitor_3DScene
		walker = walker.get_parent()
	return null


func _failure(reason: String) -> Dictionary:
	return {&"ok": false, &"reason": reason}
