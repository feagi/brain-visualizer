extends VBoxContainer
class_name WindowDeveloperOptionsPartCameraAnimations # Microsoft would be proud

const _PLAY_DISABLED_TOOLTIP: String = "Animation data missing."
const CameraShotLib = preload("res://addons/UI_BrainMonitor/CameraShot.gd")
const _PERSISTED_JSON_META_KEY: StringName = &"camera_animation_json_cache"
static var _persisted_animation_json_cache: String = ""

var _camera: Camera3D
var _last_seen: Dictionary = {} ## camera -> where it was one frame ago
var _stored_positions: Array[Vector3] = []
var _stored_rotations: Array[Quaternion] = []
var _stored_times: Array[float] = []
var _presentation_frames: Array[Dictionary] = []
var _presentation_current_index: int = 0
var _presentation_mode_active: bool = false
var _presentation_is_playing_timed: bool = false
var _timed_playback_start_index: int = 0
var _presentation_initial_camera_position: Vector3 = Vector3.ZERO
var _presentation_initial_camera_rotation: Quaternion = Quaternion.IDENTITY
var _has_presentation_initial_camera_pose: bool = false
var _hidden_host_window: Control = null
var _presentation_close_in_progress: bool = false
var _suppress_json_cache_writes: bool = false

var _animation_save: TextEdit
var _play_button: Button
var _cached_lin_interp: Animation.InterpolationType = Animation.INTERPOLATION_LINEAR
var _cached_rot_interp: Animation.InterpolationType = Animation.INTERPOLATION_LINEAR
var _has_cached_interp: bool = false

func _ready() -> void:
	_animation_save = $AnimationSave
	_play_button = $Play
	if _animation_save != null:
		var restored_json: String = _load_persisted_animation_json_cache()
		if not restored_json.is_empty():
			_animation_save.text = restored_json
	_read_positions_from_text()
	if _animation_save != null and not _animation_save.text_changed.is_connected(_on_animation_save_text_changed):
		_animation_save.text_changed.connect(_on_animation_save_text_changed)
	# [method WindowCameraAnimations.setup] may set the camera after this; only fall back to the active monitor if unset.
	call_deferred("_ensure_default_camera_if_unset")
	_sync_action_button_states()


func _ensure_default_camera_if_unset() -> void:
	if _camera != null:
		return
	configure_from_brain_monitor(BV.UI.views.get_active_brain_monitor())


## The view that the user moves is the one to record and to play in.
func _process(_delta: float) -> void:
	if _presentation_mode_active or BV.UI == null:
		return
	var seen: Dictionary = {}
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		var camera := view.get_node_or_null("SubViewport/Center/PancakeCam") as Camera3D
		if camera == null or not view.is_visible_in_tree():
			continue
		seen[camera] = camera.transform
		if _last_seen.has(camera) and _last_seen[camera] != camera.transform and camera != _camera:
			_camera = camera
			_sync_action_button_states()
	_last_seen = seen


func _exit_tree() -> void:
	if _presentation_mode_active:
		presentation_close()


## Use the PancakeCam under this brain monitor (or clear if the path is missing).
func configure_from_brain_monitor(bm: UI_BrainMonitor_3DScene) -> void:
	if bm != null and bm.has_node("SubViewport/Center/PancakeCam"):
		_camera = bm.get_node("SubViewport/Center/PancakeCam") as Camera3D
	else:
		_camera = null
	_sync_action_button_states()

## The text is what gets played and kept, so the saved positions follow it. Text that can't be read leaves none.
func _read_positions_from_text() -> void:
	_stored_positions = []
	_stored_rotations = []
	_stored_times = []
	var reader := JSON.new()
	if _animation_save != null and reader.parse(_animation_save.text) == OK and reader.data is Array:
		for frame: Variant in reader.data:
			if not (frame is Dictionary and _is_numbers(frame.get("position"), 3) and _is_numbers(frame.get("rotation"), 4)):
				continue
			_stored_positions.append(FEAGIUtils.untyped_array_to_vector3(frame["position"]))
			_stored_rotations.append(FEAGIUtils.untyped_array_to_quaternion(frame["rotation"]))
			_stored_times.append(float(str(frame.get("time", 1.0))))
	($HBoxContainer/num_animation_points as IntInput).current_int = _stored_positions.size()


static func _is_numbers(value: Variant, count: int) -> bool:
	return value is Array and value.size() == count and value.all(func(n: Variant) -> bool: return n is float or n is int)


func _on_animation_save_text_changed() -> void:
	_read_positions_from_text()
	_persist_animation_json_cache()
	_sync_action_button_states()


func _persist_animation_json_cache() -> void:
	if _animation_save == null:
		return
	if _suppress_json_cache_writes:
		return
	var json_text: String = _animation_save.text
	# Guard against teardown-driven empty writes while closing the presentation flow.
	if json_text.is_empty() and _persisted_animation_json_cache != "":
		return
	_persisted_animation_json_cache = json_text
	if BV != null and BV.UI != null:
		BV.UI.set_meta(_PERSISTED_JSON_META_KEY, json_text)


func _load_persisted_animation_json_cache() -> String:
	if BV != null and BV.UI != null and BV.UI.has_meta(_PERSISTED_JSON_META_KEY):
		var cached_from_ui: Variant = BV.UI.get_meta(_PERSISTED_JSON_META_KEY, "")
		if cached_from_ui is String:
			var cached_text: String = cached_from_ui
			_persisted_animation_json_cache = cached_text
			return cached_text
	return _persisted_animation_json_cache

func _sync_action_button_states() -> void:
	# Play: enabled only when there is JSON content to execute.
	if _play_button != null and _animation_save != null:
		var has_animation_data := _animation_save.text.strip_edges() != ""
		_play_button.disabled = not has_animation_data
		_play_button.tooltip_text = "" if has_animation_data else _PLAY_DISABLED_TOOLTIP

func clear_stored_data() -> void:
	var counter: IntInput = $HBoxContainer/num_animation_points
	_stored_positions = []
	_stored_rotations = []
	_stored_times = []
	counter.current_int = 0
	_refresh_exported_animation_json()
	_sync_action_button_states()

func add_frame() -> void:
	if _camera == null:
		BV.NOTIF.add_notification("Developer Camera Animations: No active camera found")
		return
	_append_camera_transform(_camera.position, _camera.quaternion)
	_refresh_exported_animation_json()
	_sync_action_button_states()

func _refresh_exported_animation_json() -> void:
	if _animation_save == null:
		return
	var output_arr: Array = []

	for i in len(_stored_positions):
		output_arr.append(_export_index_as_dict(i))
	_animation_save.text = JSON.stringify(output_arr) if not output_arr.is_empty() else ""
	_persisted_animation_json_cache = _animation_save.text
	if BV != null and BV.UI != null:
		BV.UI.set_meta(_PERSISTED_JSON_META_KEY, _animation_save.text)

func execute_json() -> void:
	var text_node: TextEdit = $AnimationSave
	var json = text_node.text
	
	# Verify
	if JSON.parse_string(json) == null:
		BV.NOTIF.add_notification("Unable to parse JSON!")
		return
	if _camera == null:
		BV.NOTIF.add_notification("Developer Camera Animations: No active camera to play animation")
		return
	var input_frames: Array = JSON.parse_string(json)
	var parsed_frames: Array[Dictionary] = []
	for i in input_frames.size():
		if not (input_frames[i] is Dictionary):
			BV.NOTIF.add_notification("Invalid frame format at index %d!" % i)
			return
		var frame: Dictionary = input_frames[i]
		if "position" not in frame:
			BV.NOTIF.add_notification("Missing 'position' in frame %d!" % i)
			return
		if "rotation" not in frame:
			BV.NOTIF.add_notification("Missing 'rotation' in frame %d!" % i)
			return
		if "time" not in frame:
			BV.NOTIF.add_notification("Missing 'time' in frame %d!" % i)
			return
		parsed_frames.append(frame.duplicate())
	if parsed_frames.is_empty():
		BV.NOTIF.add_notification("Camera animation has no frames!")
		return
	if not _cache_interpolation_settings():
		return
	_enter_presentation_mode(parsed_frames)


## Builds a position/rotation animation targeting [param track_path] from the AnimationMixer root.
static func build_camera_transform_animation(
	frames: Array[Dictionary],
	start_index: int,
	track_path: NodePath,
	lin_interp: Animation.InterpolationType,
	rot_interp: Animation.InterpolationType
) -> Animation:
	return CameraShotLib.build_camera_transform_animation(frames, start_index, track_path, lin_interp, rot_interp)


## Resolves the camera path from the mixer's configured root. Empty if the root is missing.
static func resolve_camera_track_path(player: AnimationPlayer, camera: Node3D) -> NodePath:
	return CameraShotLib.resolve_camera_track_path(player, camera)


func _cache_interpolation_settings() -> bool:
	var lin_interp_option: OptionButton = _find_named_option_button("MovementInterp", "move_interp")
	var rot_interp_option: OptionButton = _find_named_option_button("RotationInterp", "rot_interp")
	if lin_interp_option == null or rot_interp_option == null:
		BV.NOTIF.add_notification("Developer Camera Animations: Interpolation controls not found")
		return false
	_cached_lin_interp = lin_interp_option.get_selected_id() as Animation.InterpolationType
	_cached_rot_interp = rot_interp_option.get_selected_id() as Animation.InterpolationType
	_has_cached_interp = true
	return true


func _find_named_option_button(container_name: String, option_name: String) -> OptionButton:
	var walker: Node = get_parent()
	while walker != null:
		if walker.has_node(container_name + "/" + option_name):
			return walker.get_node(container_name + "/" + option_name) as OptionButton
		walker = walker.get_parent()
	return null


func _camera_shot() -> CameraShotLib:
	return BV.UI.camera_bar.get_camera_shot()


## Stops the service playback if the window started it. The camera stays where it stopped.
func _stop_timed_playback(stop_mode: bool = true) -> void:
	if _presentation_is_playing_timed:
		var info: Dictionary = _camera_shot().stop(CameraShotLib.REASON_WINDOW_PAUSE if stop_mode else CameraShotLib.REASON_WINDOW_CLOSE)
		if bool(info.get(&"stopped", false)):
			_presentation_current_index = clampi(int(info[&"index"]), 0, maxi(_presentation_frames.size() - 1, 0))
	_presentation_is_playing_timed = false
	if stop_mode:
		_update_presentation_overlay_state()


func _enter_presentation_mode(frames: Array[Dictionary]) -> void:
	if _camera != null:
		_presentation_initial_camera_position = _camera.position
		_presentation_initial_camera_rotation = _camera.quaternion
		_has_presentation_initial_camera_pose = true
	else:
		_has_presentation_initial_camera_pose = false
	_stop_timed_playback(false)
	_presentation_frames = frames
	_presentation_mode_active = true
	_presentation_current_index = 0
	_timed_playback_start_index = 0
	_presentation_is_playing_timed = false
	_apply_presentation_frame(0)
	BV.UI.camera_bar.show_camera_presentation_overlay(self)
	_update_presentation_overlay_state()
	_close_host_camera_animation_window()


func _close_host_camera_animation_window() -> void:
	var walker: Node = self
	while walker != null:
		if walker is BaseDraggableWindow:
			var host_window: Control = walker as Control
			_hidden_host_window = host_window
			host_window.visible = false
			return
		walker = walker.get_parent()


func _apply_presentation_frame(frame_index: int) -> void:
	if _camera == null or _presentation_frames.is_empty():
		return
	var clamped_index: int = clampi(frame_index, 0, _presentation_frames.size() - 1)
	var frame: Dictionary = _presentation_frames[clamped_index]
	_camera.position = FEAGIUtils.untyped_array_to_vector3(frame["position"])
	_camera.quaternion = FEAGIUtils.untyped_array_to_quaternion(frame["rotation"])
	_presentation_current_index = clamped_index


func _update_presentation_overlay_state() -> void:
	if not _presentation_mode_active:
		return
	var can_step: bool = not _presentation_is_playing_timed
	var can_step_prev: bool = can_step and _presentation_current_index > 0
	var can_step_next: bool = can_step and _presentation_current_index < _presentation_frames.size() - 1
	BV.UI.camera_bar.set_camera_presentation_overlay_state(_presentation_is_playing_timed, can_step_prev, can_step_next)


func _on_playback_finished(source: StringName) -> void:
	if source != CameraShotLib.SOURCE_WINDOW or not _presentation_mode_active:
		return
	_presentation_is_playing_timed = false
	_presentation_current_index = _presentation_frames.size() - 1
	_apply_presentation_frame(_presentation_current_index)
	_update_presentation_overlay_state()


## Another playback replaced ours, or the brain or view went away.
func _on_playback_stopped(source: StringName, reason: StringName) -> void:
	if source != CameraShotLib.SOURCE_WINDOW or reason == CameraShotLib.REASON_WINDOW_PAUSE or reason == CameraShotLib.REASON_WINDOW_CLOSE:
		return
	if not _presentation_is_playing_timed:
		return
	_presentation_is_playing_timed = false
	_update_presentation_overlay_state()


func presentation_previous_checkpoint() -> void:
	if not _presentation_mode_active or _presentation_is_playing_timed:
		return
	if _presentation_current_index <= 0:
		return
	_apply_presentation_frame(_presentation_current_index - 1)
	_update_presentation_overlay_state()


func presentation_next_checkpoint() -> void:
	if not _presentation_mode_active or _presentation_is_playing_timed:
		return
	if _presentation_current_index >= _presentation_frames.size() - 1:
		return
	_apply_presentation_frame(_presentation_current_index + 1)
	_update_presentation_overlay_state()


func presentation_reset_to_initial() -> void:
	if not _presentation_mode_active:
		return
	if _presentation_is_playing_timed:
		_stop_timed_playback(true)
	if _camera != null and _has_presentation_initial_camera_pose:
		_camera.position = _presentation_initial_camera_position
		_camera.quaternion = _presentation_initial_camera_rotation
	if not _presentation_frames.is_empty():
		_presentation_current_index = 0
	_update_presentation_overlay_state()


func presentation_toggle_play_pause() -> void:
	if not _presentation_mode_active or _camera == null:
		return
	if _presentation_is_playing_timed:
		_stop_timed_playback(true)
		return
	if _presentation_current_index >= _presentation_frames.size() - 1:
		_apply_presentation_frame(0)
	if not _has_cached_interp and not _cache_interpolation_settings():
		return
	var shot: CameraShotLib = _camera_shot()
	if not shot.playback_finished.is_connected(_on_playback_finished):
		shot.playback_finished.connect(_on_playback_finished)
	if not shot.playback_stopped.is_connected(_on_playback_stopped):
		shot.playback_stopped.connect(_on_playback_stopped)
	var result: Dictionary = shot.play(
		_presentation_frames,
		{&"position": _cached_lin_interp, &"rotation": _cached_rot_interp},
		CameraShotLib.SOURCE_WINDOW,
		{&"camera": _camera, &"start_index": _presentation_current_index}
	)
	if not bool(result[&"ok"]):
		BV.NOTIF.add_notification("Developer Camera Animations: %s" % String(result[&"reason"]))
		return
	_timed_playback_start_index = _presentation_current_index
	_presentation_is_playing_timed = true
	_update_presentation_overlay_state()


func presentation_close() -> void:
	if _presentation_close_in_progress:
		return
	_presentation_close_in_progress = true
	# Snapshot persisted JSON before any close/destruction side effects.
	_persist_animation_json_cache()
	_suppress_json_cache_writes = true
	if _presentation_mode_active:
		_stop_timed_playback(false)
	_restore_initial_camera_pose_if_available()
	_presentation_mode_active = false
	_presentation_frames.clear()
	_presentation_current_index = 0
	_timed_playback_start_index = 0
	_presentation_is_playing_timed = false
	_presentation_initial_camera_position = Vector3.ZERO
	_presentation_initial_camera_rotation = Quaternion.IDENTITY
	_has_presentation_initial_camera_pose = false
	var host_to_close: Control = _hidden_host_window
	_hidden_host_window = null
	if host_to_close != null and is_instance_valid(host_to_close):
		if host_to_close.has_method("close_window"):
			host_to_close.call_deferred("close_window")
		else:
			host_to_close.queue_free()
	if BV != null and BV.UI != null:
		BV.UI.camera_bar.hide_camera_presentation_overlay()
	# Re-apply on the next frame to guard against any late camera updates from animation teardown.
	call_deferred("_restore_initial_camera_pose_if_available")
	_presentation_close_in_progress = false


func _restore_initial_camera_pose_if_available() -> void:
	if _camera == null or not _has_presentation_initial_camera_pose:
		return
	_camera.position = _presentation_initial_camera_position
	_camera.quaternion = _presentation_initial_camera_rotation

func _append_camera_transform(cam_position: Vector3, cam_rotation: Quaternion) -> void:
	var tran_time_node: FloatInput = get_node("../TransitionTime/transition_time") as FloatInput
	var counter: IntInput = $HBoxContainer/num_animation_points
	_stored_positions.append(cam_position)
	_stored_rotations.append(cam_rotation)
	_stored_times.append(tran_time_node.current_float)
	counter.current_int += 1

func _export_index_as_dict(index: int) -> Dictionary:
	return {
		"position": FEAGIUtils.vector3_to_array(_stored_positions[index]),
		"rotation": FEAGIUtils.quaternion_to_array(_stored_rotations[index]),
		"time": _stored_times[index]
	}
