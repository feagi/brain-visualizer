extends SceneTree
## A box BV shows elsewhere stays there while FEAGI only repeats its own place.


func _init() -> void:
	var impl: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/test_shown_2d_place_impl.gd")
	quit(impl.run())
