extends RefCounted

const ModulationsSection = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/CorticalModulationsSection.gd")


static func run() -> int:
	return _test_modulators_panel_matches_other_sections()


static func root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


static func _test_modulators_panel_matches_other_sections() -> int:
	var failures := 0
	var section: VerticalCollapsibleHiding = ModulationsSection.build()
	if section == null:
		push_error("modulators section builder returned nothing")
		return 1
	root().add_child(section)
	if not section is VerticalCollapsibleHiding:
		push_error("modulators section must be a VerticalCollapsibleHiding panel")
		failures += 1
	if section.start_open or section.is_open:
		push_error("modulators section must start collapsed like the other property panels")
		failures += 1
	var title := section.get_node_or_null("VerticalCollapsible/HBoxContainer/Section_Title") as Label
	if title == null or title.text != "Modulators" or title.theme_type_variation != &"Label_Header":
		push_error("modulators header must use the shared section title")
		failures += 1
	var body := section.get_node_or_null("VerticalCollapsible/PanelContainer") as PanelContainer
	if body == null or body.visible:
		push_error("modulator internals must stay hidden until the panel is expanded")
		failures += 1
	var rows := section.get_node_or_null("VerticalCollapsible/PanelContainer/PutThingsHere/CorticalPropertiesModulators") as VBoxContainer
	if rows == null:
		push_error("modulator fields must live inside PutThingsHere")
		failures += 1
		section.queue_free()
		return failures
	if not rows.get_node_or_null("ModulatorChips") is MappingEditorModulatorChips:
		push_error("the section must list modulators as the Mapping Editor does")
		failures += 1
	failures += _test_changes()
	section.is_open = true
	if body != null and not body.visible:
		push_error("expanding the modulators panel must reveal its internals")
		failures += 1
	failures += _test_expand_button_copies_sibling_size(section)
	section.queue_free()
	return failures


## Only what the user added or removed changes. An area keeps what the others do not have.
static func _test_changes() -> int:
	var failures := 0
	if ModulationsSection.common_ids([PackedStringArray(["a", "b"]), PackedStringArray(["b", "c"])]) != (["b"] as Array[String]) or not ModulationsSection.common_ids([]).is_empty():
		push_error("only modulators of every area are common")
		failures += 1
	if ModulationsSection.with_change(["a", "b"], ["b"], ["b", "d"]) != ["a", "b", "d"]:
		push_error("adding one keeps the rest")
		failures += 1
	if ModulationsSection.with_change(["a", "b"], ["b"], []) != ["a"]:
		push_error("removing one keeps what was not shown")
		failures += 1
	if "memory.freeze" in ModulationsSection.types_for([null]):
		push_error("memory modulators are for memory areas")
		failures += 1
	return failures


static func _test_expand_button_copies_sibling_size(section: VerticalCollapsibleHiding) -> int:
	var toggle := section.get_node_or_null("VerticalCollapsible/HBoxContainer/Collapsible_Toggle") as TextureButton
	if toggle == null:
		push_error("modulators panel is missing its expand button")
		return 1
	var scene_size := toggle.custom_minimum_size
	var reference := TextureButton.new()
	reference.custom_minimum_size = scene_size + Vector2(32, 32)
	ModulationsSection.match_expand_button(section, reference)
	reference.free()
	if toggle.custom_minimum_size != scene_size + Vector2(32, 32):
		push_error("modulators expand button must copy the theme-scaled size used by the other panels, got %s" % toggle.custom_minimum_size)
		return 1
	return 0
