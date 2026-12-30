extends HBoxContainer
class_name ScrollSectionGenericItem
## A generic Scroll item that supports any control

signal about_to_be_deleted(self_ref: ScrollSectionGenericItem)

var name_tag: StringName:
	get: return _name_tag

var _name_tag: StringName
var _control: Control

func setup(control: Control, key_to_lookup: Variant, name_tag: StringName) -> void:
	_control = control
	_name_tag = name_tag
	add_child(_control)
	move_child(_control, 0)

## Get the control that was created here
func get_control() -> Control:
	return _control

func set_highlighting(is_highlighted: bool) -> void:
	if (_control as Variant).has_method("set_highlighting"):
		(_control as Variant).set_highlighting(is_highlighted)
		return
	push_warning("UI: Included control has no 'is_highlighting' function! Skipping setting highlight state!")

func delete_this() -> void: # Hello?
	about_to_be_deleted.emit(self) # I'm gonna report you to Garry!
	queue_free()
