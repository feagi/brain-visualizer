@abstract
extends BaseDraggableWindow
class_name ReadingWindow
## A window with a lot to read, like the guide. It opens as large as the view allows, and its edges can be dragged.

const OPENING_EDGE_MARGIN: float = 48.0

var _opening_applied: bool = false


## The smallest size the user can drag to, for an interface size of 100 %.
@abstract func _least_reading_size() -> Vector2


## The size to open with in a view of size [param room]. Both are for an interface size of 100 %.
@abstract func _opening_size_in(room: Vector2) -> Vector2


## [param preferred], or [param share] of the view when that is more. Never above [param most] or outside the view.
static func opening_size(room: Vector2, preferred: Vector2, most: Vector2, share: Vector2 = Vector2.ZERO) -> Vector2:
	if room.x <= 0.0 or room.y <= 0.0:
		return preferred
	return preferred.max(room * share).min(most).min((room - Vector2.ONE * OPENING_EDGE_MARGIN).max(Vector2.ONE)).min(room)


func _add_resize_edges() -> void:
	ResizeEdges.add_to(self, _window_panel).dragged.connect(func(start: Vector2, delta: Vector2, edge: String) -> void:
		_apply_window_size(ResizeEdges.size_after(start, delta, edge, _least_reading_size(), get_viewport().get_visible_rect().size)))


## Keep the size the user chose. The base window would otherwise collapse it.
func _delay_shrink_window() -> void:
	if _chosen_size.x <= 0.0 or _chosen_size.y <= 0.0:
		_apply_opening_size()
	else:
		_apply_window_size(_chosen_size)


## A later drag replaces it.
func _apply_opening_size() -> void:
	if _opening_applied:
		return
	var room: Vector2 = BV.WM.opening_room().size / BV.UI.theming.loaded_theme_scale
	if room.x <= 0.0 or room.y <= 0.0:
		return
	_apply_window_size(_opening_size_in(room) * BV.UI.theming.loaded_theme_scale)
	_opening_applied = true


func _apply_window_size(new_size: Vector2) -> void:
	_chosen_size = new_size
	custom_minimum_size = (_least_reading_size() * BV.UI.theming.loaded_theme_scale).min(new_size)
	size = new_size
