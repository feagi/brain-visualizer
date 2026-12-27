extends RefCounted
class_name UI_BrainMonitor_HeldPlaces
## Where the user put things by hand. A view that sets its contents out itself keeps these where they were dropped.
## Display only. A place is forgotten when something else than the user's own move, undo or redo changes the position.

const SECTION := "held_places"
const MOST := 2000

var _view: String
var _held: Dictionary = {} # id -> {home, shift, known}: where it came from, how far from its genome position it is drawn


func _init(view: String) -> void:
	_view = view
	_held = UserLayout.read(SECTION, _view, {}).duplicate(true)


## Call after [method hold] and [method settle], once for all that moved: it writes the file.
## Other open views keep places of their own under the same name.
func save() -> void:
	var all: Dictionary = UserLayout.read(SECTION, _view, {}).duplicate(true)
	for id: String in _held: # the newest last
		all.erase(id)
		all[id] = _held[id].duplicate(true)
	while all.size() > MOST:
		all.erase(all.keys()[0])
	UserLayout.write(SECTION, _view, all)


## An entry that lacks [param part] cannot be drawn in the right place any more.
func drop_without(part: String) -> void:
	for id: String in _held.keys():
		if not _held[id].has(part):
			_held.erase(id)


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


## The genome gets the picture as it is: what was moved by hand stands at [param to] from now on, and left its old gap at
## [param home]. After an undo it is as it was before.
func settle(id: StringName, to: Vector3i, home: Vector3i) -> void:
	var before: Dictionary = _held.get(String(id), {})
	before.erase("before")
	_held[String(id)] = {"home": home, "shift": Vector3i.ZERO, "around": Vector3.ZERO, "known": [to], "before": before}


## {home, shift}, and what the view adds, of something that stands where the user put it, else empty.
func place_of(id: StringName, at: Vector3i) -> Dictionary:
	var entry: Dictionary = _held.get(String(id), {})
	if entry.has("before") and at not in entry["known"]:
		entry = entry["before"]
	return entry if not entry.is_empty() and at in entry["known"] else {}
