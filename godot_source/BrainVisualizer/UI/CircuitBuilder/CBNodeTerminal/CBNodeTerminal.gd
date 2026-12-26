extends HBoxContainer
class_name CBNodeTerminal

signal terminal_about_to_be_deleted() 

enum TYPE {
	INPUT,
	OUTPUT,
	RECURSIVE,
	INPUT_OPEN,
	OUTPUT_OPEN
}

var terminal_type: TYPE:
	get: return _terminal_type
var active_port: CBNodePort:
	get: return _active_port
var button: Button:
	get: return _button

var _terminal_type: TYPE ## The type of terminal
var _active_port: CBNodePort = null # becomes valid after setup
## Index among this node's input ports, or among its output ports. -1 until the slot is assigned.
var graph_port_index: int = -1
var graph_port_is_input: bool = true

var _tex_input: CBNodePort
var _tex_output: CBNodePort
var _tex_recursive: CBNodePort
var _button: Button
var _parent_node: CBNodeConnectableBase

func setup(terminal_type_: TYPE, terminal_text: StringName, parent_node: CBNodeConnectableBase, signal_to_report_updated_position: Signal):
	_tex_input = $input
	_tex_output = $output
	_tex_recursive = $recurse
	_button = $Button
	_parent_node = parent_node
	
	_terminal_type = terminal_type_
	update_text(terminal_text)
	mouse_filter = Control.MOUSE_FILTER_PASS # what the row itself doesn't use belongs to the box
	_button.mouse_filter = Control.MOUSE_FILTER_PASS
	match(_terminal_type):
		TYPE.RECURSIVE:
			_tex_recursive.visible = true
			_active_port = _tex_recursive
			_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
			_button.pressed.connect(_recursive_button_mapping_window_call)
		TYPE.INPUT:
			_tex_input.visible = true
			_active_port = _tex_input
			_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		TYPE.OUTPUT:
			_tex_output.visible = true
			_active_port = _tex_output
			_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		TYPE.INPUT_OPEN:
			_tex_input.visible = true
			_tex_input.texture = load("res://BrainVisualizer/UI/CircuitBuilder/Resources/Ports/cb-port-ring.png")
			_active_port = _tex_input
			_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			
		TYPE.OUTPUT_OPEN:
			_tex_output.visible = true
			_active_port = _tex_output
			_tex_output.texture = load("res://BrainVisualizer/UI/CircuitBuilder/Resources/Ports/cb-port-ring.png")
			_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
			
	_tex_input.visible = false
	_tex_output.visible = false
	_tex_recursive.visible = false
	_add_port_gutter(_terminal_type == TYPE.OUTPUT or _terminal_type == TYPE.OUTPUT_OPEN)
	_active_port.setup(parent_node, signal_to_report_updated_position)
	_active_port.use_graph_slot()
	_active_port.deletion_requested.connect(_port_reporting_deletion)


## Keeps the label clear of the port dot, which is drawn on the row edge.
func _add_port_gutter(at_end: bool) -> void:
	var gutter := Control.new()
	gutter.name = "PortGutter"
	gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gutter.custom_minimum_size = Vector2(GraphNodeStyle.PORT_ICON_PX, 0)
	add_child(gutter)
	if not at_end:
		move_child(gutter, 0)


## Called when this row's slot is created or when an earlier row is added or removed.
func assign_graph_port(input_side: bool, port_index: int) -> void:
	graph_port_is_input = input_side
	graph_port_index = port_index


func update_text(new_text: StringName) -> void:
	_button.text = new_text


## The row shows the name of [param object], also after that is renamed.
func follow_name_of(object: GenomeObject) -> void:
	if object != null:
		object.friendly_name_updated.connect(update_text)

## In the case of open ports, register the partial mapping such that this port doesnt need to be instructed by a [CBLineInterTerminal] to do things
func register_partial_mapping(partial_mapping: PartialMappingSet) -> void:
	partial_mapping.mappings_about_to_be_deleted.connect(_port_reporting_deletion)

func _port_reporting_deletion() -> void:
	terminal_about_to_be_deleted.emit()
	queue_free()

func _recursive_button_mapping_window_call() -> void:
	if !_parent_node is CBNodeCorticalArea:
		return
	var area: AbstractCorticalArea = (_parent_node as CBNodeCorticalArea).representing_cortical_area
	BV.WM.spawn_mapping_editor(area, area)
