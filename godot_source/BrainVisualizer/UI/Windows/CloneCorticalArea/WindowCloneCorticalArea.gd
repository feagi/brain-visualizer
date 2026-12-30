extends BaseDraggableWindow
class_name WindowCloneCorticalArea

const WINDOW_NAME: StringName = "clone_cortical"

signal null_dimensions_signal(vector: Vector3i) #not utilized but required as an empty input for a func

const GAP: int = 10
const NAME_MAX_LENGTH: int = 32 # TODO this should go to a better spot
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
	var areas: Array = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	_field_cortical_name.text = free_name(cloning_cortical_area.friendly_name, areas.map(func(area: AbstractCorticalArea) -> String: return area.friendly_name), NAME_MAX_LENGTH)
	_field_cortical_name.grab_focus()
	_field_cortical_name.select_all()
	
	_field_3d_location.current_vector = free_place(cloning_cortical_area, cloning_cortical_area.current_parent_region)
	_field_2d_location.current_vector = cloning_cortical_area.coordinates_2D + OFFSET_2D
	
	var closing_signals: Array[Signal] = []  # No close signals needed - we handle cleanup explicitly
	var move_signals: Array[Signal] = [_field_3d_location.user_updated_vector]
	var resize_signals: Array[Signal] = [null_dimensions_signal]
	# Use the brain monitor that is currently visualizing the cortical area being cloned (important for tabs!)
	var active_bm = BV.UI.views.get_brain_monitor_for_cortical_area(_cloning_cortical_area)
	if active_bm == null:
		push_error("WindowCloneCorticalArea: No brain monitor available for preview creation!")
		return
	_active_brain_monitor = active_bm
	# Do NOT auto-frame the camera during clone: creating/moving the clone preview should not reset user view.
	_preview = _active_brain_monitor.preview_placement.create_preview(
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


## "Side_copy", or "Side_copy2" and so on when that is taken.
static func free_name(original: String, taken: Array, longest: int = 1000) -> String:
	var number := 1
	while true:
		var ending: String = "_copy" if number == 1 else "_copy%d" % number
		var wanted: String = original.left(longest - ending.length()) + ending
		if wanted not in taken:
			return wanted
		number += 1
	return ""


## The first place to the right of [param area] where a copy covers no other area of [param circuit].
static func free_place(area: AbstractCorticalArea, circuit: BrainRegion) -> Vector3i:
	return free_from(AABB(Vector3(area.coordinates_3D) + Vector3(area.dimensions_3D.x + GAP, 0, 0), Vector3(area.dimensions_3D)), circuit)


## Where something new of [param size] goes: to the right of the area made last, or of the one furthest right.
static func place_for_new(size: Vector3i, circuit: BrainRegion, made_last: Vector3i) -> Vector3i:
	var beside: AbstractCorticalArea = null
	for area: AbstractCorticalArea in (circuit.contained_cortical_areas if circuit != null else []):
		if area.coordinates_3D == made_last:
			beside = area
			break
		if beside == null or area.coordinates_3D.x + area.dimensions_3D.x > beside.coordinates_3D.x + beside.dimensions_3D.x:
			beside = area
	if beside == null:
		return free_from(AABB(Vector3.ZERO, Vector3(size)), circuit)
	return free_from(AABB(Vector3(beside.coordinates_3D) + Vector3(beside.dimensions_3D.x + GAP, 0, 0), Vector3(size)), circuit)


## [param place], moved to the right until it covers nothing in [param circuit].
static func free_from(place: AABB, circuit: BrainRegion) -> Vector3i:
	var others: Array = (circuit.contained_cortical_areas if circuit != null else []).map(func(other: AbstractCorticalArea) -> AABB: return AABB(Vector3(other.coordinates_3D), Vector3(other.dimensions_3D)))
	others.append_array(_circuits_in(circuit))
	var moved := true
	while moved:
		moved = false
		for other: AABB in others:
			if place.intersects(other):
				place.position.x = ceilf(other.end.x) + GAP
				moved = true
	return Vector3i(place.position)


## The boxes the smaller circuits in [param circuit] are drawn as, in FEAGI's coordinates. Empty when no view shows them.
const ROOM_ON_PLATES: float = 10.0

static func _circuits_in(circuit: BrainRegion) -> Array[AABB]:
	var out: Array[AABB] = []
	if circuit == null or BV == null or BV.UI == null:
		return out
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		if view._representing_region != circuit:
			continue
		for drawn: UI_BrainMonitor_BrainRegion3D in view._brain_region_visualizations_by_ID.values():
			if is_instance_valid(drawn) and drawn.representing_region.current_parent_region == circuit:
				var box: AABB = drawn.circuit_box() # measured from the circuit itself
				box.position += drawn.global_position
				box.size.y += ROOM_ON_PLATES # with its contents hidden it is only the plates
				var shift := Vector3(drawn.display_offset())
				out.append(AABB(Vector3(box.position.x, box.position.y, -box.end.z) - shift, box.size))
		break
	return out


var _cloning: bool = false

func _clone_pressed():
	if _cloning: # a double click is one wish
		return
	var target_parent_region: BrainRegion = _cloning_cortical_area.current_parent_region
	if target_parent_region == null:
		push_error("WindowCloneCorticalArea: Cannot clone '%s' because its parent region is null" % _cloning_cortical_area.cortical_ID)
		return
	if _field_cortical_name.text.strip_edges().is_empty():
		BV.NOTIF.add_notification("The copy needs a name.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		_field_cortical_name.grab_focus()
		return
	_cloning = true
	SelectionActions.say_if_name_is_taken(_field_cortical_name.text, SelectionActions.all_areas())
	var result: FeagiRequestOutput = await FeagiCore.requests.new_areas.clone_cortical_area(
		_cloning_cortical_area,
		_field_cortical_name.text,
		_field_2d_location.current_vector,
		_field_3d_location.current_vector,
		target_parent_region,
		_field_wiring_toggle.button_pressed
	)
	_cloning = false
	if result == null or not result.success: # keep what was filled in, for another try
		BV.NOTIF.add_notification("FEAGI could not duplicate %s." % _cloning_cortical_area.friendly_name, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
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
