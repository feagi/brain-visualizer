extends PropertiesPart
class_name AreaEdits
## Applies edits by itself shortly after they are made, and sends them to FEAGI.


const UPDATE_FAILED_POPUP_MIN_SIZE: Vector2i = Vector2i(440, 0)
## Refusals the user already knows of, or chose: no second message
const SAID_ALREADY: Array[StringName] = [&"NO_ROOM", &"USER_CANCELLED_RESIZE"]
var growing_cortical_update: Dictionary = {}

## An edit is sent when the user is done with it: a moment after Enter, after leaving the field or picking an option. Numbers with
## arrows and sizes with several axes wait longer, so that going from 1 to 9 or typing three axes is one change.
const APPLY_DELAY_SEC: float = 0.15
const APPLY_DELAY_STEPS_SEC: float = 0.9
signal edits_applied()
var _apply_timer: Timer = null
var _to_apply: Array[Button] = [] ## The sections that wait for being sent
var _applying: bool = false
var leaving: bool = false ## Closed, and only here until its last edits are sent


func setup_applying() -> void:
	_apply_timer = Timer.new()
	_apply_timer.one_shot = true
	_apply_timer.timeout.connect(_apply_edits)
	panel.add_child(_apply_timer)
	for field: LineEdit in panel.find_children("*", "LineEdit", true, false):
		_leave_on_enter(field)
	for spin: SpinBox in panel.find_children("*", "SpinBox", true, false):
		_leave_on_enter(spin.get_line_edit())
	for button in apply_buttons():
		button.visible = false


## Enter finishes a field, so that the next key is not typed into it (Ctrl+Z undoes the change, not the typing).
func _leave_on_enter(field: LineEdit) -> void:
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus.call_deferred())


func apply_buttons() -> Array[Button]:
	var buttons: Array[Button] = []
	for button: Button in [panel.summary.button_summary_send, panel.coding.button_coding_send, panel.firing.button_firing_send, panel.memory.button_memory_send, panel.psp.button_pspp_send,
			panel.monitoring.button_monitoring_send, panel.homeostasis.button_rml_apply]:
		if button != null:
			buttons.append(button)
	return buttons


func apply_soon(send_button: Button, delay: float = APPLY_DELAY_SEC) -> void:
	if send_button not in _to_apply:
		_to_apply.append(send_button)
	if _apply_timer != null and not leaving:
		_apply_timer.start(delay)


## Typing goes on: what was entered before waits for it.
func apply_later() -> void:
	if _apply_timer != null and not _apply_timer.is_stopped():
		_apply_timer.start(APPLY_DELAY_STEPS_SEC)


## One section after the other. What FEAGI refuses stays in its field, and its Apply button shows up to try again.
func _apply_edits() -> void:
	if _applying:
		return
	_applying = true
	while not _to_apply.is_empty():
		var send_button: Button = _to_apply.pop_front()
		await send(send_button)
		if send_button == panel.memory.button_memory_send: # answered: a refused depth waits again
			panel.memory.forgetting_under_way = false
			if send_button not in _to_apply: # an Apply pressed meanwhile is for the next send
				panel.memory.forgetting_accepted = false
		if send_button == panel.coding.button_coding_send and send_button not in _to_apply and has_unsent_edits(send_button):
			growing_cortical_update.erase(send_button.name) # a choice, nothing typed to correct: show what FEAGI really has
			panel.coding.refresh_from_cache_neuron_coding()
		send_button.visible = send_button not in _to_apply and has_unsent_edits(send_button)
		if send_button.visible: # what still waits can be applied, also after the rest of its section was sent
			send_button.disabled = false
		if send_button == panel.summary.button_summary_send and send_button not in _to_apply and not has_unsent_edits(send_button):
			panel.placement.close_previews() # the area itself shows it now
	_applying = false
	edits_applied.emit()


func has_edits_on_the_way() -> bool:
	return _applying or not _to_apply.is_empty()


## Returns when everything entered here has been sent.
func apply_now() -> void:
	commit_focused_editor()
	if _apply_timer != null:
		_apply_timer.stop()
	_apply_edits()
	if _applying:
		await edits_applied


func areas_still_exist() -> bool:
	return not panel.cortical_area_refs.is_empty() and panel.cortical_area_refs.all(func(area: Variant) -> bool:
		return is_instance_valid(area) and FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(area.cortical_ID) == area)


## The values as FEAGI has them, but never under the user's hands.
func refresh_when_free() -> void:
	if leaving or not is_inside_tree():
		return
	var focused := get_viewport().gui_get_focus_owner() as LineEdit
	if focused == null or not panel.is_ancestor_of(focused):
		panel.refresh_all_relevant()
	elif not focused.focus_exited.is_connected(refresh_when_free):
		focused.focus_exited.connect(refresh_when_free, CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func is_being_edited() -> bool:
	var focused: Control = get_viewport().gui_get_focus_owner()
	return panel.role.pending_io_preset != &"" or has_edits_on_the_way() or (focused is LineEdit and panel.is_ancestor_of(focused))


## True when the section owned by [param send_button] holds edits that were not sent to FEAGI yet.
func has_unsent_edits(send_button: Button) -> bool:
	if send_button == null:
		return false
	if send_button == panel.summary.button_summary_send:
		if panel.role.pending_io_preset != &"":
			return true
		for segment in panel.vision.isvi_all_segments:
			if segment.cortical_ID in growing_cortical_update:
				return true
	return send_button.name in growing_cortical_update


## Forgets the edits of one section after FEAGI accepted them. Other sections keep theirs, and so does what was entered since.
func _discard_sent_edits(send_button: Button, sent: Dictionary) -> void:
	var names: Array[StringName] = [send_button.name]
	if send_button == panel.summary.button_summary_send:
		for segment in panel.vision.isvi_all_segments:
			names.append(segment.cortical_ID)
	for section in names:
		var edits: Variant = growing_cortical_update.get(section)
		if not edits is Dictionary:
			continue
		for key: Variant in sent.get(section, {}):
			if edits.get(key) == sent[section][key]:
				edits.erase(key)
		if edits.is_empty():
			growing_cortical_update.erase(section)


func add_to_dict_to_send(value: Variant, send_button: Button, key_name: StringName) -> void:
	if !send_button.name in growing_cortical_update:
		growing_cortical_update[send_button.name] = {}
	if key_name == "unit_id" and panel.cortical_area_refs != null and panel.cortical_area_refs.size() == 1:
		var current_unit_id: int = panel.cortical_area_refs[0].unit_id
		var new_unit_id: int = int(value)
		if new_unit_id == current_unit_id:
			if growing_cortical_update[send_button.name].has(key_name):
				growing_cortical_update[send_button.name].erase(key_name)
			if growing_cortical_update[send_button.name].is_empty():
				growing_cortical_update.erase(send_button.name)
				send_button.disabled = true
			return
	var original_value = value
	if value is Vector3i:
		value = FEAGIUtils.vector3i_to_array(value)
	elif value is Vector3:
		value = FEAGIUtils.vector3_to_array(value)
	elif key_name == "neuron_excitability":
		# Convert from 0-100 percentage back to 0-1 range for FEAGI API
		value = float(value) / 100.0
	elif key_name == "neuron_leak_coefficient":
		# Convert from 0-100 percentage back to 0-1 range for FEAGI API
		value = float(value) / 100.0
	elif key_name == "neuron_leak_variability":
		# Convert from 0-100 percentage back to 0-1 range for FEAGI API
		value = float(value) / 100.0
	growing_cortical_update[send_button.name][key_name] = value
	if key_name == "temporal_depth": # another value is another question
		panel.memory.forgetting_accepted = false
		panel.memory.forgetting_under_way = false
	send_button.disabled = false
	apply_soon(send_button, APPLY_DELAY_STEPS_SEC if original_value is Vector3i or original_value is Vector3 or key_name in [&"unit_id", &"dev_count"] else APPLY_DELAY_SEC)


## Compact closes gaps, so a typed position would often change nothing on screen. It shows like the same move by hand.
func _show_typed_move(to: Vector3i) -> void:
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	if area.coordinates_3D == to:
		return
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		view.compact_view.hold_typed_move(area, to)
		view.framing.show_after_move(area)


## Several areas may have sizes of which the user changed only one axis: each keeps its others.
func _update_areas(update_data: Dictionary) -> FeagiRequestOutput:
	if update_data.has("parent_region_id"): # another circuit is a move, like the one in the quick menu
		var circuit: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(StringName(update_data["parent_region_id"]), null)
		update_data.erase("parent_region_id")
		var moving: Array[GenomeObject] = []
		moving.assign(panel.cortical_area_refs)
		var moved: FeagiRequestOutput = await FeagiCore.requests.circuits.move_objects_to_region(circuit, moving)
		if moved.has_errored or update_data.is_empty():
			return moved
	if not update_data.has("cortical_dimensions"):
		return await FeagiCore.requests.areas.update_cortical_areas(panel.cortical_area_refs, update_data)
	var by_size: Dictionary = {}
	for area in panel.cortical_area_refs:
		var same: Array[AbstractCorticalArea] = []
		by_size.get_or_add(panel.summary.vector_dimensions_nonspin.put_into(area.dimensions_3D), same).append(area)
	var result: FeagiRequestOutput = null
	FeagiCore.requests.changes.begin("%s of %d areas" % [GenomeChangeLog.name_for_settings(update_data.keys()), panel.cortical_area_refs.size()], panel)
	for new_size: Vector3i in by_size:
		var data: Dictionary = update_data.duplicate(true)
		data["cortical_dimensions"] = FEAGIUtils.vector3i_to_array(new_size)
		result = await FeagiCore.requests.areas.update_cortical_areas(by_size[new_size], data)
		if result.has_errored:
			break
	FeagiCore.requests.changes.end(panel)
	return result


func send_update(send_button: Button) -> void:
	commit_focused_editor()
	if send_button == panel.memory.button_memory_send: # the warning under Temporal Depth was the question
		panel.memory.forgetting_accepted = true
	apply_soon(send_button)


func send(send_button: Button) -> void:
	if not areas_still_exist():
		growing_cortical_update.clear()
		return
	var sent: Dictionary = growing_cortical_update.duplicate(true)
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot send update - FeagiCore or requests not available")
		return
	
	# CRITICAL: Block isvi updates if capacity would overflow
	if panel.vision.is_isvi_segment and panel.vision.isvi_would_overflow:
		BV.NOTIF.add_notification("This size was not applied: it needs more neurons than FEAGI has room for.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		return

	# Unit-index confirmation must be decided before any await. _confirm_unit_id_update
	# clears its skip flag as soon as this function yields.
	var waiting_for_unit_id_confirm := false
	if send_button.name in growing_cortical_update:
		var peek_payload: Variant = growing_cortical_update[send_button.name]
		if peek_payload is Dictionary and panel.unit_index.should_confirm_unit_id_update(peek_payload):
			waiting_for_unit_id_confirm = true

	if not waiting_for_unit_id_confirm and send_button == panel.summary.button_summary_send and panel.role.pending_io_preset != &"":
		var io_ok: bool = await panel.role.commit_pending_io_preset()
		if not io_ok:
			panel.role.refresh_summary_apply_enabled_state()
			return
		if not (send_button.name in growing_cortical_update):
			panel.role.refresh_summary_apply_enabled_state()
			return
	
	if send_button.name in growing_cortical_update:
		var update_data: Dictionary = growing_cortical_update[send_button.name].duplicate(true)
		if send_button == panel.firing.button_firing_send:
			panel.firing.strip_memory_inapplicable_firing_keys(update_data)
		if send_button == panel.memory.button_memory_send and update_data.has("temporal_depth") and panel.memory.differs_from_stored_temporal_depth(int(update_data["temporal_depth"])):
			if panel.memory.forgetting_accepted:
				update_data["forget_memories"] = true
				panel.memory.forgetting_accepted = false
				panel.memory.forgetting_under_way = true
			else: # never sent by itself: it waits in its field for Apply
				update_data.erase("temporal_depth")
				sent[send_button.name].erase("temporal_depth")
				if update_data.is_empty():
					send_button.disabled = false
					return
		if update_data.is_empty():
			send_button.disabled = true
			growing_cortical_update.erase(send_button.name)
			return
		if panel.unit_index.should_confirm_unit_id_update(update_data):
			panel.unit_index.show_unit_id_update_confirmation(update_data, send_button)
			return
		send_button.disabled = true
		if len(panel.cortical_area_refs) > 1:
			var area_names = []
			for area in panel.cortical_area_refs:
				area_names.append(area.cortical_ID)
			var area_names_str = ", ".join(area_names)  # Join array elements with commas
			var result: FeagiRequestOutput = await _update_areas(update_data)
			if result.has_errored and result.failed_requirement_key not in SAID_ALREADY:
				# Get detailed error information
				var error_details = result.decode_response_as_generic_error_code()
				var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
				
				# Log detailed error information
				push_error("UI: Failed to update cortical areas %s. %s" % [area_names_str, error_message])
				print("UI: Update failed for cortical areas %s" % area_names_str)
				print("UI: - Error details: %s" % error_message)
				
				# Show popup with more detailed error message
				var detailed_popup_message = "FEAGI was unable to update cortical areas %s.\n\n%s\n\nCheck console for full details." % [area_names_str, error_message]
				BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
				send_button.disabled = false # Keep the edits so the user can correct them and try again
			else:
				_discard_sent_edits(send_button, sent)
				# Refresh UI from cache to show updated values
				refresh_when_free()
		else:
			# Special handling for isvi segments - need to update all segments in the group
			if panel.vision.is_isvi_segment and len(panel.vision.isvi_all_segments) > 1:
				
				var success_count = 0
				var failed_areas = []
				# The unit number belongs to the whole unit, so it is not sent segment by segment
				if update_data.has("unit_id"):
					if not await panel.unit_index.send_unit_group_update(send_button, {"unit_id": update_data["unit_id"]}):
						send_button.disabled = false
						return
				
				FeagiCore.requests.changes.begin("", panel) # one step of undo for the whole view
				# Send updates for all segments that have changes
				for segment in panel.vision.isvi_all_segments:
					var segment_update_data: Dictionary = {}
					# isvi layout edits are stored per-segment by cortical_ID.
					# Regular control edits are stored by send button name.
					if send_button.name in growing_cortical_update:
						segment_update_data = growing_cortical_update[send_button.name].duplicate(true)
						segment_update_data.erase("unit_id")
						if send_button == panel.summary.button_summary_send: # each segment has a place, a size and a name of its own
							segment_update_data.erase("coordinates_3d")
							segment_update_data.erase("cortical_dimensions")
							if segment not in panel.cortical_area_refs:
								segment_update_data.erase("cortical_name")
					if send_button == panel.summary.button_summary_send:
						segment_update_data.merge(growing_cortical_update.get(segment.cortical_ID, {}), true)
					
					if segment_update_data.is_empty():
						continue
					var result: FeagiRequestOutput = await FeagiCore.requests.areas.update_cortical_area(segment.cortical_ID, segment_update_data)
					if result.user_declined:
						continue # their answer: the size stays, and the edit is dropped
					if result.has_errored:
						failed_areas.append(segment.cortical_ID)
					else:
						success_count += 1
				
				FeagiCore.requests.changes.end(panel)
				if len(failed_areas) > 0:
					var error_message = "Failed to update %d/%d isvi segments: %s" % [len(failed_areas), len(panel.vision.isvi_all_segments), ", ".join(failed_areas)]
					BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Partial Update Failure", error_message))
					sent.erase(send_button.name) # what did not arrive stays to be sent again
					for failed in failed_areas:
						sent.erase(failed)
				_discard_sent_edits(send_button, sent)
				# Refresh UI from cache to show updated values
				refresh_when_free()
			else:
				# Normal single area update
				var cortical_id = panel.cortical_area_refs[0].cortical_ID
				var remaining_update_data = update_data.duplicate(true)
				var group_update_data: Dictionary = {}
				if update_data.has("unit_id"):
					group_update_data["unit_id"] = update_data["unit_id"]
					remaining_update_data.erase("unit_id")
				if not group_update_data.is_empty():
					var group_success = await panel.unit_index.send_unit_group_update(send_button, group_update_data)
					if not group_success:
						send_button.disabled = false
						return
				if send_button == panel.coding.button_coding_send:
					remaining_update_data = panel.coding.finalize_neuron_coding_update(remaining_update_data, panel.cortical_area_refs[0])
					if remaining_update_data.is_empty():
						send_button.disabled = false
						return
					var new_id = remaining_update_data.get("new_cortical_id", "")
				if remaining_update_data.is_empty():
					_discard_sent_edits(send_button, sent)
					refresh_when_free()
					return
				if remaining_update_data.has("coordinates_3d"): # several areas have no common one
					_show_typed_move(FEAGIUtils.array_to_vector3i(remaining_update_data["coordinates_3d"]))
				var result: FeagiRequestOutput
				if remaining_update_data.has("parent_region_id"):
					result = await _update_areas(remaining_update_data)
				else:
					var renamed: AbstractCorticalArea = panel.cortical_area_refs[0] if remaining_update_data.has("cortical_name") else null
					var old_name: String = renamed.friendly_name if renamed != null else &""
					if renamed != null:
						FeagiCore.requests.changes.begin("rename of %s" % old_name)
					result = await FeagiCore.requests.areas.update_cortical_area(cortical_id, remaining_update_data)
					if renamed != null:
						if result.success:
							await FeagiCore.requests.modulators.follow_area_name(renamed, old_name)
						FeagiCore.requests.changes.end()
				if result.failed_requirement_key in SAID_ALREADY:
					_discard_sent_edits(send_button, sent)
					refresh_when_free()
				elif result.has_errored:
					# Get detailed error information
					var error_details = result.decode_response_as_generic_error_code()
					var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
					
					# Log detailed error information
					push_error("UI: Failed to update cortical area '%s'. %s" % [cortical_id, error_message])
					print("UI: Update failed for cortical area '%s'" % cortical_id)
					print("UI: - Error details: %s" % error_message)
					
					# Show popup with more detailed error message
					var detailed_popup_message = "FEAGI was unable to update cortical area '%s'.\n\n%s\n\nCheck console for full details." % [cortical_id, error_message]
					BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
					send_button.disabled = false # Keep the edits so the user can correct them and try again
				else:
					_discard_sent_edits(send_button, sent)
					if remaining_update_data.has("cortical_name"):
						SelectionActions.say_if_name_is_taken(str(remaining_update_data["cortical_name"]), SelectionActions.all_areas(), panel.cortical_area_refs[0])
					# Refresh UI from cache to show updated values
					refresh_when_free()


func commit_focused_editor() -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var focused: Control = vp.gui_get_focus_owner()
	if focused == null or not panel.is_ancestor_of(focused): # another window may just have opened, ready to type in
		return
	focused.release_focus()
