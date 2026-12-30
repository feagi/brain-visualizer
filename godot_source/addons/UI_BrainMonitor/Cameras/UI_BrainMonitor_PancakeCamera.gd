extends Camera3D
class_name UI_BrainMonitor_PancakeCamera

const CameraStandardViewLib = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const CameraOrbitLib = preload("res://addons/UI_BrainMonitor/CameraOrbit.gd")
## Camera interface for Brain Monitor on a flat monitor (non-vr)


const MIN_DRAG_SQUARE_DISTANCE: float = 2.0
const CAMERA_TELEPORT_FROM_DISTANCE: float = 50.0
const RAYCAST_LENGTH: float = 10000

const FPS_BOOST_MULTIPLIER : float = 3.0
const FPS_SPEED_SCALE : float = 1.17
const FPS_DEFAULT_SPEED: float = 5
const FPS_MAX_SPEED: float = 1000
const FPS_MIN_SPEED: float = 0.2

const TANK_CAMERA_MOVEMENT_SPEED: float =  2.0
## Pan depth used when neither a hit under the cursor nor an orbit pivot is found.
const PAN_FALLBACK_DEPTH: float = 50.0
const WHEEL_ZOOM_SHARE: float = 0.2 ## of the distance to what is under the pointer, per notch, from far away
const LEAST_ZOOM_STEP: float = 0.5 ## so that one can go on through a surface
## Close to something the steps get finer still: this much of the usual share, once nearer than CLOSE of its size.
const CLOSE_ZOOM: float = 0.35
const CLOSE: float = 0.3
const FAR: float = 2.0
## A trackpad sends many small scrolls, and more after the fingers left it. Each covers this share of the distance per
## unit, so a long swipe comes close to something and never shoots past it.
const TRACKPAD_ZOOM_SHARE: float = 0.01
const TRACKPAD_LEAST_DEPTH: float = 20.0
const SCROLL_SPEEDS: Dictionary = {"Slow": 0.5, "Normal": 1.0, "Fast": 2.0}
## Mouse turns are an angle per fraction of the view height, so a drag feels the same at any view size.
## Orbit, tumble and roll: dragging the full view height turns a full circle.
const ORBIT_ANGLE_PER_VIEW_HEIGHT: float = TAU
## Right-drag in-place turn keeps its 1:3 ratio to orbit.
const TANK_TURN_ANGLE_PER_VIEW_HEIGHT: float = TAU / 3.0
const TANK_CAMERA_FAST_MULTIPLIER: float = 3.0
const TANK_CAMERA_SCROLL_FAST_MULTIPLIER: float = 2.0


@export var key_to_select_neurons: Key = KEY_SHIFT
@export var key_to_fire_selected_neurons: Key = KEY_SPACE
@export var key_to_clear_all_neurons: Key = KEY_DELETE
@export var key_tank_fast_camera: Key = KEY_SHIFT
@export var key_tank_turn_button: MouseButton = MOUSE_BUTTON_RIGHT
@export var key_tank_pan_button: MouseButton = MOUSE_BUTTON_LEFT
@export var key_tank_reset_position: Key = KEY_HOME

enum MODE {
	FPS, # Originally based off the MIT work of Marc Nahr: https://github.com/MarcPhi/godot-free-look-camera (TODO give proper credit on github)
	TANK, # You are stuck on a touch pad. haha!
	ANIMATION # currently being controlled by animation
}

signal BM_input_events(input_events: Array[UI_BrainMonitor_InputEvent_Abstract]) # Array can only be a length of 1 since there is only a single mouse cursor!
signal camera_user_moved()
signal camera_reset_requested()
signal camera_standard_view_requested(view_id: int)
## The user tried to move this camera (drag, wheel, trackpad, camera keys), even while allow_user_control is false.
signal camera_user_input()

var movement_mode: MODE = MODE.TANK
var allow_user_control: bool = true # set to false externally if user interacting with other UI element
var FPS_sensitivity : float = 3

# When false, camera panning via click+drag is disabled (but BM input events still emit).
var allow_tank_pan: bool = true

func set_tank_pan_enabled(is_enabled: bool) -> void:
	_drag_belongs_to_other = is_enabled and not allow_tank_pan and _left_is_down
	allow_tank_pan = is_enabled

var _left_is_down: bool = false ## Pressed in this view. One pressed on a tab or another view does not move this camera
var _right_is_down: bool = false
var _drag_belongs_to_other: bool = false ## Enter or Esc ended a move in the middle of its drag. The rest of that drag is no pan

## Called when an orbit drag starts. Returns {&"found": bool, &"pivot": Vector3}. The Brain Monitor scene sets this.
var orbit_pivot_provider: Callable = Callable()
## Called when a pan drag starts with the cursor position in this camera's viewport. Returns {&"found": bool, &"position": Vector3}, the world point under the cursor. The Brain Monitor scene sets this.
var pan_point_provider: Callable = Callable()
## Given a screen position: {found, distance, size} of what zooming there goes towards.
var zoom_target_provider: Callable = Callable()
## Isolated inspect view: left-drag tumbles without a pitch limit, right-drag rolls. The main brain monitor stays a turntable.
var inspect_tumble: bool = false
## When true, key events are applied only through [method apply_key_input], so a parent window can forward them while the pointer is over this view.
var ignore_direct_key_input: bool = false

var _orbit_active: bool = false
var _roll_active: bool = false
var _orbit_button: MouseButton = MOUSE_BUTTON_NONE
var _orbit_pivot: Vector3 = Vector3.ZERO
## Depth (along camera forward) of the point grabbed when the current pan drag started; negative means not yet picked.
var _pan_depth: float = -1.0

var _parent_viewport: Viewport
var _initial_position: Vector3
var _initial_euler_rotation: Vector3
var _fps_velocity: float = FPS_DEFAULT_SPEED

# Indicates whether the mouse cursor is currently hovering this camera's SubViewport
var _is_mouse_hovering_viewport: bool = false

var _mouse_position_when_any_click_started: Vector2 = Vector2(-1, -1)

var _last_transform: Transform3D
var _awaiting_emit: bool = false
const USER_MOVE_DEBOUNCE: float = 0.3





func _ready() -> void:
	_parent_viewport = get_viewport()
	_initial_position = position
	_initial_euler_rotation = rotation_degrees
	_last_transform = global_transform


## Sets the hover state for this camera's SubViewport so we can scope keyboard actions like reset
func set_mouse_hover_state(is_hovered: bool) -> void:
	_is_mouse_hovering_viewport = is_hovered


## The keys that show the brain from somewhere also work when the pointer is not over any view. Then they are for the view in front.
func _takes_view_keys() -> bool:
	if _is_mouse_hovering_viewport:
		return true
	var bv: Node = get_node_or_null(^"/root/BV")
	if bv == null or bv.UI == null or get_window().gui_get_focus_owner() != null:
		return false
	var under: Node = get_window().gui_get_hovered_control()
	while under != null: # the 2D views have their own Home
		if under is GraphEdit:
			return false
		under = under.get_parent()
	for view: UI_BrainMonitor_3DScene in bv.UI.views.find_all_brain_monitors_in_scene_tree():
		if view._pancake_cam != null and view._pancake_cam._is_mouse_hovering_viewport:
			return false
	var front: UI_BrainMonitor_3DScene = bv.UI.views.get_active_brain_monitor()
	return front != null and front._pancake_cam == self


## T, B, F, L, and R snap this viewport to a fixed angle. Home frames the whole brain.
func _try_emit_standard_view(key_event: InputEventKey) -> bool:
	if key_event == null or not _takes_view_keys():
		return false
	var view_id: int = CameraStandardViewLib.view_from_key(
		key_event.keycode,
		key_event.physical_keycode,
		key_event.pressed,
		key_event.echo,
		key_event.ctrl_pressed or key_event.meta_pressed,
		key_event.alt_pressed,
		key_event.shift_pressed,
	)
	if view_id < 0:
		return false
	camera_standard_view_requested.emit(view_id)
	return true


var pointer := Vector2.INF ## Where the last mouse event over this view was


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		pointer = (event as InputEventMouse).position
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_left_is_down = (event as InputEventMouseButton).pressed
		_drag_belongs_to_other = false
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		_right_is_down = (event as InputEventMouseButton).pressed
	if !current:
		return
	
	if is_camera_move_input(event):
		camera_user_input.emit()
	
	if !allow_user_control:
		return
	
		
		
	if event is InputEventMouse:
		
		# Camera Movement
		match(movement_mode):
			MODE.ANIMATION:
				return
			MODE.FPS:
				if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
					if event is InputEventMouseMotion:
						rotation.y -= event.relative.x / 1000 * FPS_sensitivity
						rotation.x -= event.relative.y / 1000 * FPS_sensitivity
						rotation.x = clamp(rotation.x, PI/-2, PI/2)
				if event is InputEventMouseButton:
					match event.button_index:
						MOUSE_BUTTON_RIGHT:
							Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE)
						MOUSE_BUTTON_WHEEL_UP:
							_fps_velocity = clamp(_fps_velocity * FPS_SPEED_SCALE, FPS_MIN_SPEED, FPS_MAX_SPEED)
						MOUSE_BUTTON_WHEEL_DOWN:
							_fps_velocity = clamp(_fps_velocity / FPS_SPEED_SCALE, FPS_MIN_SPEED, FPS_MAX_SPEED)
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					return # disable sending inputs while looking around
				
			MODE.TANK:
				# An orbit drag owns the mouse until its button is released, so it never pans, selects, or opens a menu.
				if _handle_orbit_input(event as InputEventMouse):
					return
				if event is InputEventMouseMotion:
					if _right_is_down and _button_held(event as InputEventMouseMotion, key_tank_turn_button):
						var turn_scale: float = _angle_per_pixel(TANK_TURN_ANGLE_PER_VIEW_HEIGHT)
						rotation.x += event.relative.y * -turn_scale
						rotation.y += event.relative.x * -turn_scale
						return
					
					if allow_tank_pan and _left_is_down and not _drag_belongs_to_other and _button_held(event as InputEventMouseMotion, key_tank_pan_button):
						if _pan_depth < 0.0:
							_pan_depth = _pick_pan_depth((event as InputEventMouseMotion).position - (event as InputEventMouseMotion).relative)
						var units_per_px: float = _world_units_per_pixel(_pan_depth)
						translate(Vector3(event.relative.x * -units_per_px, event.relative.y * units_per_px, 0))
					else:
						_pan_depth = -1.0
				elif event is InputEventMouseButton:
					if (event as InputEventMouseButton).button_index == key_tank_pan_button:
						_pan_depth = -1.0
					_apply_mouse_wheel_zoom(event as InputEventMouseButton)

		# BM Interactions
		var held_bm_buttons: Array[UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON] = _mouse_bitmask_to_selection_array(event.button_mask)
		if ModifierKeys.is_key_held(key_to_select_neurons):
			held_bm_buttons.append(UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.HOLD_TO_SELECT_NEURONS)
		
		if event is InputEventMouseButton:
			var mouse_button_event: InputEventMouseButton = event as InputEventMouseButton
			var bm_button: UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON = _mouse_button_to_BM_CLICK_BUTTON(mouse_button_event.button_index)
			
			if bm_button !=  UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.NONE:
				var bm_pressed: bool = mouse_button_event.pressed
				var bm_mouse_position: Vector2 = mouse_button_event.position
				var bm_double_clicked: bool = mouse_button_event.double_click
				
				# Treat Command (macOS) as the same multi-select modifier as Ctrl.
				# This keeps downstream selection handling platform-agnostic.
				var bm_ctrl: bool = mouse_button_event.ctrl_pressed or mouse_button_event.meta_pressed
				var bm_shift: bool = mouse_button_event.shift_pressed
				var bm_alt: bool = mouse_button_event.alt_pressed
				
				# Dragging calculation
				var bm_was_dragging: bool = false # we only say we are dragging for the last held mouse button released
				if bm_pressed:
					if mouse_button_event.button_mask & ~(1 << (mouse_button_event.button_index - 1)) == 0: # no other button is held
						# potential to start dragging
						_mouse_position_when_any_click_started = _parent_viewport.get_mouse_position()
				else:
					if mouse_button_event.button_mask == 0 && (_parent_viewport.get_mouse_position() - _mouse_position_when_any_click_started).length() > MIN_DRAG_SQUARE_DISTANCE:
						bm_was_dragging = true
				
				var start_pos: Vector3 = project_ray_origin(bm_mouse_position)
				var end_pos: Vector3 = (project_ray_normal(bm_mouse_position) * RAYCAST_LENGTH) + start_pos
				
				var bm_click_event: UI_BrainMonitor_InputEvent_Click = UI_BrainMonitor_InputEvent_Click.new(held_bm_buttons, start_pos, end_pos, bm_pressed, bm_double_clicked, bm_button, bm_was_dragging, bm_ctrl, bm_shift, bm_alt)
				var bm_click_events: Array[UI_BrainMonitor_InputEvent_Abstract] = [bm_click_event]
				BM_input_events.emit(bm_click_events)
			return


		elif event is InputEventMouseMotion:
			var mouse_motion_event: InputEventMouseMotion = event as InputEventMouseMotion
			var bm_mouse_position: Vector2 = mouse_motion_event.position
			
			# Treat Command (macOS) as the same multi-select modifier as Ctrl.
			var bm_ctrl: bool = mouse_motion_event.ctrl_pressed or mouse_motion_event.meta_pressed
			var bm_shift: bool = mouse_motion_event.shift_pressed
			var bm_alt: bool = mouse_motion_event.alt_pressed
			
			var start_pos: Vector3 = project_ray_origin(bm_mouse_position)
			var end_pos: Vector3 = (project_ray_normal(bm_mouse_position) * RAYCAST_LENGTH) + start_pos
			var bm_hover_event: UI_BrainMonitor_InputEvent_Hover = UI_BrainMonitor_InputEvent_Hover.new(held_bm_buttons, start_pos, end_pos, bm_ctrl, bm_shift, bm_alt)
			var bm_hover_events: Array[UI_BrainMonitor_InputEvent_Abstract] = [bm_hover_event]
			BM_input_events.emit(bm_hover_events)
			return
			
		
	if event is InputEventKey:
		if ignore_direct_key_input:
			return
		apply_key_input(event)
		return

	if event is InputEventMagnifyGesture and movement_mode == MODE.TANK and allow_tank_pan:
		_apply_pinch(event as InputEventMagnifyGesture)
		return

	if event is InputEventPanGesture:
		match(movement_mode):
			MODE.ANIMATION:
				pass
			MODE.FPS:
				pass
			MODE.TANK:
				if allow_tank_pan:
					_apply_trackpad_scroll(event as InputEventPanGesture)


## True when [param event] is an attempt to move the camera: a drag, the wheel, a trackpad scroll or a camera key.
## A mouse move with no button held is not.
static func is_camera_move_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		return (event as InputEventMouseMotion).button_mask != 0
	if event is InputEventMouseButton:
		var button_event: InputEventMouseButton = event as InputEventMouseButton
		if not button_event.pressed:
			return false
		var button: MouseButton = button_event.button_index
		return button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN \
			or button == MOUSE_BUTTON_WHEEL_LEFT or button == MOUSE_BUTTON_WHEEL_RIGHT \
			or button == MOUSE_BUTTON_LEFT or button == MOUSE_BUTTON_MIDDLE or button == MOUSE_BUTTON_RIGHT
	if event is InputEventPanGesture or event is InputEventMagnifyGesture:
		return true
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.echo:
			return false
		for action in [&"forward", &"backward", &"left", &"right"]:
			if InputMap.has_action(action) and event.is_action(action):
				return true
		return key_event.keycode == KEY_HOME or key_event.keycode in [KEY_T, KEY_B, KEY_F, KEY_L, KEY_R]
	return false


static var _walk_keys: Dictionary[Key, InputEventKey] = {} ## Held keys that were pressed by themselves


## After Ctrl+S the S is often let go last. Without Ctrl it would then move the camera, so only keys pressed alone count.
static func note_walk_key(event: InputEventKey) -> void:
	if not event.pressed or event.ctrl_pressed or event.meta_pressed:
		_walk_keys.erase(event.physical_keycode)
	elif not event.echo:
		_walk_keys[event.physical_keycode] = event


static func _walks(action: StringName) -> bool:
	return Input.is_action_pressed(action) and _walk_keys.values().any(func(event: InputEventKey) -> bool: return event.is_action(action))


static func _walks_with(key: Key) -> bool:
	return Input.is_physical_key_pressed(key) and key in _walk_keys


## Keyboard camera controls. The isolated inspect window forwards keys while the pointer is over that view.
func apply_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	note_walk_key(key_event)
	var bv: Node = get_node_or_null(^"/root/BV")
	if bv != null and bv.WM != null and bv.WM.has_window_that_takes_keys():
		return
	match(movement_mode):
		MODE.ANIMATION:
			return
		MODE.FPS:
			pass
		MODE.TANK:
			var dir: Vector3 = Vector3(0, 0, 0)
			if _try_emit_standard_view(key_event):
				return
			if key_event.keycode == key_tank_reset_position:
				if key_event.pressed and not key_event.echo and _takes_view_keys():
					camera_reset_requested.emit()
				return
			if key_event.ctrl_pressed or key_event.meta_pressed: # held Ctrl+S or Ctrl+A is no movement
				return
			if bv != null and bv.UI != null and bv.UI.top_bar != null and bv.UI.top_bar.is_add_menu_open():
				return
			if key_event.shift_pressed and Input.is_physical_key_pressed(KEY_A) and not [KEY_W, KEY_S, KEY_D, KEY_Q, KEY_E].any(func(key: Key) -> bool: return Input.is_physical_key_pressed(key)):
				return # Shift+A opens the Add window
			if _walks(&"forward"):
				dir += Vector3(0, 0, -1)
			if _walks(&"backward"):
				dir += Vector3(0, 0, 1)
			if _walks(&"left"):
				dir += Vector3(-1, 0, 0)
			if _walks(&"right"):
				dir += Vector3(1, 0, 0)
			if _walks_with(KEY_E):
				dir += Vector3(0, 1, 0)
			if _walks_with(KEY_Q):
				dir += Vector3(0, -1, 0)
			var speed: float = TANK_CAMERA_MOVEMENT_SPEED
			if ModifierKeys.is_key_held(key_tank_fast_camera):
				speed *= TANK_CAMERA_FAST_MULTIPLIER
			# Several views can be open. Only the one under the pointer moves, and none while a name or number is being typed.
			if not _is_mouse_hovering_viewport or KeybindCatalog.focus_blocks_keybinds(get_window().gui_get_focus_owner()):
				dir = Vector3.ZERO
			if dir != Vector3.ZERO:
				speed *= _distance_factor(get_viewport().get_visible_rect().size * 0.5)
			dir = dir.normalized() * speed
			translate(dir)
	var held_bm_buttons: Array[UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON] = _mouse_bitmask_to_selection_array(Input.get_mouse_button_mask())
	var bm_mouse_position: Vector2 = get_viewport().get_mouse_position()
	var start_pos: Vector3 = project_ray_origin(bm_mouse_position)
	var end_pos: Vector3 = (project_ray_normal(bm_mouse_position) * RAYCAST_LENGTH) + start_pos
	if Input.is_key_pressed(key_to_fire_selected_neurons):
		held_bm_buttons.append(UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.FIRE_SELECTED_NEURONS)
	if Input.is_key_pressed(key_to_clear_all_neurons):
		held_bm_buttons.append(UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.CLEAR_ALL_SELECTED_NEURONS)
	var bm_ctrl: bool = key_event.ctrl_pressed or key_event.meta_pressed
	var bm_shift: bool = key_event.shift_pressed
	var bm_alt: bool = key_event.alt_pressed
	var bm_fire_event: UI_BrainMonitor_InputEvent_Click
	if key_event.keycode == key_to_fire_selected_neurons:
		if key_event.echo:
			return
		bm_fire_event = UI_BrainMonitor_InputEvent_Click.new(held_bm_buttons, start_pos, end_pos, key_event.pressed, false, UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.FIRE_SELECTED_NEURONS, false, bm_ctrl, bm_shift, bm_alt)
	elif key_event.keycode == key_to_clear_all_neurons:
		bm_fire_event = UI_BrainMonitor_InputEvent_Click.new(held_bm_buttons, start_pos, end_pos, key_event.pressed, false, UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.CLEAR_ALL_SELECTED_NEURONS, false, bm_ctrl, bm_shift, bm_alt)
	else:
		return
	var bm_fire_events: Array[UI_BrainMonitor_InputEvent_Abstract] = [bm_fire_event]
	BM_input_events.emit(bm_fire_events)


func _process(delta):
	if not current:
		return
		get_world_3d()

	# Debounced callback when user moves camera (any mode except ANIMATION)
	if allow_user_control and movement_mode != MODE.ANIMATION:
		var moved: bool = false
		if (global_transform.origin - _last_transform.origin).length() > 0.01:
			moved = true
		elif global_transform.basis != _last_transform.basis:
			moved = true
		if moved:
			_last_transform = global_transform
			if !_awaiting_emit:
				_awaiting_emit = true
				var t := get_tree().create_timer(USER_MOVE_DEBOUNCE)
				t.timeout.connect(func():
					_awaiting_emit = false
					camera_user_moved.emit()
				)
	
	match(movement_mode):
		MODE.ANIMATION:
			return
		MODE.FPS:
			if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META):
				return
			var bv: Node = get_node_or_null(^"/root/BV")
			if bv != null and bv.UI != null and bv.UI.top_bar != null and bv.UI.top_bar.is_add_menu_open(): # Shift+A opened it
				return
			var direction = Vector3(
				float(_walks_with(KEY_D)) - float(_walks_with(KEY_A)),
				float(_walks_with(KEY_E)) - float(_walks_with(KEY_Q)), 
				float(_walks_with(KEY_S)) - float(_walks_with(KEY_W))
			).normalized()
			
			if ModifierKeys.shift_held(): # boost
				translate(direction * _fps_velocity * delta * FPS_BOOST_MULTIPLIER)
			else:
				translate(direction * _fps_velocity * delta)

static var _scroll_speed: float = 0.0 ## 0 is not read yet

## What the user chose in the View menu.
static func scroll_speed() -> float:
	if _scroll_speed <= 0.0:
		_scroll_speed = clampf(UserLayout.read("camera", "scroll_speed", 1.0), 0.1, 10.0)
	return _scroll_speed


static func set_scroll_speed(speed: float) -> void:
	_scroll_speed = speed
	UserLayout.write("camera", "scroll_speed", speed)


## How many notches a wheel event stands for. A Mac splits one turn of the wheel into many events that are a part of a
## notch each, and speeds them up. Counting each as a whole notch made zooming there far too fast.
static func notches(wheel: InputEventMouseButton) -> float:
	return (clampf(wheel.factor, 0.1, 3.0) if wheel.factor > 0.0 else 1.0) * scroll_speed()


## Mouse wheel notches. Shift also accepts the horizontal wheel macOS reports for Shift+scroll.
func _apply_mouse_wheel_zoom(wheel_event: InputEventMouseButton) -> void:
	if not wheel_event.pressed:
		return # every notch comes as a press and a release
	var button := wheel_event.button_index
	var vertical := button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN
	var horizontal := button == MOUSE_BUTTON_WHEEL_LEFT or button == MOUSE_BUTTON_WHEEL_RIGHT
	if not vertical and not horizontal:
		return
	var fast := _scroll_is_fast(wheel_event)
	if horizontal and not fast:
		return
	var zoom_step: float = maxf(LEAST_ZOOM_STEP, _depth_ahead(wheel_event.position) * WHEEL_ZOOM_SHARE * _nearness) * notches(wheel_event)
	if fast:
		zoom_step *= TANK_CAMERA_SCROLL_FAST_MULTIPLIER
	var move_away := button == MOUSE_BUTTON_WHEEL_DOWN or button == MOUSE_BUTTON_WHEEL_RIGHT
	_zoom(wheel_event.position, zoom_step if move_away else -zoom_step)


## Moves back by [param step], or closer when it is negative. What is under the pointer stays under it, so zooming goes to
## what one points at, and zooming out again goes back the same way. With nothing there it goes straight.
func _zoom(screen_pos: Vector2, step: float) -> void:
	_depth_ahead(screen_pos)
	translate(zoom_offset(project_local_ray_normal(screen_pos), step) if _thing_under_pointer else Vector3(0, 0, step))


static func zoom_offset(ray: Vector3, step: float) -> Vector3:
	return ray * (step / ray.z)


var _thing_under_pointer: bool = false
var _depth_ahead_cache: float = PAN_FALLBACK_DEPTH
var _depth_ahead_until: int = 0
var _nearness: float = 1.0 ## share of the usual step, goes with the depth

## How far away the thing at [param screen_pos] is. Steps grow with it, so a large brain and a single area zoom alike.
func _depth_ahead(screen_pos: Vector2) -> float:
	if Time.get_ticks_msec() > _depth_ahead_until: # looking it up for every notch of a fast wheel would cost frames
		_depth_ahead_until = Time.get_ticks_msec() + 100
		var target: Dictionary = zoom_target_provider.call(screen_pos) if zoom_target_provider.is_valid() else {}
		_depth_ahead_cache = target[&"distance"] if target.get(&"found", false) else _pick_pan_depth(screen_pos)
		_thing_under_pointer = target.get(&"under_pointer", false)
		_nearness = nearness(target[&"distance"], target[&"size"]) if target.get(&"found", false) else 1.0
	return _depth_ahead_cache


## 1 far away from something of [param size], down to CLOSE_ZOOM next to it.
static func nearness(distance: float, size: float) -> float:
	return lerpf(CLOSE_ZOOM, 1.0, smoothstep(CLOSE, FAR, distance / maxf(size, 1.0)))


## Moving is as quick as before up to this distance, and in proportion beyond it.
func _distance_factor(screen_pos: Vector2) -> float:
	return maxf(1.0, _depth_ahead(screen_pos) / PAN_FALLBACK_DEPTH)


## Trackpad scroll. Shift keeps the motion close or far and doubles it, including when macOS reports that scroll on X.
func _apply_trackpad_scroll(pan_event: InputEventPanGesture) -> void:
	var share: Vector2 = pan_event.delta * TRACKPAD_ZOOM_SHARE * scroll_speed()
	var depth: float = maxf(_depth_ahead(pan_event.position), TRACKPAD_LEAST_DEPTH)
	share.y *= _nearness
	if not _scroll_is_fast(pan_event):
		translate(Vector3(share.x * depth, 0, 0))
		_zoom(pan_event.position, (exp(share.y) - 1.0) * depth)
		return
	var along_view: float = share.x if absf(share.x) > absf(share.y) else share.y
	_zoom(pan_event.position, (exp(along_view * TANK_CAMERA_SCROLL_FAST_MULTIPLIER) - 1.0) * depth)


## Two fingers apart or together on a trackpad.
func _apply_pinch(pinch: InputEventMagnifyGesture) -> void:
	_zoom(pinch.position, (1.0 / clampf(pinch.factor, 0.5, 2.0) - 1.0) * maxf(_depth_ahead(pinch.position), TRACKPAD_LEAST_DEPTH))


func _scroll_is_fast(event: InputEvent) -> bool:
	if event != null and event.shift_pressed:
		return true
	if ModifierKeys.shift_held():
		return true
	var node: Node = self
	while node != null:
		if node.has_method(&"is_scroll_fast_modifier_held"):
			return bool(node.call(&"is_scroll_fast_modifier_held"))
		node = node.get_parent()
	return false


## Middle drag, or Option/Alt + left drag, orbits around a pivot chosen when the drag starts.
## Returns true when the event belongs to an orbit and must not reach pan, selection, or the scene.
func _handle_orbit_input(mouse_event: InputEventMouse) -> bool:
	if mouse_event is InputEventMouseButton:
		var button_event: InputEventMouseButton = mouse_event as InputEventMouseButton
		if _orbit_active or _roll_active:
			if button_event.button_index == _orbit_button and not button_event.pressed:
				_end_orbit()
				return true
			return button_event.button_index == MOUSE_BUTTON_LEFT or button_event.button_index == MOUSE_BUTTON_RIGHT or button_event.button_index == MOUSE_BUTTON_MIDDLE
		if button_event.pressed and CameraOrbitLib.is_orbit_press(button_event.button_index, button_event.alt_pressed):
			_begin_orbit(button_event.button_index)
			return true
		if button_event.pressed and inspect_tumble and not button_event.shift_pressed and not button_event.ctrl_pressed and not button_event.meta_pressed:
			if button_event.button_index == MOUSE_BUTTON_LEFT and not button_event.alt_pressed:
				_begin_orbit(button_event.button_index)
				return true
			if button_event.button_index == MOUSE_BUTTON_RIGHT:
				_begin_roll(button_event.button_index)
				return true
		return false
	if mouse_event is InputEventMouseMotion and _roll_active:
		var roll_motion: InputEventMouseMotion = mouse_event as InputEventMouseMotion
		if (roll_motion.button_mask & MouseButtonMask.MOUSE_BUTTON_MASK_RIGHT) == 0:
			_end_orbit()
			return false
		_roll_by_mouse_delta(roll_motion.relative)
		return true
	if mouse_event is InputEventMouseMotion and _orbit_active:
		var motion_event: InputEventMouseMotion = mouse_event as InputEventMouseMotion
		# The release can land outside this viewport. The button mask still shows the drag ended.
		if (motion_event.button_mask & MouseButtonMask.MOUSE_BUTTON_MASK_LEFT) == 0 and _orbit_button == MOUSE_BUTTON_LEFT:
			_end_orbit()
			return false
		if (motion_event.button_mask & MouseButtonMask.MOUSE_BUTTON_MASK_MIDDLE) == 0 and _orbit_button == MOUSE_BUTTON_MIDDLE:
			_end_orbit()
			return false
		orbit_by_mouse_delta(motion_event.relative)
		return true
	return false


func _begin_orbit(button: MouseButton) -> void:
	_roll_active = false
	_orbit_active = true
	_orbit_button = button
	_capture_orbit_pivot()


func _begin_roll(button: MouseButton) -> void:
	_orbit_active = false
	_roll_active = true
	_orbit_button = button
	_capture_orbit_pivot()


func _capture_orbit_pivot() -> void:
	_orbit_pivot = global_position
	if not orbit_pivot_provider.is_valid():
		return
	var choice: Dictionary = orbit_pivot_provider.call()
	if bool(choice.get(&"found", false)):
		_orbit_pivot = choice[&"pivot"] as Vector3


func _end_orbit() -> void:
	_orbit_active = false
	_roll_active = false
	_orbit_button = MOUSE_BUTTON_NONE


## Turning the scene with the voxel in the corner of the view: call the first when the drag starts, the second as it goes on.
func begin_turn() -> void:
	_capture_orbit_pivot()


## [param by]: radians to the right and down.
func turn_by(by: Vector2) -> void:
	orbit_by_mouse_delta(by / _angle_per_pixel(ORBIT_ANGLE_PER_VIEW_HEIGHT))


func is_orbiting() -> bool:
	return _orbit_active


## Orbits the camera around the current pivot. Horizontal motion turns around world up; vertical motion tilts.
func orbit_by_mouse_delta(mouse_delta: Vector2) -> void:
	if global_position.is_equal_approx(_orbit_pivot):
		return
	var orbit_scale: float = _angle_per_pixel(ORBIT_ANGLE_PER_VIEW_HEIGHT)
	var yaw_delta: float = mouse_delta.x * -orbit_scale
	var pitch_delta: float = mouse_delta.y * -orbit_scale
	if inspect_tumble:
		global_transform = CameraOrbitLib.tumble_transform(_orbit_pivot, global_transform, yaw_delta, pitch_delta)
	else:
		global_transform = CameraOrbitLib.orbit_transform(_orbit_pivot, global_transform, yaw_delta, pitch_delta)


func _roll_by_mouse_delta(mouse_delta: Vector2) -> void:
	if global_position.is_equal_approx(_orbit_pivot):
		return
	var roll_delta: float = mouse_delta.x * -_angle_per_pixel(ORBIT_ANGLE_PER_VIEW_HEIGHT)
	global_transform = CameraOrbitLib.roll_transform(_orbit_pivot, global_transform, roll_delta)


## True when the button is held, from the live input state or from the event's own button mask.
func _button_held(motion: InputEventMouseMotion, button: MouseButton) -> bool:
	return Input.is_mouse_button_pressed(button) or (motion.button_mask & (1 << (int(button) - 1))) != 0


## Height in pixels of the viewport this camera renders into, in the same space as mouse `relative`. Never 0.
func _view_height_px() -> float:
	var vp: Viewport = get_viewport()
	if vp == null:
		return 1.0
	return maxf(vp.get_visible_rect().size.y, 1.0)


## Radians per mouse pixel when a drag of one view height turns [param angle_per_view_height].
func _angle_per_pixel(angle_per_view_height: float) -> float:
	return angle_per_view_height / _view_height_px()


## Depth along the camera's forward axis of the point to grab: the hit under the cursor, else the orbit pivot, else the fallback.
func _pick_pan_depth(screen_pos: Vector2) -> float:
	var forward: Vector3 = -global_transform.basis.z.normalized()
	var target: Vector3 = Vector3.ZERO
	var found: bool = false
	if pan_point_provider.is_valid():
		var hit: Dictionary = pan_point_provider.call(screen_pos)
		if bool(hit.get(&"found", false)):
			target = hit[&"position"] as Vector3
			found = true
	if not found and orbit_pivot_provider.is_valid():
		var choice: Dictionary = orbit_pivot_provider.call()
		if bool(choice.get(&"found", false)):
			target = choice[&"pivot"] as Vector3
			found = true
	if found:
		var depth: float = (target - global_position).dot(forward)
		if depth > 0.001:
			return depth
	return PAN_FALLBACK_DEPTH


## World units one mouse pixel moves the grabbed point at [param depth], so it stays under the cursor.
func _world_units_per_pixel(depth: float) -> float:
	var vp_size: Vector2 = get_viewport().get_visible_rect().size if get_viewport() != null else Vector2.ONE
	var extent_px: float = maxf(vp_size.x if keep_aspect == Camera3D.KEEP_WIDTH else vp_size.y, 1.0)
	if projection == Camera3D.PROJECTION_ORTHOGONAL:
		return size / extent_px
	return 2.0 * depth * tan(deg_to_rad(fov) / 2.0) / extent_px


## World units one screen pixel spans at [param world_pos] (view depth along camera forward, at least [member near]).
func world_units_per_pixel_at(world_pos: Vector3) -> float:
	var forward: Vector3 = -global_transform.basis.z.normalized()
	var depth: float = maxf((world_pos - global_position).dot(forward), near)
	return _world_units_per_pixel(depth)


func teleport_to_look_at_without_changing_angle(position_to_point_at: Vector3) -> void:
	position = _get_endpoint_position(position_to_point_at, CAMERA_TELEPORT_FROM_DISTANCE)

func reset_camera() -> void:
	position = _initial_position
	rotation = _initial_euler_rotation
	current = true

func _mouse_button_to_BM_CLICK_BUTTON(mouse_button: MouseButton) -> UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON:
	match(mouse_button):
		MouseButton.MOUSE_BUTTON_NONE:
			return UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.NONE
		MouseButton.MOUSE_BUTTON_LEFT:
			return UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN
		MouseButton.MOUSE_BUTTON_RIGHT:
			return UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY
		_: # we dont care about scrolling and stuff here
			return UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.NONE


func _mouse_bitmask_to_selection_array(bits: int) -> Array[UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON]:
	var output: Array[UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON] = []
	if bits & 1 == 1:
		output.append(UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN)
	if ((bits >> 1) & 1) == 1:
		output.append(UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY)
	return output

func _get_endpoint_position(start_position: Vector3, linear_distance: float) -> Vector3:
	var offset: Vector3 = (quaternion * (Vector3.FORWARD)) * -linear_distance
	return start_position + offset
