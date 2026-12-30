extends SceneTree
## What is asked about the rules of a connection: sign, plasticity and memory rules.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/Mappings/test_mapping_rule_set_impl.gd")
	quit(impl.run())
