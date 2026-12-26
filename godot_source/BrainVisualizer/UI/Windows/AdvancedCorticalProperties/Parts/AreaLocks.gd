extends PropertiesPart
class_name AreaLocks
## Which fields can't be edited, because of what kind of area it is or because a modulator needs them.


func is_core_type_context() -> bool:
	# Never hardcode cortical IDs; enforce based on cortical type.
	return AbstractCorticalArea.array_oc_cortical_areas_type_identification(panel.cortical_area_refs) == AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE


## True when every selected area is the reserved power core (same ID family as [method AbstractCorticalArea.is_power_area]).
func _selection_is_only_power_core_areas() -> bool:
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return false
	for area in panel.cortical_area_refs:
		if not AbstractCorticalArea.is_power_area(area.cortical_ID):
			return false
	return true


func apply_type_based_ui_restrictions() -> void:
	# Currently only CORE has strict UI restrictions.
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return
	_apply_modulator_driver_locks()
	if !is_core_type_context():
		return
	_apply_core_type_restrictions()


func _apply_modulator_driver_locks() -> void:
	var all_drivers := true
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		all_drivers = false
	else:
		for area in panel.cortical_area_refs:
			if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
				all_drivers = false
				break
	if not all_drivers:
		return
	if panel.firing.line_Refactory_Period != null:
		panel.firing.line_Refactory_Period.editable = false
	if panel.firing.line_Consecutive_Fire_Count != null:
		panel.firing.line_Consecutive_Fire_Count.editable = false
	if panel.firing.line_Snooze_Period != null:
		panel.firing.line_Snooze_Period.editable = false
	if panel.psp.button_MP_Driven_PSP != null:
		panel.psp.button_MP_Driven_PSP.disabled = true


func _apply_core_type_restrictions() -> void:
	# Rule: on CORE areas, with the exception of the position field and connections,
	# everything else should be readonly and grayed out.
	#
	# NOTE: Connections section is already single-select only; do not disable it.
	# NOTE: Position is editable only for single-select in existing behavior; we preserve that.
	var is_single: bool = panel.cortical_area_refs.size() == 1
	
	# Summary (allow only position)
	if panel.summary.line_cortical_name != null:
		panel.summary.line_cortical_name.editable = false
	if panel.summary.region_button != null:
		panel.summary.region_button.disabled = true
	if panel.summary.device_count != null:
		panel.summary.device_count.editable = false
	if panel.summary.line_voxel_neuron_density != null:
		panel.summary.line_voxel_neuron_density.editable = false
	if panel.summary.line_synaptic_attractivity != null:
		panel.summary.line_synaptic_attractivity.editable = false
	if panel.summary.vector_dimensions_spin != null:
		panel.summary.vector_dimensions_spin.editable = false
	if panel.summary.vector_dimensions_nonspin != null:
		panel.summary.vector_dimensions_nonspin.editable = false
	if panel.summary.vector_visualization_voxel_granularity != null:
		panel.summary.vector_visualization_voxel_granularity.editable = false
	
	if panel.summary.vector_position != null and is_single:
		panel.summary.vector_position.editable = true
	
	# Apply button: keep available for position updates (it will remain disabled until a change).
	# No action required here.
	
	# Neuron Firing Parameters
	if panel.firing.button_MP_Accumulation != null:
		panel.firing.button_MP_Accumulation.disabled = true
	if panel.firing.line_Fire_Threshold != null:
		panel.firing.line_Fire_Threshold.editable = false
	if panel.firing.line_Threshold_Limit != null:
		panel.firing.line_Threshold_Limit.editable = false
	if panel.firing.line_neuron_excitability != null:
		panel.firing.line_neuron_excitability.editable = false
	if panel.firing.line_Degeneracy_Constant != null and not _selection_is_only_power_core_areas():
		panel.firing.line_Degeneracy_Constant.editable = false
	if panel.firing.line_Refactory_Period != null:
		panel.firing.line_Refactory_Period.editable = false
	if panel.firing.line_Leak_Constant != null:
		panel.firing.line_Leak_Constant.editable = false
	if panel.firing.line_Leak_Variability != null:
		panel.firing.line_Leak_Variability.editable = false
	if panel.firing.line_Consecutive_Fire_Count != null:
		panel.firing.line_Consecutive_Fire_Count.editable = false
	if panel.firing.line_Snooze_Period != null:
		panel.firing.line_Snooze_Period.editable = false
	if panel.firing.line_Threshold_Inc != null:
		panel.firing.line_Threshold_Inc.editable = false
	if panel.firing.button_firing_send != null:
		panel.firing.button_firing_send.disabled = true
	
	# Memory
	if panel.memory.line_initial_neuron_lifespan != null:
		panel.memory.line_initial_neuron_lifespan.editable = false
	if panel.memory.line_lifespan_growth_rate != null:
		panel.memory.line_lifespan_growth_rate.editable = false
	if panel.memory.line_longterm_memory_threshold != null:
		panel.memory.line_longterm_memory_threshold.editable = false
	if panel.memory.line_temporal_depth != null:
		panel.memory.line_temporal_depth.editable = false
	if panel.memory.dropdown_mp_encoding != null:
		panel.memory.dropdown_mp_encoding.disabled = true
	if panel.memory.line_mp_delta_quantization != null:
		panel.memory.line_mp_delta_quantization.editable = false
	if panel.memory.line_mp_ratio_quantization != null:
		panel.memory.line_mp_ratio_quantization.editable = false
	if panel.memory.button_memory_send != null:
		panel.memory.button_memory_send.disabled = true
	
	# Post Synaptic Potential Parameters — power core: only PSP value + uniformity editable.
	if _selection_is_only_power_core_areas():
		if panel.psp.line_PSP_Max != null:
			panel.psp.line_PSP_Max.editable = false
		if panel.psp.button_MP_Driven_PSP != null:
			panel.psp.button_MP_Driven_PSP.disabled = true
		if panel.psp.line_Post_Synaptic_Potential != null:
			# Genome may still have MP-driven PSP on; line shows "—" and must stay non-editable.
			panel.psp.line_Post_Synaptic_Potential.editable = (
				panel.psp.button_MP_Driven_PSP == null or not panel.psp.button_MP_Driven_PSP.button_pressed
			)
		if panel.psp.button_PSP_Uniformity != null:
			panel.psp.button_PSP_Uniformity.disabled = false
	else:
		if panel.psp.line_Post_Synaptic_Potential != null:
			panel.psp.line_Post_Synaptic_Potential.editable = false
		if panel.psp.line_PSP_Max != null:
			panel.psp.line_PSP_Max.editable = false
		if panel.psp.button_PSP_Uniformity != null:
			panel.psp.button_PSP_Uniformity.disabled = true
		if panel.psp.button_MP_Driven_PSP != null:
			panel.psp.button_MP_Driven_PSP.disabled = true
		if panel.psp.button_pspp_send != null:
			panel.psp.button_pspp_send.disabled = true
	
	# Monitoring
	if panel.monitoring.membrane_toggle != null:
		panel.monitoring.membrane_toggle.disabled = true
	if panel.monitoring.post_synaptic_toggle != null:
		panel.monitoring.post_synaptic_toggle.disabled = true
	if panel.monitoring.render_activity_toggle != null:
		panel.monitoring.render_activity_toggle.disabled = true
	if panel.monitoring.button_monitoring_send != null:
		panel.monitoring.button_monitoring_send.disabled = true
	
	# Danger Zone (delete/reset)
	# Use direct node lookup to avoid expanding the exported node_paths list in the .tscn.
	if panel.danger.section_dangerzone != null:
		var dz_root: Node = panel.danger.section_dangerzone
		var delete_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Delete/DeleteButton")
		if delete_btn is BaseButton:
			(delete_btn as BaseButton).disabled = true
		var reset_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Reset/ResetButton")
		if reset_btn is BaseButton:
			(reset_btn as BaseButton).disabled = true
		var reset_w_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/ResetWeights/ResetWeightsButton")
		if reset_w_btn is BaseButton:
			(reset_w_btn as BaseButton).disabled = true
	if panel.homeostasis.button_rml_apply != null:
		panel.homeostasis.button_rml_apply.disabled = true
	if panel.homeostasis.rml_toggle_enabled != null:
		panel.homeostasis.rml_toggle_enabled.disabled = true
	panel.homeostasis.rml_apply_homeostatic_param_block_state()
