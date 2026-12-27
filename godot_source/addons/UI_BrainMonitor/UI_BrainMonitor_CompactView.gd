extends Node
class_name UI_BrainMonitor_CompactView
## Keeps the areas of a view together when the genome has some of them far away or high up. Display only: no position in
## the genome changes, and while something is being moved or placed, everything stands where the genome has it.

const CircuitCompact = preload("res://addons/UI_BrainMonitor/CircuitCompact.gd")

var _scene: UI_BrainMonitor_3DScene = null
var _placing: int = 0 # open previews
var _pending: bool = false
var _built_from: Array = []
var _built_with_plates: Vector3 = Vector3.ZERO # size of what stands beside a circuit's own areas
var _to_packed: Dictionary = {} # cortical id -> from where the area is drawn to where it is with the gaps closed
var _since_held: Dictionary = {} # id of what the user moved -> how much further its surroundings are moved than they were then
var _put_all_back: bool = false # a genome change has put areas at their genome position


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "CompactView"
	_scene = scene
	held.drop_without("around")


var enabled: bool = true:
	set(value):
		if value != enabled:
			enabled = value
			request()


## What the user moved here stays where it was dropped.
var held := UI_BrainMonitor_HeldPlaces.new("gaps")


## How far from its genome position an area is drawn, in FEAGI coordinates.
func shift_of(area: AbstractCorticalArea) -> Vector3i:
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(area.cortical_ID)
	return viz.get_meta(&"compact_at", area.coordinates_3D) - area.coordinates_3D if _is_free(viz) else Vector3i.ZERO


## Call before the user's own move changes these genome positions (area to position).
func hold_moves(moves: Dictionary) -> void:
	if _placing > 0 or not enabled:
		return
	for viz in free_areas():
		var area: AbstractCorticalArea = viz.cortical_area
		if moves.has(area):
			held.hold(area.cortical_ID, area.coordinates_3D, moves[area], viz.get_meta(&"compact_at", area.coordinates_3D) - area.coordinates_3D)
	held.save()


## Call before a position that was typed changes. Its preview has opened the gaps, so the distance is the one from before that.
func hold_typed_move(area: AbstractCorticalArea, to: Vector3i) -> void:
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(area.cortical_ID)
	if not enabled or not _is_free(viz):
		return
	var shift: Vector3i = viz.get_meta(&"compact_at", area.coordinates_3D) - area.coordinates_3D
	held.hold(area.cortical_ID, area.coordinates_3D, to, shift + _to_feagi(to_packed(area.cortical_ID)))
	held.save()


## Call before [param moves] (object to position), which are [method shown_positions], go to the genome.
func settle(moves: Dictionary) -> void:
	var shown: Array[GenomeObject] = []
	for viz in free_areas():
		shown.append(viz.cortical_area)
	if _places_circuits():
		for circuit in _scene.circuit_boxes._region_vizs():
			shown.append(circuit.representing_region)
	for object in shown: # also what stays where it is: its surroundings move
		var id: StringName = object.cortical_ID if object is AbstractCorticalArea else object.region_ID
		var place: Dictionary = held.place_of(id, object.coordinates_3D)
		if not place.is_empty():
			held.settle(id, moves.get(object, object.coordinates_3D), place["home"] + _to_feagi(place.get("around", Vector3.ZERO) + _since_held.get(id, Vector3.ZERO)))
	held.save()


func request() -> void:
	if not _pending:
		_pending = true
		apply.call_deferred()


## Areas that stand at their genome position. The others are placed by a plate or a row. Brain Power too stays where it is:
## its plate and the unused inputs and outputs stand beside it, so moving it would move them, and them it, without end.
func free_areas() -> Array[UI_BrainMonitor_CorticalArea]:
	var free: Array[UI_BrainMonitor_CorticalArea] = []
	for viz in _scene._all_cortical_visualizations():
		if _is_free(viz):
			free.append(viz)
	return free


func _is_free(viz: UI_BrainMonitor_CorticalArea) -> bool:
	return viz != null and is_instance_valid(viz) and not viz.is_output_twin and not AbstractCorticalArea.is_power_area(viz.cortical_area.cortical_ID) \
			and viz.cortical_area.coordinates_3D_updated.is_connected(viz.set_new_position)


## Genome positions that would match what is shown now: area or circuit to position. Empty when they match already.
func shown_positions() -> Dictionary[GenomeObject, Vector3i]:
	var moves: Dictionary[GenomeObject, Vector3i] = {}
	if _placing > 0 or not enabled:
		return moves
	for viz in free_areas():
		var area: AbstractCorticalArea = viz.cortical_area
		var shown: Vector3i = viz.get_meta(&"compact_at", area.coordinates_3D)
		if shown != area.coordinates_3D and not AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID):
			moves[area] = shown
	if _places_circuits():
		for circuit in _scene.circuit_boxes._region_vizs():
			if circuit.display_offset() != Vector3i.ZERO:
				moves[circuit.representing_region] = circuit.representing_region.coordinates_3D + circuit.display_offset()
	return moves


## On the root view the circuits have places of their own.
func _places_circuits() -> bool:
	return not _scene._monitor_is_root_scene()


func apply(_what: Variant = null) -> void:
	_pending = false
	if not is_inside_tree() or _scene._isolated_cortical_area != null:
		return
	var areas := free_areas()
	var circuits: Array[UI_BrainMonitor_BrainRegion3D] = []
	var boxes: Array[AABB] = []
	var stay: Array[Dictionary] = [] # the place of what the user moved, empty for the others
	for viz in areas:
		var area: AbstractCorticalArea = viz.cortical_area
		for changed in [area.coordinates_3D_updated, area.dimensions_3D_updated]:
			if not changed.is_connected(_on_changed):
				changed.connect(_on_changed)
		var place: Dictionary = held.place_of(area.cortical_ID, area.coordinates_3D)
		stay.append(place)
		boxes.append(UI_BrainMonitor_CircuitInside.own_box(Vector3(place.get("home", area.coordinates_3D)), Vector3(area.dimensions_3D)))
	if _places_circuits():
		for circuit in _scene.circuit_boxes._region_vizs():
			if not circuit.circuit_box_changed.is_connected(request): # also when it has no size yet
				circuit.circuit_box_changed.connect(request)
			if not circuit.representing_region.coordinates_3D_updated.is_connected(_on_changed): # its box can keep its size
				circuit.representing_region.coordinates_3D_updated.connect(_on_changed)
			var box: AABB = circuit.get_circuit_base_world_aabb()
			if box.size != Vector3.ZERO:
				var offset: Vector3i = circuit.display_offset()
				box.position -= Vector3(offset.x, offset.y, -offset.z)
				var at: Vector3i = circuit.representing_region.coordinates_3D
				var place: Dictionary = held.place_of(circuit.representing_region.region_ID, at)
				var moved: Vector3i = at - place.get("home", at)
				box.position -= Vector3(moved.x, moved.y, -moved.z)
				stay.append(place)
				circuits.append(circuit)
				boxes.append(box)
		if _placing == 0:
			_scene.io_plates.place_external_plates(boxes)
	var fixed_box: AABB = _scene.scene_bounds.fixed_world_aabb(false)
	if fixed_box.size != Vector3.ZERO:
		boxes.append(fixed_box)
	var signature: Array = [_placing, enabled, areas, circuits, boxes, stay.map(func(place: Dictionary) -> Variant: return place.get("shift"))]
	if signature == _built_from and not _put_all_back:
		return
	_built_from = signature
	var plates_changed: bool = _built_with_plates != fixed_box.size and _placing == 0
	_built_with_plates = fixed_box.size
	var moved_by: Array[Vector3i] = []
	var by: Array[Vector3] = []
	by.resize(boxes.size())
	var packed: Array[Vector3] = CircuitCompact.shifts(boxes, boxes.size() - 1 if fixed_box.size != Vector3.ZERO else -1)
	var learned := false
	for index in stay.size():
		if not stay[index].is_empty():
			var around: Vector3 = packed[index]
			learned = learned or not stay[index].has("around")
			packed[index] = held_shift(stay[index], around)
			var id: StringName = areas[index].cortical_area.cortical_ID if index < areas.size() else circuits[index - areas.size()].representing_region.region_ID
			_since_held[id] = around - stay[index]["around"]
	if learned:
		held.save()
	if _placing == 0 and enabled:
		by = packed
	_to_packed.clear()
	for index in areas.size():
		_to_packed[areas[index].cortical_area.cortical_ID] = (packed[index] - by[index]).round()
		var to: Vector3i = areas[index].cortical_area.coordinates_3D + _to_feagi(by[index])
		if _put_all_back or areas[index].get_meta(&"compact_at", areas[index].cortical_area.coordinates_3D) != to:
			moved_by.append(to - areas[index].get_meta(&"compact_at", areas[index].cortical_area.coordinates_3D))
			areas[index].set_new_position(to)
			areas[index].set_meta(&"compact_at", to)
	_put_all_back = false
	for index in circuits.size():
		circuits[index].set_display_offset(_to_feagi(by[areas.size() + index]))
	_scene.framing.on_view_compacted()
	if plates_changed and _places_circuits():
		var by_most: Vector3i = most_common(moved_by) if moved_by.size() * 2 > areas.size() else Vector3i.ZERO
		_scene.framing.on_plates_changed(Vector3(by_most.x, by_most.y, -by_most.z))


## What the user moved keeps its distance to what it stood beside, also when that is drawn elsewhere later: with a plate that came,
## or areas that went. [param around]: how far its surroundings are moved now.
static func held_shift(place: Dictionary, around: Vector3) -> Vector3:
	if not place.has("around"):
		place["around"] = around
	var shift: Vector3i = place["shift"]
	return Vector3(shift.x, shift.y, -shift.z) + around - place["around"]


static func most_common(moves: Array[Vector3i]) -> Vector3i:
	var counts: Dictionary = {}
	var best := Vector3i.ZERO
	for move in moves:
		counts[move] = int(counts.get(move, 0)) + 1
		if counts[move] > int(counts.get(best, 0)):
			best = move
	return best


## From where an area is drawn to where it is with the gaps closed. Circuits on the root view keep to the latter, so that they
## stay where they are when this view is switched.
func to_packed(cortical_id: StringName) -> Vector3:
	return _to_packed.get(cortical_id, Vector3.ZERO)


func _on_changed(_what: Variant = null) -> void:
	_put_all_back = true
	request()


static func _to_feagi(by: Vector3) -> Vector3i:
	return Vector3i(roundi(by.x), roundi(by.y), roundi(-by.z))


## Shows genome positions until [param preview] is gone. The camera follows [param area], so it stays where it was on screen.
func show_true_positions_during(preview: Node, area: AbstractCorticalArea) -> void:
	_placing += 1
	if _placing == 1:
		_apply_following(area)
	preview.tree_exited.connect(func() -> void:
		_placing -= 1
		if _placing == 0 and is_inside_tree() and is_instance_valid(_scene):
			_apply_following(area), CONNECT_ONE_SHOT)


func _apply_following(area: AbstractCorticalArea) -> void:
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(area.cortical_ID) if area != null else null
	var follows: bool = viz != null and is_instance_valid(viz) and viz in free_areas()
	var before: Vector3 = viz.get_volume_world_aabb().get_center() if follows else Vector3.ZERO
	apply()
	if follows:
		_scene.framing.shift_camera(viz.get_volume_world_aabb().get_center() - before)
