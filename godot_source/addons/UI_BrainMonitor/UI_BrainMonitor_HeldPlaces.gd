extends RefCounted
class_name UI_BrainMonitor_HeldPlaces
## Where the user put things by hand. A view that sets its contents out itself keeps these where they were dropped.
## Display only. A place is forgotten when something else than the user's own move, undo or redo changes the position.

const SECTION := "held_places"
const MOST := 500

var _view: String
var _held: Dictionary = {} # id -> {home, shift, known}: where it came from, how far from its genome position it is drawn


func _init(view: String) -> void:
	_view = view
	_held = UserLayout.read(SECTION, _view, {}).duplicate(true)


## Call before the genome position changes from [param now] to [param to].
func hold(id: StringName, now: Vector3i, to: Vector3i, shift: Vector3i) -> void:
	var entry: Dictionary = _held.get(String(id), {})
	if entry.is_empty() or entry["shift"] != shift or now not in entry["known"]:
		entry = {"home": now, "shift": shift, "known": [now]}
	if to not in entry["known"]:
		entry["known"].append(to)
	_held.erase(String(id))
	_held[String(id)] = entry
	while _held.size() > MOST:
		_held.erase(_held.keys()[0])
	UserLayout.write(SECTION, _view, _held.duplicate(true))


## {home, shift} of something that stands where the user put it, else empty.
func place_of(id: StringName, at: Vector3i) -> Dictionary:
	var entry: Dictionary = _held.get(String(id), {})
	return entry if not entry.is_empty() and at in entry["known"] else {}
