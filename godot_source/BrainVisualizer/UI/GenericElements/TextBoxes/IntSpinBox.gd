extends SpinBox
class_name IntSpinBox

## Emitted when the user types in the spin LineEdit or commits a new value (arrows/wheel).
## Programmatic [method set_value_no_signal] does not emit this.
signal user_interacted()

var _default_min_size: Vector2
var _typed: String = ""

func _ready():
	if custom_minimum_size != Vector2(0,0):
		_default_min_size = custom_minimum_size
	var line: LineEdit = get_line_edit()
	if line != null:
		line.text_changed.connect(_on_line_text_changed)
		line.text_submitted.connect(_say_when_out_of_range)
		line.focus_exited.connect(func() -> void: _say_when_out_of_range(_typed))
	value_changed.connect(_on_value_changed_user)

func _apply_theme(new_theme: Theme) -> void:
	set_theme(new_theme)

func _on_line_text_changed(new_text: String) -> void:
	# Godot updates the LineEdit during set_value_no_signal; skip when text matches the committed value.
	if new_text.strip_edges() == str(int(value)):
		return
	_typed = new_text
	user_interacted.emit()

## As the other number fields do.
func _say_when_out_of_range(typed: String) -> void:
	_typed = ""
	explain(self, typed)


## For any number field with arrows. [param typed] is what the user wrote in it.
static func explain(field: SpinBox, typed: String) -> void:
	typed = typed.trim_prefix(field.prefix).trim_suffix(field.suffix).strip_edges()
	var bv: Node = field.get_node_or_null(^"/root/BV") if field.is_inside_tree() else null # by path: unit tests run without autoloads
	if bv != null and bv.NOTIF != null and typed.is_valid_float() and (typed.to_float() < field.min_value or typed.to_float() > field.max_value):
		bv.NOTIF.add_notification("%s is the nearest value allowed here." % String.num(clampf(typed.to_float(), field.min_value, field.max_value)).trim_suffix(".0"))


## The same for one that is not an [IntSpinBox].
static func explain_changes_of(field: SpinBox) -> void:
	var line := field.get_line_edit()
	var last := {"typed": ""}
	line.text_changed.connect(func(typed: String) -> void: last["typed"] = typed)
	var say := func(_text: String = "") -> void:
		explain(field, last["typed"])
		last["typed"] = ""
	line.text_submitted.connect(say)
	line.focus_exited.connect(say)

func _on_value_changed_user(_val: float) -> void:
	user_interacted.emit()
