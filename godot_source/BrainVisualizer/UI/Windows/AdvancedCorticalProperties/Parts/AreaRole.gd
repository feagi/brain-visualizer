extends PropertiesPart
class_name AreaRole
## Whether the area is an input or an output of its circuit.


const IO_PRESET_INPUT: StringName = "Input"
const IO_PRESET_OUTPUT: StringName = "Output"
const IO_PRESET_INTERCONNECT: StringName = "Interconnect"
const IO_PRESET_BOTH: StringName = PortRequests.IO_PRESET_INPUT_AND_OUTPUT

## Item tooltips for the IO preset list. Each says what the role means and what picking it does.
const IO_PRESET_TOOLTIPS: Dictionary = {
	"Input": "Use this area as an input port of its circuit: other circuits can wire into it.",
	"Output": "Use this area as an output port of its circuit: it can wire out to other circuits.",
	"Interconnect": "Keep this area internal to its circuit: not an input or an output port.",
	"Input & output": "Use this area as both an input and an output port of its circuit: other circuits can wire into it and out of it.",
}
const IO_PRESET_MULTI: StringName = "Multiple Selected"

## Suppress IO preset dropdown signal while programmatically refreshing selection.
var _io_preset_refresh_silent: bool = false

## Staged Summary IO preset. Empty until the user picks a role different from the current one.
var pending_io_preset: StringName = &""

## Bumps when Apply's enabled look is recomputed so a deferred repaint cannot re-enable a later disable.
var _summary_apply_visual_generation: int = 0
@export var _dropdown_io_preset: OptionButton


func init_io_preset_dropdown() -> void:
	if _dropdown_io_preset == null:
		print("IO PRESET DEBUG: dropdown node missing in init")
		return
	_reset_io_preset_items()
	# Force a valid selection so the dropdown renders text; enabled state comes from _refresh_io_preset.
	_select_io_preset(IO_PRESET_INTERCONNECT)


func connect_io_preset_signals() -> void:
	if _dropdown_io_preset == null:
		return
	if _dropdown_io_preset is DropDown:
		var dd: DropDown = _dropdown_io_preset
		if not dd.option_changed.is_connected(_on_io_preset_option_changed):
			dd.option_changed.connect(_on_io_preset_option_changed)
	else:
		if not _dropdown_io_preset.item_selected.is_connected(_on_io_preset_item_selected_index):
			_dropdown_io_preset.item_selected.connect(_on_io_preset_item_selected_index)


func _on_io_preset_item_selected_index(index: int) -> void:
	if _io_preset_refresh_silent:
		return
	if index < 0:
		return
	_on_io_preset_user_picked(StringName(_dropdown_io_preset.get_item_text(index)))


func _on_io_preset_option_changed(_index: int, option: StringName) -> void:
	if _io_preset_refresh_silent:
		return
	_on_io_preset_user_picked(option)


## Stage an IO preset edit on the Summary Apply button. The role is sent with Apply Update.
func _on_io_preset_user_picked(option: StringName) -> void:
	if len(panel.cortical_area_refs) != 1:
		return
	var preset_data: Dictionary = _derive_io_preset_for_area(panel.cortical_area_refs[0])
	var locked: bool = bool(preset_data.get("locked", true))
	var current_preset: StringName = preset_data.get("preset", IO_PRESET_INTERCONNECT)
	if io_preset_pick_dirties_apply(current_preset, option, locked):
		pending_io_preset = option
	else:
		pending_io_preset = &""
	refresh_summary_apply_enabled_state()
	if pending_io_preset != &"":
		panel.edits.apply_soon(panel.summary.button_summary_send)


## True when a user IO preset pick should turn on Summary Apply Update.
static func io_preset_pick_dirties_apply(current_preset: StringName, picked_preset: StringName, locked: bool) -> bool:
	if locked:
		return false
	if picked_preset == &"" or picked_preset == IO_PRESET_MULTI:
		return false
	return picked_preset != current_preset


## Set Apply enabled and force a theme redraw. A single disabled assignment during an
## OptionButton popup close can leave the button painted with the disabled style.
static func set_apply_button_enabled(button: Button, enabled: bool) -> void:
	if button == null:
		return
	var want_disabled := not enabled
	button.disabled = not want_disabled
	button.disabled = want_disabled
	button.queue_redraw()


func _summary_section_has_pending_payload() -> bool:
	if panel.summary.button_summary_send == null:
		return false
	if not panel.edits.growing_cortical_update.has(panel.summary.button_summary_send.name):
		return false
	var payload: Variant = panel.edits.growing_cortical_update[panel.summary.button_summary_send.name]
	return payload is Dictionary and not (payload as Dictionary).is_empty()


## Match Summary Apply's enabled look to staged IO preset and other summary edits.
func refresh_summary_apply_enabled_state() -> void:
	if panel.summary.button_summary_send == null:
		return
	var enabled := pending_io_preset != &"" or _summary_section_has_pending_payload()
	if panel.vision.is_isvi_segment and panel.vision.isvi_would_overflow:
		enabled = false
	_summary_apply_visual_generation += 1
	var generation := _summary_apply_visual_generation
	set_apply_button_enabled(panel.summary.button_summary_send, enabled)
	if enabled:
		call_deferred("_repaint_summary_apply_button", generation)


## Second paint after the IO preset popup closes, so Apply leaves the disabled style.
func _repaint_summary_apply_button(generation: int) -> void:
	if generation != _summary_apply_visual_generation:
		return
	if panel.summary.button_summary_send == null or not is_instance_valid(panel.summary.button_summary_send):
		return
	if panel.summary.button_summary_send.disabled:
		return
	set_apply_button_enabled(panel.summary.button_summary_send, true)


## Send the staged IO preset. Returns false when FEAGI rejects the role change.
func commit_pending_io_preset() -> bool:
	var option: StringName = pending_io_preset
	if option == &"":
		return true
	if len(panel.cortical_area_refs) != 1:
		return false
	if panel.cortical_area_refs[0].current_parent_region == null:
		return false
	pending_io_preset = &""
	_summary_apply_visual_generation += 1
	if panel.summary.button_summary_send != null:
		panel.summary.button_summary_send.disabled = true
	return await _apply_io_preset_to_feagi(option)


func _apply_io_preset_to_feagi(option: StringName) -> bool:
	if not FeagiCore or not FeagiCore.requests:
		return false
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	var parent: BrainRegion = area.current_parent_region
	if parent == null:
		return false
	var result: FeagiRequestOutput = await FeagiCore.requests.ports.update_region_designated_io(parent, area.cortical_ID, option)
	if result.has_errored:
		var err_text := "IO preset update failed."
		var d: Dictionary = result.decode_response_as_dict()
		if d.has("message"):
			err_text = str(d["message"])
		elif result.response_code == 409:
			err_text = "Conflict with current connectivity or designation (HTTP 409)."
		BV.NOTIF.add_notification(err_text, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		_io_preset_refresh_silent = true
		refresh_io_preset()
		_io_preset_refresh_silent = false
		return false
	BV.NOTIF.add_notification("IO preset updated.", NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
	_io_preset_refresh_silent = true
	refresh_io_preset()
	_io_preset_refresh_silent = false
	return true


func _reset_io_preset_items() -> void:
	if _dropdown_io_preset == null:
		return
	var preset_items: Array[StringName] = [
		IO_PRESET_INPUT,
		IO_PRESET_OUTPUT,
		IO_PRESET_INTERCONNECT,
		IO_PRESET_BOTH,
	]
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset
		dropdown.options = preset_items
	else:
		_dropdown_io_preset.clear()
		for preset in preset_items:
			_dropdown_io_preset.add_item(preset)
	for i in range(_dropdown_io_preset.item_count):
		_dropdown_io_preset.set_item_disabled(i, false)
		_dropdown_io_preset.set_item_tooltip(i, String(IO_PRESET_TOOLTIPS.get(_dropdown_io_preset.get_item_text(i), "")))


func _select_io_preset(label: StringName) -> void:
	if _dropdown_io_preset == null:
		return
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset
		var index = dropdown.options.find(label)
		if index == -1:
			dropdown.options = [label]
			index = 0
		dropdown.select(index)
		dropdown.text = String(dropdown.get_item_text(index))
		return
	for i in range(_dropdown_io_preset.item_count):
		if _dropdown_io_preset.get_item_text(i) == label:
			_dropdown_io_preset.select(i)
			_dropdown_io_preset.text = String(label)
			return


func refresh_io_preset() -> void:
	if _dropdown_io_preset == null:
		print("IO PRESET DEBUG: dropdown node missing on refresh")
		return
	if len(panel.cortical_area_refs) != 1:
		if _dropdown_io_preset is DropDown:
			var dropdown: DropDown = _dropdown_io_preset
			dropdown.options = [IO_PRESET_MULTI]
			dropdown.set_item_disabled(0, true)
			dropdown.select(0)
			dropdown.text = String(dropdown.get_item_text(0))
		else:
			_dropdown_io_preset.clear()
			_dropdown_io_preset.add_item(IO_PRESET_MULTI)
			_dropdown_io_preset.set_item_disabled(0, true)
			_dropdown_io_preset.select(0)
			_dropdown_io_preset.text = String(IO_PRESET_MULTI)
		_dropdown_io_preset.disabled = true
		return

	_reset_io_preset_items()
	var area = panel.cortical_area_refs[0]
	var preset_data = _derive_io_preset_for_area(area)
	_select_io_preset(preset_data["preset"])
	_dropdown_io_preset.disabled = preset_data["locked"]
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset


func _cortical_id_in_named_list(cortical_id: StringName, ids: Array[StringName]) -> bool:
	for x in ids:
		if x == cortical_id:
			return true
	return false


func _derive_io_preset_for_area(area: AbstractCorticalArea) -> Dictionary:
	var result := {
		"preset": IO_PRESET_INTERCONNECT,
		"locked": true,
	}

	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
		result["preset"] = IO_PRESET_INPUT
		return result
	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		result["preset"] = IO_PRESET_OUTPUT
		return result

	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE:
		var core_preset = _core_preset_from_id(area.cortical_ID)
		if core_preset != "":
			result["preset"] = core_preset
		return result

	var parent_region: BrainRegion = area.current_parent_region
	if parent_region == null:
		return result

	var cid: StringName = area.cortical_ID
	var d_in: bool = _cortical_id_in_named_list(cid, parent_region.designated_inputs)
	var d_out: bool = _cortical_id_in_named_list(cid, parent_region.designated_outputs)
	var o_in: bool = _is_region_input_area(parent_region, area)
	var o_out: bool = _is_region_output_area(parent_region, area)

	if (d_in or o_in) and (d_out or o_out):
		result["preset"] = IO_PRESET_BOTH
	elif d_in or o_in:
		result["preset"] = IO_PRESET_INPUT
	elif d_out or o_out:
		result["preset"] = IO_PRESET_OUTPUT
	else:
		result["preset"] = IO_PRESET_INTERCONNECT

	result["locked"] = false
	return result


func _core_preset_from_id(cortical_id: StringName) -> StringName:
	var core_name := AbstractCorticalArea.get_special_core_area_name(cortical_id)
	if core_name == "power":
		return IO_PRESET_INPUT
	if core_name == "death" or core_name == "fatigue" or core_name == "pain" or core_name == "pleasure" or core_name == "fear" or core_name == "hope":
		return IO_PRESET_OUTPUT
	return ""


func _is_region_input_area(region: BrainRegion, area: AbstractCorticalArea) -> bool:
	for link in region.input_open_chain_links:
		if link.destination == area and area in region.contained_cortical_areas:
			return true
	for mapping in region.partial_mappings:
		if mapping.is_region_input and mapping.internal_target_cortical_area == area:
			return true
	return false


func _is_region_output_area(region: BrainRegion, area: AbstractCorticalArea) -> bool:
	for link in region.output_open_chain_links:
		if link.source == area and area in region.contained_cortical_areas:
			return true
	for mapping in region.partial_mappings:
		if not mapping.is_region_input and mapping.internal_target_cortical_area == area:
			return true
	return false
			
