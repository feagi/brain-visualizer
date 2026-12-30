extends AbstractLineInput
class_name FloatInput
## Text Box that use can input floats into

# useful properties inherited
# editable

# do not use the text_changed and text_submitted signals due top various limitations with them, unless you have a specific reason to

## Only emits if user changes the text THEN focuses off the textbox
signal float_confirmed(new_float: float)

## The float to start with
@export var initial_float: float = 0
@export var max_value: float = 9999999999.0
@export var min_value: float = -9999999999.0
@export var refuses_below_min: bool = false ## A typed number below [member min_value] is refused and the old one stays, instead of the lowest being used
@export var number_decimal_places: int = 3 ## 0: only whole numbers, others are rounded

var current_float: float:
	get: return previous_text.to_float()
	set(v):
		set_value_from_text(str(v))

func _ready():
	super()
	set_value_from_text(str(initial_float))
	gui_input.connect(_select_all_on_double_click)

func set_float(val: float) -> void: # used for signals
	current_float = val

## OVERRIDDEN: Only what is typed gets refused. A value that BV sets is shown as it is, also below the lowest that may be typed.
func set_value_from_text(input: String) -> void:
	if refuses_below_min and input.is_valid_float():
		_accept_text_change(_as_text(minf(input.to_float(), max_value)))
	else:
		super(input)

## OVERRIDDEN: Formats the input to something acceptable for the use, or returns an empty string if this isn't possible
func _set_input_text_valid(input_text: String) -> String:
	if input_text.is_valid_float():
		var full_float: float = input_text.to_float()
		if refuses_below_min and full_float < min_value:
			return ""
		return _as_text(clampf(full_float, min_value, max_value))
	return ""

func _as_text(value: float) -> String:
	return str(roundi(value)) if number_decimal_places == 0 else str(value).pad_decimals(number_decimal_places)

func _note_for(typed: String, used: String) -> String:
	if used == "" and typed.is_valid_float():
		return "%s is the lowest value allowed here. The old value stays." % String.num(min_value)
	if used == "":
		return "\"%s\" is not a number. The old value stays." % typed.left(20)
	if typed.to_float() < min_value or typed.to_float() > max_value:
		return "%s is the nearest value allowed here." % used
	if number_decimal_places == 0 and typed.to_float() != roundf(typed.to_float()):
		return "Only whole numbers can be used here, so this is now %s." % used
	return ""


func _proxy_emit_confirmed_value(value_as_string: String) -> void:
	float_confirmed.emit(value_as_string.to_float())
