extends PropertiesPart
class_name AreaModulators
## The Modulations section: which modulators the area listens to.


const ModulationsSection = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/CorticalModulationsSection.gd")


func ensure_modulations_section() -> void:
	if panel.danger.section_dangerzone == null:
		return
	var parent := panel.danger.section_dangerzone.get_parent()
	if parent == null or parent.get_node_or_null("Modulations") != null:
		return
	var section: VerticalCollapsibleHiding = ModulationsSection.build()
	var plate := panel.danger.section_dangerzone.get_theme_stylebox("panel")
	if plate != null:
		section.add_theme_stylebox_override("panel", plate.duplicate())
	parent.add_child(section)
	parent.move_child(section, panel.danger.section_dangerzone.get_index())
	_sync_modulator_expand_button()
	if BV != null and BV.UI != null and not BV.UI.theming.theme_changed.is_connected(_sync_modulator_expand_button):
		BV.UI.theming.theme_changed.connect(_sync_modulator_expand_button)
	var chips := modulator_chips()
	chips.allowed_types = ModulationsSection.types_for(panel.cortical_area_refs)
	chips.apply_field_height(ModulationsSection.FIELD_HEIGHT_PX * BV.UI.theming.loaded_theme_scale.x)
	chips.subscriptions_changed.connect(_on_modulator_chips_changed)
	FeagiCore.requests.modulators.modulators_changed.connect(_show_modulator_subscriptions)
	_show_modulator_subscriptions()


## Theme scaler runs before this panel exists, so the arrow must copy a sibling's scaled size.
func _sync_modulator_expand_button(_theme: Theme = null) -> void:
	if panel.danger.section_dangerzone == null:
		return
	var parent := panel.danger.section_dangerzone.get_parent()
	if parent == null:
		return
	var section := parent.get_node_or_null("Modulations")
	var reference := panel.danger.section_dangerzone.get_node_or_null("VerticalCollapsible/HBoxContainer/Collapsible_Toggle") as TextureButton
	ModulationsSection.match_expand_button(section, reference)


func _modulations_node(node_name: String) -> Node:
	if panel.danger.section_dangerzone == null:
		return null
	var parent := panel.danger.section_dangerzone.get_parent()
	if parent == null:
		return null
	var section := parent.get_node_or_null("Modulations")
	if section == null:
		return null
	return section.find_child(node_name, true, false)


## What each area subscribes to in FEAGI now. Null when FEAGI does not answer.
func _read_modulator_subscriptions() -> Variant:
	var by_area: Array[PackedStringArray] = []
	for area in panel.cortical_area_refs.duplicate():
		var output: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(area.cortical_ID, false)
		if output == null or output.has_errored or not output.success:
			return null
		var record: Dictionary = output.decode_response_as_dict()
		var ids: Variant = record.get("modulators", null)
		if ids == null and record.get("properties", null) is Dictionary:
			ids = record["properties"].get("modulators", null)
		by_area.append(PackedStringArray(ids if ids is Array else []))
	return by_area


func modulator_chips() -> MappingEditorModulatorChips:
	return _modulations_node("ModulatorChips") as MappingEditorModulatorChips


## What the chips showed before the user changed them.
var shown_modulators: Array[String] = []
var is_sending_modulators: bool = false


## Several areas: the chips are the modulators that all of them listen to.
func _show_modulator_subscriptions() -> void:
	if not FeagiCore.can_interact_with_feagi() or is_sending_modulators:
		return
	var by_area: Variant = await _read_modulator_subscriptions()
	var chips := modulator_chips()
	if by_area == null or by_area.is_empty() or not is_inside_tree() or chips == null or is_sending_modulators:
		return
	shown_modulators = ModulationsSection.common_ids(by_area)
	var differ: bool = by_area.any(func(ids: PackedStringArray) -> bool: return ids.size() != shown_modulators.size())
	chips.placeholder_text = "Different for each area" if differ else MappingEditorModulatorChips.PLACEHOLDER_TEXT
	chips.set_ids(shown_modulators)
	chips.refresh_known_modulators()


var _modulators_changed_again: bool = false


## Also comes when the chips only read the list of modulators anew.
func _on_modulator_chips_changed() -> void:
	var wanted: Array[String] = modulator_chips().get_ids()
	if wanted == shown_modulators:
		return
	if is_sending_modulators:
		_modulators_changed_again = true
		return
	_modulators_changed_again = false
	is_sending_modulators = true
	var shown := shown_modulators
	shown_modulators = wanted
	var areas := panel.cortical_area_refs.duplicate()
	var by_area: Variant = await _read_modulator_subscriptions()
	if by_area == null:
		BV.NOTIF.add_notification("FEAGI did not answer. The modulators were not changed.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	else:
		FeagiCore.requests.changes.begin("modulator change of %s" % (areas[0].friendly_name if areas.size() == 1 else "%d areas" % areas.size()), panel)
		for i in areas.size():
			var ids := ModulationsSection.with_change(Array(by_area[i]), shown, wanted)
			if ids != Array(by_area[i]):
				await FeagiCore.requests.areas.update_cortical_area(areas[i].cortical_ID, {"modulators": ids})
		FeagiCore.requests.changes.end(panel)
	is_sending_modulators = false
	if _modulators_changed_again and by_area != null: # another one was picked meanwhile
		_on_modulator_chips_changed()
		return
	FeagiCore.requests.modulators.modulators_changed.emit() # shows what FEAGI has now
