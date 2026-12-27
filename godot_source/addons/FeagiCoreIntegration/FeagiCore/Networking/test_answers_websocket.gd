extends SceneTree
## The implementation is loaded after the first frame so autoloads (FeagiCore) exist when it compiles.

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/test_answers_websocket_impl.gd")
	quit(1 if await impl.new().run(self) > 0 else 0)
