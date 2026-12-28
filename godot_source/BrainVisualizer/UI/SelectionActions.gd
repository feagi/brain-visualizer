extends RefCounted
class_name SelectionActions
## What the keyboard does with the selected areas, circuits and classifiers.

static var neurons_are_newest: bool = false ## Neurons were picked after the last area or circuit was selected
static var neurons_cleared_in: int = -10 ## The frame in which Delete cleared neurons. The same key press must not delete their area too
static var _line_up: String = "" ## What is typed of S, axis, 0


## Returns &"delete", &"duplicate", &"rename", &"select_all", or &"".
static func shortcut(keycode: Key, with_command: bool, shift_pressed: bool, alt_pressed: bool, is_mac: bool = OS.get_name() == "macOS") -> StringName:
	if with_command and shift_pressed and not alt_pressed:
		return {KEY_A: &"add", KEY_R: &"new_rule"}.get(keycode, &"")
	if shift_pressed and not alt_pressed and not with_command and keycode == KEY_A:
		return &"add"
	if shift_pressed or alt_pressed:
		return &""
	if with_command:
		return {KEY_D: &"duplicate", KEY_A: &"select_all"}.get(keycode, &"")
	if keycode == KEY_DELETE or (is_mac and keycode == KEY_BACKSPACE):
		return &"delete"
	return &"rename" if keycode == KEY_F2 else &""


## Returns false when the key is not for the selection, so that others get it.
static func run(action: StringName) -> bool:
	if not FeagiCore.can_interact_with_feagi():
		return false
	if _is_working_elsewhere():
		if action in [&"delete", &"duplicate", &"rename"]:
			_say_what_comes_first()
		return false
	match action:
		&"select_all":
			return _select_all()
		&"add":
			if [KEY_W, KEY_S, KEY_D, KEY_Q, KEY_E].any(func(key: Key) -> bool: return Input.is_physical_key_pressed(key)):
				return false # flying fast through the view
			use_view(BV.UI.get_viewport().gui_get_hovered_control()) # it opens at the pointer
			BV.UI.top_bar.show_add_menu()
			return true
		&"new_rule":
			BV.WM.spawn_create_morphology()
			return true
	var selected := BV.UI.selection_system.get_highlighted()
	if selected.is_empty():
		return (action == &"delete" and _delete_modulator_row()) or (action == &"rename" and BV.UI.explorer.edit_modulator_row())
	match action:
		&"delete":
			if Engine.get_process_frames() - neurons_cleared_in <= 1:
				return true
			if delete_is_for_neurons():
				return false
			BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)
			BV.WM.spawn_confirm_deletion(_without_core_areas(selected))
		&"duplicate":
			_duplicate(selected)
		&"rename":
			_ask_name(selected)
	return true


## Delete first unpicks neurons, but not when something else was selected after them: then it is about that.
static func delete_is_for_neurons() -> bool:
	var selected := BV.UI.selection_system.get_highlighted()
	for monitor in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		for id: StringName in monitor.repeated_firing._collect_selected_neuron_coordinates_by_area():
			if neurons_are_newest or selected.is_empty() or selected.any(func(object: GenomeObject) -> bool: return object is AbstractCorticalArea and object.cortical_ID == id):
				return true
	return false


## A modulator is not an object of the scene, so it is only ever selected in the Explorer.
static func _delete_modulator_row() -> bool:
	if Engine.get_process_frames() - neurons_cleared_in <= 1 \
			or BV.UI.views.find_all_brain_monitors_in_scene_tree().any(func(monitor: UI_BrainMonitor_3DScene) -> bool: return monitor.has_selected_neurons()):
		return false
	var modulator := BV.UI.explorer.selected_modulator()
	if modulator == null:
		return false
	BV.WM.ask_to_delete_modulator(modulator.id, str(modulator.definition.get("driver_cortical_id", "")))
	return true


## Why a key for the selection does nothing, where nothing else answers to that key.
static func _say_what_comes_first() -> void:
	if BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) \
			or BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
		BV.NOTIF.add_notification("Finish or close Quick Connect first.")
	elif BV.UI.undo.any_transform_manipulation_active() and not KeybindCatalog.focus_blocks_keybinds(BV.UI.get_viewport().gui_get_focus_owner()):
		BV.NOTIF.add_notification("Finish the move first: Enter places it, Esc cancels.")


## Text fields and open editors keep their keys. Picking areas for a connection is not a selection to act on.
static func _is_working_elsewhere() -> bool:
	for usecase in [SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT, SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON]:
		if BV.UI.selection_system.has_override_usecase(usecase):
			return true
	var node: Node = BV.UI.get_viewport().gui_get_focus_owner()
	if KeybindCatalog.focus_blocks_keybinds(node):
		return true
	while node != null:
		if node is BaseDraggableWindow:
			return not (node is QuickCorticalMenu) and not (node as BaseDraggableWindow).docked # the properties panel is no window in the way
		node = node.get_parent()
	return BV.UI.undo.any_transform_manipulation_active()


static func _select_all() -> bool:
	var under := BV.UI.get_viewport().gui_get_hovered_control()
	if under is NeuronLayerGrid:
		under.select_all_asked.emit()
		return true
	var over: Node = under
	while over != null: # not the areas behind the window the user works in
		if over is BaseDraggableWindow and not over is QuickCorticalMenu and not (over as BaseDraggableWindow).docked:
			return true
		over = over.get_parent()
	use_view(under)
	var region := region_in_view()
	if region == null:
		return false
	var all: Array[GenomeObject] = []
	all.append_array(region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: # a hidden one would be edited unseen
		return not AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID) or UI_BrainMonitor_CorePlates.is_shown(area)))
	all.append_array(region.contained_regions)
	all.append_array(region.contained_classifiers)
	var selection := BV.UI.selection_system
	selection.clear_all_highlighted()
	selection.add_many_to_highlighted(all)
	selection.select_objects()
	return true


static var _view_in_use: Node = null ## The view last opened or clicked


## The view that [param node] is part of is now the one that the keyboard works on. Outside every view nothing changes.
static func use_view(node: Node) -> void:
	while node != null:
		if node is CircuitBuilder or node is UI_BrainMonitor_3DScene:
			_view_in_use = node
			return
		node = node.get_parent()


## The circuit in the view last opened or clicked, else the one in the 3D view.
## The Circuit Builder on screen, or null.
static func builder_in_view() -> CircuitBuilder:
	for graph in BV.UI.find_children("*", "GraphEdit", true, false):
		if graph is CircuitBuilder and graph.is_visible_in_tree():
			return graph
	return null


static func region_in_view() -> BrainRegion:
	return _region_in_view()


## Where a new area goes: the circuit in view. In the main view it is the selected circuit, the one that holds the selected areas, or the only one there is.
static func circuit_to_add_to() -> BrainRegion:
	var region := region_in_view()
	if region == null or not region.is_root_region():
		return region
	var chosen: Dictionary = {}
	for object: GenomeObject in BV.UI.selection_system.get_highlighted():
		var circuit: BrainRegion = object if object is BrainRegion else object.current_parent_region
		chosen[circuit.current_parent_region if circuit != null and circuit.is_classifier_circuit else circuit] = true
	if chosen.size() == 1 and chosen.keys()[0] != null and holds_areas(chosen.keys()[0]):
		return chosen.keys()[0]
	var circuits: Array = all_circuits().filter(func(circuit: BrainRegion) -> bool: return holds_areas(circuit) and not circuit.is_classifier_circuit)
	return circuits[0] if circuits.size() == 1 else region


## Adds a circuit inside [param parent], or in the circuit in view, and selects it. [param contents] move into it.
## Its name and place can be changed afterwards.
static func add_circuit(parent: BrainRegion = null, contents: Array[GenomeObject] = []) -> void:
	if parent == null:
		parent = region_in_view()
	if parent == null or parent.is_display_only:
		parent = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if parent == null:
		return
	var taken: Array = all_circuits().map(func(circuit: BrainRegion) -> String: return String(circuit.friendly_name).to_lower())
	var number: int = 1
	while "circuit %d" % number in taken:
		number += 1
	var monitor: UI_BrainMonitor_3DScene = BV.UI.temp_root_bm if parent.is_root_region() else BV.UI.views.get_brain_monitor_for_region(parent)
	var place: Vector3i = monitor.preview_placement.suggest_feagi_position_for_new_circuit_visible_open_space() if monitor != null else Vector3i.ZERO
	BV.WM.set_suppress_auto_open_3d_tabs(true, 8000)
	var answer: FeagiRequestOutput = await FeagiCore.requests.circuits.create_region(parent, contents, "Circuit %d" % number, Vector2i(place.x, place.z), place)
	if answer == null or not answer.success:
		return # the request has told the user
	var added: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(answer.decode_response_as_dict().get("region_id", ""))
	if added != null:
		BV.UI.selection_system.clear_all_highlighted()
		BV.UI.selection_system.add_to_highlighted(added)


## Interconnect and memory areas belong in a circuit. The main view would not even show a memory area.
static func holds_areas(region: BrainRegion) -> bool:
	return region != null and not region.is_root_region() and not region.is_display_only


## True when [param region] can get such an area. Tells the user when it can't.
static func check_holds_areas(region: BrainRegion) -> bool:
	if not holds_areas(region):
		BV.NOTIF.add_notification("Select or open a circuit first. Interconnect and memory areas go inside one.")
		return false
	return true


static func _region_in_view() -> BrainRegion:
	if is_instance_valid(_view_in_use) and _view_in_use.is_visible_in_tree() and _view_in_use.representing_region != null:
		return _view_in_use.representing_region
	var monitor := BV.UI.views.get_active_brain_monitor()
	return monitor.representing_region if monitor != null else null


static var _copied: GenomeObject = null ## The area or circuit that Paste makes a copy of. Null when neurons were copied last


static func _can_be_copied(object: GenomeObject) -> bool:
	return (object is AbstractCorticalArea and object.user_can_clone_this_cortical_area) or (object is BrainRegion and not object.is_root_region())


## Ctrl+A takes the core areas along. They always stay, which is no reason to keep the rest.
static func _without_core_areas(objects: Array[GenomeObject]) -> Array[GenomeObject]:
	var others: Array[GenomeObject] = objects.filter(func(object: GenomeObject) -> bool: return not object is CoreCorticalArea)
	return objects if others.is_empty() else others


## Copies the selected neurons, or else the selected area or circuit. Returns false when the key is not for the selection.
static func copy() -> bool:
	var selected := BV.UI.selection_system.get_highlighted()
	var of_circuit: bool = not neurons_are_newest and selected.any(func(object: GenomeObject) -> bool: return object is BrainRegion)
	if not of_circuit and BV.UI.voxel_capture.can_copy_voxels_from_selection() and BV.UI.voxel_capture.copy_selected_voxels_to_clipboard():
		_copied = null
		return true
	if selected.is_empty() or _is_working_elsewhere():
		return false
	if selected.size() > 1 or not _can_be_copied(selected[0]):
		BV.NOTIF.add_notification("Select one area or circuit to copy." if selected.size() > 1 else "%s can't be copied." % selected[0].friendly_name)
		_copied = null # else pasting would add what was copied before
		return true
	_copied = selected[0]
	BV.NOTIF.add_notification("Copied %s. Paste adds another one." % _copied.friendly_name)
	return true


static func paste() -> bool:
	if is_instance_valid(_copied) and (_copied in all_areas() or _copied in all_circuits()):
		if _is_working_elsewhere():
			return false
		if _copied is AbstractCorticalArea:
			QuickAdd.copy_of(_copied)
		else:
			QuickAdd.copy_of_circuit(_copied)
		return true
	return BV.UI.voxel_capture.try_paste_clipboard_voxels_to_hovered_area()


## Asks which circuit the selection goes into.
static func move_to_circuit() -> void:
	var selected := BV.UI.selection_system.get_highlighted()
	if not can_move_to_circuit(selected):
		return
	BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)
	BV.WM.spawn_move_to_region(selected, selected[0].current_parent_region)


static func can_move_to_circuit(selected: Array[GenomeObject]) -> bool:
	return not selected.is_empty() and selected.all(func(object: GenomeObject) -> bool:
		return (object is BrainRegion and not object.is_root_region()) or (object is AbstractCorticalArea and object.can_exist_in_subregion))


static func _duplicate(selected: Array[GenomeObject]) -> void:
	var one := selected[0]
	if selected.size() == 1 and one is AbstractCorticalArea and one.user_can_clone_this_cortical_area:
		BV.WM.spawn_clone_cortical(one)
	elif selected.size() == 1 and one is BrainRegion and not one.is_root_region():
		BV.WM.spawn_clone_region(one)
	else:
		BV.NOTIF.add_notification("Select one area or circuit to duplicate." if selected.size() > 1 else "%s can't be duplicated." % one.friendly_name)
		return
	BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)


static func _ask_name(selected: Array[GenomeObject]) -> void:
	var one := selected[0]
	if selected.size() > 1:
		BV.NOTIF.add_notification("Select one thing to rename.")
		return
	if (one is AbstractCorticalArea and not one.user_can_edit_name) or (one is BrainRegion and one.is_root_region()):
		BV.NOTIF.add_notification("%s can't be renamed." % one.friendly_name)
		return
	BV.WM.force_close_window(QuickCorticalMenu.WINDOW_NAME)
	var line := LineEdit.new()
	line.text = one.friendly_name
	var popup: WindowConfigurablePopup = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup("Rename", "New name for %s" % one.friendly_name, func() -> void: rename(one, line.text), "Rename"))
	popup._window_internals.add_child(line)
	popup._window_internals.move_child(line, popup._message_box.get_index() + 1)
	popup.set_enter_confirms_button("Rename")
	line.grab_focus()
	line.select_all()


## Two things may have one name, but whoever does that should know. [param named] is what has or gets the name, or null while it is being made.
static func say_if_name_is_taken(new_name: String, among: Array, named: GenomeObject = null) -> void:
	var wanted := new_name.strip_edges().to_lower()
	for other: GenomeObject in among:
		if other != named and String(other.friendly_name).strip_edges().to_lower() == wanted:
			BV.NOTIF.add_notification("There is another %s called %s." % ["circuit" if other is BrainRegion else "area", other.friendly_name],
				NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
			return


static func all_areas() -> Array:
	return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()


static func all_circuits() -> Array:
	return FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values()


static func rename(object: GenomeObject, new_name: String) -> void:
	new_name = new_name.strip_edges()
	if new_name == "" or new_name == object.friendly_name or not is_instance_valid(object):
		return
	object = GenomeClassifier.of_circuit(object)
	var requests: FEAGIRequests = FeagiCore.requests
	var result: FeagiRequestOutput
	if object is AbstractCorticalArea:
		var old_name: String = object.friendly_name
		requests.changes.begin("rename of %s" % old_name)
		result = await requests.areas.update_cortical_area(object.cortical_ID, {"cortical_name": new_name})
		if result.success:
			await requests.modulators.follow_area_name(object, old_name)
		requests.changes.end()
	elif object is BrainRegion:
		result = await requests.circuits.edit_region_object(object, object.current_parent_region, new_name, object.description, object.coordinates_2D, object.coordinates_3D)
	else:
		result = await requests.classifiers.edit_classifier(object, new_name, object.coordinates_3D, object.current_parent_region.region_ID)
	if not result.success:
		BV.NOTIF.add_notification("Could not rename %s." % object.friendly_name, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	elif object is AbstractCorticalArea or object is BrainRegion:
		say_if_name_is_taken(new_name, all_areas() if object is AbstractCorticalArea else all_circuits(), object)


static func arrange_block_reason(areas: Array[AbstractCorticalArea]) -> String:
	if areas.size() < SelectionArrange.ALIGN_MINIMUM_COUNT:
		return "Select at least 2 areas to arrange them."
	var parent_region: BrainRegion = areas[0].current_parent_region
	if parent_region == null:
		return "Arrange requires every selected area to belong to a circuit."
	for area in areas:
		if area == null:
			return "Arrange requires every selected area to belong to a circuit."
		if AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID):
			return "Reserved core areas cannot be arranged."
		if area.current_parent_region != parent_region:
			return "Arrange requires all selected areas to be in the same circuit."
	return ""


## S, then X, Y or Z, then 0 levels the selection on that axis and spaces it evenly. See [method organize].
## Returns true when the key belongs to that sequence. S only starts it with at least two areas selected, else S moves the camera.
static func line_up_key(event: InputEventKey) -> bool:
	if event.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		return false
	var modified := event.ctrl_pressed or event.meta_pressed or event.shift_pressed or event.alt_pressed
	var selected := BV.UI.selection_system.get_highlighted()
	if modified or selected.size() < SelectionArrange.ALIGN_MINIMUM_COUNT or not FeagiCore.can_interact_with_feagi() or _is_working_elsewhere():
		_line_up = ""
		return false
	if event.echo:
		return _line_up != ""
	var started := _line_up != ""
	var step := next_line_up(_line_up, event.keycode)
	_line_up = step if step.length() < 3 else ""
	match step.length():
		1:
			BV.NOTIF.add_notification("Organize: press X, Y or Z, then 0. Esc cancels.")
		2:
			BV.NOTIF.add_notification("Organize level on %s: press 0. Esc cancels." % step[1])
		3:
			organize(selected, "XYZ".find(step[1]))
	return step != "" or (started and event.keycode == KEY_ESCAPE)


## Escape reaches open windows before [method line_up_key]. Returns true when the sequence had begun.
static func cancel_line_up() -> bool:
	var started := _line_up != ""
	_line_up = ""
	return started


## [param typed] is "", "S" or "S" and an axis. Returns what is typed now: "SZ0" is complete, "" is no longer the sequence.
static func next_line_up(typed: String, keycode: Key) -> String:
	if keycode == KEY_S:
		return "S"
	if typed != "" and keycode in [KEY_X, KEY_Y, KEY_Z]:
		return "S" + OS.get_keycode_string(keycode)
	if typed.length() == 2 and keycode in [KEY_0, KEY_KP_0]:
		return typed + "0"
	return ""


## Lays the selected areas, and circuits inside a circuit, out as one even sheet that is level on [param axis]. One undo step.
## On the main view BV gives circuits a place of its own, and core areas have fixed places, so those stay. So does what
## stands on a plate or is not drawn: its place in the genome would change unseen.
static func organize(selected: Array[GenomeObject], axis: int) -> void:
	if _organizing:
		return
	var home: BrainRegion = null
	var movable: Array[GenomeObject] = []
	for object in selected:
		if (object is AbstractCorticalArea and not AbstractCorticalArea.is_reserved_system_core_area(object.cortical_ID)) \
				or (object is BrainRegion and object.current_parent_region != null and not object.current_parent_region.is_root_region()):
			if home != null and object.current_parent_region != home:
				BV.NOTIF.add_notification("Select areas of one circuit to organize them.")
				return
			home = object.current_parent_region
			movable.append(object)
	var monitor := BV.UI.views.get_brain_monitor_for_region(home)
	if monitor != null:
		var free: Dictionary = {}
		for viz in monitor.compact_view.free_areas():
			free[viz.cortical_area] = true
		movable = movable.filter(func(object: GenomeObject) -> bool: return not object is AbstractCorticalArea or free.has(object))
		if movable.is_empty() and not selected.is_empty():
			BV.NOTIF.add_notification("These have fixed places in this view. Open a circuit to organize its areas.")
			return
	var objects: Array[GenomeObject] = []
	var corners: Array[Vector3i] = []
	var sizes: Array[Vector3i] = []
	for object in movable:
		if object is AbstractCorticalArea:
			corners.append(object.coordinates_3D)
			sizes.append(object.dimensions_3D)
		else:
			var box: AABB = monitor.scene_bounds.genome_box_of_circuit(object) if monitor != null else AABB()
			if box.size == Vector3.ZERO: # not drawn, so its size is not known
				continue
			corners.append(Vector3i(box.position.round()))
			sizes.append(Vector3i(box.size.ceil()))
		objects.append(object)
	if objects.size() < SelectionArrange.ALIGN_MINIMUM_COUNT:
		BV.NOTIF.add_notification("Select at least 2 areas to organize them.")
		return
	var planned := SelectionArrange.organize(corners, sizes, axis)
	if monitor != null:
		var aside := _clear_of(monitor.scene_bounds.genome_box_of_plates(), planned, sizes, axis)
		for index in planned.size():
			planned[index] += aside
	var moves: Dictionary = {}
	for index in objects.size():
		if planned[index] != corners[index]:
			moves[objects[index]] = objects[index].coordinates_3D + planned[index] - corners[index]
	if moves.is_empty():
		BV.NOTIF.add_notification("Already organized on %s." % SelectionArrange.axis_label(axis))
		return
	_organizing = true
	var all_moved := await _move("Organize", moves)
	_organizing = false
	if all_moved:
		BV.NOTIF.add_notification("Organized %d on %s. Ctrl+Z puts them back." % [objects.size(), SelectionArrange.axis_label(axis)])
	if is_instance_valid(monitor):
		monitor.framing.show_whole_circuit(axis)


static var _organizing: bool = false


## What [method apply_compact_layout] would move in the 3D view in use.
static func compact_moves() -> Dictionary[GenomeObject, Vector3i]:
	var monitor := BV.UI.views.get_brain_monitor_for_region(region_in_view())
	return monitor.compact_view.shown_positions() if monitor != null else {} as Dictionary[GenomeObject, Vector3i]


## Writes the positions that Compact shows to the genome, as one undo step.
static func apply_compact_layout() -> void:
	var moves := compact_moves()
	if _organizing or moves.is_empty() or not FeagiCore.can_interact_with_feagi():
		return
	_organizing = true
	BV.UI.views.get_brain_monitor_for_region(region_in_view()).compact_view.settle(moves)
	var all_moved := await _move("Apply Compact Layout", moves)
	_organizing = false
	if all_moved:
		BV.NOTIF.add_notification("Moved %d closer together. Ctrl+Z puts them back." % moves.size())


## How far a sheet must go to stay clear of [param plates]: up, or to the back when it lies flat.
static func _clear_of(plates: AABB, corners: Array[Vector3i], sizes: Array[Vector3i], axis: int) -> Vector3i:
	var sheet := AABB(corners[0], sizes[0])
	for index in corners.size():
		sheet = sheet.merge(AABB(corners[index], sizes[index]))
	if plates.size == Vector3.ZERO or not sheet.intersects(plates):
		return Vector3i.ZERO
	var way: int = SelectionArrange.Axis.Z if axis == SelectionArrange.Axis.Y else SelectionArrange.Axis.Y
	var by := Vector3i.ZERO
	by[way] = ceili(plates.end[way] - sheet.position[way]) + SelectionArrange.ORGANIZE_GAP
	return by


## Moves areas and circuits (object to position) as one undo step, and saves the genome once. Returns false if FEAGI refused any.
static func _move(label: String, moves: Dictionary) -> bool:
	var requests: FEAGIRequests = FeagiCore.requests
	var before: Dictionary = {}
	var area_moves: Dictionary = {}
	for object: GenomeObject in moves:
		before[object] = object.coordinates_3D
		if object is AbstractCorticalArea:
			area_moves[object] = moves[object]
	var refused: PackedStringArray = []
	var refused_areas: Array[StringName] = []
	if not area_moves.is_empty():
		refused_areas = await requests.areas.move_cortical_areas_3D(area_moves)
	var edit := PositionEdit.new()
	edit.label = label
	for object: GenomeObject in moves:
		if object is AbstractCorticalArea:
			if object.cortical_ID in refused_areas:
				refused.append(object.friendly_name)
			else:
				edit.add_cortical_3d(object.cortical_ID, before[object], moves[object])
			continue
		var circuit := object as BrainRegion
		circuit.FEAGI_change_coordinates_3D(moves[object]) # first, so that the request does not make an undo step of its own
		var result: FeagiRequestOutput = await requests.circuits.edit_region_object(
			circuit, circuit.current_parent_region, circuit.friendly_name, circuit.description, circuit.coordinates_2D, moves[object])
		if result.success:
			edit.add_region_3d(circuit.region_ID, before[object], moves[object])
		else:
			circuit.FEAGI_change_coordinates_3D(before[object])
			refused.append(circuit.friendly_name)
	if not edit.is_empty():
		BV.UI.undo.record_position_edit(edit)
		requests.genome.save_genome_soon()
	if not refused.is_empty():
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"%s failed" % label,
			"FEAGI refused to move %d of %d. They are back where they were.\n\n%s" % [refused.size(), moves.size(), ", ".join(refused)]))
	return refused.is_empty()


## Moves areas of one circuit into line, as one undo step, and saves the genome once.
static func arrange(areas: Array[AbstractCorticalArea], action: StringName, axis: int) -> void:
	var block_reason := SelectionActions.arrange_block_reason(areas)
	if not block_reason.is_empty():
		BV.NOTIF.add_notification(block_reason)
		return
	if action == SelectionArrange.ACTION_DISTRIBUTE and areas.size() < SelectionArrange.DISTRIBUTE_MINIMUM_COUNT:
		BV.NOTIF.add_notification("Select at least 3 areas to distribute them.")
		return
	if not SelectionArrange.is_axis(axis):
		return
	var current: Array[Vector3i] = []
	for area in areas:
		current.append(area.coordinates_3D)
	var planned: Array[Vector3i] = SelectionArrange.plan_positions(action, current, axis)
	var axis_label := SelectionArrange.axis_label(axis)
	var moves: Dictionary = {}
	for index in areas.size():
		if current[index] != planned[index]:
			moves[areas[index]] = planned[index]
	if moves.is_empty():
		var already := "distributed" if action == SelectionArrange.ACTION_DISTRIBUTE else "aligned"
		BV.NOTIF.add_notification("Selected areas are already %s on %s." % [already, axis_label])
		return
	if not await _move("Arrange", moves):
		return
	var done := "Distributed" if action == SelectionArrange.ACTION_DISTRIBUTE else "Aligned"
	BV.NOTIF.add_notification("%s %d areas on %s." % [done, areas.size(), axis_label])
