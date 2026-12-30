extends HBoxContainer
class_name UIMorphologyOverviews

signal request_close()
signal rule_saved(names: Array[StringName]) ## Update went through. The name of the rule, and the one it had before
signal rule_loaded() ## The view shows the values of a rule as stored, without edits

@export var enable_add_morphology_button: bool = true
@export var enable_update_morphology_button: bool = true
@export var enable_delete_morphology_button: bool = true
@export var enable_close_button: bool = true
@export var morphology_properties_editable: bool = true
@export var controls_to_scale_by_min_size: Array[Control]

## Optional. Called with the rule the user picked, so the window can ask about edits before loading it.
var confirm_leaving_rule: Callable = Callable()

var loaded_morphology: BaseMorphology:
	get: return _loaded_morphology

var _add_morphology_button: Button
var _morphology_scroll: MorphologyScroll
var _morphology_name_edit: LineEdit
var _UI_morphology_definition: UIMorphologyDefinition
var _UI_morphology_image: UIMorphologyImage
var _UI_morphology_usage: UIMorphologyUsage
var _UI_morphology_description: UIMorphologyDescription
var _UI_morphology_delete_button: UIMorphologyDeleteButton
var _close_button: Button
var _update_morphology_button: Button
var _custom_minimum_size_scalar: ScalingCustomMinimumSize

var _no_name_text: StringName
var _loaded_morphology: BaseMorphology
## Last name typed in the Selected Rule field (survives focus changes until load_morphology or successful rename).
var _pending_rule_display_name: String = ""

const MORPHOLOGY_UPDATE_WARNING_POPUP_MIN_SIZE: Vector2i = Vector2i(640, 420)

func _ready() -> void:
	# Get references
	_add_morphology_button = $Listings/AddMorphology
	_morphology_scroll = $Listings/MorphologyScroll
	_morphology_name_edit = $SelectedDetails/HBoxContainer/Name
	_morphology_name_edit.text_submitted.connect(_on_morphology_name_submitted)
	_morphology_name_edit.text_changed.connect(_on_morphology_name_text_changed)
	_UI_morphology_definition = $SelectedDetails/Details/MarginContainer/VBoxContainer/HBoxContainer/PanelContainer/SmartMorphologyView
	_UI_morphology_image = $SelectedDetails/Details/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/UIMorphologyImage
	_UI_morphology_usage = $SelectedDetails/Details/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/UIMorphologyUsage
	_UI_morphology_description = $SelectedDetails/Details/MarginContainer/VBoxContainer/UIMorphologyDescription
	_UI_morphology_delete_button = $SelectedDetails/Details/MarginContainer/VBoxContainer/Buttons/Delete
	_close_button = $SelectedDetails/Details/MarginContainer/VBoxContainer/Buttons/Close
	_update_morphology_button = $SelectedDetails/Details/MarginContainer/VBoxContainer/Buttons/Update
	
	_add_morphology_button.visible = enable_add_morphology_button
	_UI_morphology_delete_button.visible = enable_delete_morphology_button
	_close_button.visible = enable_close_button
	_update_morphology_button.visible = enable_update_morphology_button
	_update_morphology_button.disabled = true # until a rule is shown
	_UI_morphology_delete_button.disabled = true
	_UI_morphology_definition.editing_allowed_from_this_window = morphology_properties_editable
	_no_name_text = _morphology_name_edit.placeholder_text
	_custom_minimum_size_scalar = ScalingCustomMinimumSize.new(controls_to_scale_by_min_size)
	_custom_minimum_size_scalar.theme_updated(BV.UI.theming.loaded_theme)
	BV.UI.theming.theme_changed.connect(_custom_minimum_size_scalar.theme_updated)
	FeagiCore.feagi_local_cache.morphologies.morphology_renamed.connect(_on_rule_renamed)
	
func load_morphology(morphology: BaseMorphology, override_scroll_selection: bool = false) -> void:
	if _loaded_morphology != null and _loaded_morphology.numerical_properties_updated.is_connected(_on_rule_values_refreshed):
		_loaded_morphology.numerical_properties_updated.disconnect(_on_rule_values_refreshed)
	_loaded_morphology = morphology
	_update_morphology_button.disabled = morphology is NullMorphology
	_loaded_morphology.numerical_properties_updated.connect(_on_rule_values_refreshed)
	_pending_rule_display_name = ""
	if morphology is NullMorphology:
		_morphology_name_edit.text = ""
		_morphology_name_edit.placeholder_text = _no_name_text
		_morphology_name_edit.editable = false
		_morphology_name_edit.tooltip_text = ""
	else:
		_morphology_name_edit.text = morphology.name
		_morphology_name_edit.placeholder_text = _no_name_text
		var is_custom: bool = morphology.internal_class == BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM
		_morphology_name_edit.editable = is_custom
		_morphology_name_edit.tooltip_text = "Edit name and press Enter or click Update to rename" if is_custom else "Core connectivity rules cannot be renamed"
	_UI_morphology_definition.load_morphology(morphology)
	_UI_morphology_image.load_morphology(morphology)
	_UI_morphology_usage.load_morphology(morphology)
	_UI_morphology_description.load_morphology(morphology)
	_UI_morphology_delete_button.load_morphology(morphology)
	if morphology is NullMorphology:
		_UI_morphology_delete_button.disabled = true
	if override_scroll_selection:
		_morphology_scroll.select_morphology(morphology)
	
	# Scroll already requests a property refresh on selection, but since we use usages, lets also refresh usage information
	if !(morphology is NullMorphology):
		FeagiCore.requests.morphologies.get_morphology_usage(morphology.name)
	size = Vector2i(0,0) # Force shrink to minimum possible size
	rule_loaded.emit()

## Renamed elsewhere, or by undo.
func _on_rule_renamed(old_name: StringName, renamed: BaseMorphology) -> void:
	if _loaded_morphology == null or (renamed != _loaded_morphology and old_name != _loaded_morphology.name):
		return
	if _morphology_name_edit.text.strip_edges() == String(old_name) or _pending_rule_display_name == "":
		_morphology_name_edit.text = renamed.name


## FEAGI sent the rule's stored values again and the view now shows those.
func _on_rule_values_refreshed(_rule: BaseMorphology) -> void:
	rule_loaded.emit.call_deferred()

## Puts the list highlight back on the rule being shown.
func mark_loaded_rule_in_list() -> void:
	_morphology_scroll.highlight_morphology(_loaded_morphology)

func _user_requested_update_morphology() -> void:
	if !_loaded_morphology or _loaded_morphology is NullMorphology:
		return
	var name_from_field: String = _morphology_name_edit.text.strip_edges()
	if name_from_field.is_empty() and !_pending_rule_display_name.is_empty():
		name_from_field = _pending_rule_display_name.strip_edges()
	var name_trimmed: String = name_from_field
	var is_name_change: bool = name_trimmed != String(_loaded_morphology.name) and !name_trimmed.is_empty()
	var is_custom: bool = _loaded_morphology.internal_class == BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM
	var new_name: String = ""
	if is_name_change and is_custom:
		if _morphology_name_edit.text.strip_edges() != name_trimmed:
			_morphology_name_edit.text = name_trimmed
		new_name = name_trimmed
	var edit: Dictionary = _UI_morphology_definition.capture_edit()
	if edit.is_empty():
		push_error("UI: Connectivity rule %s has no values that can be sent!" % _loaded_morphology.name)
		return
	# The edit is taken now and sent, with any rename, only once confirmed
	_request_morphology_update_with_warning(_loaded_morphology, new_name, edit)

## Checks which mappings share the rule and asks first when there are any. [param new_name] is empty when the rule keeps its name.
## Nothing is sent before the user accepted, so cancelling leaves both the name and the rule as they were.
func _request_morphology_update_with_warning(morphology: BaseMorphology, new_name: String, edit: Dictionary) -> void:
	var morphology_name: StringName = morphology.name
	var usage_result: FeagiRequestOutput = await FeagiCore.requests.morphologies.get_morphology_usage(morphology_name)
	if !usage_result.success:
		var error_details: PackedStringArray = usage_result.decode_response_as_generic_error_code()
		BV.NOTIF.add_notification(
			"Unable to validate impacted mappings for connectivity rule %s: %s"
			% [morphology_name, error_details[1]]
		)
		return

	var usage: Array[PackedStringArray] = morphology.latest_known_usage_by_cortical_area
	if usage.is_empty():
		_confirm_apply_morphology_update(morphology, new_name, edit)
		return

	var warning_message: String = _build_morphology_update_warning_message(morphology_name, usage)
	var confirm_action: Callable = _confirm_apply_morphology_update.bind(morphology, new_name, edit)
	var popup_definition: ConfigurablePopupDefinition = ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Confirm Connectivity Rule Update",
		warning_message,
		confirm_action,
		"Update All Mappings",
		"Cancel",
		MORPHOLOGY_UPDATE_WARNING_POPUP_MIN_SIZE
	)
	var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(popup_definition)
	popup_window.set_enter_confirms_button("Update All Mappings")
	popup_window.call_deferred("focus_button_with_text", "Update All Mappings")

## Sends the rename (when [param new_name] is not empty), then the edited values under the rule's name.
func _confirm_apply_morphology_update(morphology: BaseMorphology, new_name: String, edit: Dictionary) -> void:
	var is_rename: bool = not new_name.is_empty()
	var old_name: StringName = morphology.name
	if is_rename and not await _rename_morphology(morphology, new_name):
		return
	BV.NOTIF.add_notification("Requesting FEAGI to update Connectivity rule %s" % morphology.name)
	var update_result: FeagiRequestOutput = await (edit["send"] as Callable).call(morphology.name)
	if !update_result.success:
		var error_details: PackedStringArray = update_result.decode_response_as_generic_error_code()
		var fail_reason: String = error_details[1]
		if update_result.failed_requirement:
			fail_reason = String(update_result.failed_requirement_key)
		if not is_rename:
			BV.NOTIF.add_notification("Connectivity rule update failed for %s: %s" % [morphology.name, fail_reason])
			return
		BV.NOTIF.add_notification("The connectivity rule is now called %s, but its new values weren't saved: %s" % [morphology.name, fail_reason])
		if _loaded_morphology == morphology:
			# The rename reloaded FEAGI's values; put the user's edit back so it can be sent again
			load_morphology(morphology)
			(edit["show"] as Callable).call()
		return
	BV.NOTIF.add_notification("Connectivity rule update request accepted for %s" % morphology.name)
	if is_rename:
		if _loaded_morphology == morphology:
			load_morphology(morphology, true)
		rule_saved.emit([old_name, StringName(new_name)] as Array[StringName])
	elif _loaded_morphology == morphology:
		rule_saved.emit([old_name] as Array[StringName])

func _build_morphology_update_warning_message(
	morphology_name: StringName,
	usage: Array[PackedStringArray]
) -> String:
	var usage_lines: PackedStringArray = []
	for single_mapping in usage:
		usage_lines.append(_mapping_usage_to_text(single_mapping))
	var usage_list: String = "- " + "\n- ".join(usage_lines)
	return (
		"Connectivity rule '%s' is used by %d cortical mapping(s).\n"
		+ "Applying this update will regenerate all synapses for each mapping below.\n"
		+ "This operation can be expensive for large brains.\n\n"
		+ "Impacted mappings:\n%s"
	) % [morphology_name, usage.size(), usage_list]

func _mapping_usage_to_text(mapping: PackedStringArray) -> String:
	if mapping.size() < 2:
		return "UNKNOWN -> UNKNOWN"

	var source_name: String = _friendly_cortical_name(mapping[0])
	var destination_name: String = _friendly_cortical_name(mapping[1])
	return "%s -> %s" % [source_name, destination_name]

func _friendly_cortical_name(cortical_id: String) -> String:
	var cache = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	if cortical_id in cache.keys():
		return cache[cortical_id].friendly_name
	push_error("Unable to locate cortical area of ID %s in cache!" % cortical_id)
	return "UNKNOWN"

func repopulate_morphology_list() -> void:
	_morphology_scroll.repopulate_from_cache()

func _user_request_create_morphology() -> void:
	BV.WM.spawn_create_morphology()

func _user_requested_closing() -> void:
	request_close.emit()

func _user_request_delete_morphology() -> void:
	if _loaded_morphology == null:
		return
	var rule: BaseMorphology = _loaded_morphology
	BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Delete Connectivity Rule?",
		"Delete the connectivity rule %s?" % rule.name,
		func() -> void: FeagiCore.requests.morphologies.delete_morphology(rule),
		"Delete Rule",
		"Cancel"
	)).focus_button_with_text("Cancel")

func _user_selected_morphology_from_scroll(morphology) -> void:
	if confirm_leaving_rule.is_valid() and morphology != _loaded_morphology:
		confirm_leaving_rule.call(morphology)
		return
	load_morphology(morphology)

func _on_morphology_name_text_changed(new_text: String) -> void:
	if _loaded_morphology == null or _loaded_morphology is NullMorphology:
		return
	var trimmed: String = new_text.strip_edges()
	if trimmed.is_empty():
		_pending_rule_display_name = ""
		return
	if trimmed != String(_loaded_morphology.name):
		_pending_rule_display_name = trimmed
	else:
		_pending_rule_display_name = ""

func _on_morphology_name_submitted(new_name: String) -> void:
	if _loaded_morphology == null or _loaded_morphology is NullMorphology:
		return
	if _loaded_morphology.internal_class == BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CORE:
		return
	var trimmed: String = new_name.strip_edges()
	if trimmed.is_empty():
		_morphology_name_edit.text = _loaded_morphology.name
		return
	if trimmed == String(_loaded_morphology.name):
		return
	_rename_morphology_async(trimmed)

func _rename_morphology_async(new_name: String) -> void:
	var morphology: BaseMorphology = _loaded_morphology
	if await _rename_morphology(morphology, new_name) and _loaded_morphology == morphology:
		load_morphology(morphology, true)

## Renames [param morphology] and reports the outcome. True when FEAGI accepted the new name.
func _rename_morphology(morphology: BaseMorphology, new_name: String) -> bool:
	var result: FeagiRequestOutput = await FeagiCore.requests.morphologies.rename_morphology(morphology.name, new_name)
	if !result.success:
		var error_details: PackedStringArray = result.decode_response_as_generic_error_code()
		var fail_reason: String = error_details[1]
		if result.failed_requirement:
			fail_reason = "Another rule already has the name %s." % new_name if result.failed_requirement_key == &"NAME_EXISTS" else String(result.failed_requirement_key)
		BV.NOTIF.add_notification("Failed to rename connectivity rule: %s" % fail_reason)
		if _loaded_morphology == morphology:
			_morphology_name_edit.text = morphology.name
		return false
	BV.NOTIF.add_notification("Renamed connectivity rule to %s" % new_name)
	if _loaded_morphology == morphology:
		_pending_rule_display_name = ""
	return true
