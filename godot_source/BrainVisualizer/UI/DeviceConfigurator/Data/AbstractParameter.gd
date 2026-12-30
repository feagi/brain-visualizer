extends Resource
class_name AbstractParameter
## Abstract / base class for all Parameters

@export var label: StringName
@export var description: StringName
var value_type: Variant.Type

# NOTE: All [AbstractParameter] classes should have a value called "value" of their associated data type!

func _init() -> void:
	value_type = TYPE_NIL

## Creates the instance of the object given the JSON dict
static func create_from_template_JSON_dict(_JSON_dict: Dictionary) -> AbstractParameter:
	assert(false, "Method not overridden!")
	return null

## Given the dictionary for the parameter, returns the correct object generated and filled out
static func auto_create_from_template_JSON_dict(JSON_dict: Dictionary) -> AbstractParameter:
	if "type" not in JSON_dict:
		push_error("No type defined for given JSON!")
		return null
	match(JSON_dict["type"]):
		"string":
			return StringParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"boolean":
			return BooleanParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"integer":
			return IntegerParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"float":
			return FloatParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"percentage":
			return PercentageParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"vector3":
			return Vector3Parameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
		"object":
			return ObjectParameter.create_from_template_JSON_dict(JSON_dict).duplicate(true)
	push_error("Unknown paramter type %s!" % JSON_dict["type"])
	return null

func fill_in_metadata_from_template_JSON_dict(JSON_dict: Dictionary) -> void:
	if "label" in JSON_dict:
		label = JSON_dict["label"]
	if "description" in JSON_dict:
		description = JSON_dict["description"]

## Returns the parameter as a JSON formattable dict
func get_as_JSON_formatable_dict() -> Dictionary:
	return {label: _get_value_as_JSON()}

## Returns the value of the object in a format that can be written in a JSON. Should be overridden
func _get_value_as_JSON() -> Variant:
	assert(false, "Method not overridden!")
	return null
