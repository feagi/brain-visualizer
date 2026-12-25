extends BaseDraggableWindow
class_name AdvancedCorticalProperties
## Shows properties of various cortical areas and allows multi-editing

#TODO URGENT: Major missing feature -> per unit connection to cache for live cahce updates

# @cursor:critical-path - UI permission enforcement for CORE cortical areas
# Core areas: everything read-only/disabled except position and connections.

# region Window Global

@export var controls_to_hide_in_simple_mode: Array[Control] = [] #NOTE custom logic for sections, do not include those here

const WINDOW_NAME: StringName = "adv_cortical_properties"
const UPDATE_FAILED_POPUP_MIN_SIZE: Vector2i = Vector2i(440, 0)
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const CountFieldLayout = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/CorticalCountFieldLayout.gd")
const ModulationsSection = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/CorticalModulationsSection.gd")
const MIN_COUNT_FIELD_WIDTH_PX: float = CountFieldLayout.MIN_COUNT_FIELD_WIDTH_PX
const IO_PRESET_INPUT: StringName = "Input"
const IO_PRESET_OUTPUT: StringName = "Output"
const IO_PRESET_INTERCONNECT: StringName = "Interconnect"
const IO_PRESET_BOTH: StringName = FEAGIRequests.IO_PRESET_INPUT_AND_OUTPUT
## Item tooltips for the IO preset list. Each says what the role means and what picking it does.
const IO_PRESET_TOOLTIPS: Dictionary = {
	"Input": "Use this area as an input port of its circuit: other circuits can wire into it.",
	"Output": "Use this area as an output port of its circuit: it can wire out to other circuits.",
	"Interconnect": "Keep this area internal to its circuit: not an input or an output port.",
	"Input & output": "Use this area as both an input and an output port of its circuit: other circuits can wire into it and out of it.",
}
const IO_PRESET_MULTI: StringName = "Multiple Selected"
var _cortical_area_refs: Array[AbstractCorticalArea]
var _growing_cortical_update: Dictionary = {}
var _memory_section_enabled: bool # NOTE: exists so we need to renable it or not given advanced mode changes
var _preview: UI_BrainMonitor_InteractivePreview
var _aux_previews: Array[UI_BrainMonitor_InteractivePreview] = []
var _aux_preview_to_bm: Dictionary = {}
var _host_preview_bm: UI_BrainMonitor_3DScene = null
var _skip_unit_id_confirmation: bool = false
var _content_scroll: ScrollContainer = null

# isvi segmented vision variables
var _is_isvi_segment: bool = false
var _isvi_unit_id: int = -1  # Cortical unit index (which unit of this type)
var _isvi_all_segments: Array[AbstractCorticalArea] = []
var _isvi_segment_previews: Dictionary = {}  # Maps subunit_id to preview object
var _isvi_original_z_values: Dictionary = {}  # Maps subunit_id to original z coordinate (captured at detection)
var _isvi_would_overflow: bool = false  # True if current resize would exceed NPU capacity
## Suppress IO preset dropdown signal while programmatically refreshing selection.
var _io_preset_refresh_silent: bool = false
## Staged Summary IO preset. Empty until the user picks a role different from the current one.
var _pending_io_preset: StringName = &""
## Bumps when Apply's enabled look is recomputed so a deferred repaint cannot re-enable a later disable.
var _summary_apply_visual_generation: int = 0
## Programmatic `rate_modulated_leak` refresh: skip marking pending on spin/toggle updates.
var _rml_suppress_change_signals: bool = false
## True after the RML block is added to [param controls_to_hide_in_simple_mode].
var _rml_in_simple_mode_hide_list: bool = false
var _rml_root: VBoxContainer = null
## VBox for indented homeostatic numeric rows (the spins under the Enabled row).
var _rml_params_vbox: VBoxContainer = null
var _rml_toggle_enabled: ToggleButton = null
var _rml_target: SpinBox = null
var _rml_tau: SpinBox = null
var _rml_gain: SpinBox = null
var _rml_leak_min: SpinBox = null
var _rml_leak_max: SpinBox = null
var _rml_every: SpinBox = null
var _button_rml_apply: Button = null
var _rml_leak_warning_label: Label = null
var _memory_count_fetch_generation: int = 0

const MEMORY_COUNT_SECONDS: float = 1.0

var _named_circuit: BrainRegion = null ## The one on the Parent Circuit button


## Null when the areas are in different circuits.
func _name_circuit(circuit: BrainRegion) -> void:
	if is_instance_valid(_named_circuit) and _named_circuit.friendly_name_updated.is_connected(_on_circuit_renamed):
		_named_circuit.friendly_name_updated.disconnect(_on_circuit_renamed)
	_named_circuit = circuit
	if circuit != null:
		circuit.friendly_name_updated.connect(_on_circuit_renamed)
	_on_circuit_renamed()


## FEAGI reports 0 for the areas of an opened connectome, although their neurons are there.
func _neurons_in_all() -> int:
	return _cortical_area_refs.reduce(func(sum: int, area: AbstractCorticalArea) -> int:
		return sum + (area.reported_neuron_count if area.reported_neuron_count > 0 or area is MemoryCorticalArea else area.neuron_count), 0)


func _on_circuit_renamed(_name: StringName = &"") -> void:
	_region_button.text = _named_circuit.shown_name if _named_circuit != null else &"Multiple Selected"


func _ready():
	var count_timer := Timer.new() # memories come and go while the brain runs
	count_timer.wait_time = MEMORY_COUNT_SECONDS
	count_timer.one_shot = true # the next one waits for FEAGI's answer
	count_timer.autostart = true
	count_timer.timeout.connect(func() -> void:
		if is_visible_in_tree():
			await _refresh_memory_neuron_count_breakdown_if_needed()
		count_timer.start())
	add_child(count_timer)
	super()
	_ensure_window_content_scroll_container()
	BV.UI.selection_system.add_override_usecase(SelectionSystem.OVERRIDE_USECASE.CORTICAL_PROPERTIES)

## Ensures section content is vertically scrollable when taller than available height.
## Built once and reused to avoid repeated reparenting.
func _ensure_window_content_scroll_container() -> void:
	if _window_margin == null or _window_internals == null:
		return
	if _content_scroll != null and is_instance_valid(_content_scroll):
		return

	var existing_scroll := _window_margin.get_node_or_null("WindowInternalsScroll") as ScrollContainer
	if existing_scroll != null:
		_content_scroll = existing_scroll
		return

	var scroll := ScrollContainer.new()
	scroll.name = "WindowInternalsScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Always leaves room for the bar. The layer grid is taller when it is wider, so a bar that takes width can make the panel
	# fit without it and overflow with it, over and over within one frame, until Godot's message queue is full and it crashes.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE

	_window_margin.add_child(scroll)
	_window_margin.move_child(scroll, 0)
	_window_internals.reparent(scroll)
	_window_internals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_internals.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll = scroll
	_window_internals.minimum_size_changed.connect(_make_room, CONNECT_DEFERRED)

const FLOATING_HEIGHT: float = 0.85 ## of the space beside it
var docked: bool = true ## In the right panel, not a window of its own
var _floating_position: Vector2 = Vector2.INF

func fit_into(_room: Rect2) -> void:
	fit_to_dock()


## Fills the right panel of the workspace. While that panel is hidden, this is a window of its own: it can be moved and
## closed, and it stays on its areas when something else is selected.
func fit_to_dock() -> void:
	var rect: Rect2 = BV.UI.workspace.dock_rect(Workspace.SIDE.RIGHT)
	_window_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var was_docked := docked
	docked = BV.UI.workspace.is_shown(Workspace.SIDE.RIGHT)
	_titlebar.mouse_filter = Control.MOUSE_FILTER_IGNORE if docked else Control.MOUSE_FILTER_STOP
	_titlebar.enable_close_button = not docked
	_window_panel.theme_type_variation = &"WorkspacePanel" if docked else &""
	if docked:
		position = rect.position
		scale = Vector2.ONE
		size = rect.size
		var needed: float = _content_width()
		if needed > rect.size.x + 1.0: # large text beside a small window: drawn smaller, so that every value and button is in view
			scale = Vector2.ONE * (rect.size.x / needed)
			size = rect.size / scale
		return
	scale = Vector2.ONE
	size = Vector2(rect.size.x, rect.size.y * FLOATING_HEIGHT)
	var room: Rect2 = BV.WM.window_room()
	if was_docked:
		position = _floating_position if _floating_position != Vector2.INF else rect.position
	position = position.clamp(room.position, (room.end - size).max(room.position))


func _delay_shrink_window() -> void:
	fit_to_dock()


func _are_all_io_areas() -> bool:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return false
	for area in _cortical_area_refs:
		if area.cortical_type not in [
			AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
			AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
		]:
			return false
	return true


## True when every selected area is a memory cortical area (for memory-specific neuron firing UI).
func _are_all_selected_memory_areas() -> bool:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return false
	for area in _cortical_area_refs:
		if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
			return false
	return true


## Keys that dense LIF exposes in BV but that do not apply to memory associative sparse LIF (see feagi-npu design §10).
const _MEMORY_INAPPLICABLE_FIRING_KEYS: Array[StringName] = [
	&"neuron_mp_charge_accumulation",
	&"neuron_leak_coefficient",
	&"neuron_leak_variability",
	&"neuron_fire_threshold_increment",
]


func _strip_memory_inapplicable_firing_keys(update_data: Dictionary) -> void:
	if not _are_all_selected_memory_areas():
		return
	for k in _MEMORY_INAPPLICABLE_FIRING_KEYS:
		update_data.erase(k)


func _apply_memory_firing_parameter_rows_visibility() -> void:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	var advanced := true
	if BV != null and BV.UI != null:
		advanced = BV.UI.is_in_advanced_mode
	var hide_dense_only := _are_all_selected_memory_areas()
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
	if _line_Threshold_Inc != null:
		_line_Threshold_Inc.visible = advanced and not hide_dense_only


## Load in initial values of the cortical area from Cache
func setup(cortical_area_references: Array[AbstractCorticalArea]) -> void:
	
	# NOTE: We load initial values from cache while showing the relevant sections, however we do 
	# not connect the signals for cache events updating the window until all relevant cortical area
	# information has been updated. If we did not do this, this window would refresh with every
	# cortical area update, which may be many depending on the selection and would cause a large
	# lag spike. While this method is more tenous, it ultimately provides a better experience for
	# the end user
	
	_toggle_visiblity_based_on_advanced_mode(BV.UI.is_in_advanced_mode)
	BV.UI.advanced_mode_setting_changed.connect(_toggle_visiblity_based_on_advanced_mode)
	
	_setup_base_window(WINDOW_NAME)
	_window_panel.remove_theme_stylebox_override("panel")
	fit_to_dock()
	_cortical_area_refs = cortical_area_references
	_start_at_usual_size()
	
	# Some sections are only in single cortical area mode
	if len(cortical_area_references) == 1:
		_section_connections.visible = true
		_window_internals.move_child(_section_connections, _section_summary.get_index() + 1)
		_setup_connection_info(cortical_area_references[0])
		if not cortical_area_references[0] is MemoryCorticalArea:
			_add_neuron_picker(cortical_area_references[0])
		_limit_connection_list()
	else:
		_section_connections.visible = false
	
	# init sections (that are relevant given the selected)
	_init_summary()
	_init_monitoring()
	if _are_all_io_areas():
		_init_neuron_coding()
		if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_neuron_firing_parameters"):
			_init_firing_parameters()
		else:
			_section_firing_parameters.visible = false
	else:
		if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_neuron_firing_parameters"):
			_init_firing_parameters()
		else:
			_section_firing_parameters.visible = false
		_section_neuron_coding.visible = false
	if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_memory_parameters"):
		_init_memory()
		_memory_section_enabled = true
	else:
		_section_memory.visible = false
	if true: # currently, all cortical areas have this
		_init_psp()
	_ensure_modulations_section()
	_ensure_rate_modulated_leak_section()
	_ensure_reset_weights_row()
	_setup_applying()
	
	_refresh_all_relevant()
	_apply_type_based_ui_restrictions()
	_apply_memory_firing_parameter_rows_visibility()
	
	# Request the newest state from feagi, and dont continue until then
	# Only if FeagiCore is ready and network components are initialized
	if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi() and FeagiCore.network and FeagiCore.network.http_API and FeagiCore.network.http_API.address_list:
		await FeagiCore.requests.get_cortical_areas(_cortical_area_refs, true, false)
	else:
		print("UI: Advanced Cortical Properties - Skipping FEAGI update request as network is not ready")
	
	# refresh all relevant sections again (detect ISVI before refresh so segment vs per-device UI is correct)
	if len(_cortical_area_refs) == 1:
		_detect_and_setup_isvi_segment()
	_refresh_all_relevant()
	_apply_type_based_ui_restrictions()
	_apply_memory_firing_parameter_rows_visibility()
	
	# If it's isvi, fetch details for all other vision segments
	if len(_cortical_area_refs) == 1:
		if _is_isvi_segment:
			
			# Collect all vision segment IDs (those starting with "aXN2aQ")
			var all_vision_segments: Array[AbstractCorticalArea] = []
			var all_cortical_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
			for cortical_area in all_cortical_areas:
				if cortical_area.cortical_ID.begins_with("aXN2aQ"):
					all_vision_segments.append(cortical_area)
			
			
			# Fetch details for all vision segments
			if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi():
				await FeagiCore.requests.get_cortical_areas(all_vision_segments, true, false)
				
				# Now re-detect with all the fresh data
				_detect_and_setup_isvi_segment()
				
			
			# Connect signals and init previews
			if _is_isvi_segment and len(_isvi_all_segments) > 0:
				_connect_isvi_layout_signals()
				_init_isvi_previews()
	
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if not FeagiCore.feagi_local_cache.agent_capabilities_updated.is_connected(_on_agent_capabilities_updated_for_delete_guard):
			FeagiCore.feagi_local_cache.agent_capabilities_updated.connect(_on_agent_capabilities_updated_for_delete_guard)
	_apply_agent_device_registration_delete_guard()
	
	for area in _cortical_area_refs:
		for changed: Signal in [area.coordinates_3D_updated, area.dimensions_3D_updated, area.friendly_name_updated]:
			if not changed.is_connected(refresh_soon):
				changed.connect(refresh_soon)
		for wired: Signal in [area.afferent_input_cortical_area_added, area.afferent_input_cortical_area_removed, area.efferent_input_cortical_area_added,
				area.efferent_input_cortical_area_removed, area.recursive_cortical_area_added, area.recursive_cortical_area_removed]:
			if not wired.is_connected(_on_connection_changed):
				wired.connect(_on_connection_changed)
	var rules_changed := FeagiCore.feagi_local_cache.mapping_data.mapping_updated
	if not rules_changed.is_connected(_on_rules_changed):
		rules_changed.connect(_on_rules_changed)
	var updated := FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mass_updated
	if not updated.is_connected(_on_any_area_updated):
		updated.connect(_on_any_area_updated)


func _on_rules_changed(mapping: InterCorticalMappingSet) -> void:
	if mapping.source_cortical_area in _cortical_area_refs or mapping.destination_cortical_area in _cortical_area_refs:
		_on_connection_changed(null, mapping)


var _counting_synapses: bool = false
var _changed_while_counting: bool = false

## FEAGI reports the synapse counts with the area, not with the connection. A large connection takes it a while.
func _on_connection_changed(_other: AbstractCorticalArea, _mapping: InterCorticalMappingSet) -> void:
	if _leaving:
		return
	if _counting_synapses:
		_changed_while_counting = true
		return
	_counting_synapses = true
	for wait: float in [0.5, 2.5]:
		await get_tree().create_timer(wait).timeout
		if not is_instance_valid(self) or _leaving:
			return
		if not _areas_still_exist() or not FeagiCore.can_interact_with_feagi():
			break
		get_tree().call_group(NeuronDetails.GROUP, "read_again")
		var answer: FeagiRequestOutput = await FeagiCore.requests.get_cortical_areas(_cortical_area_refs, false)
		if answer.success and _areas_still_exist():
			var told: Dictionary = answer.decode_response_as_dict()
			for area in _cortical_area_refs:
				area.take_synapse_counts(told.get(String(area.cortical_ID), {}))
			refresh_soon()
	_counting_synapses = false
	if _changed_while_counting:
		_changed_while_counting = false
		_on_connection_changed(null, null)


func _on_any_area_updated(area: AbstractCorticalArea) -> void:
	if area in _cortical_area_refs:
		refresh_soon()


#region Applying edits

## An edit is sent when the user is done with it: a moment after Enter, after leaving the field or picking an option. Numbers with
## arrows and sizes with several axes wait longer, so that going from 1 to 9 or typing three axes is one change.
const APPLY_DELAY_SEC: float = 0.15
const APPLY_DELAY_STEPS_SEC: float = 0.9

signal edits_applied()

static var _sized_for: Array[StringName] = [] ## The areas the panel had its size for
var _apply_timer: Timer = null
var _to_apply: Array[Button] = [] ## The sections that wait for being sent
var _applying: bool = false
var _leaving: bool = false ## Closed, and only here until its last edits are sent
var _unit_id_question: WindowConfigurablePopup = null


## A panel made larger for one area does not stay so for the next.
func _start_at_usual_size() -> void:
	var ids: Array[StringName] = []
	for area in _cortical_area_refs:
		ids.append(area.cortical_ID)
	if ids == _sized_for:
		return
	_sized_for = ids
	NeuronLayerGrid.forget_height()
	_take_usual_width.call_deferred() # when the sections for these areas are in place


## Wide enough for every value, button and list.
func _take_usual_width() -> void:
	if not is_inside_tree() or _content_scroll == null:
		return
	BV.UI.workspace.reset_width(Workspace.SIDE.RIGHT, ceilf(_content_width() / BV.UI.loaded_theme_scale.x))
	fit_to_dock()


func _content_width() -> float:
	var around: float = _window_panel.get_combined_minimum_size().x - _content_scroll.get_combined_minimum_size().x \
			+ _content_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	return _window_internals.get_combined_minimum_size().x + around


## A section that was opened may need more room than the panel has.
func _make_room() -> void:
	if docked and is_inside_tree() and _content_width() > size.x + 1.0:
		_take_usual_width()


func _setup_applying() -> void:
	_apply_timer = Timer.new()
	_apply_timer.one_shot = true
	_apply_timer.timeout.connect(_apply_edits)
	add_child(_apply_timer)
	for field: LineEdit in find_children("*", "LineEdit", true, false):
		_leave_on_enter(field)
	for spin: SpinBox in find_children("*", "SpinBox", true, false):
		_leave_on_enter(spin.get_line_edit())
	for button in _apply_buttons():
		button.visible = false
	var ids := _modulations_node("ModulatorIds") as LineEdit
	if ids != null:
		ids.focus_exited.connect(_send_modulator_text)


## Enter finishes a field, so that the next key is not typed into it (Ctrl+Z undoes the change, not the typing).
func _leave_on_enter(field: LineEdit) -> void:
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus.call_deferred())


## OVERRIDDEN: Escape in a field puts back what it said and leaves the window open.
func _cancel_typing() -> bool:
	return _put_back_typing()


## A click anywhere outside the field applies what was typed, also on the parts of this panel that take no keyboard focus.
func _input(event: InputEvent) -> void:
	super(event)
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	if field == null or not is_ancestor_of(field):
		return
	var box: Control = field.get_parent() if field.get_parent() is SpinBox else field
	if not box.get_global_rect().has_point(get_global_mouse_position()):
		field.release_focus()


func _put_back_typing() -> bool:
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	if field == null or not is_ancestor_of(field):
		return false
	if field is AbstractLineInput:
		(field as AbstractLineInput).cancel_typing()
	elif field.get_parent() is SpinBox:
		field.text = str((field.get_parent() as SpinBox).value)
	elif field.name == &"ModulatorIds" and _has_unsent_modulator_text():
		field.text = _sent_modulator_text
	field.release_focus() # Escape first leaves the field, and only then the area
	return true


func _apply_buttons() -> Array[Button]:
	var buttons: Array[Button] = []
	for button: Button in [_button_summary_send, _button_coding_send, _button_firing_send, _button_memory_send, _button_pspp_send,
			_button_monitoring_send, _button_rml_apply, _modulations_node("ApplySubscriptions")]:
		if button != null:
			buttons.append(button)
	return buttons


func _apply_soon(send_button: Button, delay: float = APPLY_DELAY_SEC) -> void:
	if send_button not in _to_apply:
		_to_apply.append(send_button)
	if _apply_timer != null and not _leaving:
		_apply_timer.start(delay)


## Typing goes on: what was entered before waits for it.
func _apply_later() -> void:
	if _apply_timer != null and not _apply_timer.is_stopped():
		_apply_timer.start(APPLY_DELAY_STEPS_SEC)


## One section after the other. What FEAGI refuses stays in its field, and its Apply button shows up to try again.
func _apply_edits() -> void:
	if _applying:
		return
	_applying = true
	while not _to_apply.is_empty():
		var send_button: Button = _to_apply.pop_front()
		await _send(send_button)
		if send_button == _button_coding_send and send_button not in _to_apply and _has_unsent_edits(send_button):
			_growing_cortical_update.erase(send_button.name) # a choice, nothing typed to correct: show what FEAGI really has
			_refresh_from_cache_neuron_coding()
		send_button.visible = send_button not in _to_apply and _has_unsent_edits(send_button)
		if send_button == _button_summary_send and send_button not in _to_apply and not _has_unsent_edits(send_button):
			_close_previews() # the area itself shows it now
	_applying = false
	edits_applied.emit()


func has_edits_on_the_way() -> bool:
	return _applying or not _to_apply.is_empty()


## Returns when everything entered here has been sent.
func apply_now() -> void:
	_commit_focused_editor()
	if _apply_timer != null:
		_apply_timer.stop()
	_apply_edits()
	if _applying:
		await edits_applied


## The window goes at once. What was just entered is still sent, and only then is it freed.
func leave() -> void:
	if _leaving:
		return
	_leaving = true
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	if is_instance_valid(_unit_id_question) and not _unit_id_question.is_queued_for_deletion():
		_unit_id_question.close_window()
	await apply_now()
	queue_free()


func _areas_still_exist() -> bool:
	return not _cortical_area_refs.is_empty() and _cortical_area_refs.all(func(area: Variant) -> bool:
		return is_instance_valid(area) and FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(area.cortical_ID) == area)


func _send_modulator_text() -> void:
	if _has_unsent_modulator_text():
		_on_modulator_subscriptions_apply()


## The values as FEAGI has them, but never under the user's hands.
func _refresh_when_free() -> void:
	if _leaving or not is_inside_tree():
		return
	var focused := get_viewport().gui_get_focus_owner() as LineEdit
	if focused == null or not is_ancestor_of(focused):
		_refresh_all_relevant()
	elif not focused.focus_exited.is_connected(_refresh_when_free):
		focused.focus_exited.connect(_refresh_when_free, CONNECT_ONE_SHOT | CONNECT_DEFERRED)

#endregion


func _is_being_edited() -> bool:
	var focused: Control = get_viewport().gui_get_focus_owner()
	return _pending_io_preset != &"" or not _growing_cortical_update.is_empty() or (focused is LineEdit and is_ancestor_of(focused))


var _refresh_queued: bool = false

## Something else changed these areas: an undo, a drag in the 3D view, a rename in the explorer.
func refresh_soon(_what: Variant = null) -> void:
	if _refresh_queued or _leaving:
		return
	_refresh_queued = true
	(func() -> void:
		_refresh_queued = false
		if is_inside_tree() and not is_queued_for_deletion() and not _is_being_edited() and _cortical_area_refs.all(func(area: Variant) -> bool: return is_instance_valid(area) and area.current_parent_region != null):
			_refresh_all_relevant()).call_deferred()

## Ensure isvi layout signals are connected once.
func _connect_isvi_layout_signals() -> void:
	if _vector_position == null or _vector_dimensions_spin == null:
		return
	var layout_callable := _on_isvi_layout_changed.unbind(1)
	if not _vector_position.user_updated_vector.is_connected(layout_callable):
		_vector_position.user_updated_vector.connect(layout_callable)
	if not _vector_dimensions_spin.user_updated_vector.is_connected(layout_callable):
		_vector_dimensions_spin.user_updated_vector.connect(layout_callable)

func close_window() -> void:
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if FeagiCore.feagi_local_cache.agent_capabilities_updated.is_connected(_on_agent_capabilities_updated_for_delete_guard):
			FeagiCore.feagi_local_cache.agent_capabilities_updated.disconnect(_on_agent_capabilities_updated_for_delete_guard)
	super()
	BV.UI.selection_system.remove_override_usecase(SelectionSystem.OVERRIDE_USECASE.CORTICAL_PROPERTIES)
	_clear_aux_previews()
	# Cleanup isvi segment previews
	for preview in _isvi_segment_previews.values():
		if preview != null:
			preview.queue_free()
	_isvi_segment_previews.clear()

func _refresh_all_relevant() -> void:
	# A section with unsent edits keeps showing them, so Apply in one section never discards another's.
	if not _has_unsent_edits(_button_summary_send):
		_refresh_from_cache_summary() # all cortical areas have these
	_refresh_from_cache_monitoring()
	
	if _are_all_io_areas() and not _has_unsent_edits(_button_coding_send):
		_refresh_from_cache_neuron_coding()
	if not _has_unsent_edits(_button_firing_send) and AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_neuron_firing_parameters"):
		_refresh_from_cache_firing_parameters()
	if not _has_unsent_edits(_button_memory_send) and AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_memory_parameters"):
		_refresh_from_cache_memory()
	if not _has_unsent_edits(_button_pspp_send): # currently, all cortical areas have this
		_refresh_from_cache_psp()
	if not _has_unsent_edits(_button_rml_apply) and not _has_refused_leak_edit:
		_refresh_from_cache_rate_modulated_leak()
	
	# Ensure per-type UI permissions are re-applied after refresh (some refresh methods
	# adjust editability based on internal toggles, e.g. PSP).
	_apply_type_based_ui_restrictions()
	_apply_agent_device_registration_delete_guard()


## True when the section owned by [param send_button] holds edits that were not sent to FEAGI yet.
func _has_unsent_edits(send_button: Button) -> bool:
	if send_button == null:
		return false
	if send_button == _button_summary_send:
		if _pending_io_preset != &"":
			return true
		for segment in _isvi_all_segments:
			if segment.cortical_ID in _growing_cortical_update:
				return true
	return send_button.name in _growing_cortical_update


## Edits apply by themselves, also when the window closes, so there is never a question about them.
func has_unsaved_changes() -> bool:
	return false


func shows_areas(cortical_areas: Array[AbstractCorticalArea]) -> bool:
	if cortical_areas.size() != _cortical_area_refs.size():
		return false
	for area in cortical_areas:
		if area not in _cortical_area_refs:
			return false
	return true


## Forgets the edits of one section after FEAGI accepted them. Other sections keep theirs, and so does what was entered since.
func _discard_sent_edits(send_button: Button, sent: Dictionary) -> void:
	var names: Array[StringName] = [send_button.name]
	if send_button == _button_summary_send:
		for segment in _isvi_all_segments:
			names.append(segment.cortical_ID)
	for section in names:
		var edits: Variant = _growing_cortical_update.get(section)
		if not edits is Dictionary:
			continue
		for key: Variant in sent.get(section, {}):
			if edits.get(key) == sent[section][key]:
				edits.erase(key)
		if edits.is_empty():
			_growing_cortical_update.erase(section)


func _is_core_type_context() -> bool:
	# Never hardcode cortical IDs; enforce based on cortical type.
	return AbstractCorticalArea.array_oc_cortical_areas_type_identification(_cortical_area_refs) == AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE


## True when every selected area is the reserved power core (same ID family as [method AbstractCorticalArea.is_power_area]).
func _selection_is_only_power_core_areas() -> bool:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return false
	for area in _cortical_area_refs:
		if not AbstractCorticalArea.is_power_area(area.cortical_ID):
			return false
	return true


func _apply_type_based_ui_restrictions() -> void:
	# Currently only CORE has strict UI restrictions.
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	_apply_modulator_driver_locks()
	if !_is_core_type_context():
		return
	_apply_core_type_restrictions()


func _add_neuron_picker(area: AbstractCorticalArea) -> void:
	var section := NeuronPicker.build(area)
	section.add_theme_stylebox_override("panel", _section_dangerzone.get_theme_stylebox("panel"))
	_window_internals.add_child(section)
	_window_internals.move_child(section, 0)


func _ensure_modulations_section() -> void:
	if _section_dangerzone == null:
		return
	var parent := _section_dangerzone.get_parent()
	if parent == null or parent.get_node_or_null("Modulations") != null:
		return
	var section: VerticalCollapsibleHiding = ModulationsSection.build()
	var plate := _section_dangerzone.get_theme_stylebox("panel")
	if plate != null:
		section.add_theme_stylebox_override("panel", plate.duplicate())
	parent.add_child(section)
	parent.move_child(section, _section_dangerzone.get_index())
	_sync_modulator_expand_button()
	if BV != null and BV.UI != null and not BV.UI.theme_changed.is_connected(_sync_modulator_expand_button):
		BV.UI.theme_changed.connect(_sync_modulator_expand_button)
	_connect_modulator_button("RefreshInstances", _on_modulator_instances_refresh)
	_connect_modulator_button("SubscribeExisting", _on_modulator_subscribe_existing)
	_connect_modulator_button("CreateAndSubscribe", _on_modulator_create_and_subscribe)
	_connect_modulator_button("ApplySubscriptions", _on_modulator_subscriptions_apply)
	(_modulations_node("ModulatorIds") as LineEdit).text_changed.connect(_on_modulator_text_changed)
	_on_modulator_text_changed()
	FeagiCore.requests.modulators_changed.connect(_show_modulator_subscriptions)
	(_modulations_node("ModulatorType") as OptionButton).item_selected.connect(func(_index: int) -> void: _on_modulator_instances_refresh())
	_show_modulator_subscriptions()
	_on_modulator_instances_refresh()


## Theme scaler runs before this panel exists, so the arrow must copy a sibling's scaled size.
func _sync_modulator_expand_button(_theme: Theme = null) -> void:
	if _section_dangerzone == null:
		return
	var parent := _section_dangerzone.get_parent()
	if parent == null:
		return
	var section := parent.get_node_or_null("Modulations")
	var reference := _section_dangerzone.get_node_or_null("VerticalCollapsible/HBoxContainer/Collapsible_Toggle") as TextureButton
	ModulationsSection.match_expand_button(section, reference)


func _connect_modulator_button(node_name: String, handler: Callable) -> void:
	var button := _modulations_node(node_name) as Button
	if button == null:
		push_error("AdvancedCorticalProperties: missing modulators button '%s'" % node_name)
		return
	button.pressed.connect(handler)


func _modulations_node(node_name: String) -> Node:
	if _section_dangerzone == null:
		return null
	var parent := _section_dangerzone.get_parent()
	if parent == null:
		return null
	var section := parent.get_node_or_null("Modulations")
	if section == null:
		return null
	return section.find_child(node_name, true, false)


## What each area subscribes to in FEAGI now. Null when FEAGI does not answer.
func _read_modulator_subscriptions() -> Variant:
	var by_area: Array[PackedStringArray] = []
	for area in _cortical_area_refs.duplicate():
		var output: FeagiRequestOutput = await FeagiCore.requests.get_cortical_area(area.cortical_ID, false)
		if output == null or output.has_errored or not output.success:
			return null
		var record: Dictionary = output.decode_response_as_dict()
		var ids: Variant = record.get("modulators", null)
		if ids == null and record.get("properties", null) is Dictionary:
			ids = record["properties"].get("modulators", null)
		by_area.append(PackedStringArray(ids if ids is Array else []))
	return by_area


## Shows the subscriptions, unless something is being typed there. With several areas only when they all have the same.
func _show_modulator_subscriptions() -> void:
	if not FeagiCore.can_interact_with_feagi():
		return
	var by_area: Variant = await _read_modulator_subscriptions()
	if by_area == null or not is_inside_tree() or _has_unsent_modulator_text():
		return
	var field := _modulations_node("ModulatorIds") as LineEdit
	if field == null or by_area.is_empty():
		return
	var same: bool = by_area.all(func(ids: PackedStringArray) -> bool: return ids == by_area[0])
	field.text = ",".join(by_area[0]) if same else ""
	field.placeholder_text = "" if same else "different for each area"
	_sent_modulator_text = field.text
	_on_modulator_text_changed()


## Adds one instance to what each area already subscribes to.
func _subscribe_to_modulator(instance_id: String) -> void:
	var areas := _cortical_area_refs.duplicate()
	var by_area: Variant = await _read_modulator_subscriptions()
	if by_area == null:
		BV.NOTIF.add_notification("FEAGI did not answer. Nothing was subscribed.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	FeagiCore.requests.changes.begin("subscription to %s" % instance_id)
	for i in areas.size():
		if instance_id not in by_area[i]:
			var ids: Array = Array(by_area[i]) + [instance_id]
			await FeagiCore.requests.update_cortical_area(areas[i].cortical_ID, {"modulators": ids})
	FeagiCore.requests.changes.end()
	FeagiCore.requests.modulators_changed.emit()


func _modulator_ids_from_field(field: LineEdit) -> PackedStringArray:
	var ids: PackedStringArray = []
	for part in field.text.split(",", false):
		var trimmed := str(part).strip_edges()
		if not trimmed.is_empty() and trimmed not in ids:
			ids.append(trimmed)
	return ids


## The list of subscriptions as it was opened or last sent.
var _sent_modulator_text: String = ""
## Leak values that cannot be sent yet, because the lowest is above the highest.
var _has_refused_leak_edit: bool = false


func _has_unsent_modulator_text() -> bool:
	var field := _modulations_node("ModulatorIds") as LineEdit
	return field != null and field.text != _sent_modulator_text


func _on_modulator_text_changed(_text: String = "") -> void:
	var apply := _modulations_node("ApplySubscriptions") as Button
	if apply != null:
		apply.disabled = not _has_unsent_modulator_text()


func _on_modulator_subscriptions_apply() -> void:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	var field := _modulations_node("ModulatorIds") as LineEdit
	if field == null:
		return
	var ids: Array = []
	for instance_id in _modulator_ids_from_field(field):
		ids.append(instance_id)
	var listing: FeagiRequestOutput = await FeagiCore.requests.list_modulators()
	if listing != null and listing.success and not listing.has_errored:
		var problem := ModulationsSection.unsuitable(ids, listing.decode_response_as_dict())
		if problem != "":
			BV.NOTIF.add_notification(problem, NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
			field.text = _sent_modulator_text
			_on_modulator_text_changed()
			return
	await FeagiCore.requests.update_cortical_areas(_cortical_area_refs, {"modulators": ids})
	FeagiCore.requests.modulators_changed.emit()
	_sent_modulator_text = field.text
	_on_modulator_text_changed()


func _on_modulator_subscribe_existing() -> void:
	var existing := _modulations_node("ExistingModulator") as OptionButton
	if existing == null:
		return
	var instance_id := existing.get_item_text(existing.selected) if existing.item_count > 0 and existing.selected >= 0 else "("
	if instance_id.begins_with("("):
		BV.NOTIF.add_notification("Pick an instance first. Refresh instances lists them.")
		return
	await _subscribe_to_modulator(instance_id)


func _on_modulator_instances_refresh() -> void:
	var existing := _modulations_node("ExistingModulator") as OptionButton
	var type_list := _modulations_node("ModulatorType") as OptionButton
	if existing == null or type_list == null:
		return
	var selected_type := type_list.get_item_text(type_list.selected)
	var response: FeagiRequestOutput = await FeagiCore.requests.list_modulators()
	existing.clear()
	if response == null or response.has_errored:
		existing.add_item("(list failed)")
		return
	var payload: Dictionary = response.decode_response_as_dict()
	var added := 0
	for instance_id in payload.keys():
		var body: Variant = payload[instance_id]
		if body is Dictionary and str(body.get("type", "")) == selected_type:
			existing.add_item(str(instance_id))
			added += 1
	if added == 0:
		existing.add_item("(none of this type)")


func _on_modulator_create_and_subscribe() -> void:
	var type_list := _modulations_node("ModulatorType") as OptionButton
	var new_id := _modulations_node("NewModulatorId") as LineEdit
	var magnitude := _modulations_node("NewModulatorMagnitude") as LineEdit
	if type_list == null or new_id == null or magnitude == null:
		return
	var instance_id := new_id.text.strip_edges()
	if instance_id.is_empty():
		BV.NOTIF.add_notification("Give the new instance an id first.")
		new_id.grab_focus()
		return
	if not magnitude.text.is_valid_float():
		BV.NOTIF.add_notification("The magnitude has to be a number.")
		magnitude.grab_focus()
		return
	var created: FeagiRequestOutput = await FeagiCore.requests.create_modulator(instance_id, {
		"type": type_list.get_item_text(type_list.selected),
		"magnitude_percent": float(magnitude.text),
		"effect_duration_bursts": 1,
		"rest_bursts": 0,
		"graded": false,
	})
	if created == null or created.has_errored:
		BV.NOTIF.add_notification("FEAGI could not create %s." % instance_id, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	await _subscribe_to_modulator(instance_id)
	if is_inside_tree():
		_on_modulator_instances_refresh()


func _apply_modulator_driver_locks() -> void:
	var all_drivers := true
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		all_drivers = false
	else:
		for area in _cortical_area_refs:
			if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
				all_drivers = false
				break
	if not all_drivers:
		return
	if _line_Refactory_Period != null:
		_line_Refactory_Period.editable = false
	if _line_Consecutive_Fire_Count != null:
		_line_Consecutive_Fire_Count.editable = false
	if _line_Snooze_Period != null:
		_line_Snooze_Period.editable = false
	if _button_MP_Driven_PSP != null:
		_button_MP_Driven_PSP.disabled = true


func _apply_core_type_restrictions() -> void:
	# Rule: on CORE areas, with the exception of the position field and connections,
	# everything else should be readonly and grayed out.
	#
	# NOTE: Connections section is already single-select only; do not disable it.
	# NOTE: Position is editable only for single-select in existing behavior; we preserve that.
	var is_single: bool = _cortical_area_refs.size() == 1
	
	# Summary (allow only position)
	if _line_cortical_name != null:
		_line_cortical_name.editable = false
	if _region_button != null:
		_region_button.disabled = true
	if _device_count != null:
		_device_count.editable = false
	if _line_voxel_neuron_density != null:
		_line_voxel_neuron_density.editable = false
	if _line_synaptic_attractivity != null:
		_line_synaptic_attractivity.editable = false
	if _vector_dimensions_spin != null:
		_vector_dimensions_spin.editable = false
	if _vector_dimensions_nonspin != null:
		_vector_dimensions_nonspin.editable = false
	if _vector_visualization_voxel_granularity != null:
		_vector_visualization_voxel_granularity.editable = false
	
	if _vector_position != null and is_single:
		_vector_position.editable = true
	
	# Apply button: keep available for position updates (it will remain disabled until a change).
	# No action required here.
	
	# Neuron Firing Parameters
	if _button_MP_Accumulation != null:
		_button_MP_Accumulation.disabled = true
	if _line_Fire_Threshold != null:
		_line_Fire_Threshold.editable = false
	if _line_Threshold_Limit != null:
		_line_Threshold_Limit.editable = false
	if _line_neuron_excitability != null:
		_line_neuron_excitability.editable = false
	if _line_Degeneracy_Constant != null and not _selection_is_only_power_core_areas():
		_line_Degeneracy_Constant.editable = false
	if _line_Refactory_Period != null:
		_line_Refactory_Period.editable = false
	if _line_Leak_Constant != null:
		_line_Leak_Constant.editable = false
	if _line_Leak_Variability != null:
		_line_Leak_Variability.editable = false
	if _line_Consecutive_Fire_Count != null:
		_line_Consecutive_Fire_Count.editable = false
	if _line_Snooze_Period != null:
		_line_Snooze_Period.editable = false
	if _line_Threshold_Inc != null:
		_line_Threshold_Inc.editable = false
	if _button_firing_send != null:
		_button_firing_send.disabled = true
	
	# Memory
	if _line_initial_neuron_lifespan != null:
		_line_initial_neuron_lifespan.editable = false
	if _line_lifespan_growth_rate != null:
		_line_lifespan_growth_rate.editable = false
	if _line_longterm_memory_threshold != null:
		_line_longterm_memory_threshold.editable = false
	if _line_temporal_depth != null:
		_line_temporal_depth.editable = false
	if _dropdown_mp_encoding != null:
		_dropdown_mp_encoding.disabled = true
	if _line_mp_delta_quantization != null:
		_line_mp_delta_quantization.editable = false
	if _line_mp_ratio_quantization != null:
		_line_mp_ratio_quantization.editable = false
	if _button_memory_send != null:
		_button_memory_send.disabled = true
	
	# Post Synaptic Potential Parameters — power core: only PSP value + uniformity editable.
	if _selection_is_only_power_core_areas():
		if _line_PSP_Max != null:
			_line_PSP_Max.editable = false
		if _button_MP_Driven_PSP != null:
			_button_MP_Driven_PSP.disabled = true
		if _line_Post_Synaptic_Potential != null:
			# Genome may still have MP-driven PSP on; line shows "—" and must stay non-editable.
			_line_Post_Synaptic_Potential.editable = (
				_button_MP_Driven_PSP == null or not _button_MP_Driven_PSP.button_pressed
			)
		if _button_PSP_Uniformity != null:
			_button_PSP_Uniformity.disabled = false
	else:
		if _line_Post_Synaptic_Potential != null:
			_line_Post_Synaptic_Potential.editable = false
		if _line_PSP_Max != null:
			_line_PSP_Max.editable = false
		if _button_PSP_Uniformity != null:
			_button_PSP_Uniformity.disabled = true
		if _button_MP_Driven_PSP != null:
			_button_MP_Driven_PSP.disabled = true
		if _button_pspp_send != null:
			_button_pspp_send.disabled = true
	
	# Monitoring
	if membrane_toggle != null:
		membrane_toggle.disabled = true
	if post_synaptic_toggle != null:
		post_synaptic_toggle.disabled = true
	if render_activity_toggle != null:
		render_activity_toggle.disabled = true
	if _button_monitoring_send != null:
		_button_monitoring_send.disabled = true
	
	# Danger Zone (delete/reset)
	# Use direct node lookup to avoid expanding the exported node_paths list in the .tscn.
	if _section_dangerzone != null:
		var dz_root: Node = _section_dangerzone
		var delete_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Delete/DeleteButton")
		if delete_btn is BaseButton:
			(delete_btn as BaseButton).disabled = true
		var reset_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Reset/ResetButton")
		if reset_btn is BaseButton:
			(reset_btn as BaseButton).disabled = true
		var reset_w_btn: Node = dz_root.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/ResetWeights/ResetWeightsButton")
		if reset_w_btn is BaseButton:
			(reset_w_btn as BaseButton).disabled = true
	if _button_rml_apply != null:
		_button_rml_apply.disabled = true
	if _rml_toggle_enabled != null:
		_rml_toggle_enabled.disabled = true
	_rml_apply_homeostatic_param_block_state()


## Disables the danger-zone delete control when a connected agent still declares this area in device registrations.
func _apply_agent_device_registration_delete_guard() -> void:
	if _section_dangerzone == null or _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	var dz_root: Node = _section_dangerzone
	var delete_btn: Node = dz_root.get_node_or_null(
		"VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesDangerZone/Delete/DeleteButton"
	)
	if not (delete_btn is BaseButton):
		return
	var btn := delete_btn as BaseButton
	if not AbstractCorticalArea.can_all_areas_be_deleted(_cortical_area_refs):
		btn.disabled = true
		var r: String = ""
		for a in _cortical_area_refs:
			if not a.user_can_delete_this_area:
				r = a.user_delete_blocked_reason()
				if not r.is_empty():
					break
		btn.tooltip_text = r if not r.is_empty() else "This cortical area cannot be deleted."
	else:
		btn.disabled = false
		btn.tooltip_text = "DELETE Cortical Area"


func _on_agent_capabilities_updated_for_delete_guard() -> void:
	_apply_agent_device_registration_delete_guard()

#NOTE custom logic for sections
func _toggle_visiblity_based_on_advanced_mode(is_advanced_options_visible: bool) -> void:
	for control in controls_to_hide_in_simple_mode:
		control.visible = is_advanced_options_visible
	if _memory_section_enabled:
		_section_memory.visible = is_advanced_options_visible
	# Hidden by product/UI request.
	_section_cortical_area_monitoring.visible = false
	_apply_memory_firing_parameter_rows_visibility()

func _update_control_with_value_from_areas(control: Control, composition_section_name: StringName, property_name: StringName) -> void:
	if control == null:
		push_error("AdvancedCorticalProperties: Attempted to update null control for property '%s'" % property_name)
		return
	if control is Vector3iField:
		var values: Array[Vector3i] = []
		for area in _cortical_area_refs:
			values.append(area.return_property_by_name_and_section(composition_section_name, property_name))
		(control as Vector3iField).set_common(values)
		return
	if AbstractCorticalArea.do_cortical_areas_have_matching_values_for_property(_cortical_area_refs, composition_section_name, property_name):
		_set_control_to_value(control, _cortical_area_refs[0].return_property_by_name_and_section(composition_section_name, property_name))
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

func _set_control_to_value(control: Control, value: Variant) -> void:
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
func _connect_control_to_update_button(control: Control, FEAGI_key_name: StringName, send_update_button: Button) -> void:
	if control == null:
		push_error("AdvancedCorticalProperties: Attempted to connect null control for key '%s'" % FEAGI_key_name)
		return
	if (control as Variant).has_signal("user_interacted"):
		(control as Variant).user_interacted.connect(_apply_later)
	if control is TextInput:
		(control as TextInput).text_confirmed.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is IntInput:
		(control as IntInput).int_confirmed.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is FloatInput:
		(control as FloatInput).float_confirmed.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is ToggleButton:
		(control as ToggleButton).toggled.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3iField:
		(control as Vector3iField).user_updated_vector.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3iSpinboxField:
		(control as Vector3iSpinboxField).user_updated_vector.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is Vector3fField:
		(control as Vector3fField).user_updated_vector.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is IntSpinBox:
		(control as IntSpinBox).value_changed.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	if control is DropDown:
		(control as DropDown).option_changed.connect(_add_to_dict_to_send.bindv([send_update_button, FEAGI_key_name]))
		return
	
func _add_to_dict_to_send(value: Variant, send_button: Button, key_name: StringName) -> void:
	if !send_button.name in _growing_cortical_update:
		_growing_cortical_update[send_button.name] = {}
	if key_name == "unit_id" and _cortical_area_refs != null and _cortical_area_refs.size() == 1:
		var current_unit_id: int = _cortical_area_refs[0].unit_id
		var new_unit_id: int = int(value)
		if new_unit_id == current_unit_id:
			if _growing_cortical_update[send_button.name].has(key_name):
				_growing_cortical_update[send_button.name].erase(key_name)
			if _growing_cortical_update[send_button.name].is_empty():
				_growing_cortical_update.erase(send_button.name)
				send_button.disabled = true
			return
	var original_value = value
	if value is Vector3i:
		value = FEAGIUtils.vector3i_to_array(value)
		if key_name == "visualization_voxel_granularity":
			print("🔵 UI: visualization_voxel_granularity changed from Vector3i %s to array %s" % [original_value, value])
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
	_growing_cortical_update[send_button.name][key_name] = value
	if key_name == "visualization_voxel_granularity":
		print("🔵 UI: Added %s = %s to update dict for button %s" % [key_name, value, send_button.name])
	send_button.disabled = false
	_apply_soon(send_button, APPLY_DELAY_STEPS_SEC if original_value is Vector3i or original_value is Vector3 or key_name in [&"unit_id", &"dev_count"] else APPLY_DELAY_SEC)

## Several areas may have sizes of which the user changed only one axis: each keeps its others.
func _update_areas(update_data: Dictionary) -> FeagiRequestOutput:
	if update_data.has("parent_region_id"): # another circuit is a move, like the one in the quick menu
		var circuit: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(StringName(update_data["parent_region_id"]), null)
		update_data.erase("parent_region_id")
		var moving: Array[GenomeObject] = []
		moving.assign(_cortical_area_refs)
		var moved: FeagiRequestOutput = await FeagiCore.requests.move_objects_to_region(circuit, moving)
		if moved.has_errored or update_data.is_empty():
			return moved
	if not update_data.has("cortical_dimensions"):
		return await FeagiCore.requests.update_cortical_areas(_cortical_area_refs, update_data)
	var by_size: Dictionary = {}
	for area in _cortical_area_refs:
		var same: Array[AbstractCorticalArea] = []
		by_size.get_or_add(_vector_dimensions_nonspin.put_into(area.dimensions_3D), same).append(area)
	var result: FeagiRequestOutput = null
	FeagiCore.requests.changes.begin("%s of %d areas" % [GenomeChangeLog.name_for_settings(update_data.keys()), _cortical_area_refs.size()], self)
	for new_size: Vector3i in by_size:
		var data: Dictionary = update_data.duplicate(true)
		data["cortical_dimensions"] = FEAGIUtils.vector3i_to_array(new_size)
		result = await FeagiCore.requests.update_cortical_areas(by_size[new_size], data)
		if result.has_errored:
			break
	FeagiCore.requests.changes.end(self)
	return result


func _send_update(send_button: Button) -> void:
	_commit_focused_editor()
	_apply_soon(send_button)


func _send(send_button: Button) -> void:
	if not _areas_still_exist():
		_growing_cortical_update.clear()
		return
	var sent: Dictionary = _growing_cortical_update.duplicate(true)
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot send update - FeagiCore or requests not available")
		return
	
	# CRITICAL: Block isvi updates if capacity would overflow
	if _is_isvi_segment and _isvi_would_overflow:
		print("🚨 BLOCKED UPDATE - Cannot apply: would exceed NPU capacity!")
		return

	# Unit-index confirmation must be decided before any await. _confirm_unit_id_update
	# clears its skip flag as soon as this function yields.
	var waiting_for_unit_id_confirm := false
	if send_button.name in _growing_cortical_update:
		var peek_payload: Variant = _growing_cortical_update[send_button.name]
		if peek_payload is Dictionary and _should_confirm_unit_id_update(peek_payload):
			waiting_for_unit_id_confirm = true

	if not waiting_for_unit_id_confirm and send_button == _button_summary_send and _pending_io_preset != &"":
		var io_ok: bool = await _commit_pending_io_preset()
		if not io_ok:
			_refresh_summary_apply_enabled_state()
			return
		if not (send_button.name in _growing_cortical_update):
			_refresh_summary_apply_enabled_state()
			return
	
	if send_button.name in _growing_cortical_update:
		var update_data: Dictionary = _growing_cortical_update[send_button.name].duplicate(true)
		if send_button == _button_firing_send:
			_strip_memory_inapplicable_firing_keys(update_data)
		if update_data.is_empty():
			send_button.disabled = true
			_growing_cortical_update.erase(send_button.name)
			return
		if _should_confirm_unit_id_update(update_data):
			_show_unit_id_update_confirmation(update_data, send_button)
			return
		send_button.disabled = true
		if len(_cortical_area_refs) > 1:
			var area_names = []
			for area in _cortical_area_refs:
				area_names.append(area.cortical_ID)
			var area_names_str = ", ".join(area_names)  # Join array elements with commas
			print("UI: Attempting to update %d cortical areas %s with data: %s" % [len(_cortical_area_refs), area_names_str, update_data])
			var result: FeagiRequestOutput = await _update_areas(update_data)
			if result.has_errored and result.failed_requirement_key != &"NO_ROOM":
				# Get detailed error information
				var error_details = result.decode_response_as_generic_error_code()
				var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
				
				# Log detailed error information
				push_error("UI: Failed to update cortical areas %s. %s" % [area_names_str, error_message])
				print("UI: Update failed for cortical areas %s" % area_names_str)
				print("UI: - Update data sent: %s" % update_data)
				print("UI: - Error details: %s" % error_message)
				print("UI: - Has timed out: %s" % result.has_timed_out)
				print("UI: - Failed requirement: %s" % result.failed_requirement)
				print("UI: - Failed requirement key: %s" % result.failed_requirement_key)
				
				# Show popup with more detailed error message
				var detailed_popup_message = "FEAGI was unable to update cortical areas %s.\n\n%s\n\nCheck console for full details." % [area_names_str, error_message]
				BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
				send_button.disabled = false # Keep the edits so the user can correct them and try again
			else:
				_discard_sent_edits(send_button, sent)
				print("✅ UI: Successfully updated cortical areas %s" % area_names_str)
				print("🔵 UI: Refreshing UI from cache to show updated values...")
				# Refresh UI from cache to show updated values
				_refresh_when_free()
				print("🔵 UI: Refresh complete. Current visualization_voxel_granularity value: %s" % _cortical_area_refs[0].visualization_voxel_granularity)
		else:
			# Special handling for isvi segments - need to update all segments in the group
			if _is_isvi_segment and len(_isvi_all_segments) > 1:
				print("UI: Updating %d isvi segments..." % len(_isvi_all_segments))
				
				var success_count = 0
				var failed_areas = []
				
				FeagiCore.requests.changes.begin("", self) # one step of undo for the whole view
				# Send updates for all segments that have changes
				for segment in _isvi_all_segments:
					var segment_update_data: Dictionary = {}
					# isvi layout edits are stored per-segment by cortical_ID.
					# Regular control edits are stored by send button name.
					if segment.cortical_ID in _growing_cortical_update:
						segment_update_data = _growing_cortical_update[segment.cortical_ID].duplicate(true)
					elif send_button.name in _growing_cortical_update:
						segment_update_data = _growing_cortical_update[send_button.name].duplicate(true)
					
					if segment_update_data.is_empty():
						continue
					var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(segment.cortical_ID, segment_update_data)
					if result.has_errored:
						failed_areas.append(segment.cortical_ID)
					else:
						success_count += 1
				
				FeagiCore.requests.changes.end(self)
				if len(failed_areas) > 0:
					var error_message = "Failed to update %d/%d isvi segments: %s" % [len(failed_areas), len(_isvi_all_segments), ", ".join(failed_areas)]
					BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Partial Update Failure", error_message))
				else:
					print("UI: Successfully updated all %d isvi segments" % success_count)
				_discard_sent_edits(send_button, sent)
				# Refresh UI from cache to show updated values
				_refresh_when_free()
			else:
				# Normal single area update
				var cortical_id = _cortical_area_refs[0].cortical_ID
				var remaining_update_data = update_data.duplicate(true)
				var group_update_data: Dictionary = {}
				if update_data.has("unit_id"):
					group_update_data["unit_id"] = update_data["unit_id"]
					remaining_update_data.erase("unit_id")
				if not group_update_data.is_empty():
					var group_success = await _send_unit_group_update(send_button, group_update_data)
					if not group_success:
						send_button.disabled = false
						return
				if send_button == _button_coding_send:
					remaining_update_data = _finalize_neuron_coding_update(remaining_update_data, _cortical_area_refs[0])
					if remaining_update_data.is_empty():
						send_button.disabled = false
						return
					var new_id = remaining_update_data.get("new_cortical_id", "")
					if new_id != "":
						print("BV [NEURAL-CODING]: Requesting ID update %s -> %s" % [cortical_id, new_id])
				if remaining_update_data.is_empty():
					_discard_sent_edits(send_button, sent)
					_refresh_when_free()
					return
				print("UI: Attempting to update cortical area '%s' with data: %s" % [cortical_id, remaining_update_data])
				var result: FeagiRequestOutput
				if remaining_update_data.has("parent_region_id"):
					result = await _update_areas(remaining_update_data)
				else:
					result = await FeagiCore.requests.update_cortical_area(cortical_id, remaining_update_data)
				if result.failed_requirement_key == &"NO_ROOM": # said already
					_discard_sent_edits(send_button, sent)
					_refresh_when_free()
				elif result.has_errored:
					# Get detailed error information
					var error_details = result.decode_response_as_generic_error_code()
					var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
					
					# Log detailed error information
					push_error("UI: Failed to update cortical area '%s'. %s" % [cortical_id, error_message])
					print("UI: Update failed for cortical area '%s'" % cortical_id)
					print("UI: - Update data sent: %s" % remaining_update_data)
					print("UI: - Error details: %s" % error_message)
					print("UI: - Has timed out: %s" % result.has_timed_out)
					print("UI: - Failed requirement: %s" % result.failed_requirement)
					print("UI: - Failed requirement key: %s" % result.failed_requirement_key)
					
					# Show popup with more detailed error message
					var detailed_popup_message = "FEAGI was unable to update cortical area '%s'.\n\n%s\n\nCheck console for full details." % [cortical_id, error_message]
					BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
					send_button.disabled = false # Keep the edits so the user can correct them and try again
				else:
					_discard_sent_edits(send_button, sent)
					if remaining_update_data.has("cortical_name"):
						SelectionActions.say_if_name_is_taken(str(remaining_update_data["cortical_name"]), SelectionActions.all_areas(), _cortical_area_refs[0])
					print("✅ UI: Successfully updated cortical area '%s'" % cortical_id)
					print("🔵 UI: Refreshing UI from cache to show updated values...")
					# Refresh UI from cache to show updated values
					_refresh_when_free()
					if len(_cortical_area_refs) > 0:
						print("🔵 UI: Refresh complete. Current visualization_voxel_granularity value: %s" % _cortical_area_refs[0].visualization_voxel_granularity)


func _should_confirm_unit_id_update(update_data: Dictionary) -> bool:
	if _skip_unit_id_confirmation:
		return false
	if len(_cortical_area_refs) != 1:
		return false
	if not _are_all_io_areas():
		return false
	if not update_data.has("unit_id"):
		return false
	return true

func _show_unit_id_update_confirmation(update_data: Dictionary, send_button: Button) -> void:
	var area = _cortical_area_refs[0]
	var taken_by := _area_with_unit_index(area, int(update_data.get("unit_id", area.unit_id)))
	if taken_by != null:
		BV.NOTIF.add_notification("Unit Index %d belongs to %s." % [int(update_data["unit_id"]), taken_by.friendly_name], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		_on_unit_id_answered(send_button)
		return
	var member_names = _get_unit_group_member_names(area)
	var members_text = ""
	if member_names.is_empty():
		members_text = "- (no members found)"
	else:
		members_text = "- " + "\n- ".join(member_names)
	var unit_name = String(area.friendly_name)
	if unit_name.strip_edges() == "":
		unit_name = String(area.cortical_ID)
	var current_value = str(area.unit_id)
	var new_value = str(int(update_data.get("unit_id", area.unit_id)))
	var message = "You are about to change the Unit Index of %s from %s to %s.\nBe aware that changing the Unit ID of a subunit will require the change of all subunits.\n\nHere is the list of all impacted subunits:\n%s" % [unit_name, current_value, new_value, members_text]
	var confirm_action: Callable = _confirm_unit_id_update.bind(send_button)
	var popup: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Confirm Unit Index Update",
		message,
		confirm_action,
		"Apply"
	)
	if _leaving: # nobody is there to answer
		return
	_unit_id_question = BV.WM.spawn_popup(popup)
	_unit_id_question.tree_exited.connect(_on_unit_id_answered.bind(send_button), CONNECT_DEFERRED)


## An area outside the unit of [param area] that already has the id this unit would get, or null.
func _area_with_unit_index(area: AbstractCorticalArea, unit_index: int) -> AbstractCorticalArea:
	var members := _get_unit_group_members(area)
	for member in members:
		var taken: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(_compute_unit_index_cortical_id(member.cortical_ID, unit_index)), null)
		if taken != null and taken not in members:
			return taken
	return null


## Anything but Apply leaves the Unit Index as it was.
func _on_unit_id_answered(send_button: Button) -> void:
	if _leaving or _unit_id_confirmed or not _growing_cortical_update.has(send_button.name):
		return
	_growing_cortical_update[send_button.name].erase("unit_id")
	if _growing_cortical_update[send_button.name].is_empty():
		_growing_cortical_update.erase(send_button.name)
		send_button.visible = false
	else:
		_apply_soon(send_button)
	_refresh_when_free()

var _unit_id_confirmed: bool = false

func _confirm_unit_id_update(send_button: Button) -> void:
	_unit_id_confirmed = true
	_skip_unit_id_confirmation = true
	await _send(send_button)
	_skip_unit_id_confirmation = false
	_unit_id_confirmed = false
	send_button.visible = _has_unsent_edits(send_button)

func _send_unit_group_update(send_button: Button, update_data: Dictionary) -> bool:
	var area = _cortical_area_refs[0]
	var members = _get_unit_group_members(area)
	if members.is_empty():
		var message = "No unit group members were found for this unit. Unable to apply the Unit Index update."
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	var changes: GenomeChangeLog = FeagiCore.requests.changes
	var result: FeagiRequestOutput = null
	changes.begin("", self) # one step of undo for the whole unit
	for member in members:
		var data: Dictionary = update_data.duplicate(true)
		if data.has("unit_id") and String(member.friendly_name).ends_with(" Unit %d" % member.unit_id): # FEAGI's own name for it
			data["cortical_name"] = String(member.friendly_name).trim_suffix(str(member.unit_id)) + str(int(data["unit_id"]))
		result = await FeagiCore.requests.update_cortical_area(member.cortical_ID, data)
		if result.has_errored:
			break
	changes.end(self)
	if result.has_errored:
		var error_details = result.decode_response_as_generic_error_code()
		var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
		push_error("UI: Failed to update unit group. %s" % error_message)
		var detailed_popup_message = "FEAGI was unable to update the unit group.\n\n%s\n\nCheck console for full details." % error_message
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	_refresh_all_relevant()
	return true

func _compute_unit_index_cortical_id(cortical_id: StringName, new_unit_id: int) -> StringName:
	if not ClassDB.class_exists("FeagiDataDeserializer"):
		push_error("AdvancedCorticalProperties: FeagiDataDeserializer not available for unit ID computation")
		return ""
	var resolver: Object = ClassDB.instantiate("FeagiDataDeserializer")
	if resolver == null or not resolver.has_method("compute_io_cortical_id_with_unit_index"):
		push_error("AdvancedCorticalProperties: compute_io_cortical_id_with_unit_index not available")
		return ""
	var result: Dictionary = resolver.call("compute_io_cortical_id_with_unit_index", cortical_id, new_unit_id)
	if not result.get("success", false):
		push_error("AdvancedCorticalProperties: Failed to compute unit index cortical ID: %s" % result.get("error", "unknown"))
		return ""
	return StringName(result.get("cortical_id", ""))

func _get_unit_group_member_names(area: AbstractCorticalArea) -> Array[String]:
	var members = _get_unit_group_members(area)
	var names: Array[String] = []
	for cortical_area in members:
		var display_name = String(cortical_area.friendly_name)
		if display_name.strip_edges() == "":
			display_name = String(cortical_area.cortical_ID)
		names.append("%s (subunit %d)" % [display_name, cortical_area.subunit_id])
	names.sort()
	return names

func _get_unit_group_members(area: AbstractCorticalArea) -> Array[AbstractCorticalArea]:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return []
	var all_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	return area.get_unit_group_members(all_areas)
		

func _commit_focused_editor() -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var focused: Control = vp.gui_get_focus_owner()
	if focused == null:
		return
	focused.release_focus()


## OVERRIDDEN from Window manager, to save previous position and collapsible states
func export_window_details() -> Dictionary:
	return {
		"position": position if not docked else _floating_position if _floating_position != Vector2.INF else Vector2.ZERO,
		"floated": not docked or _floating_position != Vector2.INF,
		"sections": _get_expanded_sections()
	}

## OVERRIDDEN from Window manager, to load previous position and collapsible states
func import_window_details(previous_data: Dictionary) -> void:
	if previous_data.get("floated", false):
		_floating_position = Vector2(previous_data["position"])
	docked = true # so that it is placed again
	fit_to_dock()
	_set_expanded_sections(previous_data.get("sections", {}))

## Which sections are open, by name
func _get_expanded_sections() -> Dictionary:
	var output: Dictionary = {}
	for child in _window_internals.get_children():
		if child is VerticalCollapsibleHiding and child.name != NeuronPicker.SECTION_NAME:
			output[String(child.name)] = (child as VerticalCollapsibleHiding).is_open
	return output

func _set_expanded_sections(expanded: Dictionary) -> void:
	for child in _window_internals.get_children():
		if child is VerticalCollapsibleHiding and expanded.has(String(child.name)):
			(child as VerticalCollapsibleHiding).is_open = expanded[String(child.name)]

func _setup_bm_prevew() -> void:
	# Determine the cortical area context (if any)
	var existing_area = _cortical_area_refs[0] if _cortical_area_refs.size() == 1 else null
	
	# Prefer BM of the cortical area's direct parent region.
	# If that tab/view is not open, use the BM currently visualizing this cortical area
	# (e.g. parent-region plate view).
	var host_bm: UI_BrainMonitor_3DScene = null
	if existing_area and existing_area.current_parent_region:
		host_bm = BV.UI.get_brain_monitor_for_region(existing_area.current_parent_region)
	if host_bm == null and existing_area != null:
		host_bm = BV.UI.get_brain_monitor_for_cortical_area(existing_area)
	if host_bm == null:
		push_error("AdvancedCorticalProperties: No brain monitor found for cortical area preview.")
		return
	
	var cortical_type = _cortical_area_refs[0].cortical_type if _cortical_area_refs.size() > 0 else AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN
	var host_preview_position: Vector3i = _get_preview_position_for_bm(host_bm, existing_area)
	if _preview == null:
		# For isvi segments, don't connect move/resize signals - we handle updates manually via _on_isvi_layout_changed
		var moves: Array[Signal] = []
		var resizes: Array[Signal] = []
		if not _is_isvi_segment:
			moves.append(_vector_position.user_updated_vector)
			resizes.append(_vector_dimensions_spin.user_updated_vector)
		var closes: Array[Signal] = [close_window_requesed_no_arg, _button_summary_send.pressed]
		# Don't auto-frame camera when opening properties of existing cortical area
		_preview = host_bm.create_preview(host_preview_position, _vector_dimensions_spin.current_vector, false, cortical_type, existing_area, false)
		_preview.connect_UI_signals(moves, resizes, closes)
		# Ensure main preview is cleared when window closes
		_preview.tree_exiting.connect(func(): _preview = null)
		_host_preview_bm = host_bm
		
		# For isvi segments, initialize previews for other segments only after the main preview exists.
		if _is_isvi_segment:
			# Cleanup any stale previews before recreating
			for preview in _isvi_segment_previews.values():
				if preview != null:
					preview.queue_free()
			_isvi_segment_previews.clear()
			_init_isvi_previews()
	else:
		# If host changed (tab switch), relocate main preview
		if _preview.get_parent() != host_bm._node_3D_root:
			_preview.queue_free()
			# For isvi segments, don't connect move/resize signals - we handle updates manually via _on_isvi_layout_changed
			var moves: Array[Signal] = []
			var resizes: Array[Signal] = []
			if not _is_isvi_segment:
				moves.append(_vector_position.user_updated_vector)
				resizes.append(_vector_dimensions_spin.user_updated_vector)
			# Don't auto-frame camera when reopening properties
			_preview = host_bm.create_preview(host_preview_position, _vector_dimensions_spin.current_vector, false, cortical_type, existing_area, false)
			_preview.connect_UI_signals(moves, resizes, [close_window_requesed_no_arg, _button_summary_send.pressed])
			_preview.tree_exiting.connect(func(): _preview = null)
			_host_preview_bm = host_bm
			
			# If host changed and this is an isvi segment, re-create segment previews in the new host BM.
			if _is_isvi_segment:
				for preview in _isvi_segment_previews.values():
					if preview != null:
						preview.queue_free()
				_isvi_segment_previews.clear()
				_init_isvi_previews()
		else:
			_preview.set_new_position(host_preview_position)
			_preview.set_new_dimensions(_vector_dimensions_spin.current_vector)
	_sync_aux_plate_previews(existing_area, cortical_type)

## A new size shows on the area itself at once. Only the nine areas of segmented vision change together, so they are previewed.
func _on_size_edited() -> void:
	if _is_isvi_segment or _preview != null:
		_setup_bm_prevew()


func _close_previews() -> void:
	if is_instance_valid(_preview):
		_preview.queue_free()
	_clear_aux_previews()
	for preview: Variant in _isvi_segment_previews.values():
		if is_instance_valid(preview):
			preview.queue_free()
	_isvi_segment_previews.clear()


func _clear_aux_previews() -> void:
	for aux in _aux_previews:
		if aux != null:
			aux.queue_free()
	_aux_previews.clear()
	_aux_preview_to_bm.clear()

func _sync_aux_plate_previews(existing_area: AbstractCorticalArea, cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	if existing_area == null or _host_preview_bm == null or BV == null or BV.UI == null:
		_clear_aux_previews()
		return

	var desired_dims: Vector3i = _vector_dimensions_spin.current_vector
	var desired_by_bm: Dictionary = {}
	var visible_bms: Array[UI_BrainMonitor_3DScene] = BV.UI.get_all_visible_brain_monitors()
	for bm in visible_bms:
		if bm == null or bm == _host_preview_bm:
			continue
		var plate_result: Dictionary = _compute_plate_lff_for_bm(bm, existing_area)
		if bool(plate_result.get("found", false)):
			desired_by_bm[bm] = plate_result.get("lff", _vector_position.current_vector)

	# Remove stale aux previews that no longer have a destination BM.
	for tracked_bm in _aux_preview_to_bm.keys():
		if desired_by_bm.has(tracked_bm):
			continue
		var stale_preview: UI_BrainMonitor_InteractivePreview = _aux_preview_to_bm.get(tracked_bm)
		if stale_preview != null:
			stale_preview.queue_free()
		_aux_preview_to_bm.erase(tracked_bm)

	# Create/update previews per destination BM.
	for destination_bm in desired_by_bm.keys():
		var plate_lff: Vector3i = desired_by_bm[destination_bm]
		var aux_preview: UI_BrainMonitor_InteractivePreview = _aux_preview_to_bm.get(destination_bm)
		if aux_preview == null or not is_instance_valid(aux_preview) or aux_preview.get_parent() != destination_bm._node_3D_root:
			if aux_preview != null:
				aux_preview.queue_free()
			aux_preview = destination_bm.create_preview(plate_lff, desired_dims, false, cortical_type, existing_area, false)
			aux_preview.connect_UI_signals([], [], [close_window_requesed_no_arg, _button_summary_send.pressed])
			_aux_preview_to_bm[destination_bm] = aux_preview
		else:
			aux_preview.set_new_position(plate_lff)
			aux_preview.set_new_dimensions(desired_dims)

	# Rebuild list used by cleanup/diagnostic paths.
	_aux_previews.clear()
	for preview in _aux_preview_to_bm.values():
		if preview != null:
			_aux_previews.append(preview)

## Gets the correct preview position - plate location for I/O areas, API coordinates for regular areas
func _get_preview_position_for_cortical_area() -> Vector3i:
	# Only works with single cortical area
	if _cortical_area_refs.size() != 1:
		return _vector_position.current_vector
	
	var cortical_area = _cortical_area_refs[0]

	if BV == null or BV.UI == null or BV.UI.temp_root_bm == null:
		return _vector_position.current_vector
	var plate_result: Dictionary = _compute_plate_lff_for_bm(BV.UI.temp_root_bm, cortical_area)
	if bool(plate_result.get("found", false)):
		return plate_result.get("lff", _vector_position.current_vector)
	return _vector_position.current_vector

## Returns preview position for a specific BM:
## - plate LFF when this area is shown as child-region I/O in that BM
## - otherwise the area's FEAGI LFF coordinates.
func _get_preview_position_for_bm(bm: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> Vector3i:
	if bm == null or area == null:
		return _vector_position.current_vector
	var plate_result: Dictionary = _compute_plate_lff_for_bm(bm, area)
	if bool(plate_result.get("found", false)):
		return plate_result.get("lff", _vector_position.current_vector)
	return _vector_position.current_vector

# Helper: compute plate LFF coords for a given BM and area.
func _compute_plate_lff_for_bm(bm: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> Dictionary:
	if bm == null or area == null:
		return {"found": false, "lff": _vector_position.current_vector}
	var representing_region: BrainRegion = bm.representing_region
	if representing_region == null:
		return {"found": false, "lff": _vector_position.current_vector}
	for child_region in representing_region.contained_regions:
		for partial_mapping in child_region.partial_mappings:
			if partial_mapping.internal_target_cortical_area == area:
				var brain_region_3d = bm._brain_region_visualizations_by_ID.get(child_region.region_ID)
				if brain_region_3d == null:
					for existing_id in bm._brain_region_visualizations_by_ID.keys():
						if str(existing_id) == str(child_region.region_ID):
							brain_region_3d = bm._brain_region_visualizations_by_ID[existing_id]
							break
				if brain_region_3d == null:
					return {"found": false, "lff": _vector_position.current_vector}
				var io_coords = brain_region_3d.generate_io_coordinates_for_brain_region(child_region)
				var search_sets = [io_coords.inputs, io_coords.outputs]
				for set_arr in search_sets:
					for area_data in set_arr:
						if area_data.area_id == area.cortical_ID:
							var dims: Vector3i = _vector_dimensions_spin.current_vector
							var center: Vector3i = Vector3i(area_data.new_coordinates)
							return {
								"found": true,
								"lff": Vector3i(center.x - dims.x / 2, center.y - dims.y / 2, center.z - dims.z / 2)
							}
	return {"found": false, "lff": _vector_position.current_vector}

## Handles dimension changes for I/O area previews - recalculates plate position since dimensions affect positioning
func _update_preview_for_io_area_resize(new_dimensions: Vector3i) -> void:
	if _preview == null:
		return
	
	# Skip for isvi segments - they use manual layout calculation via _on_isvi_layout_changed
	if _is_isvi_segment:
		return
	
	# For I/O areas, when dimensions change, the plate position might change too
	# Recalculate auxiliary plate previews to keep plate-space alignment.
	var existing_area = _cortical_area_refs[0] if _cortical_area_refs.size() == 1 else null
	var host_preview_position: Vector3i = _get_preview_position_for_bm(_host_preview_bm, existing_area)
	_preview.set_new_position(host_preview_position)
	_preview.set_new_dimensions(new_dimensions)
	var cortical_type = _cortical_area_refs[0].cortical_type if _cortical_area_refs.size() > 0 else AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN
	_sync_aux_plate_previews(existing_area, cortical_type)



#endregion


#region Neuron Coding

func _init_neuron_coding() -> void:
	if _section_neuron_coding == null:
		return
	if len(_cortical_area_refs) != 1:
		_section_neuron_coding.visible = false
		return
	_section_neuron_coding.visible = true
	_refresh_from_cache_neuron_coding()
	
	# Connect dropdowns
	if _dropdown_coding_signage != null:
		_dropdown_coding_signage.option_changed.connect(_on_coding_option_changed.unbind(1))
	if _dropdown_coding_behavior != null:
		_dropdown_coding_behavior.option_changed.connect(_on_coding_option_changed.unbind(1))
	if _dropdown_coding_type != null:
		_dropdown_coding_type.option_changed.connect(_on_coding_option_changed.unbind(1))
	
	if _button_coding_send != null:
		_button_coding_send.pressed.connect(_send_update.bind(_button_coding_send))

func _refresh_from_cache_neuron_coding() -> void:
	if len(_cortical_area_refs) != 1:
		return
	var area = _cortical_area_refs[0]
	if area.coding_signage_options.is_empty() or area.coding_behavior_options.is_empty() or area.coding_type_options.is_empty():
		_section_neuron_coding.visible = false
		return
	_section_neuron_coding.visible = true
	
	if _dropdown_coding_signage != null:
		_dropdown_coding_signage.options = area.coding_signage_options
		_dropdown_coding_signage.set_option(StringName(area.coding_signage))
	if _dropdown_coding_behavior != null:
		_dropdown_coding_behavior.options = area.coding_behavior_options
		_dropdown_coding_behavior.set_option(StringName(area.coding_behavior))
	if _dropdown_coding_type != null:
		_dropdown_coding_type.options = area.coding_type_options
		_dropdown_coding_type.set_option(StringName(area.coding_type))

func _on_coding_option_changed(_index: int) -> void:
	if _button_coding_send == null:
		return
	var update_data = _build_neuron_coding_update()
	if update_data.is_empty():
		return
	var area: AbstractCorticalArea = _cortical_area_refs[0]
	if update_data == {"coding_signage": area.coding_signage, "coding_behavior": area.coding_behavior, "coding_type": area.coding_type}:
		return
	await FeagiCore.requests.ensure_agent_capabilities_cached_for_delete_guard([area])
	if _cortical_area_refs != [area]:
		return
	var device: String = FeagiCore.feagi_local_cache.device_that_uses(area.cortical_ID)
	if device != "":
		_ask_before_cutting_off(area, device, update_data)
		return
	_send_coding(update_data)


func _send_coding(update_data: Dictionary) -> void:
	_growing_cortical_update[_button_coding_send.name] = update_data
	_button_coding_send.disabled = false
	_apply_soon(_button_coding_send)


## FEAGI makes the coding part of an area's id. A connected device keeps using the old id, for which FEAGI makes a new area.
func _ask_before_cutting_off(area: AbstractCorticalArea, device: String, update_data: Dictionary) -> void:
	var change := func() -> void:
		if _cortical_area_refs == [area]:
			_send_coding(update_data)
	var question: Control = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup("Change Coding",
		"%s uses %s. With another coding it is cut off from this area and gets a new, unconnected one.\n\nTo keep it working, change the coding in the device's own settings instead." % [device, area.friendly_name], change, "Change Anyway"))
	question.tree_exited.connect(func() -> void:
		if is_instance_valid(self) and is_inside_tree() and not _growing_cortical_update.has(_button_coding_send.name):
			_refresh_from_cache_neuron_coding(), CONNECT_DEFERRED)

func _build_neuron_coding_update() -> Dictionary:
	if len(_cortical_area_refs) != 1:
		return {}
	var area = _cortical_area_refs[0]
	if area.cortical_type not in [
		AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
		AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
	]:
		return {}
	
	if _dropdown_coding_signage == null or _dropdown_coding_behavior == null or _dropdown_coding_type == null:
		return {}
	
	var signage = String(_dropdown_coding_signage.selected_item)
	var behavior = String(_dropdown_coding_behavior.selected_item)
	var coding_type = String(_dropdown_coding_type.selected_item)
	
	return {
		"coding_signage": signage,
		"coding_behavior": behavior,
		"coding_type": coding_type
	}

func _finalize_neuron_coding_update(update_data: Dictionary, area: AbstractCorticalArea) -> Dictionary:
	var signage = update_data.get("coding_signage", "")
	var behavior = update_data.get("coding_behavior", "")
	var coding_type = update_data.get("coding_type", "")
	if signage == "" or behavior == "" or coding_type == "":
		return {}
	var resolver: Object = null
	if ClassDB.class_exists("FeagiDataDeserializer"):
		resolver = ClassDB.instantiate("FeagiDataDeserializer")
	if resolver == null or not resolver.has_method("compute_io_cortical_id"):
		push_error("AdvancedCorticalProperties: FeagiDataDeserializer not available for cortical ID computation")
		return {}
	var result: Dictionary = resolver.call("compute_io_cortical_id", area.cortical_ID, signage, behavior, coding_type)
	if !result.get("success", false):
		push_error("AdvancedCorticalProperties: Failed to compute cortical ID: %s" % result.get("error", "unknown"))
		return {}
	var new_id = result.get("cortical_id", "")
	if new_id == "":
		return {}
	update_data["new_cortical_id"] = new_id
	return update_data

#endregion
#region Summary

@export var _section_summary: VerticalCollapsibleHiding
@export var _line_cortical_name: TextInput
@export var _region_button: Button
@export var _line_cortical_ID: TextInput
@export var _line_unit_code: TextInput
@export var _line_unit_id: IntSpinBox
@export var _line_subunit_id: TextInput
@export var _line_cortical_type: TextInput
@export var _device_count_section: HBoxContainer
@export var _device_count: IntSpinBox
@export var _line_voxel_neuron_density: IntInput
@export var _line_synaptic_attractivity: IntInput
@export var _line_neuron_count: IntInput
@export var _line_incoming_synapse_count: IntInput
@export var _line_outgoing_synapse_count: IntInput
@export var _dropdown_io_preset: OptionButton
@export var _dimensions_label: Label
@export var _vector_dimensions_spin: Vector3iSpinboxField
@export var _vector_dimensions_nonspin: Vector3iField
@export var _vector_position: Vector3iSpinboxField
@export var _vector_visualization_voxel_granularity: Vector3iSpinboxField
@export var _button_summary_send: Button

# IPU/OPU-specific decoded ID fields (created programmatically)
var _ipu_opu_info_container: VBoxContainer = null

func _init_summary() -> void:
	var type: AbstractCorticalArea.CORTICAL_AREA_TYPE =  AbstractCorticalArea.array_oc_cortical_areas_type_identification(_cortical_area_refs)
	if type == AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN:
		_line_cortical_type.text = "Multiple Selected"
	else:
		_line_cortical_type.text = AbstractCorticalArea.cortical_type_to_str(type)
	
	# Create IPU/OPU-specific decoded ID info section (if applicable)
	_init_ipu_opu_decoded_info()
	_init_io_preset_dropdown()
	_connect_io_preset_signals()
	
	# Detect and setup isvi segment management
	_detect_and_setup_isvi_segment()
	var is_all_io = _are_all_io_areas()
	if _line_voxel_neuron_density != null:
		var voxel_row = _line_voxel_neuron_density.get_parent()
		if voxel_row != null:
			voxel_row.visible = not is_all_io
	if not is_all_io:
		_line_voxel_neuron_density.min_value = 1
		_connect_control_to_update_button(_line_voxel_neuron_density, "cortical_neuron_per_vox_count", _button_summary_send)
	_line_Snooze_Period.min_value = 0
	_line_Snooze_Period.max_value = 65535 # FEAGI has 16 bits for it: larger numbers wrap round
	_line_Fire_Threshold.max_value = 255 # FEAGI keeps it in 8 bits: a neuron never gets a higher one
	_line_synaptic_attractivity.min_value = 0 # percent
	_line_synaptic_attractivity.max_value = 100
	_connect_control_to_update_button(_line_synaptic_attractivity, "cortical_synaptic_attractivity", _button_summary_send)
	if _line_neuron_count != null:
		_line_neuron_count.editable = false
	if _line_incoming_synapse_count != null:
		_line_incoming_synapse_count.editable = false
	if _line_outgoing_synapse_count != null:
		_line_outgoing_synapse_count.editable = false
	_apply_min_count_field_width(_line_neuron_count)
	_apply_min_count_field_width(_line_incoming_synapse_count)
	_apply_min_count_field_width(_line_outgoing_synapse_count)
	
	# TODO renable region button, but check to make sure all types can be moved
	
	
	if len(_cortical_area_refs) != 1:
		_line_cortical_name.text = "Multiple Selected"
		_line_cortical_name.editable = false
		var circuit: BrainRegion = _cortical_area_refs[0].current_parent_region
		var in_one: bool = circuit != null and _cortical_area_refs.all(func(area: AbstractCorticalArea) -> bool: return area.current_parent_region == circuit)
		_name_circuit(circuit if in_one else null)
		_line_cortical_ID.text = "Multiple Selected"
		if _line_unit_id != null:
			_line_unit_id.editable = false
			_line_unit_id.set_value_no_signal(0)
		if _line_subunit_id != null:
			_line_subunit_id.text = "Multiple Selected"
		_vector_position.visible = false # each has its own
		_vector_position.get_parent().get_node("Label_Position").visible = false
		if _vector_visualization_voxel_granularity != null:
			_vector_visualization_voxel_granularity.editable = false # TODO show multiple values
		_vector_dimensions_spin.visible = false
		_vector_dimensions_nonspin.visible = true
		_connect_control_to_update_button(_vector_dimensions_nonspin, "cortical_dimensions", _button_summary_send)
		# Note: visualization_voxel_granularity not connected for multi-select (read-only)

		
	else:
		# Single
		_connect_control_to_update_button(_line_cortical_name, "cortical_name", _button_summary_send)
		_connect_control_to_update_button(_vector_position, "coordinates_3d", _button_summary_send)
		if _vector_visualization_voxel_granularity != null:
			_connect_control_to_update_button(_vector_visualization_voxel_granularity, "visualization_voxel_granularity", _button_summary_send)

		# Always drive live 3D preview from details-panel edits in single-select mode.
		_vector_position.user_updated_vector.connect(_setup_bm_prevew.unbind(1))
		_vector_dimensions_spin.user_updated_vector.connect(_on_size_edited.unbind(1))

		# Connect isvi layout handler for real-time updates
		if _is_isvi_segment:
			_connect_isvi_layout_signals()

		if is_all_io and _line_unit_id != null:
			_line_unit_id.editable = true
			_connect_control_to_update_button(_line_unit_id, "unit_id", _button_summary_send)

		if _cortical_area_refs[0].cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]:
			_connect_control_to_update_button(_device_count, "dev_count", _button_summary_send)
			# isvi: one cortical area per segment; per-area voxel size is dimensions_3D, not unit-level per-device dims.
			if _is_isvi_segment:
				_connect_control_to_update_button(_vector_dimensions_spin, "cortical_dimensions", _button_summary_send)
				_dimensions_label.text = "Segment dimensions"
			else:
				_connect_control_to_update_button(_vector_dimensions_spin, "cortical_dimensions_per_device", _button_summary_send)
				_dimensions_label.text = "Dimensions Per Device"
		else:
			_connect_control_to_update_button(_vector_dimensions_spin, "cortical_dimensions", _button_summary_send)
		
	
	_button_summary_send.pressed.connect(_send_update.bind(_button_summary_send))

func _init_ipu_opu_decoded_info() -> void:
	# Only show decoded ID info for single IPU/OPU areas
	if len(_cortical_area_refs) != 1:
		return
	
	var area = _cortical_area_refs[0]
	if area.cortical_type not in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]:
		return
	# No decoded fields are shown in summary (subtype/unit removed)
	return
	
	# Find the parent container to insert our new section (after cortical type row)
	var cortical_type_row = _line_cortical_type.get_parent()
	var parent_container = cortical_type_row.get_parent()
	var insert_index = cortical_type_row.get_index() + 1
	
	# Create container for decoded ID info
	_ipu_opu_info_container = VBoxContainer.new()
	_ipu_opu_info_container.name = "IPU_OPU_Decoded_Info"
	parent_container.add_child(_ipu_opu_info_container)
	parent_container.move_child(_ipu_opu_info_container, insert_index)
	
	# Create label row helper
	var create_label_row = func(label_text: String, right_justify: bool = false) -> Label:
		var hbox = HBoxContainer.new()
		_ipu_opu_info_container.add_child(hbox)
		
		var title = Label.new()
		title.text = label_text
		title.custom_minimum_size.x = 120
		hbox.add_child(title)
		
		var value_label = Label.new()
		value_label.custom_minimum_size.x = 120
		if right_justify:
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hbox.add_child(value_label)
		
		return value_label
	
	# Create all label rows (avoid duplicating coding info shown in Neuron Coding)

## Shows "Robot's own index: N" under the Unit Index row, only when FEAGI assigned this area a
## different unit index than the robot declared.
func _refresh_robot_own_index_line(is_all_io: bool) -> void:
	if _line_unit_id == null or _line_unit_id.get_parent() == null:
		return
	var unit_row: Node = _line_unit_id.get_parent()
	var label: Label = unit_row.get_parent().get_node_or_null("RobotOwnIndex") as Label
	var local_index: int = -1
	if is_all_io and len(_cortical_area_refs) == 1:
		local_index = IOPlatesLib.local_index_for_area(String(_cortical_area_refs[0].cortical_ID))
	if local_index < 0:
		if label != null:
			label.visible = false
		return
	if label == null:
		label = Label.new()
		label.name = "RobotOwnIndex"
		unit_row.get_parent().add_child(label)
		unit_row.get_parent().move_child(label, unit_row.get_index() + 1)
	label.text = IOPlatesLib.local_index_text(local_index)
	label.visible = true


## Of all areas shown.
func _total(count_name: StringName) -> int:
	var total := 0
	for area in _cortical_area_refs:
		total += maxi(int(area.get(count_name)), 0)
	return total


func _refresh_from_cache_summary() -> void:
	if len(_cortical_area_refs) == 1:
		_detect_and_setup_isvi_segment()
	var is_all_io = _are_all_io_areas()
	if _line_voxel_neuron_density != null:
		var voxel_row = _line_voxel_neuron_density.get_parent()
		if voxel_row != null:
			voxel_row.visible = not is_all_io
	if not is_all_io:
		_update_control_with_value_from_areas(_line_voxel_neuron_density, "", "cortical_neuron_per_vox_count")
	_update_control_with_value_from_areas(_line_synaptic_attractivity, "", "cortical_synaptic_attractivity")
	# Reset any prior memory-specific suffix before writing the baseline total from cache.
	if _line_neuron_count != null:
		_line_neuron_count.suffix = ""
		_line_neuron_count.tooltip_text = ""
	if _line_neuron_count != null and not _cortical_area_refs.is_empty():
		_apply_neuron_count_display(_neurons_in_all())
	_set_control_to_value(_line_incoming_synapse_count, _total("incoming_synapse_count"))
	_set_control_to_value(_line_outgoing_synapse_count, _total("outgoing_synapse_count"))
	if _line_unit_id != null:
		var unit_row = _line_unit_id.get_parent()
		if unit_row != null:
			unit_row.visible = is_all_io
	if _line_subunit_id != null:
		var subunit_row = _line_subunit_id.get_parent()
		if subunit_row != null:
			subunit_row.visible = is_all_io
	_refresh_robot_own_index_line(is_all_io)
	
	# Debug: Check cortical_subtype value after refresh
	if len(_cortical_area_refs) == 1:
		var area = _cortical_area_refs[0]
	
	# Update IPU/OPU decoded ID info if applicable
	_refresh_ipu_opu_decoded_info()
	_refresh_io_preset()
	
	if len(_cortical_area_refs) != 1:
		_line_cortical_name.text = "Multiple Selected"
		_update_control_with_value_from_areas(_vector_dimensions_nonspin, "", "dimensions_3D")
		_update_control_with_value_from_areas(_vector_visualization_voxel_granularity, "", "visualization_voxel_granularity")
		if _line_unit_code != null:
			_line_unit_code.text = "Multiple Selected"
		if is_all_io and _line_unit_id != null:
			_line_unit_id.set_value_no_signal(0)
		if is_all_io and _line_subunit_id != null:
			_line_subunit_id.text = "Multiple Selected"
		#TODO connect size vector
	else:
		# single
		_line_cortical_name.set_value_from_text(_cortical_area_refs[0].friendly_name)
		_name_circuit(_cortical_area_refs[0].current_parent_region)
		_line_cortical_ID.text = _cortical_area_refs[0].cortical_ID
		if _line_unit_code != null:
			if is_all_io:
				_line_unit_code.text = _cortical_area_refs[0].cortical_subtype
			else:
				_line_unit_code.text = "-"
		if _line_unit_id != null:
			if is_all_io:
				_line_unit_id.set_value_no_signal(_cortical_area_refs[0].unit_id)
		if _line_subunit_id != null:
			if is_all_io:
				_line_subunit_id.text = str(_cortical_area_refs[0].subunit_id)
		_vector_position.current_vector = _cortical_area_refs[0].coordinates_3D
		_vector_dimensions_spin.current_vector = _cortical_area_refs[0].dimensions_3D
		# Set visualization_voxel_granularity directly like position and dimensions
		if _vector_visualization_voxel_granularity != null:
			var granularity_value = _cortical_area_refs[0].visualization_voxel_granularity
			print("🔵 UI: Setting visualization_voxel_granularity in UI to: %s (from cache)" % granularity_value)
			_vector_visualization_voxel_granularity.current_vector = granularity_value
		if is_all_io:
			_device_count_section.visible = true
			_update_control_with_value_from_areas(_device_count, "", "device_count")
			if _is_isvi_segment:
				_update_control_with_value_from_areas(_vector_dimensions_spin, "", "dimensions_3D")
				if _dimensions_label != null:
					_dimensions_label.text = "Segment dimensions"
			else:
				_update_control_with_value_from_areas(_vector_dimensions_spin, "", "cortical_dimensions_per_device")
				if _dimensions_label != null:
					_dimensions_label.text = "Dimensions Per Device"
		else:
			_update_control_with_value_from_areas(_vector_dimensions_spin, "", "dimensions_3D")
		# NOTE: 3D preview is intentionally NOT created on window open.
		# It will appear when the user starts editing position/dimensions.
	_refresh_memory_neuron_count_breakdown_if_needed()

## Reload the ST/LT readout when this window is showing one of the reset areas.
func reload_memory_neuron_counts_if_showing(area_ids: Array[StringName]) -> void:
	if len(_cortical_area_refs) != 1:
		return
	var area: AbstractCorticalArea = _cortical_area_refs[0]
	if area == null or area.cortical_ID not in area_ids:
		return
	_refresh_memory_neuron_count_breakdown_if_needed()


func _refresh_memory_neuron_count_breakdown_if_needed() -> void:
	if _line_neuron_count == null:
		return
	if len(_cortical_area_refs) != 1:
		return
	var area: AbstractCorticalArea = _cortical_area_refs[0]
	if area == null:
		return
	if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return
	if FeagiCore == null or FeagiCore.requests == null or not FeagiCore.can_interact_with_feagi():
		return
	_memory_count_fetch_generation += 1
	var generation: int = _memory_count_fetch_generation
	await _refresh_memory_neuron_count_breakdown_async(area.cortical_ID, generation)

func _refresh_memory_neuron_count_breakdown_async(cortical_id: StringName, generation: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.get_memory_cortical_area(str(cortical_id), 0, 1)
	if generation != _memory_count_fetch_generation:
		return
	if len(_cortical_area_refs) != 1 or _line_neuron_count == null:
		return
	var area: AbstractCorticalArea = _cortical_area_refs[0]
	if area == null or area.cortical_ID != cortical_id:
		return
	if not out.success:
		return
	var d: Dictionary = out.decode_response_as_dict()
	var short_term_count: int = int(d.get("short_term_neuron_count", 0))
	var long_term_count: int = int(d.get("long_term_neuron_count", 0))
	# Do not use cached reported_neuron_count here; it can stay 0 after runtime
	# memory-neuron creation. Active total is always ST + LT.
	_apply_neuron_count_display(short_term_count + long_term_count, short_term_count, long_term_count)

func _apply_min_count_field_width(field: Control) -> void:
	if field == null:
		return
	field.custom_minimum_size.x = maxf(field.custom_minimum_size.x, MIN_COUNT_FIELD_WIDTH_PX)


## Grow the neuron-count field so memory readouts such as "1.5K (ST: 1K | LT: 500)" stay visible.
func _sync_neuron_count_field_width(displayed_text: String) -> void:
	if _line_neuron_count == null:
		return
	var text_width: float = 0.0
	var style_padding: float = 0.0
	if _line_neuron_count.is_inside_tree():
		var font: Font = _line_neuron_count.get_theme_font(&"font")
		if font != null:
			var font_size: int = _line_neuron_count.get_theme_font_size(&"font_size")
			text_width = font.get_string_size(displayed_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if _line_neuron_count.has_theme_stylebox(&"read_only"):
			var style: StyleBox = _line_neuron_count.get_theme_stylebox(&"read_only")
			style_padding = style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT)
	_line_neuron_count.custom_minimum_size.x = CountFieldLayout.count_field_width_px(
		text_width,
		style_padding,
		CountFieldLayout.floor_width_for_display(displayed_text),
	)

func _apply_neuron_count_display(total_count: int, short_term_count: Variant = null, long_term_count: Variant = null) -> void:
	if _line_neuron_count == null:
		return
	var compact_total: String = _format_compact_count(total_count)
	var suffix_text: String = ""
	if short_term_count != null and long_term_count != null:
		var st: int = int(short_term_count)
		var lt: int = int(long_term_count)
		suffix_text = " (ST: %s | LT: %s)" % [_format_compact_count(st), _format_compact_count(lt)]
		_line_neuron_count.tooltip_text = "Total neurons: %s\nShort-term neurons: %s\nLong-term neurons: %s" % [
			_format_int_with_commas(total_count),
			_format_int_with_commas(st),
			_format_int_with_commas(lt),
		]
	else:
		_line_neuron_count.tooltip_text = "Total neurons: %s" % _format_int_with_commas(total_count)
	_line_neuron_count.suffix = suffix_text
	# Keep current_int numeric for callers, while rendering compact text for display.
	_line_neuron_count.previous_text = str(total_count)
	var displayed_text: String = compact_total + suffix_text
	_line_neuron_count.text = displayed_text
	_sync_neuron_count_field_width(displayed_text)

func _format_compact_count(value: int) -> String:
	var abs_value: int = absi(value)
	if abs_value >= 1000000000:
		return _compact_with_unit(value, 1000000000.0, "B")
	if abs_value >= 1000000:
		return _compact_with_unit(value, 1000000.0, "M")
	if abs_value >= 1000:
		return _compact_with_unit(value, 1000.0, "K")
	return str(value)

func _compact_with_unit(value: int, divisor: float, unit: String) -> String:
	var scaled: float = float(value) / divisor
	var rounded_1: float = roundf(scaled * 10.0) / 10.0
	var rounded_0: int = int(roundf(rounded_1))
	if is_equal_approx(rounded_1, float(rounded_0)):
		return str(rounded_0) + unit
	return str(rounded_1) + unit

func _format_int_with_commas(value: int) -> String:
	var negative: bool = value < 0
	var s: String = str(absi(value))
	var parts: Array[String] = []
	while s.length() > 3:
		parts.push_front(s.substr(s.length() - 3, 3))
		s = s.substr(0, s.length() - 3)
	parts.push_front(s)
	var joined: String = ",".join(parts)
	return "-" + joined if negative else joined


func _init_io_preset_dropdown() -> void:
	if _dropdown_io_preset == null:
		print("IO PRESET DEBUG: dropdown node missing in init")
		return
	_reset_io_preset_items()
	# Force a valid selection so the dropdown renders text; enabled state comes from _refresh_io_preset.
	_select_io_preset(IO_PRESET_INTERCONNECT)


func _connect_io_preset_signals() -> void:
	if _dropdown_io_preset == null:
		return
	if _dropdown_io_preset is DropDown:
		var dd: DropDown = _dropdown_io_preset
		if not dd.option_changed.is_connected(_on_io_preset_option_changed):
			dd.option_changed.connect(_on_io_preset_option_changed)
	else:
		if not _dropdown_io_preset.item_selected.is_connected(_on_io_preset_item_selected_index):
			_dropdown_io_preset.item_selected.connect(_on_io_preset_item_selected_index)


func _on_io_preset_item_selected_index(index: int) -> void:
	if _io_preset_refresh_silent:
		return
	if index < 0:
		return
	_on_io_preset_user_picked(StringName(_dropdown_io_preset.get_item_text(index)))


func _on_io_preset_option_changed(_index: int, option: StringName) -> void:
	if _io_preset_refresh_silent:
		return
	_on_io_preset_user_picked(option)


## Stage an IO preset edit on the Summary Apply button. The role is sent with Apply Update.
func _on_io_preset_user_picked(option: StringName) -> void:
	if len(_cortical_area_refs) != 1:
		return
	var preset_data: Dictionary = _derive_io_preset_for_area(_cortical_area_refs[0])
	var locked: bool = bool(preset_data.get("locked", true))
	var current_preset: StringName = preset_data.get("preset", IO_PRESET_INTERCONNECT)
	if io_preset_pick_dirties_apply(current_preset, option, locked):
		_pending_io_preset = option
	else:
		_pending_io_preset = &""
	_refresh_summary_apply_enabled_state()
	if _pending_io_preset != &"":
		_apply_soon(_button_summary_send)


## True when a user IO preset pick should turn on Summary Apply Update.
static func io_preset_pick_dirties_apply(current_preset: StringName, picked_preset: StringName, locked: bool) -> bool:
	if locked:
		return false
	if picked_preset == &"" or picked_preset == IO_PRESET_MULTI:
		return false
	return picked_preset != current_preset


## Set Apply enabled and force a theme redraw. A single disabled assignment during an
## OptionButton popup close can leave the button painted with the disabled style.
static func set_apply_button_enabled(button: Button, enabled: bool) -> void:
	if button == null:
		return
	var want_disabled := not enabled
	button.disabled = not want_disabled
	button.disabled = want_disabled
	button.queue_redraw()


func _summary_section_has_pending_payload() -> bool:
	if _button_summary_send == null:
		return false
	if not _growing_cortical_update.has(_button_summary_send.name):
		return false
	var payload: Variant = _growing_cortical_update[_button_summary_send.name]
	return payload is Dictionary and not (payload as Dictionary).is_empty()


## Match Summary Apply's enabled look to staged IO preset and other summary edits.
func _refresh_summary_apply_enabled_state() -> void:
	if _button_summary_send == null:
		return
	var enabled := _pending_io_preset != &"" or _summary_section_has_pending_payload()
	if _is_isvi_segment and _isvi_would_overflow:
		enabled = false
	_summary_apply_visual_generation += 1
	var generation := _summary_apply_visual_generation
	set_apply_button_enabled(_button_summary_send, enabled)
	if enabled:
		call_deferred("_repaint_summary_apply_button", generation)


## Second paint after the IO preset popup closes, so Apply leaves the disabled style.
func _repaint_summary_apply_button(generation: int) -> void:
	if generation != _summary_apply_visual_generation:
		return
	if _button_summary_send == null or not is_instance_valid(_button_summary_send):
		return
	if _button_summary_send.disabled:
		return
	set_apply_button_enabled(_button_summary_send, true)


## Send the staged IO preset. Returns false when FEAGI rejects the role change.
func _commit_pending_io_preset() -> bool:
	var option: StringName = _pending_io_preset
	if option == &"":
		return true
	if len(_cortical_area_refs) != 1:
		return false
	if _cortical_area_refs[0].current_parent_region == null:
		return false
	_pending_io_preset = &""
	_summary_apply_visual_generation += 1
	if _button_summary_send != null:
		_button_summary_send.disabled = true
	return await _apply_io_preset_to_feagi(option)


func _apply_io_preset_to_feagi(option: StringName) -> bool:
	if not FeagiCore or not FeagiCore.requests:
		return false
	var area: AbstractCorticalArea = _cortical_area_refs[0]
	var parent: BrainRegion = area.current_parent_region
	if parent == null:
		return false
	var result: FeagiRequestOutput = await FeagiCore.requests.update_region_designated_io(parent, area.cortical_ID, option)
	if result.has_errored:
		var err_text := "IO preset update failed."
		var d: Dictionary = result.decode_response_as_dict()
		if d.has("message"):
			err_text = str(d["message"])
		elif result.response_code == 409:
			err_text = "Conflict with current connectivity or designation (HTTP 409)."
		BV.NOTIF.add_notification(err_text, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		_io_preset_refresh_silent = true
		_refresh_io_preset()
		_io_preset_refresh_silent = false
		return false
	BV.NOTIF.add_notification("IO preset updated.", NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
	_io_preset_refresh_silent = true
	_refresh_io_preset()
	_io_preset_refresh_silent = false
	return true


func _reset_io_preset_items() -> void:
	if _dropdown_io_preset == null:
		return
	var preset_items: Array[StringName] = [
		IO_PRESET_INPUT,
		IO_PRESET_OUTPUT,
		IO_PRESET_INTERCONNECT,
		IO_PRESET_BOTH,
	]
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset
		dropdown.options = preset_items
	else:
		_dropdown_io_preset.clear()
		for preset in preset_items:
			_dropdown_io_preset.add_item(preset)
	for i in range(_dropdown_io_preset.item_count):
		_dropdown_io_preset.set_item_disabled(i, false)
		_dropdown_io_preset.set_item_tooltip(i, String(IO_PRESET_TOOLTIPS.get(_dropdown_io_preset.get_item_text(i), "")))


func _select_io_preset(label: StringName) -> void:
	if _dropdown_io_preset == null:
		return
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset
		var index = dropdown.options.find(label)
		if index == -1:
			dropdown.options = [label]
			index = 0
		dropdown.select(index)
		dropdown.text = String(dropdown.get_item_text(index))
		return
	for i in range(_dropdown_io_preset.item_count):
		if _dropdown_io_preset.get_item_text(i) == label:
			_dropdown_io_preset.select(i)
			_dropdown_io_preset.text = String(label)
			return


func _refresh_io_preset() -> void:
	if _dropdown_io_preset == null:
		print("IO PRESET DEBUG: dropdown node missing on refresh")
		return
	if len(_cortical_area_refs) != 1:
		if _dropdown_io_preset is DropDown:
			var dropdown: DropDown = _dropdown_io_preset
			dropdown.options = [IO_PRESET_MULTI]
			dropdown.set_item_disabled(0, true)
			dropdown.select(0)
			dropdown.text = String(dropdown.get_item_text(0))
		else:
			_dropdown_io_preset.clear()
			_dropdown_io_preset.add_item(IO_PRESET_MULTI)
			_dropdown_io_preset.set_item_disabled(0, true)
			_dropdown_io_preset.select(0)
			_dropdown_io_preset.text = String(IO_PRESET_MULTI)
		_dropdown_io_preset.disabled = true
		print("IO PRESET DEBUG: multi-select items=%d selected=%d text='%s'" % [
			_dropdown_io_preset.item_count,
			_dropdown_io_preset.selected,
			_dropdown_io_preset.text
		])
		return

	_reset_io_preset_items()
	var area = _cortical_area_refs[0]
	var preset_data = _derive_io_preset_for_area(area)
	_select_io_preset(preset_data["preset"])
	_dropdown_io_preset.disabled = preset_data["locked"]
	if _dropdown_io_preset is DropDown:
		var dropdown: DropDown = _dropdown_io_preset
		print("IO PRESET DEBUG: items=%d selected=%d text='%s' options=%s" % [
			dropdown.item_count,
			dropdown.selected,
			dropdown.text,
			str(dropdown.options)
		])
	else:
		print("IO PRESET DEBUG: items=%d selected=%d text='%s'" % [
			_dropdown_io_preset.item_count,
			_dropdown_io_preset.selected,
			_dropdown_io_preset.text
		])


func _cortical_id_in_named_list(cortical_id: StringName, ids: Array[StringName]) -> bool:
	for x in ids:
		if x == cortical_id:
			return true
	return false


func _derive_io_preset_for_area(area: AbstractCorticalArea) -> Dictionary:
	var result := {
		"preset": IO_PRESET_INTERCONNECT,
		"locked": true,
	}

	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
		result["preset"] = IO_PRESET_INPUT
		return result
	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		result["preset"] = IO_PRESET_OUTPUT
		return result

	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE:
		var core_preset = _core_preset_from_id(area.cortical_ID)
		if core_preset != "":
			result["preset"] = core_preset
		return result

	var parent_region: BrainRegion = area.current_parent_region
	if parent_region == null:
		return result

	var cid: StringName = area.cortical_ID
	var d_in: bool = _cortical_id_in_named_list(cid, parent_region.designated_inputs)
	var d_out: bool = _cortical_id_in_named_list(cid, parent_region.designated_outputs)
	var o_in: bool = _is_region_input_area(parent_region, area)
	var o_out: bool = _is_region_output_area(parent_region, area)

	if (d_in or o_in) and (d_out or o_out):
		result["preset"] = IO_PRESET_BOTH
	elif d_in or o_in:
		result["preset"] = IO_PRESET_INPUT
	elif d_out or o_out:
		result["preset"] = IO_PRESET_OUTPUT
	else:
		result["preset"] = IO_PRESET_INTERCONNECT

	result["locked"] = false
	return result


func _core_preset_from_id(cortical_id: StringName) -> StringName:
	var core_name := AbstractCorticalArea.get_special_core_area_name(cortical_id)
	if core_name == "power":
		return IO_PRESET_INPUT
	if core_name == "death" or core_name == "fatigue" or core_name == "pain" or core_name == "pleasure" or core_name == "fear" or core_name == "hope":
		return IO_PRESET_OUTPUT
	return ""


func _is_region_input_area(region: BrainRegion, area: AbstractCorticalArea) -> bool:
	for link in region.input_open_chain_links:
		if link.destination == area and area in region.contained_cortical_areas:
			return true
	for mapping in region.partial_mappings:
		if mapping.is_region_input and mapping.internal_target_cortical_area == area:
			return true
	return false


func _is_region_output_area(region: BrainRegion, area: AbstractCorticalArea) -> bool:
	for link in region.output_open_chain_links:
		if link.source == area and area in region.contained_cortical_areas:
			return true
	for mapping in region.partial_mappings:
		if not mapping.is_region_input and mapping.internal_target_cortical_area == area:
			return true
	return false
			

func _user_press_edit_region() -> void:
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_single_brain_region_selection(FeagiCore.feagi_local_cache.brain_regions.get_root_region(), _cortical_area_refs[0].current_parent_region)
	var window: WindowSelectGenomeObject = BV.WM.spawn_select_genome_object(config)
	window.final_selection.connect(_user_edit_region)

func _user_edit_region(selected_objects: Array[GenomeObject]) -> void:
	if selected_objects.is_empty() or selected_objects[0] == _cortical_area_refs[0].current_parent_region:
		return
	_region_button.text = (selected_objects[0] as BrainRegion).shown_name if selected_objects[0] is BrainRegion else selected_objects[0].friendly_name
	_add_to_dict_to_send(selected_objects[0].genome_ID, _button_summary_send, "parent_region_id")

func _refresh_ipu_opu_decoded_info() -> void:
	# Only update if we have the UI elements and a single area
	if _ipu_opu_info_container == null or len(_cortical_area_refs) != 1:
		return
	
	# No decoded fields are shown in summary (subtype/unit removed)
	_ipu_opu_info_container.visible = false


func _enable_3D_preview(): #NOTE only currently works with single
		var move_signals: Array[Signal] = [_vector_position.user_updated_vector]
		var resize_signals: Array[Signal] = [_vector_dimensions_spin.user_updated_vector,  _vector_dimensions_nonspin.user_updated_vector]
		var preview_close_signals: Array[Signal] = [_button_summary_send.pressed, tree_exiting]
		# Use the brain monitor that is currently visualizing this cortical area (important for tabs!)
		var existing_area = _cortical_area_refs[0] if _cortical_area_refs.size() == 1 else null
		var active_bm = BV.UI.get_brain_monitor_for_cortical_area(existing_area)
		if active_bm == null:
			push_error("AdvancedCorticalProperties: No brain monitor available for 3D preview!")
			return
		var cortical_type = _cortical_area_refs[0].cortical_type if _cortical_area_refs.size() > 0 else AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN
		# Don't auto-frame camera when opening multi-select cortical properties
		var preview: UI_BrainMonitor_InteractivePreview = active_bm.create_preview(_vector_position.current_vector, _vector_dimensions_nonspin.current_vector, false, cortical_type, existing_area, false)
		preview.connect_UI_signals(move_signals, resize_signals, preview_close_signals)
		

#endregion

#region firing parameters

@export var _section_firing_parameters: VerticalCollapsibleHiding
## Whole rows hidden for memory-only selection (dense LIF parameters N/A for associative memory neurons).
@export var _firing_row_mp_accumulation: Control
@export var _firing_row_leak_constant: Control
@export var _firing_row_leak_variability: Control
@export var _firing_threshold_increment_label: Control
@export var _line_Fire_Threshold: FloatInput
@export var _line_Threshold_Limit: FloatInput
@export var _line_neuron_excitability: IntInput
@export var _line_Degeneracy_Constant: FloatInput
@export var _line_Refactory_Period: IntInput
@export var _line_Leak_Constant: FloatInput
@export var _line_Leak_Variability: FloatInput
@export var _line_Consecutive_Fire_Count: IntInput
@export var _line_Snooze_Period: IntInput
@export var _line_Threshold_Inc: Vector3fField
@export var _button_MP_Accumulation: ToggleButton
@export var _button_firing_send: Button

@export var _section_neuron_coding: VerticalCollapsibleHiding
@export var _dropdown_coding_signage: DropDown
@export var _dropdown_coding_behavior: DropDown
@export var _dropdown_coding_type: DropDown
@export var _button_coding_send: Button


func _init_firing_parameters() -> void:
	_connect_control_to_update_button(_button_MP_Accumulation, "neuron_mp_charge_accumulation", _button_firing_send)
	_connect_control_to_update_button(_line_Fire_Threshold, "neuron_fire_threshold", _button_firing_send)
	_connect_control_to_update_button(_line_Threshold_Limit, "neuron_firing_threshold_limit", _button_firing_send)
	_connect_control_to_update_button(_line_neuron_excitability, "neuron_excitability", _button_firing_send)
	_connect_control_to_update_button(_line_Refactory_Period, "neuron_refractory_period", _button_firing_send)
	_connect_control_to_update_button(_line_Leak_Constant, "neuron_leak_coefficient", _button_firing_send)
	_connect_control_to_update_button(_line_Leak_Variability, "neuron_leak_variability", _button_firing_send)
	_connect_control_to_update_button(_line_Consecutive_Fire_Count, "neuron_consecutive_fire_count", _button_firing_send)
	_connect_control_to_update_button(_line_Snooze_Period, "neuron_snooze_period", _button_firing_send)
	_connect_control_to_update_button(_line_Threshold_Inc, "neuron_fire_threshold_increment", _button_firing_send)
	_connect_control_to_update_button(_line_Degeneracy_Constant, "neuron_degeneracy_coefficient", _button_firing_send)
	
	_button_firing_send.pressed.connect(_send_update.bind(_button_firing_send))
	_apply_memory_firing_parameter_rows_visibility()

func _refresh_from_cache_firing_parameters() -> void:
	_update_control_with_value_from_areas(_button_MP_Accumulation, "neuron_firing_parameters", "neuron_mp_charge_accumulation")
	_update_control_with_value_from_areas(_line_Fire_Threshold, "neuron_firing_parameters", "neuron_fire_threshold")
	_update_control_with_value_from_areas(_line_Threshold_Limit, "neuron_firing_parameters", "neuron_firing_threshold_limit")
	_update_control_with_value_from_areas(_line_neuron_excitability, "neuron_firing_parameters", "neuron_excitability")
	_update_control_with_value_from_areas(_line_Refactory_Period, "neuron_firing_parameters", "neuron_refractory_period")
	_update_control_with_value_from_areas(_line_Leak_Constant, "neuron_firing_parameters", "neuron_leak_coefficient")
	_update_control_with_value_from_areas(_line_Leak_Variability, "neuron_firing_parameters", "neuron_leak_variability")
	_update_control_with_value_from_areas(_line_Consecutive_Fire_Count, "neuron_firing_parameters", "neuron_consecutive_fire_count")
	_update_control_with_value_from_areas(_line_Snooze_Period, "neuron_firing_parameters", "neuron_snooze_period")
	_update_control_with_value_from_areas(_line_Threshold_Inc, "neuron_firing_parameters", "neuron_fire_threshold_increment")
	_update_control_with_value_from_areas(_line_Degeneracy_Constant, "post_synaptic_potential_paramamters", "neuron_degeneracy_coefficient")
	_apply_memory_firing_parameter_rows_visibility()

#endregion


#region Memory
@export var _section_memory: VerticalCollapsibleHiding
@export var _line_initial_neuron_lifespan: IntInput
@export var _line_lifespan_growth_rate: IntInput
@export var _line_longterm_memory_threshold: IntInput
@export var _line_temporal_depth: IntInput
@export var _dropdown_mp_encoding: DropDown
@export var _row_mp_delta_quantization: Control
@export var _line_mp_delta_quantization: FloatInput
@export var _row_mp_ratio_quantization: Control
@export var _line_mp_ratio_quantization: FloatInput
@export var _line_memory_neuron_cap: IntInput
@export var _dropdown_ltm_eviction: DropDown
@export var _button_memory_send: Button

func _init_memory() -> void:
	_connect_control_to_update_button(_line_initial_neuron_lifespan, "neuron_init_lifespan", _button_memory_send)
	_connect_control_to_update_button(_line_lifespan_growth_rate, "neuron_lifespan_growth_rate", _button_memory_send)
	_connect_control_to_update_button(_line_longterm_memory_threshold, "neuron_longterm_mem_threshold", _button_memory_send)
	_connect_control_to_update_button(_line_temporal_depth, "temporal_depth", _button_memory_send)
	_connect_control_to_update_button(_line_mp_delta_quantization, "mp_delta_quantization", _button_memory_send)
	_connect_control_to_update_button(_line_mp_ratio_quantization, "mp_ratio_quantization", _button_memory_send)
	if _dropdown_mp_encoding != null:
		_dropdown_mp_encoding.options = CorticalPropertyMemoryParameters.MP_ENCODING_OPTIONS
		_dropdown_mp_encoding.option_changed.connect(_on_mp_encoding_changed)
	_connect_control_to_update_button(_line_memory_neuron_cap, "memory_neuron_cap", _button_memory_send)
	if _dropdown_ltm_eviction != null:
		_dropdown_ltm_eviction.options = CorticalPropertyMemoryParameters.LTM_EVICTION_LABEL_OPTIONS
		_dropdown_ltm_eviction.option_changed.connect(_on_ltm_eviction_changed)
	
	_button_memory_send.pressed.connect(_send_update.bind(_button_memory_send))
	_init_learning_row()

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
	if _learning_check != null or _line_neuron_count == null:
		return
	var neuron_row: Node = _line_neuron_count.get_parent()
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
	value_column.custom_minimum_size = Vector2(maxf(_line_neuron_count.custom_minimum_size.x, MIN_COUNT_FIELD_WIDTH_PX), 0)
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
		await FeagiCore.requests.refresh_learning_frozen() # refresh on window open

## Learning shows ON only when none of the selected memory areas is frozen.
func _sync_learning_check() -> void:
	if _learning_check == null or not is_instance_valid(_learning_check):
		return
	var learning_on: bool = true
	for area in _cortical_area_refs:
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
	for area in _cortical_area_refs:
		var out: FeagiRequestOutput = await FeagiCore.requests.set_memory_area_learning_frozen(area, not learning_on)
		if out == null or not out.success:
			all_ok = false
			break
	_learning_request_in_flight = false
	if not all_ok:
		BV.NOTIF.add_notification("Could not change learning for this memory area. Try again.")
		await FeagiCore.requests.refresh_learning_frozen() # re-read the real state; the toggle reverts to it
	elif not learning_on:
		BV.NOTIF.add_notification("Learning is off until this project is loaded again. The setting is not saved with the project.")
	_sync_learning_check()

## One dropdown drives two mutually exclusive FEAGI keys; both are always sent together.
func _on_mp_encoding_changed(_index: int, encoding: StringName) -> void:
	var keys: Dictionary = CorticalPropertyMemoryParameters.mp_encoding_to_keys(encoding)
	for key in keys:
		_add_to_dict_to_send(keys[key], _button_memory_send, StringName(key))
	_apply_mp_quantization_rows_visibility(encoding)

## Dropdown shows LRU / None; FEAGI key `ltm_eviction` takes "lru" / "none".
func _on_ltm_eviction_changed(_index: int, label: StringName) -> void:
	var key: StringName = CorticalPropertyMemoryParameters.ltm_eviction_key_from_label(label)
	_add_to_dict_to_send(String(key), _button_memory_send, &"ltm_eviction")

## Show only the quantization that applies to the selected encoding.
func _apply_mp_quantization_rows_visibility(encoding: StringName) -> void:
	if _row_mp_delta_quantization != null:
		_row_mp_delta_quantization.visible = encoding == CorticalPropertyMemoryParameters.MP_ENCODING_DIFFERENTIAL
	if _row_mp_ratio_quantization != null:
		_row_mp_ratio_quantization.visible = encoding == CorticalPropertyMemoryParameters.MP_ENCODING_RATIO

func _refresh_from_cache_memory() -> void:
	_update_control_with_value_from_areas(_line_initial_neuron_lifespan, "memory_parameters", "initial_neuron_lifespan")
	_update_control_with_value_from_areas(_line_lifespan_growth_rate, "memory_parameters", "lifespan_growth_rate")
	_update_control_with_value_from_areas(_line_longterm_memory_threshold, "memory_parameters", "longterm_memory_threshold")
	_update_control_with_value_from_areas(_line_temporal_depth, "memory_parameters", "temporal_depth")
	_update_control_with_value_from_areas(_dropdown_mp_encoding, "memory_parameters", "mp_encoding")
	_update_control_with_value_from_areas(_line_mp_delta_quantization, "memory_parameters", "mp_delta_quantization")
	_update_control_with_value_from_areas(_line_mp_ratio_quantization, "memory_parameters", "mp_ratio_quantization")
	_update_control_with_value_from_areas(_line_memory_neuron_cap, "memory_parameters", "memory_neuron_cap")
	_update_control_with_value_from_areas(_dropdown_ltm_eviction, "memory_parameters", "ltm_eviction_label")
	if _dropdown_mp_encoding != null and _dropdown_mp_encoding.selected >= 0:
		_apply_mp_quantization_rows_visibility(_dropdown_mp_encoding.selected_item)

#endregion


#region PSP
@export var _section_post_synaptic_potential_parameters: VerticalCollapsibleHiding
@export var _line_Post_Synaptic_Potential: FloatInput
@export var _line_PSP_Max: FloatInput
@export var _button_PSP_Uniformity: ToggleButton
@export var _button_MP_Driven_PSP: ToggleButton
@export var _button_pspp_send: Button

## Genome PSP while the line shows "—" under MP-driven PSP (runtime uses source membrane potential).
var _psp_backup_float: float = 0.0
const _PSP_LINE_PLACEHOLDER_MP_DRIVEN: String = "—"
const _PSP_TOOLTIP_BASE: String = "The amount of membrane potential increase each neuron can have on downstream neurons."
const _PSP_TOOLTIP_MP_DRIVEN: String = "MP-driven PSP uses membrane potential, not this constant. Disabled while on."

func _init_psp() -> void:
	_connect_control_to_update_button(_line_Post_Synaptic_Potential, "neuron_post_synaptic_potential", _button_pspp_send)
	_connect_control_to_update_button(_line_PSP_Max, "neuron_post_synaptic_potential_max", _button_pspp_send)
	_connect_control_to_update_button(_button_PSP_Uniformity, "neuron_psp_uniform_distribution", _button_pspp_send)
	_connect_control_to_update_button(_button_MP_Driven_PSP, "neuron_mp_driven_psp", _button_pspp_send)

	_button_pspp_send.pressed.connect(_send_update.bind(_button_pspp_send))
	if _button_MP_Driven_PSP != null:
		_button_MP_Driven_PSP.toggled.connect(_on_mp_driven_psp_toggled)

func _refresh_from_cache_psp() -> void:
	_update_control_with_value_from_areas(_line_Post_Synaptic_Potential, "post_synaptic_potential_paramamters", "neuron_post_synaptic_potential")
	_update_control_with_value_from_areas(_line_PSP_Max, "post_synaptic_potential_paramamters", "neuron_post_synaptic_potential_max")
	_update_control_with_value_from_areas(_button_PSP_Uniformity, "post_synaptic_potential_paramamters", "neuron_psp_uniform_distribution")
	_update_control_with_value_from_areas(_button_MP_Driven_PSP, "post_synaptic_potential_paramamters", "neuron_mp_driven_psp")
	_capture_psp_numeric_backup_from_loaded_line()
	_apply_post_synaptic_line_for_mp_driven_state()
	_line_Post_Synaptic_Potential.editable = !_button_MP_Driven_PSP.button_pressed


## Genome PSP for restoring the line when MP-driven PSP is off (first selected area when values differ).
func _capture_psp_numeric_backup_from_loaded_line() -> void:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	var v: Variant = _cortical_area_refs[0].return_property_by_name_and_section(
		"post_synaptic_potential_paramamters", "neuron_post_synaptic_potential"
	)
	_psp_backup_float = float(v)


## Keeps PSP row tooltips in sync with MP-driven mode (field, label, and row container).
func _sync_psp_post_synaptic_tooltip(mp_driven: bool) -> void:
	if _line_Post_Synaptic_Potential == null:
		return
	var text: String = _PSP_TOOLTIP_MP_DRIVEN if mp_driven else _PSP_TOOLTIP_BASE
	_line_Post_Synaptic_Potential.tooltip_text = text
	var row: Node = _line_Post_Synaptic_Potential.get_parent()
	if row is Control:
		(row as Control).tooltip_text = text
	var label: Node = row.get_node_or_null("Label") if row != null else null
	if label is Control:
		(label as Control).tooltip_text = text


func _apply_post_synaptic_line_for_mp_driven_state() -> void:
	if _line_Post_Synaptic_Potential == null:
		return
	if _button_MP_Driven_PSP == null:
		_sync_psp_post_synaptic_tooltip(false)
		return
	if _button_MP_Driven_PSP.button_pressed:
		_line_Post_Synaptic_Potential.text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		_line_Post_Synaptic_Potential.previous_text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		_line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_OFF
	else:
		_line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_NONE
		_line_Post_Synaptic_Potential.set_float(_psp_backup_float)
	_sync_psp_post_synaptic_tooltip(_button_MP_Driven_PSP.button_pressed)


func _on_mp_driven_psp_toggled(is_on: bool) -> void:
	if _line_Post_Synaptic_Potential == null:
		return
	if is_on:
		if _line_Post_Synaptic_Potential.text != _PSP_LINE_PLACEHOLDER_MP_DRIVEN: # not already masked
			_psp_backup_float = _line_Post_Synaptic_Potential.current_float
		_line_Post_Synaptic_Potential.text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		_line_Post_Synaptic_Potential.previous_text = _PSP_LINE_PLACEHOLDER_MP_DRIVEN
		_line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_OFF
	else:
		_line_Post_Synaptic_Potential.modulate = UIColors.MODULATE_NONE
		_line_Post_Synaptic_Potential.set_float(_psp_backup_float)
	_line_Post_Synaptic_Potential.editable = !is_on
	_sync_psp_post_synaptic_tooltip(is_on)

#endregion

# NOTE: This section works differently since the membrane / synaptic monitoring refer to seperate endpoints
#region Monitoring

@export var _section_cortical_area_monitoring: VerticalCollapsibleHiding
@export var membrane_toggle: ToggleButton
@export var post_synaptic_toggle: ToggleButton
@export var render_activity_toggle: ToggleButton
@export var _button_monitoring_send: Button

func _init_monitoring() -> void:
	_button_monitoring_send.pressed.connect(_montoring_update_button_pressed)
	post_synaptic_toggle.disabled = !FeagiCore.feagi_local_cache.influxdb_availability
	membrane_toggle.disabled = !FeagiCore.feagi_local_cache.influxdb_availability
	for toggle: ToggleButton in [render_activity_toggle, post_synaptic_toggle, membrane_toggle]:
		toggle.pressed.connect(_montoring_update_button_pressed)
	
func _refresh_from_cache_monitoring() -> void:
	if FeagiCore.feagi_local_cache.influxdb_availability:
		_update_control_with_value_from_areas(membrane_toggle, "", "is_monitoring_membrane_potential")
		_update_control_with_value_from_areas(post_synaptic_toggle, "", "is_monitoring_synaptic_potential")
	_update_control_with_value_from_areas(render_activity_toggle, "", "cortical_visibility")


func _montoring_update_button_pressed() -> void:
	_commit_focused_editor()
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot send monitoring update - FeagiCore or requests not available")
		return
	
	#TODO this only works for single areas, improve
	FeagiCore.requests.toggle_membrane_monitoring(_cortical_area_refs, membrane_toggle.button_pressed)
	FeagiCore.requests.toggle_synaptic_monitoring(_cortical_area_refs, post_synaptic_toggle.button_pressed)
	FeagiCore.requests.update_cortical_areas(_cortical_area_refs, {"cortical_visibility": render_activity_toggle.button_pressed})
	_button_monitoring_send.disabled = true

#endregion


#region Connections

@export var _section_connections: VerticalCollapsibleHiding
@export var _scroll_afferent: VBoxContainer
@export var _scroll_efferent: VBoxContainer
@export var _scroll_recursive: VBoxContainer
const PREFAB_TEXT_BUTTON_WITH_DELETE: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Scroll/ScrollGeneric/Prefab_Items/ScrollSectionTextButtonWithDelete.tscn")
var _recursive_rows: Dictionary = {}
var _afferent_rows: Dictionary = {}
var _efferent_rows: Dictionary = {}

const CONNECTION_LIST_HEIGHT: float = 300.0
var _connection_scroll: ScrollContainer = null

## Hundreds of connections scroll in their own section instead of pushing everything else down.
func _limit_connection_list() -> void:
	var list: Control = _scroll_afferent.get_parent()
	_connection_scroll = ScrollContainer.new()
	_connection_scroll.name = "ConnectionScroll"
	_connection_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_connection_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE # see _ensure_window_content_scroll_container
	list.get_parent().add_child(_connection_scroll)
	list.reparent(_connection_scroll)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.minimum_size_changed.connect(_fit_connection_list)
	_fit_connection_list()


func _fit_connection_list() -> void:
	var list: Control = _scroll_afferent.get_parent()
	_connection_scroll.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, CONNECTION_LIST_HEIGHT * BV.UI.loaded_theme_scale.x)


## The header tells how many there are, also while the section is folded.
func _show_connection_count() -> void:
	var title: Label = _section_connections.get_node("VerticalCollapsible/HBoxContainer/Section_Title")
	title.text = "Connections (%d in, %d out)" % [_afferent_rows.size() + _recursive_rows.size(), _efferent_rows.size() + _recursive_rows.size()]


func _setup_connection_info(cortical_reference: AbstractCorticalArea) -> void:
	_clear_flat_rows(_scroll_recursive, _recursive_rows)
	_clear_flat_rows(_scroll_afferent, _afferent_rows)
	_clear_flat_rows(_scroll_efferent, _efferent_rows)
	_show_connection_count()
	# Recursive
	for recursive_area: AbstractCorticalArea in cortical_reference.recursive_mappings.keys():
		_add_recursive_area(recursive_area)
	
	# Inputs
	for afferent_area: AbstractCorticalArea in cortical_reference.afferent_mappings.keys():
		_add_afferent_area(afferent_area)
		afferent_area.afferent_input_cortical_area_removed.connect(_remove_afferent_area)
	# Outputs
	for efferent_area: AbstractCorticalArea in cortical_reference.efferent_mappings.keys():
		_add_efferent_area(efferent_area)
		efferent_area.efferent_input_cortical_area_removed.connect(_remove_efferent_area)

	cortical_reference.recursive_cortical_area_added.connect(_add_recursive_area)
	cortical_reference.recursive_cortical_area_removed.connect(_remove_recursive_area)
	cortical_reference.afferent_input_cortical_area_added.connect(_add_afferent_area)
	cortical_reference.efferent_input_cortical_area_added.connect(_add_efferent_area)
	cortical_reference.afferent_input_cortical_area_removed.connect(_remove_afferent_area)
	cortical_reference.efferent_input_cortical_area_removed.connect(_remove_efferent_area)

func _add_recursive_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	if _recursive_rows.has(area):
		return
	var call_mapping_window: Callable = BV.WM.spawn_mapping_editor.bind(_cortical_area_refs[0], _cortical_area_refs[0])
	var row: HBoxContainer = _spawn_text_button_with_delete_row(
		_scroll_recursive,
		area.friendly_name,
		call_mapping_window,
		func() -> void:
			var delete_request: Callable = _safe_delete_recursive_mapping.bind(area)
			var delete_popup: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
				"Delete recursive mappings?",
				"Are you sure you wish to delete recursive mappings for %s?" % area.friendly_name,
				delete_request,
				"Yes"
			)
			var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(delete_popup)
			popup_window.set_enter_confirms_button("Yes")
			popup_window.call_deferred("focus_button_with_text", "Yes")
	)
	_recursive_rows[area] = row
	_show_connection_count()

func _add_afferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	if _afferent_rows.has(area):
		return
	var call_mapping_window: Callable = BV.WM.spawn_mapping_editor.bind(area, _cortical_area_refs[0])
	var row: HBoxContainer = _spawn_text_button_with_delete_row(
		_scroll_afferent,
		" " + area.friendly_name + " ",
		call_mapping_window,
		func() -> void:
			var delete_request: Callable = _safe_delete_afferent_mapping.bind(area, _cortical_area_refs[0])
			var delete_popup: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
				"Delete these mappings?",
				"Are you sure you wish to delete the mappings from %s to this cortical area?" % area.friendly_name,
				delete_request,
				"Yes"
			)
			var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(delete_popup)
			popup_window.set_enter_confirms_button("Yes")
			popup_window.call_deferred("focus_button_with_text", "Yes")
	)
	_afferent_rows[area] = row
	_show_connection_count()

func _add_efferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	if _efferent_rows.has(area):
		return
	var call_mapping_window: Callable = BV.WM.spawn_mapping_editor.bind(_cortical_area_refs[0], area)
	var row: HBoxContainer = _spawn_text_button_with_delete_row(
		_scroll_efferent,
		area.friendly_name,
		call_mapping_window,
		func() -> void:
			var delete_request: Callable = _safe_delete_efferent_mapping.bind(_cortical_area_refs[0], area)
			var delete_popup: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
				"Delete these mappings?",
				"Are you sure you wish to delete the mappings from this cortical area to %s?" % area.friendly_name,
				delete_request,
				"Yes"
			)
			var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(delete_popup)
			popup_window.set_enter_confirms_button("Yes")
			popup_window.call_deferred("focus_button_with_text", "Yes")
	)
	_efferent_rows[area] = row
	_show_connection_count()

func _remove_recursive_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(_recursive_rows, area)

func _remove_afferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(_afferent_rows, area)

func _remove_efferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(_efferent_rows, area)

func _user_pressed_add_recursive_button() -> void:
	BV.WM.spawn_mapping_editor(_cortical_area_refs[0], _cortical_area_refs[0])

func _user_pressed_add_afferent_button() -> void:
	BV.WM.spawn_mapping_editor(null, _cortical_area_refs[0])

func _user_pressed_add_efferent_button() -> void:
	BV.WM.spawn_mapping_editor(_cortical_area_refs[0], null)
#endregion

func _spawn_text_button_with_delete_row(parent_container: VBoxContainer, text: StringName, button_action: Callable, delete_action: Callable) -> HBoxContainer:
	var row: HBoxContainer = PREFAB_TEXT_BUTTON_WITH_DELETE.instantiate()
	var button: Button = row.get_node("Text")
	var delete_button: TextureButton = row.get_node("Delete")
	button.text = text
	button.theme_type_variation = ScrollSectionGeneric.DEFAULT_BUTTON_THEME_VARIANT
	delete_button.theme_type_variation = &"TextureButton_icon"
	# Keep delete icon visible in flat lists (no nested ScrollSection theme scaler here).
	if BV and BV.UI:
		delete_button.custom_minimum_size = BV.UI.get_minimum_size_from_loaded_theme_variant_given_control(delete_button, &"TextureButton_icon")
	else:
		delete_button.custom_minimum_size = Vector2(40, 40)
	if not button_action.is_null():
		button.pressed.connect(button_action)
	if not delete_action.is_null():
		delete_button.pressed.connect(delete_action)
	parent_container.add_child(row)
	return row

func _remove_flat_row(rows_lookup: Dictionary, key: Variant) -> void:
	if not rows_lookup.has(key):
		return
	var row := rows_lookup[key] as HBoxContainer
	if row != null and is_instance_valid(row):
		row.queue_free()
	rows_lookup.erase(key)
	_show_connection_count()

func _clear_flat_rows(container: VBoxContainer, rows_lookup: Dictionary) -> void:
	for child in container.get_children():
		child.queue_free()
	rows_lookup.clear()




#region DangerZone

@export var _section_dangerzone: VerticalCollapsibleHiding

func _user_pressed_delete_button() -> void:
	var genome_objects: Array[GenomeObject] = []
	genome_objects.assign(_cortical_area_refs)
	await BV.WM.spawn_confirm_deletion(genome_objects) # the panel empties when the areas are gone

func _user_pressed_reset_button() -> void:
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot reset cortical areas - FeagiCore or requests not available")
		return
	BV.WM.confirm_memory_reset(_cortical_area_refs, _reset_shown_areas)

func _reset_shown_areas() -> void:
	BV.NOTIF.add_notification("Resetting cortical areas...")
	var result = await FeagiCore.requests.mass_reset_cortical_areas(_cortical_area_refs)
	if result.has_errored:
		BV.NOTIF.add_notification("Cortical reset failed")
	else:
		BV.NOTIF.add_notification("Cortical areas reset")

## Danger-zone row "Reset learned weights" under the neuron Reset row (built in code to keep the scene untouched).
func _ensure_reset_weights_row() -> void:
	if _section_dangerzone == null:
		return
	var dz: Node = _section_dangerzone.get_node_or_null(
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
	if _cortical_area_refs == null or _cortical_area_refs.is_empty() or FeagiCore == null or FeagiCore.requests == null:
		return
	var areas: Array[AbstractCorticalArea] = []
	areas.assign(_cortical_area_refs)
	var message: String = "Reset learned synapse weights on all incoming mappings of %d cortical area(s) to their initial weights?\nLearned weights are lost. Neuron state and genome are not changed." % areas.size()
	var popup_definition: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Reset Learned Weights",
		message,
		FEAGIRequests.run_reset_area_weights.bind(areas),
		"Reset Weights",
		"Cancel"
	)
	BV.WM.spawn_popup(popup_definition)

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

func _ensure_rate_modulated_leak_section() -> void:
	if _section_dangerzone == null:
		return
	var dz: Node = _section_dangerzone.get_node_or_null(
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
	_rml_toggle_enabled = ToggleButton.new()
	# Match [Neuron_Firing / MP_Accumulation] — label fills left, toggle on the right
	_rml_toggle_enabled.custom_minimum_size = Vector2(60, 0)
	_rml_toggle_enabled.theme_type_variation = &"ToggleButton"
	_rml_toggle_enabled.ignore_texture_size = true
	_rml_toggle_enabled.stretch_mode = 0
	_rml_toggle_enabled.size_flags_horizontal = Control.SIZE_SHRINK_END
	title_row.add_child(_rml_toggle_enabled)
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
	_button_rml_apply = Button.new()
	_button_rml_apply.name = &"RmlRateModulatedApply"
	_button_rml_apply.text = "Apply Update"
	# Match other sections (e.g. Summary, Memory, Neuron Firing) — full width apply row
	_button_rml_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button_rml_apply.disabled = true
	section.add_child(_button_rml_apply)
	var reset_node: Node = dzv.get_node_or_null("Reset")
	if reset_node != null:
		dzv.add_child(section)
		dzv.move_child(section, reset_node.get_index())
	else:
		dzv.add_child(section)
	_rml_root = section
	if not _rml_in_simple_mode_hide_list:
		controls_to_hide_in_simple_mode.append(section)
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
	return sb

## Dims and disables indented homeostatic spin rows when the feature is off (or in CORE read-only context).
func _rml_apply_homeostatic_param_block_state() -> void:
	if _rml_params_vbox == null or _rml_toggle_enabled == null:
		return
	if _rml_root != null and not _rml_root.visible:
		return
	if _is_core_type_context():
		_rml_toggle_enabled.disabled = true
		_rml_params_vbox.modulate = UIColors.MODULATE_OFF
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = false
		return
	_rml_toggle_enabled.disabled = false
	if _rml_toggle_enabled.button_pressed:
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
	_rml_toggle_enabled = _find_rml_enable_toggle(container)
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
	_button_rml_apply = _rml_root.find_child("RmlRateModulatedApply", true, false) as Button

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
	if _rml_toggle_enabled and not _rml_toggle_enabled.toggled.is_connected(_on_rml_toggled):
		_rml_toggle_enabled.toggled.connect(_on_rml_toggled)
	for s in _rml_spin_list():
		if s != null and s is SpinBox:
			if not s.value_changed.is_connected(_on_rml_spin_value_changed):
				s.value_changed.connect(_on_rml_spin_value_changed)
			_connect_spinbox_typing_to_dirty(s)
	if _button_rml_apply and not _button_rml_apply.pressed.is_connected(_on_rml_apply_pressed):
		_button_rml_apply.pressed.connect(_on_rml_apply_pressed)


func _connect_spinbox_typing_to_dirty(spin: SpinBox) -> void:
	var line: LineEdit = spin.get_line_edit()
	if line == null:
		return
	if line.text_changed.is_connected(_on_rml_spin_text_changed):
		return
	line.text_changed.connect(_on_rml_spin_text_changed)


func _on_rml_spin_text_changed(_text: String) -> void:
	if not _rml_suppress_change_signals:
		_apply_later() # the box takes the number over on Enter or when it is left

func _on_rml_toggled(_button_pressed: bool) -> void:
	_on_rml_control_changed()
	_rml_apply_homeostatic_param_block_state()

func _on_rml_spin_value_changed(_val: float) -> void:
	_on_rml_control_changed()

func _on_rml_apply_pressed() -> void:
	if _button_rml_apply == null:
		return
	_send_update(_button_rml_apply)

func _on_rml_control_changed() -> void:
	if _rml_suppress_change_signals:
		return
	if not _rml_rate_modulated_leak_section_relevant():
		return
	if _button_rml_apply == null:
		return
	if _rml_leak_range_invalid():
		_growing_cortical_update.erase(_button_rml_apply.name)
		_button_rml_apply.disabled = true
		_has_refused_leak_edit = true
		_rml_set_leak_warning_visible(true)
		return
	_has_refused_leak_edit = false
	_rml_set_leak_warning_visible(false)
	_growing_cortical_update[_button_rml_apply.name] = _rml_build_update_dict()
	_button_rml_apply.disabled = false
	_apply_soon(_button_rml_apply, APPLY_DELAY_STEPS_SEC)

## True when the toggle is enabled and leak_min > leak_max (core rejects this config).
func _rml_leak_range_invalid() -> bool:
	if _rml_toggle_enabled == null or _rml_leak_min == null or _rml_leak_max == null:
		return false
	return _rml_toggle_enabled.button_pressed and _rml_leak_min.value > _rml_leak_max.value

func _rml_set_leak_warning_visible(show_warning: bool) -> void:
	if _rml_leak_warning_label != null:
		_rml_leak_warning_label.visible = show_warning
	if show_warning and _button_rml_apply != null:
		_button_rml_apply.disabled = true

func _rml_rate_modulated_leak_section_relevant() -> bool:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return false
	if _cortical_area_refs.size() != 1:
		return false
	if _are_all_selected_memory_areas():
		return false
	if not _cortical_area_refs[0].has_neuron_firing_parameters:
		return false
	if _rml_root == null:
		return false
	return _rml_root.visible

func _rml_build_update_dict() -> Dictionary:
	return {
		"rate_modulated_leak": {
			"enabled": _rml_toggle_enabled.button_pressed if _rml_toggle_enabled else false,
			"target_firing_per_burst": float(_rml_target.value) if _rml_target else 0.1,
			"rate_ema_tau_bursts": float(_rml_tau.value) if _rml_tau else 50.0,
			"gain": float(_rml_gain.value) if _rml_gain else 0.2,
			"leak_min": float(_rml_leak_min.value) if _rml_leak_min else 0.02,
			"leak_max": float(_rml_leak_max.value) if _rml_leak_max else 0.5,
			"update_every_n_bursts": int(_rml_every.value) if _rml_every else 1
		}
	}

func _refresh_from_cache_rate_modulated_leak() -> void:
	_ensure_rate_modulated_leak_section()
	if _rml_root == null:
		return
	var vis := _cortical_area_refs.size() == 1
	vis = vis and not _are_all_selected_memory_areas()
	vis = vis and _cortical_area_refs[0].has_neuron_firing_parameters
	_rml_root.visible = vis
	if not vis:
		return
	_rml_suppress_change_signals = true
	var a: AbstractCorticalArea = _cortical_area_refs[0]
	var d: Variant = a.rate_modulated_leak
	if d is Dictionary:
		var o: Dictionary = d
		if _rml_toggle_enabled:
			_rml_toggle_enabled.set_toggle_no_signal(bool(o.get("enabled", false)))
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
		if _rml_toggle_enabled:
			_rml_toggle_enabled.set_toggle_no_signal(false)
		_rml_default_spin_values()
	_rml_suppress_change_signals = false
	if _button_rml_apply != null:
		if _rml_leak_range_invalid():
			_growing_cortical_update.erase(_button_rml_apply.name)
		_button_rml_apply.disabled = not _growing_cortical_update.has(_button_rml_apply.name)
	_rml_set_leak_warning_visible(_rml_leak_range_invalid())
	_rml_apply_homeostatic_param_block_state()

#endregion

#region Safe FEAGI Request Wrappers

func _safe_delete_afferent_mapping(source_area: AbstractCorticalArea, dest_area: AbstractCorticalArea) -> void:
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot delete afferent mapping - FeagiCore or requests not available")
		return
	var result: FeagiRequestOutput = await FeagiCore.requests.delete_mappings_between_corticals(source_area, dest_area)
	if result.has_errored:
		push_error("UI: Failed to delete afferent mapping %s -> %s" % [source_area.cortical_ID, dest_area.cortical_ID])
		return

func _safe_delete_efferent_mapping(source_area: AbstractCorticalArea, dest_area: AbstractCorticalArea) -> void:
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot delete efferent mapping - FeagiCore or requests not available")
		return
	var result: FeagiRequestOutput = await FeagiCore.requests.delete_mappings_between_corticals(source_area, dest_area)
	if result.has_errored:
		push_error("UI: Failed to delete efferent mapping %s -> %s" % [source_area.cortical_ID, dest_area.cortical_ID])
		return

func _safe_delete_recursive_mapping(area: AbstractCorticalArea) -> void:
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot delete recursive mapping - FeagiCore or requests not available")
		return
	var result: FeagiRequestOutput = await FeagiCore.requests.delete_mappings_between_corticals(area, area)
	if result.has_errored:
		push_error("UI: Failed to delete recursive mapping %s -> %s" % [area.cortical_ID, area.cortical_ID])
		return

#endregion

#region Segmented Vision (isvi) Layout Management

## Detect if this is an isvi segment and gather all segments in the group.
## Uses shared get_unit_group_members for reliable subunit discovery.
func _detect_and_setup_isvi_segment() -> void:
	_is_isvi_segment = false
	_isvi_all_segments.clear()
	_isvi_original_z_values.clear()

	if len(_cortical_area_refs) != 1:
		return

	var area = _cortical_area_refs[0]
	area.ensure_unit_subunit_ids_from_cortical_id()

	if area.normalized_subtype() != "isvi":
		return

	_is_isvi_segment = true
	_isvi_unit_id = area.unit_id

	var all_cortical_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	_isvi_all_segments = area.get_unit_group_members(all_cortical_areas)
	for cortical_area in _isvi_all_segments:
		_isvi_original_z_values[cortical_area.subunit_id] = cortical_area.coordinates_3D.z

	print("UI: isvi segment detected - Subunit ", area.subunit_id, " in Unit ", area.unit_id, " (", len(_isvi_all_segments), " total segments)")

## Calculate layout positions (x, y only) for all segments in an isvi group
## Returns Dictionary of subunit_id -> Vector2i (x, y position)
## Note: Z coordinates are NOT calculated - caller must preserve original z values
func _calculate_isvi_layout(center_pos: Vector3i, center_dims: Vector3i, peripheral_dims: Vector3i) -> Dictionary:
	var layout = {}
	
	# Gap = max of peripheral width/height
	var gap = maxi(peripheral_dims.x, peripheral_dims.y)
	
	# Center (subunit_id=4) stays at its position (x, y only)
	layout[4] = Vector2i(center_pos.x, center_pos.y)
	
	# Unit ID layout:
	# [6:TL] [7:TC] [8:TR]
	# [3:ML] [4:CC] [5:MR]
	# [0:BL] [1:BC] [2:BR]
	
	var center_x = center_pos.x
	var center_y = center_pos.y
	
	# Bottom row (y = center_y - peripheral_dims.y - gap)
	var bottom_y = center_y - peripheral_dims.y - gap
	layout[0] = Vector2i(center_x - peripheral_dims.x - gap, bottom_y)  # Bottom-Left
	layout[1] = Vector2i(center_x + (center_dims.x - peripheral_dims.x) / 2, bottom_y)  # Bottom-Center
	layout[2] = Vector2i(center_x + center_dims.x + gap, bottom_y)  # Bottom-Right
	
	# Middle row (y = vertically centered with center segment)
	var middle_y = center_y + (center_dims.y - peripheral_dims.y) / 2
	layout[3] = Vector2i(center_x - peripheral_dims.x - gap, middle_y)  # Middle-Left
	layout[5] = Vector2i(center_x + center_dims.x + gap, middle_y)  # Middle-Right
	
	# Top row (y = center_y + center_dims.y + gap)
	var top_y = center_y + center_dims.y + gap
	layout[6] = Vector2i(center_x - peripheral_dims.x - gap, top_y)  # Top-Left
	layout[7] = Vector2i(center_x + (center_dims.x - peripheral_dims.x) / 2, top_y)  # Top-Center
	layout[8] = Vector2i(center_x + center_dims.x + gap, top_y)  # Top-Right
	
	return layout

## Check if resizing isvi segments would exceed NPU capacity
## Returns true if would overflow, false if safe
func _check_isvi_resize_capacity(center_dims: Vector3i, peripheral_dims: Vector3i, editing_center: bool) -> bool:
	# Get health check data from cache properties
	var neuron_max: int = FeagiCore.feagi_local_cache.neuron_count_max
	var neuron_current: int = FeagiCore.feagi_local_cache.neuron_count_current
	
	if neuron_max <= 0 or neuron_current < 0:
		return false  # Allow if capacity data unavailable
	
	# Calculate neuron delta
	var old_neuron_count: int = 0
	var new_neuron_count: int = 0
	
	# Find center and a peripheral segment
	var center_segment: AbstractCorticalArea = null
	var peripheral_segment: AbstractCorticalArea = null
	for segment in _isvi_all_segments:
		if segment.subunit_id == 4:
			center_segment = segment
		elif segment.subunit_id == 0:
			peripheral_segment = segment
	
	if not center_segment or not peripheral_segment:
		return false  # Can't check without segments
	
	if editing_center:
		# Editing center - only center neurons change
		var old_center_dims = center_segment.dimensions_3D
		old_neuron_count = old_center_dims.x * old_center_dims.y * old_center_dims.z
		new_neuron_count = center_dims.x * center_dims.y * center_dims.z
	else:
		# Editing peripheral - all 8 peripherals change
		var old_peripheral_dims = peripheral_segment.dimensions_3D
		old_neuron_count = old_peripheral_dims.x * old_peripheral_dims.y * old_peripheral_dims.z * 8
		new_neuron_count = peripheral_dims.x * peripheral_dims.y * peripheral_dims.z * 8
	
	var neuron_delta = new_neuron_count - old_neuron_count
	var projected_total = neuron_current + neuron_delta
	
	# Check against backend-reported max (no frontend safety margin)
	# Backend is responsible for enforcing its own capacity limits and overhead
	if projected_total > neuron_max:
		print("🚨 NPU CAPACITY OVERFLOW - Projected: %d/%d neurons (%.1f%% capacity)" % [projected_total, neuron_max, (float(projected_total) / neuron_max) * 100.0])
		return true  # Would overflow
	
	return false  # Safe to proceed

## Initialize previews for all isvi segments (called on first load)
func _init_isvi_previews() -> void:
	if not _is_isvi_segment or len(_isvi_all_segments) == 0:
		return
	
	if not _preview or not _host_preview_bm:
		return
	
	# Create previews for all OTHER segments (not the one being edited) at their CURRENT positions
	for segment in _isvi_all_segments:
		# Skip the segment being edited (it's already shown via the main preview)
		if segment.cortical_ID == _cortical_area_refs[0].cortical_ID:
			continue
		
		# Create preview at segment's CURRENT position and dimensions
		var segment_pos = segment.coordinates_3D
		var segment_dims = segment.dimensions_3D
		var cortical_type = segment.cortical_type
		var closes_only: Array[Signal] = [close_window_requesed_no_arg, _button_summary_send.pressed]
		
		# Don't auto-frame camera when creating isvi segment previews
		var new_preview = _host_preview_bm.create_preview(segment_pos, segment_dims, false, cortical_type, segment, false)
		new_preview.connect_UI_signals([], [], closes_only)
		
		# Store this preview
		_isvi_segment_previews[segment.subunit_id] = new_preview
		
		# Cleanup when it's destroyed
		var subunit_id_copy = segment.subunit_id  # Capture for closure
		new_preview.tree_exiting.connect(func(): _isvi_segment_previews.erase(subunit_id_copy))

## Triggered when dimensions or position change for an isvi segment
func _on_isvi_layout_changed() -> void:
	if not _is_isvi_segment or len(_isvi_all_segments) == 0:
		return
	
	# Get the segment being edited
	var edited_segment = _cortical_area_refs[0]
	
	# Calculate position delta (for synchronized movement)
	var old_pos = edited_segment.coordinates_3D
	var new_pos = _vector_position.current_vector
	var position_delta = new_pos - old_pos
	
	
	# Get center segment and a peripheral segment for dimension calculations
	var center_segment: AbstractCorticalArea = null
	var peripheral_segment: AbstractCorticalArea = null
	
	for segment in _isvi_all_segments:
		if segment.subunit_id == 4:
			center_segment = segment
		elif segment.subunit_id == 0:
			peripheral_segment = segment
	
	if not center_segment or not peripheral_segment:
		print("UI: Cannot calculate isvi layout - missing segments")
		return
	
	# Get current dimensions from UI or cache
	var center_dims: Vector3i
	var peripheral_dims: Vector3i
	
	if edited_segment.subunit_id == 4:
		# Editing center segment
		center_dims = _vector_dimensions_spin.current_vector
		peripheral_dims = peripheral_segment.dimensions_3D
	else:
		# Editing peripheral segment
		center_dims = center_segment.dimensions_3D
		peripheral_dims = _vector_dimensions_spin.current_vector
	
	# Check if dimensions changed (for layout recalculation)
	var dims_changed = false
	if edited_segment.subunit_id == 4:
		dims_changed = (center_dims != center_segment.dimensions_3D)
	else:
		dims_changed = (peripheral_dims != peripheral_segment.dimensions_3D)
	
	# Check NPU capacity if dimensions changed
	if dims_changed:
		# Refresh health data before capacity check to ensure accuracy
		await FeagiCore.requests.single_health_check_call(true)
		_isvi_would_overflow = _check_isvi_resize_capacity(center_dims, peripheral_dims, edited_segment.subunit_id == 4)
	else:
		_isvi_would_overflow = false  # Movement doesn't change neuron count
	
	var new_layout: Dictionary
	
	if dims_changed:
		# Dimensions changed - recalculate layout based on new center position
		new_layout = _calculate_isvi_layout(new_pos if edited_segment.subunit_id == 4 else center_segment.coordinates_3D, center_dims, peripheral_dims)
	else:
		# Only position changed - apply delta to all segments
		new_layout = {}
		for segment in _isvi_all_segments:
			new_layout[segment.subunit_id] = segment.coordinates_3D + position_delta
	
	# Update positions for all segments (add to pending updates)
	for segment in _isvi_all_segments:
		if segment.subunit_id in new_layout:
			var pos_dict: Dictionary
			
			if dims_changed:
				# Dimensions changed (resizing) - layout returns Vector2i, preserve ORIGINAL z
				var xy_pos: Vector2i = new_layout[segment.subunit_id]
				var original_z = _isvi_original_z_values.get(segment.subunit_id, segment.coordinates_3D.z)
				pos_dict = {"x": xy_pos.x, "y": xy_pos.y, "z": original_z}
			else:
				# Only position changed (movement) - layout returns Vector3i with delta applied
				var xyz_pos: Vector3i = new_layout[segment.subunit_id]
				pos_dict = {"x": xyz_pos.x, "y": xyz_pos.y, "z": xyz_pos.z}
			
			# Add to update dict for this specific cortical area
			if not (segment.cortical_ID in _growing_cortical_update):
				_growing_cortical_update[segment.cortical_ID] = {}
			_growing_cortical_update[segment.cortical_ID]["coordinates_3d"] = pos_dict
	
	# Also update dimension for all peripherals ONLY IF dimensions actually changed
	if _cortical_area_refs[0].subunit_id != 4 and dims_changed:
		for segment in _isvi_all_segments:
			if segment.subunit_id != 4:  # All peripherals
				if not (segment.cortical_ID in _growing_cortical_update):
					_growing_cortical_update[segment.cortical_ID] = {}
				_growing_cortical_update[segment.cortical_ID]["cortical_dimensions"] = {
					"x": peripheral_dims.x,
					"y": peripheral_dims.y,
					"z": peripheral_dims.z
				}
	
	# Enable/disable the update button based on overflow state
	_button_summary_send.disabled = _isvi_would_overflow
	
	# Update button tooltip to show warning
	if _isvi_would_overflow:
		_button_summary_send.tooltip_text = "⚠️ Cannot apply: Resize would exceed NPU capacity!\nReduce dimensions or free up neurons elsewhere."
	else:
		_button_summary_send.tooltip_text = "Apply changes to FEAGI"
	
	# Update previews visually
	_update_isvi_visual_previews(new_layout, center_dims, peripheral_dims, dims_changed)
	
	if _isvi_would_overflow:
		print("UI: ⚠️ WARNING - isvi layout would exceed NPU capacity! Apply button disabled.")
	else:
		print("UI: isvi layout updated - ", len(new_layout), " segments repositioned")

## Update visual previews for all isvi segments
func _update_isvi_visual_previews(layout: Dictionary, center_dims: Vector3i, peripheral_dims: Vector3i, is_resize: bool) -> void:
	if not _preview or not _host_preview_bm:
		return
	
	# Update main preview for the segment being edited
	if _cortical_area_refs[0].subunit_id in layout:
		var preview_pos: Vector3i
		
		if is_resize:
			# Resizing - layout returns Vector2i (x, y), add ORIGINAL z
			var xy_pos: Vector2i = layout[_cortical_area_refs[0].subunit_id]
			var original_z = _isvi_original_z_values.get(_cortical_area_refs[0].subunit_id, _cortical_area_refs[0].coordinates_3D.z)
			preview_pos = Vector3i(xy_pos.x, xy_pos.y, original_z)
		else:
			# Movement - layout returns Vector3i with delta applied
			preview_pos = layout[_cortical_area_refs[0].subunit_id]
		
		_preview.set_new_position(preview_pos)
		if _cortical_area_refs[0].subunit_id == 4:
			_preview.set_new_dimensions(center_dims)
		else:
			_preview.set_new_dimensions(peripheral_dims)
		
		# Set warning color if would overflow
		_preview.set_warning_state(_isvi_would_overflow)
	
	# Create or update previews for ALL segments in the group
	# Note: The main preview handles the segment being edited, so we create previews for the other 8
	for segment in _isvi_all_segments:
		
		# Skip the segment being edited - it's already shown via the main preview
		if segment.cortical_ID == _cortical_area_refs[0].cortical_ID:
			continue
		
		if segment.subunit_id not in layout:
			continue
		
		var segment_pos_final: Vector3i
		
		if is_resize:
			# Resizing - layout returns Vector2i (x, y), add ORIGINAL z
			var xy_pos: Vector2i = layout[segment.subunit_id]
			var original_z = _isvi_original_z_values.get(segment.subunit_id, segment.coordinates_3D.z)
			segment_pos_final = Vector3i(xy_pos.x, xy_pos.y, original_z)
		else:
			# Movement - layout returns Vector3i with delta applied
			segment_pos_final = layout[segment.subunit_id]
		
		var segment_dims = center_dims if segment.subunit_id == 4 else peripheral_dims
		
		
		# Check if we already have a preview for this segment
		if segment.subunit_id in _isvi_segment_previews:
			var existing_preview = _isvi_segment_previews[segment.subunit_id]
			if existing_preview != null:
				existing_preview.set_new_position(segment_pos_final)
				existing_preview.set_new_dimensions(segment_dims)
				existing_preview.set_warning_state(_isvi_would_overflow)
			else:
				# Preview was deleted, remove from dict
				_isvi_segment_previews.erase(segment.subunit_id)
		else:
			# Create new preview for this segment
			var cortical_type = segment.cortical_type
			var closes_only: Array[Signal] = [close_window_requesed_no_arg, _button_summary_send.pressed]
			# Don't auto-frame camera when creating isvi segment previews during layout changes
			var new_preview = _host_preview_bm.create_preview(segment_pos_final, segment_dims, false, cortical_type, segment, false)
			new_preview.connect_UI_signals([], [], closes_only)
			new_preview.set_warning_state(_isvi_would_overflow)
			
			# Store this preview
			_isvi_segment_previews[segment.subunit_id] = new_preview
			
			# Cleanup when it's destroyed
			var subunit_id_copy = segment.subunit_id  # Capture for closure
			new_preview.tree_exiting.connect(func(): _isvi_segment_previews.erase(subunit_id_copy))

#endregion


func _escape_clears_selection() -> bool:
	return true
