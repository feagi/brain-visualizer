extends SceneTree
## The implementation is loaded after the first frame so autoloads (FeagiCore) exist when it compiles.

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var impl: GDScript = load("res://addons/UI_BrainMonitor/test_new_circuit_place_impl.gd")
	quit(1 if impl.new().run() > 0 else 0)
