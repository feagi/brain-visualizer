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
const INITIAL_WINDOW_LEFT_X: int = 0
const INITIAL_WINDOW_BOTTOM_MARGIN: int = 0
const INITIAL_WINDOW_EXTRA_BOTTOM_CLEARANCE_PX: int = 8
const MIN_SCROLLABLE_HEIGHT: int = 180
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
	"Input": "Use this area as an input port of its circuit: other circuits can wire into it. Picking it stages the change; Apply Update sends it.",
	"Output": "Use this area as an output port of its circuit: it can wire out to other circuits. Picking it stages the change; Apply Update sends it.",
	"Interconnect": "Keep this area internal to its circuit: not an input or an output port. Picking it stages the change; Apply Update sends it.",
	"Input & output": "Use this area as both an input and an output port of its circuit: other circuits can wire into it and out of it. Picking it stages the change; Apply Update sends it.",
}
const IO_PRESET_MULTI: StringName = "Multiple Selected"
var _cortical_area_refs: Array[AbstractCorticalArea]
var _growing_cortical_update: Dictionary = {}
## Fields the user touched since their section was last sent: control -> Apply button name. With
## [member _growing_cortical_update] this is what a refresh from the cache must not overwrite.
var _typing_controls: Dictionary = {}
## Which Apply payload each field writes to: control -> {"button": Button, "keys": FEAGI key names}.
var _control_bindings: Dictionary = {}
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

func _ready():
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
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO

	_window_margin.add_child(scroll)
	_window_margin.move_child(scroll, 0)
	_window_internals.reparent(scroll)
	_window_internals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_internals.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll = scroll

## On open, place window under top bar on the left and reserve bottom HUD space.
func _apply_initial_window_geometry() -> void:
	if BV == null or BV.UI == null:
		return
	var viewport_height: int = int(get_viewport_rect().size.y)
	var top_bar_bottom_y: int = 0
	if BV.UI.top_bar != null:
		top_bar_bottom_y = int(BV.UI.top_bar.position.y + BV.UI.top_bar.size.y)

	position = Vector2i(INITIAL_WINDOW_LEFT_X, top_bar_bottom_y)
	var reserved_bottom_hud_height: int = (
		UIManager.MOUSE_CONTEXT_HEIGHT_PX
		+ (UIManager.MOUSE_CONTEXT_MARGIN_PX * 2)
		+ INITIAL_WINDOW_EXTRA_BOTTOM_CLEARANCE_PX
	)
	var available_window_height: int = maxi(
		MIN_SCROLLABLE_HEIGHT,
		viewport_height - top_bar_bottom_y - INITIAL_WINDOW_BOTTOM_MARGIN - reserved_bottom_hud_height
	)
	size = Vector2i(size.x, available_window_height)

	if _window_panel != null:
		_window_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _window_margin != null:
		_window_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _content_scroll != null and is_instance_valid(_content_scroll):
		var titlebar_height: int = int(_titlebar.size.y) if _titlebar != null else 0
		_content_scroll.custom_minimum_size.y = maxi(MIN_SCROLLABLE_HEIGHT, available_window_height - titlebar_height)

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
	_apply_initial_window_geometry()
	_cortical_area_refs = cortical_area_references
	
	# Some sections are only in single cortical area mode
	if len(cortical_area_references) == 1:
		_section_connections.visible = true
		_setup_connection_info(cortical_area_references[0])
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
	
	_refresh_all_relevant()
	_apply_type_based_ui_restrictions()
	_apply_memory_firing_parameter_rows_visibility()
	
	# Request the newest state from feagi, and dont continue until then
	# Only if FeagiCore is ready and network components are initialized
	if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi() and FeagiCore.network and FeagiCore.network.http_API and FeagiCore.network.http_API.address_list:
		var previous_suppress_state = FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications
		FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications = true
		await FeagiCore.requests.get_cortical_areas(_cortical_area_refs)
		FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications = previous_suppress_state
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
			
			# Collect all vision segments, by the unit kind on their records
			var all_vision_segments: Array[AbstractCorticalArea] = []
			var all_cortical_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
			for cortical_area in all_cortical_areas:
				if cortical_area.normalized_subtype() == "isvi":
					all_vision_segments.append(cortical_area)
			
			
			# Fetch details for all vision segments
			if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi():
				var previous_suppress_state = FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications
				FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications = true
				await FeagiCore.requests.get_cortical_areas(all_vision_segments)
				FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications = previous_suppress_state
				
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
	_reload_registrations_for_delete_guard()
	
	# Establish connections from core to the UI elements
	#TODO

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
	_refresh_from_cache_summary() # all cortical areas have these
	_refresh_from_cache_monitoring()
	
	if _are_all_io_areas():
		_refresh_from_cache_neuron_coding()
		if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_neuron_firing_parameters"):
			_refresh_from_cache_firing_parameters()
	elif AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_neuron_firing_parameters"):
		_refresh_from_cache_firing_parameters()
	if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(_cortical_area_refs, "has_memory_parameters"):
		_refresh_from_cache_memory()
	if true: # currently, all cortical areas have this
		_refresh_from_cache_psp()
	_refresh_from_cache_rate_modulated_leak()
	
	# Ensure per-type UI permissions are re-applied after refresh (some refresh methods
	# adjust editability based on internal toggles, e.g. PSP).
	_apply_type_based_ui_restrictions()
	_apply_agent_device_registration_delete_guard()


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


func _append_modulator_subscription(instance_id: String) -> void:
	var field := _modulations_node("ModulatorIds") as LineEdit
	if field == null:
		return
	var trimmed := instance_id.strip_edges()
	if trimmed.is_empty():
		return
	var ids: PackedStringArray = _modulator_ids_from_field(field)
	if trimmed not in ids:
		ids.append(trimmed)
	field.text = ",".join(ids)


func _modulator_ids_from_field(field: LineEdit) -> PackedStringArray:
	var ids: PackedStringArray = []
	for part in field.text.split(",", false):
		var trimmed := str(part).strip_edges()
		if not trimmed.is_empty() and trimmed not in ids:
			ids.append(trimmed)
	return ids


func _on_modulator_subscriptions_apply() -> void:
	if _cortical_area_refs == null or _cortical_area_refs.is_empty():
		return
	var field := _modulations_node("ModulatorIds") as LineEdit
	if field == null:
		return
	var ids: Array = []
	for instance_id in _modulator_ids_from_field(field):
		ids.append(instance_id)
	FeagiCore.requests.update_cortical_areas(_cortical_area_refs, {"modulators": ids})


func _on_modulator_subscribe_existing() -> void:
	var existing := _modulations_node("ExistingModulator") as OptionButton
	if existing == null or existing.item_count == 0:
		return
	var instance_id := existing.get_item_text(existing.selected)
	if instance_id.begins_with("("):
		return
	_append_modulator_subscription(instance_id)
	_on_modulator_subscriptions_apply()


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
		return
	var created: FeagiRequestOutput = await FeagiCore.requests.create_modulator(instance_id, {
		"type": type_list.get_item_text(type_list.selected),
		"magnitude_percent": float(magnitude.text),
		"effect_duration_bursts": 1,
		"rest_bursts": 0,
		"graded": false,
	})
	if created == null or created.has_errored:
		return
	_append_modulator_subscription(instance_id)
	_on_modulator_subscriptions_apply()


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

## Asks FEAGI again what connected agents registered, as one may have left since it was last read.
func _reload_registrations_for_delete_guard() -> void:
	if FeagiCore == null or FeagiCore.requests == null or _cortical_area_refs.is_empty():
		return
	var objects: Array[GenomeObject] = []
	objects.assign(_cortical_area_refs)
	FeagiCore.requests.ensure_agent_capabilities_cached_for_delete_guard(objects)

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
	if _holds_unsent_edit(control):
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
		

## Wires a field to its section Apply button: typing enables immediately; confirm adds the payload.
func _connect_control_to_update_button(control: Control, FEAGI_key_name: StringName, send_update_button: Button) -> void:
	if control == null:
		push_error("AdvancedCorticalProperties: Attempted to connect null control for key '%s'" % FEAGI_key_name)
		return
	_bind_control(control, send_update_button, [FEAGI_key_name])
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
	
func _bind_control(control: Control, send_button: Button, key_names: Array) -> void:
	_control_bindings[control] = {"button": send_button, "keys": key_names}
	if control.has_signal("user_interacted"):
		control.connect("user_interacted", _on_field_touched.bind(control, send_button))

func _on_field_touched(control: Control, send_button: Button) -> void:
	_typing_controls[control] = send_button.name
	_enable_button(send_button)

## True while [param control] holds an edit FEAGI has not accepted: typed, or waiting in an Apply payload.
func _holds_unsent_edit(control: Control) -> bool:
	if _typing_controls.has(control):
		return true
	if not _control_bindings.has(control):
		return false
	var binding: Dictionary = _control_bindings[control]
	var payload: Dictionary = _growing_cortical_update.get((binding["button"] as Button).name, {})
	for key in binding["keys"]:
		if payload.has(key):
			return true
	return false

## Called as a section is sent: its fields are all in the payload now. A later touch marks one again.
func _forget_typed_fields(send_button: Button) -> void:
	for control in _typing_controls.keys():
		if _typing_controls[control] == send_button.name:
			_typing_controls.erase(control)

## Drops from one payload what FEAGI accepted. A value changed while the request was in flight differs
## from the value sent, so it stays pending.
func _drop_sent(payload_id: StringName, sent: Dictionary) -> void:
	var pending: Dictionary = _growing_cortical_update.get(payload_id, {})
	for key in sent:
		if pending.has(key) and pending[key] == sent[key]:
			pending.erase(key)
	if pending.is_empty():
		_growing_cortical_update.erase(payload_id)

## An Apply button is enabled only while its section has something to send.
func _sync_apply_button(send_button: Button) -> void:
	if send_button == _button_summary_send:
		_refresh_summary_apply_enabled_state()
		return
	send_button.disabled = not (_growing_cortical_update.has(send_button.name) or _typing_controls.values().has(send_button.name))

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

func _send_update(send_button: Button) -> void:
	_commit_focused_editor()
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
	
	if not (send_button.name in _growing_cortical_update):
		# Nothing to send, e.g. the only entry was invalid and the field rejected it
		_forget_typed_fields(send_button)
		_sync_apply_button(send_button)
	else:
		var update_data: Dictionary = _growing_cortical_update[send_button.name].duplicate(true)
		if send_button == _button_firing_send:
			_strip_memory_inapplicable_firing_keys(update_data)
		# The warning under the field was the question; this is the user's go.
		if send_button == _button_memory_send and update_data.has("temporal_depth") and _differs_from_stored_temporal_depth(int(update_data["temporal_depth"])):
			update_data["forget_memories"] = true
		if update_data.is_empty():
			send_button.disabled = true
			_growing_cortical_update.erase(send_button.name)
			return
		if _should_confirm_unit_id_update(update_data):
			_show_unit_id_update_confirmation(update_data, send_button)
			return
		send_button.disabled = true
		# What this request carries. Only this is dropped once FEAGI accepts it.
		var sent: Dictionary = _growing_cortical_update[send_button.name].duplicate(true)
		_forget_typed_fields(send_button)
		if len(_cortical_area_refs) > 1:
			var area_names = []
			for area in _cortical_area_refs:
				area_names.append(area.cortical_ID)
			var area_names_str = ", ".join(area_names)  # Join array elements with commas
			print("UI: Attempting to update %d cortical areas %s with data: %s" % [len(_cortical_area_refs), area_names_str, update_data])
			var position_edit := _position_edit_from_shared_payload(_cortical_area_refs, update_data)
			var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_areas(_cortical_area_refs, update_data)
			if result.has_errored:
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
				close_window()
			else:
				_record_position_edit(position_edit)
				print("✅ UI: Successfully updated cortical areas %s" % area_names_str)
				print("🔵 UI: Refreshing UI from cache to show updated values...")
				# Refresh UI from cache to show updated values
				_drop_sent(send_button.name, sent)
				_refresh_all_relevant()
				_sync_apply_button(send_button)
				print("🔵 UI: Refresh complete. Current visualization_voxel_granularity value: %s" % _cortical_area_refs[0].visualization_voxel_granularity)
		else:
			# Special handling for isvi segments - need to update all segments in the group
			if _is_isvi_segment and len(_isvi_all_segments) > 1:
				print("UI: Updating %d isvi segments..." % len(_isvi_all_segments))
				
				var success_count = 0
				var failed_areas = []
				var position_edit := PositionEdit.new()
				position_edit.label = "Move"
				
				# The unit number belongs to the whole unit, so it is not sent segment by segment
				if update_data.has("unit_id"):
					if not await _send_unit_group_update(send_button, {"unit_id": update_data["unit_id"]}):
						send_button.disabled = false
						return
					update_data.erase("unit_id")
					_drop_sent(send_button.name, {"unit_id": sent["unit_id"]})
				
				# Layout edits are stored per segment (by cortical ID) and belong to Summary's Apply.
				# Position and dimensions in the shared payload are those of the segment being edited.
				var edited_id: StringName = _cortical_area_refs[0].cortical_ID
				for segment in _isvi_all_segments:
					var segment_update_data: Dictionary = update_data.duplicate(true)
					var sent_layout: Dictionary = {}
					if send_button == _button_summary_send:
						if segment.cortical_ID != edited_id:
							segment_update_data.erase("coordinates_3d")
							segment_update_data.erase("cortical_dimensions")
						sent_layout = _growing_cortical_update.get(segment.cortical_ID, {}).duplicate(true)
						segment_update_data.merge(sent_layout, true)

					if segment_update_data.is_empty():
						continue
					var before_pos: Vector3i = segment.coordinates_3D
					var parsed_position: Dictionary = PositionEdit.parse_vector3i(segment_update_data.get("coordinates_3d", null))
					var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(segment.cortical_ID, segment_update_data)
					if result.has_errored:
						failed_areas.append(segment.cortical_ID)
					else:
						_drop_sent(segment.cortical_ID, sent_layout)
						success_count += 1
						if bool(parsed_position.get("ok", false)):
							position_edit.add_cortical_3d(segment.cortical_ID, before_pos, parsed_position["value"])
				
				if len(failed_areas) > 0:
					var error_message = "Failed to update %d/%d isvi segments: %s" % [len(failed_areas), len(_isvi_all_segments), ", ".join(failed_areas)]
					BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Partial Update Failure", error_message))
				else:
					print("UI: Successfully updated all %d isvi segments" % success_count)
					_drop_sent(send_button.name, sent)
				_record_position_edit(position_edit)
				# Refresh UI from cache to show updated values
				_refresh_all_relevant()
				_sync_apply_button(send_button)
			else:
				# Normal single area update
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
					_drop_sent(send_button.name, {"unit_id": sent["unit_id"]})
				# Read after the unit update, which can give the area a new cortical ID
				var cortical_id = _cortical_area_refs[0].cortical_ID
				if send_button == _button_coding_send:
					remaining_update_data = _finalize_neuron_coding_update(remaining_update_data, _cortical_area_refs[0])
					if remaining_update_data.is_empty():
						send_button.disabled = false
						return
					var new_id = remaining_update_data.get("new_cortical_id", "")
					if new_id != "":
						print("BV [NEURAL-CODING]: Requesting ID update %s -> %s" % [cortical_id, new_id])
				if remaining_update_data.is_empty():
					_refresh_all_relevant()
					_sync_apply_button(send_button)
					return
				print("UI: Attempting to update cortical area '%s' with data: %s" % [cortical_id, remaining_update_data])
				var position_edit := _position_edit_from_shared_payload(_cortical_area_refs, remaining_update_data)
				var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(cortical_id, remaining_update_data)
				if result.has_errored:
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
					close_window()
				else:
					_record_position_edit(position_edit)
					print("✅ UI: Successfully updated cortical area '%s'" % cortical_id)
					print("🔵 UI: Refreshing UI from cache to show updated values...")
					# Refresh UI from cache to show updated values
					_drop_sent(send_button.name, sent)
					_refresh_all_relevant()
					_sync_apply_button(send_button)
					if len(_cortical_area_refs) > 0:
						print("🔵 UI: Refresh complete. Current visualization_voxel_granularity value: %s" % _cortical_area_refs[0].visualization_voxel_granularity)


func _position_edit_from_shared_payload(areas: Array, payload: Dictionary) -> PositionEdit:
	var edit := PositionEdit.new()
	edit.label = "Move"
	var parsed: Dictionary = PositionEdit.parse_vector3i(payload.get("coordinates_3d", null))
	if not bool(parsed.get("ok", false)):
		return edit
	var after_pos: Vector3i = parsed["value"]
	for area in areas:
		if area is AbstractCorticalArea:
			var cortical := area as AbstractCorticalArea
			edit.add_cortical_3d(cortical.cortical_ID, cortical.coordinates_3D, after_pos)
	return edit


func _record_position_edit(edit: PositionEdit) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.record_position_edit(edit)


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
	BV.WM.spawn_popup(popup)

func _confirm_unit_id_update(send_button: Button) -> void:
	_skip_unit_id_confirmation = true
	_send_update(send_button)
	_skip_unit_id_confirmation = false

func _send_unit_group_update(send_button: Button, update_data: Dictionary) -> bool:
	var area = _cortical_area_refs[0]
	var members = _get_unit_group_members(area)
	if members.is_empty():
		var message = "No unit group members were found for this unit. Unable to apply the Unit Index update."
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	print("UI: Attempting to update unit group (%d areas) with data: %s" % [members.size(), update_data])
	var result: FeagiRequestOutput = await FeagiCore.requests.change_unit_number(members, int(update_data["unit_id"]))
	if result.has_errored or not result.success:
		var error_details = result.decode_response_as_generic_error_code()
		var error_message = "Error Code: %s, Description: %s" % [error_details[0], error_details[1]]
		push_error("UI: Failed to update unit group. %s" % error_message)
		print("UI: Unit group update failed")
		print("UI: - Update data sent: %s" % update_data)
		print("UI: - Error details: %s" % error_message)
		print("UI: - Has timed out: %s" % result.has_timed_out)
		print("UI: - Failed requirement: %s" % result.failed_requirement)
		print("UI: - Failed requirement key: %s" % result.failed_requirement_key)
		var detailed_popup_message = "FEAGI was unable to update the unit group.\n\n%s\n\nCheck console for full details." % error_message
		if not result.has_errored:
			# FEAGI took the request but its records don't carry the number: there is no error to quote
			detailed_popup_message = "FEAGI was unable to update the unit group.\n\nCheck console for full details."
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup("Update Failed", detailed_popup_message, "OK", UPDATE_FAILED_POPUP_MIN_SIZE))
		return false
	print("✅ UI: Successfully updated unit group")
	_refresh_all_relevant()
	return true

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


func _enable_button(send_button: Button) -> void:
	if send_button == null:
		return
	send_button.disabled = false
	
	
## OVERRIDDEN from Window manager, to save previous position and collapsible states
func export_window_details() -> Dictionary:
	return {
		"position": position,
		"toggles": _get_expanded_sections()
	}

## OVERRIDDEN from Window manager, to load previous position and collapsible states
func import_window_details(previous_data: Dictionary) -> void:
	position = previous_data["position"]
	if "toggles" in previous_data.keys():
		_set_expanded_sections(previous_data["toggles"])

## Flexible method to return all collapsed sections in Cortical Properties
func _get_expanded_sections() -> Array[bool]:
	var output: Array[bool] = []
	for child in _window_internals.get_children():
		if child is VerticalCollapsibleHiding:
			output.append((child as VerticalCollapsibleHiding).is_open)
	return output

## Flexible method to set all collapsed sections in Cortical Properties
func _set_expanded_sections(expanded: Array[bool]) -> void:
	var collapsibles: Array[VerticalCollapsibleHiding] = []
	
	for child in _window_internals.get_children():
		if child is VerticalCollapsibleHiding:
			collapsibles.append((child as VerticalCollapsibleHiding))
	
	var masimum: int = len(collapsibles)
	if len(expanded) < masimum:
		masimum = len(expanded)
	
	for i: int in masimum:
		collapsibles[i].is_open = expanded[i]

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
	if _button_coding_send != null and _growing_cortical_update.has(_button_coding_send.name):
		return
	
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
	_growing_cortical_update[_button_coding_send.name] = update_data
	_button_coding_send.disabled = false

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
		_connect_control_to_update_button(_line_voxel_neuron_density, "cortical_neuron_per_vox_count", _button_summary_send)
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
		_region_button.text = "Multiple Selected"
		_line_cortical_ID.text = "Multiple Selected"
		if _line_unit_id != null:
			_line_unit_id.editable = false
			_line_unit_id.set_value_no_signal(0)
		if _line_subunit_id != null:
			_line_subunit_id.text = "Multiple Selected"
		_vector_position.editable = false # TODO show multiple values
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
		_vector_dimensions_spin.user_updated_vector.connect(_setup_bm_prevew.unbind(1))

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
	_update_control_with_value_from_areas(_line_neuron_count, "", "reported_neuron_count")
	if _line_neuron_count != null:
		_apply_neuron_count_display(_line_neuron_count.current_int)
	_update_control_with_value_from_areas(_line_incoming_synapse_count, "", "incoming_synapse_count")
	_update_control_with_value_from_areas(_line_outgoing_synapse_count, "", "outgoing_synapse_count")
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
	if _pending_io_preset == &"": # a picked but unsent role stays selected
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
		if not _holds_unsent_edit(_line_cortical_name):
			_line_cortical_name.set_value_from_text(_cortical_area_refs[0].friendly_name)
		_region_button.text = _cortical_area_refs[0].current_parent_region.friendly_name
		_line_cortical_ID.text = _cortical_area_refs[0].cortical_ID
		if _line_unit_code != null:
			if is_all_io:
				_line_unit_code.text = _cortical_area_refs[0].cortical_subtype
			else:
				_line_unit_code.text = "-"
		if _line_unit_id != null:
			if is_all_io and not _holds_unsent_edit(_line_unit_id):
				_line_unit_id.set_value_no_signal(_cortical_area_refs[0].unit_id)
		if _line_subunit_id != null:
			if is_all_io:
				_line_subunit_id.text = str(_cortical_area_refs[0].subunit_id)
		if not _holds_unsent_edit(_vector_position):
			_vector_position.current_vector = _cortical_area_refs[0].coordinates_3D
		if not _holds_unsent_edit(_vector_dimensions_spin):
			_vector_dimensions_spin.current_vector = _cortical_area_refs[0].dimensions_3D
		# Set visualization_voxel_granularity directly like position and dimensions
		if _vector_visualization_voxel_granularity != null and not _holds_unsent_edit(_vector_visualization_voxel_granularity):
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
	_refresh_memory_neuron_count_breakdown_async(area.cortical_ID, generation)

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
	var enabled := _pending_io_preset != &"" or _summary_section_has_pending_payload() or _typing_controls.values().has(_button_summary_send.name)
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
		_bind_control(_dropdown_mp_encoding, _button_memory_send, ["mp_learning_enabled", "mp_change_mode"])
		_dropdown_mp_encoding.option_changed.connect(_on_mp_encoding_changed)
	_connect_control_to_update_button(_line_memory_neuron_cap, "memory_neuron_cap", _button_memory_send)
	if _dropdown_ltm_eviction != null:
		_dropdown_ltm_eviction.options = CorticalPropertyMemoryParameters.LTM_EVICTION_LABEL_OPTIONS
		_bind_control(_dropdown_ltm_eviction, _button_memory_send, ["ltm_eviction"])
		_dropdown_ltm_eviction.option_changed.connect(_on_ltm_eviction_changed)
	
	_button_memory_send.pressed.connect(_send_update.bind(_button_memory_send))
	_init_temporal_depth_warning()
	_init_learning_row()

## Another temporal depth makes a memory area forget, so the window says so while the field differs
## from what is stored, and Apply then tells FEAGI to go ahead.
const _TEMPORAL_DEPTH_WARNING: String = "Changing Temporal Depth makes this area forget its memories."
var _temporal_depth_warning: Label

func _init_temporal_depth_warning() -> void:
	if _temporal_depth_warning != null or _line_temporal_depth == null:
		return
	var depth_row: Node = _line_temporal_depth.get_parent()
	_temporal_depth_warning = Label.new()
	_temporal_depth_warning.name = "TemporalDepthWarning"
	_temporal_depth_warning.text = _TEMPORAL_DEPTH_WARNING
	_temporal_depth_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_temporal_depth_warning.custom_minimum_size = Vector2(240, 0)
	_temporal_depth_warning.visible = false
	depth_row.get_parent().add_child(_temporal_depth_warning)
	depth_row.get_parent().move_child(_temporal_depth_warning, depth_row.get_index() + 1)
	_line_temporal_depth.text_changed.connect(func(text: String) -> void: _sync_temporal_depth_warning(text))
	_line_temporal_depth.int_confirmed.connect(func(value: int) -> void: _sync_temporal_depth_warning(str(value)))

func _sync_temporal_depth_warning(text: String) -> void:
	if _temporal_depth_warning != null:
		_temporal_depth_warning.visible = text.is_valid_int() and _differs_from_stored_temporal_depth(int(text))

func _differs_from_stored_temporal_depth(value: int) -> bool:
	for area in _cortical_area_refs:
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
	if _temporal_depth_warning != null:
		_temporal_depth_warning.visible = false
	if _holds_unsent_edit(_line_temporal_depth): # the kept edit still makes the area forget
		_sync_temporal_depth_warning(_line_temporal_depth.text)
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
	if _holds_unsent_edit(_line_Post_Synaptic_Potential):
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
		_line_Post_Synaptic_Potential.modulate = Color(0.62, 0.62, 0.62, 1.0)
	else:
		_line_Post_Synaptic_Potential.modulate = Color.WHITE
		if not _holds_unsent_edit(_line_Post_Synaptic_Potential):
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
		_line_Post_Synaptic_Potential.modulate = Color(0.62, 0.62, 0.62, 1.0)
	else:
		_line_Post_Synaptic_Potential.modulate = Color.WHITE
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
	render_activity_toggle.pressed.connect(_button_monitoring_send.set_disabled.bind(false))
	post_synaptic_toggle.pressed.connect(_button_monitoring_send.set_disabled.bind(false))
	membrane_toggle.pressed.connect(_button_monitoring_send.set_disabled.bind(false))
	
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

func _setup_connection_info(cortical_reference: AbstractCorticalArea) -> void:
	_clear_flat_rows(_scroll_recursive, _recursive_rows)
	_clear_flat_rows(_scroll_afferent, _afferent_rows)
	_clear_flat_rows(_scroll_efferent, _efferent_rows)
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

func _clear_flat_rows(container: VBoxContainer, rows_lookup: Dictionary) -> void:
	for child in container.get_children():
		child.queue_free()
	rows_lookup.clear()




#region DangerZone

@export var _section_dangerzone: VerticalCollapsibleHiding

func _user_pressed_delete_button() -> void:
	var genome_objects: Array[GenomeObject] = []
	genome_objects.assign(_cortical_area_refs)
	if not await BV.WM.spawn_confirm_deletion(genome_objects):
		return
	close_window()

func _user_pressed_reset_button() -> void:
	# Check if FeagiCore and requests are available
	if not FeagiCore or not FeagiCore.requests:
		print("UI: Cannot reset cortical areas - FeagiCore or requests not available")
		return
	BV.NOTIF.add_notification("Resetting cortical areas...")
	var result = await FeagiCore.requests.mass_reset_cortical_areas(_cortical_area_refs)
	if result.has_errored:
		BV.NOTIF.add_notification("Cortical reset failed")
	else:
		BV.NOTIF.add_notification("Cortical areas reset")
	close_window()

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
	_rml_leak_warning_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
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
		_rml_params_vbox.modulate = Color(0.55, 0.55, 0.55, 1.0)
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = false
		return
	_rml_toggle_enabled.disabled = false
	if _rml_toggle_enabled.button_pressed:
		_rml_params_vbox.modulate = Color(1, 1, 1, 1)
		for s in _rml_spin_list():
			if s != null and s is SpinBox:
				(s as SpinBox).editable = true
	else:
		_rml_params_vbox.modulate = Color(0.6, 0.6, 0.6, 1.0)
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
	if _rml_suppress_change_signals:
		return
	_on_rml_control_changed()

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
	_typing_controls[_rml_root] = _button_rml_apply.name
	if _rml_leak_range_invalid():
		_growing_cortical_update.erase(_button_rml_apply.name)
		_rml_set_leak_warning_visible(true)
		return
	_rml_set_leak_warning_visible(false)
	_growing_cortical_update[_button_rml_apply.name] = _rml_build_update_dict()
	_button_rml_apply.disabled = false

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
	if _typing_controls.has(_rml_root) or (_button_rml_apply != null and _growing_cortical_update.has(_button_rml_apply.name)):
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
