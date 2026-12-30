extends SceneTree
## Undo of steps that name a modulator which was deleted since.


func _init() -> void:
	var impl: GDScript = load("res://BrainVisualizer/UI/History/test_deleted_modulators_impl.gd")
	quit(impl.run())
