extends PropertiesPart
class_name AreaCoding
## The Neuron Coding section: how an input or output turns values into firing.


func init_neuron_coding() -> void:
	if section_neuron_coding == null:
		return
	if len(panel.cortical_area_refs) != 1:
		section_neuron_coding.visible = false
		return
	section_neuron_coding.visible = true
	refresh_from_cache_neuron_coding()
	
	# Connect dropdowns
	if _dropdown_coding_signage != null:
		_dropdown_coding_signage.option_changed.connect(_on_coding_option_changed.unbind(1))
	if dropdown_coding_behavior != null:
		dropdown_coding_behavior.option_changed.connect(_on_coding_option_changed.unbind(1))
	if _dropdown_coding_type != null:
		_dropdown_coding_type.option_changed.connect(_on_coding_option_changed.unbind(1))
	
	if button_coding_send != null:
		button_coding_send.pressed.connect(panel.edits.send_update.bind(button_coding_send))


func refresh_from_cache_neuron_coding() -> void:
	if len(panel.cortical_area_refs) != 1:
		return
	var area = panel.cortical_area_refs[0]
	if area.coding_signage_options.is_empty() or area.coding_behavior_options.is_empty() or area.coding_type_options.is_empty():
		section_neuron_coding.visible = false
		return
	section_neuron_coding.visible = true
	
	if _dropdown_coding_signage != null:
		_dropdown_coding_signage.options = area.coding_signage_options
		_dropdown_coding_signage.set_option(StringName(area.coding_signage))
	if dropdown_coding_behavior != null:
		dropdown_coding_behavior.options = area.coding_behavior_options
		dropdown_coding_behavior.set_option(StringName(area.coding_behavior))
	if _dropdown_coding_type != null:
		_dropdown_coding_type.options = area.coding_type_options
		_dropdown_coding_type.set_option(StringName(area.coding_type))


func _on_coding_option_changed(_index: int) -> void:
	if button_coding_send == null:
		return
	var update_data = _build_neuron_coding_update()
	if update_data.is_empty():
		return
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	if update_data == {"coding_signage": area.coding_signage, "coding_behavior": area.coding_behavior, "coding_type": area.coding_type}:
		return
	await FeagiCore.requests.agents.ensure_agent_capabilities_cached_for_delete_guard([area])
	if panel.cortical_area_refs != [area]:
		return
	var device: String = FeagiCore.feagi_local_cache.device_that_uses(area.cortical_ID)
	if device != "":
		_ask_before_cutting_off(area, device, update_data)
		return
	_send_coding(update_data)


func _send_coding(update_data: Dictionary) -> void:
	panel.edits.growing_cortical_update[button_coding_send.name] = update_data
	button_coding_send.disabled = false
	panel.edits.apply_soon(button_coding_send)


## FEAGI makes the coding part of an area's id. A connected device keeps using the old id, for which FEAGI makes a new area.
func _ask_before_cutting_off(area: AbstractCorticalArea, device: String, update_data: Dictionary) -> void:
	var change := func() -> void:
		if panel.cortical_area_refs == [area]:
			_send_coding(update_data)
	var question: Control = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup("Change Coding",
		"%s uses %s. With another coding it is cut off from this area and gets a new, unconnected one.\n\nTo keep it working, change the coding in the device's own settings instead." % [device, area.friendly_name], change, "Change Anyway"))
	question.tree_exited.connect(func() -> void:
		if is_instance_valid(panel) and is_inside_tree() and not panel.edits.growing_cortical_update.has(button_coding_send.name):
			refresh_from_cache_neuron_coding(), CONNECT_DEFERRED)


func _build_neuron_coding_update() -> Dictionary:
	if len(panel.cortical_area_refs) != 1:
		return {}
	var area = panel.cortical_area_refs[0]
	if area.cortical_type not in [
		AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
		AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
	]:
		return {}
	
	if _dropdown_coding_signage == null or dropdown_coding_behavior == null or _dropdown_coding_type == null:
		return {}
	
	var signage = String(_dropdown_coding_signage.selected_item)
	var behavior = String(dropdown_coding_behavior.selected_item)
	var coding_type = String(_dropdown_coding_type.selected_item)
	
	return {
		"coding_signage": signage,
		"coding_behavior": behavior,
		"coding_type": coding_type
	}


func finalize_neuron_coding_update(update_data: Dictionary, area: AbstractCorticalArea) -> Dictionary:
	var signage = update_data.get("coding_signage", "")
	var behavior = update_data.get("coding_behavior", "")
	var coding_type = update_data.get("coding_type", "")
	if signage == "" or behavior == "" or coding_type == "":
		return {}
	var resolver: Object = null
	if ClassDB.class_exists("FeagiDataDeserializer"):
		resolver = ClassDB.instantiate("FeagiDataDeserializer")
	if resolver == null or not resolver.has_method("compute_io_cortical_id"):
		push_error("AdvancedCorticalProperties: FeagiDataDeserializer not available for cortical ID computation")
		return {}
	var result: Dictionary = resolver.call("compute_io_cortical_id", area.cortical_ID, signage, behavior, coding_type)
	if !result.get("success", false):
		push_error("AdvancedCorticalProperties: Failed to compute cortical ID: %s" % result.get("error", "unknown"))
		return {}
	var new_id = result.get("cortical_id", "")
	if new_id == "":
		return {}
	update_data["new_cortical_id"] = new_id
	return update_data


@export var section_neuron_coding: VerticalCollapsibleHiding
@export var _dropdown_coding_signage: DropDown
@export var dropdown_coding_behavior: DropDown
@export var _dropdown_coding_type: DropDown
@export var button_coding_send: Button
