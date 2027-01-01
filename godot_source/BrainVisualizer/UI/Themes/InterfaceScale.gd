extends RefCounted
class_name InterfaceScale
## Picks the interface scale. The system's own scale setting decides (Windows display scale, a Retina screen, the
## browser's pixel ratio), as in other desktop programs. Resolution only matters when the window has too little room.

## Below this much room, in system-scaled pixels, the desktop interface shrinks.
const DESKTOP_ROOM := Vector2(1240, 600)
## A web panel up to this size shrinks: it sits beside other panels in a page.
const WEB_ROOM := Vector2(1600, 900)
## Narrower than this the web layout is a single column with room for full-size text.
const WEB_COLUMN: float = 480.0
const WEB_SHRINK: float = 0.75
const DESKTOP_SHRINK: float = 0.85
## Only for a window with too little room: text of 10 pixels. At 8 nobody can read the properties.
const TIGHT_SCALE: float = 0.625
## The sizes in the theme are made for a page seen from further away. On a desktop this gives text the size other programs use.
const DESKTOP_DENSITY: float = 0.67
## A size has to be this far past a limit before the scale changes, so dragging an edge does not make it flicker.
const MARGIN := Vector2(32, 32)


## How much larger than at 96 dots per inch the system draws things. [param engine_scale] is what Godot reports, which
## on Windows is always 1. [param dpi] is the scale setting there, and a measured size elsewhere.
static func system_scale(platform: String, dpi: int, engine_scale: float) -> float:
	match platform:
		"Windows":
			return maxf(1.0, dpi / 96.0)
		"Linux":
			return maxf(engine_scale, 1.0) if engine_scale > 1.0 or dpi < 144 else snappedf(dpi / 96.0, 0.25)
	return maxf(1.0, engine_scale)


## 1, or less when [param window_size] has too little room. [param previous] is the last answer, or 0.
static func room_factor(window_size: Vector2, system: float, web: bool, previous: float = 0.0) -> float:
	var room := window_size / system
	var now := _room_factor(room, web)
	if previous > 0.0 and now != previous and (_room_factor(room - MARGIN, web) != now or _room_factor(room + MARGIN, web) != now):
		return previous
	return now


static func _room_factor(room: Vector2, web: bool) -> float:
	if web:
		return WEB_SHRINK if room.x >= WEB_COLUMN and room.x <= WEB_ROOM.x and room.y <= WEB_ROOM.y else 1.0
	return DESKTOP_SHRINK if room.x < DESKTOP_ROOM.x or room.y < DESKTOP_ROOM.y else 1.0


## The interface scale to use when the user has not picked one. [param room] is the answer of [method room_factor].
static func automatic(system: float, room: float, web: bool, available: Array[float]) -> float:
	var steps: Array[float] = available if room < 1.0 else available.filter(func(scale: float) -> bool: return scale != TIGHT_SCALE)
	return nearest(system * room * (1.0 if web else DESKTOP_DENSITY), steps)


## The next available scale above ([param direction] 1) or below (-1) [param current], or [param current] at either end.
## [param available] is sorted, smallest first.
static func next_step(current: float, direction: int, available: Array[float]) -> float:
	var steps: Array[float] = available.duplicate()
	if direction < 0:
		steps.reverse()
	for scale in steps:
		if (scale - current) * direction > 0.0001:
			return scale
	return current


## The available scale nearest to [param wanted]. Between two equally near ones, the larger.
static func nearest(wanted: float, available: Array[float]) -> float:
	var best: float = 1.0
	var distance: float = INF
	for scale in available:
		if absf(scale - wanted) <= distance + 0.0001:
			distance = absf(scale - wanted)
			best = scale
	return best
