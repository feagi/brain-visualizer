extends BaseDraggableWindow
class_name AdvancedCorticalProperties
## Shows properties of various cortical areas and allows multi-editing

#TODO URGENT: Major missing feature -> per unit connection to cache for live cahce updates

# @cursor:critical-path - UI permission enforcement for CORE cortical areas
# Core areas: everything read-only/disabled except position and connections.

# region Window Global

@export var controls_to_hide_in_simple_mode: Array[Control] = [] #NOTE custom logic for sections, do not include those here
const WINDOW_NAME: StringName = "adv_cortical_properties"
## Its parts
@onready var summary: AreaSummary = $AreaSummary ## The Summary section: name, circuit, type, neuron and synapse counts, size and position.
@onready var role: AreaRole = $AreaRole ## Whether the area is an input or an output of its circuit.
@onready var coding: AreaCoding = $AreaCoding ## The Neuron Coding section: how an input or output turns values into firing.
@onready var firing: AreaFiring = $AreaFiring ## The Neuron Firing section: threshold, leak, refractory period and the like.
@onready var memory: AreaMemory = $AreaMemory ## The Memory section, with the switch that stops it learning.
@onready var psp: AreaPostSynaptic = $AreaPostSynaptic ## The Post Synaptic Potential section: what a firing neuron passes on.
@onready var monitoring: AreaMonitoring = $AreaMonitoring ## The Monitoring section.
@onready var connections: AreaConnections = $AreaConnections ## The Connections section: the areas this one is connected to.
@onready var danger: AreaDangerZone = $AreaDangerZone ## The Danger Zone section: delete, reset, and when an area may not be deleted.
@onready var homeostasis: AreaHomeostasis = $AreaHomeostasis ## The leak that follows how often the area fires.
@onready var vision: SegmentedVisionLayout = $SegmentedVisionLayout ## Keeps the nine areas of segmented vision together when one of them is moved or resized.
@onready var placement: PlacementPreview = $PlacementPreview ## Shows in the 3D views where the area will be while its size or position is edited.
@onready var modulators: AreaModulators = $AreaModulators ## The Modulations section: which modulators the area listens to.
@onready var locks: AreaLocks = $AreaLocks ## Which fields can't be edited, because of what kind of area it is or because a modulator needs them.
@onready var fields: AreaFields = $AreaFields ## Fills the fields with what the areas have, and notices when one is edited.
@onready var edits: AreaEdits = $AreaEdits ## Applies edits by itself shortly after they are made, and sends them to FEAGI.
@onready var unit_index: AreaUnitIndex = $AreaUnitIndex ## Changing the unit index of an input or output, which moves its whole group.

var cortical_area_refs: Array[AbstractCorticalArea]
var _content_scroll: ScrollContainer = null


func _ready():
	var count_timer := Timer.new() # memories come and go while the brain runs
	count_timer.wait_time = AreaSummary.MEMORY_COUNT_SECONDS
	count_timer.one_shot = true # the next one waits for FEAGI's answer
	count_timer.autostart = true
	count_timer.timeout.connect(func() -> void:
		if is_visible_in_tree():
			await summary.refresh_memory_neuron_count_breakdown_if_needed()
		count_timer.start())
	add_child(count_timer)
	super()
	_ensure_window_content_scroll_container()
	_window_internals.minimum_size_changed.connect(_refit, CONNECT_DEFERRED)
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


## It has a layout of its own in the right panel, see [method fit_to_dock].
func _init() -> void:
	docked = true
	_floating_position = Vector2.INF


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


## The theme for another interface size reaches the fields after the panel has its new place.
func _refit() -> void:
	if docked and is_inside_tree() and not is_equal_approx(scale.x, minf(BV.UI.workspace.dock_rect(Workspace.SIDE.RIGHT).size.x / _content_width(), 1.0)):
		fit_to_dock()


func _delay_shrink_window() -> void:
	fit_to_dock()


func are_all_io_areas() -> bool:
	if cortical_area_refs == null or cortical_area_refs.is_empty():
		return false
	for area in cortical_area_refs:
		if area.cortical_type not in [
			AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
			AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
		]:
			return false
	return true


## True when every selected area is a memory cortical area (for memory-specific neuron firing UI).
func are_all_selected_memory_areas() -> bool:
	if cortical_area_refs == null or cortical_area_refs.is_empty():
		return false
	for area in cortical_area_refs:
		if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
			return false
	return true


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
	cortical_area_refs = cortical_area_references
	_start_at_usual_size()
	
	# Some sections are only in single cortical area mode
	if len(cortical_area_references) == 1:
		connections.section_connections.visible = true
		_window_internals.move_child(connections.section_connections, summary.section_summary.get_index() + 1)
		connections.setup_connection_info(cortical_area_references[0])
		if not cortical_area_references[0] is MemoryCorticalArea:
			_add_neuron_picker(cortical_area_references[0])
		connections.limit_connection_list()
	else:
		connections.section_connections.visible = false
	
	# init sections (that are relevant given the selected)
	summary.init_summary()
	monitoring.init_monitoring()
	if are_all_io_areas():
		coding.init_neuron_coding()
		if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(cortical_area_refs, "has_neuron_firing_parameters"):
			firing.init_firing_parameters()
		else:
			firing.section_firing_parameters.visible = false
	else:
		if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(cortical_area_refs, "has_neuron_firing_parameters"):
			firing.init_firing_parameters()
		else:
			firing.section_firing_parameters.visible = false
		coding.section_neuron_coding.visible = false
	if AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(cortical_area_refs, "has_memory_parameters"):
		memory.init_memory()
		memory.memory_section_enabled = true
	else:
		memory.section_memory.visible = false
	if true: # currently, all cortical areas have this
		psp.init_psp()
	modulators.ensure_modulations_section()
	homeostasis.ensure_rate_modulated_leak_section()
	danger.ensure_reset_weights_row()
	edits.setup_applying()
	
	refresh_all_relevant()
	locks.apply_type_based_ui_restrictions()
	firing.apply_memory_firing_parameter_rows_visibility()
	
	# Request the newest state from feagi, and dont continue until then
	# Only if FeagiCore is ready and network components are initialized
	if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi() and FeagiCore.network and FeagiCore.network.http_API and FeagiCore.network.http_API.address_list:
		await FeagiCore.requests.areas.get_cortical_areas(cortical_area_refs, true, false)
	else:
		print("UI: Advanced Cortical Properties - Skipping FEAGI update request as network is not ready")
	
	# refresh all relevant sections again (detect ISVI before refresh so segment vs per-device UI is correct)
	if len(cortical_area_refs) == 1:
		vision.detect_and_setup_isvi_segment()
	refresh_all_relevant()
	locks.apply_type_based_ui_restrictions()
	firing.apply_memory_firing_parameter_rows_visibility()
	
	# If it's isvi, fetch details for all other vision segments
	if len(cortical_area_refs) == 1:
		if vision.is_isvi_segment:
			
			# Collect all vision segments, by the unit kind on their records
			var all_vision_segments: Array[AbstractCorticalArea] = []
			var all_cortical_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
			for cortical_area in all_cortical_areas:
				if cortical_area.normalized_subtype() == "isvi":
					all_vision_segments.append(cortical_area)
			
			
			# Fetch details for all vision segments
			if FeagiCore and FeagiCore.requests and FeagiCore.can_interact_with_feagi():
				await FeagiCore.requests.areas.get_cortical_areas(all_vision_segments, true, false)
				
				# Now re-detect with all the fresh data
				vision.detect_and_setup_isvi_segment()
				
			
			# Connect signals and init previews
			if vision.is_isvi_segment and len(vision.isvi_all_segments) > 0:
				vision.connect_isvi_layout_signals()
				vision.init_isvi_previews()
	
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if not FeagiCore.feagi_local_cache.agent_capabilities_updated.is_connected(danger.on_agent_capabilities_updated_for_delete_guard):
			FeagiCore.feagi_local_cache.agent_capabilities_updated.connect(danger.on_agent_capabilities_updated_for_delete_guard)
	danger.apply_agent_device_registration_delete_guard()
	danger.reload_registrations_for_delete_guard()
	
	for area in cortical_area_refs:
		for changed: Signal in [area.coordinates_3D_updated, area.dimensions_3D_updated, area.friendly_name_updated]:
			if not changed.is_connected(refresh_soon):
				changed.connect(refresh_soon)
		if not area.parent_region_updated.is_connected(_on_moved_to_circuit):
			area.parent_region_updated.connect(_on_moved_to_circuit)
		for wired: Signal in [area.afferent_input_cortical_area_added, area.afferent_input_cortical_area_removed, area.efferent_input_cortical_area_added,
				area.efferent_input_cortical_area_removed, area.recursive_cortical_area_added, area.recursive_cortical_area_removed]:
			if not wired.is_connected(connections.on_connection_changed):
				wired.connect(connections.on_connection_changed)
	var rules_changed := FeagiCore.feagi_local_cache.mapping_data.mapping_updated
	if not rules_changed.is_connected(connections.on_rules_changed):
		rules_changed.connect(connections.on_rules_changed)
	var updated := FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mass_updated
	if not updated.is_connected(_on_any_area_updated):
		updated.connect(_on_any_area_updated)


func _on_moved_to_circuit(_old: BrainRegion, _new: BrainRegion) -> void:
	refresh_soon()


func _on_any_area_updated(area: AbstractCorticalArea) -> void:
	if area in cortical_area_refs:
		refresh_soon()


static var _sized_for: Array[StringName] = [] ## The areas the panel had its size for


## A panel made larger for one area does not stay so for the next.
func _start_at_usual_size() -> void:
	var ids: Array[StringName] = []
	for area in cortical_area_refs:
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
	BV.UI.workspace.reset_width(Workspace.SIDE.RIGHT, ceilf(_content_width() / BV.UI.theming.loaded_theme_scale.x))
	fit_to_dock()


func _content_width() -> float:
	var around: float = _window_panel.get_combined_minimum_size().x - _content_scroll.get_combined_minimum_size().x \
			+ _content_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	return _window_internals.get_combined_minimum_size().x + around


## A section that was opened may need more room than the panel has.
func _make_room() -> void:
	if docked and is_inside_tree() and _content_width() > size.x + 1.0:
		_take_usual_width()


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
	field.release_focus() # Escape first leaves the field, and only then the area
	return true


## The window goes at once. What was just entered is still sent, and only then is it freed.
func leave() -> void:
	if edits.leaving:
		return
	edits.leaving = true
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	if is_instance_valid(unit_index.unit_id_question) and not unit_index.unit_id_question.is_queued_for_deletion():
		unit_index.unit_id_question.close_window()
	while modulators.is_sending_modulators: # the rest of several areas would not get the change
		await get_tree().process_frame
	await edits.apply_now()
	queue_free()


var _refresh_queued: bool = false


## Something else changed these areas: an undo, a drag in the 3D view, a rename in the explorer.
func refresh_soon(_what: Variant = null) -> void:
	if _refresh_queued or edits.leaving:
		return
	_refresh_queued = true
	(func() -> void:
		_refresh_queued = false
		if is_inside_tree() and not is_queued_for_deletion() and not edits.is_being_edited() and cortical_area_refs.all(func(area: Variant) -> bool: return is_instance_valid(area) and area.current_parent_region != null):
			refresh_all_relevant()).call_deferred()


func close_window() -> void:
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if FeagiCore.feagi_local_cache.agent_capabilities_updated.is_connected(danger.on_agent_capabilities_updated_for_delete_guard):
			FeagiCore.feagi_local_cache.agent_capabilities_updated.disconnect(danger.on_agent_capabilities_updated_for_delete_guard)
	super()
	BV.UI.selection_system.remove_override_usecase(SelectionSystem.OVERRIDE_USECASE.CORTICAL_PROPERTIES)
	placement.clear_aux_previews()
	# Cleanup isvi segment previews
	for preview in vision.isvi_segment_previews.values():
		if preview != null:
			preview.queue_free()
	vision.isvi_segment_previews.clear()


func refresh_all_relevant() -> void:
	# A section with unsent edits keeps showing them, so Apply in one section never discards another's.
	if not edits.has_unsent_edits(summary.button_summary_send):
		summary.refresh_from_cache_summary() # all cortical areas have these
	monitoring.refresh_from_cache_monitoring()
	
	if are_all_io_areas() and not edits.has_unsent_edits(coding.button_coding_send):
		coding.refresh_from_cache_neuron_coding()
	if not edits.has_unsent_edits(firing.button_firing_send) and AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(cortical_area_refs, "has_neuron_firing_parameters"):
		firing.refresh_from_cache_firing_parameters()
	if not edits.has_unsent_edits(memory.button_memory_send) and AbstractCorticalArea.boolean_property_of_all_cortical_areas_are_true(cortical_area_refs, "has_memory_parameters"):
		memory.refresh_from_cache_memory()
	if not edits.has_unsent_edits(psp.button_pspp_send): # currently, all cortical areas have this
		psp.refresh_from_cache_psp()
	if not edits.has_unsent_edits(homeostasis.button_rml_apply) and not homeostasis.has_refused_leak_edit:
		homeostasis.refresh_from_cache_rate_modulated_leak()
	
	# Ensure per-type UI permissions are re-applied after refresh (some refresh methods
	# adjust editability based on internal toggles, e.g. PSP).
	locks.apply_type_based_ui_restrictions()
	danger.apply_agent_device_registration_delete_guard()


## Edits apply by themselves, also when the window closes. A temporal depth is the exception: it waits for its Apply,
## so closing would lose it.
func has_unsaved_changes() -> bool:
	if edits.leaving or memory.button_memory_send == null:
		return false
	if memory.forgetting_accepted or memory.forgetting_under_way: # applied: discarding would not stop it
		return false
	return edits.growing_cortical_update.get(memory.button_memory_send.name, {}).has("temporal_depth")


func _on_keep_editing() -> void:
	if not docked:
		return
	BV.UI.selection_system.clear_all_highlighted()
	for area in cortical_area_refs:
		BV.UI.selection_system.add_to_highlighted(area)


func shows_areas(cortical_areas: Array[AbstractCorticalArea]) -> bool:
	if cortical_areas.size() != cortical_area_refs.size():
		return false
	for area in cortical_areas:
		if area not in cortical_area_refs:
			return false
	return true


func _add_neuron_picker(area: AbstractCorticalArea) -> void:
	var section := NeuronPicker.build(area)
	section.add_theme_stylebox_override("panel", danger.section_dangerzone.get_theme_stylebox("panel"))
	_window_internals.add_child(section)
	_window_internals.move_child(section, 0)
	# The size decides what the grid shows, so it stands above it. Memory areas and several areas have no grid: theirs stays in the summary.
	summary.move_size_fields(section.find_child("NeuronPicker", true, false))


#NOTE custom logic for sections
func _toggle_visiblity_based_on_advanced_mode(is_advanced_options_visible: bool) -> void:
	for control in controls_to_hide_in_simple_mode:
		control.visible = is_advanced_options_visible
	if memory.memory_section_enabled:
		memory.section_memory.visible = is_advanced_options_visible
	# Hidden by product/UI request.
	monitoring.section_cortical_area_monitoring.visible = false
	firing.apply_memory_firing_parameter_rows_visibility()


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




func _escape_clears_selection() -> bool:
	return true
