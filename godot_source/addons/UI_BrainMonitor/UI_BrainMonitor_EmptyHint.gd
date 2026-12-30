extends MarginContainer
class_name UI_BrainMonitor_EmptyHint
## Three ways to begin, in the view of a circuit that has nothing in it yet, and in the main view of a new project.

var _scene: UI_BrainMonitor_3DScene = null
var choices: Array[Button] = []
var _column: BoxContainer = null
const ROW_WIDTH: float = 520.0 ## Narrower than this, they stand under each other
var _circuit: BrainRegion = null ## The empty circuit that the first area goes into


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "EmptyHint"
	_scene = scene
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var column := BoxContainer.new()
	column.vertical = true
	column.add_theme_constant_override(&"separation", 12)
	column.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_theme_constant_override(&"margin_bottom", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	_column = column
	_add_choice(column, "Add an Area", "Neurons that work in this circuit (Shift+A)", _add_area)
	_add_choice(column, "Connect a Robot or Sensor", "Its inputs and outputs come into the brain", _connect_device)
	_add_choice(column, "Open an Example", "A small robot that drives toward light", func() -> void: BV.UI.genome_saver.open_example())


func _add_choice(column: BoxContainer, title: String, tip: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	column.add_child(button)
	choices.append(button)


func _process(_delta: float) -> void: # a hidden control goes on processing
	var circuit: BrainRegion = _scene.representing_region
	var in_main_view: bool = is_instance_valid(circuit) and circuit.is_root_region()
	if in_main_view: # there they stand in a row at the bottom, clear of what is drawn
		circuit = circuit.contained_regions[0] if _is_new_project(circuit) else null
	_column.vertical = not in_main_view or size.x < ROW_WIDTH
	_column.size_flags_vertical = Control.SIZE_SHRINK_END if in_main_view else Control.SIZE_SHRINK_CENTER
	_circuit = circuit
	visible = is_instance_valid(circuit) and not circuit.is_display_only \
		and circuit.contained_cortical_areas.is_empty() and circuit.contained_regions.is_empty() \
		and not (in_main_view and BV.UI.views.is_split_view_open()) \
		and not _scene.preview_placement.shows_a_preview() # something is being placed right behind the buttons


func _is_new_project(root: BrainRegion) -> bool:
	return root.contained_regions.size() == 1 and root.contained_cortical_areas.all(func(area: AbstractCorticalArea) -> bool:
		return AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID))


func _add_area() -> void:
	BV.WM.spawn_create_cortical_with_type_for_region(_circuit, AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM)


func _connect_device() -> void:
	var types := AbstractCorticalArea.CORTICAL_AREA_TYPE
	BV.WM.spawn_popup(ConfigurablePopupDefinition.new("Connect a Robot or Sensor",
		"Start the robot or sensor in Neurorobotics Studio, or run its controller from github.com/feagi/embodiment-controllers. When it connects, its inputs and outputs appear in the main view.\n\nWithout one, you can add an input or an output yourself.", [
		ConfigurablePopupDefinition.create_action_button(func() -> void: BV.WM.spawn_create_cortical_with_type(types.IPU), "Add Input Area"),
		ConfigurablePopupDefinition.create_action_button(func() -> void: BV.WM.spawn_create_cortical_with_type(types.OPU), "Add Output Area"),
		ConfigurablePopupDefinition.create_close_button("Close")] as Array[ConfigurablePopupButtonDefinition]))
