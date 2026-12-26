extends GenomeDropDown
class_name MorphologyDropDown
## Connectivity rules: all of them, or those that a mapping may use.

signal user_selected_morphology(morphology_reference: BaseMorphology)

const MORPHOLOGY_DISPLAY_NAME_OVERRIDES := {
	&"episodic_memory": "Episodic Memory",
	&"episodic_scan": "Episodic Scan",
	&"associative_memory": "Associative Memory",
	&"classifier_sample": "Classifier Sample",
	&"classifier_class": "Classifier Class",
}

## Restricted lists stay restricted. A later catalog reload must not append the other rules.
var _listing_locked: bool = false


func _follow_cache() -> void:
	reload_available_morphologies()
	var morphologies: MorphologiesCache = FeagiCore.feagi_local_cache.morphologies
	morphologies.morphology_about_to_be_removed.connect(_remove)
	morphologies.morphology_added.connect(func(morphology: BaseMorphology) -> void:
		if not _listing_locked:
			_add(morphology))
	morphologies.morphology_renamed.connect(_morphology_was_renamed_in_cache)
	FeagiCore.feagi_local_cache.morphologies_reloaded.connect(func() -> void:
		if not _listing_locked:
			reload_available_morphologies())


func reload_available_morphologies() -> void:
	_listing_locked = false
	var morphologies: Array = FeagiCore.feagi_local_cache.morphologies.available_morphologies.values()
	morphologies.sort_custom(func(a: BaseMorphology, b: BaseMorphology) -> bool: return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	_list(morphologies, true)


## Lists only these from now on.
func overwrite_morphologies(allowed: Array[BaseMorphology]) -> void:
	_listing_locked = true
	_list(allowed, false)


func remove_morphology(morphology: BaseMorphology) -> void:
	_remove(morphology)


## A [NullMorphology] when none is chosen.
func get_selected_morphology() -> BaseMorphology:
	return _selected_item() as BaseMorphology if _selected_item() != null else NullMorphology.new()


## Empty when none is chosen.
func get_selected_morphology_name() -> StringName:
	return get_selected_morphology().name if _selected_item() != null else &""


func set_selected_morphology(morphology: BaseMorphology) -> void:
	_select_item(morphology)


func set_selected_morphology_by_name(morphology_name: StringName) -> void:
	var known: Dictionary = FeagiCore.feagi_local_cache.morphologies.available_morphologies
	if not morphology_name in known:
		push_error("There is no connection rule named %s to choose" % morphology_name)
		return
	set_selected_morphology(known[morphology_name])


func _morphology_was_renamed_in_cache(_old_name: StringName, morphology: BaseMorphology) -> void:
	var index: int = _listed.find(morphology)
	if index >= 0:
		set_item_text(index, _name_of(morphology))


func _name_of(morphology: Variant) -> String:
	var rule_name: StringName = (morphology as BaseMorphology).name
	return MORPHOLOGY_DISPLAY_NAME_OVERRIDES.get(rule_name, String(rule_name))


func _id_of(morphology: Variant) -> StringName:
	return (morphology as BaseMorphology).name


func _user_picked(morphology: Variant) -> void:
	user_selected_morphology.emit(morphology)
