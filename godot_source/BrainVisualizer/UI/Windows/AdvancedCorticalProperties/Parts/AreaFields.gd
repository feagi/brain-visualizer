extends PropertiesPart
class_name AreaFields
## Fills the fields with what the areas have, and notices when one is edited.


func update_control_with_value_from_areas(control: Control, composition_section_name: StringName, property_name: StringName) -> void:
	if control == null:
		push_error("AdvancedCorticalProperties: Attempted to update null control for property '%s'" % property_name)
		return
	if control is Vector3iField:
		var values: Array[Vector3i] = []
		for area in panel.cortical_area_refs:
			values.append(area.return_property_by_name_and_section(composition_section_name, property_name))
		(control as Vector3iField).set_common(values)
		return
	if AbstractCorticalArea.do_cortical_areas_have_matching_values_for_property(panel.cortical_area_refs, composition_section_name, property_name):
		set_control_to_value(control, panel.cortical_area_refs[0].return_property_by_name_and_section(composition_section_name, property_name))
	else:
		_set_control_as_conflicting_values(control)


func _set_control_as_conflicting_values(control: Control) -> void:
	if control is AbstractLineInput:
		(control as AbstractLineInput).set_text_as_invalid()
		return
	if control is ToggleButton:
		(control as ToggleButton).is_inbetween = true
		return
	#NOTE: Vectors only handled here temporarily


func set_control_to_value(control: Control, value: Variant) -> void:
	if control is TextInput:
		(control as TextInput).set_value_from_text(str(value))
		return
	if control is IntInput:
		(control as IntInput).set_int(value)
		return
	if control is FloatInput:
		(control as FloatInput).set_float(value)
		return
	if control is ToggleButton:
		(control as ToggleButton).set_toggle_no_signal(value)
		return
	if control is Vector3iField:
		(control as Vector3iField).current_vector = value
		return
	if control is Vector3iSpinboxField:
		(control as Vector3iSpinboxField).current_vector = value
		return
	if control is Vector3fField:
		(control as Vector3fField).current_vector = value
		return
	if control is IntSpinBox:
		(control as IntSpinBox).set_value_no_signal(float(value))
		return
	if control is DropDown:
		if value != null:
			(control as DropDown).set_option(StringName(str(value)))
		


## Wires a field to its section: a finished edit adds to what is sent.
func connect_control_to_update_button(control: Control, FEAGI_key_name: StringName, send_update_button: Button) -> void:
	if control == null:
		push_error("AdvancedCorticalProperties: Attempted to connect null control for key '%s'" % FEAGI_key_name)
		return
	if (control as Variant).has_signal("user_interacted"):
		(control as Variant).user_interacted.connect(panel.edits.apply_later)
	if control is TextInput:
		(control as TextInput).text_confirmed.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is IntInput:
		(control as IntInput).int_confirmed.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is FloatInput:
		(control as FloatInput).float_confirmed.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is ToggleButton:
		(control as ToggleButton).toggled.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3iField:
		(control as Vector3iField).user_updated_vector.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3iSpinboxField:
		(control as Vector3iSpinboxField).user_updated_vector.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3fField:
		(control as Vector3fField).user_updated_vector.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is IntSpinBox:
		(control as IntSpinBox).value_changed.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is DropDown:
		(control as DropDown).option_changed.connect(panel.edits.add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	
