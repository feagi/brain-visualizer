extends VBoxContainer
class_name ElementMorphologyCompositeView

var composite_seed: Vector3i:
	get: return _seed.current_vector
	set(v): _seed.current_vector = v

var patternX: Vector2i:
	get: return _patternX.current_vector
	set(v): _patternX.current_vector = v

var patternY: Vector2i:
	get: return _patternY.current_vector
	set(v): _patternY.current_vector = v

var patternZ: Vector2i:
	get: return _patternZ.current_vector
	set(v): _patternZ.current_vector = v

var mapped_morphology: BaseMorphology:
	get: return _mapped_morphology.get_selected_morphology()
	set(v): _mapped_morphology.set_selected_morphology(v)

var _seed: Vector3iField
var _patternX: Vector2iField
var _patternY: Vector2iField
var _patternZ: Vector2iField
var _mapped_morphology: MorphologyDropDown
var _internal_class: BaseMorphology.MORPHOLOGY_INTERNAL_CLASS = BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM
var _is_UI_editable: bool


func _ready() -> void:
	_seed = $Seed/Seed_Vector
	_patternX = $Patterns/X/X
	_patternY = $Patterns/Y/Y
	_patternZ = $Patterns/Z/Z
	_mapped_morphology = $mapper/MorphologyDropDown

func setup(allow_editing_if_morphology_editable: bool) -> void:
	_is_UI_editable = allow_editing_if_morphology_editable

## The values shown now: "send" updates the rule of a given name with them, "show" puts them back on screen.
func capture_edit() -> Dictionary:
	var seed_vector: Vector3i = _seed.current_vector
	var vector_field: Array[Vector2i] = [_patternX.current_vector, _patternY.current_vector, _patternZ.current_vector]
	var mapped: StringName = _mapped_morphology.get_selected_morphology_name()
	return {
		"send": FeagiCore.requests.morphologies.update_composite_morphology.bind(seed_vector, vector_field, mapped),
		"show": func() -> void:
			_seed.current_vector = seed_vector
			_patternX.current_vector = vector_field[0]
			_patternY.current_vector = vector_field[1]
			_patternZ.current_vector = vector_field[2]
			_mapped_morphology.set_selected_morphology_by_name(mapped),
	}

func request_feag_to_create_morphology(morphology_name: StringName) -> void:
	var vector_field: Array[Vector2i] = [_patternX.current_vector, _patternY.current_vector, _patternZ.current_vector]
	FeagiCore.requests.morphologies.add_composite_morphology(morphology_name, _seed.current_vector, vector_field, _mapped_morphology.get_selected_morphology_name())

## Overwrite the current UI view with a [CompositeMorphology] object
func set_from_composite_morphology(composite: CompositeMorphology) -> void:
	composite_seed = composite.source_seed
	_internal_class = composite.internal_class
	if composite.is_placeholder_data:
		# Placeholder data implies that the mapped morphology is invalid. set dropdown to blank
		_mapped_morphology.deselect_all()
		return
	patternX = composite.source_pattern[0]
	patternY = composite.source_pattern[1]
	patternZ = composite.source_pattern[2]
	_mapped_morphology.set_selected_morphology_by_name(composite.mapper_morphology_name)
	var can_edit: bool = _determine_boolean_editability(composite.get_latest_known_editability())
	_set_editable(can_edit)

## Defines if UI view is editable
func _set_editable(editable: bool) -> void:
	_seed.editable = editable
	_patternX.editable = editable
	_patternY.editable = editable
	_patternZ.editable = editable
	_mapped_morphology.disabled = !editable
	
func _determine_boolean_editability(editability: BaseMorphology.EDITABILITY) -> bool:
	if !_is_UI_editable:
		return false
	match editability:
		BaseMorphology.EDITABILITY.IS_EDITABLE:
			return true
		BaseMorphology.EDITABILITY.WARNING_EDITABLE_USED:
			return true
		_: # any thing else
			return false
