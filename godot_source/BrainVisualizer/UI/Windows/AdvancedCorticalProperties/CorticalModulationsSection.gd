extends RefCounted
## Collapsible Modulators panel for cortical area properties: the modulators these areas listen to, as in the Mapping Editor.


const _COLLAPSIBLE_SECTION_SCENE: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Collapsable/VerticalCollapsibleHiding.tscn")
const NEURO_TYPES: Array[String] = ["neuro.firing_threshold", "neuro.leak", "neuro.firing_probability"]
const MEMORY_TYPES: Array[String] = ["memory.formation", "memory.freeze", "memory.capture", "memory.forget"]
const FIELD_HEIGHT_PX: float = 32.0


## Memory modulators do nothing in an area without memories.
static func types_for(areas: Array) -> Array[String]:
	var types: Array[String] = NEURO_TYPES.duplicate()
	if not areas.is_empty() and areas.all(func(area: Variant) -> bool: return area is MemoryCorticalArea):
		types.append_array(MEMORY_TYPES)
	return types


## The modulators that every area listens to, in the order of the first one. [param by_area]: a list of ids for each area.
static func common_ids(by_area: Array) -> Array[String]:
	var common: Array[String] = []
	for id: String in (by_area[0] if not by_area.is_empty() else []):
		if by_area.all(func(ids: Variant) -> bool: return id in ids):
			common.append(id)
	return common


## What [param had] becomes when the list the user sees went from [param shown] to [param wanted]. What is not in that list stays.
static func with_change(had: Array, shown: Array, wanted: Array) -> Array:
	var ids := had.filter(func(id: String) -> bool: return id in wanted or id not in shown)
	for id: String in wanted:
		if id not in shown and id not in ids:
			ids.append(id)
	return ids


## Builds the Modulators panel. Caller places it and connects the action buttons.
static func build() -> VerticalCollapsibleHiding:
	var section := _COLLAPSIBLE_SECTION_SCENE.instantiate() as VerticalCollapsibleHiding
	section.name = "Modulations"
	section.start_open = false
	section.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var title := section.get_node("VerticalCollapsible/HBoxContainer/Section_Title") as Label
	title.text = "Modulators"
	title.theme_type_variation = &"Label_Header"
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var body_host := section.get_node("VerticalCollapsible/PanelContainer/PutThingsHere") as MarginContainer
	var rows := VBoxContainer.new()
	rows.name = "CorticalPropertiesModulators"
	body_host.add_child(rows)

	var chips := MappingEditorModulatorChips.new()
	chips.name = "ModulatorChips"
	chips.add_tooltip = "Let a modulator act on this area"
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(chips)
	return section


## Copies the expand arrow size from a theme-scaled sibling toggle.
static func match_expand_button(section: Node, reference: TextureButton) -> void:
	if section == null or reference == null:
		return
	var toggle := section.get_node_or_null("VerticalCollapsible/HBoxContainer/Collapsible_Toggle") as TextureButton
	if toggle == null:
		return
	toggle.custom_minimum_size = reference.custom_minimum_size
