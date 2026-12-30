class_name QuickAdd
## Makes something new in one click: with a free name, in an open place, selected so that the properties panel shows it.
## The windows with all settings stay for whoever wants to set them first.

const NEW_AREA_SIZE: Vector3i = Vector3i.ONE

static var _busy: bool = false ## A second click while FEAGI works is the same wish


## An interconnect or memory area in [param circuit].
static func area(type: AbstractCorticalArea.CORTICAL_AREA_TYPE, circuit: BrainRegion) -> void:
	if _busy or not SelectionActions.check_holds_areas(circuit) or not _has_room():
		return
	_busy = true
	var place := WindowCloneCorticalArea.place_for_new(NEW_AREA_SIZE, circuit, BV.UI.last_created_cortical_location)
	var answer: FeagiRequestOutput
	if type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		answer = await FeagiCore.requests.new_areas.add_custom_memory_cortical_area(free_name("Memory", _area_names()), place, NEW_AREA_SIZE, circuit, false, Vector2i.ZERO)
	else:
		answer = await FeagiCore.requests.new_areas.add_custom_cortical_area(free_name("Area", _area_names()), place, NEW_AREA_SIZE, circuit, false, Vector2i.ZERO)
	_busy = false
	_show(answer, place, NEW_AREA_SIZE, "FEAGI could not add the area.")


static func classifier(circuit: BrainRegion) -> void:
	if _busy or circuit == null:
		return
	_busy = true
	var taken: Array = FeagiCore.feagi_local_cache.classifiers.values().map(func(one: GenomeClassifier) -> String: return String(one.friendly_name))
	for name: String in _area_names(): # its areas are called after it
		taken.append(name.trim_suffix("_sample_mem"))
	var place := WindowCloneCorticalArea.place_for_new(WindowCreateClassifier.DRAWN_SIZE, circuit, BV.UI.last_created_cortical_location)
	var answer: FeagiRequestOutput = await FeagiCore.requests.classifiers.add_classifier_assembly(free_name("Classifier", taken), place, circuit)
	_busy = false
	_show(answer, place, WindowCreateClassifier.DRAWN_SIZE, "FEAGI could not add the classifier.")
	_select_classifier(answer)


## Another [param original] beside it, without its connections. Duplicate asks about those.
static func copy_of(original: AbstractCorticalArea) -> void:
	var circuit := original.current_parent_region
	if _busy or circuit == null or not _has_room(AbstractCorticalArea.get_neuron_count(original.dimensions_3D, original.cortical_neuron_per_vox_count)):
		return
	_busy = true
	var place := WindowCloneCorticalArea.free_place(original, circuit)
	var name := WindowCloneCorticalArea.free_name(original.friendly_name, _area_names(), WindowCloneCorticalArea.NAME_MAX_LENGTH)
	var answer: FeagiRequestOutput = await FeagiCore.requests.new_areas.clone_cortical_area(original, name, original.coordinates_2D + WindowCloneCorticalArea.OFFSET_2D, place, circuit, false)
	_busy = false
	_show(answer, place, original.dimensions_3D, "FEAGI could not copy %s." % original.friendly_name)
	for area_in_brain: AbstractCorticalArea in SelectionActions.all_areas():
		if not _has_failed(answer) and area_in_brain.friendly_name == name: # the answer does not say which area it made
			_select(area_in_brain)
			return


## Another [param original] beside it, connected to the same areas outside of it. Duplicate asks about those.
static func copy_of_circuit(original: BrainRegion) -> void:
	var parent := original.current_parent_region
	if _busy or parent == null:
		return
	_busy = true
	var name := WindowCloneCorticalArea.free_name(original.friendly_name, SelectionActions.all_circuits().map(func(one: BrainRegion) -> String: return String(one.friendly_name)))
	var place: Vector3i = BV.WM.place_beside(original)
	var classifier_in_it := GenomeClassifier.of_circuit(original) as GenomeClassifier
	if classifier_in_it != null:
		var made: FeagiRequestOutput = await BV.UI.undo.hold_undo_for(FeagiCore.requests.classifiers.duplicate_classifier.bind(classifier_in_it, name, place, parent, "all"))
		_busy = false
		if _has_failed(made):
			_say_failed("FEAGI could not copy %s." % original.friendly_name)
		else:
			_select_classifier(made)
		return
	var before: Array = SelectionActions.all_circuits()
	var imports := FeagiCore.requests.imports
	var pending: FeagiRequestOutput = await BV.UI.undo.hold_undo_for(imports.clone_brain_region_pending.bind(original, name, place, Vector2i.ZERO))
	var id: String = "" if _has_failed(pending) else str(pending.decode_response_as_dict().get("amalgamation_id", ""))
	var done: FeagiRequestOutput = null
	if id != "":
		done = await BV.UI.undo.hold_undo_for(imports.request_import_amalgamation.bind(place, StringName(id), parent.genome_ID, &"all", original))
	_busy = false
	if _has_failed(done):
		_say_failed("FEAGI could not copy %s." % original.friendly_name)
		return
	for circuit: BrainRegion in SelectionActions.all_circuits():
		if circuit not in before and circuit.current_parent_region == parent:
			_select(circuit)
			return


## "Area 1", or the first number that is not [param taken], however it is spelled.
static func free_name(kind: String, taken: Array) -> String:
	var lower: Array = taken.map(func(name: String) -> String: return name.to_lower())
	var number := 1
	while "%s %d" % [kind.to_lower(), number] in lower:
		number += 1
	return "%s %d" % [kind, number]


static func _area_names() -> Array:
	return SelectionActions.all_areas().map(func(one: AbstractCorticalArea) -> String: return String(one.friendly_name))


static func _has_room(neurons: float = 1.0) -> bool:
	var cache := FeagiCore.feagi_local_cache
	if not cache.would_exceed_neuron_capacity(ceili(neurons)): # a maximum of 0 means that FEAGI has no limit
		return true
	BV.NOTIF.add_notification("FEAGI has no room for that many neurons.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return false


static func _show(answer: FeagiRequestOutput, place: Vector3i, size: Vector3i, failed: String) -> void:
	if _has_failed(answer):
		_say_failed(failed)
		return
	BV.UI.last_created_cortical_location = place
	BV.UI.last_created_cortical_size = size
	BV.UI.views.select_new_area(answer)


static func _has_failed(answer: FeagiRequestOutput) -> bool:
	return answer == null or answer.has_errored or answer.failed_requirement


static func _say_failed(what: String) -> void:
	BV.NOTIF.add_notification(what, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)


## A classifier is selected as the circuit that stands around it.
static func _select_classifier(answer: FeagiRequestOutput) -> void:
	if _has_failed(answer):
		return
	var made: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(StringName(str(answer.decode_response_as_dict().get("classifier_id", ""))))
	for circuit: BrainRegion in SelectionActions.all_circuits():
		if made != null and GenomeClassifier.of_circuit(circuit) == made:
			_select(circuit)
			return


static func _select(object: GenomeObject) -> void:
	BV.UI.selection_system.clear_all_highlighted()
	BV.UI.selection_system.add_to_highlighted(object)
