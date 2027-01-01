extends BaseDraggableWindow
class_name WindowConfirmDeletion

const WINDOW_NAME: StringName = "confirm_deletion"

var _label: Label
var _deletion_targets: Array[GenomeObject]
var _is_deleting_internals: bool
var _mode: GenomeObject.ARRAY_MAKEUP
var _scroll: ScrollSectionGeneric
var _delete_in_progress: bool = false
var _deletes_as_one_step: bool = false
## Replay twins in the selection. FEAGI recreates them from the inbound mapping, so they are never deleted here.
var _left_out_twins: Array[AbstractCorticalArea] = []
var _blocked_by_twins: bool = false
var _modulators: Dictionary = {} ## The modulators that what is deleted here triggers. They go along.

const CANT_UNDO_LINE: String = "\nThis can't be undone."
const TWIN_BLOCKED_TOOLTIP: String = "Replay twins can't be deleted on their own."

## Splits a selection into {"others": Array[GenomeObject], "twins": Array[AbstractCorticalArea], "memory": {twin id: memory area}}.
static func split_replay_twins(selection: Array[GenomeObject], cache: CorticalAreasCache) -> Dictionary:
	var others: Array[GenomeObject] = []
	var twins: Array[AbstractCorticalArea] = []
	var memory_for: Dictionary = {}
	for object in selection:
		var area: AbstractCorticalArea = object as AbstractCorticalArea
		var memory_area: AbstractCorticalArea = cache.find_memory_area_for_twin(area) if area != null else null
		if memory_area == null:
			others.append(object)
		else:
			twins.append(area)
			memory_for[area.cortical_ID] = memory_area
	return {"others": others, "twins": twins, "memory": memory_for}


static func twin_block_text(twin: AbstractCorticalArea, memory_area: AbstractCorticalArea) -> String:
	return "%s is a replay twin. FEAGI creates it for memory area %s. To remove it, delete the connection into %s." % [twin.friendly_name, memory_area.friendly_name, memory_area.friendly_name]

## Configure confirmation dialog text and targets.
func is_question() -> bool:
	return true


func answer_button() -> Control:
	return _window_internals.get_node("HBoxContainer/Yes")


func setup(selection: Array[GenomeObject], region_deleting_internals: bool = false) -> void:
	get_viewport().gui_release_focus() # Enter and Escape are for this question, not for the explorer
	_label = _window_internals.get_node("DeleteText")
	_scroll = _window_internals.get_node("ScrollSectionGeneric")
	var cancel_button: Button = _window_internals.get_node("HBoxContainer/No")
	var confirm_button: Button = _window_internals.get_node("HBoxContainer/Yes")
	# Keep button labels consistent with confirmation intent.
	cancel_button.text = "Cancel"
	confirm_button.text = "Confirm"
	cancel_button.tooltip_text = "Close this window without deleting anything."
	confirm_button.tooltip_text = "Permanently delete the objects listed here in FEAGI. Pressing Enter does the same."
	var split: Dictionary = split_replay_twins(selection, FeagiCore.feagi_local_cache.cortical_areas)
	_left_out_twins.assign(split["twins"])
	if not _left_out_twins.is_empty():
		if (split["others"] as Array).is_empty():
			# Only twins selected: nothing can be deleted. Reuse the single-twin text once per twin.
			_blocked_by_twins = true
			_setup_base_window(WINDOW_NAME)
			var lines: PackedStringArray = []
			for twin in _left_out_twins:
				lines.append(twin_block_text(twin, split["memory"][twin.cortical_ID]))
			_label.text = "\n".join(lines)
			_scroll.visible = false
			confirm_button.disabled = true
			confirm_button.tooltip_text = TWIN_BLOCKED_TOOLTIP
			set_process_unhandled_key_input(true)
			return
		selection = split["others"]
	selection.assign(selection.map(GenomeClassifier.of_circuit_to_delete))
	for index in range(selection.size() - 1, -1, -1): # a circuit and its classifier are one thing to delete
		if selection.find(selection[index]) != index:
			selection.remove_at(index)
	_deletion_targets = selection
	_is_deleting_internals = region_deleting_internals
	_mode = GenomeObject.get_makeup_of_array(selection)
	_setup_base_window(WINDOW_NAME)
	match _mode:
		GenomeObject.ARRAY_MAKEUP.SINGLE_CORTICAL_AREA:
			_label.text = "Are you sure you wish to delete cortical area %s?" % selection[0].friendly_name
			_scroll.visible = false
		GenomeObject.ARRAY_MAKEUP.SINGLE_CLASSIFIER:
			_label.text = "Are you sure you wish to delete classifier %s and everything that belongs to it?" % selection[0].friendly_name
			_scroll.visible = false
		GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION:
			var region := selection[0] as BrainRegion
			var internals: Array[GenomeObject] = region.get_all_included_genome_objects()
			if internals.is_empty():
				_scroll.visible = false
			elif region.is_classifier_circuit and not region.contained_classifiers.is_empty():
				# A classifier's record names its circuit and stays when the contents are moved out, so they are not offered to be
				_scroll_show_objects(internals)
				_is_deleting_internals = true
			else:
				_scroll_show_objects(internals)
				var toggle: CheckBox = _window_internals.get_node("DeleteInternalsToggle")
				toggle.visible = true
				toggle.set_pressed_no_signal(region_deleting_internals)
				if not toggle.toggled.is_connected(_on_delete_internals_toggled):
					toggle.toggled.connect(_on_delete_internals_toggled)
			_update_region_label()
		GenomeObject.ARRAY_MAKEUP.MULTIPLE_CORTICAL_AREAS:
			_label.text = "Are you sure you wish to delete %d cortical areas?" % len(selection)
			_scroll_show_objects(selection)
		GenomeObject.ARRAY_MAKEUP.MULTIPLE_CLASSIFIERS:
			_label.text = "Are you sure you wish to delete %d classifiers and everything inside them?" % len(selection)
			_scroll_show_objects(selection)
		GenomeObject.ARRAY_MAKEUP.MULTIPLE_BRAIN_REGIONS:
			_label.text = "Are you sure you wish to delete %d circuits and everything in them?" % len(selection)
			_scroll_show_objects(selection)
		GenomeObject.ARRAY_MAKEUP.VARIOUS_GENOME_OBJECTS:
			_label.text = "Are you sure you wish to delete these %d items and everything in them?" % len(selection)
			_scroll_show_objects(selection)
		_:
			push_error("UI: Unknown deletion target for deletion confirmation window! Closing!")
			close_window()
	if _mode != GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION: # its label is rewritten with the line included
		_label.text += _undo_line()
	set_process_unhandled_key_input(true)
	_look_for_modulators()


func _look_for_modulators() -> void:
	var line_before := _undo_line()
	var found: Dictionary = await FeagiCore.requests.modulators.modulators_triggered_by(_areas_going().map(func(area: AbstractCorticalArea) -> StringName: return area.cortical_ID))
	if _delete_in_progress or found == _modulators:
		return
	_modulators = found
	if _mode == GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION:
		_update_region_label()
	else:
		_label.text = _label.text.replace(line_before, "") + _undo_line()

## Replay twins outside [param going] that FEAGI deletes with their memory area or with what feeds it.
static func twins_that_go_along(going: Array[AbstractCorticalArea], cache: CorticalAreasCache) -> Array[AbstractCorticalArea]:
	var along: Array[AbstractCorticalArea] = []
	for memory: AbstractCorticalArea in cache.available_cortical_areas.values():
		if memory.memory_twin_ids().is_empty():
			continue
		for source: AbstractCorticalArea in memory.afferent_mappings:
			if memory not in going and source not in going:
				continue
			var twin: AbstractCorticalArea = cache.available_cortical_areas.get(memory.memory_twin_of(source.cortical_ID), null)
			if twin != null and twin not in going and twin not in along:
				along.append(twin)
	return along


func _areas_going() -> Array[AbstractCorticalArea]:
	var going: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(_deletion_targets)
	if _mode != GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION or _is_deleting_internals:
		for circuit in GenomeObject.filter_brain_regions(_deletion_targets):
			for part: BrainRegion in [circuit] + circuit.get_all_subregions_recursive():
				going.append_array(part.contained_cortical_areas)
	return going


func _modulators_line() -> String:
	if _modulators.is_empty():
		return ""
	return "\nThis also deletes the modulator%s %s and takes %s out of every area and connection that uses %s." % (["", ", ".join(_modulators.keys()), "it", "it"] if _modulators.size() == 1 else ["s", ", ".join(_modulators.keys()), "them", "them"])


func _twins_line() -> String:
	var names: PackedStringArray = []
	for twin in twins_that_go_along(_areas_going(), FeagiCore.feagi_local_cache.cortical_areas):
		names.append(twin.friendly_name)
	if names.is_empty():
		return ""
	return "\nThis also deletes %s, the replay twin%s of what feeds the memory area." % [", ".join(names), "" if names.size() == 1 else "s"]


func _undo_line() -> String:
	return _parts_line() + _twins_line() + _modulators_line() + _how_to_undo()


func _parts_line() -> String:
	var staying: int = parts_that_stay(_areas_going(), FeagiCore.feagi_local_cache.cortical_areas).size()
	if staying == 0:
		return ""
	return "\n%s of the same device %s. To add the device again, delete %s too." % [
		"1 other area" if staying == 1 else "%d other areas" % staying, "stays" if staying == 1 else "stay", "it" if staying == 1 else "those"]


## A device such as an IMU has several areas. Those of [param going]'s devices that are not in it. Bytes 0 to 3 of an id are the type, 6 and 7 the unit.
static func parts_that_stay(going: Array[AbstractCorticalArea], cache: CorticalAreasCache) -> Array[AbstractCorticalArea]:
	var devices: Dictionary = {}
	for area in going:
		if area is IPUCorticalArea or area is OPUCorticalArea:
			devices[_device_of(area)] = true
	var staying: Array[AbstractCorticalArea] = []
	if devices.is_empty():
		return staying
	for area: AbstractCorticalArea in cache.available_cortical_areas.values():
		if (area is IPUCorticalArea or area is OPUCorticalArea) and area not in going and devices.has(_device_of(area)):
			staying.append(area)
	return staying


static func _device_of(area: AbstractCorticalArea) -> String:
	var bytes := FEAGIUtils.id_to_bytes(area.cortical_ID)
	return bytes.slice(0, 4).hex_encode() + bytes.slice(6).hex_encode()


func _how_to_undo() -> String:
	if not _is_undoable():
		return CANT_UNDO_LINE
	var shortcut := "Cmd+Z" if OS.get_name() == "macOS" else "Ctrl+Z"
	if _mode == GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION and not _is_deleting_internals:
		return "\n%s brings the circuit back." % shortcut
	return "\n%s brings everything back with its connections, but not what was learned." % shortcut


## Classifiers and some types of cortical areas cannot be created again.
func _is_undoable() -> bool:
	if _mode == GenomeObject.ARRAY_MAKEUP.SINGLE_CORTICAL_AREA and _deletion_targets[0].cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		return true # it comes back with its modulator and everything that used it
	if not _modulators.is_empty() or not GenomeObject.filter_classifiers(_deletion_targets).is_empty():
		return false
	var raises_members: bool = _mode == GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION and not _is_deleting_internals
	if not raises_members and not GenomeChangeApplier.can_restore_circuits(GenomeObject.filter_brain_regions(_deletion_targets)):
		return false
	return GenomeObject.filter_cortical_areas(_deletion_targets).all(func(area: AbstractCorticalArea) -> bool:
		return DeleteAreaEdit.can_recreate(String(AbstractCorticalArea.cortical_type_to_str(area.cortical_type)))
	)

## Rewrites the single-circuit label for the current delete-internals choice.
func _update_region_label() -> void:
	var region: BrainRegion = _deletion_targets[0] as BrainRegion
	var count: int = region.get_all_included_genome_objects().size()
	if count == 0:
		_label.text = "Are you sure you wish to delete the empty circuit %s?" % region.friendly_name
	elif _is_deleting_internals:
		_label.text = "Are you sure you wish to delete circuit %s and the %d item%s in it?" % [region.friendly_name, count, "" if count == 1 else "s"]
	else:
		# raising internals instead
		_label.text = "Are you sure you wish to delete circuit %s and move the %d item%s in it to %s?" % [region.friendly_name, count, "" if count == 1 else "s", region.current_parent_region.shown_name]
		if region.current_parent_region.is_root_region() and region.contained_cortical_areas.any(func(area: AbstractCorticalArea) -> bool: return not CircuitCopy.is_system(area)):
			_label.text += "\nWhen you open the saved file again, FEAGI puts these areas in a circuit named Recovered Areas, because only inputs, outputs and core areas can stay in Main View."
	_label.text += _undo_line()

func _on_delete_internals_toggled(pressed: bool) -> void:
	_is_deleting_internals = pressed
	_label.custom_minimum_size.y = maxf(_label.custom_minimum_size.y, _label.size.y) # the buttons stay under the pointer
	_update_region_label()
	_look_for_modulators()

## Whoever goes on working elsewhere has forgotten the question. An Enter meant for something else must not delete then.
func _input(event: InputEvent) -> void:
	super(event)
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not _delete_in_progress and not get_global_rect().has_point(get_global_mouse_position()):
		_no_pressed()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			_yes_pressed()
		elif key.keycode == KEY_ESCAPE:
			_no_pressed()

func _scroll_show_objects(objects: Array[GenomeObject]) -> void:
	for object in objects:
		_scroll.add_text_button(object, object.friendly_name, Callable())

func _yes_pressed() -> void:
	if _delete_in_progress or _blocked_by_twins:
		return
	_delete_in_progress = true
	BV.UI.undo.changes_under_way += 1
	for button: Button in [_window_internals.get_node("HBoxContainer/No"), _window_internals.get_node("HBoxContainer/Yes")]:
		button.disabled = true
	_label.text = "Deleting ..."
	FeagiCore.requests.ports.begin_many()
	var deleted := true
	_modulators = await FeagiCore.requests.modulators.modulators_triggered_by(_areas_going().map(func(area: AbstractCorticalArea) -> StringName: return area.cortical_ID))
	for id: String in _modulators:
		var answer: FeagiRequestOutput = await FeagiCore.requests.modulators.delete_modulator(id, str(_modulators[id]["driver_cortical_id"]))
		deleted = deleted and answer != null and answer.success
	if deleted and not _modulators.is_empty(): # their trigger areas went with them
		_deletion_targets = _deletion_targets.filter(func(object: GenomeObject) -> bool:
			return is_instance_valid(object) and (object is not AbstractCorticalArea or (object as AbstractCorticalArea).cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas))
	# Several circuits, or circuits and areas, come back in one step.
	_deletes_as_one_step = _is_undoable() and _mode in [GenomeObject.ARRAY_MAKEUP.MULTIPLE_BRAIN_REGIONS, GenomeObject.ARRAY_MAKEUP.VARIOUS_GENOME_OBJECTS]
	if _deletes_as_one_step:
		FeagiCore.requests.changes.begin("deletion of %d objects" % _deletion_targets.size(), self)
	match _mode if deleted and not _deletion_targets.is_empty() else GenomeObject.ARRAY_MAKEUP.UNKNOWN:
		GenomeObject.ARRAY_MAKEUP.UNKNOWN:
			pass
		GenomeObject.ARRAY_MAKEUP.SINGLE_CORTICAL_AREA, GenomeObject.ARRAY_MAKEUP.MULTIPLE_CORTICAL_AREAS:
			deleted = await _delete_areas_with_history(GenomeObject.filter_cortical_areas(_deletion_targets))
		GenomeObject.ARRAY_MAKEUP.SINGLE_CLASSIFIER, GenomeObject.ARRAY_MAKEUP.MULTIPLE_CLASSIFIERS:
			deleted = await _delete_classifiers(GenomeObject.filter_classifiers(_deletion_targets))
		GenomeObject.ARRAY_MAKEUP.SINGLE_BRAIN_REGION:
			var single_region: BrainRegion = _deletion_targets[0] as BrainRegion
			deleted = await _delete_regions([single_region], _is_deleting_internals)
		GenomeObject.ARRAY_MAKEUP.MULTIPLE_BRAIN_REGIONS:
			# Dialog says "and their internals", so delete members too.
			deleted = await _delete_regions(GenomeObject.filter_brain_regions(_deletion_targets), true)
		GenomeObject.ARRAY_MAKEUP.VARIOUS_GENOME_OBJECTS:
			var cortical_areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(_deletion_targets)
			if not cortical_areas.is_empty():
				deleted = await _delete_areas_with_history(cortical_areas)
			# Circuits before classifiers: a circuit is read for undo while its classifiers still exist, and FEAGI
			# removes them with it, so they are skipped afterwards.
			if deleted:
				deleted = await _delete_regions(GenomeObject.filter_brain_regions(_deletion_targets), true)
			if deleted:
				deleted = await _delete_classifiers(GenomeObject.filter_classifiers(_deletion_targets))
		_:
			push_warning("UI: ConfirmDeletion received unsupported mode %s." % _mode)
	if _deletes_as_one_step:
		FeagiCore.requests.changes.end(self)
	await FeagiCore.requests.ports.end_many()
	BV.UI.undo.changes_under_way = maxi(BV.UI.undo.changes_under_way - 1, 0)
	_delete_in_progress = false # last: closing would end this function before it is done
	if not deleted and not _is_dismissed:
		for button: Button in [_window_internals.get_node("HBoxContainer/No"), _window_internals.get_node("HBoxContainer/Yes")]:
			button.disabled = false
		_label.text = "Not everything could be deleted. Try again?"
	if _is_dismissed:
		queue_free()
		return
	if deleted:
		if not _left_out_twins.is_empty():
			var names: PackedStringArray = []
			for twin in _left_out_twins:
				names.append(String(twin.friendly_name))
			BV.NOTIF.add_notification("Replay twins were left out: %s. Delete the connection into their memory area to remove them." % ", ".join(names))
		close_window()


## Deletes classifiers one by one. Classifiers already removed earlier in this batch are skipped.
## Returns false on the first failure.
func _delete_classifiers(classifiers: Array[GenomeClassifier]) -> bool:
	for classifier in classifiers:
		if not is_instance_valid(classifier) or not (classifier.classifier_id in FeagiCore.feagi_local_cache.classifiers):
			continue
		var result: FeagiRequestOutput = await FeagiCore.requests.classifiers.delete_classifier(classifier)
		if result == null or result.has_errored or not result.success or result.failed_requirement:
			BV.NOTIF.add_notification("Delete failed", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
			return false
	return true


## Deletes regions one by one. [param with_internals] true deletes members too; false raises them to the parent.
## Regions already removed by an earlier delete in this batch (nested selections) are skipped. Returns false on the first failure.
func _delete_regions(regions: Array[BrainRegion], with_internals: bool) -> bool:
	for region in regions:
		if not is_instance_valid(region) or not (region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions):
			continue
		var result: FeagiRequestOutput
		if with_internals:
			var label := "deletion of circuit %s" % region.friendly_name
			var edit: GenomeChangeEdit = null
			var only_this: Array[BrainRegion] = [region]
			if GenomeChangeApplier.can_restore_circuits(only_this):
				edit = await GenomeChangeApplier.capture_circuit_delete(region)
				if edit == null:
					BV.NOTIF.add_notification("Could not read the circuit before deleting it.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
					return false
			result = await FeagiCore.requests.circuits.delete_region_and_internals(region)
			if result != null and result.success and edit != null:
				for part in edit.parts if _deletes_as_one_step else []:
					FeagiCore.requests.changes.report(label, part)
				if not _deletes_as_one_step:
					BV.UI.undo.record_genome_edit(edit)
			elif result != null and result.success:
				FeagiCore.requests.changes.report_permanent(label)
		else:
			result = await FeagiCore.requests.circuits.delete_regions_and_raise_internals(region)
		if result == null or result.has_errored or not result.success or result.failed_requirement:
			BV.NOTIF.add_notification("Delete failed", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
			return false
	return true


## Snapshots restorable areas, deletes them, and records one undo step when FEAGI accepts the delete.
func _delete_areas_with_history(areas: Array[AbstractCorticalArea]) -> bool:
	# On a second try, what the first one deleted is gone and can't be read again
	areas = areas.filter(func(area: AbstractCorticalArea) -> bool: return area.cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas)
	if areas.is_empty():
		return true
	var edit: DeleteAreaEdit = await DeleteAreaApplier.capture(areas)
	if edit == null:
		BV.NOTIF.add_notification("Could not read the area before deleting it.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return false
	if edit.area_count() < areas.size():
		BV.NOTIF.add_notification("Some deleted areas cannot be recreated, so they were left out of undo.")
	var result: FeagiRequestOutput
	if areas.size() == 1:
		result = await FeagiCore.requests.areas.delete_cortical_area(areas[0])
	else:
		result = await FeagiCore.requests.areas.mass_delete_cortical_areas(areas)
	if result == null or result.has_errored or not result.success or result.failed_requirement:
		BV.NOTIF.add_notification("Delete failed", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return false
	if _deletes_as_one_step:
		var ids: Array = edit.id_map().keys()
		FeagiCore.requests.changes.report("", {"kind": GenomeChangeLog.AREA_CREATED, "id": StringName(ids[0]), "before": ids, "after": null, "snapshot": edit})
	else:
		BV.UI.undo.record_genome_edit(edit)
	return true

## The answer was yes and FEAGI is at work.
func is_deleting() -> bool:
	return _delete_in_progress


func _no_pressed() -> void:
	close_window()


var _is_dismissed: bool = false

## Once FEAGI deletes, closing the window does not stop it. It goes out of sight, finishes, and records the step for undo.
func close_window() -> void:
	if not _delete_in_progress:
		super()
		return
	visible = false
	_is_dismissed = true
	if BV.WM.loaded_windows.get(WINDOW_NAME) == self:
		BV.WM.loaded_windows.erase(WINDOW_NAME)
