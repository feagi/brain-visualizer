extends PropertiesPart
class_name AreaConnections
## The Connections section: the areas this one is connected to.


func on_rules_changed(mapping: InterCorticalMappingSet) -> void:
	if mapping.source_cortical_area in panel.cortical_area_refs or mapping.destination_cortical_area in panel.cortical_area_refs:
		on_connection_changed(null, mapping)


var _counting_synapses: bool = false
var _changed_while_counting: bool = false


## FEAGI reports the synapse counts with the area, not with the connection. A large connection takes it a while.
func on_connection_changed(_other: AbstractCorticalArea, _mapping: InterCorticalMappingSet) -> void:
	if panel.edits.leaving:
		return
	if _counting_synapses:
		_changed_while_counting = true
		return
	_counting_synapses = true
	for wait: float in [0.5, 2.5]:
		await get_tree().create_timer(wait).timeout
		if not is_instance_valid(panel) or panel.edits.leaving:
			return
		if not panel.edits.areas_still_exist() or not FeagiCore.can_interact_with_feagi():
			break
		get_tree().call_group(NeuronDetails.GROUP, "read_again")
		var answer: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_areas(panel.cortical_area_refs, false)
		if answer.success and panel.edits.areas_still_exist():
			var told: Dictionary = answer.decode_response_as_dict()
			for area in panel.cortical_area_refs:
				area.take_synapse_counts(told.get(String(area.cortical_ID), {}))
			panel.refresh_soon()
	_counting_synapses = false
	if _changed_while_counting:
		_changed_while_counting = false
		on_connection_changed(null, null)


@export var section_connections: VerticalCollapsibleHiding
@export var _scroll_afferent: VBoxContainer
@export var _scroll_efferent: VBoxContainer
@export var _scroll_recursive: VBoxContainer
const PREFAB_TEXT_BUTTON_WITH_DELETE: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Scroll/ScrollGeneric/Prefab_Items/ScrollSectionTextButtonWithDelete.tscn")
var recursive_rows: Dictionary = {}
var afferent_rows: Dictionary = {}
var efferent_rows: Dictionary = {}
const CONNECTION_LIST_HEIGHT: float = 300.0
var _connection_scroll: ScrollContainer = null


## Hundreds of connections scroll in their own section instead of pushing everything else down.
func limit_connection_list() -> void:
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
	_connection_scroll.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, CONNECTION_LIST_HEIGHT * BV.UI.theming.loaded_theme_scale.x)


## The header tells how many there are, also while the section is folded.
func _show_connection_count() -> void:
	var title: Label = section_connections.get_node("VerticalCollapsible/HBoxContainer/Section_Title")
	title.text = "Connections (%d in, %d out)" % [afferent_rows.size() + recursive_rows.size(), efferent_rows.size() + recursive_rows.size()]


func setup_connection_info(cortical_reference: AbstractCorticalArea) -> void:
	_clear_flat_rows(_scroll_recursive, recursive_rows)
	_clear_flat_rows(_scroll_afferent, afferent_rows)
	_clear_flat_rows(_scroll_efferent, efferent_rows)
	_show_connection_count()
	# Recursive
	for recursive_area: AbstractCorticalArea in cortical_reference.recursive_mappings.keys():
		_add_recursive_area(recursive_area)
	
	# Inputs
	for afferent_area: AbstractCorticalArea in cortical_reference.afferent_mappings.keys():
		_add_afferent_area(afferent_area)
	# Outputs
	for efferent_area: AbstractCorticalArea in cortical_reference.efferent_mappings.keys():
		_add_efferent_area(efferent_area)

	cortical_reference.recursive_cortical_area_added.connect(_add_recursive_area)
	cortical_reference.recursive_cortical_area_removed.connect(_remove_recursive_area)
	cortical_reference.afferent_input_cortical_area_added.connect(_add_afferent_area)
	cortical_reference.efferent_input_cortical_area_added.connect(_add_efferent_area)
	cortical_reference.afferent_input_cortical_area_removed.connect(_remove_afferent_area)
	cortical_reference.efferent_input_cortical_area_removed.connect(_remove_efferent_area)


func _add_recursive_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_add_connection_row(_scroll_recursive, recursive_rows, area, area, area)


func _add_afferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_add_connection_row(_scroll_afferent, afferent_rows, area, area, panel.cortical_area_refs[0])


func _add_efferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_add_connection_row(_scroll_efferent, efferent_rows, area, panel.cortical_area_refs[0], area)


## One connected area: a click opens the mapping, the bin deletes it after a question.
func _add_connection_row(list: VBoxContainer, rows: Dictionary, area: AbstractCorticalArea, source: AbstractCorticalArea, destination: AbstractCorticalArea) -> void:
	if rows.has(area):
		return
	rows[area] = _spawn_text_button_with_delete_row(list, area.friendly_name, BV.WM.spawn_mapping_editor.bind(source, destination), func() -> void:
		var title: String = "Delete these mappings?"
		var question: String = "Are you sure you wish to delete the mappings from %s to %s?" % [source.friendly_name, destination.friendly_name]
		var twin: AbstractCorticalArea = HistoryLookup.cortical_area(destination.memory_twin_of(source.cortical_ID)) if destination is MemoryCorticalArea else null
		if twin != null:
			question += "\n%s goes with them: there %s replays what it recognizes from %s." % [twin.friendly_name, destination.friendly_name, source.friendly_name]
		if source == destination:
			title = "Delete recursive mappings?"
			question = "Are you sure you wish to delete recursive mappings for %s?" % area.friendly_name
		var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
				title, question, _delete_mapping.bind(source, destination), "Yes"))
		popup_window.set_enter_confirms_button("Yes")
		popup_window.call_deferred("focus_button_with_text", "Yes"))
	area.friendly_name_updated.connect((rows[area].get_node("Text") as Button).set_text)
	_show_connection_count()


func _delete_mapping(source: AbstractCorticalArea, destination: AbstractCorticalArea) -> void:
	var result: FeagiRequestOutput = await FeagiCore.requests.mappings.delete_mappings_between_corticals(source, destination)
	if result.has_errored:
		push_error("UI: Failed to delete the mapping %s -> %s" % [source.cortical_ID, destination.cortical_ID])


func _remove_recursive_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(recursive_rows, area)


func _remove_afferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(afferent_rows, area)


func _remove_efferent_area(area: AbstractCorticalArea, _irrelevant_mapping = null) -> void:
	_remove_flat_row(efferent_rows, area)


func _user_pressed_add_recursive_button() -> void:
	BV.WM.spawn_mapping_editor(panel.cortical_area_refs[0], panel.cortical_area_refs[0])


func _user_pressed_add_afferent_button() -> void:
	BV.WM.spawn_mapping_editor(null, panel.cortical_area_refs[0])


func _user_pressed_add_efferent_button() -> void:
	BV.WM.spawn_mapping_editor(panel.cortical_area_refs[0], null)


func _spawn_text_button_with_delete_row(parent_container: VBoxContainer, text: StringName, button_action: Callable, delete_action: Callable) -> HBoxContainer:
	var row: HBoxContainer = PREFAB_TEXT_BUTTON_WITH_DELETE.instantiate()
	var button: Button = row.get_node("Text")
	var delete_button: TextureButton = row.get_node("Delete")
	button.text = text
	button.theme_type_variation = ScrollSectionGeneric.DEFAULT_BUTTON_THEME_VARIANT
	delete_button.theme_type_variation = &"TextureButton_icon"
	# Keep delete icon visible in flat lists (no nested ScrollSection theme scaler here).
	if BV and BV.UI:
		_scale_delete_button(delete_button)
		delete_button.theme_changed.connect(_scale_delete_button.bind(delete_button))
	else:
		delete_button.custom_minimum_size = Vector2(40, 40)
	if not button_action.is_null():
		button.pressed.connect(button_action)
	if not delete_action.is_null():
		delete_button.pressed.connect(delete_action)
	parent_container.add_child(row)
	return row


static func _scale_delete_button(button: TextureButton) -> void:
	button.custom_minimum_size = BV.UI.theming.get_minimum_size_from_loaded_theme_variant_given_control(button, &"TextureButton_icon")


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
