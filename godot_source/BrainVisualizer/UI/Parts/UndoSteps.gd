extends UIPart
class_name UndoSteps
## Ctrl+Z and Ctrl+Y: what may be undone, one step at a time, and what to say when FEAGI refuses.


signal stepped() ## A step was undone or redone

var position_history_busy: bool = false


func sync_position_history_acceptance(state: FeagiCore.GENOME_LOAD_STATE) -> void:
	var ready := state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	if not ready and state != FeagiCore.GENOME_LOAD_STATE.GENOME_PROCESSING:
		ui.genome_history.clear()
		ui.genome_saver.connection_lost()
		changes_under_way = 0
		ui.news.area_news_paused = false
		if FeagiCore.requests != null:
			FeagiCore.requests.ports.forget_many()
		ui.genome_saver.forget()
		UI_BrainMonitor_CorePlates.forget()
	_set_history_accepting(ready)
	if ready:
		ui.genome_saver.brain_is_ready()
		ui.start_project.call_deferred()


func _set_history_accepting(accepting: bool) -> void:
	ui.genome_history.set_accepting(accepting)
	if FeagiCore.requests == null:
		return
	var changes: GenomeChangeLog = FeagiCore.requests.changes
	changes.active = accepting
	if not changes.edited.is_connected(_on_genome_edited):
		changes.edited.connect(_on_genome_edited)
		changes.forget_creation = ui.genome_history.forget_creation
		changes.area_ids_changed.connect(func(ids: Dictionary) -> void: ui.genome_history.remap_areas(ids))


func _on_genome_edited(label: String, parts: Array[Dictionary]) -> void:
	record_genome_edit(GenomeChangeEdit.new(label, parts))
	for part in parts:
		if part["kind"] == GenomeChangeLog.MAPPING and (part["before"] as Array).is_empty() and not (part["after"] as Array).is_empty():
			var known: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
			if not known.get(StringName(part["destination"]), null) is MemoryCorticalArea: # a memory watches, it takes no share
				_say_when_output_is_split(known.get(StringName(part["id"]), null))
		elif part["kind"] == GenomeChangeLog.MAPPING and (part["after"] as Array).size() > (part["before"] as Array).size():
			_say_when_rules_share(part)


## One more connection makes all others of the area weaker, and what worked before may fall silent.
func _say_when_output_is_split(area: AbstractCorticalArea) -> void:
	if area == null or area is MemoryCorticalArea:
		return
	await get_tree().create_timer(0.5).timeout # until the new connection is known here
	if Time.get_ticks_msec() - int(FeagiCore.requests.mappings.said_too_weak_at.get(area.cortical_ID, -5000)) < 5000:
		return
	var targets: int = area.efferent_mappings.keys().filter(func(to: AbstractCorticalArea) -> bool: return not to is MemoryCorticalArea).size() + area.recursive_mappings.size()
	if targets > 1 and not area.post_synaptic_potential_paramamters.neuron_psp_uniform_distribution:
		ui._notification_system.add_notification("%s feeds %d areas now. Each of its neurons shares its output among all its synapses, so one that feeds several gives each less. (PSP Uniformity is off)" % [area.friendly_name, targets])


## A second rule between the same two areas takes its share of the output as well.
func _say_when_rules_share(part: Dictionary) -> void:
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var source: AbstractCorticalArea = areas.get(StringName(part["id"]), null)
	var destination: AbstractCorticalArea = areas.get(StringName(part["destination"]), null)
	if source == null or destination == null or source is MemoryCorticalArea or source.post_synaptic_potential_paramamters.neuron_psp_uniform_distribution:
		return
	ui._notification_system.add_notification("%s feeds %s through %d rules now, so each synapse may get less. (PSP Uniformity is off)" % [
			source.friendly_name, destination.friendly_name, (part["after"] as Array).size()])


func record_genome_edit(edit: GenomeEdit) -> void:
	ui.genome_saver.unsaved = true
	ui.genome_history.record(edit)
	if ui.genome_history.peek_undo() == edit: # not when it joined the step before
		get_node("/root/DesktopTeamEvents").count_own_step(1, false)


func record_position_edit(edit: PositionEdit) -> void:
	record_genome_edit(edit)


func any_transform_manipulation_active() -> bool:
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_transform_manipulation_active():
			return true
	return false


## Pressed again while FEAGI still works on the last one, it waits its turn.
func undo_or_redo(redo: bool) -> void:
	if changes_under_way == 0 and any_transform_manipulation_active(): # the move that waits for its tick is the last thing done
		if redo:
			ui._notification_system.add_notification("Finish the move first: Enter places it, Esc cancels.")
		else:
			ui.cancel_drag_on_escape()
		return
	if ui._window_manager.has_open_popup():
		ui._notification_system.add_notification("Answer the open question first.")
		return
	_waiting_history.append(redo)
	if position_history_busy:
		return
	position_history_busy = true
	var shield := EditShield.new()
	ui.add_child(shield)
	shield.say("Redoing ..." if redo else "Undoing ...")
	await _changes_to_arrive()
	while not _waiting_history.is_empty():
		shield.say("Redoing ..." if _waiting_history[0] else "Undoing ...")
		await run_position_history(_waiting_history.pop_front())
	position_history_busy = false
	shield.queue_free()


var _waiting_history: Array[bool] = []

## Changes that several requests make together, and that are recorded as a step only at their end.
var changes_under_way: int = 0
const CHANGE_ARRIVAL_SEC: float = 15.0


## What the user did a moment ago is a step only once FEAGI has answered. Undo is about that step, not about the one before it.
func _changes_to_arrive() -> void:
	var until := Time.get_ticks_msec() + int(CHANGE_ARRIVAL_SEC * 1000.0)
	while (changes_under_way > 0 or FeagiCore.requests.changes.is_open() or FeagiCore.network.http_API.is_changing_the_brain()) and Time.get_ticks_msec() < until:
		await get_tree().process_frame


## Undo and redo wait until [param work] is done. Returns what it returns.
func hold_undo_for(work: Callable) -> Variant:
	changes_under_way += 1
	var result: Variant = await work.call()
	changes_under_way = maxi(changes_under_way - 1, 0)
	return result


var _undo_that_failed: GenomeEdit = null
var _redo_that_failed: GenomeEdit = null


func run_position_history(forward: bool) -> void:
	if FeagiCore.requests != null:
		FeagiCore.requests.changes.close_abandoned()
	var edit: GenomeEdit = ui.genome_history.peek_redo() if forward else ui.genome_history.peek_undo()
	if edit == null:
		_waiting_history.assign(_waiting_history.filter(func(waiting: bool) -> bool: return waiting != forward)) # one answer is enough
		var empty_message: StringName = "Nothing to redo" if forward else "Nothing to undo"
		ui._notification_system.add_notification(empty_message)
		return
	if not edit.can_undo():
		ui.genome_history.drop_undo()
		ui._notification_system.add_notification("The %s can't be undone. Undo again for the step before it." % edit.label)
		return
	var was_accepting := ui.genome_history.is_accepting()
	_set_history_accepting(false)
	FeagiCore.requests.ports.begin_many()
	var outcome: Dictionary = await GenomeEditApplier.apply(edit, forward)
	await FeagiCore.requests.ports.end_many()
	_set_history_accepting(was_accepting)
	if not bool(outcome.get("ok", false)):
		if bool(outcome.get("declined", false)):
			_waiting_history.clear() # what was pressed meanwhile counted on this step: not asked again, no other step moves
			return # they said no to what the step costs: it stays, and there is nothing to say
		# Kept, a delete that can never be undone would block every earlier step
		if bool(outcome.get("never_restorable", false)):
			_undo_that_failed = null
			ui.genome_history.drop_unrestorable_delete()
			ui._notification_system.add_notification("The %s can't be undone. Undo again for the step before it." % edit.label)
			return
		var hopeless := edit is GenomeChangeEdit and GenomeChangeApplier.needs_something_gone((edit as GenomeChangeEdit).parts)
		if not forward and (hopeless or _undo_that_failed == edit): # it would block every step before it
			_undo_that_failed = null
			ui.genome_history.drop_undo()
			ui._notification_system.add_notification("The %s can't be undone. Undo again for the step before it." % edit.label)
			return
		if forward and (hopeless or _redo_that_failed == edit): # nothing after it can be redone either
			_redo_that_failed = null
			ui.genome_history.drop_redo()
			ui._notification_system.add_notification("The %s can't be redone." % edit.label)
			return
		_undo_that_failed = null if forward else edit
		_redo_that_failed = edit if forward else null
		var failed_message: StringName = "Redo failed" if forward else "Undo failed"
		ui._notification_system.add_notification(failed_message, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	if forward:
		ui.genome_history.confirm_redo()
	else:
		ui.genome_history.confirm_undo()
	get_node("/root/DesktopTeamEvents").count_own_step(1 if forward else -1, true)
	if not edit is PositionEdit: # an area that came back can be the trigger of a modulator, and stands with the circuit it works for
		FeagiCore.requests.modulators.modulators_changed.emit()
	ui.genome_saver.unsaved = true
	stepped.emit()
	var gone: PackedStringArray = outcome.get("gone", PackedStringArray())
	if not gone.is_empty():
		ui._notification_system.add_notification("%s the %s, because the modulator %s no longer exists." % ["Skipped" if outcome["skipped"] else "Only partly " + ("redid" if forward else "undid"), edit.label, " and ".join(gone)])
		return
	var verb := "Redid" if forward else "Undid"
	ui._notification_system.add_notification("%s %s.%s" % [verb, _inside_sentence(edit.label), "" if edit.can_redo() else " It can't be redone."])
	if bool(outcome.get("save_failed", false)):
		ui._notification_system.add_notification(
			"The change was applied but the genome save failed.",
			NotificationSystemNotification.NOTIFICATION_TYPE.WARNING
		)


## "Move of A" becomes "move of A", "PSP max change" stays.
static func _inside_sentence(label: String) -> String:
	return label if label.length() > 1 and label[1] != label[1].to_lower() else label.left(1).to_lower() + label.substr(1)
