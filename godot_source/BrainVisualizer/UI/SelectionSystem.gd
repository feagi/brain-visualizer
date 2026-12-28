extends RefCounted
class_name SelectionSystem


enum ERROR{
	NONE,
	ALREADY_HIGHLIGHTED,
	ALREADY_NOT_HIGHLIGHTED,
	OTHER,
}

enum SOURCE_CONTEXT {
	FROM_CIRCUIT_BUILDER_CLICK,
	FROM_CIRCUIT_BUILDER_DRAG,
	FROM_OBJECT_SELECTION_WINDOW,
	FROM_3D_SCENE,
	FROM_3D_SCENE_ON_PLATE,  ## Cortical area on another region's plate; relocate from within that region
	UNKNOWN
}

enum OVERRIDE_USECASE {
	QUICK_CONNECT,
	CORTICAL_PROPERTIES,
	CLASSIFIER_PROPERTIES,
	QUICK_CONNECT_NEURON,
	CORTICAL_INSPECTOR,
}


# Highlighting is mainly a visual thing, to show what objects will be selected
signal highlighted_objects_changed(objects: Array[GenomeObject])
signal highlighted_object_added(object: GenomeObject)
signal highlighted_object_removed(object: GenomeObject)
signal highlighted_cortical_area_added(area: AbstractCorticalArea)
signal highlighted_cortical_area_removed(area: AbstractCorticalArea)
signal highlighted_region_added(region: BrainRegion)
signal highlighted_region_removed(region: BrainRegion)

# Selection allows us to act upon a group of [GenomeObject]s globally
signal objects_selection_event_called(objects: Array[GenomeObject], context: SOURCE_CONTEXT, override_usecases: Array[OVERRIDE_USECASE])
signal cortical_area_voxel_selected(cortical_area_source: AbstractCorticalArea, voxel_local_coordinate: Vector3i)


var _highlighted_genome_objects: Array[GenomeObject] = []
var _override_use_cases: Array[OVERRIDE_USECASE] = []

func add_override_usecase(usecase: OVERRIDE_USECASE) -> void:
	if usecase in _override_use_cases:
		#ignore
		return
	_override_use_cases.append(usecase)

func remove_override_usecase(usecase: OVERRIDE_USECASE) -> void:
	var index: int = _override_use_cases.find(usecase)
	if index == -1:
		#ignore
		return
	_override_use_cases.remove_at(index)

func has_override_usecase(usecase: OVERRIDE_USECASE) -> bool:
	return usecase in _override_use_cases

func is_picking_for_a_window() -> bool:
	return OVERRIDE_USECASE.QUICK_CONNECT in _override_use_cases or OVERRIDE_USECASE.QUICK_CONNECT_NEURON in _override_use_cases

func clear_all_highlighted() -> void:
	var objects_to_clear: Array[GenomeObject] = _highlighted_genome_objects.duplicate()
	_highlighted_genome_objects = []
	for object in objects_to_clear:
		object.UI_set_highlighted_state(false)
		highlighted_object_removed.emit(object)
		if object is AbstractCorticalArea:
			highlighted_cortical_area_removed.emit(object as AbstractCorticalArea)
		elif object is BrainRegion:
			highlighted_region_removed.emit(object as BrainRegion)
	highlighted_objects_changed.emit(_highlighted_genome_objects)

## A circuit came or goes: nothing stays selected if it is selected, or something in it. Other selections are the user's to keep.
func clear_if_about(circuit: BrainRegion) -> void:
	for object in _highlighted_genome_objects:
		if object == circuit or object.current_parent_region == circuit:
			clear_all_highlighted()
			return


## Used on area removal: drops the area from the highlighted list and emits only SelectionSystem signals.
## Never calls back into the dying area (no UI_set_highlighted_state).
func drop_removed_area(area: AbstractCorticalArea) -> void:
	var search: int = _highlighted_genome_objects.find(area)
	if search == -1:
		return
	_highlighted_genome_objects.remove_at(search)
	highlighted_object_removed.emit(area)
	highlighted_cortical_area_removed.emit(area)
	highlighted_objects_changed.emit(_highlighted_genome_objects)

## The same for circuits and classifiers.
func drop_removed(objects: Array) -> void:
	for object: GenomeObject in objects:
		var search: int = _highlighted_genome_objects.find(object)
		if search == -1:
			continue
		_highlighted_genome_objects.remove_at(search)
		highlighted_object_removed.emit(object)
		if object is BrainRegion:
			highlighted_region_removed.emit(object as BrainRegion)
		highlighted_objects_changed.emit(_highlighted_genome_objects)


## Adds a group and tells the listeners of [signal highlighted_objects_changed] once, not once for each object.
func add_many_to_highlighted(objects: Array) -> void:
	var known: Dictionary = {}
	for object in _highlighted_genome_objects:
		known[object] = true
	var added: bool = false
	for object: GenomeObject in objects:
		if not known.has(object):
			known[object] = true
			_add(object)
			added = true
	if added:
		highlighted_objects_changed.emit(_highlighted_genome_objects)


func add_to_highlighted(genome_object: GenomeObject) -> ERROR:
	if genome_object in _highlighted_genome_objects:
		push_warning("FEAGI Selection: Attempted to highlighted already highlighted object %s!" % genome_object.genome_ID)
		return ERROR.ALREADY_HIGHLIGHTED
	_add(genome_object)
	highlighted_objects_changed.emit(_highlighted_genome_objects)
	return ERROR.NONE


func _add(genome_object: GenomeObject) -> void:
	SelectionActions.neurons_are_newest = false
	_highlighted_genome_objects.append(genome_object)
	genome_object.UI_set_highlighted_state(true)
	highlighted_object_added.emit(genome_object)
	if genome_object is AbstractCorticalArea:
		highlighted_cortical_area_added.emit(genome_object as AbstractCorticalArea)
	elif genome_object is BrainRegion:
		highlighted_region_added.emit(genome_object as BrainRegion)

func remove_from_highlighted(genome_object: GenomeObject) -> ERROR:
	var search: int = _highlighted_genome_objects.find(genome_object)
	if search == -1:
		push_warning("FEAGI Selection: Attempted to unhighlighted already unhighlighted object %s!" % genome_object.genome_ID)
		return ERROR.ALREADY_NOT_HIGHLIGHTED
	_highlighted_genome_objects.remove_at(search)
	genome_object.UI_set_highlighted_state(false)
	highlighted_object_removed.emit(genome_object)
	if genome_object is AbstractCorticalArea:
		highlighted_cortical_area_removed.emit(genome_object as AbstractCorticalArea)
	elif genome_object is BrainRegion:
		highlighted_region_removed.emit(genome_object as BrainRegion)
	highlighted_objects_changed.emit(_highlighted_genome_objects)
	return ERROR.NONE

func is_highlighted(genome_object: GenomeObject) -> bool:
	return genome_object in _highlighted_genome_objects

func get_highlighted() -> Array[GenomeObject]:
	return _highlighted_genome_objects.duplicate()

func has_highlighted_objects() -> bool:
	return not _highlighted_genome_objects.is_empty()

func get_highlighted_cortical_areas() -> Array[AbstractCorticalArea]:
	return GenomeObject.filter_cortical_areas(_highlighted_genome_objects)

## Generic object selection function
func select_objects(context: SOURCE_CONTEXT = SOURCE_CONTEXT.UNKNOWN, objects_to_select: Array[GenomeObject] = _highlighted_genome_objects) -> void:
	# Copies: whoever hears this may change the selection, and the next one still has to get what was selected
	objects_selection_event_called.emit(objects_to_select.duplicate(), context, _override_use_cases.duplicate())

func cortical_area_voxel_clicked(cortical_area_source: AbstractCorticalArea, voxel_local_coordinate: Vector3i) -> void:
	cortical_area_voxel_selected.emit(cortical_area_source, voxel_local_coordinate)
