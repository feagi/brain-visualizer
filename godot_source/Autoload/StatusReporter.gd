extends Node

## StatusReporter
## Writes status updates to a file that the Desktop Suite can read

var _status_file_path: String = ""
var _enabled: bool = false
var _host_report: JavaScriptObject = null  # web only: window.__bvHostReport

func _ready() -> void:
	_start_web_engine_tick()
	# Check if launched from Desktop Suite via command-line arguments
	var all_args = OS.get_cmdline_args()  # Get ALL arguments (including engine args)
	var user_args = OS.get_cmdline_user_args()  # Get user-passed arguments (after --)
	
	
	# Try both argument lists
	var args_to_check = [all_args, user_args]
	
	for args in args_to_check:
		for i in range(args.size()):
			if args[i] == "--status-file" and i + 1 < args.size():
				_status_file_path = args[i + 1]
				_enabled = true
				report_status("Brain Visualizer launched")
				return
	

## Report a status message
func report_status(message: String) -> void:
	if not _enabled or _status_file_path == "":
		return
	
	var file = FileAccess.open(_status_file_path, FileAccess.WRITE)
	if file:
		var timestamp = Time.get_datetime_string_from_system()
		file.store_string(JSON.stringify({
			"status": message,
			"timestamp": timestamp
		}))
		file.close()
	else:
		push_error("Failed to write status to: ", _status_file_path)

## Report an error
func report_error(message: String) -> void:
	report_status("❌ " + message)

## Report success
func report_success(message: String) -> void:
	report_status("✓ " + message)



## Web only: tell the embedding page's host reporter (web/host_report.js) that the main loop
## is alive, about once per second, independent of the FEAGI connection state.
func _start_web_engine_tick() -> void:
	if not OS.has_feature("web"):
		return
	var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
	if window == null:
		return
	_host_report = window.__bvHostReport
	if _host_report == null:
		return
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.one_shot = false
	timer.process_callback = Timer.TIMER_PROCESS_IDLE
	timer.timeout.connect(_on_engine_tick)
	add_child(timer)
	timer.start()

func _on_engine_tick() -> void:
	if _host_report != null:
		_host_report.engineTick()
