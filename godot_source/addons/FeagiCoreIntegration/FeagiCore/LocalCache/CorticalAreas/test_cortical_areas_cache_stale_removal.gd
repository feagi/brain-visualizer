extends SceneTree
## Entry point: run with
##   Godot --headless --path godot_source --script res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/CorticalAreas/test_cortical_areas_cache_stale_removal.gd
## The implementation is loaded after the first frame so autoloads (FeagiCore) exist when it compiles.

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/CorticalAreas/test_cortical_areas_cache_stale_removal_impl.gd")
	var failures: int = impl.new().run()
	quit(1 if failures > 0 else 0)
