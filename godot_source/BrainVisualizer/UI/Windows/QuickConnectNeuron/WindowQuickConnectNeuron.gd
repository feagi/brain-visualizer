extends BaseDraggableWindow
class_name WindowQuickConnectNeuron

const WINDOW_NAME: StringName = "quick_connect_neuron"
const ScenePick = preload("res://BrainVisualizer/UI/Windows/SelectGenomeObject/CorticalExplorerScenePick.gd")


enum MODE {
	CORTICAL_AREA_TO_NEURONS,
	NEURONS_TO_CORTICAL_AREA,
	NEURON_TO_NEURONS
}

enum POSSIBLE_STATES {
	NOT_READY,
	SOURCE,
	DESTINATION,
	READY
}


var current_state: POSSIBLE_STATES:
	get: return _current_state

var _source_panel: PanelContainer
var _source_label: RichTextLabel
var _source_edit_button: TextureButton
var _source_paste_button: TextureButton
var _destination_panel: PanelContainer
var _destination_label: RichTextLabel
var _destination_edit_button: TextureButton
var _destination_paste_button: TextureButton
var _mapping_panel: PanelContainer
var _mapping_label: RichTextLabel
var _mapping_edit_button: TextureButton

var _establish_button: Button


var _current_state: POSSIBLE_STATES = POSSIBLE_STATES.NOT_READY
var _finished_selecting: bool = false

var _source: AbstractCorticalArea = null
var _source_neuron_local_coords: Array[Vector3i] = []
var _destination: AbstractCorticalArea = null
var _destination_areas: Array[AbstractCorticalArea] = []
var _destination_neuron_local_coords: Array[Vector3i] = []
var _source_batch_neurons_by_area: Dictionary[StringName, Array] = {}
var _destination_batch_neurons_by_area: Dictionary[StringName, Array] = {}

var _mode: MODE
var _establishing: bool = false
var _last_clipboard_snapshot: String = ""

func _ready() -> void:
	super()
	_source_panel = _window_internals.get_node("source")
	_source_label = _window_internals.get_node("source/step1/Label")
	_source_edit_button = _window_internals.get_node("source/step1/TextureButton")
	_source_paste_button = _window_internals.get_node("source/step1/PasteTextureButton")
	_destination_panel = _window_internals.get_node("destination")
	_destination_label = _window_internals.get_node("destination/step2/Label")
	_destination_edit_button = _window_internals.get_node("destination/step2/TextureButton")
	_destination_paste_button = _window_internals.get_node("destination/step2/PasteTextureButton")
	_mapping_panel = _window_internals.get_node("confirm")
	_mapping_label = _window_internals.get_node("confirm/step3/Label")
	_mapping_edit_button = _window_internals.get_node("confirm/step3/TextureButton")
	_establish_button = _window_internals.get_node("Establish")
	
	_source_panel.theme_type_variation = "PanelContainer_QC_incomplete"
	_destination_panel.theme_type_variation = "PanelContainer_QC_incomplete"
	_last_clipboard_snapshot = DisplayServer.clipboard_get()
	for part: Control in _source_label.get_parent().get_children() + _destination_label.get_parent().get_children():
		if not part is BaseButton:
			part.mouse_filter = Control.MOUSE_FILTER_PASS # a click on the text is a click on its card
	_source_panel.gui_input.connect(_on_card_input.bind(_source_edit_button, _start_edit_source_config))
	_destination_panel.gui_input.connect(_on_card_input.bind(_destination_edit_button, _start_edit_destination_config))


## A click on a card goes on with that side. Its pen opens the list of areas.
func _on_card_input(event: InputEvent, pen: TextureButton, start: Callable) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not pen.disabled \
			and pen.get_parent().get_parent().theme_type_variation != "PanelContainer_QC_waiting":
		start.call()


func _process(_delta: float) -> void:
	var clipboard_text: String = DisplayServer.clipboard_get()
	if clipboard_text == _last_clipboard_snapshot:
		return
	_last_clipboard_snapshot = clipboard_text
	_refresh_clipboard_paste_buttons()

	
	
func setup(mode: MODE, optional_initial_cortical_area: AbstractCorticalArea) -> void:
	_setup_base_window(WINDOW_NAME)
	_mode = mode
	var picked := _picked_in(optional_initial_cortical_area)
	_clear_picks()
	BV.UI.selection_system.add_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON)
	BV.UI.selection_system.objects_selection_event_called.connect(_on_area_picked_in_list)
	_start_edit_source_config(optional_initial_cortical_area)
	if mode != MODE.CORTICAL_AREA_TO_NEURONS and not picked.is_empty() and (mode == MODE.NEURONS_TO_CORTICAL_AREA or picked["neurons"].size() == 1):
		picked["view"].set_selected_neurons(optional_initial_cortical_area.cortical_ID, picked["neurons"])
	_refresh_clipboard_paste_buttons()


## {"view", "neurons"}: what was picked in [param area] before this window opened. Empty when nothing was.
static func _picked_in(area: AbstractCorticalArea) -> Dictionary:
	if area == null:
		return {}
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		var neurons := view.get_selected_neurons(area.cortical_ID)
		if not neurons.is_empty():
			return {"view": view, "neurons": neurons}
	return {}


static func _clear_picks() -> void:
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		view.clear_all_selected_cortical_area_neurons()


## The side that is done hands over to the one that is still empty.
func _go_on_to_destination() -> void:
	if _destination != null or not is_inside_tree():
		return
	_start_edit_destination_config()
	_source_edit_button.disabled = false


## A click in the explorer on the left chooses the area for the side that has none yet.
func _on_area_picked_in_list(objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT, _overrides: Array[SelectionSystem.OVERRIDE_USECASE]) -> void:
	if context != SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW or _cortical_explorer_owns_mouse_pick() or objects.size() != 1 or not objects[0] is AbstractCorticalArea:
		return
	if _source_panel.theme_type_variation == "PanelContainer_QC_waiting" and _source == null:
		_start_edit_source_config(objects[0])
	elif _source_panel.theme_type_variation == "PanelContainer_QC_waiting" and _source != objects[0] and not _source_neuron_local_coords.is_empty():
		_start_edit_destination_config(objects[0]) # the neurons are picked, and this is where they go
	elif _destination_panel.theme_type_variation == "PanelContainer_QC_waiting" and _destination == null:
		_start_edit_destination_config(objects[0])


func _start_edit_source_config(optional_limit_to_cortical_area: AbstractCorticalArea = null) -> void:
	_clear_picks()
	if _destination_panel.theme_type_variation == "PanelContainer_QC_waiting":
		_end_edit_destination_config()
	_source_panel.theme_type_variation = "PanelContainer_QC_waiting"
	_source = null
	_source_neuron_local_coords = []
	_source_batch_neurons_by_area.clear()
	_mapping_edit_button.disabled = true
	_mapping_label.text = "Mapping"
	_establish_button.disabled = true
	_destination_edit_button.disabled = true
	
	if optional_limit_to_cortical_area != null:
		_source = optional_limit_to_cortical_area
		BV.UI.temp_root_bm.set_further_neuron_selection_restriction_to_cortical_area(optional_limit_to_cortical_area)
		if _mode == MODE.CORTICAL_AREA_TO_NEURONS:
			_update_label_of_source_or_destination(true)
			_end_edit_source_config()
			_start_edit_destination_config()
			_refresh_clipboard_paste_buttons()
			return
		_show_neurons_of(_source)
	if not BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.is_connected(_retrieved_source_neuron_list_change):
		BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.connect(_retrieved_source_neuron_list_change)
	_update_label_of_source_or_destination(true)
	_refresh_clipboard_paste_buttons()


## The neurons asked for can be picked in the properties panel as well. It does not follow the selection by itself while this window is open.
func _show_neurons_of(area: AbstractCorticalArea) -> void:
	if BV.UI.workspace.is_shown(Workspace.SIDE.RIGHT):
		var areas: Array[AbstractCorticalArea] = [area]
		BV.WM.spawn_adv_cortical_properties(areas)


func _retrieved_source_neuron_list_change(area: AbstractCorticalArea, local_coord: Vector3i, added: bool) -> void:
	if not _source_batch_neurons_by_area.is_empty():
		_source_batch_neurons_by_area.clear()
	if _source == null:
		_source = area
		BV.UI.temp_root_bm.set_further_neuron_selection_restriction_to_cortical_area(area)
	if _source != area and _mode == MODE.NEURONS_TO_CORTICAL_AREA and added and not _source_neuron_local_coords.is_empty():
		_start_edit_destination_config.call_deferred(area) # the neurons are picked, and this is where they go
		return
	if _source != area:
		BV.NOTIF.add_notification("The neurons come from %s. Pick them there." % _source.friendly_name)
		return
	_destination_edit_button.disabled = false
	if _mode == MODE.CORTICAL_AREA_TO_NEURONS:
		_update_label_of_source_or_destination(true)
		_end_edit_source_config()
		_refresh_clipboard_paste_buttons()
		return # we dont care about neurons
	
	if added:
		if local_coord in _source_neuron_local_coords:
			pass
		else:
			_source_neuron_local_coords.append(local_coord)
			if _mode == MODE.NEURON_TO_NEURONS:
				_update_label_of_source_or_destination(true)
				_end_edit_source_config() # only need 1 neuron
				_refresh_clipboard_paste_buttons()
				_go_on_to_destination.call_deferred()
				return
	else:
		var search: int = _source_neuron_local_coords.find(local_coord)
		if search != -1:
			_source_neuron_local_coords.remove_at(search)
	_update_label_of_source_or_destination(true)
	_offer_to_establish()
	_refresh_clipboard_paste_buttons()

func _end_edit_source_config() -> void:
	_clear_picks()
	BV.UI.temp_root_bm.remove_neuron_cortical_are_selection_restrictions()
	_source_panel.theme_type_variation = "PanelContainer_QC_Complete"
	_destination_edit_button.disabled = false
	_offer_to_establish()
	if BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.is_connected(_retrieved_source_neuron_list_change):
		BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.disconnect(_retrieved_source_neuron_list_change)
	_refresh_clipboard_paste_buttons()


func _start_edit_destination_config(optional_limit_to_cortical_area: AbstractCorticalArea = null) -> void:
	_clear_picks()
	if _source_panel.theme_type_variation == "PanelContainer_QC_waiting":
		_end_edit_source_config()
	_destination_panel.theme_type_variation = "PanelContainer_QC_waiting"
	_destination = null
	_destination_areas.clear()
	_destination_neuron_local_coords = []
	_destination_batch_neurons_by_area.clear()
	_mapping_edit_button.disabled = true
	_mapping_label.text = "Mapping"
	_establish_button.disabled = true
	_source_edit_button.disabled = true
	
	if optional_limit_to_cortical_area != null:
		_destination = optional_limit_to_cortical_area
		BV.UI.temp_root_bm.set_further_neuron_selection_restriction_to_cortical_area(optional_limit_to_cortical_area)
		if _mode == MODE.NEURONS_TO_CORTICAL_AREA:
			_destination_areas.assign([_destination] if _destination != null else [])
			_update_label_of_source_or_destination(false)
			_end_edit_destination_config()
			_refresh_clipboard_paste_buttons()
			return
		_show_neurons_of(_destination)
	if not BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.is_connected(_retrieved_destination_neuron_list_change):
		BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.connect(_retrieved_destination_neuron_list_change)
	_update_label_of_source_or_destination(false)
	_refresh_clipboard_paste_buttons()


func _retrieved_destination_neuron_list_change(area: AbstractCorticalArea, local_coord: Vector3i, added: bool) -> void:
	# The open explorer records the clicked area. This step must not commit it yet.
	if _cortical_explorer_owns_mouse_pick():
		return
	if not _destination_batch_neurons_by_area.is_empty():
		_destination_batch_neurons_by_area.clear()
	if _destination == null:
		_destination = area
		BV.UI.temp_root_bm.set_further_neuron_selection_restriction_to_cortical_area(area)
	if _destination != area:
		BV.NOTIF.add_notification("The neurons to connect to are in %s. Pick them there." % _destination.friendly_name)
		return
	_source_edit_button.disabled = false
	if _mode == MODE.NEURONS_TO_CORTICAL_AREA:
		_destination_areas.assign([_destination] if _destination != null else [])
		_update_label_of_source_or_destination(false)
		_end_edit_destination_config()
		_refresh_clipboard_paste_buttons()
		return # we dont care about neurons
	
	if added:
		if local_coord in _destination_neuron_local_coords:
			pass
		else:
			_destination_neuron_local_coords.append(local_coord)
	else:
		var search: int = _destination_neuron_local_coords.find(local_coord)
		if search != -1:
			_destination_neuron_local_coords.remove_at(search)
	_update_label_of_source_or_destination(false)
	_offer_to_establish()
	_refresh_clipboard_paste_buttons()

func _end_edit_destination_config() -> void:
	_clear_picks()
	BV.UI.temp_root_bm.remove_neuron_cortical_are_selection_restrictions()
	_destination_panel.theme_type_variation = "PanelContainer_QC_Complete"
	_source_edit_button.disabled = false
	_offer_to_establish()
	if BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.is_connected(_retrieved_destination_neuron_list_change):
		BV.UI.temp_root_bm.cortical_area_selected_neurons_changed_delta.disconnect(_retrieved_destination_neuron_list_change)
	_refresh_clipboard_paste_buttons()




## With both ends picked, the connection can be made at once. The rule can still be changed first.
func _offer_to_establish() -> void:
	var is_ready := _has_enough_information_for_mapping()
	_mapping_edit_button.disabled = not is_ready
	_establish_button.disabled = not is_ready
	if is_ready:
		_define_pattern_morphology_label()


func _mapping_establish_check_pressed() -> void:
	if !_has_enough_information_for_mapping():
		return
	_end_edit_source_config()
	_end_edit_destination_config()
	_define_pattern_morphology_label()
	_establish_button.disabled = false
	_refresh_clipboard_paste_buttons()


func _paste_source_from_clipboard() -> void:
	_apply_clipboard_voxel_selection(true)


func _paste_destination_from_clipboard() -> void:
	_apply_clipboard_voxel_selection(false)


func _cortical_explorer_owns_mouse_pick() -> bool:
	var explorer_open: bool = BV != null and BV.WM != null and WindowSelectGenomeObject.WINDOW_NAME in BV.WM.loaded_windows
	return ScenePick.quick_connect_should_yield_to_explorer(explorer_open)

## Opens Cortical Area Explorer so destinations can be picked from any circuit.
func _open_destination_explorer() -> void:
	if BV == null or BV.WM == null:
		return
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.brain_regions == null:
		return
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region == null:
		return
	var preselected: Array[AbstractCorticalArea] = []
	if not _destination_areas.is_empty():
		preselected = _destination_areas.duplicate()
	elif _destination != null:
		preselected = [_destination]
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_multiple_cortical_area_selection(
		root_region,
		preselected,
		[]
	)
	var window: WindowSelectGenomeObject = BV.WM.spawn_select_genome_object(config)
	if window == null:
		return
	window.final_selection.connect(_on_destination_explorer_selection, CONNECT_ONE_SHOT)


func _on_destination_explorer_selection(genome_objects: Array[GenomeObject]) -> void:
	var areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(genome_objects)
	if areas.is_empty():
		return
	if _mode == MODE.NEURONS_TO_CORTICAL_AREA:
		_apply_explorer_destination_areas(areas)
		return
	_start_edit_destination_config(areas[0])


## Applies whole-area destinations chosen in Cortical Area Explorer (neurons -> cortical area).
func _apply_explorer_destination_areas(areas: Array[AbstractCorticalArea]) -> void:
	if areas.is_empty():
		return
	if _source_panel.theme_type_variation == "PanelContainer_QC_waiting":
		_end_edit_source_config()
	_destination_areas.clear()
	for area in areas:
		if area == null or area in _destination_areas:
			continue
		_destination_areas.append(area)
	_destination = _destination_areas[0]
	_destination_neuron_local_coords.clear()
	_destination_batch_neurons_by_area.clear()
	_update_label_of_source_or_destination(false)
	_end_edit_destination_config()
	_source_edit_button.disabled = false
	_offer_to_establish()
	if _mapping_edit_button.disabled:
		_mapping_label.text = "Mapping"
	else:
		_define_pattern_morphology_label()
		_establish_button.disabled = false
	_refresh_clipboard_paste_buttons()


func _update_label_of_source_or_destination(is_source: bool) -> void:
	var text: String
	if is_source:
		if !_source:
			text = "Select a source cortical area"
		elif _mode == MODE.CORTICAL_AREA_TO_NEURONS:
			text = "Cortical area: %s\nMapping to all neurons!" % _source.friendly_name
		elif not _source_batch_neurons_by_area.is_empty():
			var area_count: int = _source_batch_neurons_by_area.size()
			var voxel_count: int = 0
			for vox in _source_batch_neurons_by_area.values():
				voxel_count += (vox as Array).size()
			text = "Source areas: %d\nNeurons: %d\nFirst area: %s\nAreas:\n%s" % [
				area_count,
				voxel_count,
				_source.friendly_name,
				_build_batch_area_summary(_source_batch_neurons_by_area),
			]
		elif len(_source_neuron_local_coords) == 0:
			text = "Cortical area: %s\nPlease select neurons!"  % _source.friendly_name
		else:
			text = "Cortical area: %s\nNeurons:\n"  % _source.friendly_name
			for vector in _source_neuron_local_coords:
				text += "[%d,%d,%d]\n" % [vector.x, vector.y, vector.z]
		_source_label.text = text
		return
	else:
		if !_destination:
			text = "Select a destination cortical area"
		elif _mode == MODE.NEURONS_TO_CORTICAL_AREA:
			if _destination_areas.size() > 1:
				var dest_names: PackedStringArray = []
				for dest_area in _destination_areas:
					if dest_area != null:
						dest_names.append(dest_area.friendly_name)
				text = "Destination areas (%d):\n - %s\nMapping to all neurons!" % [_destination_areas.size(), "\n - ".join(dest_names)]
			else:
				text = "Cortical area: %s\nMapping to all neurons!"  % _destination.friendly_name
		elif not _destination_batch_neurons_by_area.is_empty():
			var area_count_dest: int = _destination_batch_neurons_by_area.size()
			var voxel_count_dest: int = 0
			for vox in _destination_batch_neurons_by_area.values():
				voxel_count_dest += (vox as Array).size()
			text = "Destination areas: %d\nNeurons: %d\nFirst area: %s\nAreas:\n%s" % [
				area_count_dest,
				voxel_count_dest,
				_destination.friendly_name,
				_build_batch_area_summary(_destination_batch_neurons_by_area),
			]
		elif len(_destination_neuron_local_coords) == 0:
			text = "Cortical area: %s\nPlease select neurons!"  % _destination.friendly_name
		else:
			text = "Cortical area: %s\nNeurons:\n" % _destination.friendly_name
			for vector in _destination_neuron_local_coords:
				text += "[%d,%d,%d]\n" % [vector.x, vector.y, vector.z]
		_destination_label.text = text
		return


func _has_enough_information_for_mapping() -> bool:
	if !_source or !_destination:
		return false
	var source_voxel_count: int = _source_neuron_local_coords.size()
	if not _source_batch_neurons_by_area.is_empty():
		source_voxel_count = 0
		for vox in _source_batch_neurons_by_area.values():
			source_voxel_count += (vox as Array).size()
	var destination_voxel_count: int = _destination_neuron_local_coords.size()
	if not _destination_batch_neurons_by_area.is_empty():
		destination_voxel_count = 0
		for vox in _destination_batch_neurons_by_area.values():
			destination_voxel_count += (vox as Array).size()
	match _mode:
		MODE.CORTICAL_AREA_TO_NEURONS:
			return destination_voxel_count != 0
		MODE.NEURONS_TO_CORTICAL_AREA:
			return source_voxel_count != 0
			
		MODE.NEURON_TO_NEURONS:
			return source_voxel_count == 1 and destination_voxel_count > 0
		_:
		# HOW
			return false


func _parse_clipboard_voxel_payload() -> Dictionary:
	return VoxelClipboardPayload.parse_from_clipboard_text(DisplayServer.clipboard_get())


func _find_cortical_area_by_id(area_id: StringName) -> AbstractCorticalArea:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.cortical_areas == null:
		return null
	var available_areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	if available_areas.has(area_id):
		return available_areas[area_id] as AbstractCorticalArea
	var area_id_string: String = String(area_id)
	for key in available_areas.keys():
		if String(key) == area_id_string:
			return available_areas[key] as AbstractCorticalArea
	return null


func _choose_clipboard_area_for_target(clipboard_payload: Dictionary, is_source: bool) -> StringName:
	var preferred_area: AbstractCorticalArea = _source if is_source else _destination
	if preferred_area != null and clipboard_payload.has(preferred_area.cortical_ID):
		return preferred_area.cortical_ID
	var other_side_area: AbstractCorticalArea = _destination if is_source else _source
	if other_side_area != null:
		for area_id in clipboard_payload.keys():
			if String(area_id) != String(other_side_area.cortical_ID):
				return area_id
	var ids: Array[StringName] = []
	ids.assign(clipboard_payload.keys())
	ids.sort()
	if ids.is_empty():
		return &""
	return ids[0]


func _resolve_clipboard_area_entries(clipboard_payload: Dictionary) -> Dictionary[StringName, Dictionary]:
	var resolved: Dictionary[StringName, Dictionary] = {}
	for area_id in clipboard_payload.keys():
		var area_name: StringName = StringName(String(area_id))
		var area: AbstractCorticalArea = _find_cortical_area_by_id(area_name)
		if area == null:
			continue
		resolved[area_name] = {"area": area, "voxels": VoxelClipboardPayload.fitting(clipboard_payload[area_id], area.dimensions_3D)}
	return resolved


## A side that has its area already takes the positions into that one, wherever they were copied.
static func into_chosen_area(payload: Dictionary, chosen: AbstractCorticalArea) -> Dictionary:
	if chosen == null or payload.is_empty() or payload.has(chosen.cortical_ID):
		return payload
	return {chosen.cortical_ID: VoxelClipboardPayload.union_all_voxels(payload)}


static func _voxel_total(payload: Dictionary) -> int:
	var total := 0
	for voxels: Array in payload.values():
		total += voxels.size()
	return total


func _first_area_id_from_entries(entries: Dictionary[StringName, Dictionary], preferred_id: StringName = &"") -> StringName:
	if preferred_id != &"" and entries.has(preferred_id):
		return preferred_id
	var keys: Array[StringName] = entries.keys()
	keys.sort()
	if keys.is_empty():
		return &""
	return keys[0]


func _build_batch_area_summary(batch_map: Dictionary[StringName, Array]) -> String:
	if batch_map.is_empty():
		return ""
	var area_ids: Array[StringName] = batch_map.keys()
	area_ids.sort()
	var lines: PackedStringArray = []
	for area_id in area_ids:
		var voxel_count: int = (batch_map[area_id] as Array).size()
		var area_obj: AbstractCorticalArea = _find_cortical_area_by_id(area_id)
		var area_name: String = String(area_id)
		if area_obj != null:
			area_name = String(area_obj.friendly_name)
		lines.append("- %s: %s" % [area_name, _amount(voxel_count, "neuron")])
	return "\n".join(lines)


func _apply_clipboard_voxel_selection(is_source: bool) -> void:
	var clipboard_payload: Dictionary = _parse_clipboard_voxel_payload()
	if clipboard_payload.is_empty():
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("There are no copied neurons to paste. Copy some with Ctrl+C first.")
		_refresh_clipboard_paste_buttons()
		return
	clipboard_payload = into_chosen_area(clipboard_payload, _source if is_source else _destination)
	var resolved_entries: Dictionary[StringName, Dictionary] = _resolve_clipboard_area_entries(clipboard_payload)
	if resolved_entries.is_empty():
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("The copied neurons are of areas that this brain does not have. Choose an area first, then paste into it.")
		_refresh_clipboard_paste_buttons()
		return
	var fitting := 0
	for entry: Dictionary in resolved_entries.values():
		fitting += entry["voxels"].size()
	if fitting == 0:
		BV.NOTIF.add_notification("None of the copied neurons fit into this area.")
		_refresh_clipboard_paste_buttons()
		return
	if fitting < _voxel_total(clipboard_payload):
		BV.NOTIF.add_notification("%d of %d copied neurons fit. The others are outside the area." % [fitting, _voxel_total(clipboard_payload)])
	var preferred_area_id: StringName = _choose_clipboard_area_for_target(clipboard_payload, is_source)
	var selected_area_id: StringName = _first_area_id_from_entries(resolved_entries, preferred_area_id)
	if selected_area_id == &"":
		_refresh_clipboard_paste_buttons()
		return
	var selected_entry: Dictionary = resolved_entries[selected_area_id]
	var selected_area: AbstractCorticalArea = selected_entry.get("area", null) as AbstractCorticalArea
	var selected_voxels: Array[Vector3i] = selected_entry.get("voxels", [])
	if is_source:
		_source = selected_area
		match _mode:
			MODE.CORTICAL_AREA_TO_NEURONS:
				_source_neuron_local_coords.clear()
				_source_batch_neurons_by_area.clear()
				_update_label_of_source_or_destination(true)
				_end_edit_source_config()
				_start_edit_destination_config()
			MODE.NEURONS_TO_CORTICAL_AREA:
				_source_batch_neurons_by_area.clear()
				for area_id in resolved_entries.keys():
					var entry: Dictionary = resolved_entries[area_id]
					var area_voxels: Array[Vector3i] = entry.get("voxels", [])
					if area_voxels.is_empty():
						continue
					_source_batch_neurons_by_area[area_id] = area_voxels.duplicate()
				if _source_batch_neurons_by_area.is_empty():
					if BV != null and BV.NOTIF != null:
						BV.NOTIF.add_notification("There are no copied neurons for the source.")
					_refresh_clipboard_paste_buttons()
					return
				var first_source_id: StringName = _first_area_id_from_entries(resolved_entries, selected_area_id)
				var first_source_entry: Dictionary = resolved_entries[first_source_id]
				_source = first_source_entry.get("area", _source) as AbstractCorticalArea
				_source_neuron_local_coords = (_source_batch_neurons_by_area[first_source_id] as Array).duplicate()
				_update_label_of_source_or_destination(true)
				_end_edit_source_config()
			MODE.NEURON_TO_NEURONS:
				_source_batch_neurons_by_area.clear()
				_source_neuron_local_coords = selected_voxels.duplicate()
				if _source_neuron_local_coords.size() > 1:
					_source_neuron_local_coords = [_source_neuron_local_coords[0]]
					if BV != null and BV.NOTIF != null:
						BV.NOTIF.add_notification("The source is a single neuron here, so only the first one was pasted.")
				if _source_neuron_local_coords.is_empty():
					if BV != null and BV.NOTIF != null:
						BV.NOTIF.add_notification("There are no copied neurons for the source.")
					_refresh_clipboard_paste_buttons()
					return
				_update_label_of_source_or_destination(true)
				_end_edit_source_config()
	else:
		_destination = selected_area
		match _mode:
			MODE.CORTICAL_AREA_TO_NEURONS:
				_destination_batch_neurons_by_area.clear()
				for area_id in resolved_entries.keys():
					var entry: Dictionary = resolved_entries[area_id]
					var area_voxels: Array[Vector3i] = entry.get("voxels", [])
					if area_voxels.is_empty():
						continue
					_destination_batch_neurons_by_area[area_id] = area_voxels.duplicate()
				if _destination_batch_neurons_by_area.is_empty():
					if BV != null and BV.NOTIF != null:
						BV.NOTIF.add_notification("There are no copied neurons for the destination.")
					_refresh_clipboard_paste_buttons()
					return
				var first_dest_id: StringName = _first_area_id_from_entries(resolved_entries, selected_area_id)
				var first_dest_entry: Dictionary = resolved_entries[first_dest_id]
				_destination = first_dest_entry.get("area", _destination) as AbstractCorticalArea
				_destination_neuron_local_coords = (_destination_batch_neurons_by_area[first_dest_id] as Array).duplicate()
				_update_label_of_source_or_destination(false)
				_end_edit_destination_config()
			MODE.NEURONS_TO_CORTICAL_AREA:
				_destination_batch_neurons_by_area.clear()
				_destination_neuron_local_coords.clear()
				_destination_areas.assign([_destination] if _destination != null else [])
				_update_label_of_source_or_destination(false)
				_end_edit_destination_config()
			MODE.NEURON_TO_NEURONS:
				_destination_batch_neurons_by_area.clear()
				for area_id in resolved_entries.keys():
					var entry: Dictionary = resolved_entries[area_id]
					var area_voxels: Array[Vector3i] = entry.get("voxels", [])
					if area_voxels.is_empty():
						continue
					_destination_batch_neurons_by_area[area_id] = area_voxels.duplicate()
				if _destination_batch_neurons_by_area.is_empty():
					if BV != null and BV.NOTIF != null:
						BV.NOTIF.add_notification("There are no copied neurons for the destination.")
					_refresh_clipboard_paste_buttons()
					return
				var first_dest_n2n_id: StringName = _first_area_id_from_entries(resolved_entries, selected_area_id)
				var first_dest_n2n_entry: Dictionary = resolved_entries[first_dest_n2n_id]
				_destination = first_dest_n2n_entry.get("area", _destination) as AbstractCorticalArea
				_destination_neuron_local_coords = (_destination_batch_neurons_by_area[first_dest_n2n_id] as Array).duplicate()
				_update_label_of_source_or_destination(false)
				_end_edit_destination_config()
	_offer_to_establish()
	if _mapping_edit_button.disabled:
		_mapping_label.text = "Mapping"
	else:
		_define_pattern_morphology_label()
		_establish_button.disabled = false
	if BV != null and BV.NOTIF != null:
		if is_source and not _source_batch_neurons_by_area.is_empty():
			BV.NOTIF.add_notification("Pasted %s of %s." % [_amount(_voxel_total(_source_batch_neurons_by_area), "neuron"), _amount(_source_batch_neurons_by_area.size(), "area")])
		elif (not is_source) and not _destination_batch_neurons_by_area.is_empty():
			BV.NOTIF.add_notification("Pasted %s of %s." % [_amount(_voxel_total(_destination_batch_neurons_by_area), "neuron"), _amount(_destination_batch_neurons_by_area.size(), "area")])
	_refresh_clipboard_paste_buttons()
	if is_source:
		_go_on_to_destination()


static func _amount(count: int, what: String) -> String:
	return "%d %s%s" % [count, what, "" if count == 1 else "s"]


func _refresh_clipboard_paste_buttons() -> void:
	var clipboard_payload: Dictionary = _parse_clipboard_voxel_payload()
	var has_clipboard_voxels: bool = not clipboard_payload.is_empty()
	if _source_paste_button != null:
		var source_waiting: bool = _source_panel != null and _source_panel.theme_type_variation == "PanelContainer_QC_waiting"
		_source_paste_button.disabled = not has_clipboard_voxels or not source_waiting
		_source_paste_button.tooltip_text = "Paste the copied neurons" if has_clipboard_voxels else "Copy neurons with Ctrl+C first"
	if _destination_paste_button != null:
		var destination_waiting: bool = _destination_panel != null and _destination_panel.theme_type_variation == "PanelContainer_QC_waiting"
		_destination_paste_button.disabled = not has_clipboard_voxels or not destination_waiting
		_destination_paste_button.tooltip_text = "Paste the copied neurons" if has_clipboard_voxels else "Copy neurons with Ctrl+C first"

func _define_pattern_morphology_label() -> void:
	var destination_summary: String = _destination.friendly_name
	if _destination_areas.size() > 1:
		destination_summary = "%d areas" % _destination_areas.size()
	var text: String = "Source: %s, Destination: %s\n" % [_source.friendly_name, destination_summary]
	if _source is MemoryCorticalArea:
		text += "Connectivity Rule Type: Projector\n"
		text += "Using Default Projector Settings"
	elif _destination is MemoryCorticalArea:
		text += "Connectivity Rule Type: Memory\n"
		text += "Using Default Memory Settings"
	else:
		text += "Connectivity Rule Type: Pattern\n"
		if not _source_batch_neurons_by_area.is_empty() or not _destination_batch_neurons_by_area.is_empty():
			var src_area_count: int = _source_batch_neurons_by_area.size() if not _source_batch_neurons_by_area.is_empty() else 1
			var dst_area_count: int = _destination_batch_neurons_by_area.size() if not _destination_batch_neurons_by_area.is_empty() else 1
			text += "%s to %s\n" % [_amount(src_area_count, "source area"), _amount(dst_area_count, "destination area")]
		match _mode:
			MODE.CORTICAL_AREA_TO_NEURONS:
				if not _destination_batch_neurons_by_area.is_empty():
					for area_id in _destination_batch_neurons_by_area.keys():
						var vox: Array = _destination_batch_neurons_by_area[area_id]
						text += "%s: %s\n" % [_find_cortical_area_by_id(area_id).friendly_name, _amount(vox.size(), "destination neuron")]
				else:
					for vec in _destination_neuron_local_coords:
						text += "[*, *, *] -> [%d, %d, %d]\n" % [vec.x, vec.y, vec.z]
			MODE.NEURONS_TO_CORTICAL_AREA:
				if not _source_batch_neurons_by_area.is_empty():
					for area_id in _source_batch_neurons_by_area.keys():
						var vox: Array = _source_batch_neurons_by_area[area_id]
						text += "%s: %s\n" % [_find_cortical_area_by_id(area_id).friendly_name, _amount(vox.size(), "source neuron")]
				else:
					for vec in _source_neuron_local_coords:
						text += "[%d, %d, %d] -> [*, *, *]\n" % [vec.x, vec.y, vec.z]
			MODE.NEURON_TO_NEURONS:
				if not _destination_batch_neurons_by_area.is_empty():
					for area_id in _destination_batch_neurons_by_area.keys():
						var vox: Array = _destination_batch_neurons_by_area[area_id]
						text += "%s: %s\n" % [_find_cortical_area_by_id(area_id).friendly_name, _amount(vox.size(), "destination neuron")]
				else:
					for vec in _destination_neuron_local_coords:
						text += "[%d, %d, %d] -> [%d, %d, %d]\n" % [_source_neuron_local_coords[0].x, _source_neuron_local_coords[0].y, _source_neuron_local_coords[0].z, vec.x, vec.y, vec.z]
			_:
			# HOW
				return
	_mapping_label.text = text


func _build_unique_morphology_name(base_name: StringName) -> StringName:
	var output_name: StringName = base_name
	var number := 2
	while output_name in FeagiCore.feagi_local_cache.morphologies.available_morphologies:
		output_name = "%s %d" % [base_name, number]
		number += 1
	return output_name


func _append_pattern_mapping_for_job(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea, source_voxels: Array[Vector3i], destination_voxels: Array[Vector3i]) -> FeagiRequestOutput:
	var morphology_name: StringName = _build_unique_morphology_name("%s to %s" % [source_area.friendly_name, destination_area.friendly_name])
	var pairs: Array[PatternVector3Pairs] = []
	match(_mode):
		MODE.CORTICAL_AREA_TO_NEURONS:
			for vec in destination_voxels:
				var incoming_any: PatternVector3 = PatternVector3.new(PatternVal.new("*"), PatternVal.new("*"), PatternVal.new("*"))
				var outgoing_any: PatternVector3 = PatternVector3.new(PatternVal.new(vec.x), PatternVal.new(vec.y), PatternVal.new(vec.z))
				pairs.append(PatternVector3Pairs.new(incoming_any, outgoing_any))
		MODE.NEURONS_TO_CORTICAL_AREA:
			for vec in source_voxels:
				var incoming_sel: PatternVector3 = PatternVector3.new(PatternVal.new(vec.x), PatternVal.new(vec.y), PatternVal.new(vec.z))
				var outgoing_all: PatternVector3 = PatternVector3.new(PatternVal.new("*"), PatternVal.new("*"), PatternVal.new("*"))
				pairs.append(PatternVector3Pairs.new(incoming_sel, outgoing_all))
		MODE.NEURON_TO_NEURONS:
			if source_voxels.is_empty():
				return FeagiRequestOutput.requirement_fail(&"INVALID_SOURCE_VOXELS")
			var src_vec: Vector3i = source_voxels[0]
			for vec in destination_voxels:
				var incoming_src: PatternVector3 = PatternVector3.new(PatternVal.new(src_vec.x), PatternVal.new(src_vec.y), PatternVal.new(src_vec.z))
				var outgoing_dst: PatternVector3 = PatternVector3.new(PatternVal.new(vec.x), PatternVal.new(vec.y), PatternVal.new(vec.z))
				pairs.append(PatternVector3Pairs.new(incoming_src, outgoing_dst))
		_:
			return FeagiRequestOutput.requirement_fail(&"UNKNOWN_MODE")
	if pairs.is_empty():
		return FeagiRequestOutput.requirement_fail(&"NO_PATTERN_PAIRS")
	FeagiCore.requests.changes.begin("connection from %s to %s" % [source_area.friendly_name, destination_area.friendly_name], self)
	var create_out: FeagiRequestOutput = await FeagiCore.requests.morphologies.add_pattern_morphology(morphology_name, pairs)
	if not create_out.success:
		FeagiCore.requests.changes.end(self)
		return create_out
	var new_morphology: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.available_morphologies[morphology_name]
	var mapped: FeagiRequestOutput = await FeagiCore.requests.mappings.append_default_mapping_between_corticals(
		source_area,
		destination_area,
		new_morphology,
	)
	if not mapped.success: # nothing uses the rule that was made for this connection
		await FeagiCore.requests.morphologies.delete_morphology(new_morphology)
	FeagiCore.requests.changes.end(self)
	return mapped


func _establish() -> void:
	if _establishing: # prevent multiple click spam
		return
	if !_has_enough_information_for_mapping():
		close_window()
		return
	_confirm_establish_mapping()

func _confirm_establish_mapping() -> void:
	var ends := maxi(_destination_areas.size(), _destination_batch_neurons_by_area.size())
	FeagiCore.requests.changes.begin("%d connections" % ends if ends > 1 else "", self) # one step of undo, however many requests it takes
	await _confirm_establish_mapping_in_one_step()
	FeagiCore.requests.changes.end(self)


func _confirm_establish_mapping_in_one_step() -> void:
	if _establishing:
		return
	_establishing = true
	if _source is MemoryCorticalArea:
		var associative_morphology: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.available_morphologies["associative_memory"]
		var out_mem: FeagiRequestOutput = await FeagiCore.requests.mappings.append_default_mapping_between_corticals(
			_source,
			_destination,
			associative_morphology,
		)
		_establishing = false
		if out_mem.failed_requirement and out_mem.failed_requirement_key in [
			&"USER_CANCELLED_ALL_TO_ALL",
		]:
			return
		if out_mem.success:
			close_window()
		return
	elif _destination is MemoryCorticalArea:
		var memory_morphology: BaseMorphology = FeagiCore.feagi_local_cache.morphologies.available_morphologies["episodic_memory"]
		var out_ep: FeagiRequestOutput = await FeagiCore.requests.mappings.append_default_mapping_between_corticals(
			_source,
			_destination,
			memory_morphology,
		)
		_establishing = false
		if out_ep.failed_requirement and out_ep.failed_requirement_key in [
			&"USER_CANCELLED_ALL_TO_ALL",
		]:
			return
		if out_ep.success:
			close_window()
		return
	else:
		var source_sets: Array[Dictionary] = []
		var destination_sets: Array[Dictionary] = []
		if _source_batch_neurons_by_area.is_empty():
			source_sets.append({"area": _source, "voxels": _source_neuron_local_coords.duplicate()})
		else:
			for area_id in _source_batch_neurons_by_area.keys():
				var area_obj: AbstractCorticalArea = _find_cortical_area_by_id(area_id)
				if area_obj == null:
					continue
				source_sets.append({"area": area_obj, "voxels": (_source_batch_neurons_by_area[area_id] as Array).duplicate()})
		if _destination_batch_neurons_by_area.is_empty():
			destination_sets.append({"area": _destination, "voxels": _destination_neuron_local_coords.duplicate()})
		else:
			for area_id in _destination_batch_neurons_by_area.keys():
				var area_obj: AbstractCorticalArea = _find_cortical_area_by_id(area_id)
				if area_obj == null:
					continue
				destination_sets.append({"area": area_obj, "voxels": (_destination_batch_neurons_by_area[area_id] as Array).duplicate()})
		var jobs: Array[Dictionary] = []
		match _mode:
			MODE.CORTICAL_AREA_TO_NEURONS:
				for dest_set in destination_sets:
					var dest_area: AbstractCorticalArea = dest_set.get("area", null) as AbstractCorticalArea
					var dest_voxels: Array[Vector3i] = dest_set.get("voxels", [])
					if dest_area == null or dest_voxels.is_empty():
						continue
					jobs.append({"source": _source, "destination": dest_area, "source_voxels": [], "destination_voxels": dest_voxels})
			MODE.NEURONS_TO_CORTICAL_AREA:
				var dest_areas: Array[AbstractCorticalArea] = []
				if not _destination_areas.is_empty():
					dest_areas = _destination_areas.duplicate()
				elif _destination != null:
					dest_areas = [_destination]
				for src_set in source_sets:
					var src_area: AbstractCorticalArea = src_set.get("area", null) as AbstractCorticalArea
					var src_voxels: Array[Vector3i] = src_set.get("voxels", [])
					if src_area == null or src_voxels.is_empty():
						continue
					for dest_area in dest_areas:
						if dest_area == null:
							continue
						jobs.append({"source": src_area, "destination": dest_area, "source_voxels": src_voxels, "destination_voxels": []})
			MODE.NEURON_TO_NEURONS:
				if _source_neuron_local_coords.is_empty():
					_establishing = false
					return
				var one_source_voxel: Array[Vector3i] = [_source_neuron_local_coords[0]]
				for dest_set in destination_sets:
					var dest_area: AbstractCorticalArea = dest_set.get("area", null) as AbstractCorticalArea
					var dest_voxels: Array[Vector3i] = dest_set.get("voxels", [])
					if dest_area == null or dest_voxels.is_empty():
						continue
					jobs.append({"source": _source, "destination": dest_area, "source_voxels": one_source_voxel, "destination_voxels": dest_voxels})
		if jobs.is_empty():
			_establishing = false
			return
		var success_count: int = 0
		for job in jobs:
			var source_area_job: AbstractCorticalArea = job.get("source", null) as AbstractCorticalArea
			var destination_area_job: AbstractCorticalArea = job.get("destination", null) as AbstractCorticalArea
			var source_voxels_job: Array[Vector3i] = []
			var destination_voxels_job: Array[Vector3i] = []
			var source_voxels_raw: Variant = job.get("source_voxels", [])
			if source_voxels_raw is Array:
				for voxel in source_voxels_raw:
					if voxel is Vector3i:
						source_voxels_job.append(voxel)
			var destination_voxels_raw: Variant = job.get("destination_voxels", [])
			if destination_voxels_raw is Array:
				for voxel in destination_voxels_raw:
					if voxel is Vector3i:
						destination_voxels_job.append(voxel)
			var out_pat: FeagiRequestOutput = await _append_pattern_mapping_for_job(
				source_area_job,
				destination_area_job,
				source_voxels_job,
				destination_voxels_job,
			)
			if out_pat.failed_requirement and out_pat.failed_requirement_key in [
				&"USER_CANCELLED_ALL_TO_ALL",
			]:
				_establishing = false
				return
			if out_pat.success:
				success_count += 1
		_establishing = false
		if success_count == jobs.size():
			close_window()
			return
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Created %d/%d quick-connect mappings." % [success_count, jobs.size()])

## True only while "area -> specific neuron block" is actively waiting for destination voxel picking.
func is_waiting_for_single_destination_voxel_selection() -> bool:
	if _mode != MODE.CORTICAL_AREA_TO_NEURONS:
		return false
	if _destination_panel == null:
		return false
	return _destination_panel.theme_type_variation == "PanelContainer_QC_waiting"

## Returns true when this window is waiting for any voxel selection step and main-click should pick voxels.
func expects_voxel_selection_on_primary_click() -> bool:
	if _source_panel == null or _destination_panel == null:
		return false

	var source_waiting: bool = _source_panel.theme_type_variation == "PanelContainer_QC_waiting"
	var destination_waiting: bool = _destination_panel.theme_type_variation == "PanelContainer_QC_waiting"
	match _mode:
		MODE.CORTICAL_AREA_TO_NEURONS:
			return destination_waiting
		MODE.NEURONS_TO_CORTICAL_AREA:
			return source_waiting
		MODE.NEURON_TO_NEURONS:
			return source_waiting or destination_waiting
		_:
			return false

## Returns true when the active step expects selecting only a cortical area (not specific voxels).
func expects_entire_area_selection_on_primary_click() -> bool:
	if _source_panel == null or _destination_panel == null:
		return false

	var source_waiting: bool = _source_panel.theme_type_variation == "PanelContainer_QC_waiting"
	var destination_waiting: bool = _destination_panel.theme_type_variation == "PanelContainer_QC_waiting"
	match _mode:
		MODE.CORTICAL_AREA_TO_NEURONS:
			return source_waiting
		MODE.NEURONS_TO_CORTICAL_AREA:
			return destination_waiting
		MODE.NEURON_TO_NEURONS:
			return false
		_:
			return false


func close_window():
	super()
	_clear_picks() # what was picked for the connection would fire with the next Space
	BV.UI.selection_system.remove_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON)
	# Backward-safe cleanup in case a stale QUICK_CONNECT override was previously added.
	BV.UI.selection_system.remove_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT)
	BV.UI.workspace.follow_selection() # the properties showed the areas of this window


func _footer() -> Control:
	return _establish_button
