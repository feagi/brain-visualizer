extends BaseDraggableWindow
class_name WindowAmalgamationRequest

const WINDOW_NAME: StringName = "import_amalgamation"

signal null_dimchange_signal(val: Vector3i) # Not technically utilized, but needed as a placeholder as a required arg

var _field_title: TextInput
var _field_3d_location: Vector3iSpinboxField
var _region_button: GenomeObjectSelectorButton
var _wiring_selector: OptionButton
var _import_button: Button
var _cancel_button: Button

var _amalgamation_ID: StringName
var _circuit_size: Vector3i
var _is_pre_submit_clone: bool = false
var _source_region_for_clone: BrainRegion = null
var _region_preview: UI_BrainMonitor_BrainRegionPreview = null
var _preview_host_bm: UI_BrainMonitor_3DScene = null
var _interactive_preview: UI_BrainMonitor_InteractivePreview = null
var _preview_refresh_generation: int = 0

# Flashing progress indicator
var _flashing_preview: UI_BrainMonitor_BrainRegionPreview = null
var _flash_timer: Timer = null
var _is_flashing: bool = false
var _import_in_progress: bool = false


func _ready() -> void:
	super()
	_field_title = _window_internals.get_node('HBoxContainer/AmalgamationTitle')
	_field_3d_location = _window_internals.get_node('HBoxContainer2/Coordinates_3D')
	_region_button = _window_internals.get_node('HBoxContainer4/GenomeObjectSelectorButton')
	_wiring_selector = _window_internals.get_node('HBoxContainer5/OptionButton')
	_import_button = _window_internals.get_node('HBoxContainer3/import')
	_cancel_button = _window_internals.get_node('HBoxContainer3/cancel')


func setup(amalgamation_ID: StringName, genome_title: StringName, circuit_size: Vector3i, parent_region: BrainRegion = null) -> void:
	_setup_base_window(WINDOW_NAME)
	_amalgamation_ID = amalgamation_ID
	_circuit_size = circuit_size
	_field_title.text = genome_title
	# Packaged circuits opened from a brain-circuit tab place into that circuit.
	# The top bar leaves parent_region empty, which stays on the root scene.
	var placement_region: BrainRegion = parent_region
	if placement_region == null:
		var regions = FeagiCore.feagi_local_cache.brain_regions if FeagiCore != null and FeagiCore.feagi_local_cache != null else null
		if regions == null or not regions.is_root_available():
			return
		placement_region = regions.get_root_region()
	if placement_region == null:
		return
	_region_button.setup(placement_region, GenomeObject.SINGLE_MAKEUP.SINGLE_BRAIN_REGION, placement_region)
	_connect_parent_circuit_selection()
	await _attach_placement_preview()


func setup_for_clone(source_region: BrainRegion, suggested_title: StringName, default_position: Vector3i = Vector3i(0, 0, 0)) -> void:
	_setup_base_window(WINDOW_NAME)
	_is_pre_submit_clone = true
	_titlebar.title = "Duplicate Circuit"
	_import_button.text = "Duplicate"
	_source_region_for_clone = source_region
	_amalgamation_ID = &"" # No pending yet
	_circuit_size = Vector3i(1,1,1) # Unknown until server computes; preview minimal
	_field_title.text = suggested_title
	_field_3d_location.current_vector = default_position
	var beside_it: BrainRegion = source_region.current_parent_region
	if beside_it == null:
		beside_it = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	_region_button.setup(beside_it, GenomeObject.SINGLE_MAKEUP.SINGLE_BRAIN_REGION)
	_connect_parent_circuit_selection()
	_field_3d_location.user_updated_vector.connect(func(new_vec: Vector3i):
		if _region_preview != null:
			_region_preview.update_position_with_new_FEAGI_coordinate(new_vec)
	)
	FeagiCore.about_to_reload_genome.connect(func():
		_cleanup_placement_previews()
	)
	if not beside_it.is_root_region() and BV.UI.get_brain_monitor_for_region(beside_it) == null:
		await _ensure_brain_monitor_for_parent_circuit(beside_it)
		var better: Vector3i = default_position
		for frame in 40: # until the circuit is drawn there
			await get_tree().process_frame
			better = BV.WM.place_beside(source_region)
			if better != default_position:
				break
		if _field_3d_location.current_vector == default_position:
			_field_3d_location.current_vector = better
	await _attach_placement_preview()


## Resolves the selected parent circuit (brain region) from the selector, falling back to root.
func _get_parent_circuit_region() -> BrainRegion:
	var sel: GenomeObject = _region_button.current_selected
	if sel is BrainRegion:
		return sel as BrainRegion
	return FeagiCore.feagi_local_cache.brain_regions.get_root_region()


## Ensures split view is open and a Brain Monitor tab exists for [param parent_region], then returns that monitor.
## Root circuit uses the main floating brain monitor ([member UIManager.temp_root_bm]) when present.
func _ensure_brain_monitor_for_parent_circuit(parent_region: BrainRegion) -> UI_BrainMonitor_3DScene:
	if parent_region == null:
		return null
	if parent_region.is_root_region():
		var root_bm: UI_BrainMonitor_3DScene = BV.UI.get_brain_monitor_for_region(parent_region)
		if root_bm != null:
			return root_bm
		return BV.UI.temp_root_bm
	BV.UI.open_circuit_in_3d(parent_region)
	await get_tree().process_frame
	await get_tree().process_frame
	return BV.UI.get_brain_monitor_for_region(parent_region)


func _connect_parent_circuit_selection() -> void:
	if not _region_button.object_selected.is_connected(_on_parent_circuit_changed):
		_region_button.object_selected.connect(_on_parent_circuit_changed)


func _on_parent_circuit_changed(_object: GenomeObject) -> void:
	if not is_inside_tree():
		return
	await _attach_placement_preview()


## Rebuilds placement preview on the brain monitor that matches the current parent circuit selection.
func _attach_placement_preview() -> void:
	_preview_refresh_generation += 1
	var gen: int = _preview_refresh_generation
	_cleanup_placement_previews()
	var parent_region: BrainRegion = _get_parent_circuit_region()
	var bm: UI_BrainMonitor_3DScene = await _ensure_brain_monitor_for_parent_circuit(parent_region)
	if gen != _preview_refresh_generation:
		return
	if bm == null:
		push_error("WindowAmalgamationRequest: No brain monitor available for preview for parent circuit")
		return
	# Window close cleans previews in close_window(); only genome reload needs a signal here.
	var closed_signals: Array[Signal] = [FeagiCore.about_to_reload_genome]
	var move_signals: Array[Signal] = [_field_3d_location.user_updated_vector]
	var resize_signals: Array[Signal] = [null_dimchange_signal]
	if _is_pre_submit_clone:
		_preview_host_bm = bm
		# Do not auto-frame: reframing zooms the camera and hides the relocate gizmo.
		_region_preview = bm.create_brain_region_preview(
			_source_region_for_clone,
			_field_3d_location.current_vector,
			false,
			false
		)
		if bm.transforms.has_method("start_brain_region_preview_relocation"):
			bm.transforms.start_brain_region_preview_relocation(
				_region_preview,
				_field_3d_location.current_vector,
				Callable(self, "_on_preview_moved_via_gizmo"),
				_import_pressed,
				close_window
			)
	else:
		_preview_host_bm = bm
		var placement: Vector3i = _field_3d_location.current_vector if _field_3d_location != null else Vector3i.ZERO
		# Do not auto-frame: reframing zooms the camera and hides the relocate gizmo.
		_interactive_preview = bm.create_preview(
			placement,
			_circuit_size,
			false,
			AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN,
			null,
			false,
			false
		)
		_interactive_preview.connect_UI_signals(move_signals, resize_signals, closed_signals)
		if bm.transforms.has_method("start_cortical_preview_relocation"):
			bm.transforms.start_cortical_preview_relocation(
				_interactive_preview,
				placement,
				Callable(self, "_on_preview_moved_via_gizmo"),
				_import_pressed,
				close_window
			)


## Keeps the import window coordinates matched to a gizmo drag.
func _on_preview_moved_via_gizmo(new_coords: Vector3i) -> void:
	if _field_3d_location == null:
		return
	_field_3d_location.current_vector = new_coords


func _cleanup_placement_previews() -> void:
	if _region_preview != null and is_instance_valid(_region_preview):
		if _preview_host_bm != null and is_instance_valid(_preview_host_bm) and _preview_host_bm.transforms.has_method("stop_brain_region_preview_relocation"):
			_preview_host_bm.transforms.stop_brain_region_preview_relocation(_region_preview)
		_region_preview.cleanup()
	_region_preview = null
	if _interactive_preview != null and is_instance_valid(_interactive_preview):
		if _preview_host_bm != null and is_instance_valid(_preview_host_bm) and _preview_host_bm.transforms.has_method("stop_cortical_preview_relocation"):
			_preview_host_bm.transforms.stop_cortical_preview_relocation(_interactive_preview)
		_interactive_preview.queue_free()
		_interactive_preview = null
	_preview_host_bm = null


func _import_pressed():
	if _import_in_progress:
		return
	_import_in_progress = true
	if _import_button != null:
		_import_button.disabled = true
	if _cancel_button != null:
		_cancel_button.disabled = true
	print("🔧 DEBUG: _import_pressed() called for amalgamation import")
	print("🔧 DEBUG: Region button state: %s" % _region_button)
	print("🔧 DEBUG: Region button current_selected: %s" % _region_button.current_selected)
	
	var wiring_mode: String = "none" #TODO move to an enum!
	match(_wiring_selector.selected):
		0:
			wiring_mode = "all"
		1:
			wiring_mode = "system"
		2:
			wiring_mode = "none"
	
	var selected_region: BrainRegion = _get_parent_circuit_region()
	if selected_region == null:
		push_error("WindowAmalgamationRequest: No region available for amalgamation import!")
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("No parent circuit available for import.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		_import_in_progress = false
		if _import_button != null:
			_import_button.disabled = false
		if _cancel_button != null:
			_cancel_button.disabled = false
		return
	
	var classifier := GenomeClassifier.of_circuit(_source_region_for_clone) as GenomeClassifier if _is_pre_submit_clone else null
	if classifier != null:
		var new_name := _field_title.text
		var place := _field_3d_location.current_vector
		close_window(false)
		await BV.UI.hold_undo_for(FeagiCore.requests.duplicate_classifier.bind(classifier, new_name, place, selected_region, wiring_mode))
		return

	print("🔧 DEBUG: Selected region: %s" % selected_region.friendly_name)
	print("🔧 DEBUG: Selected region genome ID: %s" % selected_region.genome_ID)
	
	print("🔧 DEBUG: Starting flashing preview for cloning progress...")
	print("🔧 DEBUG: _source_region_for_clone: %s" % (_source_region_for_clone.friendly_name if _source_region_for_clone else "null"))
	print("🔧 DEBUG: _is_pre_submit_clone: %s" % _is_pre_submit_clone)
	await _start_flashing_preview()
	print("🔧 DEBUG: _start_flashing_preview() completed")
	print("🔧 DEBUG: _is_flashing after start: %s" % _is_flashing)
	print("🔧 DEBUG: _flashing_preview after start: %s" % (_flashing_preview.name if _flashing_preview else "null"))
	
	if _is_pre_submit_clone:
		if _source_region_for_clone == null:
			push_error("WindowAmalgamationRequest: Clone requested without source region.")
			if BV != null and BV.NOTIF != null:
				BV.NOTIF.add_notification("Clone failed: source circuit is missing.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
			_stop_flashing_preview()
			_import_in_progress = false
			if _import_button != null:
				_import_button.disabled = false
			if _cancel_button != null:
				_cancel_button.disabled = false
			return
		var pending_out: FeagiRequestOutput = await BV.UI.hold_undo_for(FeagiCore.requests.clone_brain_region_pending.bind(_source_region_for_clone, _field_title.text, _field_3d_location.current_vector, Vector2i(0,0)))
		if FeagiCore.requests._return_if_HTTP_failed_and_automatically_handle(pending_out):
			push_error("WindowAmalgamationRequest: Failed to initiate region clone pending")
			if BV != null and BV.NOTIF != null:
				BV.NOTIF.add_notification("Clone initiation failed. Check FEAGI connectivity and logs.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
			_stop_flashing_preview()
			_import_in_progress = false
			if _import_button != null:
				_import_button.disabled = false
			if _cancel_button != null:
				_cancel_button.disabled = false
			return
		var pending_dict: Dictionary = pending_out.decode_response_as_dict()
		_amalgamation_ID = pending_dict.get("amalgamation_id", &"")
		if _amalgamation_ID == &"":
			push_error("WindowAmalgamationRequest: Pending clone response missing amalgamation_id.")
			if BV != null and BV.NOTIF != null:
				BV.NOTIF.add_notification("Clone initiation failed: no amalgamation id returned.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
			_stop_flashing_preview()
			_import_in_progress = false
			if _import_button != null:
				_import_button.disabled = false
			if _cancel_button != null:
				_cancel_button.disabled = false
			return
	
	print("🔧 DEBUG: About to call request_import_amalgamation...")
	print("🚨 WINDOW DEBUG: Parameters - position: %s, amalgamation_ID: %s, parent_region_ID: %s, wiring_mode: %s" % [_field_3d_location.current_vector, _amalgamation_ID, selected_region.genome_ID, wiring_mode])
	print("🚨 WINDOW DEBUG: FeagiCore.requests exists: %s" % (FeagiCore.requests != null))
	
	var result = await BV.UI.hold_undo_for(FeagiCore.requests.request_import_amalgamation.bind(_field_3d_location.current_vector, _amalgamation_ID, selected_region.genome_ID, wiring_mode, _source_region_for_clone if _is_pre_submit_clone else null))
	print("🚨 WINDOW DEBUG: request_import_amalgamation call completed: %s" % (result != null))
	if result == null or not result.success:
		if BV != null and BV.NOTIF != null:
			BV.NOTIF.add_notification("Import request failed before completion.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		_stop_flashing_preview()
		_import_in_progress = false
		if _import_button != null:
			_import_button.disabled = false
		if _cancel_button != null:
			_cancel_button.disabled = false
		return
	print("🔧 DEBUG: request_import_amalgamation initiated - closing window immediately for user feedback")
	
	_import_in_progress = false
	close_window(false)

#OVERRIDE
func close_window(request_cancel: bool = true) -> void:
	if not _is_pre_submit_clone and BV != null and BV.WM != null and BV.WM.has_method("forget_deferred_amalgamation_window"):
		BV.WM.forget_deferred_amalgamation_window()
	if request_cancel and _amalgamation_ID != &"":
		FeagiCore.requests.cancel_pending_amalgamation(_amalgamation_ID)
	_cleanup_placement_previews()
	
	if request_cancel:
		print("🔄 FLASH: Window closing due to cancel - stopping flashing preview")
		_stop_flashing_preview()
	else:
		print("🔄 FLASH: Window closing normally - keeping flashing preview alive for background processing")
		if _flash_timer != null:
			_flash_timer.get_parent().remove_child(_flash_timer)
			var scene_tree = Engine.get_main_loop() as SceneTree
			if scene_tree and scene_tree.root:
				scene_tree.root.add_child(_flash_timer)
				print("🔄 FLASH: Timer detached and moved to scene root")
	
	super()


## Start flashing preview to indicate cloning progress (only used when cloning a region).
func _start_flashing_preview() -> void:
	if _is_flashing:
		print("🔄 FLASH: Already flashing, skipping")
		return
	if _source_region_for_clone == null:
		return
	_is_flashing = true
	var target_position: Vector3i = _field_3d_location.current_vector
	var parent_region: BrainRegion = _get_parent_circuit_region()
	var main_bm: UI_BrainMonitor_3DScene = await _ensure_brain_monitor_for_parent_circuit(parent_region)
	if main_bm == null:
		print("❌ FLASH: No brain monitor for parent circuit")
		_is_flashing = false
		return
	_flashing_preview = main_bm.create_brain_region_preview(_source_region_for_clone, target_position, false, false)
	if _flashing_preview == null:
		_is_flashing = false
		return
	_flash_timer = Timer.new()
	_flash_timer.wait_time = 0.75
	_flash_timer.timeout.connect(_on_flash_timer_timeout)
	add_child(_flash_timer)
	_flash_timer.start()


## Stop flashing preview and clean up
func _stop_flashing_preview() -> void:
	if not _is_flashing:
		return
	print("🔄 FLASH: Stopping flashing preview")
	_is_flashing = false
	if _flash_timer != null:
		_flash_timer.stop()
		_flash_timer.queue_free()
		_flash_timer = null
	if _flashing_preview != null:
		_flashing_preview.queue_free()
		_flashing_preview = null
		print("🔄 FLASH: Flashing preview cleaned up")


func _on_flash_timer_timeout() -> void:
	if _flashing_preview != null:
		_flashing_preview.visible = not _flashing_preview.visible
