extends PropertiesPart
class_name AreaPostSynaptic
## The Post Synaptic Potential section: what a firing neuron passes on.


@export var _section_post_synaptic_potential_parameters: VerticalCollapsibleHiding
@export var line_Post_Synaptic_Potential: FloatInput
@export var line_PSP_Max: FloatInput
@export var button_PSP_Uniformity: ToggleButton
@export var button_MP_Driven_PSP: ToggleButton
@export var button_pspp_send: Button

## Genome PSP while the line shows "—" under MP-driven PSP (runtime uses source membrane potential).
var _psp_backup_float: float = 0.0
const _PSP_LINE_PLACEHOLDER_MP_DRIVEN: String = "—"
const _PSP_TOOLTIP_BASE: String = "The amount of membrane potential increase each neuron can have on downstream neurons."
const _PSP_TOOLTIP_MP_DRIVEN: String = "MP-driven PSP uses membrane potential, not this constant. Disabled while on."


func init_psp() -> void:
	panel.fields.connect_control_to_update_button(line_Post_Synaptic_Potential, "neuron_post_synaptic_potential", button_pspp_send)
	panel.fields.connect_control_to_update_button(line_PSP_Max, "neuron_post_synaptic_potential_max", button_pspp_send)
	panel.fields.connect_control_to_update_button(button_PSP_Uniformity, "neuron_psp_uniform_distribution", button_pspp_send)
	panel.fields.connect_control_to_update_button(button_MP_Driven_PSP, "neuron_mp_driven_psp", button_pspp_send)

	button_pspp_send.pressed.connect(panel.edits.send_update.bind(button_pspp_send))
	if button_MP_Driven_PSP != null:
		button_MP_Driven_PSP.toggled.connect(_on_mp_driven_psp_toggled)


func refresh_from_cache_psp() -> void:
	panel.fields.update_control_with_value_from_areas(line_Post_Synaptic_Potential, "post_synaptic_potential_paramamters", "neuron_post_synaptic_potential")
	panel.fields.update_control_with_value_from_areas(line_PSP_Max, "post_synaptic_potential_paramamters", "neuron_post_synaptic_potential_max")
	panel.fields.update_control_with_value_from_areas(button_PSP_Uniformity, "post_synaptic_potential_paramamters", "neuron_psp_uniform_distribution")
	panel.fields.update_control_with_value_from_areas(button_MP_Driven_PSP, "post_synaptic_potential_paramamters", "neuron_mp_driven_psp")
	_capture_psp_numeric_backup_from_loaded_line()
	_apply_post_synaptic_line_for_mp_driven_state()
	line_Post_Synaptic_Potential.editable = !button_MP_Driven_PSP.button_pressed


## Genome PSP for restoring the line when MP-driven PSP is off (first selected area when values differ).
func _capture_psp_numeric_backup_from_loaded_line() -> void:
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return
	var v: Variant = panel.cortical_area_refs[0].return_property_by_name_and_section(
		"post_synaptic_potential_paramamters", "neuron_post_synaptic_potential"
	)
	_psp_backup_float = float(v)


## Keeps PSP row tooltips in sync with MP-driven mode (field, label, and row container).
func _sync_psp_post_synaptic_tooltip(mp_driven: bool) -> void:
	if line_Post_Synaptic_Potential == null:
		return
	var text: String = _PSP_TOOLTIP_MP_DRIVEN if mp_driven else _PSP_TOOLTIP_BASE
	line_Post_Synaptic_Potential.tooltip_text = text
	var row: Node = line_Post_Synaptic_Potential.get_parent()
	if row is Control:
		(row as Control).tooltip_text = text
	var label: Node = row.get_node_or_null("Label") if row != null else null
	if label is Control:
		(label as Control).tooltip_text = text


func _apply_post_synaptic_line_for_mp_driven_state() -> void:
	if line_Post_Synaptic_Potential == null:
		return
	if button_MP_Driven_PSP == null:
		_sync_psp_post_synaptic_tooltip(false)
		return
	if button_MP_Driven_PSP.button_pressed:
		line_Post_Synaptic_Potential.text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		line_Post_Synaptic_Potential.previous_text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_OFF
	else:
		line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_NONE
		_show_stored_psp()
	_sync_psp_post_synaptic_tooltip(button_MP_Driven_PSP.button_pressed)


## Several areas can have different values. Then the field says so instead of showing the first one's.
func _show_stored_psp() -> void:
	if panel.cortical_area_refs.size() > 1:
		panel.fields.update_control_with_value_from_areas(line_Post_Synaptic_Potential, "post_synaptic_potential_paramamters", "neuron_post_synaptic_potential")
	else:
		line_Post_Synaptic_Potential.set_float(_psp_backup_float)


func _on_mp_driven_psp_toggled(is_on: bool) -> void:
	if line_Post_Synaptic_Potential == null:
		return
	if is_on:
		if line_Post_Synaptic_Potential.text != _PSP_LINE_PLACEHOLDER_MP_DRIVEN: # not already masked
			_psp_backup_float = line_Post_Synaptic_Potential.current_float
		line_Post_Synaptic_Potential.text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		line_Post_Synaptic_Potential.previous_text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_OFF
	else:
		line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_NONE
		_show_stored_psp()
	line_Post_Synaptic_Potential.editable = !is_on
	_sync_psp_post_synaptic_tooltip(is_on)
