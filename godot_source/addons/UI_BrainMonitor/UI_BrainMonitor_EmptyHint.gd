extends CenterContainer
class_name UI_BrainMonitor_EmptyHint
## Three ways to begin, in the view of a circuit that has nothing in it yet.

var _scene: UI_BrainMonitor_3DScene = null
var choices: Array[Button] = []


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "EmptyHint"
	_scene = scene
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	_add_choice(column, "Add an Area", "Neurons that work in this circuit (Shift+A)", _add_area)
	_add_choice(column, "Connect a Robot or Sensor", "Its inputs and outputs come into the brain", _connect_device)
	_add_choice(column, "Open an Example", "A small robot that drives toward light", func() -> void: BV.UI.genome_saver.open_example())


func _add_choice(column: VBoxContainer, title: String, tip: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	column.add_child(button)
	choices.append(button)


func _process(_delta: float) -> void: # a hidden control goes on processing
	var circuit: BrainRegion = _scene.representing_region
	visible = is_instance_valid(circuit) and not circuit.is_root_region() and not circuit.is_display_only \
		and circuit.contained_cortical_areas.is_empty() and circuit.contained_regions.is_empty() \
		and _scene.preview_placement.active_preview_indicators.is_empty() and _scene.preview_placement.active_previews.is_empty() # something is being placed right behind the buttons


func _add_area() -> void:
	BV.WM.spawn_create_cortical_with_type_for_region(_scene.representing_region, AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM)


func _connect_device() -> void:
	var types := AbstractCorticalArea.CORTICAL_AREA_TYPE
	BV.WM.spawn_popup(ConfigurablePopupDefinition.new("Connect a Robot or Sensor",
		"Start the robot or sensor in Neurorobotics Studio, or run its controller from github.com/feagi/embodiment-controllers. When it connects, its inputs and outputs appear in the main view.\n\nWithout one, you can add an input or an output yourself.", [
		ConfigurablePopupDefinition.create_action_button(func() -> void: BV.WM.spawn_create_cortical_with_type(types.IPU), "Add Input Area"),
		ConfigurablePopupDefinition.create_action_button(func() -> void: BV.WM.spawn_create_cortical_with_type(types.OPU), "Add Output Area"),
		ConfigurablePopupDefinition.create_close_button("Close")] as Array[ConfigurablePopupButtonDefinition]))
