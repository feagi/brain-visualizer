extends PropertiesPart
class_name AreaUnitIndex
## Changing the unit index of an input or output, which moves its whole group.


var _skip_unit_id_confirmation: bool = false
var unit_id_question: WindowConfigurablePopup = null


func should_confirm_unit_id_update(update_data: Dictionary) -> bool:
	if _skip_unit_id_confirmation:
		return false
	if len(panel.cortical_area_refs) != 1:
		return false
	if not panel.are_all_io_areas():
		return false
	if not update_data.has("unit_id"):
		return false
	return true


func show_unit_id_update_confirmation(update_data: Dictionary, send_button: Button) -> void:
	var area = panel.cortical_area_refs[0]
	var taken_by := _area_with_unit_index(area, int(update_data.get("unit_id", area.unit_id)))
	if taken_by != null:
		BV.NOTIF.add_notification("Unit Index %d belongs to %s." % [int(update_data["unit_id"]), taken_by.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		_on_unit_id_answered(send_button)
		return
	var member_names = _get_unit_group_member_names(area)
	var members_text = ""
	if member_names.is_empty():
		members_text = "- (no members found)"
	else:
		members_text = "- " + "\n- ".join(member_names)
	var unit_name = String(area.friendly_name)
	if unit_name.strip_edges() == "":
		unit_name = String(area.cortical_ID)
	var current_value = str(area.unit_id)
	var new_value = str(int(update_data.get("unit_id", area.unit_id)))
	var message = "You are about to change the Unit Index of %s from %s to %s.\nBe aware that changing the Unit Index of a subunit will require the change of all subunits.\n\nHere is the list of all impacted subunits:\n%s" % [unit_name, current_value, new_value, members_text]
	var confirm_action: Callable = _confirm_unit_id_update.bind(send_button)
	var popup: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Confirm Unit Index Update",
		message,
		confirm_action,
		"Apply"
	)
	if panel.edits.leaving: # nobody is there to answer
		return
	unit_id_question = BV.WM.spawn_popup(popup)
	unit_id_question.tree_exited.connect(_on_unit_id_answered.bind(send_button), CONNECT_DEFERRED)


## An area outside the unit of [param area] that already has the id this unit would get, or null.
func _area_with_unit_index(area: AbstractCorticalArea, unit_index: int) -> AbstractCorticalArea:
	var members := _get_unit_group_members(area)
	for member in members:
		var taken: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(_compute_unit_index_cortical_id(member.cortical_ID, unit_index)), null)
		if taken != null and taken not in members:
			return taken
	return null


## Anything but Apply leaves the Unit Index as it was.
func _on_unit_id_answered(send_button: Button) -> void:
	if panel.edits.leaving or _unit_id_confirmed or not panel.edits.growing_cortical_update.has(send_button.name):
		return
	panel.edits.growing_cortical_update[send_button.name].erase("unit_id")
	if panel.edits.growing_cortical_update[send_button.name].is_empty():
		panel.edits.growing_cortical_update.erase(send_button.name)
		send_button.visible = false
	else:
		panel.edits.apply_soon(send_button)
	panel.edits.refresh_when_free()


var _unit_id_confirmed: bool = false


func _confirm_unit_id_update(send_button: Button) -> void:
	_unit_id_confirmed = true
	_skip_unit_id_confirmation = true
	await panel.edits.send(send_button)
	_skip_unit_id_confirmation = false
	_unit_id_confirmed = false
	send_button.visible = panel.edits.has_unsent_edits(send_button)


func send_unit_group_update(send_button: Button, update_data: Dictionary) -> bool:
	var area = panel.cortical_area_refs[0]
	var members = _get_unit_group_members(area)
	if members.is_empty():
		var message = "No unit group members were found for this unit. Unable to apply the Unit Index update."
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", message, "OK", AreaEdits.UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	var changes: GenomeChangeLog = FeagiCore.requests.changes
	var result: FeagiRequestOutput = null
	changes.begin("", panel) # one step of undo for the whole unit
	for member in members:
		var data: Dictionary = update_data.duplicate(true)
		if data.has("unit_id") and String(member.friendly_name).ends_with(" Unit %d" % member.unit_id): # FEAGI's own name for it
			data["cortical_name"] = String(member.friendly_name).trim_suffix(str(member.unit_id)) + str(int(data["unit_id"]))
		result = await FeagiCore.requests.areas.update_cortical_area(member.cortical_ID, data)
		if result.has_errored:
			break
	changes.end(panel)
	if result.has_errored:
		var error_details = result.decode_response_as_generic_error_code()
		var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
		push_error("UI: Failed to update unit group. %s" % error_message)
		var detailed_popup_message = "FEAGI was unable to update the unit group.\n\n%s\n\nCheck console for full details." % error_message
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", AreaEdits.UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	panel.refresh_all_relevant()
	return true


func _compute_unit_index_cortical_id(cortical_id: StringName, new_unit_id: int) -> StringName:
	if not ClassDB.class_exists("FeagiDataDeserializer"):
		push_error("AdvancedCorticalProperties: FeagiDataDeserializer not available for unit ID computation")
		return ""
	var resolver: Object = ClassDB.instantiate("FeagiDataDeserializer")
	if resolver == null or not resolver.has_method("compute_io_cortical_id_with_unit_index"):
		push_error("AdvancedCorticalProperties: compute_io_cortical_id_with_unit_index not available")
		return ""
	var result: Dictionary = resolver.call("compute_io_cortical_id_with_unit_index", cortical_id, new_unit_id)
	if not result.get("success", false):
		push_error("AdvancedCorticalProperties: Failed to compute unit index cortical ID: %s" % result.get("error", "unknown"))
		return ""
	return StringName(result.get("cortical_id", ""))


func _get_unit_group_member_names(area: AbstractCorticalArea) -> Array[String]:
	var members = _get_unit_group_members(area)
	var names: Array[String] = []
	for cortical_area in members:
		var display_name = String(cortical_area.friendly_name)
		if display_name.strip_edges() == "":
			display_name = String(cortical_area.cortical_ID)
		names.append("%s (subunit %d)" % [display_name, cortical_area.subunit_id])
	names.sort()
	return names


func _get_unit_group_members(area: AbstractCorticalArea) -> Array[AbstractCorticalArea]:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return []
	var all_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	return area.get_unit_group_members(all_areas)
		
