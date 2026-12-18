extends StaticBody3D
## The collision body of one cortical area volume. It reports any change to its transform (a move, a resize, or a parent
## that moved) to its renderer, so the 3D scene can keep area-name layout inputs current without polling every area.

func _init() -> void:
	set_notify_transform(true)


func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSFORM_CHANGED:
		return
	var renderer: Node = get_parent()
	if renderer != null and renderer.has_method(&"bv_body_transform_changed"):
		renderer.bv_body_transform_changed()
