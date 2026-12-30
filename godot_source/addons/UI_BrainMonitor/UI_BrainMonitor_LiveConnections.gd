extends Node
class_name UI_BrainMonitor_LiveConnections
## Makes the connection lines of a 3D view follow live firing.
## - Draws the connections that carry firing: both ends fired lately. On the root view those between circuits, in the view of a
##   circuit all that are in it. They turn quiet while the pointer or the selection asks for an area's own connections.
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
var _entries_read: Array = []
var _entries_read_until: int = 0
var _connected_ids: Dictionary = {} # every area with a mapping, as a set
## Brain power never rests. Its connections are shown while there are only a few: with more they would be nothing but clutter.
const POWER_LINES: int = 6

var _shown_links: Array[Dictionary] = [] # the mappings that are drawn while they carry firing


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
	var shows_links: bool = _scene.circuit_boxes.arranged() or not _scene._monitor_is_root_scene()
	var asked: bool = show_chain or shows_links or renderer.visible_mapping_count() > 0
	if store == null or not asked or not _scene.is_visible_in_tree():
		renderer.set_live_keys({})
		renderer.set_chain_keys({} if show_chain else null)
		renderer.set_firing_ids(null if store == null else {})
		return
	var now: int = Time.get_ticks_msec()
	_read_entries(renderer.entries(), now)
	var sink: FEAGIVisualizationSink = FeagiCore.network.visualization_sink
	var firing: Dictionary = {} # a set of cortical ids
	for id: StringName in _connected_ids:
		if now - sink.last_fired_ms(id) < HOLD_MSEC:
			firing[id] = true
	var live: Dictionary = {}
	if shows_links and not firing.is_empty():
		for entry: Dictionary in _shown_links: # the ends seldom fire in the same burst: the signal needs one to arrive
			if firing.has(entry["src_id"]) and firing.has(entry["dst_id"]):
				live[entry["key"]] = true
	renderer.set_firing_ids(firing)
	renderer.set_live_keys(live)
	renderer.set_chain_keys(chain(renderer.entries(), firing, _selected_ids()) if show_chain else null)


## Sorts the mappings once, not at every check: which areas have any, and which mappings this view shows live.
func _read_entries(entries: Array, now: int) -> void:
	if is_same(entries, _entries_read) and now < _entries_read_until:
		return
	_entries_read = entries
	_entries_read_until = now + REREAD_MSEC
	_connected_ids.clear()
	_shown_links.clear()
	var from_power: Array[Dictionary] = []
	var is_root: bool = _scene._monitor_is_root_scene()
	for entry: Dictionary in entries:
		_connected_ids[entry["src_id"]] = true
		_connected_ids[entry["dst_id"]] = true
		if _links_circuits(entry) if is_root else _is_in_view(entry):
			(from_power if AbstractCorticalArea.is_power_area(entry["src_id"]) else _shown_links).append(entry)
	if from_power.size() <= POWER_LINES:
		_shown_links.append_array(from_power)


## Keys of the mappings that carry firing. With [param through] not empty, only those on a way to or from these areas.
## A mapping that only inhibits passes no firing on, and brain power that feeds more than [constant POWER_LINES] areas
## would cover the rest, so neither is part of a chain.
static func chain(entries: Array, firing: Dictionary, through: Dictionary) -> Dictionary:
	var from_power: int = entries.filter(func(entry: Dictionary) -> bool: return AbstractCorticalArea.is_power_area(entry["src_id"])).size()
	var carrying: Array = entries.filter(func(entry: Dictionary) -> bool:
		return firing.has(entry["src_id"]) and firing.has(entry["dst_id"]) and (from_power <= POWER_LINES or not AbstractCorticalArea.is_power_area(entry["src_id"])) \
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


## Both ends stand in this view, inside its circuit or on the floor for what is connected from outside.
func _is_in_view(entry: Dictionary) -> bool:
	return _scene.get_cortical_area_visualization(entry["src_id"]) != null and _scene.get_cortical_area_visualization(entry["dst_id"]) != null


## Not hidden in one circuit's box: between circuits, or with both ends outside any, as an input wired straight to an output.
static func _links_circuits(entry: Dictionary) -> bool:
	var source: AbstractCorticalArea = entry["source"]
	var destination: AbstractCorticalArea = entry["destination"]
	if source == null or destination == null:
		return false
	var circuit := source.current_parent_region
	return circuit != destination.current_parent_region or circuit == null or circuit.is_root_region()
