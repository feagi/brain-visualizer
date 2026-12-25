extends PanelContainer
class_name PropertiesPanel
## The right side of the workspace. Shows [AdvancedCorticalProperties] for the selected areas and follows the selection.

const FOLLOW_DELAY_SEC: float = 0.08 ## A box select or Select All reports each area by itself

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
	margin.add_child(_hint)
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


func _follow() -> void:
	var selection: SelectionSystem = BV.UI.selection_system
	if not visible or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) \
			or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
		return
	var areas := selection.get_highlighted_cortical_areas()
	_hint.text = "Select an area to see its properties" if selection.get_highlighted().is_empty() \
			else "Only areas have properties here. Right click a circuit for its details"
	var window := _window()
	if areas.is_empty():
		if window != null:
			window.close_window()
	elif window == null or not window.shows_areas(areas):
		BV.WM.spawn_adv_cortical_properties(areas)


func _on_area_changed() -> void:
	var window := _window()
	if visible:
		_timer.start()
	elif window != null and window.docked:
		window.close_window()
		return
	if window != null:
		window.fit_to_dock()
