@abstract
extends Node
class_name UI_BrainMonitor_ScenePart
## One part of [UI_BrainMonitor_3DScene], which makes it and holds it as a child.

var _scene: UI_BrainMonitor_3DScene


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	_scene = scene


