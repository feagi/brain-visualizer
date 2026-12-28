extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_ScenePlacement
## Previews of what is about to be placed, where there is room for it, and the arrow that points at it.


var active_previews: Array[UI_BrainMonitor_InteractivePreview] = []
var active_preview_indicators: Array[Node3D] = []


## A preview that its window freed can still be in the lists.
func shows_a_preview() -> bool:
	return (active_previews as Array).any(func(preview: Variant) -> bool: return is_instance_valid(preview) and not preview.is_queued_for_deletion()) \
		or (active_preview_indicators as Array).any(func(indicator: Variant) -> bool: return is_instance_valid(indicator) and not indicator.is_queued_for_deletion())


## Show a temporary focus indicator above a cortical area visualization.
func flash_indicator_for_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	# Use the existing visualization to place the arrow at the true world center.
	var viz: UI_BrainMonitor_CorticalArea = _scene._cortical_visualizations_by_ID.get(area.cortical_ID, null)
	if viz != null and is_instance_valid(viz):
		_spawn_indicator_for_node_center(viz)


## Show a temporary focus indicator above a brain region frame.
func flash_indicator_for_brain_region(region: BrainRegion) -> void:
	if region == null:
		return
	# Use the existing visualization to place the arrow at the true world center.
	var region_frame = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame):
		_spawn_indicator_for_node_center(region_frame)


## Spawns a pulsing, glowing red downward arrow at a world position for 3 seconds.
## If [param source_node] is provided, indicator is removed immediately when that node exits.
func _spawn_preview_indicator(world_center_xz: Vector3, tip_y: float, source_node: Node = null) -> void:
	var indicator: Node3D = Node3D.new()
	indicator.name = "PreviewIndicator"
	_scene._node_3D_root.add_child(indicator)
	_hold_focus_title_for_indicator(indicator, source_node)
	# Our arrow is oriented downward (180 deg on X). The cone tip should be at indicator origin, so position indicator at tip
	indicator.global_position = Vector3(world_center_xz.x, tip_y, world_center_xz.z)

	# Build a simple arrow using MeshInstance3D primitives (cone for the head, cylinder for the shaft)
	var shaft := MeshInstance3D.new()
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.1
	shaft_mesh.bottom_radius = 0.1
	shaft_mesh.height = 1.8
	shaft.mesh = shaft_mesh
	# With the tip at the indicator origin (y=0) and arrow pointing down (rot 180°), place shaft below tip
	shaft.position = Vector3(0, -shaft_mesh.height / 2.0, 0)
	indicator.add_child(shaft)

	var head := MeshInstance3D.new()
	var head_mesh := CylinderMesh.new() # Use cylinder with top_radius 0 to simulate cone
	head_mesh.top_radius = 0.0
	head_mesh.bottom_radius = 0.35
	head_mesh.height = 0.9
	head.mesh = head_mesh
	# Place the cone so its tip sits at the indicator origin (y=0)
	head.position = Vector3(0, -head_mesh.height / 2.0, 0)
	indicator.add_child(head)

	# Orient arrow downward
	indicator.rotation_degrees = Vector3(180, 0, 0)

	# Material: emissive red
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 0, 1)
	mat.emission_enabled = true
	mat.emission = Color(1, 0.2, 0.2, 1)
	mat.emission_energy_multiplier = 1.5
	shaft.material_override = mat
	head.material_override = mat

	# Scale by camera distance to ensure visibility
	var cam: Camera3D = _scene._pancake_cam
	if cam:
		var dist: float = cam.global_position.distance_to(indicator.global_position)
		var scale_factor: float = clamp(dist * 0.02, 0.75, 6.0)
		indicator.scale = Vector3.ONE * scale_factor

	# Pulse tween (scale and emission) for 3 seconds, then free
	var pulse_tween := create_tween()
	pulse_tween.set_trans(Tween.TRANS_SINE)
	pulse_tween.set_ease(Tween.EASE_IN_OUT)
	var life: float = 5.0
	# Pulse scale subtly
	pulse_tween.tween_property(indicator, "scale", indicator.scale * 1.2, life * 0.5)
	pulse_tween.tween_property(indicator, "scale", indicator.scale, life * 0.5)
	# Pulse emission energy (simulate glow)
	var emissive_up := create_tween()
	emissive_up.set_trans(Tween.TRANS_SINE)
	emissive_up.set_ease(Tween.EASE_IN_OUT)
	emissive_up.tween_property(mat, "emission_energy_multiplier", 3.5, life * 0.5)
	emissive_up.tween_property(mat, "emission_energy_multiplier", 1.5, life * 0.5)

	# Bounce animation: gently bob the arrow up and down to draw attention
	var start_y: float = indicator.position.y
	var bounce_amp: float = clamp(indicator.scale.y * 0.3, 0.4, 3.0)
	var bounce_period: float = 0.6
	var bounce_loops: int = int(ceil(life / bounce_period))
	var bounce_tween := create_tween()
	bounce_tween.set_trans(Tween.TRANS_SINE)
	bounce_tween.set_ease(Tween.EASE_IN_OUT)
	bounce_tween.set_loops(bounce_loops)
	# Up then back to base, total time per loop = bounce_period
	bounce_tween.tween_property(indicator, "position:y", start_y + bounce_amp, bounce_period * 0.5)
	bounce_tween.tween_property(indicator, "position:y", start_y, bounce_period * 0.5)

	active_preview_indicators.append(indicator)
	var indicator_ref: WeakRef = weakref(indicator)
	if source_node != null and is_instance_valid(source_node):
		source_node.tree_exiting.connect(func():
			_cleanup_preview_indicator(indicator_ref)
		, CONNECT_ONE_SHOT)
	get_tree().create_timer(life).timeout.connect(func():
		_cleanup_preview_indicator(indicator_ref)
	)


func _cleanup_preview_indicator(indicator_ref: WeakRef) -> void:
	var indicator_node: Node3D = indicator_ref.get_ref() as Node3D
	if indicator_node != null and is_instance_valid(indicator_node):
		_release_focus_title_for_indicator(indicator_node)
		indicator_node.queue_free()
	var filtered: Array = active_preview_indicators.filter(
		func(node) -> bool:
			return node != null and is_instance_valid(node)
	)
	active_preview_indicators.assign(filtered)


const _FOCUS_TITLE_META: StringName = &"bv_focus_title_viz"


## Keeps the area title on screen for the same time this arrow is pointing at it.
func _hold_focus_title_for_indicator(indicator: Node3D, source_node: Node) -> void:
	if indicator == null or not source_node is UI_BrainMonitor_CorticalArea:
		return
	var viz := source_node as UI_BrainMonitor_CorticalArea
	viz.hold_focus_indicator_title()
	indicator.set_meta(_FOCUS_TITLE_META, viz)


## Drops the title hold once, even if both the timer and the source node ask to remove the arrow.
func _release_focus_title_for_indicator(indicator: Node3D) -> void:
	if indicator == null or not indicator.has_meta(_FOCUS_TITLE_META):
		return
	var viz: Variant = indicator.get_meta(_FOCUS_TITLE_META)
	indicator.remove_meta(_FOCUS_TITLE_META)
	if is_instance_valid(viz) and viz is UI_BrainMonitor_CorticalArea:
		(viz as UI_BrainMonitor_CorticalArea).release_focus_indicator_title()


## The arrow shows where something new stands. Once that moves, the arrow would stay behind.
func _drop_indicators() -> void:
	for indicator in active_preview_indicators.duplicate():
		if is_instance_valid(indicator):
			_cleanup_preview_indicator(weakref(indicator))


## Defers indicator spawning until transforms are updated, then places it at true world center
func _spawn_indicator_for_node_center(node: Node) -> void:
	# Wait 2 frames to ensure the preview's MeshInstance3D children are instantiated and transformed
	await get_tree().process_frame
	await get_tree().process_frame
	if node == null:
		return
	var aabb := _scene.scene_bounds.compute_world_aabb(node)
	var center := aabb.position + (aabb.size / 2.0)
	var world_center := Vector3(center.x, center.y, center.z)
	_spawn_preview_indicator(world_center, world_center.y, node)


## Allows any external element to create a 3D preview in this BM that it can edit and free as needed
func create_preview(initial_FEAGI_position: Vector3i, initial_dimensions: Vector3i, show_voxels: bool, cortical_area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE = AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN, existing_cortical_area: AbstractCorticalArea = null, auto_frame_on_create: bool = true, auto_frame_on_interaction: bool = true, stays_as_drawn: bool = false) -> UI_BrainMonitor_InteractivePreview:
	var preview: UI_BrainMonitor_InteractivePreview = UI_BrainMonitor_InteractivePreview.new()
	_scene.framing.return_view_after(preview)
	_scene._node_3D_root.add_child(preview)  # CRITICAL FIX: Add to 3D scene root, not brain monitor container
	preview.setup(initial_FEAGI_position, initial_dimensions, show_voxels, cortical_area_type, existing_cortical_area)
	active_previews.append(preview)
	preview.tree_exiting.connect(_preview_closing)
	if not stays_as_drawn:
		_scene.compact_view.show_true_positions_during(preview, existing_cortical_area)
	# Defer indicator spawn to ensure preview children are initialized and transforms updated
	_spawn_indicator_for_node_center(preview)
	preview.user_moved_preview.connect(_drop_indicators.unbind(1))
	# Keep camera framing valid while preview is added or moved/resized by user
	# Use weak reference to self to avoid capturing freed objects
	var weak_self = weakref(_scene)
	if auto_frame_on_interaction:
		preview.user_moved_preview.connect(func(_pos: Vector3i):
			# Check if self still exists before scheduling callback
			if weak_self.get_ref():
				# Debounce: schedule after one frame
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_scene.framing.auto_frame_camera_to_objects()
				)
		)
		preview.user_resized_preview.connect(func(_dim: Vector3i):
			# Check if self still exists before scheduling callback
			if weak_self.get_ref():
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_scene.framing.auto_frame_camera_to_objects()
				)
		)
	# Immediately frame to include this new preview (deferred by one frame) - only if requested
	if auto_frame_on_create:
		get_tree().create_timer(0.0).timeout.connect(func():
			if weak_self.get_ref():
				_scene.framing.auto_frame_camera_to_objects()
		)
	return preview


func get_preview_static_body(preview: UI_BrainMonitor_InteractivePreview) -> StaticBody3D:
	if preview == null:
		return null
	var body := preview.find_child("CorticalArea_DDA_Body", true, false)
	return body as StaticBody3D


## Godot world position to FEAGI integer coordinates (matches [UI_BrainMonitor_BrainRegionPreview] Z flip).
func _feagi_vector3i_from_godot_world(p: Vector3) -> Vector3i:
	return Vector3i(int(round(p.x)), int(round(p.y)), int(round(-p.z)))


## Minimum distance from [param p] to the surface or interior of [param box].
func distance_point_to_aabb(p: Vector3, box: AABB) -> float:
	var mn: Vector3 = box.position
	var mx: Vector3 = box.position + box.size
	var q := Vector3(clampf(p.x, mn.x, mx.x), clampf(p.y, mn.y, mx.y), clampf(p.z, mn.z, mx.z))
	return p.distance_to(q)


## Padded world AABBs for cortical areas and brain region frames (used for open-space placement scoring).
func _collect_individual_occupancy_aabbs_for_placement(pad: float) -> Array[AABB]:
	var out: Array[AABB] = []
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
		var min_g: Vector3 = Vector3(coordv.x, coordv.y, -(coordv.z + dimv.z))
		var max_g: Vector3 = Vector3(coordv.x + dimv.x, coordv.y + dimv.y, -coordv.z)
		var a: AABB = AABB(min_g, max_g - min_g)
		out.append(a.grow(pad))
	for viz in _scene._brain_region_visualizations_by_ID.values():
		if viz == null or not is_instance_valid(viz):
			continue
		if viz is Node:
			var a := _scene.scene_bounds.compute_world_aabb(viz as Node)
			if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
				out.append(a.grow(pad))
	return out


## 2D UI that overlaps this brain monitor in root viewport space (floating windows, notifications, etc.).
func _collect_screen_occlusion_rects_for_brain_monitor() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if BV == null or BV.WM == null:
		return out
	out.append_array(BV.WM.get_open_floating_window_occlusion_rects_in_root_viewport())
	if BV.UI != null and BV.UI.views.has_method("get_split_view_occlusion_rects_in_root_viewport"):
		out.append_array(BV.UI.views.get_split_view_occlusion_rects_in_root_viewport())
	if BV.UI != null and BV.UI.views.has_method("get_split_view_behind_line_occlusion_rect_in_root_viewport"):
		var behind_line: Rect2 = BV.UI.views.get_split_view_behind_line_occlusion_rect_in_root_viewport()
		if behind_line.has_area():
			out.append(behind_line)
	if BV.NOTIF != null and BV.NOTIF.is_visible_in_tree():
		var nr: Rect2 = BV.WM.get_anchor_rect_for_placement(BV.NOTIF)
		if nr.has_area():
			out.append(nr)
	return out


func _screen_point_occluded_in_root_viewport(p: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if r.has_point(p):
			return true
	return false


## Suggests FEAGI 3D coordinates for a new circuit: a free place on the floor that is in view, close to what is there.
## Without one, for example when the camera looks along the floor, the place to the right of everything.
func suggest_feagi_position_for_new_circuit_visible_open_space() -> Vector3i:
	const GRID_N: int = 11
	const ROOM: float = 12.0 ## a small circuit fits in this
	const NEAR: float = 40.0 ## how far outside of what is there it may stand
	var circuit: BrainRegion = _scene._representing_region
	var there: AABB = _scene.scene_bounds.compute_scene_aabb()
	if there.size == Vector3.ZERO or (circuit != null and circuit.contained_cortical_areas.is_empty() and circuit.contained_regions.is_empty()):
		return Vector3i.ZERO
	var taken: Array[AABB] = _collect_individual_occupancy_aabbs_for_placement(0.0)
	var level: float = floor_level(there)
	var around: AABB = there.grow(NEAR)
	var view: Vector2 = Vector2((_scene.get_node("SubViewport") as SubViewport).size)
	var covered: Array[Rect2] = _collect_screen_occlusion_rects_for_brain_monitor()
	var on_screen: Rect2 = BV.WM.get_anchor_rect_for_placement(_scene) if BV.WM != null else Rect2()
	var best: Vector3 = Vector3(there.end.x + ROOM, level, there.end.z)
	var best_off_center: float = INF
	if -_scene._pancake_cam.global_basis.z.y > -0.3: # seen nearly from the side: anything in front would hide what is there
		return _feagi_vector3i_from_godot_world(best)
	for ix in GRID_N:
		for iy in GRID_N:
			var at := Vector2((ix + 0.5) / GRID_N, (iy + 0.5) / GRID_N)
			var pixel: Vector2 = at * view
			if on_screen.has_area() and _screen_point_occluded_in_root_viewport(pixel + on_screen.position, covered):
				continue
			var ray: Vector3 = _scene._pancake_cam.project_ray_normal(pixel)
			if ray.y > -0.15: # it runs along the floor, a small step on the screen would be a long way there
				continue
			var from: Vector3 = _scene._pancake_cam.project_ray_origin(pixel)
			var hit: Vector3 = from + ray * ((level - from.y) / ray.y)
			if from.y <= level or hit.x < around.position.x or hit.x > around.end.x or hit.z < around.position.z or hit.z > around.end.z:
				continue
			if is_free_spot(hit, taken, ROOM) and at.distance_to(Vector2(0.5, 0.5)) < best_off_center:
				best_off_center = at.distance_to(Vector2(0.5, 0.5))
				best = hit
	return _feagi_vector3i_from_godot_world(best)


## The height circuits stand on: 0, or the lowest point when everything is above or below that.
static func floor_level(there: AABB) -> float:
	return 0.0 if there.position.y <= 0.0 and there.end.y >= 0.0 else there.position.y


## Whether nothing stands within [param room] of [param spot], seen from above.
static func is_free_spot(spot: Vector3, taken: Array[AABB], room: float) -> bool:
	for box in taken:
		var flat := Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow(room)
		if flat.has_point(Vector2(spot.x, spot.z)):
			return false
	return true


## Allows external elements to create a brain region preview showing dual plates.
## [param auto_frame_on_create]: frame camera once after preview is added (e.g. edit/create region dialogs).
## [param auto_frame_on_interaction]: reframe while preview moves (keeps relocation in view during drag).
func create_brain_region_preview(
	brain_region: BrainRegion,
	initial_FEAGI_position: Vector3i,
	auto_frame_on_create: bool = true,
	auto_frame_on_interaction: bool = true,
	stays_as_drawn: bool = false
) -> UI_BrainMonitor_BrainRegionPreview:
	var preview: UI_BrainMonitor_BrainRegionPreview = UI_BrainMonitor_BrainRegionPreview.new()
	_scene.framing.return_view_after(preview)
	_scene._node_3D_root.add_child(preview)  # Add to 3D scene root
	preview.setup(brain_region, initial_FEAGI_position)
	if not stays_as_drawn:
		_scene.compact_view.show_true_positions_during(preview, null)
		_scene.circuit_boxes.show_true_positions_during(preview, _scene._brain_region_visualizations_by_ID.get(brain_region.region_ID) if brain_region != null else null)
	# Defer indicator spawn to ensure preview children are initialized and transforms updated
	_spawn_indicator_for_node_center(preview)
	preview.user_moved_preview.connect(_drop_indicators.unbind(1))
	# Use weak reference to self to avoid capturing freed objects
	var weak_self = weakref(_scene)
	if auto_frame_on_create:
		get_tree().create_timer(0.0).timeout.connect(func():
			if weak_self.get_ref():
				_scene.framing.auto_frame_camera_to_objects()
		)
	if auto_frame_on_interaction:
		preview.user_moved_preview.connect(func(_pos: Vector3i):
			if weak_self.get_ref():
				get_tree().create_timer(0.0).timeout.connect(func():
					if weak_self.get_ref():
						_scene.framing.auto_frame_camera_to_objects()
				)
		)
	return preview


## The user is moving [param region]: it stays where it is dropped, also in a view that sets circuits out itself.
func hold_circuit(region: BrainRegion, to: Vector3i) -> void:
	var circuit: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	if circuit != null and is_instance_valid(circuit) and (_scene.circuit_boxes.arranged() if _scene._monitor_is_root_scene() else _scene.compact_view.enabled):
		var held: UI_BrainMonitor_HeldPlaces = _scene.circuit_boxes.held if _scene._monitor_is_root_scene() else _scene.compact_view.held
		held.hold(region.region_ID, region.coordinates_3D, to, circuit.display_offset())
		held.save()


## Closes all currently active previews
func clear_all_open_previews() -> void:
	var previews_duplicated: Array[UI_BrainMonitor_InteractivePreview] = active_previews.duplicate()
	for active_preview in previews_duplicated:
		if active_preview:
			active_preview.queue_free()
	active_previews = []


## Called when the preview is about to be free'd for any reason
func _preview_closing() -> void:
	var still_valid: Array[UI_BrainMonitor_InteractivePreview] = []
	for p in active_previews:
		if p != null and is_instance_valid(p):
			still_valid.append(p)
	active_previews = still_valid
