extends Node
## Centralized shutdown manager for Brain Visualizer
##
## Access globally via: ShutdownManager (autoload singleton)
##
## This class handles:
## - Graceful FEAGI shutdown (subprocess and embedded)
##
## It deletes no files: a folder of FEAGI's can hold someone's work, and a log is needed after a crash.
##
## To use:
##   await ShutdownManager.request_shutdown_async()  # With the shutdown screen
##   ShutdownManager.request_shutdown()              # At once, for emergencies

signal shutdown_started()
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
	await _show("Shutdown complete!", true)
	print("[ShutdownManager] Shutdown complete")
	shutdown_completed.emit()

## For emergencies: everything is done when this returns, nothing is shown.
func request_shutdown() -> void:
	print("[ShutdownManager] Immediate shutdown, without the shutdown screen")
	_shutdown_in_progress = true
	_shutdown_feagi(false)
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
