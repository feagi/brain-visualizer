extends StyledTooltip
class_name CustomSideCaretTooltip
## Stands to the right of what it is about, so that it does not cover a menu below. Left of it when there is no room.

const GAP: float = 10.0


func _default_wrap_width() -> float:
	return 280.0


func _least_width() -> float:
	return 40.0


func _text_alignment() -> HorizontalAlignment:
	return HORIZONTAL_ALIGNMENT_LEFT


func _caret_size() -> Vector2:
	return Vector2(12.0, 0.0)


func _round_corners(style: StyleBoxFlat) -> void:
	style.corner_radius_top_left = 0
	style.corner_radius_bottom_left = 0


## Points left.
func _draw_caret() -> void:
	var area: Vector2 = _caret.size
	if area.x <= 0.0 or area.y <= 0.0:
		return
	var points := PackedVector2Array([Vector2(0.0, area.y * 0.5), Vector2(area.x, area.y * 0.22), Vector2(area.x, area.y * 0.78)])
	_caret.draw_colored_polygon(points, BODY_BG_COLOR)
	_caret.draw_line(points[0], points[1], BODY_EDGE_COLOR, 1.0, true)
	_caret.draw_line(points[0], points[2], BODY_EDGE_COLOR, 1.0, true)
	_caret.draw_line(points[1], points[2], BODY_EDGE_COLOR, 1.0, true)


func _place_beside(anchor: Rect2, own_size: Vector2, screen: Rect2) -> Vector2:
	var gap: float = GAP * _ui_scale()
	var x: float = anchor.end.x + gap
	if x + own_size.x > screen.end.x - SCREEN_MARGIN:
		x = anchor.position.x - own_size.x - gap
	return Vector2(
		_kept_inside(x, own_size.x, screen.position.x, screen.size.x),
		_kept_inside(anchor.get_center().y - own_size.y * 0.5, own_size.y, screen.position.y, screen.size.y))
