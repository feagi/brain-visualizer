extends PropertiesPart
class_name AreaHomeostasis
## The leak that follows how often the area fires.


## Programmatic `rate_modulated_leak` refresh: skip marking pending on spin/toggle updates.
var _rml_suppress_change_signals: bool = false

## True after the RML block is added to [param controls_to_hide_in_simple_mode].
var _rml_in_simple_mode_hide_list: bool = false
var _rml_root: VBoxContainer = null

## VBox for indented homeostatic numeric rows (the spins under the Enabled row).
var _rml_params_vbox: VBoxContainer = null
var rml_toggle_enabled: ToggleButton = null
var _rml_target: SpinBox = null
var _rml_tau: SpinBox = null
var _rml_gain: SpinBox = null
var _rml_leak_min: SpinBox = null
var _rml_leak_max: SpinBox = null
var _rml_every: SpinBox = null
var button_rml_apply: Button = null
var _rml_leak_warning_label: Label = null

## Leak values that cannot be sent yet, because the lowest is above the highest.
var has_refused_leak_edit: bool = false
const _RML_SECTION_NODE_NAME: NodePath = "RmlRateModulatedLeak"


func _rml_spin_list() -> Array:
	return [_rml_target, _rml_tau, _rml_gain, _rml_leak_min, _rml_leak_max, _rml_every]


func _rml_default_spin_values() -> void:
	if _rml_target:
		_rml_target.value = 0.1
	if _rml_tau:
		_rml_tau.value = 50.0
	if _rml_gain:
		_rml_gain.value = 0.2
	if _rml_leak_min:
		_rml_leak_min.value = 0.02
	if _rml_leak_max:
		_rml_leak_max.value = 0.5
	if _rml_every:
		_rml_every.value = 1.0


func ensure_rate_modulated_leak_section() -> void:
	if panel.danger.section_dangerzone == null:
		return
	var dz: Node = panel.danger.section_dangerzone.get_node_or_null(
		"VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone"
	)
	if dz == null or not (dz is VBoxContainer):
		return
	var dzv := dz as VBoxContainer
	if dzv.get_node_or_null(_RML_SECTION_NODE_NAME) != null:
		_rml_rebind_controls_from_scene(dzv.get_node(_RML_SECTION_NODE_NAME) as VBoxContainer)
		return
	var section := VBoxContainer.new()
	section.name = str(_RML_SECTION_NODE_NAME)
	var title_row := HBoxContainer.new()
	title_row.name = "RmlTitleRow"
	var title := Label.new()
	title.text = "Rate-modulated leak (homeostatic)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	rml_toggle_enabled = ToggleButton.new()
	# Match [Neuron_Firing / MP_Accumulation] — label fills left, toggle on the right
	rml_toggle_enabled.custom_minimum_size = Vector2(60, 0)
	rml_toggle_enabled.theme_type_variation = &"ToggleButton"
	rml_toggle_enabled.ignore_texture_size = true
	rml_toggle_enabled.stretch_mode = 0
	rml_toggle_enabled.size_flags_horizontal = Control.SIZE_SHRINK_END
	title_row.add_child(rml_toggle_enabled)
	section.add_child(title_row)
	var rml_indent := MarginContainer.new()
	rml_indent.name = "RmlHomeostaticParamIndent"
	rml_indent.add_theme_constant_override("margin_left", 22)
	_rml_params_vbox = VBoxContainer.new()
	_rml_params_vbox.name = "RmlHomeostaticParamRows"
	rml_indent.add_child(_rml_params_vbox)
	section.add_child(rml_indent)
	_rml_target = _make_rml_float_spin(0.0, 1.0, 0.001, 0.1)
	_rml_params_vbox.add_child(_add_rml_row("Target firing / burst", _rml_target, true, "Expected fraction of bursts (0 to 1) in which a neuron fires."))
	# Core requires tau > 0 (not >= 1), so the lower bound is the smallest step above zero.
	_rml_tau = _make_rml_float_spin(0.001, 1_000_000.0, 0.001, 50.0)
	_rml_tau.custom_arrow_step = 1.0
	_rml_params_vbox.add_child(_add_rml_row("EMA tau (bursts)", _rml_tau, true, "Time constant, in bursts, of the firing-rate moving average. Must be greater than 0."))
	_rml_gain = _make_rml_float_spin(0.0, 10.0, 0.001, 0.2)
	_rml_params_vbox.add_child(_add_rml_row("Gain", _rml_gain, true, "How strongly the leak follows the firing-rate error. Must be 0 or more."))
	_rml_leak_min = _make_rml_float_spin(0.0, 1.0, 0.001, 0.02)
	_rml_params_vbox.add_child(_add_rml_row("Leak min", _rml_leak_min, true, "Lowest leak the homeostat may set, as a fraction from 0 to 1. Must not exceed Leak max."))
	_rml_leak_max = _make_rml_float_spin(0.0, 1.0, 0.001, 0.5)
	_rml_params_vbox.add_child(_add_rml_row("Leak max", _rml_leak_max, true, "Highest leak the homeostat may set, as a fraction from 0 to 1. Must be at least Leak min."))
	# Core treats 0 as 1 for update_every_n_bursts, so BV's minimum of 1 loses nothing.
	_rml_every = _make_rml_float_spin(1.0, 1_000_000.0, 1.0, 1.0)
	_rml_every.rounded = true
	_rml_params_vbox.add_child(_add_rml_row("Update every N bursts", _rml_every, true, "The leak is adjusted once every N bursts (whole number, minimum 1; FEAGI treats 0 the same as 1)."))
	_rml_leak_warning_label = Label.new()
	_rml_leak_warning_label.name = &"RmlLeakRangeWarning"
	_rml_leak_warning_label.text = "Leak min must not exceed Leak max"
	_rml_leak_warning_label.add_theme_color_override("font_color", UIColors.ERROR)
	_rml_leak_warning_label.visible = false
	section.add_child(_rml_leak_warning_label)
	button_rml_apply = Button.new()
	button_rml_apply.name = &"RmlRateModulatedApply"
	button_rml_apply.text = "Apply Update"
	# Match other sections (e.g. Summary, Memory, Neuron Firing) — full width apply row
	button_rml_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_rml_apply.disabled = true
	section.add_child(button_rml_apply)
	var reset_node: Node = dzv.get_node_or_null("Reset")
	if reset_node != null:
		dzv.add_child(section)
		dzv.move_child(section, reset_node.get_index())
	else:
		dzv.add_child(section)
	_rml_root = section
	if not _rml_in_simple_mode_hide_list:
		panel.controls_to_hide_in_simple_mode.append(section)
		_rml_in_simple_mode_hide_list = true
	_rml_rebind_controls_from_scene(section)
	_connect_rml_ui_signals()


func _add_rml_row(label_text: String, field: Control, field_fills_width: bool = true, tooltip: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	var lab := Label.new()
	lab.text = label_text
	if not tooltip.is_empty():
		row.tooltip_text = tooltip
		lab.tooltip_text = tooltip
		field.tooltip_text = tooltip
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.custom_minimum_size.x = 180
	row.add_child(lab)
	if field is Control:
		if field_fills_width:
			field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(field)
	return row


func _make_rml_float_spin(minv: float, maxv: float, step: float, initial: float) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = minv
	sb.max_value = maxv
	sb.step = step
	sb.allow_greater = false
	sb.allow_lesser = false
	sb.value = initial
	IntSpinBox.explain_changes_of(sb)
	return sb


## Dims and disables indented homeostatic spin rows when the feature is off (or in CORE read-only context).
func rml_apply_homeostatic_param_block_state() -> void:
	if _rml_params_vbox == null or rml_toggle_enabled == null:
		return
	if _rml_root != null and not _rml_root.visible:
		return
	if panel.locks.is_core_type_context():
		rml_toggle_enabled.disabled = true
		_rml_params_vbox.modulate = UIColors.MODULATE_OFF
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = false
		return
	rml_toggle_enabled.disabled = false
	if rml_toggle_enabled.button_pressed:
		_rml_params_vbox.modulate = UIColors.MODULATE_NONE
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = true
	else:
		_rml_params_vbox.modulate = UIColors.MODULATE_OFF
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = false


func _rml_rebind_controls_from_scene(container: VBoxContainer) -> void:
	_rml_root = container
	rml_toggle_enabled = _find_rml_enable_toggle(container)
	_rml_params_vbox = container.get_node_or_null("RmlHomeostaticParamIndent/RmlHomeostaticParamRows") as VBoxContainer
	if _rml_params_vbox == null:
		_rml_params_vbox = container.get_node_or_null("RmlHomeostaticParamRows") as VBoxContainer
	_rml_target = _find_rml_spin(0)
	_rml_tau = _find_rml_spin(1)
	_rml_gain = _find_rml_spin(2)
	_rml_leak_min = _find_rml_spin(3)
	_rml_leak_max = _find_rml_spin(4)
	_rml_every = _find_rml_spin(5)
	_rml_leak_warning_label = _rml_root.find_child("RmlLeakRangeWarning", true, false) as Label
	button_rml_apply = _rml_root.find_child("RmlRateModulatedApply", true, false) as Button


func _find_rml_enable_toggle(root: VBoxContainer) -> ToggleButton:
	var tr: Node = root.get_node_or_null("RmlTitleRow")
	if tr is HBoxContainer:
		for d in (tr as HBoxContainer).get_children():
			if d is ToggleButton:
				return d as ToggleButton
	# Legacy: separate "Enabled" HBox with ToggleButton as first HBox in section
	for c in root.get_children():
		if c is HBoxContainer:
			for d in c.get_children():
				if d is ToggleButton:
					return d as ToggleButton
	return null


func _find_rml_spin(idx: int) -> SpinBox:
	var root: VBoxContainer = _rml_params_vbox
	if root == null and _rml_root != null:
		root = _rml_root
	if root == null:
		return null
	var n := 0
	for c in root.get_children():
		if c is HBoxContainer:
			for d in c.get_children():
				if d is SpinBox:
					if n == idx:
						return d as SpinBox
					n += 1
	return null


func _connect_rml_ui_signals() -> void:
	if rml_toggle_enabled and not rml_toggle_enabled.toggled.is_connected(_on_rml_toggled):
		rml_toggle_enabled.toggled.connect(_on_rml_toggled)
	for s in _rml_spin_list():
		if s != null and s is SpinBox:
			if not s.value_changed.is_connected(_on_rml_spin_value_changed):
				s.value_changed.connect(_on_rml_spin_value_changed)
			_connect_spinbox_typing_to_dirty(s)
	if button_rml_apply and not button_rml_apply.pressed.is_connected(_on_rml_apply_pressed):
		button_rml_apply.pressed.connect(_on_rml_apply_pressed)


func _connect_spinbox_typing_to_dirty(spin: SpinBox) -> void:
	var line: LineEdit = spin.get_line_edit()
	if line == null:
		return
	if line.text_changed.is_connected(_on_rml_spin_text_changed):
		return
	line.text_changed.connect(_on_rml_spin_text_changed)


func _on_rml_spin_text_changed(_text: String) -> void:
	if not _rml_suppress_change_signals:
		panel.edits.apply_later() # the box takes the number over on Enter or when it is left


func _on_rml_toggled(_button_pressed: bool) -> void:
	_on_rml_control_changed()
	rml_apply_homeostatic_param_block_state()


func _on_rml_spin_value_changed(_val: float) -> void:
	_on_rml_control_changed()


func _on_rml_apply_pressed() -> void:
	if button_rml_apply == null:
		return
	panel.edits.send_update(button_rml_apply)


func _on_rml_control_changed() -> void:
	if _rml_suppress_change_signals:
		return
	if not _rml_rate_modulated_leak_section_relevant():
		return
	if button_rml_apply == null:
		return
	if _rml_leak_range_invalid():
		panel.edits.growing_cortical_update.erase(button_rml_apply.name)
		button_rml_apply.disabled = true
		has_refused_leak_edit = true
		_rml_set_leak_warning_visible(true)
		return
	has_refused_leak_edit = false
	_rml_set_leak_warning_visible(false)
	panel.edits.growing_cortical_update[button_rml_apply.name] = _rml_build_update_dict()
	button_rml_apply.disabled = false
	panel.edits.apply_soon(button_rml_apply, AreaEdits.APPLY_DELAY_STEPS_SEC)


## True when the toggle is enabled and leak_min > leak_max (core rejects this config).
func _rml_leak_range_invalid() -> bool:
	if rml_toggle_enabled == null or _rml_leak_min == null or _rml_leak_max == null:
		return false
	return rml_toggle_enabled.button_pressed and _rml_leak_min.value > _rml_leak_max.value


func _rml_set_leak_warning_visible(show_warning: bool) -> void:
	if _rml_leak_warning_label != null:
		_rml_leak_warning_label.visible = show_warning
	if show_warning and button_rml_apply != null:
		button_rml_apply.disabled = true


func _rml_rate_modulated_leak_section_relevant() -> bool:
	if panel.cortical_area_refs == null or panel.cortical_area_refs.is_empty():
		return false
	if panel.cortical_area_refs.size() != 1:
		return false
	if panel.are_all_selected_memory_areas():
		return false
	if not panel.cortical_area_refs[0].has_neuron_firing_parameters:
		return false
	if _rml_root == null:
		return false
	return _rml_root.visible


func _rml_build_update_dict() -> Dictionary:
	return {
		"rate_modulated_leak": {
			"enabled": rml_toggle_enabled.button_pressed if rml_toggle_enabled else false,
			"target_firing_per_burst": float(_rml_target.value) if _rml_target else 0.1,
			"rate_ema_tau_bursts": float(_rml_tau.value) if _rml_tau else 50.0,
			"gain": float(_rml_gain.value) if _rml_gain else 0.2,
			"leak_min": float(_rml_leak_min.value) if _rml_leak_min else 0.02,
			"leak_max": float(_rml_leak_max.value) if _rml_leak_max else 0.5,
			"update_every_n_bursts": int(_rml_every.value) if _rml_every else 1
		}
	}


func refresh_from_cache_rate_modulated_leak() -> void:
	ensure_rate_modulated_leak_section()
	if _rml_root == null:
		return
	var vis := panel.cortical_area_refs.size() == 1
	vis = vis and not panel.are_all_selected_memory_areas()
	vis = vis and panel.cortical_area_refs[0].has_neuron_firing_parameters
	_rml_root.visible = vis
	if not vis:
		return
	_rml_suppress_change_signals = true
	var a: AbstractCorticalArea = panel.cortical_area_refs[0]
	var d: Variant = a.rate_modulated_leak
	if d is Dictionary:
		var o: Dictionary = d
		if rml_toggle_enabled:
			rml_toggle_enabled.set_toggle_no_signal(bool(o.get("enabled", false)))
		if _rml_target:
			_rml_target.value = float(o.get("target_firing_per_burst", 0.1))
		if _rml_tau:
			_rml_tau.value = float(o.get("rate_ema_tau_bursts", 50.0))
		if _rml_gain:
			_rml_gain.value = float(o.get("gain", 0.2))
		if _rml_leak_min:
			_rml_leak_min.value = float(o.get("leak_min", 0.02))
		if _rml_leak_max:
			_rml_leak_max.value = float(o.get("leak_max", 0.5))
		if _rml_every:
			_rml_every.value = float(int(o.get("update_every_n_bursts", 1)))
	else:
		if rml_toggle_enabled:
			rml_toggle_enabled.set_toggle_no_signal(false)
		_rml_default_spin_values()
	_rml_suppress_change_signals = false
	if button_rml_apply != null:
		if _rml_leak_range_invalid():
			panel.edits.growing_cortical_update.erase(button_rml_apply.name)
		button_rml_apply.disabled = not panel.edits.growing_cortical_update.has(button_rml_apply.name)
	_rml_set_leak_warning_visible(_rml_leak_range_invalid())
	rml_apply_homeostatic_param_block_state()
