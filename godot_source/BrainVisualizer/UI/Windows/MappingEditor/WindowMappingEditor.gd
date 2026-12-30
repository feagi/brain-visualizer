extends BaseDraggableWindow
class_name WindowMappingEditor


# possible issues:
# amalgamation, starting region may not be correct


const WINDOW_NAME: StringName = "mapping_editor"
const TEXTURE_ARROW_VALID = preload("res://BrainVisualizer/UI/Windows/MappingEditor/Resources/connection.png")
const TEXTURE_ARROW_INVALID = preload("res://BrainVisualizer/UI/Windows/MappingEditor/Resources/connection-broken.png")

var _source_button: GenomeObjectSelectorButton
var _arrow: TextureRect
var _destination_button: GenomeObjectSelectorButton
var _invalid_message: BoxContainer
var _memory_mapping_setting: MappingEditorMemoryMapping
var _generic_mapping_settings: GenericMappingDetailSettings
var _generic_mapping_settings_partial: GenericMappingDetailSettingsPartial
var _set_mapping_button: Button
var _classifier_destination: GenomeClassifier = null
var _reset_weights_button: Button
var _loaded_source: GenomeObject = null
var _loaded_destination: GenomeObject = null
var _saved_mapping_values: Array = []
var _learned_count: MappingEditorLearnedCount


## Source / Destination cortical are or region, or null.
func setup(source: GenomeObject, destination: GenomeObject, partial_mapping: PartialMappingSet = null) -> void:
	_source_button = _window_internals.get_node("ends/Source")
	_arrow = _window_internals.get_node("ends/Arrow")
	_destination_button = _window_internals.get_node("ends/Destination")
	_invalid_message = _window_internals.get_node("Invalid")
	_memory_mapping_setting = _window_internals.get_node("MappingEditorMemoryMapping")
	_generic_mapping_settings = _window_internals.get_node("GenericMappingDetailSettings")
	_generic_mapping_settings_partial = _window_internals.get_node("GenericMappingDetailSettingsPartial")
	_set_mapping_button = _window_internals.get_node("HBoxContainer/Button")
	_setup_base_window(WINDOW_NAME)
	_learned_count = MappingEditorLearnedCount.new()
	_generic_mapping_settings.add_sibling(_learned_count)
	# "Reset weights" sits left of Cancel in the bottom row; built in code to keep the scene untouched.
	_reset_weights_button = Button.new()
	_reset_weights_button.name = "ResetWeightsButton"
	_reset_weights_button.theme_type_variation = &"Button_big"
	_reset_weights_button.custom_minimum_size = Vector2(128, 64)
	_reset_weights_button.text = " Reset Weights "
	_reset_weights_button.tooltip_text = "Set learned synapse weights of this mapping back to the rule's initial weight."
	_reset_weights_button.pressed.connect(_user_pressed_reset_weights)
	var bottom_row: Node = _set_mapping_button.get_parent()
	bottom_row.add_child(_reset_weights_button)
	bottom_row.move_child(_reset_weights_button, 0)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(16, 0)
	bottom_row.add_child(spacer)
	bottom_row.move_child(spacer, 1)
	
	# starting point will be overridden next
	_source_button.setup(null, GenomeObject.SINGLE_MAKEUP.SINGLE_CORTICAL_AREA)
	_destination_button.setup(null, GenomeObject.SINGLE_MAKEUP.SINGLE_CORTICAL_AREA)
	set_ends(source, destination)
	_opened_at = Time.get_ticks_msec()
	BV.UI.selection_system.objects_selection_event_called.connect(_on_selected_elsewhere)
	BV.UI.selection_system.highlighted_object_added.connect(_on_highlighted_elsewhere)
	var known := FeagiCore.feagi_local_cache.mapping_data
	FeagiCore.feagi_local_cache.morphologies.morphology_renamed.connect(_on_rule_renamed)
	known.mapping_created.connect(_on_mapping_changed_elsewhere)
	known.mapping_updated.connect(_on_mapping_changed_elsewhere)
	known.mapping_deleted.connect(_on_mapping_changed_elsewhere)


## Undo, or another window, changed the connection shown here. Edits that are not set yet stay.
func _on_mapping_changed_elsewhere(mapping: InterCorticalMappingSet) -> void:
	if mapping.source_cortical_area != _loaded_source or mapping.destination_cortical_area != _loaded_destination or _setting:
		return
	if not has_unsaved_changes():
		_show_again.call_deferred()


func _show_again() -> void:
	if is_inside_tree() and is_instance_valid(_loaded_source) and is_instance_valid(_loaded_destination):
		set_ends(_loaded_source, _loaded_destination)


const NOT_A_CLICK: int = 300 ## milliseconds
var _opened_at: int = 0
var _setting: bool = false ## Set Mapping was pressed and FEAGI has not answered yet


func _on_selected_elsewhere(objects: Array[GenomeObject], _context: SelectionSystem.SOURCE_CONTEXT, _usecases: Array[SelectionSystem.OVERRIDE_USECASE]) -> void:
	if objects.size() == 1:
		_fill_missing_end(objects[0])


## The list only highlights what is clicked in it.
func _on_highlighted_elsewhere(object: GenomeObject) -> void:
	if object != _loaded_source and object != _loaded_destination:
		_fill_missing_end(object)


func misses_one_end() -> bool:
	return (_loaded_source == null) != (_loaded_destination == null)


func asks_for_areas() -> bool:
	return _loaded_source == null or _loaded_destination == null


func area_to_connect() -> AbstractCorticalArea:
	return (_loaded_source if _loaded_source != null else _loaded_destination) as AbstractCorticalArea


## While one end is missing, the area that is clicked in a view or in the list becomes it.
func _fill_missing_end(object: GenomeObject) -> void:
	if not asks_for_areas() or BV.WM.loaded_windows.has(WindowSelectGenomeObject.WINDOW_NAME):
		return
	if Time.get_ticks_msec() - _opened_at < NOT_A_CLICK: # what was selected before is selected again when this window opens
		return
	if _loaded_source != null:
		object = _input_of_classifier(object)
	if not object is AbstractCorticalArea:
		return
	if _loaded_source == null:
		_change_ends(object, _loaded_destination)
	else:
		_change_ends(_loaded_source, object)
	BV.WM.force_close_window.call_deferred(QuickCorticalMenu.WINDOW_NAME) # the click was for this window


## A classifier takes its connections through its sample memory. In the views and lists it is one box, or the circuit around it.
static func _input_of_classifier(object: GenomeObject) -> GenomeObject:
	for classifier: GenomeClassifier in FeagiCore.feagi_local_cache.classifiers.values():
		if object == classifier or (object is BrainRegion and classifier.own_circuit() == object):
			return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(classifier.sample_memory_id, object)
	return object


func set_ends(source: GenomeObject, destination: GenomeObject, partial_mapping: PartialMappingSet = null) -> void:
	_loaded_source = source
	_loaded_destination = destination
	_load_ends(source, destination, partial_mapping)
	_saved_mapping_values = _mapping_values()


## For two areas that are not connected yet: the usual mapping is filled in, so that Set Mapping is all there is left to do.
func offer_first_mapping() -> void:
	if _generic_mapping_settings.visible and not _set_mapping_button.disabled and _mapping_values().is_empty():
		_generic_mapping_settings._add_mapping_row()
		_saved_mapping_values = _mapping_values() # closing the window without it is no loss


func _load_ends(source: GenomeObject, destination: GenomeObject, partial_mapping: PartialMappingSet) -> void:
	_classifier_destination = null
	# Learning needs a plain cortical-area pair; cleared here, set again below for that case only.
	_generic_mapping_settings.set_learning_pair(null, null)
	_learned_count.show_pair(null, null)
	if _reset_weights_button != null:
		_reset_weights_button.disabled = not (source is AbstractCorticalArea and destination is AbstractCorticalArea)
	_source_button.update_selection_no_signal(source)
	_destination_button.update_selection_no_signal(destination)
	
	if source == null or destination == null:
		_invalid_message.visible = true
		(_invalid_message.get_child(0) as Label).text = "Choose an area for both ends of the connection." if source == destination else \
			"Click the area to connect %s, in a view or in the list." % ("from" if source == null else "to")
		_set_mapping_button.disabled = true
		_arrow.texture = TEXTURE_ARROW_INVALID
		_arrow.tooltip_text = "Only connections between 2 cortical areas is possible."
		
		_memory_mapping_setting.visible = false
		_generic_mapping_settings.visible = false
		_generic_mapping_settings_partial.visible = false
		return
	
	_invalid_message.visible = false
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		_classifier_destination = GenomeClassifier.classifier_for_mapping_destination(destination, FeagiCore.feagi_local_cache.classifiers)
	if _classifier_destination != null:
		if not source is AbstractCorticalArea:
			_classifier_destination = null
			_invalid_message.visible = true
			_set_mapping_button.disabled = true
			_arrow.texture = TEXTURE_ARROW_INVALID
			_arrow.tooltip_text = "Classifier inputs start from a cortical area."
			_memory_mapping_setting.visible = false
			_generic_mapping_settings.visible = false
			_generic_mapping_settings_partial.visible = false
			return
		_set_mapping_button.disabled = false
		_arrow.texture = TEXTURE_ARROW_VALID
		_arrow.tooltip_text = "Classifier Sample or Classifier Class."
		_memory_mapping_setting.visible = false
		_generic_mapping_settings_partial.visible = false
		_generic_mapping_settings.visible = true
		var classifier_rules := MappingRestrictionCorticalMorphology.new()
		classifier_rules.preset_morphologies = GenomeClassifier.input_morphologies()
		classifier_rules.allow_changing_scalar = false
		classifier_rules.allow_changing_PSP = false
		classifier_rules.allow_changing_inhibitory = false
		classifier_rules.allow_changing_plasticity = false
		_generic_mapping_settings.load_mappings([], classifier_rules, null)
		_generic_mapping_settings._add_mapping_row()
		return
	
	if source is BrainRegion or destination is BrainRegion:
		# if either are brain regions, then it means we have loaded in some partial settings
		if partial_mapping == null:
			push_error("FEAGI Mapping Editor: One end is a brain region but no partial mapping set was defined!")
			set_ends(null, null)
			return
		_arrow.texture = TEXTURE_ARROW_INVALID
		_arrow.tooltip_text = "Only connections between 2 cortical areas is possible."
		
		_set_mapping_button.disabled = true
		_generic_mapping_settings_partial.visible = true
		_generic_mapping_settings_partial.load_mappings(partial_mapping.mappings) # TODO connect signal for adding
		_memory_mapping_setting.visible = false
		_generic_mapping_settings.visible = false
		return
	
	# both ends are cortical areas
	_set_mapping_button.disabled = false
	_arrow.texture = TEXTURE_ARROW_VALID
	_arrow.tooltip_text = ""
	
	# Use new cached API with fast local lookups
	var restrictions: MappingRestrictionCorticalMorphology = MappingRestrictionsAPI.get_restrictions_between_cortical_areas(source, destination)
	var defaults: MappingRestrictionDefault = MappingRestrictionsAPI.get_defaults_between_cortical_areas(source, destination)
	
	# No need to error on null restrictions/defaults - this is normal for unmatched area types
	# The UI will handle null values gracefully
	
	var current_mappings: Array[SingleMappingDefinition] = source.get_mapping_array_toward_cortical_area(destination)
	if _reset_weights_button != null and current_mappings.is_empty():
		_reset_weights_button.disabled = true # there is nothing learned yet
	
	var destination_is_memory: bool = destination is MemoryCorticalArea
	var source_is_memory: bool = source is MemoryCorticalArea
	if destination_is_memory and not source_is_memory:
		_generic_mapping_settings.visible = false
		_memory_mapping_setting.visible = true
		_memory_mapping_setting.load_mappings(current_mappings)
		if not _memory_mapping_setting.can_edit():
			_set_mapping_button.disabled = true
			BV.NOTIF.add_notification("This connection has rules that a memory area does not normally have. It can't be edited here and stays as it is.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		_memory_mapping_setting.set_pair(source as AbstractCorticalArea, destination as AbstractCorticalArea)
		return
	else:
		_generic_mapping_settings.visible = true
		_memory_mapping_setting.visible = false
		_generic_mapping_settings.set_learning_pair(source as AbstractCorticalArea, destination as AbstractCorticalArea)
		_generic_mapping_settings.load_mappings(current_mappings, restrictions, defaults)
		if source_is_memory:
			_learned_count.show_pair(source as AbstractCorticalArea, destination as AbstractCorticalArea)


func _footer() -> Control:
	return _reset_weights_button.get_parent()


func _user_pressed_reset_weights() -> void:
	var src: AbstractCorticalArea = _source_button.current_selected as AbstractCorticalArea
	var dst: AbstractCorticalArea = _destination_button.current_selected as AbstractCorticalArea
	if src == null or dst == null or FeagiCore == null or FeagiCore.requests == null:
		BV.NOTIF.add_notification("Select a source and destination cortical area to reset weights")
		return
	var message: String = "Reset learned synapse weights of this mapping to the mapping rule's initial weight?\nLearned weights are lost. Neuron state and genome are not changed."
	var popup_definition: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Reset Learned Weights",
		message,
		LearningRequests.run_reset_mapping_weights.bind(src, dst),
		"Reset Weights",
		"Cancel"
	)
	BV.WM.spawn_popup(popup_definition)


func _user_pressed_set_mappings() -> void:
	if !(_source_button.current_selected is AbstractCorticalArea) or !(_destination_button.current_selected is AbstractCorticalArea):
		push_error("FEAGI Mapping Editor: Cannot Set mapping on ends that arent cortical areas!")
		return
	if _classifier_destination != null and _source_button.current_selected is AbstractCorticalArea:
		var source_area: AbstractCorticalArea = _source_button.current_selected as AbstractCorticalArea
		for mapping in _generic_mapping_settings.export_mappings():
			if mapping == null or mapping.morphology_used == null:
				continue
			var classifier_result: FeagiRequestOutput = await FeagiCore.requests.classifiers.map_classifier_input(
				_classifier_destination,
				source_area,
				mapping.morphology_used.name,
				false # the window says it below
			)
			if classifier_result == null or not classifier_result.success:
				_notify_unsaved_connection(classifier_result)
				return
		close_window()
		return
	var mappings: Array[SingleMappingDefinition]
	if _generic_mapping_settings.visible:
		var validation_error: String = _generic_mapping_settings.get_validation_error()
		if not validation_error.is_empty():
			BV.NOTIF.add_notification(validation_error)
			return
		mappings = _generic_mapping_settings.export_mappings()
	else: # assume memory
		mappings = _memory_mapping_setting.export_mappings()
	if _loses_learning(_saved_mapping_values, SingleMappingDefinition.to_FEAGI_JSON_array(mappings)):
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
			"Change a Learned Connection",
			"A new rule, scalar, PSP or delay builds this connection again.\nWhat it learned is lost, and undo does not bring it back.",
			_set_mappings.bind(mappings),
			"Change It",
			"Cancel"
		))
		return
	_set_mappings(mappings)


## True when FEAGI would build the synapses of a learning connection again. Other settings of learning keep the weights.
static func _loses_learning(before: Array, after: Array) -> bool:
	if after.is_empty() or not before.any(func(rule: Dictionary) -> bool: return bool(rule.get("plasticity_flag", false))):
		return false
	var built_from := func(rules: Array) -> Array:
		return rules.map(func(rule: Dictionary) -> Array:
			return ["morphology_id", "morphology_scalar", "postSynapticCurrent_multiplier", "synaptic_delay_bursts"].map(func(key: String) -> Variant: return rule.get(key)))
	return built_from.call(before) != built_from.call(after)


func _set_mappings(mappings: Array[SingleMappingDefinition]) -> void:
	_setting = true
	var out: FeagiRequestOutput = await FeagiCore.requests.mappings.set_mappings_between_corticals(
		_source_button.current_selected as AbstractCorticalArea,
		_destination_button.current_selected as AbstractCorticalArea,
		mappings,
		false # the window says it below
	)
	_setting = false
	if out.failed_requirement and out.failed_requirement_key in [
		&"USER_CANCELLED_ALL_TO_ALL",
	]:
		return
	if out.success:
		close_window()
	else:
		_notify_unsaved_connection(out)


func _notify_unsaved_connection(result: FeagiRequestOutput) -> void:
	var message: String = FeagiCore.requests.mappings.describe_unsaved_connection(result)
	if message != "":
		BV.NOTIF.add_notification(message)


## The mapping as FEAGI would receive it, so only real differences count as edits.
func _mapping_values() -> Array:
	if _generic_mapping_settings.visible:
		return SingleMappingDefinition.to_FEAGI_JSON_array(_generic_mapping_settings.export_mappings())
	if _memory_mapping_setting.visible:
		return SingleMappingDefinition.to_FEAGI_JSON_array(_memory_mapping_setting.export_mappings())
	return []

func _on_rule_renamed(old_name: StringName, rule: BaseMorphology) -> void:
	for saved: Dictionary in _saved_mapping_values:
		if StringName(str(saved.get("morphology_id", ""))) == old_name:
			saved["morphology_id"] = rule.name

## True when this connection uses a rule of one of [param names] and holds no edits.
func uses_only_as_saved(names: Array[StringName]) -> bool:
	return not has_unsaved_changes() and _saved_mapping_values.any(func(rule: Dictionary) -> bool: return StringName(str(rule.get("morphology_id", ""))) in names)

func has_unsaved_changes() -> bool:
	return _generic_mapping_settings != null and _mapping_values() != _saved_mapping_values

func _source_button_picked(genome_object: GenomeObject) -> void:
	_change_ends(genome_object, _destination_button.current_selected)
	#_source_button.change_starting_exploring_region(FeagiCore.feagi_local_cache.brain_regions.get_root_region())

func _destination_button_picked(genome_object: GenomeObject) -> void:
	_change_ends(_source_button.current_selected, _input_of_classifier(genome_object))
	#_destination_button.change_starting_exploring_region(FeagiCore.feagi_local_cache.brain_regions.get_root_region())

## Picking another end loads another mapping, so edits to the current one are asked about first.
func _change_ends(source: GenomeObject, destination: GenomeObject) -> void:
	if not has_unsaved_changes():
		set_ends(source, destination)
		offer_first_mapping()
		return
	# The picker already shows the new end. Show the end being edited until the user decides.
	_source_button.update_selection_no_signal(_loaded_source)
	_destination_button.update_selection_no_signal(_loaded_destination)
	ask_to_discard_changes(set_ends.bind(source, destination))

func _import_partial_mapping(mapping: SingleMappingDefinition) -> void:
	_generic_mapping_settings.import_single_mapping(mapping)
