extends AbstractLineInput
class_name PatternValInput
## Text Box that user can input [PatternVal] into.
## Accepts: integers, *, ?, !, ?+, ?-, ?+=, ?-=, ?+N, ?-N, ?-A:?+B, N..M

# useful properties inherited
# editable
# max_length

# do not use the text_changed and text_submitted signals due top various limitations with them, unless you have a specific reason to

## Only emits if user changes the text THEN focuses off the textbox
signal patternval_confirmed(new_patternval: PatternVal)

## due to godot limitations, can only use int here
@export var intial_patternval: int
## When value is a plain integer (exact coordinate), enforce minimum.
## Does not apply to offset/range patterns which encode relative values.
@export var min_int_value: int = -999999

var current_patternval: PatternVal:
	get:
		return PatternVal.new(previous_text.strip_edges())
	set(v):
		var val_to_set: PatternVal = v
		if val_to_set.isInt and int(val_to_set.data) < min_int_value:
			val_to_set = PatternVal.new(min_int_value)
		set_value_from_text(val_to_set.as_StringName)



func _ready():
	super()
	set_value_from_text(str(intial_patternval))

func set_pattern_val(val: PatternVal) -> void:
	current_patternval = val

## OVERRIDDEN: Formats the input to something acceptable for the use, or returns an empty string if this isn't possible
func _set_input_text_valid(input_text: String) -> String:
	if PatternVal.can_be_PatternVal(input_text):
		return input_text
	return ""

func _note_for(typed: String, used: String) -> String:
	if used == "":
		return "\"%s\" is not a position in a pattern, so %s stays. A range is written 1..98; * is every position and ? is the same as in the source." % [typed.left(20), previous_text]
	if used.is_valid_int() and used.to_int() < min_int_value:
		return "%s is the nearest value allowed here." % min_int_value
	return ""


func _proxy_emit_confirmed_value(value_as_string: String) -> void:
	var pv: PatternVal = PatternVal.new(value_as_string)
	if pv.isInt and int(pv.data) < min_int_value:
		pv = PatternVal.new(min_int_value)
		set_value_from_text(str(min_int_value))
	patternval_confirmed.emit(pv)
