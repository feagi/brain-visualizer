extends SceneTree
## An immediate shutdown is done when it returns; the normal one shows every step.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var impl: GDScript = load("res://Autoload/test_shutdown_manager_impl.gd")
	quit(await impl.run())
