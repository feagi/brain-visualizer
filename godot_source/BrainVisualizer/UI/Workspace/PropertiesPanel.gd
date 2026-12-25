extends PanelContainer
class_name PropertiesPanel
## The right side of the workspace. Shows [AdvancedCorticalProperties] for the selected areas and follows the selection.

const FOLLOW_DELAY_SEC: float = 0.08 ## A box select or Select All reports each area by itself

var _details: Button = null
var _shown: GenomeObject = null ## The one circuit or classifier that is selected
var _hint: Label
var _timer: Timer


func _init() -> void:
	name = "PropertiesPanel"
	theme_type_variation = &"WorkspacePanel"
	_hint = Label.new()
	_hint.text = "Select an area to see its properties"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_color_override("font_color", UIColors.TEXT_FAINT)
	var margin := MarginContainer.new() # the text wraps before it reaches the edges
	for side: StringName in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 16)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 12)
	box.add_child(_hint)
	_details = Button.new()
	_details.text = "Details..."
	_details.focus_mode = Control.FOCUS_NONE
	_details.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_details.visible = false
	_details.pressed.connect(_open_details)
	box.add_child(_details)
	margin.add_child(box)
	add_child(margin)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = FOLLOW_DELAY_SEC
	_timer.timeout.connect(_follow)
	add_child(_timer)


func _ready() -> void:
	BV.UI.selection_system.highlighted_objects_changed.connect(func(_objects: Array[GenomeObject]) -> void: _timer.start())
	BV.UI.workspace.area_changed.connect(func(_area: Rect2) -> void: _on_area_changed())


func _window() -> AdvancedCorticalProperties:
	return BV.WM.loaded_windows.get(AdvancedCorticalProperties.WINDOW_NAME, null) as AdvancedCorticalProperties


func follow() -> void:
	_timer.start()


func _follow() -> void:
	var selection: SelectionSystem = BV.UI.selection_system
	if not visible or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) \
			or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
		return
	var areas := selection.get_highlighted_cortical_areas()
	_shown = selection.get_highlighted()[0] if selection.get_highlighted().size() == 1 else null
	if _shown != null and not _shown.friendly_name_updated.is_connected(_show_name):
		_shown.friendly_name_updated.connect(_show_name.unbind(1))
	_details.visible = _shown is GenomeClassifier or (_shown is BrainRegion and not (_shown as BrainRegion).is_display_only)
	_hint.text = String(_shown.friendly_name) if _details.visible else \
			"Select an area to see its properties" if selection.get_highlighted().is_empty() else "Only areas have properties here"
	var window := _window()
	if areas.is_empty():
		if window != null:
			window.close_window()
	elif window == null or not window.shows_areas(areas):
		BV.WM.spawn_adv_cortical_properties(areas)


func _show_name() -> void:
	if _details.visible and is_instance_valid(_shown):
		_hint.text = String(_shown.friendly_name)


func _open_details() -> void:
	if not is_instance_valid(_shown):
		return
	if _shown is GenomeClassifier:
		BV.WM.spawn_edit_classifier(_shown as GenomeClassifier)
	elif _shown is BrainRegion:
		BV.WM.spawn_edit_region(_shown as BrainRegion)


func _on_area_changed() -> void:
	var window := _window()
	if visible:
		if window == null or not BV.UI.selection_system.get_highlighted_cortical_areas().is_empty(): # a new size alone closes nothing
			_timer.start()
	elif window != null and window.docked:
		window.close_window()
		return
	if window != null:
		window.fit_to_dock()
