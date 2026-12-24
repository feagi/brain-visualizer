extends BaseDraggableWindow
class_name WindowCloneCorticalArea

const WINDOW_NAME: StringName = "clone_cortical"

signal null_dimensions_signal(vector: Vector3i) #not utilized but required as an empty input for a func

const NAME_APPEND: StringName = &"_copy"
const NAME_MAX_LENGTH: int = 32 # TODO this should go to a better spot
const OFFSET_3D: Vector3i = Vector3i(10,0,0)
const OFFSET_2D: Vector2i = Vector2i(10,10)

var _field_cortical_name: TextInput
var _field_3d_location: Vector3iSpinboxField
var _field_2d_location: Vector2iSpinboxField
var _field_wiring_toggle: ToggleButton
var _cloning_cortical_area: AbstractCorticalArea
var _preview: UI_BrainMonitor_InteractivePreview
var _active_brain_monitor: UI_BrainMonitor_3DScene = null

func _ready() -> void:
	super()
	_field_cortical_name = _window_internals.get_node('HBoxContainer/Cortical_Name')
	_field_3d_location = _window_internals.get_node('HBoxContainer2/Coordinates_3D')
	_field_2d_location = _window_internals.get_node('HBoxContainer3/Coordinates_2D')
	_field_wiring_toggle = _window_internals.get_node('HBoxContainer4/AutoWiring')
	# Enter in the name field is consumed by LineEdit; route it to the same action as Clone Cortical Area.
	_field_cortical_name.text_submitted.connect(func(_new_text: String) -> void: _clone_pressed())
	# Connect to window close signal to ensure preview cleanup
	close_window_requested.connect(_cleanup_preview_on_close)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			accept_event()
			_clone_pressed()
			return
	super._unhandled_key_input(event)

func setup(cloning_cortical_area: AbstractCorticalArea) -> void:
	_setup_base_window(WINDOW_NAME)
	get_viewport().gui_release_focus() # Enter is for this window, not for the explorer
	_cloning_cortical_area = cloning_cortical_area
	var new_name: StringName = cloning_cortical_area.friendly_name + NAME_APPEND
	if new_name.length() > NAME_MAX_LENGTH:
		new_name = cloning_cortical_area.friendly_name.left(NAME_MAX_LENGTH - NAME_APPEND.length()) + NAME_APPEND
	_field_cortical_name.text = new_name
	
	_field_3d_location.current_vector = cloning_cortical_area.coordinates_3D + OFFSET_3D
	_field_2d_location.current_vector = cloning_cortical_area.coordinates_2D + OFFSET_2D
	
	var closing_signals: Array[Signal] = []  # No close signals needed - we handle cleanup explicitly
	var move_signals: Array[Signal] = [_field_3d_location.user_updated_vector]
	var resize_signals: Array[Signal] = [null_dimensions_signal]
	# Use the brain monitor that is currently visualizing the cortical area being cloned (important for tabs!)
	var active_bm = BV.UI.get_brain_monitor_for_cortical_area(_cloning_cortical_area)
	if active_bm == null:
		push_error("WindowCloneCorticalArea: No brain monitor available for preview creation!")
		return
	_active_brain_monitor = active_bm
	# Do NOT auto-frame the camera during clone: creating/moving the clone preview should not reset user view.
	_preview = _active_brain_monitor.create_preview(
		_field_3d_location.current_vector,
		_cloning_cortical_area.dimensions_3D,
		false,
		_cloning_cortical_area.cortical_type,
		_cloning_cortical_area,
		false, # auto_frame_on_create
		false  # no full reframe on drag; gizmo path uses frustum-nudge instead
	)
	_preview.connect_UI_signals(move_signals, resize_signals, closing_signals)
	if _active_brain_monitor.transforms.has_method("start_cortical_preview_relocation"):
		_active_brain_monitor.transforms.start_cortical_preview_relocation(
			_preview,
			_field_3d_location.current_vector,
			Callable(self, "_on_preview_moved_via_gizmo"),
			_clone_pressed,
			close_window
		)


var _cloning: bool = false

func _clone_pressed():
	if _cloning: # a double click is one wish
		return
	#TODO check for conflicting name and alert user
	var target_parent_region: BrainRegion = _cloning_cortical_area.current_parent_region
	if target_parent_region == null:
		push_error("WindowCloneCorticalArea: Cannot clone '%s' because its parent region is null" % _cloning_cortical_area.cortical_ID)
		return
	_cloning = true
	var result: FeagiRequestOutput = await FeagiCore.requests.clone_cortical_area(
		_cloning_cortical_area,
		_field_cortical_name.text,
		_field_2d_location.current_vector,
		_field_3d_location.current_vector,
		target_parent_region,
		_field_wiring_toggle.button_pressed
	)
	_cloning = false
	if result == null or not result.success: # keep what was filled in, for another try
		BV.NOTIF.add_notification("FEAGI could not clone %s." % _cloning_cortical_area.friendly_name, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	# Explicitly clean up preview before closing window
	_cleanup_preview()
	close_window()

func _on_preview_moved_via_gizmo(new_coords: Vector3i) -> void:
	_field_3d_location.current_vector = new_coords


func _cleanup_preview() -> void:
	if _preview and is_instance_valid(_preview):
		if _active_brain_monitor != null and _active_brain_monitor.transforms.has_method("stop_cortical_preview_relocation"):
			_active_brain_monitor.transforms.stop_cortical_preview_relocation(_preview)
		_preview.queue_free()
		_preview = null

func _cleanup_preview_on_close(_window_name: StringName) -> void:
	_cleanup_preview()
