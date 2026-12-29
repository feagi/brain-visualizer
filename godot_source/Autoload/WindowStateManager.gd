extends Node
## WindowStateManager
## Automatically saves and restores window position and size across application restarts
## Handles multi-monitor setups and validates saved state

const STATE_FILE_PATH = "user://window_state.json"
const MIN_WINDOW_WIDTH = 800
const MIN_WINDOW_HEIGHT = 600
const WINDOW_TITLE = "FEAGI Brain Visualizer"

var _state_data: Dictionary = {}
var _save_timer: Timer
var _debounce_delay = 0.5  # Seconds to wait before saving after window change
var _last_saved_position: Vector2i = Vector2i.ZERO
var _position_check_timer: float = 0.0
var _position_check_interval: float = 1.0  # Check position every second

func _ready() -> void:
	# Project name stays "Brain Visualizer" so user:// settings keep their path.
	get_tree().root.title = WINDOW_TITLE

	# Load saved state
	_load_window_state()
	
	# Create debounce timer for saving
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.timeout.connect(_save_window_state)
	add_child(_save_timer)
	
	# Restore window state immediately (position and size are applied synchronously)
	_restore_window_state()
	
	# Get main window reference
	var window = get_tree().root
	
	# Initialize last saved position to current position
	_last_saved_position = window.position
	
	# Connect to window events for auto-save
	window.size_changed.connect(_on_window_changed)
	window.close_requested.connect(_on_window_close_requested)
	
	print("[WindowStateManager] Window state manager initialized")

func _process(delta: float) -> void:
	# Poll position changes periodically (Godot has no position_changed signal)
	_position_check_timer += delta
	if _position_check_timer >= _position_check_interval:
		_position_check_timer = 0.0
		_check_position_changed()

func _check_position_changed() -> void:
	var window = get_tree().root
	var current_pos = window.position
	
	# Only trigger save if position actually changed
	if current_pos != _last_saved_position:
		print("[WindowStateManager] Position changed: (%d, %d) -> (%d, %d)" % [
			_last_saved_position.x, _last_saved_position.y,
			current_pos.x, current_pos.y
		])
		_last_saved_position = current_pos
		_on_window_changed()  # Trigger debounced save

func _on_window_changed() -> void:
	# Debounce saves to avoid excessive file writes during resize/move
	if _save_timer.is_stopped():
		_save_timer.start(_debounce_delay)

func _on_window_close_requested() -> void:
	# Save immediately on close
	_save_window_state() # BrainVisualizer decides whether to quit: it asks about unsaved changes first

func _load_window_state() -> void:
	if not FileAccess.file_exists(STATE_FILE_PATH):
		print("[WindowStateManager] No saved window state found")
		return
	
	var file = FileAccess.open(STATE_FILE_PATH, FileAccess.READ)
	if file == null:
		push_error("[WindowStateManager] Failed to open window state file: " + str(FileAccess.get_open_error()))
		return
	
	var raw_bytes = file.get_buffer(file.get_length())
	file.close()
	
	# Prevent Unicode parser errors when file contains UTF-16/binary data.
	if raw_bytes.find(0) != -1:
		push_warning("[WindowStateManager] window_state.json contains NUL bytes; ignoring corrupted state file")
		return
	
	var json_string = raw_bytes.get_string_from_utf8()
	if json_string.is_empty() and raw_bytes.size() > 0:
		push_warning("[WindowStateManager] window_state.json is not valid UTF-8; ignoring corrupted state file")
		return
	
	var json = JSON.new()
	var parse_result = json.parse(json_string)
	if parse_result != OK:
		push_error("[WindowStateManager] Failed to parse window state JSON")
		return
	
	_state_data = json.data
	print("[WindowStateManager] Loaded window state: ", _state_data)

func _save_window_state() -> void:
	# Web: the canvas follows its container; never restore or save window geometry.
	if OS.has_feature("web"):
		return
	var window = get_tree().root
	if window.mode == Window.MODE_MINIMIZED: # it has no place then
		return
	
	# Get current window state
	var state = {
		"position": {
			"x": window.position.x,
			"y": window.position.y
		},
		"size": {
			"width": window.size.x,
			"height": window.size.y
		},
		"mode": window.mode,  # Windowed, fullscreen, etc.
		"screen": window.current_screen
	}
	
	# Validate state before saving
	if state.size.width < MIN_WINDOW_WIDTH or state.size.height < MIN_WINDOW_HEIGHT:
		print("[WindowStateManager] Rejecting invalid window size: ", state.size.width, "x", state.size.height)
		return
	
	_state_data = state
	
	# Save to file
	var file = FileAccess.open(STATE_FILE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("[WindowStateManager] Failed to save window state: " + str(FileAccess.get_open_error()))
		return
	
	var json_string = JSON.stringify(_state_data, "\t")
	file.store_string(json_string)
	file.close()
	
	print("[WindowStateManager] Saved window state: pos=(%d, %d) size=%dx%d screen=%d" % [
		state.position.x, state.position.y,
		state.size.width, state.size.height,
		state.screen
	])

func _restore_window_state() -> void:
	# Web: the canvas follows its container; never restore or save window geometry.
	if OS.has_feature("web"):
		return
	if _state_data.is_empty():
		print("[WindowStateManager] No window state to restore, using defaults")
		return
	
	var window = get_tree().root
	
	# Validate saved state
	var saved_width = _state_data.get("size", {}).get("width", 0)
	var saved_height = _state_data.get("size", {}).get("height", 0)
	var saved_x = _state_data.get("position", {}).get("x", 0)
	var saved_y = _state_data.get("position", {}).get("y", 0)
	
	if saved_width < MIN_WINDOW_WIDTH or saved_height < MIN_WINDOW_HEIGHT:
		print("[WindowStateManager] Saved size %dx%d is below minimum %dx%d, using defaults" % [
			saved_width, saved_height, MIN_WINDOW_WIDTH, MIN_WINDOW_HEIGHT
		])
		return
	
	# The position says which monitor it was. The number of a monitor changes when Windows counts them again.
	var place := Rect2i(saved_x, saved_y, saved_width, saved_height)
	var monitors: Array[Rect2i] = []
	for screen in DisplayServer.get_screen_count():
		monitors.append(DisplayServer.screen_get_usable_rect(screen))
	if not can_be_reached(place, monitors):
		print("[WindowStateManager] The saved place is on no monitor, using the main one")
		var main := DisplayServer.screen_get_usable_rect(DisplayServer.get_primary_screen())
		place.size = place.size.min(main.size)
		place.position = main.position + (main.size - place.size) / 2
	var saved_mode: int = _state_data.get("mode", Window.MODE_WINDOWED)
	if saved_mode not in [Window.MODE_MINIMIZED, Window.MODE_WINDOWED]:
		window.position = place.position # before the mode: a full window fills the monitor it is on
		window.mode = saved_mode
		return
	window.mode = Window.MODE_WINDOWED # BV starts maximized, and a maximized window keeps neither a place nor a size
	window.position = place.position
	await get_tree().process_frame # the size counts for the monitor it is on by now
	window.size = place.size
	print("[WindowStateManager] Restored window state: ", place)


## True when enough of the title bar of [param place] is on one of [param monitors] to drag it by.
static func can_be_reached(place: Rect2i, monitors: Array[Rect2i]) -> bool:
	var title_bar := Rect2i(place.position, Vector2i(place.size.x, 30))
	return monitors.any(func(monitor: Rect2i) -> bool:
		var seen := monitor.intersection(title_bar)
		return seen.size.x >= 100 and seen.size.y >= 10)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		# Save on window close request
		_save_window_state()
