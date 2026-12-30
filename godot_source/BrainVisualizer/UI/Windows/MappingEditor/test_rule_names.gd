extends SceneTree
## Rule names of FEAGI 3.0 and before.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var impl: GDScript = load("res://BrainVisualizer/UI/Windows/MappingEditor/test_rule_names_impl.gd")
	quit(impl.new().run())
