extends UIPart
class_name VoxelCapture
## Copying and pasting selected neurons, and the panel that lists them.


var voxel_capture_wanted: bool = false ## Inspect > Voxel Selection Capture
var voxel_capture_layer: CanvasLayer
var _voxel_capture_summary_label: Label
var _voxel_capture_preview_text: TextEdit
var _voxel_capture_copy_button: Button
var _voxel_capture_close_button: Button
var voxel_capture_selected_by_area: Dictionary[StringName, Dictionary] = {}
const VOXEL_CAPTURE_MIN_VISIBLE_VOXELS: int = 2
const PREVIEW_HEIGHT: float = 150.0
var _panel: PanelContainer


func shown_rect() -> Rect2:
	return _panel.get_global_rect() if _panel != null and voxel_capture_wanted else Rect2()


## Returns how high up in the view it reaches. [param left_over]: what the panels above it need.
func place(above: float, left_over: float) -> float:
	if _panel == null or not voxel_capture_wanted:
		return above
	_voxel_capture_preview_text.custom_minimum_size.y = 0.0
	var room: float = (_panel.get_parent() as Control).size.y - above - left_over - _panel.get_combined_minimum_size().y
	_voxel_capture_preview_text.custom_minimum_size.y = clampf(room, 30.0, PREVIEW_HEIGHT * ui.theming.loaded_theme_scale.x)
	return place_in_corner(_panel, above)


## Floating bottom-right voxel capture panel for Shift+click neuron selections.
func setup_voxel_capture_overlay() -> void:
	voxel_capture_layer = CanvasLayer.new()
	voxel_capture_layer.name = "VoxelCaptureLayer"
	voxel_capture_layer.layer = 1 # behind the windows
	voxel_capture_layer.visible = false
	var host := Control.new()
	host.name = "VoxelCaptureHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.name = "VoxelCapturePanel"
	panel.focus_mode = Control.FOCUS_NONE
	_panel = panel
	var content := VBoxContainer.new()
	content.name = "VoxelCaptureContent"
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override(&"separation", 8)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 10.0
	content.offset_top = 10.0
	content.offset_right = -10.0
	content.offset_bottom = -10.0
	var title_row := HBoxContainer.new()
	title_row.name = "VoxelCaptureTitleRow"
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override(&"separation", 8)
	var title := Label.new()
	title.name = "VoxelCaptureTitle"
	title.text = "Voxel Selection Capture"
	title.add_theme_font_size_override(&"font_size", 18)
	title.add_theme_color_override(&"font_color", UIColors.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voxel_capture_close_button = Button.new()
	_voxel_capture_close_button.name = "VoxelCaptureClose"
	_voxel_capture_close_button.text = "X"
	_voxel_capture_close_button.tooltip_text = "Hide voxel capture panel"
	_voxel_capture_close_button.focus_mode = Control.FOCUS_NONE
	_voxel_capture_close_button.custom_minimum_size = Vector2(42.0, 32.0)
	_voxel_capture_close_button.pressed.connect(_on_voxel_capture_close_pressed)
	title_row.add_child(title)
	title_row.add_child(_voxel_capture_close_button)
	_voxel_capture_summary_label = Label.new()
	_voxel_capture_summary_label.name = "VoxelCaptureSummary"
	_voxel_capture_summary_label.text = "0 neurons from 0 areas"
	_voxel_capture_summary_label.add_theme_color_override(&"font_color", UIColors.TEXT_DIM)
	_voxel_capture_preview_text = TextEdit.new()
	_voxel_capture_preview_text.name = "VoxelCapturePreview"
	_voxel_capture_preview_text.editable = false
	_voxel_capture_preview_text.selecting_enabled = true
	_voxel_capture_preview_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_voxel_capture_preview_text.custom_minimum_size = Vector2(0.0, 150.0)
	_voxel_capture_preview_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var preview_style := StyleBoxFlat.new()
	preview_style.bg_color = UIColors.FIELD
	preview_style.border_color = UIColors.BORDER
	preview_style.set_border_width_all(1)
	preview_style.set_corner_radius_all(8)
	preview_style.content_margin_left = 12.0
	preview_style.content_margin_right = 10.0
	preview_style.content_margin_top = 10.0
	preview_style.content_margin_bottom = 10.0
	_voxel_capture_preview_text.add_theme_stylebox_override(&"normal", preview_style)
	var preview_focus_style: StyleBoxFlat = preview_style.duplicate() as StyleBoxFlat
	preview_focus_style.border_color = UIColors.BORDER_STRONG
	_voxel_capture_preview_text.add_theme_stylebox_override(&"focus", preview_focus_style)
	_voxel_capture_preview_text.text = "No neurons selected yet.\n\nHold Shift and click neurons to select them."
	_voxel_capture_copy_button = make_bar_button(
		"VoxelCaptureCopyJSON",
		"Copy selections to clipboard",
		"Copy selected voxels JSON to clipboard"
	)
	_voxel_capture_copy_button.pressed.connect(_on_voxel_capture_copy_pressed)
	content.add_child(title_row)
	content.add_child(_voxel_capture_summary_label)
	content.add_child(_voxel_capture_preview_text)
	content.add_child(_voxel_capture_copy_button)
	panel.add_child(content)
	var style_panel := StyleBoxFlat.new()
	style_panel.bg_color = UIColors.FLOATING
	style_panel.border_color = UIColors.BORDER_STRONG
	style_panel.set_border_width_all(2)
	style_panel.set_corner_radius_all(12)
	style_panel.set_content_margin_all(10)
	panel.add_theme_stylebox_override(&"panel", style_panel)
	host.add_child(panel)
	voxel_capture_layer.add_child(host)
	ui.add_child(voxel_capture_layer)


func connect_voxel_capture_signals_to_root_bm() -> void:
	if ui.temp_root_bm == null or not is_instance_valid(ui.temp_root_bm):
		return
	if not ui.temp_root_bm.cortical_area_selected_neurons_changed.is_connected(_on_voxel_capture_selection_changed):
		ui.temp_root_bm.cortical_area_selected_neurons_changed.connect(_on_voxel_capture_selection_changed)


func disconnect_voxel_capture_signals_from_root_bm() -> void:
	if ui.temp_root_bm == null or not is_instance_valid(ui.temp_root_bm):
		return
	if ui.temp_root_bm.cortical_area_selected_neurons_changed.is_connected(_on_voxel_capture_selection_changed):
		ui.temp_root_bm.cortical_area_selected_neurons_changed.disconnect(_on_voxel_capture_selection_changed)


func _on_voxel_capture_selection_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i]) -> void:
	if area == null:
		return
	var area_id: StringName = area.cortical_ID
	if selected_neuron_coordinates.is_empty():
		voxel_capture_selected_by_area.erase(area_id)
		refresh_voxel_capture_overlay()
		return
	var encoded_voxels: Array[Array] = []
	for voxel in selected_neuron_coordinates:
		encoded_voxels.append([voxel.x, voxel.y, voxel.z])
	voxel_capture_selected_by_area[area_id] = {
		"friendly_name": String(area.friendly_name),
		"voxels": encoded_voxels
	}
	refresh_voxel_capture_overlay()


func _build_voxel_capture_payload() -> Dictionary:
	var by_cortical_id: Dictionary = {}
	var areas: Array[Dictionary] = []
	var area_keys: Array[StringName] = voxel_capture_selected_by_area.keys()
	area_keys.sort()
	var total_voxels: int = 0
	for area_id in area_keys:
		var info: Dictionary = voxel_capture_selected_by_area[area_id]
		var voxels: Array = info.get("voxels", [])
		total_voxels += voxels.size()
		by_cortical_id[String(area_id)] = voxels
		areas.append({
			"cortical_id": String(area_id),
			"friendly_name": String(info.get("friendly_name", "")),
			"voxel_count": voxels.size(),
			"voxels": voxels,
		})
	return {
		"area_count": area_keys.size(),
		"total_voxel_count": total_voxels,
		"by_cortical_id": by_cortical_id,
		"areas": areas,
	}


func _build_voxel_capture_display_text(payload: Dictionary) -> String:
	var areas: Array = payload.get("areas", [])
	if areas.is_empty():
		return "No neurons selected yet.\n\nHold Shift and click neurons to select them."
	var lines: PackedStringArray = []
	lines.append("Selections by area:")
	lines.append("")
	for area_entry in areas:
		var cortical_id: String = String(area_entry.get("cortical_id", ""))
		var friendly_name: String = String(area_entry.get("friendly_name", ""))
		var voxel_count: int = int(area_entry.get("voxel_count", 0))
		var voxels: Array = area_entry.get("voxels", [])
		var title: String = "- %s: %d neuron%s" % [friendly_name if not friendly_name.is_empty() else cortical_id, voxel_count, "" if voxel_count == 1 else "s"]
		lines.append(title)
		var voxel_line_parts: PackedStringArray = []
		for voxel in voxels:
			if voxel is Array and (voxel as Array).size() >= 3:
				voxel_line_parts.append("(%s,%s,%s)" % [str(voxel[0]), str(voxel[1]), str(voxel[2])])
		if voxel_line_parts.is_empty():
			lines.append("  (none)")
		else:
			lines.append("  " + ", ".join(voxel_line_parts))
		lines.append("")
	return "\n".join(lines).strip_edges()


func refresh_voxel_capture_overlay() -> void:
	if voxel_capture_layer == null:
		return
	var payload: Dictionary = _build_voxel_capture_payload()
	var total_areas: int = int(payload.get("area_count", 0))
	var total_voxels: int = int(payload.get("total_voxel_count", 0))
	voxel_capture_layer.visible = voxel_capture_wanted
	ui.connection_inspector.place_corner()
	if total_voxels < VOXEL_CAPTURE_MIN_VISIBLE_VOXELS:
		if _voxel_capture_summary_label != null:
			_voxel_capture_summary_label.text = "%d neurons from %d areas" % [total_voxels, total_areas]
		if _voxel_capture_preview_text != null:
			_voxel_capture_preview_text.text = "Select at least 2 voxels to show capture details."
		if _voxel_capture_copy_button != null:
			_voxel_capture_copy_button.disabled = true
		return
	if _voxel_capture_summary_label != null:
		_voxel_capture_summary_label.text = "%d neurons from %d areas" % [total_voxels, total_areas]
	if _voxel_capture_preview_text != null:
		_voxel_capture_preview_text.text = _build_voxel_capture_display_text(payload)
	if _voxel_capture_copy_button != null:
		_voxel_capture_copy_button.disabled = false


func show_voxel_capture(shown: bool) -> void:
	voxel_capture_wanted = shown
	refresh_voxel_capture_overlay()
	ui._window_manager.fit_windows.call_deferred() # open windows make way


func _get_voxel_capture_total_selected_count() -> int:
	var payload: Dictionary = _build_voxel_capture_payload()
	return int(payload.get("total_voxel_count", 0))


func can_copy_voxels_from_selection() -> bool:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if KeybindCatalog.focus_blocks_keybinds(focus_owner):
		return false
	return _get_voxel_capture_total_selected_count() > 0


func copy_selected_voxels_to_clipboard() -> bool:
	if voxel_capture_selected_by_area.is_empty():
		return false
	var payload: Dictionary = _build_voxel_capture_payload()
	var total_count: int = int(payload.get("total_voxel_count", 0))
	if total_count == 0:
		return false
	var payload_json: String = JSON.stringify(payload, "\t")
	DisplayServer.clipboard_set(payload_json)
	if BV != null and BV.NOTIF != null:
		var area_count: int = int(payload.get("area_count", 0))
		BV.NOTIF.add_notification("Copied %d neuron%s from %d area%s." % [total_count, "" if total_count == 1 else "s", area_count, "" if area_count == 1 else "s"])
	return true


func _on_voxel_capture_copy_pressed() -> void:
	copy_selected_voxels_to_clipboard()


func _on_voxel_capture_close_pressed() -> void:
	show_voxel_capture(false)


# CRITICAL: Central voxel selection handlers for QuickConnect functionality
# These receive signals ONLY from brain region tab monitors and forward to main monitor
# Main monitor does NOT connect to these handlers to avoid infinite recursion

## Central handler for full neuron selection state changes (used by QuickConnect)
func handle_voxel_selection_changed(area: AbstractCorticalArea, selected_neuron_coordinates: Array[Vector3i]) -> void:
	# Re-emit this signal through the main brain monitor so QuickConnect systems receive it
	# This is only called by brain region tab monitors, never by the main monitor
	if ui.temp_root_bm:
		ui.temp_root_bm.cortical_area_selected_neurons_changed.emit(area, selected_neuron_coordinates)


## Central handler for individual voxel selection changes (used by QuickConnectNeuron)
func handle_voxel_selection_changed_delta(area: AbstractCorticalArea, neuron_coordinate: Vector3i, is_added: bool) -> void:
	# Re-emit this signal through the main brain monitor so QuickConnectNeuron receives it
	# This is only called by brain region tab monitors, never by the main monitor
	if ui.temp_root_bm:
		ui.temp_root_bm.cortical_area_selected_neurons_changed_delta.emit(area, neuron_coordinate, is_added)


## Central handler for "clear all selected voxels" actions from any Brain Monitor.
func handle_voxel_selection_cleared() -> void:
	voxel_capture_selected_by_area.clear()
	refresh_voxel_capture_overlay()


func _can_paste_voxels_to_brain_monitor() -> bool:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if KeybindCatalog.focus_blocks_keybinds(focus_owner):
		return false
	if ui.views.active_hover_bm == null or not is_instance_valid(ui.views.active_hover_bm):
		return false
	return ui.views.active_hover_bm.scene_pointer.brain_monitor_mouse_context_cortical_id() != &""


## Pastes the copied neurons into the area under the pointer, else into the selected one.
func try_paste_clipboard_voxels_to_hovered_area() -> bool:
	var bm: UI_BrainMonitor_3DScene = ui.views.active_hover_bm if _can_paste_voxels_to_brain_monitor() else null
	var target_area_id: StringName = bm.scene_pointer.brain_monitor_mouse_context_cortical_id() if bm != null else &""
	var picked := GenomeObject.filter_cortical_areas(ui.selection_system.get_highlighted())
	if bm == null and picked.size() == 1 and not KeybindCatalog.focus_blocks_keybinds(get_viewport().gui_get_focus_owner()):
		var front := ui.views.get_active_brain_monitor()
		if front != null and front.get_cortical_area_visualization(String(picked[0].cortical_ID)) != null:
			bm = front
			target_area_id = picked[0].cortical_ID
	if bm == null:
		if not KeybindCatalog.focus_blocks_keybinds(get_viewport().gui_get_focus_owner()):
			ui._notification_system.add_notification("There are no copied neurons to paste. Copy some with Ctrl+C first." \
					if VoxelClipboardPayload.parse_from_clipboard_text(DisplayServer.clipboard_get()).is_empty() \
					else "Point at an area in a 3D view or select one, then press Ctrl+V to paste the neurons there.")
		return false
	var clipboard_payload: Dictionary = VoxelClipboardPayload.parse_from_clipboard_text(DisplayServer.clipboard_get())
	if clipboard_payload.is_empty():
		ui._notification_system.add_notification("There are no copied neurons to paste. Copy some with Ctrl+C first.")
		return false
	var union_voxels: Array[Vector3i] = VoxelClipboardPayload.union_all_voxels(clipboard_payload)
	if union_voxels.is_empty():
		return false
	var copied := union_voxels.size()
	union_voxels = VoxelClipboardPayload.fitting(union_voxels, bm.get_cortical_area_visualization(String(target_area_id)).cortical_area.dimensions_3D)
	if union_voxels.is_empty():
		ui._notification_system.add_notification("None of the copied neurons fit into this area.")
		return true
	var apply_result: Dictionary = bm.apply_voxels_to_cortical_area_selection(target_area_id, union_voxels)
	var added_count: int = int(apply_result.get("added_count", 0))
	if added_count == 0:
		return false
	var target_area: AbstractCorticalArea = bm.get_cortical_area_visualization(String(target_area_id)).cortical_area
	var area_label: String = String(target_area.friendly_name) if target_area != null and not String(target_area.friendly_name).is_empty() else String(target_area_id)
	if BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification(
			"Pasted %d neuron%s into %s." % [added_count, "" if added_count == 1 else "s", area_label] \
			+ ("" if union_voxels.size() == copied else " %d of %d did not fit." % [copied - union_voxels.size(), copied])
		)
	return true
