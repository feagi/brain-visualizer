extends BaseDraggableWindow
class_name WindowEditRegion

const WINDOW_NAME: StringName = "edit_region"
const BUTTON_PREFAB: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Scroll/ScrollIItemPrefab.tscn")

var _region_name: TextInput
var _region_ID: TextInput
var _region_description: MultiLineTextInput
var _region_parent: Button
var _region_3D_position: Vector3iSpinboxField
var _scroll_section: ScrollSectionGeneric
var _editing_region: BrainRegion
var _editing_region_parent: BrainRegion
var _brain_region_preview: UI_BrainMonitor_BrainRegionPreview

func _ready() -> void:
	super()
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
	_editing_region_parent = editing_region.current_parent_region
	_region_name.text = editing_region.friendly_name
	_region_ID.text = editing_region.region_ID
	_region_description.text = String(editing_region.description)
	_region_parent.text = editing_region.current_parent_region.shown_name
	_region_parent.pressed.connect(func() -> void: BV.WM.spawn_move_to_region([_editing_region] as Array[GenomeObject], _editing_region.current_parent_region))
	editing_region.parent_region_updated.connect(func(_old: BrainRegion, now: BrainRegion) -> void: _editing_region_parent = now; _region_parent.text = now.shown_name)
	editing_region.name_updated.connect(func(now: StringName) -> void: _region_name.text = now) # renamed elsewhere, or undone
	_region_3D_position.current_vector = editing_region.coordinates_3D
	for areas in editing_region.contained_cortical_areas:
		_load_internal_listing(areas)
	for regions in editing_region.contained_regions:
		_load_internal_listing(regions)
	
	# Connect 3D position changes to update preview
	_region_3D_position.user_updated_vector.connect(_update_preview_position)
	track_unsaved_input()

## Also when the window is closed without asking it: a preview left behind would keep the circuits at their genome positions.
func _exit_tree() -> void:
	_cleanup_preview()


func _load_internal_listing(genome_object: GenomeObject) -> void:
	if genome_object == null:
		return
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
	_brain_region_preview = brain_monitor_3d.create_brain_region_preview(_editing_region, _editing_region.coordinates_3D + _shift(), false, false, true)
	print("🔮 Brain region preview created for editing: %s" % _editing_region.friendly_name)

func _find_brain_monitor_containing_region() -> UI_BrainMonitor_3DScene:
	# Look for any brain monitor that has this region
	var brain_monitors = get_tree().get_nodes_in_group("brain_monitors")
	for bm in brain_monitors:
		if bm is UI_BrainMonitor_3DScene:
			if bm._brain_region_visualizations_by_ID.has(_editing_region.friendly_name):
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
		print("🔮 Updated preview position to: %s" % new_position)

func _cleanup_preview() -> void:
	if _brain_region_preview:
		_brain_region_preview.cleanup()
		_brain_region_preview = null
		print("🔮 Cleaned up brain region preview")

## Override to ensure preview cleanup
func close_window() -> void:
	_cleanup_preview()
	super()

func _on_press_cancel():
	close_window()

## Opens this circuit in its own 3D tab.
func _on_press_open_circuit() -> void:
	BV.UI.open_circuit_in_3d(_editing_region)


func _on_press_update() -> void:
	var after_pos: Vector3i = _region_3D_position.current_vector
	var view: UI_BrainMonitor_3DScene = _find_brain_monitor_containing_region()
	if view != null and after_pos != _editing_region.coordinates_3D:
		view.hold_circuit(_editing_region, after_pos)
	var result: FeagiRequestOutput = await FeagiCore.requests.edit_region_object(_editing_region, _editing_region_parent, _region_name.text, StringName(_region_description.text), _editing_region.coordinates_2D, after_pos)
	if result == null or result.has_errored:
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Circuit update failed", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	SelectionActions.say_if_name_is_taken(_region_name.text, SelectionActions.all_circuits(), _editing_region)
	close_window()

