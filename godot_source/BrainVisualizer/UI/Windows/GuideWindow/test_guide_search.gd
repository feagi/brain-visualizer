extends SceneTree
## Entry point of test_guide_search_impl.gd, which is loaded after the first frame so that the autoloads exist when it compiles.

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var impl: GDScript = load("res://BrainVisualizer/UI/Windows/GuideWindow/test_guide_search_impl.gd")
	quit(1 if impl.new().run() > 0 else 0)
