extends GenomeDropDown
class_name CorticalDropDown
## Cortical areas in the order of the alphabet, all of them or those of some types.

signal user_selected_cortical_area(cortical_area_reference: AbstractCorticalArea)

var _only_types: Array[AbstractCorticalArea.CORTICAL_AREA_TYPE] = [] ## Areas that are added later join the list only when they are of these. Empty: all


func _follow_cache() -> void:
	list_all_cached_areas()
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(_remove)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_added.connect(_cortical_area_was_added_to_cache)


func list_all_cached_areas() -> void:
	_only_types = []
	_list_sorted(FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values())


func list_cortical_area_types(types_to_show: Array[AbstractCorticalArea.CORTICAL_AREA_TYPE]) -> void:
	_only_types = types_to_show
	var areas: Array = []
	for type: AbstractCorticalArea.CORTICAL_AREA_TYPE in types_to_show:
		areas.append_array(FeagiCore.feagi_local_cache.cortical_areas.search_for_available_cortical_areas_by_type(type))
	_list_sorted(areas)


## Null when none is chosen.
func get_selected_cortical_area() -> AbstractCorticalArea:
	return _selected_item() as AbstractCorticalArea


func set_selected_cortical_area(area: AbstractCorticalArea) -> void:
	_select_item(area)


func _cortical_area_was_added_to_cache(area: AbstractCorticalArea) -> void:
	if area not in _listed and (_only_types.is_empty() or area.cortical_type in _only_types):
		_list_sorted(_listed + [area])


func _on_renamed(area: Variant) -> void:
	if area in _listed:
		_list_sorted(_listed.duplicate())


func _list_sorted(areas: Array) -> void:
	areas.sort_custom(func(a: AbstractCorticalArea, b: AbstractCorticalArea) -> bool:
		return _name_of(a).to_lower() < _name_of(b).to_lower())
	_list(areas, true)


func _name_of(area: Variant) -> String:
	return (area as AbstractCorticalArea).friendly_name


func _id_of(area: Variant) -> StringName:
	return (area as AbstractCorticalArea).cortical_ID


func _user_picked(area: Variant) -> void:
	user_selected_cortical_area.emit(area)
