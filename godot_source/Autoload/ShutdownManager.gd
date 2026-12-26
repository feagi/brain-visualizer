extends Node
## Centralized shutdown manager for Brain Visualizer
##
## Access globally via: ShutdownManager (autoload singleton)
##
## This class handles:
## - Graceful FEAGI shutdown (subprocess and embedded)
## - Complete state cleanup (logs, cache, working directories)
## - Future: User warnings for unsaved work
## - Future: Save prompts and data persistence
##
## To use:
##   await ShutdownManager.request_shutdown_async()  # With the shutdown screen
##   ShutdownManager.request_shutdown()              # At once, for emergencies

signal shutdown_started()
signal cleanup_completed()
signal shutdown_completed()

var _shutdown_in_progress: bool = false
var _feagi_embedded_instance = null  # Reference to FeagiEmbedded instance
var _ui_manager = null  # Reference to UIManager for shutdown screen

## Register the FeagiEmbedded instance for shutdown
## Call this from BrainVisualizer.gd after creating the instance
func register_embedded_instance(instance) -> void:
	_feagi_embedded_instance = instance

## Register the UIManager for shutdown screen
## Call this from BrainVisualizer.gd during initialization
func register_ui_manager(ui_manager) -> void:
	_ui_manager = ui_manager

## The main way out. Shows on the shutdown screen what is happening.
func request_shutdown_async() -> void:
	if _shutdown_in_progress:
		print("[ShutdownManager] Shutdown already in progress")
		return
	_shutdown_in_progress = true
	shutdown_started.emit()
	print("[ShutdownManager] Shutdown started")
	if _ui_manager:
		await _ui_manager.show_shutdown_screen()
	await _show("Shutting down FEAGI...", true)
	await _shutdown_feagi(true)
	await _show("Cleaning up state...", true)
	await _cleanup_all_state(true)
	cleanup_completed.emit()
	await _show("Shutdown complete!", true)
	print("[ShutdownManager] Shutdown complete")
	shutdown_completed.emit()

## For emergencies: everything is done when this returns, nothing is shown.
func request_shutdown() -> void:
	print("[ShutdownManager] Immediate shutdown, without the shutdown screen")
	_shutdown_in_progress = true
	_shutdown_feagi(false)
	_cleanup_all_state(false)
	_shutdown_in_progress = false

## Waits only when it shows something. That is what lets [request_shutdown] use the same steps without ever waiting.
func _show(status: String, on_screen: bool) -> void:
	if on_screen and _ui_manager:
		await _ui_manager.update_shutdown_status(status)

func _shutdown_feagi(on_screen: bool) -> void:
	if _feagi_embedded_instance:
		print("[ShutdownManager] Stopping the embedded FEAGI")
		await _show("Stopping embedded FEAGI...", on_screen)
		_feagi_embedded_instance.shutdown()
		_feagi_embedded_instance = null
	if FeagiProcessManager.is_running():
		var pid: int = maxi(FeagiProcessManager._process_id, 0)
		print("[ShutdownManager] Stopping the FEAGI process %d" % pid)
		await _show("Stopping FEAGI subprocess...", on_screen)
		FeagiProcessManager.stop_feagi()
		print("[ShutdownManager] FEAGI process %d still running: %s" % [pid, OS.is_process_running(pid)])

func _cleanup_all_state(on_screen: bool) -> void:
	if OS.has_feature("editor"):
		print("[ShutdownManager] Nothing cleaned up: running from the editor")
		return
	await _show("Removing FEAGI working directory...", on_screen)
	_cleanup_feagi_working_directory()
	await _show("Removing FEAGI logs...", on_screen)
	_cleanup_feagi_launch_logs()

## The folder FEAGI works in on a Mac. Other systems have no such folder.
func _cleanup_feagi_working_directory() -> void:
	var state_dir: String = OS.get_environment("HOME") + "/Library/Application Support/BrainVisualizer/feagi"
	if DirAccess.dir_exists_absolute(state_dir):
		print("[ShutdownManager] Removing %s" % state_dir)
		_remove_directory_recursive(state_dir)

func _cleanup_feagi_launch_logs() -> void:
	var log_path: String = OS.get_environment("HOME") + "/Library/Logs/BrainVisualizer/feagi_launch.log"
	if FileAccess.file_exists(log_path):
		print("[ShutdownManager] Removing %s" % log_path)
		DirAccess.remove_absolute(log_path)

## Recursively remove a directory and all its contents
func _remove_directory_recursive(path: String) -> void:
	var dir = DirAccess.open(path)
	if not dir:
		push_warning("      ⚠️ Failed to open directory for removal: %s" % path)
		return
	
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if file_name != "." and file_name != "..":
			var full_path = path + "/" + file_name
			if dir.current_is_dir():
				_remove_directory_recursive(full_path)
			else:
				var error = dir.remove(file_name)
				if error != OK:
					push_warning("      ⚠️ Failed to remove file: %s (error: %d)" % [file_name, error])
		file_name = dir.get_next()
	dir.list_dir_end()
	
	var error = DirAccess.remove_absolute(path)
	if error != OK:
		push_warning("      ⚠️ Failed to remove directory: %s (error: %d)" % [path, error])

