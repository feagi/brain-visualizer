extends SceneTree
## What BV says of a connection that FEAGI refuses.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Requests/test_refused_connection_impl.gd")
	quit(impl.new().run())
