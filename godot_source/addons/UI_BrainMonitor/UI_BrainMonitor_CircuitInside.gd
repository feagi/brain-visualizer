extends Node3D
class_name UI_BrainMonitor_CircuitInside
## What is inside one circuit, shown at the level above it: every area that is not on the circuit's plates, in the layout
## it has inside the circuit without the empty stretches (see CircuitCompact.gd), standing behind the plates.
##
## All areas are drawn together, so a circuit of hundreds costs about as much as one area. An area under the pointer or
## selected is swapped for a real [UI_BrainMonitor_CorticalArea] by the 3D scene, so every tool works on it as usual.
## Nothing here changes a position in the genome.

## Something shown here was moved, resized, added or removed in the genome.
signal genome_changed()

const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")

const SpecialArea = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SpecialArea.gd")
const CircuitCompact = preload("res://addons/UI_BrainMonitor/CircuitCompact.gd")
const TidyLayout = preload("res://addons/UI_BrainMonitor/CircuitTidyLayout.gd")

## Gap between the deepest plate and the first area behind it.
const BEHIND_PLATES: float = 50.0
## Height of the lowest area above the plates.
const ABOVE_PLATES: float = 24.0
## Room left around the areas.
const PADDING: float = 12.0
## Contents this wide or tall get the room above. Smaller ones get less, or a single voxel would stand on a stage.
const FULL_ROOM_SIZE: float = 100.0
## Spacing on the plates of a circuit inside this one. Same as on any circuit's plates.
const NESTED_GAP: float = 8.0
const NESTED_MARGIN: float = 2.0
const NESTED_AREA_LIFT: float = 4.0

const FIRING_CHECK_SEC: float = 0.1
## An area's outline stays lit this long after it last fired, so it does not flicker.
const FIRING_HOLD_MSEC: int = 350 ## Not less than 334: more than three flashes a second can cause seizures

## Space the areas take up, relative to the circuit's front left corner. No size when there is nothing inside.
var bounds: AABB = AABB()

## Lay areas out by signal flow instead of where the genome has them. Display only.
var tidy: bool = false

var _region: BrainRegion = null
var _solid: MultiMeshInstance3D
var _deep: MultiMeshInstance3D
var _memories: Node3D ## One block with a symbol for each memory area
var _memory_blocks: Dictionary = {} # index into _areas -> MeshInstance3D
var _slabs: Node3D
var _anchors: Node3D
var _body: StaticBody3D
var _areas: Array[AbstractCorticalArea] = []
var _boxes: Array[AABB] = []
var _index_by_id: Dictionary = {} # cortical id -> index into the arrays above
var _slots: Array[Vector2i] = [] # x: 1 when in the deep mesh, y: instance in that mesh
var _shape_owners: PackedInt32Array = []
var _firing_anchors: Array[UI_BrainMonitor_FiringAnchor] = []
var _lit_until: PackedInt64Array = []
var _lit: PackedByteArray = []
var _swapped: Dictionary = {} # cortical id -> true while a real area stands in its place
var _built_from: Array = []
var _watched: Array[Signal] = []
var _firing_check_in: float = 0.0


func _init() -> void:
	name = "CircuitInside"
	add_child(UI_BrainMonitor_MoveReporter.new())
	_solid = _make_mesh("Solid", SceneStyle.make_circuit_inside_material(false))
	_deep = _make_mesh("Deep", SceneStyle.make_circuit_inside_material(true))
	_deep.multimesh.mesh = SceneStyle.area_box(true)
	_memories = Node3D.new()
	_memories.name = "Memories"
	add_child(_memories)
	_slabs = Node3D.new()
	_slabs.name = "Slabs"
	add_child(_slabs)
	_anchors = Node3D.new()
	_anchors.name = "FiringAnchors"
	add_child(_anchors)
	_body = StaticBody3D.new()
	_body.name = "Areas"
	add_child(_body)


func _make_mesh(node_name: String, material: ShaderMaterial) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.material_override = material
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	instance.multimesh = mesh
	add_child(instance)
	return instance


## Rebuilds from the genome when anything it shows has changed. [param on_plates] is the set of cortical ids that stand on
## the circuit's plates. Returns true when something was rebuilt.
func refresh(region: BrainRegion, on_plates: Dictionary, plates_width: float, plates_depth: float) -> bool:
	_region = region
	var found: Array = [] # [area, box in the circuit's own layout]
	var slabs: Array = [] # [box, colour]
	for area in region.contained_cortical_areas:
		if not on_plates.has(area.cortical_ID) and not GenomeClassifier.should_hide_area_in_brain_monitor(area):
			found.append([area, _box_of(area, Vector3(area.coordinates_3D))])
	for nested in region.contained_regions:
		_collect_nested(nested, found, slabs)

	if tidy:
		_tidy(region, on_plates, found, slabs, plates_width)
	else:
		var boxes: Array[AABB] = []
		for entry in found:
			boxes.append(entry[1])
		for slab in slabs:
			boxes.append(slab[0])
		var by: Array[Vector3] = CircuitCompact.shifts(boxes)
		for index in found.size():
			found[index][1].position += by[index]
		for index in slabs.size():
			slabs[index][0].position += by[found.size() + index]

	var signature: Array = [plates_width, plates_depth]
	for entry in found:
		signature.append((entry[0] as AbstractCorticalArea).get_instance_id())
		signature.append(entry[1])
	for slab in slabs:
		signature.append(slab)
	if signature == _built_from:
		return false
	_built_from = signature
	_watch(found)

	_clear()
	if found.is_empty() and slabs.is_empty():
		bounds = AABB()
		return true
	var extent: AABB = found[0][1] if not found.is_empty() else slabs[0][0]
	for entry in found:
		extent = extent.merge(entry[1])
	for slab in slabs:
		extent = extent.merge(slab[0])
	var room: float = clampf(maxf(plates_width, extent.get_longest_axis_size()) / FULL_ROOM_SIZE, 0.12, 1.0)
	var shift := Vector3(
		plates_width * 0.5 - extent.get_center().x,
		roundf(ABOVE_PLATES * room) - extent.position.y,
		-(plates_depth + roundf(BEHIND_PLATES * room)) - extent.end.z)
	bounds = AABB(extent.position + shift, extent.size).grow(maxf(PADDING * room, 2.0))

	for slab in slabs:
		_add_slab(AABB(slab[0].position + shift, slab[0].size), slab[1])
	_add_areas(found, shift)
	return true


## Replaces the genome's layout with one that follows the signals. A nested circuit moves as one block.
func _tidy(region: BrainRegion, on_plates: Dictionary, found: Array, slabs: Array, plates_width: float) -> void:
	found.sort_custom(func(a: Array, b: Array) -> bool: return String(a[0].friendly_name).naturalnocasecmp_to(b[0].friendly_name) < 0)
	var block_of: Dictionary = {} # AbstractCorticalArea -> index into blocks
	var blocks: Array[AABB] = []
	var members: Array[Array] = [] # per block, the entries of found and slabs that move with it
	var nested_blocks: Dictionary = {} # BrainRegion -> index
	for entry in found:
		var area: AbstractCorticalArea = entry[0]
		var index: int = blocks.size()
		if area.current_parent_region != region and area.current_parent_region != null:
			index = nested_blocks.get_or_add(area.current_parent_region, index)
		if index == blocks.size():
			blocks.append(entry[1])
			members.append([entry])
		else:
			blocks[index] = blocks[index].merge(entry[1])
			members[index].append(entry)
		block_of[area] = index
	for slab in slabs:
		for index: int in nested_blocks.values():
			if blocks[index].grow(NESTED_MARGIN + 1.0).intersects(slab[0]):
				blocks[index] = blocks[index].merge(slab[0])
				members[index].append(slab)
				break
	var sizes: Array[Vector2] = []
	for block in blocks:
		sizes.append(Vector2(block.size.x, block.size.y))
	var links: Array[Vector2i] = []
	var entries: Array[int] = []
	for area: AbstractCorticalArea in block_of:
		for destination: AbstractCorticalArea in area.efferent_mappings:
			if block_of.has(destination):
				links.append(Vector2i(block_of[area], block_of[destination]))
		for source: AbstractCorticalArea in area.afferent_mappings:
			if on_plates.has(source.cortical_ID) and not entries.has(block_of[area]):
				entries.append(block_of[area])
	var corners: Array[Vector2] = TidyLayout.arrange(sizes, links, entries, plates_width)
	for index in blocks.size():
		var block: AABB = blocks[index]
		var by := Vector3(corners[index].x - block.position.x, corners[index].y - block.position.y, -block.end.z) # fronts in one plane
		for member in members[index]:
			var at: int = 1 if member[0] is AbstractCorticalArea else 0
			member[at] = AABB(member[at].position + by, member[at].size)


static func _is_memory_block(area: AbstractCorticalArea) -> bool:
	return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and not area.is_classifier_sample_memory()


## Where [param area] is drawn when its lowest corner is at [param corner]. A memory is a block around its one voxel.
static func _box_of(area: AbstractCorticalArea, corner: Vector3) -> AABB:
	var box := own_box(corner, Vector3(area.dimensions_3D))
	if not _is_memory_block(area):
		return box
	return AABB(box.get_center() - Vector3.ONE * SpecialArea.BLOCK_SIZE * 0.5, Vector3.ONE * SpecialArea.BLOCK_SIZE)


## A box in Godot's axes from an area's lowest FEAGI corner. FEAGI depth runs away from the viewer.
static func own_box(corner: Vector3, size: Vector3) -> AABB:
	return AABB(Vector3(corner.x, corner.y, -(corner.z + size.z)), size)


## A circuit inside this one shows its plates with their areas, as it does when this circuit is open.
func _collect_nested(region: BrainRegion, found: Array, slabs: Array) -> void:
	var plate_x: float = 0.0
	var origin := Vector3(region.coordinates_3D)
	for side in [[_linked_areas(region, true), SceneStyle.INPUT_COLOR], [_linked_areas(region, false), SceneStyle.OUTPUT_COLOR]]:
		var x: float = plate_x + NESTED_MARGIN
		var depth: float = 1.0
		for area: AbstractCorticalArea in side[0]:
			var size := Vector3(area.dimensions_3D)
			var is_listed: bool = found.any(func(entry: Array) -> bool: return entry[0] == area)
			if not is_listed: # an area that is both stands on the first plate only
				found.append([area, _box_of(area, origin + Vector3(x, NESTED_AREA_LIFT, NESTED_MARGIN))])
			x += size.x + NESTED_GAP
			depth = maxf(depth, size.z)
		if (side[0] as Array).is_empty():
			continue
		var width: float = x - NESTED_GAP + NESTED_MARGIN - plate_x
		slabs.append([own_box(origin + Vector3(plate_x, 0.0, 0.0), Vector3(width, 1.0, depth + NESTED_MARGIN * 2.0)), side[1]])
		plate_x += width + 1.0


static func _linked_areas(region: BrainRegion, inputs: bool) -> Array[AbstractCorticalArea]:
	var linked: Array[AbstractCorticalArea] = []
	for link: ConnectionChainLink in (region.input_open_chain_links if inputs else region.output_open_chain_links):
		var end: Variant = link.destination if inputs else link.source
		if end is AbstractCorticalArea and end not in linked:
			linked.append(end)
	for partial in region.partial_mappings:
		if partial.is_region_input == inputs and partial.internal_target_cortical_area not in linked:
			linked.append(partial.internal_target_cortical_area)
	for area in GenomeClassifier.classifier_plate_input_areas(region) if inputs else GenomeClassifier.classifier_plate_output_areas(region):
		if area not in linked and area.current_parent_region == region:
			linked.append(area)
	return in_plate_order(linked.filter(func(area: AbstractCorticalArea) -> bool: return area != null and not GenomeClassifier.should_hide_area_in_brain_monitor(area)))


## Left to right as in the genome, then by name. FEAGI lists them in another order after each change and each load.
static func in_plate_order(areas: Array[AbstractCorticalArea]) -> Array[AbstractCorticalArea]:
	areas.sort_custom(func(a: AbstractCorticalArea, b: AbstractCorticalArea) -> bool:
		if a == null or b == null:
			return a != null
		if a.coordinates_3D.x != b.coordinates_3D.x:
			return a.coordinates_3D.x < b.coordinates_3D.x
		var by_name: int = String(a.friendly_name).naturalnocasecmp_to(b.friendly_name)
		return by_name < 0 if by_name != 0 else String(a.cortical_ID) < String(b.cortical_ID))
	return areas


## Listens to everything drawn here, and to the circuits that hold it.
func _watch(found: Array) -> void:
	for watched in _watched:
		if is_instance_valid(watched.get_object()) and watched.is_connected(_on_genome_changed): # it may have been deleted
			watched.disconnect(_on_genome_changed)
	_watched.clear()
	for entry in found:
		var area: AbstractCorticalArea = entry[0]
		_watched.append_array([area.coordinates_3D_updated, area.dimensions_3D_updated])
	_watched.append_array([_region.subregion_added_to_region, _region.subregion_removed_from_region])
	for nested in _region.contained_regions:
		_watched.append_array([nested.coordinates_3D_updated, nested.cortical_area_added_to_region, nested.cortical_area_removed_from_region, nested.partial_mappings_inputted])
	for watched in _watched:
		if not watched.is_connected(_on_genome_changed):
			watched.connect(_on_genome_changed)


func _on_genome_changed(_what: Variant = null) -> void:
	genome_changed.emit()


func _clear() -> void:
	for owner_id in _shape_owners:
		_body.remove_shape_owner(owner_id)
	_shape_owners.clear()
	for anchor in _firing_anchors:
		_anchors.remove_child(anchor)
		anchor.queue_free()
	_firing_anchors.clear()
	for block in _memories.get_children():
		_memories.remove_child(block)
		block.queue_free()
	_memory_blocks.clear()
	for slab in _slabs.get_children():
		_slabs.remove_child(slab)
		slab.queue_free()
	_areas.clear()
	_boxes.clear()
	_index_by_id.clear()
	_slots.clear()
	_lit.clear()
	_lit_until.clear()
	_solid.multimesh.instance_count = 0
	_deep.multimesh.instance_count = 0


func _add_slab(box: AABB, color: Color) -> void:
	var slab := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	slab.mesh = mesh
	slab.material_override = SceneStyle.make_plate_material(color)
	slab.add_child(SceneStyle.make_plate_edge(box.size, color, color == SceneStyle.INPUT_COLOR))
	SceneStyle.put_on_ground_layer(slab)
	slab.position = box.get_center()
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_slabs.add_child(slab)


func _add_areas(found: Array, shift: Vector3) -> void:
	var deep_count: int = 0
	for entry in found:
		if (entry[0] as AbstractCorticalArea).dimensions_3D.z > 1:
			deep_count += 1
	_deep.multimesh.instance_count = deep_count
	_solid.multimesh.instance_count = found.size() - deep_count
	var next: Array[int] = [0, 0]
	for entry in found:
		var area: AbstractCorticalArea = entry[0]
		var box := AABB(entry[1].position + shift, entry[1].size)
		var deep: int = 1 if area.dimensions_3D.z > 1 else 0
		var index: int = _areas.size()
		_areas.append(area)
		_boxes.append(box)
		_index_by_id[area.cortical_ID] = index
		_slots.append(Vector2i(deep, next[deep]))
		next[deep] += 1

		var anchor := UI_BrainMonitor_FiringAnchor.new()
		anchor.transform = _box_transform(box)
		_anchors.add_child(anchor)
		anchor.configure(String(area.cortical_ID), area.dimensions_3D, area.visualization_voxel_granularity)
		_firing_anchors.append(anchor)
		if _is_memory_block(area):
			var block := MeshInstance3D.new()
			block.mesh = BoxMesh.new()
			block.material_override = SpecialArea.make_block_material(SpecialArea.SYMBOL.MEMORY)
			block.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			block.transform = _box_transform(box)
			_memories.add_child(block)
			_memory_blocks[index] = block

		var shape := BoxShape3D.new()
		shape.size = box.size
		var owner_id: int = _body.create_shape_owner(self)
		_body.shape_owner_add_shape(owner_id, shape)
		_body.shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, box.get_center()))
		_shape_owners.append(owner_id)
	_lit.resize(_areas.size())
	_lit_until.resize(_areas.size())
	for index in _areas.size():
		_draw_area(index)


static func _box_transform(box: AABB) -> Transform3D:
	return Transform3D(Basis.from_scale(box.size), box.get_center())


## Draws one area, or leaves its place empty while a real area stands there.
func _draw_area(index: int) -> void:
	var away: bool = _swapped.has(_areas[index].cortical_ID)
	var slot: Vector2i = _slots[index]
	var mesh: MultiMesh = (_deep if slot.x == 1 else _solid).multimesh
	var block: MeshInstance3D = _memory_blocks.get(index, null)
	if block != null:
		block.visible = not away
		var material := block.material_override as ShaderMaterial
		material.set_shader_parameter("activity", float(_lit[index]))
		SpecialArea.set_outline(material, _areas[index].UI_is_highlighted, false)
	mesh.set_instance_transform(slot.y, Transform3D(Basis.from_scale(Vector3.ZERO), _boxes[index].get_center()) if away or block != null else _box_transform(_boxes[index]))
	var size: Vector3i = _areas[index].dimensions_3D
	mesh.set_instance_custom_data(slot.y, Color(size.x, size.y, size.z, float(_lit[index]) + (2.0 if _areas[index].UI_is_highlighted else 0.0)))
	_firing_anchors[index].visible = not away and block == null # a memory lights up as a whole
	_body.shape_owner_set_disabled(_shape_owners[index], away)


func set_pickable(pickable: bool) -> void:
	_body.collision_layer = 1 if pickable else 0


func area_count() -> int:
	return _areas.size()


func areas() -> Array[AbstractCorticalArea]:
	return _areas


func has_area(cortical_id: StringName) -> bool:
	return _index_by_id.has(cortical_id)


## The area a pick ray hit, from the shape index the physics engine reports.
func area_of_shape(shape_index: int) -> AbstractCorticalArea:
	var found: int = _shape_owners.find(_body.shape_find_owner(shape_index))
	return _areas[found] if found >= 0 else null


func world_center_of(cortical_id: StringName) -> Vector3:
	return global_transform * _boxes[_index_by_id[cortical_id]].get_center()


func world_size_of(cortical_id: StringName) -> Vector3:
	return _boxes[_index_by_id[cortical_id]].size * global_transform.basis.get_scale()


## Call with true once a real area has taken this one's place, and with false once it is gone again.
func redraw_area(cortical_id: StringName) -> void:
	if _index_by_id.has(cortical_id):
		_draw_area(_index_by_id[cortical_id])


func set_swapped(cortical_id: StringName, swapped: bool) -> void:
	if swapped == _swapped.has(cortical_id):
		return
	if swapped:
		_swapped[cortical_id] = true
	else:
		_swapped.erase(cortical_id)
	if _index_by_id.has(cortical_id):
		_draw_area(_index_by_id[cortical_id])


## Stands a real area where this one is drawn.
func place(viz: UI_BrainMonitor_CorticalArea) -> void:
	var cortical_id: StringName = viz.cortical_area.cortical_ID
	if not _index_by_id.has(cortical_id):
		return
	var center: Vector3 = world_center_of(cortical_id)
	for renderer in [viz._dda_renderer, viz._directpoints_renderer]:
		if renderer != null and is_instance_valid(renderer) and renderer._static_body != null:
			renderer._static_body.global_position = center
			renderer.bv_update_friendly_name_label_position()


func _process(delta: float) -> void:
	_firing_check_in -= delta
	if _firing_check_in > 0.0 or _areas.is_empty() or not is_visible_in_tree():
		return
	_firing_check_in = FIRING_CHECK_SEC
	var store := UI_BrainMonitor_FiringField.get_store()
	if store == null:
		return
	var now: int = Time.get_ticks_msec()
	for index in _areas.size():
		if _areas[index].cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
			continue # its firing neurons are drawn. An outline lit as well makes the whole area look as if it fires
		if store.firing_now(String(_areas[index].cortical_ID)) > 0:
			_lit_until[index] = now + FIRING_HOLD_MSEC
		var lit: int = 1 if _lit_until[index] > now else 0
		if lit != _lit[index]:
			_lit[index] = lit
			_draw_area(index)
