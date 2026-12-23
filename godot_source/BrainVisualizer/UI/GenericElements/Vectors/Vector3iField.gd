extends BoxContainer
class_name Vector3iField

signal user_updated_vector(new_vector3: Vector3i)
signal user_interacted()

@export var label_x_text: StringName = &"X"
@export var label_y_text: StringName = &"Y"
@export var label_z_text: StringName = &"Z"
@export var int_x_prefix: StringName
@export var int_y_prefix: StringName
@export var int_z_prefix: StringName
@export var int_x_suffix: StringName
@export var int_y_suffix: StringName
@export var int_z_suffix: StringName
@export var int_x_max: int = 9999999999
@export var int_y_max: int = 9999999999
@export var int_z_max: int = 9999999999
@export var int_x_min: int = -9999999999
@export var int_y_min: int = -9999999999
@export var int_z_min: int = -9999999999
@export var initial_vector: Vector3i
@export var initial_editable: bool = true

var current_vector: Vector3i:
	get: return Vector3i(_field_x.current_int, _field_y.current_int, _field_z.current_int)
	set(v):
		_field_x.current_int = v.x
		_field_y.current_int = v.y
		_field_z.current_int = v.z

## Shows what [param values] have in common. An axis on which they differ gets a "*" and stays as it is until the user types.
func set_common(values: Array[Vector3i]) -> void:
	current_vector = values[0]
	for axis in 3:
		if values.any(func(value: Vector3i) -> bool: return value[axis] != values[0][axis]):
			[_field_x, _field_y, _field_z][axis].set_text_as_invalid()


## [param value] with every axis that says something put in.
func put_into(value: Vector3i) -> Vector3i:
	for axis in 3:
		if [_field_x, _field_y, _field_z][axis].previous_text.is_valid_int():
			value[axis] = current_vector[axis]
	return value


var editable: bool:
	get: return _editable
	set(v):
		_editable = v
		_field_x.editable = v
		_field_y.editable = v
		_field_z.editable = v

var _field_x: IntInput
var _field_y: IntInput
var _field_z: IntInput
var _editable: bool = true

func _ready():
	$HBoxContainer/LabelX.text = label_x_text
	$HBoxContainer2/LabelY.text = label_y_text
	$HBoxContainer3/LabelZ.text = label_z_text
	# Hide label slots when empty so line edits align with the column left edge (mapping editor, etc.).
	$HBoxContainer/LabelX.visible = not label_x_text.is_empty()
	$HBoxContainer2/LabelY.visible = not label_y_text.is_empty()
	$HBoxContainer3/LabelZ.visible = not label_z_text.is_empty()

	_field_x = $HBoxContainer/IntX
	_field_y = $HBoxContainer2/IntY
	_field_z = $HBoxContainer3/IntZ

	_field_x.prefix = int_x_prefix
	_field_x.suffix = int_x_suffix
	_field_x.max_value = int_x_max
	_field_x.min_value = int_x_min
	_field_y.prefix = int_y_prefix
	_field_y.suffix = int_y_suffix
	_field_y.max_value = int_y_max
	_field_y.min_value = int_y_min
	_field_z.prefix = int_z_prefix
	_field_z.suffix = int_z_suffix
	_field_z.max_value = int_z_max
	_field_z.min_value = int_z_min

	current_vector = initial_vector

	_field_x.int_confirmed.connect(_emit_new_vector)
	_field_y.int_confirmed.connect(_emit_new_vector)
	_field_z.int_confirmed.connect(_emit_new_vector)
	
	_field_x.user_interacted.connect(_emit_interaction)
	_field_y.user_interacted.connect(_emit_interaction)
	_field_z.user_interacted.connect(_emit_interaction)
	
	editable = initial_editable

func _emit_new_vector(_dont_care: int) -> void:
	user_updated_vector.emit(current_vector)

func _emit_interaction():
	user_interacted.emit()
