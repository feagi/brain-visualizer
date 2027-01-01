extends "res://tests/support/FakeFeagiTest.gd"
## Classifiers are deleted from a mixed selection and from a selection of several, one awaited request each,
## and the quick menu for several classifiers offers Delete. A classifier's circuit that holds anything else is asked
## about as a circuit.

const CLASSIFIER := "/v1/cortical_area/classifier/"


func _ready() -> void:
	if await boot():
		await _single()
		await _single_refused()
		await _area_and_classifier()
		await _circuit_and_classifiers()
		await _circuit_of_one_classifier()
		await _circuit_with_another_area()
		await _classifier_in_ordinary_circuit()
		await _several()
		await _several_refused()
		await _quick_menu()
		await _second_try() # last: a repeated "Delete failed" notice is left out for a while
	get_tree().quit(exit_code())


func _window() -> Variant:
	return window_of(WindowConfirmDeletion.WINDOW_NAME)


func _open(selection: Array[GenomeObject]) -> Variant:
	await BV.WM.spawn_confirm_deletion(selection)
	await settle()
	feagi.clear()
	return _window()


func _confirm() -> void:
	_window()._window_internals.get_node("HBoxContainer/Yes").pressed.emit()


func _close() -> void:
	if _window() != null:
		BV.WM.force_close_window(WindowConfirmDeletion.WINDOW_NAME)
	await settle()
	for card in BV.NOTIF.get_children():
		card.free()


func _deleted_classifiers() -> Array:
	var ids: Array = []
	for request: Array in feagi.requests:
		if request[0] == "DELETE" and String(request[1]).begins_with(CLASSIFIER):
			ids.append(String(request[1]).get_file())
	return ids


func _single() -> void:
	await _open([add_classifier(&"one", "One")] as Array[GenomeObject])
	feagi.delay = 0.6
	_confirm()
	await get_tree().create_timer(0.2).timeout
	check("single: window waits for FEAGI's answer", _window() != null)
	await settle()
	feagi.delay = 0.05
	check("single: deleted and window closed", _deleted_classifiers() == ["one"] and _window() == null, _deleted_classifiers())
	await _close()


func _single_refused() -> void:
	await _open([add_classifier(&"refused", "Refused")] as Array[GenomeObject])
	feagi.failing["DELETE " + CLASSIFIER + "refused"] = 500
	_confirm()
	await settle()
	check("single refused: says so and stays open", _window() != null and notices().contains("Delete failed"), notices())
	await _close()


func _area_and_classifier() -> void:
	await _open([add_area(&"cBBBBBBB1", "AreaA"), add_classifier(&"mixed", "Mixed")] as Array[GenomeObject])
	_confirm()
	await settle()
	var writes: Array = feagi.writes()
	check("area and classifier: both deleted", _deleted_classifiers() == ["mixed"] and writes.any(func(line: String) -> bool: return line.contains("cBBBBBBB1")), writes)
	check("area and classifier: window closed", _window() == null, notices())
	await _close()


func _circuit_and_classifiers() -> void:
	var cache := FeagiCore.feagi_local_cache.brain_regions
	cache.FEAGI_add_region(&"circuit", root, "Circuit", Vector2i.ZERO, Vector3i.ZERO)
	var circuit: BrainRegion = cache.available_brain_regions[&"circuit"]
	var inside: GenomeClassifier = add_classifier(&"inside", "Inside", circuit)
	add_classifier(&"inside2", "Inside too", circuit) # a circuit with only one classifier stands for that classifier
	var outside: GenomeClassifier = add_classifier(&"outside", "Outside")
	check("circuit holds its classifier", inside in circuit.contained_classifiers)
	await _open([add_area(&"cBBBBBBB2", "AreaB"), circuit, inside, outside] as Array[GenomeObject])
	# FEAGI removes a circuit's classifier with the circuit
	feagi.classifiers = feagi.classifiers.filter(func(record: Dictionary) -> bool: return not String(record["classifier_id"]).begins_with("inside"))
	_confirm()
	await settle()
	check("circuit and classifiers: only the one outside the circuit is deleted by itself", _deleted_classifiers() == ["outside"], feagi.writes())
	check("circuit and classifiers: no failure, window closed", _window() == null and not notices().contains("Delete failed"), notices())
	await _close()


func _circuit_of_one_classifier() -> void:
	var cache := FeagiCore.feagi_local_cache.brain_regions
	cache.FEAGI_add_region(&"plate", root, "Plate", Vector2i.ZERO, Vector3i.ZERO)
	var circuit: BrainRegion = cache.available_brain_regions[&"plate"]
	circuit.FEAGI_set_classifier_circuit(true)
	var only: GenomeClassifier = add_classifier(&"only", "Only", circuit)
	_add_part(only, &"cBBBBBBB4", circuit)
	var window: Variant = await _open([circuit, only] as Array[GenomeObject])
	check("circuit of one classifier: asked as one classifier", window != null and window._label.text.begins_with("Are you sure you wish to delete classifier "), "no window" if window == null else window._label.text)
	if window == null:
		return
	_confirm()
	await settle()
	check("circuit of one classifier: the classifier is deleted, once", _deleted_classifiers() == ["only"] and _window() == null, feagi.writes())
	await _close()


## An area of the classifier itself, in its circuit.
func _add_part(classifier: GenomeClassifier, id: StringName, circuit: BrainRegion) -> void:
	add_area(id, "Error").FEAGI_change_parent_brain_region(circuit)
	classifier.apply_feagi_dict({"name": classifier.friendly_name, "error_area_id": String(id)})


## FEAGI deletes a classifier's circuit with the classifier, so what was moved into it has to be named. Its contents are
## not offered to be moved out: the classifier's record would go on naming the deleted circuit.
func _circuit_with_another_area() -> void:
	var what := "circuit with another area"
	var cache := FeagiCore.feagi_local_cache.brain_regions
	cache.FEAGI_add_region(&"mixed_circuit", root, "Mixed circuit", Vector2i.ZERO, Vector3i.ZERO)
	var circuit: BrainRegion = cache.available_brain_regions[&"mixed_circuit"]
	circuit.FEAGI_set_classifier_circuit(true)
	var owner: GenomeClassifier = add_classifier(&"owner", "Owner", circuit)
	_add_part(owner, &"cBBBBBBB5", circuit)
	add_area(&"cBBBBBBB7", "Moved in").FEAGI_change_parent_brain_region(circuit)
	# Picked as the classifier, as from its row or its node, and as the circuit
	var window: Variant = await _open([owner, circuit] as Array[GenomeObject])
	var asked: String = "no window" if window == null else window._label.text
	check(what + ": asked as a circuit, with everything in it", asked.begins_with("Are you sure you wish to delete circuit Mixed circuit and the 3 items in it?"), asked)
	if window == null:
		return
	check(what + ": says it can't be undone", asked.ends_with("This can't be undone."), asked)
	var toggle: CheckBox = window._window_internals.get_node("DeleteInternalsToggle")
	check(what + ": listed, with no choice to move out", window._scroll.visible and not toggle.visible)
	feagi.classifiers = feagi.classifiers.filter(func(record: Dictionary) -> bool: return record["classifier_id"] != String(owner.classifier_id))
	_confirm()
	await settle()
	var writes: Array = feagi.writes()
	check(what + ": the circuit is deleted with its contents, not the classifier", _deleted_classifiers().is_empty() and writes.any(func(line: String) -> bool: return line.contains("/v1/region/region_and_members")), writes)
	check(what + ": window closed", _window() == null, notices())
	await _close()


## A circuit that the user made stays theirs when a classifier is in it.
func _classifier_in_ordinary_circuit() -> void:
	var cache := FeagiCore.feagi_local_cache.brain_regions
	cache.FEAGI_add_region(&"mine", root, "Mine", Vector2i.ZERO, Vector3i.ZERO)
	var circuit: BrainRegion = cache.available_brain_regions[&"mine"]
	var guest: GenomeClassifier = add_classifier(&"guest", "Guest", circuit)
	add_area(&"cBBBBBBB9", "Beside").FEAGI_change_parent_brain_region(circuit)
	check("ordinary circuit: not taken for a classifier circuit", not circuit.is_classifier_circuit and not root.is_classifier_circuit)
	# A copy of it, or of a circuit around it, says that its classifiers have not learned anything yet
	cache.FEAGI_add_region(&"around", root, "Around", Vector2i.ZERO, Vector3i.ZERO)
	var around: BrainRegion = cache.available_brain_regions[&"around"]
	check("ordinary circuit: holds no classifier when empty", not GenomeClassifier.circuit_holds_classifier(around))
	circuit.FEAGI_change_parent_brain_region(around)
	check("ordinary circuit: holds a classifier, itself and from around", GenomeClassifier.circuit_holds_classifier(circuit) and GenomeClassifier.circuit_holds_classifier(around))
	var window: Variant = await _open([guest] as Array[GenomeObject])
	var asked: String = "no window" if window == null else window._label.text
	check("ordinary circuit: its classifier is asked about alone", asked.begins_with("Are you sure you wish to delete classifier Guest "), asked)
	await _close()
	window = await _open([circuit] as Array[GenomeObject])
	asked = "no window" if window == null else window._label.text
	check("ordinary circuit: asked as a circuit", asked.begins_with("Are you sure you wish to delete circuit Mine "), asked)
	check("ordinary circuit: its contents can be moved out", window != null and window._window_internals.get_node("DeleteInternalsToggle").visible)
	await _close()


func _second_try() -> void:
	await _open([add_area(&"cBBBBBBB3", "AreaC"), add_classifier(&"again", "Again")] as Array[GenomeObject])
	feagi.failing["DELETE " + CLASSIFIER + "again"] = 500
	_confirm()
	await settle()
	check("second try: first try deletes the area and stays open", not (&"cBBBBBBB3" in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas) and _window() != null, notices())
	feagi.failing.clear()
	feagi.clear()
	for card in BV.NOTIF.get_children():
		card.free()
	_confirm()
	await settle()
	check("second try: deletes the classifier and closes", _deleted_classifiers() == ["again"] and _window() == null, [feagi.writes(), notices()])
	await _close()


func _several() -> void:
	var window: Variant = await _open([add_classifier(&"a", "Alpha"), add_classifier(&"b", "Beta")] as Array[GenomeObject])
	check("several: window opens with a count", window != null and window._label.text.begins_with("Are you sure you wish to delete 2 classifiers and everything inside them?"), "no window" if window == null else window._label.text)
	if window == null:
		return
	check("several: they are listed", window._scroll.visible)
	_confirm()
	await settle()
	check("several: both deleted and window closed", _deleted_classifiers() == ["a", "b"] and _window() == null, _deleted_classifiers())
	await _close()


func _several_refused() -> void:
	var window: Variant = await _open([add_classifier(&"c", "Gamma"), add_classifier(&"d", "Delta")] as Array[GenomeObject])
	if window == null:
		check("several refused: window opens", false)
		return
	feagi.failing["DELETE " + CLASSIFIER + "c"] = 500
	_confirm()
	await settle()
	check("several refused: stops, says so, stays open", _deleted_classifiers() == ["c"] and _window() != null and notices().contains("Delete failed"), [_deleted_classifiers(), notices()])
	await _close()


func _quick_menu() -> void:
	BV.WM.spawn_quick_cortical_menu([add_classifier(&"e", "Epsilon"), add_classifier(&"f", "Zeta")] as Array[GenomeObject])
	await settle()
	var menu: Variant = window_of(QuickCorticalMenu.WINDOW_NAME)
	check("quick menu: opens for several classifiers", menu != null)
	if menu == null:
		return
	check("quick menu: title", menu._titlebar.title == "Selected multiple classifiers", menu._titlebar.title)
	var shown: Array = menu._window_internals.get_node("ToolbarGrid").get_children().filter(func(child: Node) -> bool: return child is Control and child.visible)
	check("quick menu: only Delete is offered", shown.size() == 1 and shown[0].name == &"Delete", shown.map(func(child: Node) -> StringName: return child.name))
	var delete_button: TextureButton = menu._window_internals.get_node("ToolbarGrid/Delete")
	var hint: Node = delete_button.get_node_or_null("TooltipTrigger")
	var tooltip: String = delete_button.tooltip_text if hint == null else str(hint.get("tooltip_text"))
	check("quick menu: Delete says what it does", tooltip == "Delete selected classifiers..." and not delete_button.disabled, tooltip)
	delete_button.pressed.emit()
	await settle()
	check("quick menu: Delete asks for confirmation", _window() != null)
	await _close()
