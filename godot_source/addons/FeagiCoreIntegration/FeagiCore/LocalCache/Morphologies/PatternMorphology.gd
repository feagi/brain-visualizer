extends BaseMorphology
class_name PatternMorphology
## BaseMorphology of type Pattern

## Unpacked when first read. A big brain has over a hundred thousand pattern rows, nine objects each: 2 GB when all are unpacked.
var patterns: Array[PatternVector3Pairs]:
	get:
		if not _packed.is_empty():
			_patterns = PatternVector3Pairs.raw_pattern_nested_array_to_array_of_PatternVector3s(bytes_to_var(_packed))
			_packed = PackedByteArray()
		return _patterns
	set(value):
		_packed = PackedByteArray()
		_patterns = value

var _patterns: Array[PatternVector3Pairs] = []
var _packed: PackedByteArray = [] ## The rows as FEAGI sent them, until someone reads them

func _init(morphology_name: StringName, is_using_placeholder_data: bool, feagi_defined_internal_class: MORPHOLOGY_INTERNAL_CLASS, morphology_patterns: Array[PatternVector3Pairs]):
	super(morphology_name, is_using_placeholder_data, feagi_defined_internal_class)
	type = MORPHOLOGY_TYPE.PATTERNS
	patterns = morphology_patterns

## Takes the rows as FEAGI sends them, without unpacking them.
func keep_raw(raw_patterns: Array) -> void:
	_patterns = []
	_packed = PackedByteArray() if raw_patterns.is_empty() else var_to_bytes(raw_patterns)

## Called by FEAGI when updating a morphology definition (when type is consistent)
func feagi_update(parameter_value: Dictionary, retrieved_internal_class: MORPHOLOGY_INTERNAL_CLASS) -> void:
	keep_raw(parameter_value["patterns"])
	super(parameter_value , retrieved_internal_class )

## Used when we update values and Feagi confirms it
func feagi_confirmed_value_update(new_patterns: Array[PatternVector3Pairs]) -> void:
	patterns = new_patterns
	numerical_properties_updated.emit(self)

func to_dictionary() -> Dictionary:
	return {
		"patterns": FEAGIUtils.array_of_PatternVector3Pairs_to_array_of_array_of_array_of_array_of_elements(patterns)
	}
