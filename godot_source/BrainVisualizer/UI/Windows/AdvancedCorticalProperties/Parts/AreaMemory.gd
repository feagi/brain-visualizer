extends PropertiesPart
class_name AreaMemory
## The Memory section, with the switch that stops it learning.


var memory_section_enabled: bool # NOTE: exists so we need to renable it or not given advanced mode changes
@export var section_memory: VerticalCollapsibleHiding
@export var line_initial_neuron_lifespan: IntInput
@export var line_lifespan_growth_rate: IntInput
@export var line_longterm_memory_threshold: IntInput
@export var line_temporal_depth: IntInput
@export var dropdown_mp_encoding: DropDown
@export var _row_mp_delta_quantization: Control
@export var line_mp_delta_quantization: FloatInput
@export var _row_mp_ratio_quantization: Control
@export var line_mp_ratio_quantization: FloatInput
@export var _line_memory_neuron_cap: IntInput
@export var _dropdown_ltm_eviction: DropDown
@export var button_memory_send: Button


func init_memory() -> void:
	for line: IntInput in [line_initial_neuron_lifespan, line_lifespan_growth_rate, line_longterm_memory_threshold, line_temporal_depth, _line_memory_neuron_cap]:
		line.min_value = 1 if line == line_temporal_depth else 0
	panel.fields.connect_control_to_update_button(line_initial_neuron_lifespan, "neuron_init_lifespan", button_memory_send)
	panel.fields.connect_control_to_update_button(line_lifespan_growth_rate, "neuron_lifespan_growth_rate", button_memory_send)
	panel.fields.connect_control_to_update_button(line_longterm_memory_threshold, "neuron_longterm_mem_threshold", button_memory_send)
	panel.fields.connect_control_to_update_button(line_temporal_depth, "temporal_depth", button_memory_send)
	panel.fields.connect_control_to_update_button(line_mp_delta_quantization, "mp_delta_quantization", button_memory_send)
	panel.fields.connect_control_to_update_button(line_mp_ratio_quantization, "mp_ratio_quantization", button_memory_send)
	if dropdown_mp_encoding != null:
		dropdown_mp_encoding.options = CorticalPropertyMemoryParameters.MP_ENCODING_OPTIONS
		dropdown_mp_encoding.option_changed.connect(_on_mp_encoding_changed)
	panel.fields.connect_control_to_update_button(_line_memory_neuron_cap, "memory_neuron_cap", button_memory_send)
	if _dropdown_ltm_eviction != null:
		_dropdown_ltm_eviction.options = CorticalPropertyMemoryParameters.LTM_EVICTION_LABEL_OPTIONS
		_dropdown_ltm_eviction.option_changed.connect(_on_ltm_eviction_changed)
	
	button_memory_send.pressed.connect(panel.edits.send_update.bind(button_memory_send))
	_init_temporal_depth_warning()
	_init_learning_row()


## Another temporal depth makes a memory area forget, so the window says so while the field differs
## from what is stored, and only Apply then sends it, telling FEAGI to go ahead.
const _TEMPORAL_DEPTH_WARNING: String = "Changing Temporal Depth makes this area forget its memories."
var _temporal_depth_warning: Label
var forgetting_accepted: bool = false ## Apply was pressed for the temporal depth that is waiting
var forgetting_under_way: bool = false ## The applied temporal depth is with FEAGI and not yet answered


func _init_temporal_depth_warning() -> void:
	if _temporal_depth_warning != null or line_temporal_depth == null:
		return
	var depth_row: Node = line_temporal_depth.get_parent()
	_temporal_depth_warning = Label.new()
	_temporal_depth_warning.name = "TemporalDepthWarning"
	_temporal_depth_warning.text = _TEMPORAL_DEPTH_WARNING
	_temporal_depth_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_temporal_depth_warning.custom_minimum_size = Vector2(240, 0)
	_temporal_depth_warning.visible = false
	depth_row.get_parent().add_child(_temporal_depth_warning)
	depth_row.get_parent().move_child(_temporal_depth_warning, depth_row.get_index() + 1)
	line_temporal_depth.text_changed.connect(func(text: String) -> void: _sync_temporal_depth_warning(text))
	line_temporal_depth.int_confirmed.connect(func(value: int) -> void: _sync_temporal_depth_warning(str(value)))


func _sync_temporal_depth_warning(text: String) -> void:
	if _temporal_depth_warning != null:
		_temporal_depth_warning.visible = text.is_valid_int() and differs_from_stored_temporal_depth(int(text))


func differs_from_stored_temporal_depth(value: int) -> bool:
	for area in panel.cortical_area_refs:
		var stored: Variant = area.return_property_by_name_and_section("memory_parameters", "temporal_depth")
		if stored != null and int(stored) != value:
			return true
	return false


## Learning on/off for memory areas: a Summary row right after Neuron Count (visible in simple mode too, since the
## Summary panel is). Runtime state of the running brain, not a genome property, so it applies at once (PUT, then
## refresh) and is not part of "Apply Update". Row is built in code to keep the scene untouched; it copies the Summary
## rows' layout (label expands, control sits in a value column of the same minimum width as the count fields).
const _LEARNING_TOOLTIP: String = "Learning on: this memory area keeps learning. Turn off to keep what it has learned. Applies to this running brain only. Saved in brain snapshots, cleared when the genome is reloaded."
const _LEARNING_TOGGLE_SIZE: Vector2 = Vector2(54, 28) # matches the 486x256 toggle art
const _LEARNING_ON_TEXT: String = "On"
const _LEARNING_OFF_TEXT: String = "Off - kept as learned"
var _learning_check: ToggleButton
var _learning_state_label: Label
var _learning_request_in_flight: bool = false


func _init_learning_row() -> void:
	if _learning_check != null or panel.summary.line_neuron_count == null:
		return
	var neuron_row: Node = panel.summary.line_neuron_count.get_parent()
	var container: Node = neuron_row.get_parent()
	var row := HBoxContainer.new()
	row.name = "Row_Learning"
	row.tooltip_text = _LEARNING_TOOLTIP
	var label := Label.new()
	label.text = "Learning"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	var value_column := HBoxContainer.new()
	value_column.name = "Value"
	value_column.custom_minimum_size = Vector2(maxf(panel.summary.line_neuron_count.custom_minimum_size.x, AreaSummary.MIN_COUNT_FIELD_WIDTH_PX), 0)
	value_column.add_theme_constant_override(&"separation", 8)
	value_column.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(value_column)
	_learning_check = ToggleButton.new()
	_learning_check.name = "Learning"
	_learning_check.theme_type_variation = &"ToggleButton"
	_learning_check.ignore_texture_size = true
	_learning_check.stretch_mode = TextureButton.STRETCH_SCALE
	_learning_check.custom_minimum_size = _LEARNING_TOGGLE_SIZE # read by ToggleButton as its base size for theme scaling
	_learning_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_learning_check.button_pressed = true # ON = learns (default)
	_learning_check.tooltip_text = _LEARNING_TOOLTIP
	_learning_check.toggled.connect(_on_learning_check_toggled)
	value_column.add_child(_learning_check)
	_learning_state_label = Label.new()
	_learning_state_label.text = _LEARNING_ON_TEXT
	_learning_state_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_learning_state_label.clip_text = true
	_learning_state_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_learning_state_label.mouse_filter = Control.MOUSE_FILTER_PASS
	value_column.add_child(_learning_state_label)
	container.add_child(row)
	container.move_child(row, neuron_row.get_index() + 1)
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		FeagiCore.feagi_local_cache.learning_frozen_changed.connect(_sync_learning_check)
		_sync_learning_check()
		await FeagiCore.requests.learning.refresh_learning_frozen() # refresh on window open


## Learning shows ON only when none of the selected memory areas is frozen.
func _sync_learning_check() -> void:
	if _learning_check == null or not is_instance_valid(_learning_check):
		return
	var learning_on: bool = true
	for area in panel.cortical_area_refs:
		if FeagiCore.feagi_local_cache.is_memory_area_learning_frozen(area.cortical_ID):
			learning_on = false
	_learning_check.set_toggle_no_signal(learning_on)
	_learning_check.disabled = _learning_request_in_flight
	if _learning_state_label != null:
		_learning_state_label.text = _LEARNING_ON_TEXT if learning_on else _LEARNING_OFF_TEXT


func _on_learning_check_toggled(learning_on: bool) -> void:
	if _learning_request_in_flight:
		_sync_learning_check()
		return
	_learning_request_in_flight = true
	_sync_learning_check()
	var all_ok: bool = true
	for area in panel.cortical_area_refs:
		var out: FeagiRequestOutput = await FeagiCore.requests.learning.set_memory_area_learning_frozen(area, not learning_on)
		if out == null or not out.success:
			all_ok = false
			break
	_learning_request_in_flight = false
	if not all_ok:
		BV.NOTIF.add_notification("Could not change learning for this memory area. Try again.")
		await FeagiCore.requests.learning.refresh_learning_frozen() # re-read the real state; the toggle reverts to it
	elif not learning_on:
		BV.NOTIF.add_notification("Learning is off until this project is loaded again. The setting is not saved with the project.")
	_sync_learning_check()


## One dropdown drives two mutually exclusive FEAGI keys; both are always sent together.
func _on_mp_encoding_changed(_index: int, encoding: StringName) -> void:
	var keys: Dictionary = CorticalPropertyMemoryParameters.mp_encoding_to_keys(encoding)
	for key in keys:
		panel.edits.add_to_dict_to_send(keys[key], button_memory_send, StringName(key))
	_apply_mp_quantization_rows_visibility(encoding)


## Dropdown shows LRU / None; FEAGI key `ltm_eviction` takes "lru" / "none".
func _on_ltm_eviction_changed(_index: int, label: StringName) -> void:
	var key: StringName = CorticalPropertyMemoryParameters.ltm_eviction_key_from_label(label)
	panel.edits.add_to_dict_to_send(String(key), button_memory_send, &"ltm_eviction")


## Show only the quantization that applies to the selected encoding.
func _apply_mp_quantization_rows_visibility(encoding: StringName) -> void:
	if _row_mp_delta_quantization != null:
		_row_mp_delta_quantization.visible = encoding == CorticalPropertyMemoryParameters.MP_ENCODING_DIFFERENTIAL
	if _row_mp_ratio_quantization != null:
		_row_mp_ratio_quantization.visible = encoding == CorticalPropertyMemoryParameters.MP_ENCODING_RATIO


func refresh_from_cache_memory() -> void:
	panel.fields.update_control_with_value_from_areas(line_initial_neuron_lifespan, "memory_parameters", "initial_neuron_lifespan")
	panel.fields.update_control_with_value_from_areas(line_lifespan_growth_rate, "memory_parameters", "lifespan_growth_rate")
	panel.fields.update_control_with_value_from_areas(line_longterm_memory_threshold, "memory_parameters", "longterm_memory_threshold")
	panel.fields.update_control_with_value_from_areas(line_temporal_depth, "memory_parameters", "temporal_depth")
	if _temporal_depth_warning != null:
		_temporal_depth_warning.visible = false
	panel.fields.update_control_with_value_from_areas(dropdown_mp_encoding, "memory_parameters", "mp_encoding")
	panel.fields.update_control_with_value_from_areas(line_mp_delta_quantization, "memory_parameters", "mp_delta_quantization")
	panel.fields.update_control_with_value_from_areas(line_mp_ratio_quantization, "memory_parameters", "mp_ratio_quantization")
	panel.fields.update_control_with_value_from_areas(_line_memory_neuron_cap, "memory_parameters", "memory_neuron_cap")
	panel.fields.update_control_with_value_from_areas(_dropdown_ltm_eviction, "memory_parameters", "ltm_eviction_label")
	if dropdown_mp_encoding != null and dropdown_mp_encoding.selected >= 0:
		_apply_mp_quantization_rows_visibility(dropdown_mp_encoding.selected_item)
