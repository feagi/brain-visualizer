extends PropertiesPart
class_name AreaFiring
## The Neuron Firing section: threshold, leak, refractory period and the like.


## Keys that dense LIF exposes in BV but that do not apply to memory associative sparse LIF (see feagi-npu design §10).
const _MEMORY_INAPPLICABLE_FIRING_KEYS: Array[StringName] = [
	&"neuron_mp_charge_accumulation",
	&"neuron_leak_coefficient",
	&"neuron_leak_variability",
	&"neuron_fire_threshold_increment",
]


func strip_memory_inapplicable_firing_keys(update_data: Dictionary) -> void:
	if not panel.are_all_selected_memory_areas():
		return
	for k in _MEMORY_INAPPLICABLE_FIRING_KEYS:
		update_data.erase(k)


func apply_memory_firing_parameter_rows_visibility() -> void:
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return
	var advanced := true
	if BV != null and BV.UI != null:
		advanced = BV.UI.is_in_advanced_mode
	var hide_dense_only := panel.are_all_selected_memory_areas()
	# MP accumulation is shown in simple mode for dense areas; memory LIF does not use it — hide for memory-only.
	if _firing_row_mp_accumulation != null:
		_firing_row_mp_accumulation.visible = not hide_dense_only
	# Leak / threshold increment rows are also hidden in simple mode via controls_to_hide_in_simple_mode.
	if _firing_row_leak_constant != null:
		_firing_row_leak_constant.visible = advanced and not hide_dense_only
	if _firing_row_leak_variability != null:
		_firing_row_leak_variability.visible = advanced and not hide_dense_only
	if _firing_threshold_increment_label != null:
		_firing_threshold_increment_label.visible = advanced and not hide_dense_only
	if line_Threshold_Inc != null:
		line_Threshold_Inc.visible = advanced and not hide_dense_only


@export var section_firing_parameters: VerticalCollapsibleHiding

## Whole rows hidden for memory-only selection (dense LIF parameters N/A for associative memory neurons).
@export var _firing_row_mp_accumulation: Control
@export var _firing_row_leak_constant: Control
@export var _firing_row_leak_variability: Control
@export var _firing_threshold_increment_label: Control
@export var line_Fire_Threshold: FloatInput
@export var line_Threshold_Limit: FloatInput
@export var line_neuron_excitability: IntInput
@export var line_Degeneracy_Constant: FloatInput
@export var line_Refactory_Period: IntInput
@export var line_Leak_Constant: FloatInput
@export var line_Leak_Variability: FloatInput
@export var line_Consecutive_Fire_Count: IntInput
@export var line_Snooze_Period: IntInput
@export var line_Threshold_Inc: Vector3fField
@export var button_MP_Accumulation: ToggleButton
@export var button_firing_send: Button


func init_firing_parameters() -> void:
	panel.fields.connect_control_to_update_button(button_MP_Accumulation, "neuron_mp_charge_accumulation", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Fire_Threshold, "neuron_fire_threshold", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Threshold_Limit, "neuron_firing_threshold_limit", button_firing_send)
	panel.fields.connect_control_to_update_button(line_neuron_excitability, "neuron_excitability", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Refactory_Period, "neuron_refractory_period", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Leak_Constant, "neuron_leak_coefficient", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Leak_Variability, "neuron_leak_variability", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Consecutive_Fire_Count, "neuron_consecutive_fire_count", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Snooze_Period, "neuron_snooze_period", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Threshold_Inc, "neuron_fire_threshold_increment", button_firing_send)
	panel.fields.connect_control_to_update_button(line_Degeneracy_Constant, "neuron_degeneracy_coefficient", button_firing_send)
	
	button_firing_send.pressed.connect(panel.edits.send_update.bind(button_firing_send))
	apply_memory_firing_parameter_rows_visibility()


func refresh_from_cache_firing_parameters() -> void:
	panel.fields.update_control_with_value_from_areas(button_MP_Accumulation, "neuron_firing_parameters", "neuron_mp_charge_accumulation")
	panel.fields.update_control_with_value_from_areas(line_Fire_Threshold, "neuron_firing_parameters", "neuron_fire_threshold")
	panel.fields.update_control_with_value_from_areas(line_Threshold_Limit, "neuron_firing_parameters", "neuron_firing_threshold_limit")
	panel.fields.update_control_with_value_from_areas(line_neuron_excitability, "neuron_firing_parameters", "neuron_excitability")
	panel.fields.update_control_with_value_from_areas(line_Refactory_Period, "neuron_firing_parameters", "neuron_refractory_period")
	panel.fields.update_control_with_value_from_areas(line_Leak_Constant, "neuron_firing_parameters", "neuron_leak_coefficient")
	panel.fields.update_control_with_value_from_areas(line_Leak_Variability, "neuron_firing_parameters", "neuron_leak_variability")
	panel.fields.update_control_with_value_from_areas(line_Consecutive_Fire_Count, "neuron_firing_parameters", "neuron_consecutive_fire_count")
	panel.fields.update_control_with_value_from_areas(line_Snooze_Period, "neuron_firing_parameters", "neuron_snooze_period")
	panel.fields.update_control_with_value_from_areas(line_Threshold_Inc, "neuron_firing_parameters", "neuron_fire_threshold_increment")
	panel.fields.update_control_with_value_from_areas(line_Degeneracy_Constant, "post_synaptic_potential_paramamters", "neuron_degeneracy_coefficient")
	apply_memory_firing_parameter_rows_visibility()
