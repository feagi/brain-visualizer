extends PropertiesPart
class_name AreaDangerZone
## The Danger Zone section: delete, reset, and when an area may not be deleted.


## Disables the danger-zone delete control when a connected agent still declares this area in device registrations.
func apply_agent_device_registration_delete_guard() -> void:
	if section_dangerzone == null or panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return
	var dz_root: Node = section_dangerzone
	var delete_btn: Node = dz_root.get_node_or_null(
		"VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Delete/DeleteButton"
	)
	if not (delete_btn is BaseButton):
		return
	var btn := delete_btn as BaseButton
	if not AbstractCorticalArea.can_all_areas_be_deleted(panel.cortical_area_refs):
		btn.disabled = true
		var r: String = ""
		for a in panel.cortical_area_refs:
			if not a.user_can_delete_this_area:
				r = a.user_delete_blocked_reason()
				if not r.is_empty():
					break
		btn.tooltip_text = r if not r.is_empty() else "This cortical area cannot be deleted."
	else:
		btn.disabled = false
		btn.tooltip_text = "DELETE Cortical Area"


func on_agent_capabilities_updated_for_delete_guard() -> void:
	apply_agent_device_registration_delete_guard()


## Asks FEAGI again what connected agents registered, as one may have left since it was last read.
func reload_registrations_for_delete_guard() -> void:
	if FeagiCore == null or FeagiCore.requests == null or panel.cortical_area_refs.is_empty():
		return
	var objects: Array[GenomeObject] = []
	objects.assign(panel.cortical_area_refs)
	FeagiCore.requests.agents.ensure_agent_capabilities_cached_for_delete_guard(objects)


@export var section_dangerzone: VerticalCollapsibleHiding


func _user_pressed_delete_button() -> void:
	var genome_objects: Array[GenomeObject] = []
	genome_objects.assign(panel.cortical_area_refs)
	await BV.WM.spawn_confirm_deletion(genome_objects) # the panel empties when the areas are gone


func _user_pressed_reset_button() -> void:
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot reset cortical areas - FeagiCore or requests not available")
		return
	BV.WM.confirm_memory_reset(panel.cortical_area_refs, _reset_shown_areas)


func _reset_shown_areas() -> void:
	BV.NOTIF.add_notification("Resetting cortical areas...")
	var result = await FeagiCore.requests.areas.mass_reset_cortical_areas(panel.cortical_area_refs)
	if result.has_errored:
		BV.NOTIF.add_notification("Cortical reset failed")
	else:
		BV.NOTIF.add_notification("Cortical areas reset")


## Danger-zone row "Reset learned weights" under the neuron Reset row (built in code to keep the scene untouched).
func ensure_reset_weights_row() -> void:
	if section_dangerzone == null:
		return
	var dz: Node = section_dangerzone.get_node_or_null(
		"VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone"
	)
	if dz == null or not (dz is VBoxContainer) or dz.get_node_or_null("ResetWeights") != null:
		return
	var row := HBoxContainer.new()
	row.name = "ResetWeights"
	var label := Label.new()
	label.text = "Reset learned weights (incoming)"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.tooltip_text = "Set learned synapse weights of all incoming mappings back to their initial weight. Neuron state and genome are unchanged."
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(label)
	var button := Button.new()
	button.name = "ResetWeightsButton"
	button.text = " Reset Weights "
	button.pressed.connect(_user_pressed_reset_weights_button)
	row.add_child(button)
	dz.add_child(row)
	var reset_node: Node = dz.get_node_or_null("Reset")
	if reset_node != null:
		dz.move_child(row, reset_node.get_index() + 1)


func _user_pressed_reset_weights_button() -> void:
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty() or FeagiCore == null or FeagiCore.requests == null:
		return
	var areas: Array[AbstractCorticalArea] = []
	areas.assign(panel.cortical_area_refs)
	var message: String = "Reset learned synapse weights on all incoming mappings of %d cortical area(s) to their initial weights?\nLearned weights are lost. Neuron state and genome are not changed." % areas.size()
	var popup_definition: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Reset Learned Weights",
		message,
		LearningRequests.run_reset_area_weights.bind(areas),
		"Reset Weights",
		"Cancel"
	)
	BV.WM.spawn_popup(popup_definition)
