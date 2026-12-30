extends UIPart
class_name CameraBar
## The bar with the buttons for camera animations.


var camera_presentation_layer: CanvasLayer
var _camera_presentation_reset_button: Button
var _camera_presentation_prev_button: Button
var _camera_presentation_play_pause_button: Button
var _camera_presentation_next_button: Button
var _camera_presentation_close_button: Button
var _camera_presentation_controller: WindowDeveloperOptionsPartCameraAnimations = null
const CameraShotLib = preload("res://addons/UI_BrainMonitor/CameraShot.gd")
var camera_shot: CameraShotLib = null


## Floating bottom-right presentation controls for camera animation checkpoints.
func setup_camera_presentation_overlay() -> void:
	camera_presentation_layer = CanvasLayer.new()
	camera_presentation_layer.name = "CameraPresentationLayer"
	camera_presentation_layer.layer = 25
	camera_presentation_layer.visible = false
	var host := Control.new()
	host.name = "CameraPresentationHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "CameraPresentationPanel"
	panel.focus_mode = Control.FOCUS_NONE
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -472.0
	panel.offset_top = -90.0
	panel.offset_right = -18.0
	panel.offset_bottom = -22.0
	var row := HBoxContainer.new()
	row.name = "ButtonRow"
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_top = 8.0
	row.offset_right = -10.0
	row.offset_bottom = -8.0
	_camera_presentation_reset_button = make_bar_button("CameraPresentationReset", "Reset", "Return to initial camera pose")
	_camera_presentation_prev_button = make_bar_button("CameraPresentationPrev", "<", "Previous checkpoint")
	_camera_presentation_play_pause_button = make_bar_button("CameraPresentationPlayPause", "Play", "Play timed animation")
	_camera_presentation_next_button = make_bar_button("CameraPresentationNext", ">", "Next checkpoint")
	_camera_presentation_close_button = make_bar_button("CameraPresentationClose", "X", "Exit presentation mode")
	_camera_presentation_reset_button.pressed.connect(_on_camera_presentation_reset_pressed)
	_camera_presentation_prev_button.pressed.connect(_on_camera_presentation_prev_pressed)
	_camera_presentation_play_pause_button.pressed.connect(_on_camera_presentation_play_pause_pressed)
	_camera_presentation_next_button.pressed.connect(_on_camera_presentation_next_pressed)
	_camera_presentation_close_button.pressed.connect(_on_camera_presentation_close_pressed)
	row.add_child(_camera_presentation_reset_button)
	row.add_child(_camera_presentation_play_pause_button)
	row.add_child(_camera_presentation_prev_button)
	row.add_child(_camera_presentation_next_button)
	row.add_child(_camera_presentation_close_button)
	panel.add_child(row)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	camera_presentation_layer.add_child(host)
	ui.add_child(camera_presentation_layer)


## The one camera service: finds circuit views, frames, orbits and plays camera paths.
func get_camera_shot() -> CameraShotLib:
	if camera_shot == null:
		camera_shot = CameraShotLib.new()
		camera_shot.name = "CameraShot"
		ui.add_child(camera_shot)
	return camera_shot


## Activates camera presentation controls and attaches them to the active camera animation controller.
func show_camera_presentation_overlay(controller: WindowDeveloperOptionsPartCameraAnimations) -> void:
	_camera_presentation_controller = controller
	if camera_presentation_layer != null:
		camera_presentation_layer.visible = controller != null


## Hides camera presentation controls and clears active camera animation controller.
func hide_camera_presentation_overlay() -> void:
	_camera_presentation_controller = null
	if camera_presentation_layer != null:
		camera_presentation_layer.visible = false


## Updates play/pause text and manual stepping availability for camera presentation controls.
func set_camera_presentation_overlay_state(is_playing_timed: bool, can_step_prev: bool, can_step_next: bool) -> void:
	if _camera_presentation_play_pause_button != null:
		_camera_presentation_play_pause_button.text = "Pause" if is_playing_timed else "Play"
		_camera_presentation_play_pause_button.tooltip_text = "Pause timed animation" if is_playing_timed else "Play timed animation"
	if _camera_presentation_prev_button != null:
		_camera_presentation_prev_button.disabled = not can_step_prev
	if _camera_presentation_next_button != null:
		_camera_presentation_next_button.disabled = not can_step_next


func _on_camera_presentation_prev_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_previous_checkpoint()


func _on_camera_presentation_reset_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_reset_to_initial()


func _on_camera_presentation_play_pause_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_toggle_play_pause()


func _on_camera_presentation_next_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_next_checkpoint()


func _on_camera_presentation_close_pressed() -> void:
	if _camera_presentation_controller != null:
		_camera_presentation_controller.presentation_close()
	else:
		hide_camera_presentation_overlay()
