extends RefCounted
## Finds room for one more box without moving the others.


## The position nearest below [param wanted] where a box of [param size] keeps [param gap] to every rect in [param taken].
static func find(wanted: Vector2, size: Vector2, taken: Array[Rect2], gap: float) -> Vector2:
	var spot := wanted
	var in_the_way: Array[Rect2] = taken.filter(func(rect: Rect2) -> bool:
		return rect.position.x < wanted.x + size.x + gap and rect.end.x + gap > wanted.x
	)
	in_the_way.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y)
	for rect in in_the_way: # top to bottom, so one pass is enough
		if rect.position.y < spot.y + size.y + gap and rect.end.y + gap > spot.y:
			spot.y = rect.end.y + gap
	return spot
