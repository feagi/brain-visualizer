extends Node
class_name UI_BrainMonitor_CircuitBoxes
## Shows every circuit of the root view with its insides, each in a space of its own, and keeps those spaces apart.
##
## While a circuit is being moved or placed, all circuits go back to their genome positions without their insides, so
## what is dragged is what is saved.

const Arrangement = preload("res://addons/UI_BrainMonitor/CircuitArrangement.gd")

## A real area goes back into the drawing this long after it was last in use.
const KEEP_MSEC: int = 300

var _scene: UI_BrainMonitor_3DScene = null
var _enabled: bool = true
var _tidy: bool = false
var _placing: int = 0 # open previews of a circuit's position
var _arrange_pending: bool = false
var _keep_until: Dictionary = {} # cortical id -> msec. A new real area needs a moment before the pointer finds it.
const SWAPS_AT_ONCE: int = 20
const MOST_REAL: int = 80 ## More real areas than this in the circuits cost too much to draw
const SWAP_BUDGET_USEC: int = 9000
var _waiting: Dictionary = {} # selected areas still to be swapped in, used as a set
const RETURN_WITHIN_MSEC: int = 3000
var _return_until: Dictionary = {} # selected areas of circuits that are being rebuilt -> msec after which to give up
var _swap_frame: int = -1
var _swaps_this_frame: int = 0
var _swapped: Dictionary = {} # cortical id -> the UI_BrainMonitor_CircuitInside whose area is a real one right now


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "CircuitBoxes"
	_scene = scene


var enabled: bool:
	get: return _enabled
	set(value):
		if value != _enabled:
			_enabled = value
			update()


## Lay the insides of circuits out by signal flow instead of by genome position.
var tidy: bool:
	get: return _tidy
	set(value):
		if value != _tidy:
			_tidy = value
			for region_viz in _region_vizs():
				region_viz.refresh_inside()


func showing() -> bool:
	return _enabled and arranged()


## Do the circuits stand in rows? They do with and without their contents.
func arranged() -> bool:
	return _placing == 0 and _scene._monitor_is_root_scene()


## Call after a circuit was added to the view or removed from it.
func update() -> void:
	for region_viz in _region_vizs():
		if not region_viz.circuit_box_changed.is_connected(request_arrange):
			region_viz.circuit_box_changed.connect(request_arrange)
		if not region_viz.representing_region.coordinates_3D_updated.is_connected(_on_circuit_moved):
			region_viz.representing_region.coordinates_3D_updated.connect(_on_circuit_moved)
		region_viz.set_inside_shown(showing())
	request_arrange()


## Circuits the user moved here stay where they were dropped.
var held := UI_BrainMonitor_HeldPlaces.new("rows")


var _scale: float = 1.0
var _heights: Dictionary = {} # circuit id -> the height its place in the rows goes by


## Between two circuits that stand next to each other.
func gap() -> float:
	return Arrangement.GAP * _scale


## Also by an undo, or by another program: nothing else may tell this view about it.
func _on_circuit_moved(_to: Vector3i) -> void:
	request_arrange()


func request_arrange() -> void:
	if not _arrange_pending:
		_arrange_pending = true
		_arrange.call_deferred()


var _view_before: Transform3D ## the camera before circuits went to their true positions
var _view_during: Transform3D


func _region_vizs() -> Array[UI_BrainMonitor_BrainRegion3D]:
	var found: Array[UI_BrainMonitor_BrainRegion3D] = []
	for region_viz in _scene._brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and not region_viz.is_queued_for_deletion():
			found.append(region_viz)
	return found


func _arrange() -> void:
	_arrange_pending = false
	if not is_inside_tree():
		return
	var circuits := _region_vizs()
	circuits.sort_custom(func(a: UI_BrainMonitor_BrainRegion3D, b: UI_BrainMonitor_BrainRegion3D) -> bool: # equal ones always get the same place
		return String(a.representing_region.region_ID) < String(b.representing_region.region_ID))
	if not arranged():
		for circuit in circuits:
			if _scene._monitor_is_root_scene(): # elsewhere the compact view places them
				circuit.set_display_offset(Vector3i.ZERO)
		_scene.framing.on_circuits_arranged()
		return
	var boxes: Array[AABB] = []
	var genome_x: Array[float] = []
	for circuit in circuits:
		boxes.append(circuit.circuit_box())
		var at: Vector3i = circuit.representing_region.coordinates_3D
		genome_x.append(float(held.place_of(circuit.representing_region.region_ID, at).get("home", at).x)) # a moved circuit leaves its place open
	var front: AABB = _scene.scene_bounds.root_io_world_aabb(true, not _scene.io_plates.unused_io_stands_beside_circuits())
	var floor_y: float = roundf(front.position.y)
	_scale = Arrangement.scale_for(boxes, front)
	var ids: Array[StringName] = []
	for circuit in circuits:
		ids.append(circuit.representing_region.region_ID)
	var places: Array[Vector3] = Arrangement.arrange(boxes, genome_x, front, floor_y, _scale, Arrangement.lasting_heights(boxes, ids, _heights))
	var in_row: Array[Vector3i] = []
	var shifts: Array[Vector3i] = []
	var drawn: Array[AABB] = []
	for index in circuits.size():
		var home: Vector3i = circuits[index].representing_region.coordinates_3D
		var place: Vector3 = places[index]
		in_row.append(Vector3i(roundi(place.x), roundi(place.y), roundi(-place.z)) - home)
		shifts.append(held.place_of(circuits[index].representing_region.region_ID, home).get("shift", in_row[index]))
		var at: Vector3i = home + shifts[index]
		drawn.append(AABB(boxes[index].position + Vector3(at.x, at.y, -at.z), boxes[index].size))
	for index in circuits.size():
		if shifts[index] != in_row[index] and Arrangement.is_covered(drawn, index, Arrangement.NAME_ROOM * _scale): # it was dropped on another one, or the others have changed since
			var with_front: Array[AABB] = drawn.duplicate()
			with_front.append(front)
			var way := Arrangement.way_to_free_place(with_front, index, Arrangement.NAME_ROOM * _scale)
			if way == Vector3.INF:
				shifts[index] = in_row[index]
			else:
				shifts[index] += Vector3i(roundi(way.x), roundi(way.y), roundi(-way.z))
				drawn[index].position += way
		circuits[index].set_display_offset(shifts[index])
	_place_swapped()
	if _scene.io_plates.unused_io_stands_beside_circuits():
		_scene.io_plates.place_unassigned_pair_by_core_plate()
	_scene.framing.on_circuits_arranged()


## A circuit is being placed or moved: show true positions until [param preview] is gone. The camera moves along with
## [param circuit] so it stays where it was on screen.
func show_true_positions_during(preview: Node, circuit: UI_BrainMonitor_BrainRegion3D) -> void:
	if not _scene._monitor_is_root_scene() or not _enabled:
		return
	_placing += 1
	var camera: Camera3D = _scene.get_pancake_camera()
	if _placing == 1:
		_view_before = camera.global_transform
		_move_camera_with(circuit)
		_view_during = camera.global_transform
	preview.tree_exited.connect(func() -> void:
		_placing -= 1
		if _placing == 0 and is_instance_valid(_scene) and _scene.is_inside_tree():
			var untouched: bool = camera.global_transform.is_equal_approx(_view_during)
			_move_camera_with(circuit)
			if untouched: # everything is back in its row, so the view from before fits again
				camera.global_transform = _view_before
			_scene.framing.keep_in_frame(), CONNECT_ONE_SHOT)


func _move_camera_with(circuit: UI_BrainMonitor_BrainRegion3D) -> void:
	var before: Vector3 = circuit.global_position if circuit != null and is_instance_valid(circuit) else Vector3.INF
	for region_viz in _region_vizs():
		region_viz.set_inside_shown(showing())
	_arrange()
	if before != Vector3.INF and is_instance_valid(circuit):
		_scene.framing.shift_camera(circuit.global_position - before)
		if _placing > 0 and not _scene.framing.is_in_view(circuit.circuit_box().get_center() + circuit.global_position):
			_scene.framing.focus_on_brain_region(circuit.representing_region) # its insides filled the view, its plates are elsewhere


#region Areas inside a circuit

## The circuit inside that draws this area, or null.
func inside_of(cortical_id: StringName) -> UI_BrainMonitor_CircuitInside:
	if not showing():
		return null
	for region_viz in _region_vizs():
		var inside: UI_BrainMonitor_CircuitInside = region_viz.inside()
		if inside != null and inside.has_area(cortical_id):
			return inside
	return null


## Everything drawn as part of a circuit's inside.
func insides() -> Array[UI_BrainMonitor_CircuitInside]:
	var found: Array[UI_BrainMonitor_CircuitInside] = []
	if showing():
		for region_viz in _region_vizs():
			if region_viz.inside() != null:
				found.append(region_viz.inside())
	return found


## Puts a real, fully working area in the place of one that is only drawn.
func swap_in(inside: UI_BrainMonitor_CircuitInside, area: AbstractCorticalArea) -> void:
	if inside == null or area == null or _swapped.has(area.cortical_ID) or _scene.has_cortical_area_visualization(area.cortical_ID):
		return
	var viz: UI_BrainMonitor_CorticalArea = _scene.add_inside_cortical_area(area, inside)
	if viz == null:
		return
	_swapped[area.cortical_ID] = inside
	_keep_until[area.cortical_ID] = Time.get_ticks_msec() + KEEP_MSEC
	inside.set_swapped(area.cortical_ID, true)
	inside.place(viz)
	for changed: Signal in [area.dimensions_3D_updated, area.coordinates_3D_updated]:
		if not changed.is_connected(_place_swapped_again):
			changed.connect(_place_swapped_again.unbind(1), CONNECT_DEFERRED)


## The circuit draws the areas of a very big selection itself, white like any selected area.
func show_selection_of(cortical_id: StringName) -> void:
	var inside: UI_BrainMonitor_CircuitInside = inside_of(cortical_id)
	if inside != null:
		inside.redraw_area(cortical_id)


## For a selection. The first ones at once, the rest of a big one over the next frames, so that BV does not stand still.
func swap_in_selected(cortical_id: StringName) -> void:
	if _swapped.size() + _waiting.size() >= MOST_REAL:
		return # drawn as selected by its circuit, see show_selection_of
	var frame: int = Engine.get_process_frames()
	if frame != _swap_frame:
		_swap_frame = frame
		_swaps_this_frame = 0
	_swaps_this_frame += 1
	if _swaps_this_frame <= SWAPS_AT_ONCE:
		swap_in_by_id(cortical_id)
	else:
		_waiting[cortical_id] = true


func _swap_in_waiting() -> void:
	var until: int = Time.get_ticks_usec() + SWAP_BUDGET_USEC
	for cortical_id: StringName in _waiting.keys():
		_waiting.erase(cortical_id)
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id)
		if area != null and area.UI_is_highlighted:
			swap_in_by_id(cortical_id)
		if Time.get_ticks_usec() > until:
			return


func swap_in_by_id(cortical_id: StringName) -> void:
	var inside: UI_BrainMonitor_CircuitInside = inside_of(cortical_id)
	if inside != null:
		swap_in(inside, FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id))


## Before a circuit is rebuilt or removed: its real areas go, and it draws them itself again.
func swap_out_all(inside: UI_BrainMonitor_CircuitInside) -> void:
	for cortical_id in _swapped.keys():
		if _swapped[cortical_id] == inside:
			_swap_out(cortical_id)
			_return_until[cortical_id] = Time.get_ticks_msec() + RETURN_WITHIN_MSEC


## A rebuilt circuit gets its selected areas back, or they would lose their name and their neurons could not be picked.
func _swap_in_returning() -> void:
	for cortical_id: StringName in _return_until.keys():
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id)
		if area == null or not area.UI_is_highlighted or Time.get_ticks_msec() > _return_until[cortical_id]:
			_return_until.erase(cortical_id)
		elif _scene.has_cortical_area_visualization(cortical_id):
			_return_until.erase(cortical_id)
		elif inside_of(cortical_id) != null:
			_return_until.erase(cortical_id)
			_waiting[cortical_id] = true


func _swap_out(cortical_id: StringName) -> void:
	var inside: Variant = _swapped[cortical_id]
	_swapped.erase(cortical_id)
	_keep_until.erase(cortical_id)
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(cortical_id)
	if viz != null and is_instance_valid(inside) and viz.get_parent() == inside:
		_scene.release_external_io_visualization(viz, false)
	if is_instance_valid(inside):
		inside.set_swapped(cortical_id, false)


## Is [param viz] an area inside a circuit that is a real one right now?
func is_swapped_in(viz: UI_BrainMonitor_CorticalArea) -> bool:
	return _swapped.has(viz.cortical_area.cortical_ID)


## A changed area puts itself at its genome position. In a circuit it stands somewhere else.
func _place_swapped_again() -> void:
	_place_swapped()


func _place_swapped() -> void:
	for cortical_id in _swapped:
		var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(cortical_id)
		if viz != null and is_instance_valid(_swapped[cortical_id]):
			_swapped[cortical_id].place(viz)


func _process(_delta: float) -> void:
	if not _return_until.is_empty() and showing():
		_swap_in_returning()
	if not _waiting.is_empty() and _scene.is_visible_in_tree():
		_swap_in_waiting()
	for cortical_id in _swapped.keys():
		var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(cortical_id)
		var inside: Variant = _swapped[cortical_id]
		if viz == null or not is_instance_valid(inside) or not inside.has_area(cortical_id):
			_swap_out(cortical_id)
			_return_until[cortical_id] = Time.get_ticks_msec() + RETURN_WITHIN_MSEC
		elif _scene.is_area_in_use(viz):
			_keep_until[cortical_id] = Time.get_ticks_msec() + KEEP_MSEC
		elif Time.get_ticks_msec() > _keep_until[cortical_id]:
			_swap_out(cortical_id)

#endregion
