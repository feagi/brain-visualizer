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
	typed = typed.trim_prefix(prefix).trim_suffix(suffix).strip_edges()
	var bv: Node = get_node_or_null(^"/root/BV") if is_inside_tree() else null # by path: unit tests run without autoloads
	if bv != null and bv.NOTIF != null and typed.is_valid_float() and (typed.to_float() < min_value or typed.to_float() > max_value):
		bv.NOTIF.add_notification("%d is the nearest value allowed here." % int(clampf(typed.to_float(), min_value, max_value)))

func _on_value_changed_user(_val: float) -> void:
	user_interacted.emit()
