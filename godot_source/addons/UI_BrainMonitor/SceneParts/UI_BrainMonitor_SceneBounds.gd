extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_SceneBounds
## How much room things take in the scene: areas, circuits, plates, and all of it together.


## World bounds used to place the camera in front of a cortical visualization.
func aabb_for_cortical_focus(viz: Node) -> AABB:
	var aabb := compute_world_aabb(viz)
	if aabb.size != Vector3.ZERO and (aabb.size.x + aabb.size.y + aabb.size.z) >= 0.01:
		return aabb
	var anchor := _scene.framing.cortical_focus_anchor(viz)
	return AABB(anchor - Vector3.ONE, Vector3.ONE * 2.0)


func aabb_can_frame_camera(aabb: AABB) -> bool:
	return aabb.size != Vector3.ZERO and (aabb.size.x + aabb.size.y + aabb.size.z) >= 0.01


## World bounds of this circuit's own content: its areas and child circuit frames. Leaves out the External Connections plate.
func get_content_world_aabb() -> AABB:
	var have: bool = false
	var merged: AABB = AABB()
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		var a: AABB = compute_world_aabb(viz)
		if aabb_can_frame_camera(a):
			merged = a if not have else merged.merge(a)
			have = true
	var frames: AABB = compute_brain_region_frames_aabb()
	if aabb_can_frame_camera(frames):
		merged = frames if not have else merged.merge(frames)
		have = true
	return merged if have else AABB()


## World bounds of the External Connections plate. Empty when this view has none.
func get_external_plates_world_aabb() -> AABB:
	if _scene.io_plates.external_io_plates == null or not is_instance_valid(_scene.io_plates.external_io_plates):
		return AABB()
	return compute_world_aabb(_scene.io_plates.external_io_plates)


## World bounds of one cortical area's visualization. Empty when the area is not drawn here.
func get_area_world_aabb(area: AbstractCorticalArea) -> AABB:
	if area == null:
		return AABB()
	var viz := _scene.get_cortical_area_visualization(String(area.cortical_ID))
	if viz == null:
		return AABB()
	var volume_aabb := viz.get_volume_world_aabb()
	if aabb_can_frame_camera(volume_aabb):
		return volume_aabb
	return aabb_for_cortical_focus(viz)


## World bounds of a child circuit's frame in this view. Empty when this view draws no frame for it.
func get_region_frame_world_aabb(region: BrainRegion) -> AABB:
	if region == null:
		return AABB()
	var region_frame = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame == null or not is_instance_valid(region_frame):
		return AABB()
	return compute_world_aabb(region_frame)


## Computes a world-space AABB for a Node3D by aggregating all MeshInstance3D children
func compute_world_aabb(node: Node) -> AABB:
	# Voxel synapse cylinders are decorative; including them in root AABB breaks auto-frame (camera aims wrong).
	if node.get_meta("bv_exclude_from_scene_aabb", false):
		return AABB()
	var have: bool = false
	var aabb: AABB = AABB()
	# If this node is a mesh, include its transformed bounds
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var local := mi.mesh.get_aabb()
			var p := local.position
			var s := local.size
			var corners := [
				Vector3(p.x, p.y, p.z),
				Vector3(p.x + s.x, p.y, p.z),
				Vector3(p.x, p.y + s.y, p.z),
				Vector3(p.x, p.y, p.z + s.z),
				Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
				Vector3(p.x + s.x, p.y + s.y, p.z),
				Vector3(p.x + s.x, p.y, p.z + s.z),
				Vector3(p.x, p.y + s.y, p.z + s.z)
			]
			for c in corners:
				var wp: Vector3 = mi.global_transform * c
				if !have:
					aabb = AABB(wp, Vector3.ZERO)
					have = true
				else:
					aabb = aabb.expand(wp)
	# Recurse into children
	for child in node.get_children():
		if child is Node:
			var caabb := compute_world_aabb(child as Node)
			if caabb.size != Vector3.ZERO or !caabb.position.is_equal_approx(Vector3.ZERO):
				if !have:
					aabb = caabb
					have = true
				else:
					aabb = aabb.merge(caabb)
	# Fallback to node position if nothing else was found
	if !have:
		if node is Node3D:
			return AABB((node as Node3D).global_position, Vector3.ZERO)
		else:
			return AABB(Vector3.ZERO, Vector3.ZERO)
	return aabb


## Computes AABB only over cortical and brain region visualizations for reliable framing
func compute_scene_aabb() -> AABB:
	var have: bool = false
	var merged := AABB()
	# Merge cortical area visualizations
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	# Merge brain region frames
	for viz in _scene._brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	if _scene.io_plates.external_io_plates != null and is_instance_valid(_scene.io_plates.external_io_plates):
		var external_aabb := compute_world_aabb(_scene.io_plates.external_io_plates)
		if external_aabb.size != Vector3.ZERO or !external_aabb.position.is_equal_approx(Vector3.ZERO):
			merged = external_aabb if !have else merged.merge(external_aabb)
			have = true
	# Fallback to entire 3D root
	if !have:
		return compute_world_aabb(_scene._node_3D_root)
	return merged


## Computes depth along camera forward to the front face of this scene's AABB (closest point)
func compute_front_depth_along_forward(cam: Camera3D) -> float:
	var aabb := compute_scene_aabb()
	if aabb.size == Vector3.ZERO:
		return max(0.02, cam.near)
	var cam_pos := cam.global_position
	var forward := (-cam.global_transform.basis.z).normalized()
	# Evaluate depths of all 8 AABB corners relative to camera forward
	var p := aabb.position
	var s := aabb.size
	var corners := [
		Vector3(p.x, p.y, p.z),
		Vector3(p.x + s.x, p.y, p.z),
		Vector3(p.x, p.y + s.y, p.z),
		Vector3(p.x, p.y, p.z + s.z),
		Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
		Vector3(p.x + s.x, p.y + s.y, p.z),
		Vector3(p.x + s.x, p.y, p.z + s.z),
		Vector3(p.x, p.y + s.y, p.z + s.z)
	]
	var min_depth: float = 1e20
	for c in corners:
		var v: Vector3 = c - cam_pos
		var d: float = v.dot(forward)
		if d < min_depth:
			min_depth = d
	# Ensure in front of near plane
	return max(min_depth, max(0.02, cam.near))


## Computes tight AABB from cortical area data only (FEAGI coords + dimensions -> Godot space)
func compute_cortical_data_aabb() -> AABB:
	var have := false
	var merged := AABB()
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		var ca = viz.get("cortical_area")
		if ca == null:
			continue
		var dims = ca.get("dimensions_3D")
		var coords = _scene.core_plates.stands_at(ca)
		if dims == null or coords == null:
			continue
		var dimv: Vector3 = Vector3(dims)
		var coordv: Vector3 = Vector3(coords)
		# FEAGI LLF -> Godot min/max
		var min_g: Vector3 = Vector3(coordv.x, coordv.y, -(coordv.z + dimv.z))
		var max_g: Vector3 = Vector3(coordv.x + dimv.x, coordv.y + dimv.y, -coordv.z)
		var a := AABB(min_g, max_g - min_g)
		merged = a if !have else merged.merge(a)
		have = true
	return merged if have else AABB()


## Merges world AABBs of all brain region plate visualizations (same geometry as in [_compute_scene_aabb]).
func compute_brain_region_frames_aabb() -> AABB:
	var have: bool = false
	var merged := AABB()
	for viz in _scene._brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := compute_world_aabb(viz)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				merged = a if !have else merged.merge(a)
				have = true
	return merged if have else AABB()


## Computes world-space AABB for a brain region frame node (includes all its visualizations)
func compute_region_frame_aabb(region_frame: Node3D) -> AABB:
	if region_frame == null or not is_instance_valid(region_frame):
		return AABB()
	# Use the existing world AABB computation which handles all children recursively
	return compute_world_aabb(region_frame)


## Computes AABB over active previews (interactive and brain-region previews)
func compute_previews_aabb() -> AABB:
	var have := false
	var merged := AABB()
	# Interactive previews tracked in _active_previews
	for p in _scene.preview_placement.active_previews:
		if p == null:
			continue
		var a := compute_world_aabb(p)
		if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
			merged = a if !have else merged.merge(a)
			have = true
	# Brain region previews are added as children but not tracked; include any matching class
	for child in _scene._node_3D_root.get_children():
		if child is UI_BrainMonitor_BrainRegionPreview:
			var a2 := compute_world_aabb(child)
			if a2.size != Vector3.ZERO or !a2.position.is_equal_approx(Vector3.ZERO):
				merged = a2 if !have else merged.merge(a2)
				have = true
	return merged if have else AABB()


func isolated_area_world_aabb() -> AABB:
	if _scene._isolated_cortical_area == null:
		return AABB()
	var viz: UI_BrainMonitor_CorticalArea = _scene._read_cortical_visualization(_scene._isolated_cortical_area.cortical_ID)
	if viz == null or not is_instance_valid(viz):
		return AABB()
	return viz.get_volume_world_aabb()


## Combined world bounds of the selected cortical areas shown in this Brain Monitor. Empty when none are shown here.
func compute_selected_areas_aabb() -> AABB:
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return AABB()
	var have: bool = false
	var merged := AABB()
	for area in BV.UI.selection_system.get_highlighted_cortical_areas():
		if area == null:
			continue
		var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(area.cortical_ID))
		if viz == null:
			continue
		var area_aabb: AABB = viz.get_volume_world_aabb()
		if area_aabb.size == Vector3.ZERO:
			continue
		merged = area_aabb if not have else merged.merge(area_aabb)
		have = true
	return merged if have else AABB()


## The space of the brain's own inputs, outputs, core areas and loose areas. [param packed]: as if the compact view were on.
func root_io_world_aabb(packed: bool = false, with_unused: bool = true) -> AABB:
	var bounds := AABB()
	for pair in _scene.io_plates.io_plate_pairs:
		if pair != null and is_instance_valid(pair) and not pair.is_circuit_io() and (with_unused or not pair.is_unused_io()):
			var box: AABB = pair.circuit_box()
			box.position += pair.global_position
			bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	for viz in _scene._all_cortical_visualizations():
		if viz.get_parent() == _scene._node_3D_root and not _scene.circuit_boxes.is_swapped_in(viz):
			var area_box: AABB = viz.get_volume_world_aabb()
			if packed:
				area_box.position += _scene.compact_view.to_packed(viz.cortical_area.cortical_ID)
			if bounds.size == Vector3.ZERO:
				bounds = area_box
			elif viz.cortical_area.cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM, AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY]:
				bounds = bounds.merge(area_box)
			else: # height and floor come from the plates
				bounds = bounds.merge(AABB(Vector3(area_box.position.x, bounds.position.y, area_box.position.z), Vector3(area_box.size.x, 1.0, area_box.size.z)))
	return bounds


## The spaces that make up the scene: the brain's own inputs and outputs, then each circuit.
func scene_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var own: AABB = root_io_world_aabb()
	for pair in _scene.io_plates.io_plate_pairs: # what stands on the plates can be much taller than they are
		if pair != null and is_instance_valid(pair) and not pair.is_circuit_io():
			for area: AbstractCorticalArea in pair.all_io_pair_areas():
				var viz: Variant = pair.io_pair_volume(area.cortical_ID)
				if is_instance_valid(viz) and viz.is_inside_tree():
					own = viz.get_volume_world_aabb() if own.size == Vector3.ZERO else own.merge(viz.get_volume_world_aabb())
	if own.size != Vector3.ZERO:
		boxes.append(own)
	for region_viz in _scene._brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz):
			var box: AABB = region_viz.circuit_box()
			box.position += region_viz.global_position
			boxes.append(box)
	return boxes


## The plates under the core areas and modulators. They are wider than what stands on them.
func core_plate_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for plate: Variant in [_scene.core_plates._core_cluster_plate, _scene.core_plates._modulator_plate]:
		if is_instance_valid(plate) and plate.visible and plate.is_inside_tree():
			var plate_size: Vector3 = (plate.mesh as BoxMesh).size
			boxes.append(AABB(plate.global_position - plate_size * 0.5, plate_size))
	return boxes


## Boxes around what is selected in this view.
func selected_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for selected in BV.UI.selection_system.get_highlighted():
		var box := AABB()
		if selected is BrainRegion:
			var region_viz: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID.get((selected as BrainRegion).region_ID, null)
			if region_viz != null and is_instance_valid(region_viz):
				box = region_viz.circuit_box()
				box.position += region_viz.global_position
			else:
				boxes.append_array(boxes_of_members(selected as BrainRegion))
		elif selected is AbstractCorticalArea:
			box = box_of_area((selected as AbstractCorticalArea).cortical_ID)
		if box.size != Vector3.ZERO:
			boxes.append(box)
	return boxes


## Where the area is drawn in this view, also as part of a circuit. Without a size when it is not.
func box_of_area(id: StringName) -> AABB:
	var viz := _scene.get_cortical_area_visualization(String(id))
	if viz != null:
		return viz.drawn_world_aabb()
	var inside: UI_BrainMonitor_CircuitInside = _scene.circuit_boxes.inside_of(id)
	return AABB(inside.world_center_of(id) - inside.world_size_of(id) * 0.5, inside.world_size_of(id)) if inside != null else AABB()


## A circuit in a circuit has no box of its own in the views around it. Its areas do.
func boxes_of_members(region: BrainRegion) -> Array[AABB]:
	var boxes: Array[AABB] = []
	for circuit: BrainRegion in [region] + region.get_all_subregions_recursive():
		for area: AbstractCorticalArea in circuit.contained_cortical_areas:
			var box := box_of_area(area.cortical_ID)
			if box.size != Vector3.ZERO:
				boxes.append(box)
	return boxes


## Boxes around everything in this view.
## Where [param box] is drawn, in the main window. No size when it is not in the picture.
func screen_rect_of(box: AABB) -> Rect2:
	var cam: Camera3D = _scene._pancake_cam
	if cam == null or box.size == Vector3.ZERO:
		return Rect2()
	var points := UI_BrainMonitor_BoxSelect.project_aabb_corners(box, cam.is_position_behind, cam.unproject_position)
	if points.is_empty():
		return Rect2()
	var rect := Rect2(points[0], Vector2.ZERO)
	for point in points:
		rect = rect.expand(point)
	var seen: Vector2 = cam.get_viewport().get_visible_rect().size
	rect = rect.intersection(Rect2(Vector2.ZERO, seen))
	var whole: Rect2 = _scene.get_global_rect()
	var stretch: Vector2 = whole.size / seen.max(Vector2.ONE)
	return Rect2(whole.position + rect.position * stretch, rect.size * stretch) if rect.has_area() else Rect2()


## Where every area and circuit that can be clicked is drawn, in the main window.
func screen_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for viz in _scene._all_cortical_visualizations():
		if viz != null and is_instance_valid(viz):
			rects.append(screen_rect_of(viz.drawn_world_aabb()))
	for frame in _scene._brain_region_visualizations_by_ID.values():
		if frame != null and is_instance_valid(frame):
			var box: AABB = frame.circuit_box()
			box.position += frame.global_position
			rects.append(screen_rect_of(box))
	return rects.filter(func(rect: Rect2) -> bool: return rect.has_area())


func boxes_in_view() -> Array[AABB]:
	var boxes: Array[AABB] = []
	if _scene.circuit_boxes.arranged():
		boxes = scene_boxes()
	for viz in _scene._all_cortical_visualizations():
		if viz != null and is_instance_valid(viz):
			var box: AABB = viz.drawn_world_aabb()
			if box.size != Vector3.ZERO:
				boxes.append(box)
	for more in [fixed_world_aabb(), compute_brain_region_frames_aabb(), compute_previews_aabb()]:
		if more.size != Vector3.ZERO:
			boxes.append(more)
	return boxes


## What areas at their genome position are kept near: plates, and the rows of core areas and modulators.
## [param with_circuit_io]: also the plates that stand with a circuit. Those follow the circuits, which stand behind these
## areas, so placing the areas by them would never end in the same place twice.
func fixed_world_aabb(with_circuit_io: bool = true) -> AABB:
	var bounds := AABB()
	var unused_follows: bool = _scene._monitor_is_root_scene() and _scene.io_plates.unused_io_stands_beside_circuits() # which stand behind what is placed around these
	for plates in _scene.io_plates.io_plate_pairs + [_scene.io_plates.external_io_plates]:
		if plates != null and is_instance_valid(plates) and plates.visible and not (unused_follows and plates.is_unused_io()) \
				and (with_circuit_io or not plates.is_circuit_io()):
			var box: AABB = plates.circuit_box()
			box.position += plates.global_position
			if box.size != Vector3.ZERO:
				bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	var free := _scene.compact_view.free_areas()
	for viz in _scene._all_cortical_visualizations():
		if viz != null and is_instance_valid(viz) and viz.get_parent() == _scene._node_3D_root and viz not in free and not _scene.circuit_boxes.is_swapped_in(viz):
			var area_box: AABB = viz.get_volume_world_aabb()
			bounds = area_box if bounds.size == Vector3.ZERO else bounds.merge(area_box)
	return bounds


## Where the genome has a circuit that is drawn here, in FEAGI coordinates. No size when it is not drawn.
func genome_box_of_circuit(region: BrainRegion) -> AABB:
	var circuit: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID.get(region.region_ID)
	if circuit == null or not is_instance_valid(circuit):
		return AABB()
	var box: AABB = circuit.get_circuit_base_world_aabb()
	var offset: Vector3i = circuit.display_offset()
	return AABB(Vector3(box.position.x - offset.x, box.position.y - offset.y, -box.end.z - offset.z), box.size)


## The plates with the areas outside this circuit, in FEAGI coordinates. No size when there are none.
func genome_box_of_plates() -> AABB:
	var box := fixed_world_aabb()
	return AABB(Vector3(box.position.x, box.position.y, -box.end.z), box.size)
