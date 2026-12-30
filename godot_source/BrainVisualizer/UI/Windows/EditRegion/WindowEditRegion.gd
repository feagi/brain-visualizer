extends BaseDraggableWindow
class_name WindowEditRegion

## Everything about one circuit, in the right panel while that is shown. What is changed applies by itself.

const WINDOW_NAME: StringName = "edit_region"
const APPLY_DELAY_SEC: float = 0.5 ## A held arrow of the position gives one change, and one step of undo
const BUTTON_PREFAB: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Scroll/ScrollIItemPrefab.tscn")

var _region_name: TextInput
var _region_ID: TextInput
var _region_description: MultiLineTextInput
var _region_parent: Button
var _region_3D_position: Vector3iSpinboxField
var _scroll_section: ScrollSectionGeneric
var _editing_region: BrainRegion
var _apply_timer: Timer
var _brain_region_preview: UI_BrainMonitor_BrainRegionPreview

func _init() -> void:
	docks = true


func shows_object(object: GenomeObject) -> bool:
	return object == _editing_region


func _escape_clears_selection() -> bool:
	return docked


func _ready() -> void:
	super()
	_apply_timer = Timer.new()
	_apply_timer.one_shot = true
	_apply_timer.wait_time = APPLY_DELAY_SEC
	_apply_timer.timeout.connect(_apply)
	add_child(_apply_timer)
	_region_name = _window_internals.get_node("HBoxContainer3/TextInput")
	_region_ID = _window_internals.get_node("HBoxContainer/TextInput")
	_region_description = _window_internals.get_node("DescriptionSection/DescriptionText")
	_region_parent = _window_internals.get_node("HBoxContainer5/Button")
	_region_3D_position = _window_internals.get_node("HBoxContainer2/Vector3fField")
	_scroll_section = _window_internals.get_node("ScrollSectionGenericTemplate/PanelContainer/ScrollSectionGeneric")

func setup(editing_region: BrainRegion) -> void:
	_setup_base_window(WINDOW_NAME)
	if editing_region.is_root_region():
		push_warning("UI WINDOW: Unable to create window for editing regions for the root region! Closing the window!")
		close_window()
		return
	_editing_region = editing_region
	_show_text(_region_name, editing_region.friendly_name)
	_region_ID.text = editing_region.region_ID
	_region_description.text = String(editing_region.description)
	_region_parent.text = editing_region.current_parent_region.shown_name
	_region_parent.pressed.connect(func() -> void: BV.WM.spawn_move_to_region([_editing_region] as Array[GenomeObject], _editing_region.current_parent_region))
	editing_region.parent_region_updated.connect(func(_old: BrainRegion, now: BrainRegion) -> void: _region_parent.text = now.shown_name)
	# changed elsewhere, or undone
	_known = {_region_name: String(editing_region.friendly_name), _region_description: String(editing_region.description)}
	editing_region.friendly_name_updated.connect(func(now: StringName) -> void: _follow(_region_name, now))
	editing_region.description_updated.connect(func(now: StringName) -> void: _follow(_region_description, now))
	editing_region.coordinates_3D_updated.connect(func(now: Vector3i) -> void:
		if _apply_timer.is_stopped():
			_cleanup_preview()
			_region_3D_position.current_vector = now)
	_region_3D_position.current_vector = editing_region.coordinates_3D
	BV.UI.views.being_moved.connect(_follow_drag)
	_list_contents()
	for contents_changed: Signal in [editing_region.cortical_area_added_to_region, editing_region.cortical_area_removed_from_region,
			editing_region.subregion_added_to_region, editing_region.subregion_removed_from_region]:
		contents_changed.connect(_list_contents.unbind(1), CONNECT_DEFERRED)
	
	# Connect 3D position changes to update preview
	_region_3D_position.user_updated_vector.connect(_update_preview_position)
	_region_name.text_confirmed.connect(func(_text: String) -> void: _apply())
	_region_description.text_confirmed.connect(func(_text: String) -> void: _apply())


## The numbers go along while the circuit is dragged in a 3D view.
func _follow_drag(object: GenomeObject, place: Vector3i, _size: Vector3i) -> void:
	if object == _editing_region and _apply_timer.is_stopped():
		_region_3D_position.current_vector = place


var _known: Dictionary = {} ## Field to what the circuit had when it was last shown

## Shows a change made elsewhere, such as an undo, unless the user is typing. A field that kept the old text would apply it again.
func _follow(field: Control, now: String) -> void:
	if not field.has_focus() or field.text == _known.get(field, ""):
		_show_text(field, now)
	_known[field] = now


func _show_text(field: Control, text: String) -> void:
	field.set(&"text", text)
	field.set(&"_previous_text" if field is TextEdit else &"previous_text", text) # what an emptied field or Escape goes back to


func _list_contents() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_scroll_section.remove_all_items()
	for members: Array in [_editing_region.contained_regions.duplicate(), _editing_region.contained_cortical_areas.duplicate()]: # as in the Explorer
		members.sort_custom(func(a: GenomeObject, b: GenomeObject) -> bool: return String(a.friendly_name).naturalnocasecmp_to(String(b.friendly_name)) < 0)
		members.map(_load_internal_listing)


## Also when the window is closed without asking it: a preview left behind would keep the circuits at their genome positions.
func _exit_tree() -> void:
	_cleanup_preview()


func _load_internal_listing(genome_object: GenomeObject) -> void:
	if genome_object == null:
		return
	if not genome_object.friendly_name_updated.is_connected(_list_contents):
		genome_object.friendly_name_updated.connect(_list_contents.unbind(1), CONNECT_DEFERRED)
	_scroll_section.add_text_button(genome_object, genome_object.friendly_name, _select.bind(genome_object))


func _select(genome_object: GenomeObject) -> void:
	var selection: SelectionSystem = BV.UI.selection_system
	selection.clear_all_highlighted()
	selection.add_to_highlighted(genome_object)
	selection.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW, [genome_object] as Array[GenomeObject])


func _create_brain_region_preview() -> void:
	# Find the brain monitor scene that contains this region
	var brain_monitor_3d = _find_brain_monitor_containing_region()
	if brain_monitor_3d == null:
		push_warning("🔮 Could not find brain monitor to create preview")
		return
	
	# Create the preview
	_brain_region_preview = brain_monitor_3d.preview_placement.create_brain_region_preview(_editing_region, _editing_region.coordinates_3D + _shift(), false, false, true)

func _find_brain_monitor_containing_region() -> UI_BrainMonitor_3DScene:
	# Look for any brain monitor that has this region
	var brain_monitors = get_tree().get_nodes_in_group("brain_monitors")
	for bm in brain_monitors:
		if bm is UI_BrainMonitor_3DScene:
			if bm._brain_region_visualizations_by_ID.has(_editing_region.region_ID):
				return bm
	
	# If not found in groups, try through the UI manager
	if BV.UI != null and BV.UI.temp_root_bm != null:
		return BV.UI.temp_root_bm
	
	return null

## From the circuit's genome position to where the view draws it.
func _shift() -> Vector3i:
	var view: UI_BrainMonitor_3DScene = _find_brain_monitor_containing_region()
	var circuit: UI_BrainMonitor_BrainRegion3D = view._brain_region_visualizations_by_ID.get(_editing_region.region_ID, null) if view != null else null
	return circuit.display_offset() if circuit != null and is_instance_valid(circuit) else Vector3i.ZERO


## The preview only comes once the position is being changed.
func _update_preview_position(new_position: Vector3i) -> void:
	if not _brain_region_preview:
		if new_position == _editing_region.coordinates_3D: # the field also reports its first value
			return
		_create_brain_region_preview()
	if _brain_region_preview:
		_brain_region_preview.update_position_with_new_FEAGI_coordinate(new_position + _shift())
	_apply_timer.start()

func _cleanup_preview() -> void:
	if _brain_region_preview:
		_brain_region_preview.cleanup()
		_brain_region_preview = null

## Override to ensure preview cleanup
func close_window() -> void:
	if _editing_region != null and not is_queued_for_deletion() and _has_changes():
		_apply()
	_cleanup_preview()
	super()

## Opens this circuit in its own 3D tab.
func _on_press_open_circuit() -> void:
	BV.UI.views.open_circuit_in_3d(_editing_region)


## OVERRIDDEN: Escape in a field puts back what it said and leaves the window open.
func _cancel_typing() -> bool:
	var typing_in: Control = get_viewport().gui_get_focus_owner()
	if typing_in == null or not is_ancestor_of(typing_in) or not (typing_in is LineEdit or typing_in is TextEdit):
		return false
	_apply_timer.stop()
	_show_all()
	typing_in.release_focus()
	return true


func _show_all() -> void:
	_cleanup_preview()
	_show_text(_region_name, _editing_region.friendly_name)
	_show_text(_region_description, _editing_region.description)
	_region_3D_position.current_vector = _editing_region.coordinates_3D


func _has_changes() -> bool:
	return is_instance_valid(_editing_region) and _editing_region.region_ID in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions \
			and (_region_name.text != String(_editing_region.friendly_name) or _region_description.text != String(_editing_region.description) \
			or _region_3D_position.current_vector != _editing_region.coordinates_3D)


func _apply() -> void:
	_apply_timer.stop()
	if _region_name.text.strip_edges() == "": # a circuit needs a name
		_show_text(_region_name, _editing_region.friendly_name)
	if not _has_changes():
		_cleanup_preview()
		return
	var circuit := _editing_region
	var new_name: String = _region_name.text
	var renamed: bool = new_name != String(circuit.friendly_name)
	var after_pos: Vector3i = _region_3D_position.current_vector
	var view: UI_BrainMonitor_3DScene = _find_brain_monitor_containing_region()
	if view != null and after_pos != circuit.coordinates_3D:
		view.preview_placement.hold_circuit(circuit, after_pos)
	var result: FeagiRequestOutput = await FeagiCore.requests.circuits.edit_region_object(circuit, circuit.current_parent_region, new_name, StringName(_region_description.text), circuit.coordinates_2D, after_pos)
	if result == null or result.has_errored or not result.success:
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Circuit update failed", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		if is_inside_tree() and not is_queued_for_deletion():
			_show_all()
		return
	if renamed:
		SelectionActions.say_if_name_is_taken(new_name, SelectionActions.all_circuits(), circuit)
	if _apply_timer.is_stopped():
		_cleanup_preview()
