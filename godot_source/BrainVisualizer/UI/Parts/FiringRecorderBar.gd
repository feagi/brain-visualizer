extends UIPart
class_name FiringRecorderBar
## The bar that records which neurons of the selected areas fire.


var area_firing_recorder: AreaFiringVoxelRecorder
var area_firing_recorder_layer: CanvasLayer
var _area_firing_recorder_status_label: Label
var _area_firing_recorder_areas_label: Label
var _area_firing_recorder_start_button: Button
var _area_firing_recorder_stop_button: Button
var _area_firing_recorder_close_button: Button
var area_firing_recorder_wanted: bool = false ## Inspect > Area Firing Recorder
var _panel: PanelContainer


func needed_height() -> float:
	return _panel.get_combined_minimum_size().y + 8.0 if _panel != null and area_firing_recorder_wanted else 0.0


func shown_rect() -> Rect2:
	return _panel.get_global_rect() if _panel != null and area_firing_recorder_wanted else Rect2()


## Returns how high up in the view it reaches.
func place(above: float) -> float:
	return place_in_corner(_panel, above) if _panel != null and area_firing_recorder_wanted else above


## Floating panel that records which neurons of the selected areas fire.
func setup_area_firing_recorder_overlay() -> void:
	area_firing_recorder = AreaFiringVoxelRecorder.new()
	area_firing_recorder.recording_state_changed.connect(_on_area_firing_recorder_recording_state_changed)
	area_firing_recorder.accumulation_updated.connect(_refresh_area_firing_recorder_overlay)
	area_firing_recorder_layer = CanvasLayer.new()
	area_firing_recorder_layer.name = "AreaFiringRecorderLayer"
	area_firing_recorder_layer.layer = 1
	area_firing_recorder_layer.visible = false
	var host := Control.new()
	host.name = "AreaFiringRecorderHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "AreaFiringRecorderPanel"
	panel.focus_mode = Control.FOCUS_NONE
	_panel = panel
	var content := VBoxContainer.new()
	content.name = "AreaFiringRecorderContent"
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override(&"separation", 8)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 10.0
	content.offset_top = 10.0
	content.offset_right = -10.0
	content.offset_bottom = -10.0
	var title_row := HBoxContainer.new()
	title_row.name = "AreaFiringRecorderTitleRow"
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override(&"separation", 8)
	var title := Label.new()
	title.name = "AreaFiringRecorderTitle"
	title.text = "Area Firing Recorder"
	title.add_theme_font_size_override(&"font_size", 18)
	title.add_theme_color_override(&"font_color", UIColors.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_area_firing_recorder_close_button = Button.new()
	_area_firing_recorder_close_button.name = "AreaFiringRecorderClose"
	_area_firing_recorder_close_button.text = "X"
	_area_firing_recorder_close_button.tooltip_text = "Hide area firing recorder panel"
	_area_firing_recorder_close_button.focus_mode = Control.FOCUS_NONE
	_area_firing_recorder_close_button.custom_minimum_size = Vector2(42.0, 32.0)
	_area_firing_recorder_close_button.pressed.connect(_on_area_firing_recorder_close_pressed)
	title_row.add_child(title)
	title_row.add_child(_area_firing_recorder_close_button)
	_area_firing_recorder_areas_label = Label.new()
	_area_firing_recorder_areas_label.name = "AreaFiringRecorderAreas"
	_area_firing_recorder_areas_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_area_firing_recorder_areas_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	_area_firing_recorder_status_label = Label.new()
	_area_firing_recorder_status_label.name = "AreaFiringRecorderStatus"
	_area_firing_recorder_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_area_firing_recorder_status_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	var button_row := HBoxContainer.new()
	button_row.name = "AreaFiringRecorderButtons"
	button_row.add_theme_constant_override(&"separation", 8)
	_area_firing_recorder_start_button = make_bar_button(
		"AreaFiringRecorderStart",
		"Start Recording",
		"Record fired voxels for selected cortical areas"
	)
	_area_firing_recorder_start_button.pressed.connect(_on_area_firing_recorder_start_pressed)
	_area_firing_recorder_stop_button = make_bar_button(
		"AreaFiringRecorderStop",
		"Stop + Copy",
		"Stop recording and copy captured voxels JSON to clipboard"
	)
	_area_firing_recorder_stop_button.pressed.connect(_on_area_firing_recorder_stop_pressed)
	button_row.add_child(_area_firing_recorder_start_button)
	button_row.add_child(_area_firing_recorder_stop_button)
	content.add_child(title_row)
	content.add_child(_area_firing_recorder_areas_label)
	content.add_child(_area_firing_recorder_status_label)
	content.add_child(button_row)
	panel.add_child(content)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	style_panel.set_content_margin_all(10)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	area_firing_recorder_layer.add_child(host)
	ui.add_child(area_firing_recorder_layer)
	_refresh_area_firing_recorder_overlay()


## Records what is selected. While it runs, the selection can change.
func show_area_firing_recorder(shown: bool) -> void:
	area_firing_recorder_wanted = shown
	if not shown and area_firing_recorder != null:
		area_firing_recorder.cancel_recording()
	on_selection_highlighted_objects_changed([])
	if ui._window_manager != null:
		ui._window_manager.fit_windows.call_deferred() # open windows make way


func on_selection_highlighted_objects_changed(_objects: Array[GenomeObject]) -> void:
	if area_firing_recorder == null:
		return
	if area_firing_recorder_wanted and not area_firing_recorder.is_recording():
		var areas: Array[AbstractCorticalArea] = ui._selection_system.get_highlighted_cortical_areas()
		area_firing_recorder.set_monitored_areas(areas)
		for area in areas:
			if not area.friendly_name_updated.is_connected(_on_area_renamed):
				area.friendly_name_updated.connect(_on_area_renamed)
	_refresh_area_firing_recorder_overlay()


func _on_area_renamed(_new_name: StringName) -> void:
	_refresh_area_firing_recorder_overlay()


func _refresh_area_firing_recorder_overlay() -> void:
	if area_firing_recorder_layer == null or area_firing_recorder == null:
		return
	area_firing_recorder_layer.visible = area_firing_recorder_wanted
	ui.connection_inspector.place_corner.call_deferred()
	if not area_firing_recorder_wanted:
		return
	if _area_firing_recorder_areas_label != null:
		_area_firing_recorder_areas_label.text = area_firing_recorder.get_area_summary_text()
	if _area_firing_recorder_status_label != null:
		_area_firing_recorder_status_label.text = area_firing_recorder.get_status_text()
	if _area_firing_recorder_start_button != null:
		_area_firing_recorder_start_button.disabled = area_firing_recorder.is_recording() or area_firing_recorder.get_monitored_area_count() == 0
	if _area_firing_recorder_stop_button != null:
		_area_firing_recorder_stop_button.disabled = not area_firing_recorder.is_recording()


func _on_area_firing_recorder_start_pressed() -> void:
	if area_firing_recorder == null:
		return
	if not area_firing_recorder.start_recording():
		return
	_refresh_area_firing_recorder_overlay()


func _on_area_firing_recorder_stop_pressed() -> void:
	if area_firing_recorder == null:
		return
	var payload: Dictionary = area_firing_recorder.stop_recording()
	var payload_json: String = JSON.stringify(payload, "\t")
	DisplayServer.clipboard_set(payload_json)
	if BV != null and BV.NOTIF != null:
		var area_count: int = int(payload.get("area_count", 0))
		var total_count: int = int(payload.get("total_voxel_count", 0))
		BV.NOTIF.add_notification(
			"Stopped recording. Copied %d neurons that fired, from %d areas." % [total_count, area_count]
		)
	_refresh_area_firing_recorder_overlay()


func _on_area_firing_recorder_close_pressed() -> void:
	show_area_firing_recorder(false)


func _on_area_firing_recorder_recording_state_changed(_is_recording: bool) -> void:
	_refresh_area_firing_recorder_overlay()


func reset_area_firing_recorder_state() -> void:
	show_area_firing_recorder(false)
