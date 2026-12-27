extends Node3D
class_name UI_BrainMonitor_MoveReporter
## Put under something that lines are drawn to. Whenever that stands somewhere else, for whatever reason, the lines of its
## 3D scene are drawn again. Whoever moves an area or a circuit does not have to think of the lines.

var _scene: WeakRef = null


func _init() -> void:
	name = "MoveReporter"
	set_notify_transform(true)


func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSFORM_CHANGED or not is_inside_tree():
		return
	var scene := _find_scene()
	if scene != null:
		scene.lines.refresh_connection_lines()


func _find_scene() -> UI_BrainMonitor_3DScene:
	var known: UI_BrainMonitor_3DScene = _scene.get_ref() if _scene != null else null
	if known != null and known.is_ancestor_of(self):
		return known
	var above: Node = get_parent()
	while above != null and not above is UI_BrainMonitor_3DScene:
		above = above.get_parent()
	_scene = weakref(above) if above != null else null
	return above as UI_BrainMonitor_3DScene
