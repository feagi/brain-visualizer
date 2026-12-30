extends PanelContainer
class_name PropertiesPanel
## The right side of the workspace. Shows the properties of the selected areas, circuit or classifier and follows the selection.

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
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 12)
	box.add_child(_hint)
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


func ask(text: String) -> void:
	_hint.text = text
	if _window() != null:
		_window().request_close_window()
	_show_details(null)


func _follow() -> void:
	var selection: SelectionSystem = BV.UI.selection_system
	if not visible or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) \
			or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
		return
	var areas := selection.get_highlighted_cortical_areas()
	var selected: Array[GenomeObject] = selection.get_highlighted()
	var open := _window()
	if open != null and open.has_unsaved_changes() and (areas.is_empty() or not open.shows_areas(areas)):
		open.ask_to_discard_changes(func() -> void: # nothing else is shown until the user has answered
			open.close_window()
			follow())
		return
	_hint.text = "Select an area or a circuit to see its properties" if selected.is_empty() else "Select one circuit to see its properties"
	_show_details(selected[0] if selected.size() == 1 else null)
	var window := _window()
	if areas.is_empty():
		if window != null:
			window.close_window()
	elif window == null or not window.shows_areas(areas):
		BV.WM.spawn_adv_cortical_properties(areas)


## The details of circuits and classifiers that stand in this panel.
func _open_details() -> Array[BaseDraggableWindow]:
	var open: Array[BaseDraggableWindow] = []
	for window: Variant in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is BaseDraggableWindow and (window as BaseDraggableWindow).docks and (window as BaseDraggableWindow).docked:
			open.append(window)
	return open


func _show_details(object: GenomeObject) -> void:
	for window in _open_details():
		if object != null and window.shows_object(object):
			return
		if window.has_unsaved_changes(): # nothing else is shown until the user has answered
			window.ask_to_discard_changes(func() -> void:
				window.close_window()
				follow())
			return
		window.close_window()
	if object is GenomeClassifier:
		BV.WM.spawn_edit_classifier(object as GenomeClassifier)
	elif object is BrainRegion and not (object as BrainRegion).is_display_only and not (object as BrainRegion).is_root_region():
		BV.WM.spawn_edit_region(object as BrainRegion)


func _on_area_changed() -> void:
	var window := _window()
	if not visible:
		for details in _open_details():
			if not details.has_unsaved_changes(): # one with edits becomes a window of its own
				details.close_window()
	if visible:
		if (window == null and _open_details().is_empty()) or not BV.UI.selection_system.get_highlighted_cortical_areas().is_empty(): # a new size alone closes nothing
			_timer.start()
	elif window != null and window.docked and not window.has_unsaved_changes(): # one with edits becomes a window of its own
		window.close_window()
		return
	if window != null:
		window.fit_to_dock()
