extends Node
class_name UI_BrainMonitor_RepeatedFiring
## Fires the selected neurons once with Space, or again and again with Shift+Space.

const ContinuousSelectedNeuronFiringLib = preload("res://addons/UI_BrainMonitor/ContinuousSelectedNeuronFiring.gd")

signal requesting_to_fire_selected_neurons(area_IDs_and_neuron_coordinates: Dictionary[StringName, Array]) # NOTE: Array is of type Array[Vector3i]
## Shift+Space toggles repeating stimulation of currently selected voxels until Space is pressed again.
var _continuous_selected_neuron_firing_active: bool = false
var _continuous_selected_neuron_firing_timer: Timer = null
var _held: Dictionary[StringName, Array] = {} ## What was selected at Shift+Space. Looking at other neurons meanwhile changes nothing.

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "RepeatedFiring"
	_scene = scene


func stop_continuous_selected_neuron_firing() -> void:
	_stop_continuous_selected_neuron_firing(false)


## Handles Space (one-shot) and Shift+Space (continuous until Space).
func _handle_fire_selected_neurons_key(shift_held: bool) -> void:
	var action: ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION = ContinuousSelectedNeuronFiringLib.resolve_space_press(shift_held, _continuous_selected_neuron_firing_active)
	match action:
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.STOP_CONTINUOUS:
			_stop_continuous_selected_neuron_firing(true)
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.START_CONTINUOUS:
			_start_continuous_selected_neuron_firing()
		ContinuousSelectedNeuronFiringLib.SPACE_PRESS_ACTION.ONE_SHOT:
			_emit_selected_neuron_firing()


## Collects currently selected voxels across cortical visualizations in this Brain Monitor.
func _collect_selected_neuron_coordinates_by_area() -> Dictionary[StringName, Array]:
	var dict: Dictionary[StringName, Array] = {}
	for BM_cortical_area in _scene._all_cortical_visualizations():
		if not is_instance_valid(BM_cortical_area) or not BM_cortical_area.cortical_area:
			continue
		var selected_neurons: Array[Vector3i] = BM_cortical_area.get_neuron_selection_states()
		if selected_neurons.is_empty():
			continue
		var area_key: StringName = BM_cortical_area.cortical_area.cortical_ID
		if not dict.has(area_key):
			dict[area_key] = selected_neurons
			continue
		# Both copies of a both-way area may hold voxels. Count each voxel once.
		var merged: Array[Vector3i] = []
		merged.append_array(dict[area_key])
		for coordinate in selected_neurons:
			if coordinate not in merged:
				merged.append(coordinate)
		dict[area_key] = merged
	return dict


## Emits one manual-stimulation request for the current voxel selection.
## Returns false when nothing is selected.
func _emit_selected_neuron_firing() -> bool:
	var dict: Dictionary[StringName, Array] = _collect_selected_neuron_coordinates_by_area()
	if dict.is_empty():
		return false
	requesting_to_fire_selected_neurons.emit(dict)
	return true


## Reads FEAGI burst interval from cache. Returns 0.0 when cache is unavailable.
func _continuous_fire_interval_seconds() -> float:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return 0.0
	return FeagiCore.feagi_local_cache.simulation_timestep


func _ensure_continuous_fire_timer() -> void:
	if _continuous_selected_neuron_firing_timer != null:
		return
	_continuous_selected_neuron_firing_timer = Timer.new()
	_continuous_selected_neuron_firing_timer.name = "ContinuousSelectedNeuronFiringTimer"
	_continuous_selected_neuron_firing_timer.one_shot = false
	_continuous_selected_neuron_firing_timer.timeout.connect(_on_continuous_selected_neuron_firing_tick)
	add_child(_continuous_selected_neuron_firing_timer)
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		if not FeagiCore.feagi_local_cache.simulation_timestep_changed.is_connected(_on_continuous_fire_timestep_changed):
			FeagiCore.feagi_local_cache.simulation_timestep_changed.connect(_on_continuous_fire_timestep_changed)


func _start_continuous_selected_neuron_firing() -> void:
	var timestep: float = _continuous_fire_interval_seconds()
	if not ContinuousSelectedNeuronFiringLib.is_valid_interval_seconds(timestep):
		push_error("Continuous voxel activation: simulation_timestep is not a positive interval")
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Cannot start continuous voxel activation: invalid burst interval.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	_held = _collect_selected_neuron_coordinates_by_area().duplicate(true)
	if _held.is_empty():
		return
	requesting_to_fire_selected_neurons.emit(_held.duplicate(true))
	_ensure_continuous_fire_timer()
	_continuous_selected_neuron_firing_timer.wait_time = timestep
	_continuous_selected_neuron_firing_timer.start()
	_continuous_selected_neuron_firing_active = true
	if BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification("Continuous voxel activation started. Press Space to stop.")


func _stop_continuous_selected_neuron_firing(notify_user: bool) -> void:
	var was_active: bool = _continuous_selected_neuron_firing_active
	_continuous_selected_neuron_firing_active = false
	if _continuous_selected_neuron_firing_timer != null:
		_continuous_selected_neuron_firing_timer.stop()
	if notify_user and was_active and BV != null and BV.NOTIF != null:
		BV.NOTIF.add_notification("Continuous voxel activation stopped.")


func _on_continuous_selected_neuron_firing_tick() -> void:
	if not _continuous_selected_neuron_firing_active:
		return
	for area_ID: StringName in _held.keys():
		if not area_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
			_held.erase(area_ID) # deleted meanwhile
	if _held.is_empty():
		_stop_continuous_selected_neuron_firing(true)
		return
	requesting_to_fire_selected_neurons.emit(_held.duplicate(true))


func _on_continuous_fire_timestep_changed(new_timestep: float) -> void:
	if not _continuous_selected_neuron_firing_active:
		return
	if not ContinuousSelectedNeuronFiringLib.is_valid_interval_seconds(new_timestep):
		push_error("Continuous voxel activation: simulation_timestep became invalid; stopping")
		_stop_continuous_selected_neuron_firing(true)
		return
	if _continuous_selected_neuron_firing_timer != null:
		_continuous_selected_neuron_firing_timer.wait_time = new_timestep


func _disconnect_continuous_fire_timestep_signal() -> void:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return
	if FeagiCore.feagi_local_cache.simulation_timestep_changed.is_connected(_on_continuous_fire_timestep_changed):
		FeagiCore.feagi_local_cache.simulation_timestep_changed.disconnect(_on_continuous_fire_timestep_changed)
