extends SceneTree
## Input and output areas share one class and still read their own side of what a robot reports.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/CorticalAreas/test_io_area_impl.gd")
	quit(await impl.run())
