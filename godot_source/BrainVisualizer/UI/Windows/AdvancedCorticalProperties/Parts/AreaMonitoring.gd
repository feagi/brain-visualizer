extends PropertiesPart
class_name AreaMonitoring
## The Monitoring section.


# NOTE: This section works differently since the membrane / synaptic monitoring refer to seperate endpoints

@export var section_cortical_area_monitoring: VerticalCollapsibleHiding
@export var membrane_toggle: ToggleButton
@export var post_synaptic_toggle: ToggleButton
@export var render_activity_toggle: ToggleButton
@export var button_monitoring_send: Button


func init_monitoring() -> void:
	button_monitoring_send.pressed.connect(_montoring_update_button_pressed)
	post_synaptic_toggle.disabled = !FeagiCore.feagi_local_cache.influxdb_availability
	membrane_toggle.disabled = !FeagiCore.feagi_local_cache.influxdb_availability
	for toggle: ToggleButton in [render_activity_toggle, post_synaptic_toggle, membrane_toggle]:
		toggle.pressed.connect(_montoring_update_button_pressed)
	


func refresh_from_cache_monitoring() -> void:
	if FeagiCore.feagi_local_cache.influxdb_availability:
		panel.fields.update_control_with_value_from_areas(membrane_toggle, "", "is_monitoring_membrane_potential")
		panel.fields.update_control_with_value_from_areas(post_synaptic_toggle, "", "is_monitoring_synaptic_potential")
	panel.fields.update_control_with_value_from_areas(render_activity_toggle, "", "cortical_visibility")


func _montoring_update_button_pressed() -> void:
	panel.edits.commit_focused_editor()
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot send monitoring update - FeagiCore or requests not available")
		return
	
	#TODO this only works for single areas, improve
	FeagiCore.requests.neurons.toggle_membrane_monitoring(panel.cortical_area_refs, membrane_toggle.button_pressed)
	FeagiCore.requests.neurons.toggle_synaptic_monitoring(panel.cortical_area_refs, post_synaptic_toggle.button_pressed)
	FeagiCore.requests.areas.update_cortical_areas(panel.cortical_area_refs, {"cortical_visibility": render_activity_toggle.button_pressed})
	button_monitoring_send.disabled = true
