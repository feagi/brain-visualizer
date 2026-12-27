extends Node
class_name UI_BrainMonitor_LiveConnections
## Makes the connection lines of a 3D view follow live firing.
## - On the root view, draws the connections between circuits that carry firing right now: both ends are firing. They step
##   aside while the pointer or the selection asks for an area's own connections.
## - Tells the renderer which areas fire, so that pulses run only along connections whose source fires.
## - With [member show_chain], draws only the firing chain: connections that carry firing, and with areas selected only those
##   on a way to or from them.

const CHECK_SEC: float = 0.2
## An area counts as firing this long after its last burst, so that lines do not blink.
const HOLD_MSEC: int = 1200
## An area can change circuits without its mappings changing, so the sorted mappings are read again after this long.
const REREAD_MSEC: int = 2000

static var show_chain: bool = false ## The "Firing Chain" switch, for every view

var _scene: UI_BrainMonitor_3DScene = null
var _check_in: float = 0.0
var _live_until: Dictionary = {} # mapping key -> msec
var _firing_until: Dictionary = {} # cortical id -> msec
var _entries_read: Array = []
var _entries_read_until: int = 0
var _connected_ids: Dictionary = {} # every area with a mapping, as a set
var _circuit_links: Array[Dictionary] = [] # the mappings between two circuits


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "LiveConnections"
	_scene = scene


func _process(delta: float) -> void:
	_check_in -= delta
	if _check_in > 0.0:
		return
	_check_in = CHECK_SEC
	var renderer: Node3D = _scene.lines.mapping_curve_renderer()
	if renderer == null:
		return
	renderer.set_selected_ids(_selected_ids())
	var store := UI_BrainMonitor_FiringField.get_store()
	var between_circuits: bool = _scene.circuit_boxes.arranged()
	var asked: bool = show_chain or between_circuits or renderer.visible_mapping_count() > 0
	if store == null or not asked or not _scene.is_visible_in_tree():
		_live_until.clear()
		renderer.set_live_keys({})
		renderer.set_chain_keys({} if show_chain else null)
		renderer.set_firing_ids(null if store == null else {})
		return
	var now: int = Time.get_ticks_msec()
	_read_entries(renderer.entries(), now)
	var fires_now: Dictionary = {} # a set of cortical ids
	var firing: Dictionary = {}
	for id: StringName in _connected_ids:
		if store.firing_now(String(id)) > 0:
			fires_now[id] = true
			_firing_until[id] = now + HOLD_MSEC
		if _firing_until.get(id, 0) > now:
			firing[id] = true
	var live: Dictionary = {}
	if between_circuits and not (fires_now.is_empty() and _live_until.is_empty()):
		for entry: Dictionary in _circuit_links:
			var key: String = entry["key"]
			if fires_now.has(entry["src_id"]) and fires_now.has(entry["dst_id"]):
				_live_until[key] = now + HOLD_MSEC
			if _live_until.get(key, 0) > now:
				live[key] = true
			else:
				_live_until.erase(key)
	renderer.set_firing_ids(firing)
	renderer.set_live_keys(live)
	renderer.set_chain_keys(chain(renderer.entries(), firing, _selected_ids()) if show_chain else null)


## Sorts the mappings once, not at every check: which areas have any, and which mappings link two circuits.
func _read_entries(entries: Array, now: int) -> void:
	if is_same(entries, _entries_read) and now < _entries_read_until:
		return
	_entries_read = entries
	_entries_read_until = now + REREAD_MSEC
	_connected_ids.clear()
	_circuit_links.clear()
	for entry: Dictionary in entries:
		_connected_ids[entry["src_id"]] = true
		_connected_ids[entry["dst_id"]] = true
		if _links_circuits(entry):
			_circuit_links.append(entry)


## Keys of the mappings that carry firing. With [param through] not empty, only those on a way to or from these areas.
## A mapping that only inhibits passes no firing on, and brain power reaches everything, so neither is part of a chain.
static func chain(entries: Array, firing: Dictionary, through: Dictionary) -> Dictionary:
	var carrying: Array = entries.filter(func(entry: Dictionary) -> bool:
		return firing.has(entry["src_id"]) and firing.has(entry["dst_id"]) and not AbstractCorticalArea.is_power_area(entry["src_id"]) \
			and entry["polarities"].any(func(polarity: Dictionary) -> bool: return not polarity["inhibitory"]))
	var keys: Dictionary = {}
	if through.is_empty():
		for entry: Dictionary in carrying:
			keys[entry["key"]] = true
		return keys
	for ends: Array in [["src_id", "dst_id"], ["dst_id", "src_id"]]: # downstream, then upstream
		var next: Dictionary = {}
		for entry: Dictionary in carrying:
			next.get_or_add(entry[ends[0]], []).append(entry)
		var seen: Dictionary = through.duplicate()
		var queue: Array = through.keys()
		while not queue.is_empty():
			for entry: Dictionary in next.get(queue.pop_back(), []):
				keys[entry["key"]] = true
				if not seen.has(entry[ends[1]]):
					seen[entry[ends[1]]] = true
					queue.append(entry[ends[1]])
	return keys


static func _selected_ids() -> Dictionary:
	var ids: Dictionary = {}
	for object in BV.UI.selection_system.get_highlighted():
		if object is AbstractCorticalArea:
			ids[object.cortical_ID] = true
	return ids


## Brain power reaches everything and never rests, so its connections would only be clutter.
static func _links_circuits(entry: Dictionary) -> bool:
	var source: AbstractCorticalArea = entry["source"]
	var destination: AbstractCorticalArea = entry["destination"]
	return source != null and destination != null and source.current_parent_region != destination.current_parent_region \
		and not AbstractCorticalArea.is_power_area(source.cortical_ID)
