extends BaseDraggableWindow
class_name WindowQuickConnect

const WINDOW_NAME: StringName = "quick_connect"
const DestinationPick = preload("res://BrainVisualizer/UI/Windows/QuickConnect/QuickConnectDestinationPick.gd")
const ScenePick = preload("res://BrainVisualizer/UI/Windows/SelectGenomeObject/CorticalExplorerScenePick.gd")

# Ordinals match QuickConnectDestinationPick.STEP.
enum POSSIBLE_STATES {
	SOURCE,
	DESTINATION,
	MORPHOLOGY,
	EDIT_MORPHOLOGY,
	IDLE
}


#@export var style_incomplete: StyleBoxFlat
#@export var style_waiting: StyleBoxFlat
#@export var style_complete: StyleBoxFlat

var current_state: POSSIBLE_STATES:
	get: return _current_state
	set(v):
		_update_current_state(v)

var _step1_panel: PanelContainer
var _step2_panel: PanelContainer
var _step3_panel: PanelContainer
var _step1_button: TextureButton
var _step2_button: TextureButton
var _step3_button: TextureButton
var _step1_label: Label
var _step2_label: Label
var _step3_label: Label
var _step3_scroll: MorphologyScroll
var _step3_morphology_container: PanelContainer
var _step3_morphology_view: UIMorphologyDefinition
var _step3_morphology_details: MorphologyGenericDetails
var _step4_button: Button
var _advanced_mapping: QuickConnectAdvancedMapping

# Horizontal icon shortcut bar for Core (system) morphologies
var _core_bar_label: Label
var _core_bar: ScrollContainer
var _core_icons: HBoxContainer
var _core_icon_buttons: Array[TextureButton] = []
var _selected_core_icon_button: TextureButton = null

var _current_state: POSSIBLE_STATES = POSSIBLE_STATES.IDLE
var _finished_selecting: bool = false

var _source: AbstractCorticalArea = null
var _destination: AbstractCorticalArea = null
var _destination_classifier: GenomeClassifier = null
var _destinations: Array[AbstractCorticalArea] = []
## Brain monitor whose quick-connect end is locked onto the classifier stamp.
var _qc_stuck_bm: UI_BrainMonitor_3DScene = null
var _selected_morphology: BaseMorphology = null
## True when an interconnect source maps into memory. That pair has one rule, so the morphology editor stays closed.
var _memory_rule_locked: bool = false

func _ready() -> void:
	super()
	_step1_panel = _window_internals.get_node("step1")
	_step2_panel = _window_internals.get_node("step2")
	_step3_panel = _window_internals.get_node("step3")
	_step1_button = _window_internals.get_node("step1/step1/TextureButton")
	_step2_button = _window_internals.get_node("step2/step2/TextureButton")
	_step3_button = _window_internals.get_node("step3/step3/TextureButton")
	_step1_label = _window_internals.get_node("step1/step1/Label")
	_step2_label = _window_internals.get_node("step2/step2/Label")
	_step3_label = _window_internals.get_node("step3/step3/Label")
	_step3_morphology_container = _window_internals.get_node("MorphologyInfoContainer")
	_step3_scroll = _window_internals.get_node("MorphologyInfoContainer/MorphologyInfo/MorphologyScroll")
	_step3_morphology_view = _window_internals.get_node("MorphologyInfoContainer/MorphologyInfo/SmartMorphologyView")
	_step3_morphology_details = _window_internals.get_node("MorphologyInfoContainer/MorphologyInfo/MorphologyGenericDetails")
	# "Current Usage" takes the width that is left, or the window is wider than the view
	_step3_morphology_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(_step3_morphology_details.get_node("UsageAndImage/VBoxContainer") as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(_step3_morphology_details.get_node("UsageAndImage/VBoxContainer/Usage") as Control).custom_minimum_size.x = 150.0
	_step4_button = _window_internals.get_node("Establish")
	_advanced_mapping = _window_internals.get_node("QuickConnectAdvancedMapping")
	if not _advanced_mapping.layout_changed.is_connected(shrink_window):
		_advanced_mapping.layout_changed.connect(shrink_window)
	_core_bar_label = _window_internals.get_node_or_null("CoreConnectivityRulesLabel")
	_core_bar = _window_internals.get_node("CoreMorphologiesBar")
	_core_icons = _window_internals.get_node("CoreMorphologiesBar/Icons")
	
	# Guard against duplicate connections if this window is re-instantiated or _ready runs more than once.
	if not _step3_scroll.morphology_selected.is_connected(_set_morphology):
		_step3_scroll.morphology_selected.connect(_set_morphology)
	# Update icon bar reactively when morphologies change (e.g., when 'class' becomes 'core')
	if not FeagiCore.feagi_local_cache.morphologies.morphology_updated.is_connected(_on_morphology_cache_changed):
		FeagiCore.feagi_local_cache.morphologies.morphology_updated.connect(_on_morphology_cache_changed)
	if not FeagiCore.feagi_local_cache.morphologies.morphology_added.is_connected(_on_morphology_cache_changed):
		FeagiCore.feagi_local_cache.morphologies.morphology_added.connect(_on_morphology_cache_changed)
	if not FeagiCore.feagi_local_cache.morphologies.morphology_renamed.is_connected(_on_morphology_renamed_for_cache):
		FeagiCore.feagi_local_cache.morphologies.morphology_renamed.connect(_on_morphology_renamed_for_cache)
	
	BV.UI.selection_system.add_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT)
	if not BV.UI.selection_system.objects_selection_event_called.is_connected(_on_user_selection):
		BV.UI.selection_system.objects_selection_event_called.connect(_on_user_selection)
		BV.UI.undo.stepped.connect(_on_undo_or_redo)
	
	
	_step1_panel.theme_type_variation = "PanelContainer_QC_incomplete"
	_step2_panel.theme_type_variation = "PanelContainer_QC_incomplete"
	_step3_panel.theme_type_variation = "PanelContainer_QC_incomplete"
	current_state = POSSIBLE_STATES.SOURCE
	# Handle ESC to cancel
	set_process_unhandled_key_input(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.echo:
			return
		if key.pressed:
			if key.keycode == KEY_ESCAPE:
				close_window()
			elif (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER):
				# Enter acts as clicking Establish when enabled
				if _step4_button != null and !_step4_button.disabled:
					establish_connection_button()
			return
		# On Ctrl release, finalize multi-destination picking and move to rule selection.
		if _is_ctrl_key(key.keycode) and _current_state == POSSIBLE_STATES.DESTINATION and not _destinations.is_empty():
			_step3_panel.visible = true
			_setting_morphology()

func _footer() -> Control:
	return _step4_button


func setup(cortical_source_if_picked: AbstractCorticalArea) -> void:
	_setup_base_window(WINDOW_NAME)
	if cortical_source_if_picked != null:
		_set_source(cortical_source_if_picked)

func _on_user_selection(objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT, _override_usecases: Array[SelectionSystem.OVERRIDE_USECASE]) -> void:
	# Cortical Area Explorer is the picker while it is open. The click checks that area there.
	if _cortical_explorer_owns_mouse_pick():
		return
	match _current_state:
		POSSIBLE_STATES.SOURCE:
			if len(objects) != 1:
				return
			if objects[0] is BrainRegion:
				return
			var cortical_area: AbstractCorticalArea = objects[0] as AbstractCorticalArea
			_set_source(cortical_area)
		POSSIBLE_STATES.DESTINATION, POSSIBLE_STATES.MORPHOLOGY, POSSIBLE_STATES.IDLE:
			# Mouse clicks choose the destination. While Cortical Area Explorer is open, the click is checked there instead.
			if not DestinationPick.accepts_mouse_destination_click(_current_state):
				return
			var picked_classifier: GenomeClassifier = GenomeClassifier.destination_classifier_from_selection(objects, _is_ctrl_modifier_held())
			if picked_classifier == null and not _is_ctrl_modifier_held() and objects.size() == 1:
				picked_classifier = _classifier_for_mapping_destination(objects[0])
			if picked_classifier != null:
				_set_classifier_destination(picked_classifier)
				return
			if _is_ctrl_modifier_held() or len(objects) != 1:
				_sync_destinations_from_selected_objects(objects)
				return
			if len(objects) != 1:
				return
			if objects[0] is BrainRegion:
				return
			if not (objects[0] is AbstractCorticalArea):
				return
			_destination_classifier = null
			var cortical_area: AbstractCorticalArea = objects[0] as AbstractCorticalArea
			_toggle_destination(cortical_area)
		_:
			return

var _is_establishing: bool = false


func establish_connection_button() -> void:
	if _is_establishing:
		return
	_is_establishing = true
	FeagiCore.requests.changes.begin("", self) # one step of undo, however many requests it takes
	await _establish_connection_button_in_one_step()
	FeagiCore.requests.changes.end(self)
	_is_establishing = false


func _establish_connection_button_in_one_step() -> void:
	if _source == null:
		return
	if _destination_classifier != null:
		if _selected_morphology == null:
			return
		var field_result: FeagiRequestOutput = await FeagiCore.requests.classifiers.map_classifier_input(
			_destination_classifier,
			_source,
			_selected_morphology.name,
			false # the window says it below
		)
		if field_result == null or not field_result.success:
			_notify_classifier_mapping_failed(field_result)
			return
		close_window()
		return
	if _selected_morphology == null:
		return
	if _destinations.is_empty():
		return
	# Await each mapping so its popups and update_region_designated_io complete before
	# the next call. Without await, the first await inside set_mappings_between_corticals would yield
	# and this function would hit close_window() immediately — breaking confirm/cancel and causing 500s.
	if _destinations.size() > 1:
		FeagiCore.requests.changes.name_step("connections from %s to %d areas" % [_source.friendly_name, _destinations.size()])
	var use_advanced: bool = _advanced_mapping != null and _advanced_mapping.visible and _advanced_mapping.is_advanced_enabled()
	for destination_area in _destinations.duplicate():
		if destination_area == null:
			continue
		var out: FeagiRequestOutput
		if use_advanced:
			var mapping: SingleMappingDefinition = _advanced_mapping.export_mapping(_selected_morphology)
			if mapping == null:
				return
			out = await FeagiCore.requests.mappings.append_mapping_between_corticals(
				_source,
				destination_area,
				mapping,
				false # the window says it below
			)
		else:
			out = await FeagiCore.requests.mappings.append_default_mapping_between_corticals(
				_source,
				destination_area,
				_selected_morphology,
				false
			)
		if not out.success:
			var message: String = FeagiCore.requests.mappings.describe_unsaved_connection(out)
			if message != "":
				BV.NOTIF.add_notification(message)
			return
		_destinations.erase(destination_area) # done, also when a later one fails and this is pressed again
	close_window()

# State Machine
func _update_current_state(new_state: POSSIBLE_STATES) -> void:
	match new_state:
		POSSIBLE_STATES.SOURCE:
			_toggle_add_buttons(false)
			_step4_button.disabled = true
			_set_core_bar_visibility(false)
			_setting_source()

		POSSIBLE_STATES.DESTINATION:
			_toggle_add_buttons(true)
			_step4_button.disabled = true
			_set_core_bar_visibility(false)
			_setting_destination()

		POSSIBLE_STATES.MORPHOLOGY:
			_toggle_add_buttons(false)
			_step4_button.disabled = true
			_set_core_bar_visibility(true)
			_setting_morphology()
		POSSIBLE_STATES.EDIT_MORPHOLOGY:
			_step3_morphology_container.visible = !_step3_morphology_container.visible
			shrink_window()
		POSSIBLE_STATES.IDLE:
			_toggle_add_buttons(true)
			_step4_button.disabled = false
			# Classifier and locked episodic memory have one rule. The icon bar and morphology editor cover Establish.
			if _destination_classifier != null or _memory_rule_locked:
				if _memory_rule_locked:
					_step3_button.visible = false
				_step3_morphology_container.visible = false
				_set_core_bar_visibility(false)
			else:
				# Keep the core morphology icon bar visible so user can reselect
				var destination_is_memory: bool = (_destination != null and _destination.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
				var source_is_memory: bool = (_source != null and _source.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
				var allow_memory_choice: bool = destination_is_memory and source_is_memory
				_set_core_bar_visibility((not destination_is_memory) or allow_memory_choice)
		_:
			push_error("UI: WINDOWS: WindowQuickConnect in unknown state!")
	
	_current_state = new_state
	_sync_advanced_mapping()



func _setting_source() -> void:
	_memory_rule_locked = false
	_source = null
	_step1_label.text = " Please Select A Source Area..."
	_step1_panel.theme_type_variation = "PanelContainer_QC_waiting"

func _setting_destination() -> void:
	_memory_rule_locked = false
	_clear_destination_highlights()
	_destination = null
	_destination_classifier = null
	_destinations.clear()
	_step2_label.text = " Click destination target(s), or use the pencil to choose from all circuits."
	_step2_panel.theme_type_variation = "PanelContainer_QC_waiting"
	_step4_button.disabled = true
	_release_quick_connect_stick()
	_start_line()


## The line goes from the source to the mouse while the destination is picked.
func _start_line() -> void:
	# Use the monitor the user is in. The root scene also contains the area and must not draw a second line.
	if _source != null:
		var bm: UI_BrainMonitor_3DScene = _quick_connect_scene_for(_source)
		_stop_quick_connect_guides_outside(bm)
		if bm != null and bm.quick_connect.has_method("start_quick_connect_guide"):
			bm.quick_connect.start_quick_connect_guide(_source)
			# Remember which BM started the guide; used to draw split-screen bridges later
			BV.UI.qc_guide_source_bm = bm

## Interconnect areas are stored as custom cortical areas. The interconnect enum is the same product type.
func _is_interconnect_area(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.INTERCONNECT

## Interconnect into memory qualifies for episodic_memory only. Show that single rule, same as a classifier destination.
func _is_locked_episodic_memory_connection() -> bool:
	if not _is_interconnect_area(_source) or _destination == null:
		return false
	if _destination.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return false
	for area in _destinations:
		if area != null and area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
			return false
	return true

## Other non-memory sources into memory may use episodic_memory or episodic_scan, so the picker stays open.
func _memory_destination_keeps_rule_picker() -> bool:
	if _source == null or _destination == null:
		return false
	var destination_is_memory: bool = _destination.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY
	var source_is_memory: bool = _source.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY
	return destination_is_memory and not source_is_memory

## One-line connectivity step. Does not open the morphology list, icon bar, or editor.
func _apply_locked_episodic_memory_rule() -> void:
	_memory_rule_locked = true
	_step3_panel.visible = true
	_step3_morphology_container.visible = false
	_set_core_bar_visibility(false)
	var locked_morph: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.try_get_morphology_object(&"episodic_memory")
	if locked_morph == null:
		var mapping_defaults: MappingRestrictionDefault = MappingRestrictionsAPI.get_defaults_between_cortical_areas(_source, _destination)
		if mapping_defaults != null:
			locked_morph = mapping_defaults.try_get_default_morphology()
	if locked_morph == null:
		push_warning("WindowQuickConnect: episodic_memory not in morphology cache yet; cannot enable Establish until it loads.")
		_selected_morphology = null
		_step3_label.text = " Connectivity Rule: Episodic Memory (loading...)"
		_step3_panel.theme_type_variation = "PanelContainer_QC_waiting"
		_step4_button.disabled = true
		shrink_window()
		return
	_selected_morphology = locked_morph
	_step3_label.text = " Connectivity Rule: Episodic Memory"
	_step3_panel.theme_type_variation = "PanelContainer_QC_Complete"
	_finished_selecting = true
	_step4_button.disabled = false
	current_state = POSSIBLE_STATES.IDLE
	shrink_window()

func _setting_morphology() -> void:
	_hold_lines(false)
	if _destination_classifier != null:
		_show_classifier_input_rules()
		return
	if _destinations.size() <= 1:
		var classifier_destination: GenomeClassifier = _classifier_for_mapping_destination(_destination)
		if classifier_destination != null:
			_set_classifier_destination(classifier_destination)
			return
	if _is_locked_episodic_memory_connection():
		_apply_locked_episodic_memory_rule()
		return
	_memory_rule_locked = false
	var mapping_defaults: MappingRestrictionDefault = MappingRestrictionsAPI.get_defaults_between_cortical_areas(_source, _destination)
	var destination_is_memory: bool = (_destination != null and _destination.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
	var source_is_memory: bool = (_source != null and _source.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
	var allow_memory_choice: bool = destination_is_memory and source_is_memory
	var kept: BaseMorphology = _selected_morphology # chosen before another destination was added
	_selected_morphology = null
	_step3_label.text = " Please Select a Connectivity Rule..."
	_step3_panel.theme_type_variation = "PanelContainer_QC_waiting"
	
	# ✅ CRITICAL FIX: Make the morphology container visible so the list appears
	_step3_morphology_container.visible = (not destination_is_memory) or allow_memory_choice
	# Show and (re)populate the Core Morphologies icon bar
	_set_core_bar_visibility((not destination_is_memory) or allow_memory_choice)
	
	# Get restrictions with proper null checking
	var restrictions = MappingRestrictionsAPI.get_restrictions_between_cortical_areas(_source, _destination)
	if restrictions != null and restrictions.has_restricted_morphologies():
		# Use restricted morphologies
		_step3_scroll.set_morphologies(restrictions.get_morphologies_restricted_to())
		if restrictions.get_morphologies_restricted_to().is_empty():
			_step3_label.text = " This brain has no rule for this: %s" % ", ".join(restrictions.restricted_to_morphology_of_names)
	else:
		# No restrictions - populate with all available morphologies from cache
		_step3_scroll.repopulate_from_cache()
	# Populate core morph icon shortcuts (respecting restrictions if any)
	_populate_core_morphology_icons(restrictions)
	
	# Non-interconnect into memory: episodic_memory or episodic_scan. Keep the picker visible.
	if _memory_destination_keeps_rule_picker():
		_step3_morphology_container.visible = true
		_set_core_bar_visibility(true)
		var locked_morph: BaseMorphology = null
		if mapping_defaults != null:
			locked_morph = mapping_defaults.try_get_default_morphology()
		if locked_morph == null:
			locked_morph = FeagiCore.feagi_local_cache.morphologies.try_get_morphology_object(&"episodic_memory")
		if locked_morph != null:
			_step3_scroll.select_morphology(locked_morph)
		else:
			push_warning("WindowQuickConnect: episodic_memory not in morphology cache yet; cannot enable Establish until it loads.")
			_step3_label.text = " Connectivity rule: Episodic memory (loading...)"
			_step3_panel.theme_type_variation = "PanelContainer_QC_waiting"
			_step4_button.disabled = true
	else:
		# Auto-select default morphology if available
		var default_morphology: BaseMorphology = mapping_defaults.try_get_default_morphology() if mapping_defaults != null else null
		if kept != null and (restrictions == null or not restrictions.has_restricted_morphologies() or kept in restrictions.get_morphologies_restricted_to()):
			_step3_scroll.select_morphology(kept)
			_set_morphology(kept) # the list only marks it
		elif default_morphology != null:
			_step3_scroll.select_morphology(default_morphology)

## Repopulate icons when cache updates, only if we're in morphology selection view
func _on_morphology_renamed_for_cache(_old_name: StringName, m: BaseMorphology) -> void:
	_on_morphology_cache_changed(m)

func _on_morphology_cache_changed(_m: BaseMorphology) -> void:
	if _current_state != POSSIBLE_STATES.MORPHOLOGY:
		return
	if _destination_classifier != null:
		_show_classifier_input_rules()
		return
	var restrictions = MappingRestrictionsAPI.get_restrictions_between_cortical_areas(_source, _destination)
	_populate_core_morphology_icons(restrictions)

## True when Quick Connect should offer PSP, inhibitory, delay, and plasticity.
## Episodic Memory and classifier destinations keep the default mapping parameters.
static func shows_advanced_mapping(morphology: BaseMorphology, classifier_destination: bool) -> bool:
	if classifier_destination or morphology == null:
		return false
	return morphology.name != &"episodic_memory"


## Shows the compact parameter form only after a connectivity rule is chosen.
func _sync_advanced_mapping() -> void:
	if _advanced_mapping == null:
		return
	var show: bool = _current_state == POSSIBLE_STATES.IDLE and shows_advanced_mapping(_selected_morphology, _destination_classifier != null)
	var was_visible: bool = _advanced_mapping.visible
	_advanced_mapping.visible = show
	if show:
		_advanced_mapping.load_for_morphology(_selected_morphology)
		var restrictions: MappingRestrictionCorticalMorphology = MappingRestrictionsAPI.get_restrictions_between_cortical_areas(_source, _destination)
		_advanced_mapping.apply_restrictions(restrictions)
	if was_visible != show:
		shrink_window()


func _set_core_bar_visibility(visible: bool) -> void:
	_core_bar.visible = visible
	if _core_bar_label != null:
		_core_bar_label.visible = visible

## Priority order for core morphologies (user-defined), as BuiltInRules.key_of() gives their names
const CORE_MORPHOLOGY_PRIORITY = [
	"projector",
	"block_to_block",
	"lateral_+x",
	"lateral_-x",
	"lateral_+y",
	"lateral_-y",
	"lateral_+z",
	"lateral_-z",
	"last_to_first",
	"projector_xy",
	"projector_yz",
	"projector_xz",
	# Rest will be sorted alphabetically
]

const CORE_ICON_NORMAL_MODULATE := Color(1, 1, 1, 1)
const CORE_ICON_HOVER_MODULATE := Color(1.12, 1.12, 1.12, 1)
const CORE_ICON_SELECTED_MODULATE := Color(1.2, 1.2, 1.2, 1)

## Populates the horizontal icon bar with only CORE (system) morphologies.
## If restrictions are provided, the set is intersected with allowed names and excludes disallowed ones.
func _populate_core_morphology_icons(restrictions: MappingRestrictionCorticalMorphology = null) -> void:
	# Clear previous icons
	for child in _core_icons.get_children():
		child.queue_free()
	_core_icon_buttons.clear()
	_selected_core_icon_button = null

	# Determine allowed names if restricted
	var allowed_names: Array[StringName] = []
	var disallowed_names: Array[StringName] = []
	if restrictions != null:
		if restrictions.has_restricted_morphologies():
			allowed_names = restrictions.restricted_to_morphology_of_names.duplicate()
		if restrictions.has_disallowed_morphologies():
			disallowed_names = restrictions.disallowed_morphology_names.duplicate()

	# Debug logging
	var destination_is_memory: bool = (_destination != null and _destination.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)

	# Get and sort core morphologies by priority
	var morphology_names = FeagiCore.feagi_local_cache.morphologies.available_morphologies.keys()
	var sorted_names = _sort_morphologies_by_priority(morphology_names)
	
	# Iterate sorted morphologies and add CORE ones with valid icons
	var total_core_seen: int = 0
	var total_core_after_filter: int = 0
	var total_icons_added: int = 0
	for morphology_name in sorted_names:
		var morphology: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name]
		if morphology.internal_class != BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CORE:
			continue
		total_core_seen += 1
		# Exclude episodic_memory morphology if destination is not a memory area
		if not destination_is_memory and String(morphology_name).to_lower() in ["episodic_memory", "episodic_scan"]:
			continue
		if len(allowed_names) > 0 and morphology_name not in allowed_names:
			continue
		if len(disallowed_names) > 0 and morphology_name in disallowed_names:
			continue
		total_core_after_filter += 1
		var icon_widget: Control = _create_icon_widget_for_morphology(morphology_name, morphology)
		if icon_widget != null:
			_core_icons.add_child(icon_widget)
			total_icons_added += 1
	_mark_card_of_rule()


## Creates an icon+label widget (VBoxContainer) for a morphology.
## Uses morphology ID (cache key / name string) to match icon filenames.
## Falls back to a default icon if specific icon is missing.
func _create_icon_widget_for_morphology(morphology_id: StringName, morphology: BaseMorphology) -> Control:
	var base_path: StringName = &"res://BrainVisualizer/UI/GenericResources/MorphologyIcons/"
	var texture: Texture2D = null
	# Try by ID, then by display name, then progressively shortened ID prefixes
	var candidates: Array[StringName] = []
	candidates.append(morphology_id)
	if morphology.name != morphology_id:
		candidates.append(morphology.name)
	var tmp: String = BuiltInRules.key_of(morphology_id)
	candidates.append(StringName(tmp))
	while tmp.find("_") != -1:
		tmp = tmp.left(tmp.rfind("_"))
		if tmp.length() == 0:
			break
		candidates.append(tmp)
	for c in candidates:
		var candidate_path: StringName = base_path + c + &".png"
		if not ResourceLoader.exists(candidate_path):
			continue
		var t: Texture2D = load(candidate_path)
		if t != null:
			texture = t
			break
	if texture == null:
		var default_icon_path: StringName = base_path + &"placeholder.png"
		if ResourceLoader.exists(default_icon_path):
			var fallback: Texture2D = load(default_icon_path)
			if fallback != null:
				texture = fallback
		else:
			push_warning("QC: CORE ICON BAR → default icon missing at '" + String(default_icon_path) + "'")
			return null
		if texture == null:
			push_warning("QC: CORE ICON BAR → failed to load default icon at '" + String(default_icon_path) + "'")
			return null
	var button := TextureButton.new()
	button.texture_normal = texture
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.custom_minimum_size = Vector2(0, 0)
	button.tooltip_text = str(morphology_id)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.toggle_mode = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.modulate = CORE_ICON_NORMAL_MODULATE
	var border_style := StyleBoxFlat.new()
	border_style.border_width_left = 1
	border_style.border_width_right = 1
	border_style.border_width_top = 1
	border_style.border_width_bottom = 1
	border_style.border_color = UIColors.BORDER_STRONG
	border_style.bg_color = UIColors.CLEAR
	var selected_border_style := StyleBoxFlat.new()
	selected_border_style.border_width_left = 1
	selected_border_style.border_width_right = 1
	selected_border_style.border_width_top = 1
	selected_border_style.border_width_bottom = 1
	selected_border_style.border_color = UIColors.TEXT_STRONG
	selected_border_style.bg_color = UIColors.CLEAR
	var border_panel := PanelContainer.new()
	border_panel.custom_minimum_size = Vector2(256, 192) # 20% smaller than the previous 320x240 tile
	border_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border_panel.add_theme_stylebox_override("panel", border_style)
	border_panel.set_meta("border_normal", border_style)
	border_panel.set_meta("border_selected", selected_border_style)
	border_panel.add_child(button)
	button.set_meta("border_panel", border_panel)
	button.set_meta("rule", morphology)
	button.pressed.connect(Callable(self, "_on_core_icon_pressed").bind(morphology, button))
	var name_label := Label.new()
	name_label.text = GenomeClassifier.input_rule_label(morphology.name)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slot := VBoxContainer.new()
	slot.custom_minimum_size = Vector2(180, 0)
	slot.size_flags_vertical = 0
	slot.alignment = BoxContainer.ALIGNMENT_CENTER
	slot.add_theme_constant_override("separation", 0)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slot.gui_input.connect(Callable(self, "_on_core_icon_slot_input").bind(morphology, button))
	slot.mouse_entered.connect(Callable(self, "_set_core_icon_hover").bind(button, true))
	slot.mouse_exited.connect(Callable(self, "_set_core_icon_hover").bind(button, false))
	button.mouse_entered.connect(Callable(self, "_set_core_icon_hover").bind(button, true))
	button.mouse_exited.connect(Callable(self, "_set_core_icon_hover").bind(button, false))
	slot.add_child(border_panel)
	slot.add_child(name_label)
	_core_icon_buttons.append(button)
	return slot

## Sort morphology names by priority order
func _sort_morphologies_by_priority(names: Array) -> Array:
	var sorted = names.duplicate()
	sorted.sort_custom(func(a, b):
		var a_priority = CORE_MORPHOLOGY_PRIORITY.find(BuiltInRules.key_of(a))
		var b_priority = CORE_MORPHOLOGY_PRIORITY.find(BuiltInRules.key_of(b))
		
		# Both in priority list - sort by priority index
		if a_priority != -1 and b_priority != -1:
			return a_priority < b_priority
		
		# Only A in priority list - A comes first
		if a_priority != -1:
			return true
		
		# Only B in priority list - B comes first
		if b_priority != -1:
			return false
		
		# Neither in priority list - sort alphabetically
		return String(a) < String(b)
	)
	return sorted

## When a core-icon shortcut is pressed, select it in the list to drive existing flows.
func _on_core_icon_pressed(morphology: BaseMorphology, button: TextureButton) -> void:
	if morphology == null:
		return
	_set_core_icon_selected(button)
	_step3_scroll.select_morphology(morphology)
	_set_morphology(morphology)

## Ensures the entire icon tile (image + label) is clickable.
func _on_core_icon_slot_input(event: InputEvent, morphology: BaseMorphology, button: TextureButton) -> void:
	if morphology == null:
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			_on_core_icon_pressed(morphology, button)

## Visual hover feedback so the icon tiles feel clickable.
func _set_core_icon_hover(button: TextureButton, is_hovered: bool) -> void:
	if button == null:
		return
	if button == _selected_core_icon_button:
		button.modulate = CORE_ICON_SELECTED_MODULATE
		return
	button.modulate = CORE_ICON_HOVER_MODULATE if is_hovered else CORE_ICON_NORMAL_MODULATE

## The framed card is the chosen rule, also when it was chosen in the list. A rule without a card frames none.
func _mark_card_of_rule() -> void:
	var cards: Array = _core_icon_buttons.filter(func(card: TextureButton) -> bool: return card.get_meta("rule", null) == _selected_morphology)
	_set_core_icon_selected(cards[0] if _selected_morphology != null and not cards.is_empty() else null)


## Keep a visible selected state for the last chosen icon.
func _set_core_icon_selected(button: TextureButton) -> void:
	_selected_core_icon_button = button
	for icon_button in _core_icon_buttons:
		if icon_button == null:
			continue
		var icon_panel: PanelContainer = icon_button.get_meta("border_panel", null) as PanelContainer
		if icon_panel:
			var normal_style: StyleBoxFlat = icon_panel.get_meta("border_normal", null) as StyleBoxFlat
			if normal_style:
				icon_panel.add_theme_stylebox_override("panel", normal_style as StyleBox)
		icon_button.button_pressed = false
		icon_button.modulate = CORE_ICON_NORMAL_MODULATE
	if button == null:
		return
	button.button_pressed = true
	button.modulate = CORE_ICON_SELECTED_MODULATE
	var selected_panel: PanelContainer = button.get_meta("border_panel", null) as PanelContainer
	if selected_panel:
		var selected_style: StyleBoxFlat = selected_panel.get_meta("border_selected", null) as StyleBoxFlat
		if selected_style:
			selected_panel.add_theme_stylebox_override("panel", selected_style as StyleBox)

func _classifier_for_mapping_destination(genome_object: GenomeObject) -> GenomeClassifier:
	if genome_object == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	return GenomeClassifier.classifier_for_mapping_destination(genome_object, FeagiCore.feagi_local_cache.classifiers)


## Classifier Sample and Classifier Class are the only viable rules.
func _show_classifier_input_rules() -> void:
	var rules: Array[BaseMorphology] = GenomeClassifier.input_morphologies()
	_step3_scroll.set_morphologies(rules)
	_populate_classifier_rule_icons(rules)


func _populate_classifier_rule_icons(rules: Array[BaseMorphology]) -> void:
	for child in _core_icons.get_children():
		child.queue_free()
	_core_icon_buttons.clear()
	_selected_core_icon_button = null
	for morphology in rules:
		var icon_widget: Control = _create_icon_widget_for_morphology(morphology.name, morphology)
		if icon_widget == null:
			continue
		_core_icons.add_child(icon_widget)


func offer_classifier_destination(classifier: GenomeClassifier) -> void:
	_set_classifier_destination(classifier)


## Undo and redo can take an end away, or make it again as another object.
func _on_undo_or_redo() -> void:
	if is_queued_for_deletion() or _is_establishing:
		return
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var gone: String = ""
	for area: AbstractCorticalArea in [_source, _destination] + _destinations:
		if area != null and areas.get(area.cortical_ID) != area:
			gone = area.friendly_name
	if _destination_classifier != null:
		var now: GenomeClassifier = null
		for classifier: GenomeClassifier in FeagiCore.feagi_local_cache.classifiers.values():
			if classifier.classifier_id == _destination_classifier.classifier_id or (now == null and classifier.friendly_name == _destination_classifier.friendly_name):
				now = classifier
		if now == null:
			gone = _destination_classifier.friendly_name
		elif gone.is_empty():
			_destination_classifier = now
	if not gone.is_empty():
		BV.NOTIF.add_notification("Quick Connect closed: %s changed." % gone)
		close_window()


func _source_can_feed_classifier(area: AbstractCorticalArea, classifier: GenomeClassifier) -> bool:
	if area == null:
		return false
	return GenomeClassifier.cortical_type_can_feed_classifier(
		area.cortical_type,
		area.is_classifier_internal_memory() or area.is_leftover_classifier_auto_twin(),
		classifier != null and classifier.owns_area_id(area.cortical_ID),
	)


func _set_classifier_destination(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	if not _source_can_feed_classifier(_source, classifier):
		_step2_label.text = " Classifier inputs start from a memory, interconnect, input, or output area."
		_step2_panel.theme_type_variation = "PanelContainer_QC_waiting"
		return
	_clear_destination_highlights()
	_destinations.clear()
	_destination = null
	_destination_classifier = classifier
	_selected_morphology = null
	_memory_rule_locked = false
	_step2_panel.theme_type_variation = "PanelContainer_QC_Complete"
	_step2_label.text = " Selected Classifier: [" + classifier.friendly_name + "]"
	_step3_panel.visible = true
	_step3_panel.theme_type_variation = "PanelContainer_QC_waiting"
	_step3_label.text = " Choose Classifier Sample or Classifier Class."
	_step3_morphology_container.visible = true
	_set_core_bar_visibility(true)
	_show_classifier_input_rules()
	_finished_selecting = false
	_step4_button.disabled = true
	current_state = POSSIBLE_STATES.MORPHOLOGY
	if BV != null and BV.UI != null and BV.UI.selection_system != null:
		BV.UI.selection_system.clear_all_highlighted()
		BV.UI.selection_system.add_to_highlighted(classifier)
	_stick_quick_connect_guide_to_classifier(classifier)
	shrink_window()


## The chosen destinations keep their lines while the rule is picked.
func _hold_lines(and_follow: bool) -> void:
	if is_instance_valid(BV.UI.qc_guide_source_bm):
		BV.UI.qc_guide_source_bm.quick_connect.hold(_destinations, and_follow)


func _set_source(cortical_area: AbstractCorticalArea) -> void:
	_source = cortical_area
	_step1_label.text = " Selected Source Area: [" + cortical_area.friendly_name + "]"
	_follow_name(cortical_area)
	_step1_panel.theme_type_variation = "PanelContainer_QC_Complete"
	if !_finished_selecting:
		_step2_panel.visible = true
		current_state = POSSIBLE_STATES.DESTINATION
	else:
		_start_line()
		_hold_lines(false)
		current_state = POSSIBLE_STATES.IDLE


func _toggle_destination(cortical_area: AbstractCorticalArea) -> void:
	if cortical_area == null:
		return
	if not _is_ctrl_modifier_held():
		var classifier_destination: GenomeClassifier = _classifier_for_mapping_destination(cortical_area)
		if classifier_destination != null:
			_set_classifier_destination(classifier_destination)
			return
	var previous_primary: AbstractCorticalArea = _destination
	if cortical_area in _destinations:
		_destinations.erase(cortical_area)
		_set_destination_highlight_state(cortical_area, false)
		_show_what_is_left.call_deferred()
	else:
		_destinations.append(cortical_area)
		_set_destination_highlight_state(cortical_area, true)
	_destination = _destinations[0] if not _destinations.is_empty() else null
	if _destinations.is_empty():
		_step2_panel.theme_type_variation = "PanelContainer_QC_waiting"
		_step2_label.text = " Click destination target(s), or use the pencil to choose from all circuits."
		_hold_lines(true)
		_step3_panel.visible = false
		_step3_morphology_container.visible = false
		_set_core_bar_visibility(false)
		_step4_button.disabled = true
	else:
		_step2_panel.theme_type_variation = "PanelContainer_QC_Complete"
		_update_destination_label()
		# Keep destination mode active while Ctrl is held so multi-select can continue
		# with the live guide still visible. Transition to morphology when Ctrl is released.
		if _is_ctrl_modifier_held():
			_hold_lines(true)
			_step3_panel.visible = false
			_step3_morphology_container.visible = false
			_set_core_bar_visibility(false)
		else:
			_step3_panel.visible = true
			_setting_morphology()
		# Do not clobber Establish when _setting_morphology() completed the flow (e.g. locked episodic_memory -> IDLE).
		if not (_current_state == POSSIBLE_STATES.IDLE and _selected_morphology != null):
			_step4_button.disabled = true
	# Refresh mapping preview/default context when primary destination changes.
	if _source != null and _destination != null and _destination != previous_primary:
		FeagiCore.requests.mappings.get_mappings_between_2_cortical_areas(_source.cortical_ID, _destination.cortical_ID)

## The side panel still shows the target that was just taken back.
func _show_what_is_left() -> void:
	var left: AbstractCorticalArea = _destinations[-1] if not _destinations.is_empty() else _source
	var shown: AdvancedCorticalProperties = BV.WM.loaded_windows.get(AdvancedCorticalProperties.WINDOW_NAME, null) as AdvancedCorticalProperties
	if left != null and shown != null and shown.docked and not shown.shows_areas([left] as Array[AbstractCorticalArea]):
		BV.WM.spawn_adv_cortical_properties([left] as Array[AbstractCorticalArea])


func _sync_destinations_from_selected_objects(objects: Array[GenomeObject]) -> void:
	_apply_destinations_from_objects(objects, _is_ctrl_modifier_held())

## Applies explorer or 3D multi-select results as destination areas.
func _apply_destinations_from_objects(objects: Array[GenomeObject], stay_in_destination_mode: bool) -> void:
	if not stay_in_destination_mode and objects.size() == 1:
		var classifier_destination: GenomeClassifier = _classifier_for_mapping_destination(objects[0])
		if classifier_destination != null:
			_set_classifier_destination(classifier_destination)
			return
	var previous_primary: AbstractCorticalArea = _destination
	_destination_classifier = null
	_clear_destination_highlights()
	var before: int = _destinations.size()
	_destinations.clear()
	for area in GenomeObject.filter_cortical_areas(objects):
		if area == null or area in _destinations:
			continue
		_destinations.append(area)
		_set_destination_highlight_state(area, true)
	if _destinations.size() < before:
		_show_what_is_left.call_deferred()
	_destination = _destinations[0] if not _destinations.is_empty() else null
	if _destinations.is_empty():
		_step2_panel.theme_type_variation = "PanelContainer_QC_waiting"
		_step2_label.text = " Click destination target(s), or use the pencil to choose from all circuits."
		_hold_lines(true)
		_step3_panel.visible = false
		_step3_morphology_container.visible = false
		_set_core_bar_visibility(false)
		_step4_button.disabled = true
	else:
		_step2_panel.theme_type_variation = "PanelContainer_QC_Complete"
		_update_destination_label()
		if stay_in_destination_mode:
			_hold_lines(true)
			_step3_panel.visible = false
			_step3_morphology_container.visible = false
			_set_core_bar_visibility(false)
		else:
			_step3_panel.visible = true
			_setting_morphology()
		if not (_current_state == POSSIBLE_STATES.IDLE and _selected_morphology != null):
			_step4_button.disabled = true
	if _source != null and _destination != null and _destination != previous_primary:
		FeagiCore.requests.mappings.get_mappings_between_2_cortical_areas(_source.cortical_ID, _destination.cortical_ID)

func _cortical_explorer_owns_mouse_pick() -> bool:
	var explorer_open: bool = BV != null and BV.WM != null and WindowSelectGenomeObject.WINDOW_NAME in BV.WM.loaded_windows
	return ScenePick.quick_connect_should_yield_to_explorer(explorer_open)

## Opens Cortical Area Explorer so destinations can be picked from any circuit.
func _open_destination_explorer() -> void:
	if BV == null or BV.WM == null:
		return
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.brain_regions == null:
		return
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region == null:
		return
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_multiple_cortical_area_selection(
		root_region,
		_destinations,
		[]
	)
	var window: WindowSelectGenomeObject = BV.WM.spawn_select_genome_object(config)
	if window == null:
		return
	window.final_selection.connect(_on_destination_explorer_selection, CONNECT_ONE_SHOT)

func _on_destination_explorer_selection(genome_objects: Array[GenomeObject]) -> void:
	_apply_destinations_from_objects(genome_objects, false)

func _follow_name(area: AbstractCorticalArea) -> void:
	if not area.friendly_name_updated.is_connected(_on_area_renamed):
		area.friendly_name_updated.connect(_on_area_renamed)

func _on_area_renamed(_new_name: StringName) -> void:
	if _source != null:
		_step1_label.text = " Selected Source Area: [" + _source.friendly_name + "]"
	if not _destinations.is_empty():
		_update_destination_label()

func _update_destination_label() -> void:
	if _destinations.is_empty():
		_step2_label.text = " Click destination target(s), or use the pencil to choose from all circuits."
		return
	var target_names: PackedStringArray = []
	for area in _destinations:
		if area != null:
			target_names.append(area.friendly_name)
			_follow_name(area)
	_step2_label.text = " Selected Destination Targets (%d):\n - %s" % [_destinations.size(), "\n - ".join(target_names)]

func _set_destination_highlight_state(cortical_area: AbstractCorticalArea, is_selected: bool) -> void:
	if cortical_area == null:
		return
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	if is_selected:
		BV.UI.selection_system.add_to_highlighted(cortical_area)
	else:
		BV.UI.selection_system.remove_from_highlighted(cortical_area)

func _clear_destination_highlights() -> void:
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	for cortical_area in _destinations:
		if cortical_area != null:
			BV.UI.selection_system.remove_from_highlighted(cortical_area)


func _set_morphology(morphology: BaseMorphology) -> void:
	_selected_morphology = morphology
	_mark_card_of_rule()
	var classifier_rule: bool = _destination_classifier != null or GenomeClassifier.is_input_rule(morphology.name)
	var rule_label: String = GenomeClassifier.input_rule_label(morphology.name) if classifier_rule else morphology.name
	_step3_label.text = " Selected Connectivity Rule: " + rule_label
	_step3_panel.theme_type_variation = "PanelContainer_QC_Complete"
	if classifier_rule:
		_step3_morphology_view.visible = false
		_step3_morphology_details.visible = false
	else:
		_step3_morphology_view.visible = true
		_step3_morphology_details.visible = true
		_step3_morphology_view.load_morphology(morphology)
		_step3_morphology_details.load_morphology(morphology)
	_finished_selecting = true
	# Return to IDLE so edit buttons reappear and Establish is enabled.
	# IDLE keeps the core icon bar visible (we adjusted this earlier).
	current_state = POSSIBLE_STATES.IDLE

func _stop_quick_connect_guide() -> void:
	_release_quick_connect_stick()
	if BV == null or BV.UI == null:
		return
	# The line is drawn on the region view the user is in. An outside source still
	# belongs to its parent monitor, so stopping only that parent leaves the line up.
	var started: UI_BrainMonitor_3DScene = BV.UI.qc_guide_source_bm
	var owner: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_cortical_area(_source) if _source != null else null
	var visible: Array[UI_BrainMonitor_3DScene] = BV.UI.views.get_all_visible_brain_monitors()
	var candidates: Array[UI_BrainMonitor_3DScene] = []
	if started != null and is_instance_valid(started):
		candidates.append(started)
	if owner != null and is_instance_valid(owner) and not candidates.has(owner):
		candidates.append(owner)
	for bm in visible:
		if bm != null and is_instance_valid(bm) and not candidates.has(bm):
			candidates.append(bm)
	if BV.UI.temp_root_bm != null and is_instance_valid(BV.UI.temp_root_bm) and not candidates.has(BV.UI.temp_root_bm):
		candidates.append(BV.UI.temp_root_bm)
	for bm in candidates:
		var started_this: bool = bm == started
		var owns_source: bool = bm == owner
		var scene_visible: bool = visible.has(bm) or bm == BV.UI.temp_root_bm
		if not DestinationPick.must_stop_guide_on_scene(started_this, owns_source, scene_visible):
			continue
		if bm.quick_connect.has_method("stop_quick_connect_guide"):
			bm.quick_connect.stop_quick_connect_guide()
	BV.UI.qc_guide_source_bm = null


func _notify_classifier_mapping_failed(result: FeagiRequestOutput) -> void:
	var message: String = FeagiCore.requests.mappings.describe_unsaved_connection(result)
	if message != "" and BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification(message)


## Scene that should draw the quick-connect line: the monitor the user is in, when it shows the area.
func _quick_connect_scene_for(area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	if area == null or BV == null or BV.UI == null:
		return null
	var preferred: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_new_circuit_preview()
	if _scene_shows_area(preferred, area):
		return preferred
	return BV.UI.views.get_brain_monitor_for_cortical_area(area)


func _scene_shows_area(bm: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> bool:
	return bm != null and area != null and bm.get_cortical_area_visualization(area.cortical_ID) != null


## Drop a guide or locked bridge on every monitor except the one the user is connecting in.
func _stop_quick_connect_guides_outside(keep: UI_BrainMonitor_3DScene) -> void:
	if BV == null or BV.UI == null:
		return
	var monitors: Array[UI_BrainMonitor_3DScene] = []
	if BV.UI.temp_root_bm != null:
		monitors.append(BV.UI.temp_root_bm)
	if BV.UI.qc_guide_source_bm != null and not monitors.has(BV.UI.qc_guide_source_bm):
		monitors.append(BV.UI.qc_guide_source_bm)
	for bm in monitors:
		if bm == null or bm == keep:
			continue
		if bm.quick_connect.has_method("stop_quick_connect_guide"):
			bm.quick_connect.stop_quick_connect_guide()
		if bm.quick_connect.has_method("release_quick_connect_end_stick"):
			bm.quick_connect.release_quick_connect_end_stick()


## Lock the live guide on the classifier stamp so it stays attached after the click.
## A normal destination stops the guide in the morphology step. A classifier skips that step.
## Only the monitor that owns the live guide is locked, so the root scene does not keep a second line.
func _stick_quick_connect_guide_to_classifier(classifier: GenomeClassifier) -> void:
	_release_quick_connect_stick()
	if classifier == null or BV == null or BV.UI == null:
		return
	var stamp: AbstractCorticalArea = classifier.get_stamp_area()
	if stamp == null:
		return
	var source_bm: UI_BrainMonitor_3DScene = BV.UI.qc_guide_source_bm
	if source_bm != null and source_bm.quick_connect.has_method("stick_quick_connect_end_to_area") and source_bm.quick_connect.stick_quick_connect_end_to_area(stamp):
		_qc_stuck_bm = source_bm
		_stop_quick_connect_guides_outside(source_bm)


func _release_quick_connect_stick() -> void:
	if _qc_stuck_bm != null and is_instance_valid(_qc_stuck_bm) and _qc_stuck_bm.quick_connect.has_method("release_quick_connect_end_stick"):
		_qc_stuck_bm.quick_connect.release_quick_connect_end_stick()
	_qc_stuck_bm = null

func _is_ctrl_modifier_held() -> bool:
	return ModifierKeys.ctrl_or_meta_held()

func _is_ctrl_key(keycode: int) -> bool:
	return keycode == KEY_CTRL or keycode == KEY_META


func _toggle_add_buttons(is_enabled: bool):
	_step1_button.visible = is_enabled
	_step2_button.visible = is_enabled
	_step3_button.visible = is_enabled

#TODO Delete?
## Also when BV closes the window itself, for instance because another brain was loaded.
func _exit_tree() -> void:
	if BV.UI != null and is_instance_valid(BV.UI) and BV.UI.is_inside_tree():
		_stop_quick_connect_guide()


func asks_for_areas() -> bool:
	return true


func area_to_connect() -> AbstractCorticalArea:
	return _source


func close_window():
	_stop_quick_connect_guide()
	super()
	BV.UI.selection_system.remove_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT)
	_clear_destination_highlights()
	if _source != null and _source in SelectionActions.all_areas(): # the properties show it, so it is what the next key is for
		BV.UI.selection_system.clear_all_highlighted()
		BV.UI.selection_system.add_to_highlighted(_source)
	BV.UI.explorer.show_selection_again() # rows clicked for this window are not selected
