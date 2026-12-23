extends BaseDraggableWindow
class_name WindowVoxelInspector

## Draggable panel for voxel-level neuron/synapse JSON from the FEAGI API.

const WINDOW_NAME: StringName = "voxel_inspector"

## Default size: 1.5x prior width (520), 2x prior height (380).
const DEFAULT_WINDOW_SIZE: Vector2 = Vector2(780, 980)
const MIN_WINDOW_WIDTH: int = 400
const MIN_WINDOW_HEIGHT: int = 280

var _hint_label: Label
var _summary_neuron_count_value: IntInput
var _summary_membrane_name: Label
var _summary_membrane_value: FloatInput
var _summary_incoming_name: Label
var _summary_incoming_value: IntInput
var _summary_outgoing_name: Label
var _summary_outgoing_value: IntInput
var _summary_firing_name: Label
var _summary_firing_value: FloatInput
var _summary_refractory_name: Label
var _summary_refractory_value: IntInput
var _summary_consecutive_name: Label
var _summary_consecutive_value: IntInput
var _json_text: TextEdit
var _cortical_dropdown: CorticalDropDown
var _coords: Vector3iSpinboxField
var _inspect_btn: Button
var _page_prev_btn: Button
var _page_next_btn: Button
var _page_value_label: Label
var _voxel_synapse_toggle: ToggleButton
var _live_inspector_toggle: ToggleButton
var _live_synapse_inspector_toggle: ToggleButton

## Last decoded `voxel_neurons` response (for 3D synapse overlay when the toggle is on).
var _last_successful_voxel_payload: Dictionary = {}

## Last successful Inspect query (used for Previous/Next without changing dropdown).
var _last_query_cortical_id: StringName = &""
var _last_query_coord: Vector3i = Vector3i.ZERO
## Echo of `synapse_page` from the last successful JSON response.
var _displayed_synapse_page: int = 0
## From the last successful response: any neuron had more synapse rows (used to re-enable Next after a failed page fetch).
var _last_synapse_has_more: bool = false

var _resize_handle: Panel
var _resizing: bool = false
var _resize_start_mouse: Vector2 = Vector2.ZERO
var _resize_start_size: Vector2 = Vector2.ZERO
const _RESIZE_MARGIN: int = 16

## Voxel `/v1/cortical_area/voxel_neurons` neuron[] fields for the dynamics block (API: get_neuron_properties).
const _DYNAMICS_SPECS: Array[Dictionary] = [
	{"key": "neuron_id", "label": "Neuron ID", "kind": "int"},
	{"key": "cortical_area", "label": "Cortical Area Index", "kind": "int"},
	{"key": "mp_charge_accumulation", "label": "MP Charge Accumulation", "kind": "bool"},
	{"key": "mp_driven_psp", "label": "MP-Driven PSP (cortical area)", "kind": "bool"},
	{"key": "psp_uniform_distribution", "label": "PSP Uniform Distribution (cortical area)", "kind": "bool"},
	{"key": "neuron_type", "label": "Neuron Type", "kind": "int"},
	{"key": "leak_coefficient", "label": "Leak Coefficient", "kind": "float"},
	{"key": "resting_potential", "label": "Resting Potential", "kind": "float"},
	{"key": "excitability", "label": "Excitability", "kind": "float"},
	{"key": "threshold_limit", "label": "Firing Threshold Limit", "kind": "float"},
	{"key": "refractory_period", "label": "Refractory Period (configured)", "kind": "int"},
	{"key": "consecutive_fire_limit", "label": "Consecutive Fire Limit (configured)", "kind": "int"},
	{"key": "snooze_period", "label": "Snooze Period (configured)", "kind": "int"},
]

## Maps API field name -> read-only LineEdit in the dynamics section.
var _dynamics_value_by_key: Dictionary = {}


func setup() -> void:
	_setup_base_window(WINDOW_NAME)
	_hint_label = $WindowPanel/WindowMargin/WindowInternals/HintLabel
	var summary_root: Node = $WindowPanel/WindowMargin/WindowInternals/SummarySection
	_summary_neuron_count_value = summary_root.get_node("NeuronCountRow/Value") as IntInput
	_summary_membrane_name = summary_root.get_node("MembraneRow/Name") as Label
	_summary_membrane_value = summary_root.get_node("MembraneRow/Value") as FloatInput
	_summary_incoming_name = summary_root.get_node("IncomingRow/Name") as Label
	_summary_incoming_value = summary_root.get_node("IncomingRow/Value") as IntInput
	_summary_outgoing_name = summary_root.get_node("OutgoingRow/Name") as Label
	_summary_outgoing_value = summary_root.get_node("OutgoingRow/Value") as IntInput
	_summary_firing_name = summary_root.get_node("FiringThresholdRow/Name") as Label
	_summary_firing_value = summary_root.get_node("FiringThresholdRow/Value") as FloatInput
	_summary_refractory_name = summary_root.get_node("RefractoryCountdownRow/Name") as Label
	_summary_refractory_value = summary_root.get_node("RefractoryCountdownRow/Value") as IntInput
	_summary_consecutive_name = summary_root.get_node("ConsecutiveFiresRow/Name") as Label
	_summary_consecutive_value = summary_root.get_node("ConsecutiveFiresRow/Value") as IntInput
	_setup_dynamics_summary_rows(summary_root.get_node("DynamicsRowsHost") as VBoxContainer)
	_json_text = $WindowPanel/WindowMargin/WindowInternals/JsonText
	_cortical_dropdown = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/CorticalRow/CorticalAreaDropdown
	_coords = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/VoxelCoords
	_inspect_btn = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/InspectButton
	_page_prev_btn = $WindowPanel/WindowMargin/WindowInternals/PaginationRow/PagePrevButton
	_page_next_btn = $WindowPanel/WindowMargin/WindowInternals/PaginationRow/PageNextButton
	_page_value_label = $WindowPanel/WindowMargin/WindowInternals/PaginationRow/PageValueLabel
	_voxel_synapse_toggle = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/VoxelSynapseRow/VoxelSynapseToggle
	_live_inspector_toggle = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/LiveInspectorRow/LiveInspectorToggle
	_live_synapse_inspector_toggle = $WindowPanel/WindowMargin/WindowInternals/InspectorControls/LiveSynapseInspectorRow/LiveSynapseInspectorToggle
	_json_text.editable = false
	custom_minimum_size = DEFAULT_WINDOW_SIZE
	size = DEFAULT_WINDOW_SIZE
	_setup_resize_handle()
	call_deferred("_deferred_apply_initial_window_size")
	call_deferred("_refresh_cortical_list_and_selection")
	_inspect_btn.pressed.connect(_on_inspect_pressed)
	_page_prev_btn.pressed.connect(_on_page_prev_pressed)
	_page_next_btn.pressed.connect(_on_page_next_pressed)
	if _voxel_synapse_toggle != null:
		_voxel_synapse_toggle.toggled.connect(_on_voxel_synapse_toggle_toggled)
	if _live_inspector_toggle != null:
		_live_inspector_toggle.toggled.connect(_on_live_inspector_toggle_toggled)
	if _live_synapse_inspector_toggle != null:
		_live_synapse_inspector_toggle.toggled.connect(_on_live_synapse_inspector_toggle_toggled)
	tree_exiting.connect(_on_live_inspector_window_closing)
	set_empty_state()
	# IntInput/FloatInput _ready() runs after setup and applies initial_int/initial_float; re-apply empty placeholders.
	call_deferred("_clear_summary_display")


func _setup_dynamics_summary_rows(host: VBoxContainer) -> void:
	if host == null:
		return
	for spec in _DYNAMICS_SPECS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 10)
		var name_lbl := Label.new()
		name_lbl.text = str(spec.get("label", spec.get("key", "")))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ve := LineEdit.new()
		ve.custom_minimum_size = Vector2(280, 0)
		ve.editable = false
		row.add_child(name_lbl)
		row.add_child(ve)
		host.add_child(row)
		_dynamics_value_by_key[str(spec["key"])] = ve


func _refresh_cortical_list_and_selection() -> void:
	if _cortical_dropdown == null:
		return
	if FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.cortical_areas != null:
		_cortical_dropdown.list_all_cached_areas()
	if _cortical_dropdown.get_item_count() > 0:
		var selected: Array[AbstractCorticalArea] = BV.UI.selection_system.get_highlighted_cortical_areas()
		if not selected.is_empty():
			_cortical_dropdown.set_selected_cortical_area(selected[0])
		if _cortical_dropdown.selected < 0:
			_cortical_dropdown.select(0)


func _deferred_apply_initial_window_size() -> void:
	# BaseDraggableWindow may shrink the window on theme apply; restore intended default.
	custom_minimum_size = DEFAULT_WINDOW_SIZE
	size = DEFAULT_WINDOW_SIZE


func _setup_resize_handle() -> void:
	_resize_handle = Panel.new()
	_resize_handle.name = "ResizeHandle"
	_resize_handle.custom_minimum_size = Vector2(_RESIZE_MARGIN, _RESIZE_MARGIN)
	_resize_handle.mouse_filter = Control.MOUSE_FILTER_PASS
	_resize_handle.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	_resize_handle.gui_input.connect(_on_resize_handle_gui_input)
	var grip_icon := Control.new()
	grip_icon.name = "ResizeGripIcon"
	grip_icon.custom_minimum_size = Vector2(_RESIZE_MARGIN, _RESIZE_MARGIN)
	grip_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip_icon.draw.connect(_draw_resize_grip.bind(grip_icon))
	_resize_handle.add_child(grip_icon)
	add_child(_resize_handle)
	_resize_handle.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_resize_handle.offset_left = -_RESIZE_MARGIN
	_resize_handle.offset_top = -_RESIZE_MARGIN


func _on_resize_handle_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_resizing = true
				_resize_start_mouse = get_global_mouse_position()
				_resize_start_size = size
			else:
				_resizing = false
	elif event is InputEventMouseMotion and _resizing:
		var delta := get_global_mouse_position() - _resize_start_mouse
		var new_size := _resize_start_size + delta
		new_size.x = maxf(new_size.x, float(MIN_WINDOW_WIDTH))
		new_size.y = maxf(new_size.y, float(MIN_WINDOW_HEIGHT))
		size = new_size
		custom_minimum_size = new_size


func _draw_resize_grip(control: Control) -> void:
	var grip_color := UIColors.GRIP
	var square_size := 8
	var x_pos := _RESIZE_MARGIN - square_size
	var y_pos := (_RESIZE_MARGIN - square_size) / 2.0
	var rect := Rect2(Vector2(x_pos, y_pos), Vector2(square_size, square_size))
	control.draw_rect(rect, grip_color, true)


func _on_inspect_pressed() -> void:
	if BV == null or BV.UI == null:
		return
	var area: AbstractCorticalArea = _cortical_dropdown.get_selected_cortical_area()
	if area == null:
		set_error_line("Select a cortical area.")
		return
	var coord: Vector3i = _coords.current_vector
	_last_query_cortical_id = area.cortical_ID
	_last_query_coord = coord
	BV.UI.request_voxel_inspector_fetch(area.cortical_ID, coord, 0)


func _on_page_prev_pressed() -> void:
	if BV == null or BV.UI == null:
		return
	if String(_last_query_cortical_id).is_empty():
		return
	if _displayed_synapse_page <= 0:
		return
	BV.UI.request_voxel_inspector_fetch(_last_query_cortical_id, _last_query_coord, _displayed_synapse_page - 1)


func _on_page_next_pressed() -> void:
	if BV == null or BV.UI == null:
		return
	if String(_last_query_cortical_id).is_empty():
		return
	BV.UI.request_voxel_inspector_fetch(_last_query_cortical_id, _last_query_coord, _displayed_synapse_page + 1)


func _on_live_inspector_toggle_toggled(enabled: bool) -> void:
	if BV == null or BV.UI == null:
		return
	if enabled:
		BV.UI.set_live_inspector_stop_overlay(true)
		return
	BV.UI.on_live_neuron_inspector_disabled()


## Sets the Live neuron inspector toggle. Emits [signal ToggleButton.toggled] when the state changes.
func set_live_inspector_enabled(enabled: bool) -> void:
	if _live_inspector_toggle == null:
		return
	if _live_inspector_toggle.button_pressed == enabled:
		return
	_live_inspector_toggle.button_pressed = enabled


func _on_live_synapse_inspector_toggle_toggled(enabled: bool) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.on_live_synapse_inspector_toggled(enabled)


## Sets the Live synapse inspector toggle. Emits [signal ToggleButton.toggled] when the state changes.
func set_live_synapse_inspector_enabled(enabled: bool) -> void:
	if _live_synapse_inspector_toggle == null:
		return
	if _live_synapse_inspector_toggle.button_pressed == enabled:
		return
	_live_synapse_inspector_toggle.button_pressed = enabled


func _on_live_inspector_window_closing() -> void:
	if _live_inspector_toggle != null:
		_live_inspector_toggle.set_toggle_no_signal(false)
	if _live_synapse_inspector_toggle != null:
		_live_synapse_inspector_toggle.set_toggle_no_signal(false)
	if BV != null and BV.UI != null:
		BV.UI.clear_live_voxel_inspector()


## Whether hover should show the voxel summary above the cursor.
func is_live_inspector_enabled() -> bool:
	return _live_inspector_toggle != null and _live_inspector_toggle.button_pressed


## Whether hover should draw the same 3D synapse arcs as Inspect.
func is_live_synapse_inspector_enabled() -> bool:
	return _live_synapse_inspector_toggle != null and _live_synapse_inspector_toggle.button_pressed


func _on_voxel_synapse_toggle_toggled(enabled: bool) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.on_voxel_synapse_visualization_toggled(enabled)


## When the Inspect response arrives, UIManager stores the payload here for the 3D overlay.
func set_last_successful_voxel_payload(d: Dictionary) -> void:
	_last_successful_voxel_payload = d.duplicate(true)


func get_last_successful_voxel_payload() -> Dictionary:
	return _last_successful_voxel_payload.duplicate(true)


## Whether the user enabled 3D voxel synapse arcs (default off).
func is_voxel_synapse_visualization_enabled() -> bool:
	return _voxel_synapse_toggle != null and _voxel_synapse_toggle.button_pressed


## Updates Previous/Next and page label from a successful `voxel_neurons` payload (synapse_page + per-neuron has_more flags).
func update_synapse_pagination_from_response(d: Dictionary) -> void:
	_displayed_synapse_page = int(d.get("synapse_page", 0))
	if _page_value_label != null:
		_page_value_label.text = str(_displayed_synapse_page)
	var any_more := false
	var neurons_raw: Variant = d.get("neurons", [])
	if neurons_raw is Array:
		for n in neurons_raw:
			if n is Dictionary:
				var nd: Dictionary = n
				if nd.get("outgoing_synapses_has_more", false) or nd.get("incoming_synapses_has_more", false):
					any_more = true
					break
	if _page_prev_btn != null:
		_page_prev_btn.disabled = _displayed_synapse_page <= 0
	if _page_next_btn != null:
		_page_next_btn.disabled = not any_more
	_last_synapse_has_more = any_more


## Re-enable Previous/Next after a failed request (still using last successful pagination hints).
func restore_pagination_after_failed_fetch() -> void:
	if String(_last_query_cortical_id).is_empty():
		return
	if _page_prev_btn != null:
		_page_prev_btn.disabled = _displayed_synapse_page <= 0
	if _page_next_btn != null:
		_page_next_btn.disabled = not _last_synapse_has_more


## Clears the response area (e.g. before a new run).
func set_empty_state() -> void:
	_hint_label.visible = true
	_json_text.clear()
	_clear_summary_display()
	_last_successful_voxel_payload.clear()
	if _voxel_synapse_toggle != null:
		_voxel_synapse_toggle.set_toggle_no_signal(false)
	if _live_inspector_toggle != null:
		_live_inspector_toggle.set_toggle_no_signal(false)
	if _live_synapse_inspector_toggle != null:
		_live_synapse_inspector_toggle.set_toggle_no_signal(false)
	if BV != null and BV.UI != null:
		BV.UI.clear_voxel_synapse_visualization_all_brain_monitors()
		BV.UI.clear_live_voxel_inspector()
	_last_query_cortical_id = &""
	_last_query_coord = Vector3i.ZERO
	_displayed_synapse_page = 0
	_last_synapse_has_more = false
	if _page_value_label != null:
		_page_value_label.text = "0"
	if _page_prev_btn != null:
		_page_prev_btn.disabled = true
	if _page_next_btn != null:
		_page_next_btn.disabled = true


## Shown while the voxel_neurons request is in flight.
func set_loading() -> void:
	_hint_label.visible = true
	_json_text.text = "Loading…"
	_clear_summary_display()
	if _page_prev_btn != null:
		_page_prev_btn.disabled = true
	if _page_next_btn != null:
		_page_next_btn.disabled = true


## Formatted JSON (or truncated JSON string) from a successful response.
func set_json_content(text: String) -> void:
	_hint_label.visible = true
	_json_text.text = text


## Error or non-JSON status line when the request fails or FEAGI is unavailable.
func set_error_line(text: String) -> void:
	_hint_label.visible = true
	_json_text.text = text
	_clear_summary_display()


func _clear_summary_display() -> void:
	if _summary_neuron_count_value != null:
		_set_summary_lineedit_placeholder(_summary_neuron_count_value)
	if _summary_membrane_value != null:
		_set_summary_lineedit_placeholder(_summary_membrane_value)
	if _summary_incoming_value != null:
		_set_summary_lineedit_placeholder(_summary_incoming_value)
	if _summary_outgoing_value != null:
		_set_summary_lineedit_placeholder(_summary_outgoing_value)
	if _summary_firing_value != null:
		_set_summary_lineedit_placeholder(_summary_firing_value)
	if _summary_refractory_value != null:
		_set_summary_lineedit_placeholder(_summary_refractory_value)
	if _summary_consecutive_value != null:
		_set_summary_lineedit_placeholder(_summary_consecutive_value)
	_reset_summary_metric_names()
	_clear_dynamics_summary_display()


## Read-only placeholder (em dash) without going through Int/Float validation (same LineEdit pattern as Cortical Area Details).
func _set_summary_lineedit_placeholder(ctrl: LineEdit) -> void:
	ctrl.text = VoxelInspectorSummary.EMPTY_METRIC
	if ctrl is AbstractLineInput:
		(ctrl as AbstractLineInput).previous_text = VoxelInspectorSummary.EMPTY_METRIC


func _reset_summary_metric_names() -> void:
	if _summary_membrane_name != null:
		_summary_membrane_name.text = "Membrane Potential"
	if _summary_incoming_name != null:
		_summary_incoming_name.text = "Incoming Synapse Count"
	if _summary_outgoing_name != null:
		_summary_outgoing_name.text = "Outgoing Synapse Count"
	if _summary_firing_name != null:
		_summary_firing_name.text = "Firing Threshold"
	if _summary_refractory_name != null:
		_summary_refractory_name.text = "Refractory Countdown"
	if _summary_consecutive_name != null:
		_summary_consecutive_name.text = "Consecutive Fires"


func _clear_dynamics_summary_display() -> void:
	for k in _dynamics_value_by_key:
		var le: LineEdit = _dynamics_value_by_key[k] as LineEdit
		if le != null:
			_set_summary_lineedit_placeholder(le)


func _neuron_bool_field(nd: Dictionary, key: String) -> bool:
	var v: Variant = nd.get(key, false)
	if v is bool:
		return v as bool
	return bool(VoxelInspectorSummary.variant_to_float(v) != 0.0)


func _format_dynamics_float(v: float) -> String:
	return String.num(v, 4)


## Aggregates per-neuron dynamics for the summary when `neurons.size() >= 1`.
func _update_dynamics_summary_from_neurons(neurons: Array) -> void:
	if _dynamics_value_by_key.is_empty():
		return
	var n_sz: int = neurons.size()
	if n_sz == 0:
		_clear_dynamics_summary_display()
		return
	for spec in _DYNAMICS_SPECS:
		var key: String = str(spec["key"])
		var kind: String = str(spec["kind"])
		var le: LineEdit = _dynamics_value_by_key.get(key) as LineEdit
		if le == null:
			continue
		# Multiple neurons in one voxel: neuron id is not a single scalar.
		if key == "neuron_id" and n_sz > 1:
			le.text = "—"
			continue
		if n_sz == 1:
			if not (neurons[0] is Dictionary):
				_set_summary_lineedit_placeholder(le)
				continue
			var nd: Dictionary = neurons[0]
			match kind:
				"bool":
					le.text = "true" if _neuron_bool_field(nd, key) else "false"
				"float":
					le.text = _format_dynamics_float(VoxelInspectorSummary.variant_to_float(nd.get(key, 0.0)))
				"int":
					le.text = str(VoxelInspectorSummary.neuron_int_metric(nd, StringName(key)))
				_:
					_set_summary_lineedit_placeholder(le)
			continue
		match kind:
			"bool":
				var first_b: Variant = null
				var mixed_b := false
				for item in neurons:
					if not (item is Dictionary):
						continue
					var nd2: Dictionary = item
					var b: bool = _neuron_bool_field(nd2, key)
					if first_b == null:
						first_b = b
					elif bool(first_b) != b:
						mixed_b = true
						break
				if mixed_b:
					le.text = "mixed"
				elif first_b != null:
					le.text = "true" if bool(first_b) else "false"
				else:
					_set_summary_lineedit_placeholder(le)
			"float":
				var sumf: float = 0.0
				var c: int = 0
				for item in neurons:
					if item is Dictionary:
						sumf += VoxelInspectorSummary.variant_to_float((item as Dictionary).get(key, 0.0))
						c += 1
				if c > 0:
					le.text = _format_dynamics_float(sumf / float(c))
				else:
					_set_summary_lineedit_placeholder(le)
			"int":
				var sumi: float = 0.0
				var c2: int = 0
				for item in neurons:
					if item is Dictionary:
						sumi += float(VoxelInspectorSummary.neuron_int_metric(item as Dictionary, StringName(key)))
						c2 += 1
				if c2 > 0:
					le.text = str(int(round(sumi / float(c2))))
				else:
					_set_summary_lineedit_placeholder(le)
			_:
				_set_summary_lineedit_placeholder(le)


## Fills the Summary block from a successful `/v1/cortical_area/voxel_neurons` payload.
func update_summary_from_response(d: Dictionary) -> void:
	if _summary_neuron_count_value == null:
		return
	var summary: Dictionary = VoxelInspectorSummary.summarize_voxel_neurons(d)
	_summary_neuron_count_value.set_value_from_text(str(summary["neuron_count"]))
	_apply_named_metric(_summary_membrane_name, _summary_membrane_value, str(summary["membrane_label"]), str(summary["membrane"]))
	_apply_named_metric(_summary_incoming_name, _summary_incoming_value, str(summary["incoming_label"]), str(summary["incoming"]))
	_apply_named_metric(_summary_outgoing_name, _summary_outgoing_value, str(summary["outgoing_label"]), str(summary["outgoing"]))
	_apply_named_metric(_summary_firing_name, _summary_firing_value, str(summary["firing_label"]), str(summary["firing"]))
	_apply_named_metric(_summary_refractory_name, _summary_refractory_value, str(summary["refractory_label"]), str(summary["refractory"]))
	_apply_named_metric(_summary_consecutive_name, _summary_consecutive_value, str(summary["consecutive_label"]), str(summary["consecutive"]))
	var neurons: Array = []
	var neurons_raw: Variant = d.get("neurons", [])
	if neurons_raw is Array:
		neurons = neurons_raw
	_update_dynamics_summary_from_neurons(neurons)


func _apply_named_metric(name_label: Label, value_ctrl: AbstractLineInput, label_text: String, value_text: String) -> void:
	if name_label != null:
		name_label.text = label_text
	if value_ctrl == null:
		return
	if value_text == VoxelInspectorSummary.EMPTY_METRIC:
		_set_summary_lineedit_placeholder(value_ctrl)
		return
	value_ctrl.set_value_from_text(value_text)

