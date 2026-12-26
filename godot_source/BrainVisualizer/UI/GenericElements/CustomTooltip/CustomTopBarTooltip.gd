extends StyledTooltip
class_name CustomTopBarTooltip
## Stands below what it is about.

const GAP: float = 14.0
const CARET_WIDTH: float = 20.0


func _default_wrap_width() -> float:
	return 300.0


func _least_width() -> float:
	return 28.0


func _text_alignment() -> HorizontalAlignment:
	return HORIZONTAL_ALIGNMENT_CENTER


func _caret_size() -> Vector2:
	return Vector2(0.0, 11.0)


func _round_corners(style: StyleBoxFlat) -> void:
	style.corner_radius_top_left = 0
	style.corner_radius_top_right = 0


## Points up.
func _draw_caret() -> void:
	var area: Vector2 = _caret.size
	if area.x <= 0.0 or area.y <= 0.0:
		return
	var half: float = minf(CARET_WIDTH * _ui_scale() * 0.5, area.x * 0.5 - 1.0)
	var points := PackedVector2Array([Vector2(area.x * 0.5, 0.0), Vector2(area.x * 0.5 - half, area.y), Vector2(area.x * 0.5 + half, area.y)])
	_caret.draw_colored_polygon(points, BODY_BG_COLOR)
	_caret.draw_line(points[0], points[1], BODY_EDGE_COLOR, 1.0, true)
	_caret.draw_line(points[0], points[2], BODY_EDGE_COLOR, 1.0, true)


func _place_beside(anchor: Rect2, own_size: Vector2, screen: Rect2) -> Vector2:
	return Vector2(_kept_inside(anchor.get_center().x - own_size.x * 0.5, own_size.x, screen.position.x, screen.size.x), anchor.end.y + GAP)
