extends Node
class_name UI_BrainMonitor_TransformSession
## Moving and resizing in one 3D scene: areas, groups of areas, circuits, plates and previews, with the arrows to drag.
## One session at a time. It starts with one of the start_ functions and ends when the user confirms or cancels.

signal ended() ## Placed or cancelled

enum MANIPULATION_MODE { MOVE, RESIZE }
const DirectPointsRendererLib = preload("res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DirectPoints/UI_BrainMonitor_DirectPointsCorticalAreaRenderer.gd")
## Match brain-region preview gizmo placement below titles.
const CLASSIFIER_STAMP_GIZMO_CLEARANCE_BELOW_LABEL: float = 0.75
const CLASSIFIER_STAMP_GIZMO_AXIS_VERTICAL_INSET: float = 0.35
var _manipulation_active: bool = false:
	set(active):
		_manipulation_active = active
		if BV.UI != null:
			BV.UI.connection_inspector.make_way_for_move()
var _manipulation_mode: MANIPULATION_MODE = MANIPULATION_MODE.MOVE
var _manipulation_area: AbstractCorticalArea = null
var _manipulation_region: BrainRegion = null
var _manipulation_plate_pair: UI_BrainMonitor_BrainRegion3D = null  # agent IO plate pair being relocated
var _manipulation_plate_uuid: String = ""
var _manipulation_plate_start: Vector3i = Vector3i.ZERO
var _manipulation_preview: UI_BrainMonitor_InteractivePreview = null
var _manipulation_region_preview: UI_BrainMonitor_BrainRegionPreview = null
var _manipulation_gizmo: UI_BrainMonitor_RuntimeTransformGizmo = null
var _manipulation_dragging: bool = false
var _manipulation_axis: int = -1  # UI_BrainMonitor_RuntimeTransformGizmo.AXIS
var _manipulation_start_pos: Vector3i = Vector3i.ZERO
var _manipulation_start_dims: Vector3i = Vector3i.ZERO
var _manipulation_start_param: float = 0.0
var _manipulation_axis_origin: Vector3 = Vector3.ZERO  # Fixed axis origin during drag; avoids feedback when gizmo moves with preview
var _manipulation_current_pos: Vector3i = Vector3i.ZERO
var _manipulation_shift: Vector3i = Vector3i.ZERO # from the genome position to where it is drawn
var _manipulation_current_dims: Vector3i = Vector3i.ZERO
var _manipulation_group_anchor_pos: Vector3i = Vector3i.ZERO
var _manipulation_group_start_positions: Dictionary = {}  # AbstractCorticalArea -> Vector3i
var _manipulation_group_previews: Dictionary = {}  # AbstractCorticalArea -> UI_BrainMonitor_InteractivePreview
var _manipulation_explicit_members: Array[AbstractCorticalArea] = []  # Explicit user-selected members for multi-area manipulation
var _manipulation_other_circuits: Dictionary = {}  # BrainRegion -> Vector3i, how far from its place it is drawn. They move along with _manipulation_region
var _manipulation_is_core_cluster: bool = false  # Move session: save only power; slaved cores follow layout
var _manipulation_external_preview_mode: bool = false  # true when gizmo controls a pre-create preview (no FEAGI save/apply)
var _manipulation_external_position_changed: Callable = Callable()
## What the tick and the cross beside a preview do in the window that shows it. Without them they only end the preview.
var _manipulation_external_accept: Callable = Callable()
var _manipulation_external_cancel: Callable = Callable()
var _manipulation_moved_cb: Callable = Callable()    # stored for explicit disconnect before preview is freed
var _manipulation_resized_cb: Callable = Callable()  # stored for explicit disconnect before preview is freed

var lines_drawn_at: Vector3 = Vector3.ZERO ## How far the dragged areas were when their line ends were last read
var _line_wishes: Dictionary = {} # cortical ID -> what asked for the lines of that area while it moves

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "TransformSession"
	_scene = scene


## True when mouse is over gizmo action handle (close/accept) or axis.
func _is_mouse_over_gizmo() -> bool:
	if not _manipulation_active or _manipulation_gizmo == null or _scene._pancake_cam == null:
		return false
	var sv: Viewport = _scene._pancake_cam.get_viewport()
	if sv == null:
		return false
	var mouse_pos: Vector2 = sv.get_mouse_position()
	var ray_start: Vector3 = _scene._pancake_cam.project_ray_origin(mouse_pos)
	var ray_end: Vector3 = ray_start + (_scene._pancake_cam.project_ray_normal(mouse_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	var rq := PhysicsRayQueryParameters3D.new()
	rq.from = ray_start
	rq.to = ray_end
	if _raycast_close_handle(rq) != null:
		return true
	return not _raycast_gizmo(rq).is_empty()


## Raycast only against gizmo action-handle colliders (close/accept).
func _raycast_close_handle(ray_query: PhysicsRayQueryParameters3D) -> StaticBody3D:
	var close_query := PhysicsRayQueryParameters3D.new()
	close_query.from = ray_query.from
	close_query.to = ray_query.to
	close_query.collision_mask = UI_BrainMonitor_RuntimeTransformGizmo.CLOSE_LAYER
	close_query.collide_with_areas = false
	close_query.collide_with_bodies = true
	close_query.hit_from_inside = true
	var hit: Dictionary = _scene._world_3D.direct_space_state.intersect_ray(close_query)
	if hit.is_empty():
		return null
	return hit[&"collider"] as StaticBody3D


func _get_gizmo_action_kind(hit_body: StaticBody3D) -> StringName:
	if hit_body == null or not hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
		return &""
	var kind: StringName = hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
	if kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE or kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
		return kind
	return &""


## Raycast only against gizmo (axes + close). Use when manipulation active so cortical areas/plates cannot block.
func _raycast_gizmo(ray_query: PhysicsRayQueryParameters3D) -> Dictionary:
	var gizmo_query := PhysicsRayQueryParameters3D.new()
	gizmo_query.from = ray_query.from
	gizmo_query.to = ray_query.to
	gizmo_query.collision_mask = UI_BrainMonitor_RuntimeTransformGizmo.GIZMO_AXIS_LAYER | UI_BrainMonitor_RuntimeTransformGizmo.CLOSE_LAYER
	gizmo_query.collide_with_areas = false
	gizmo_query.collide_with_bodies = true
	gizmo_query.hit_from_inside = true
	return _scene._world_3D.direct_space_state.intersect_ray(gizmo_query)


func is_transform_manipulation_active() -> bool:
	return _manipulation_active


## True while the gizmo moves the preview of an area or circuit that is about to be created.
func is_placing_new() -> bool:
	return _manipulation_active and _manipulation_external_accept.is_valid()


## Enter and Escape for a move or resize arrive through UIManager: this container gets no unhandled keys
## while the 3D view is focused.
func confirm_transform_manipulation() -> void:
	_finish_manipulation_drag_and_confirm()


func cancel_transform_manipulation() -> void:
	if _manipulation_active:
		_cancel_manipulation()


## Stops a move or resize of something that has just been deleted.
func cancel_if_moving_any_of(gone: Array) -> void:
	if not _manipulation_active:
		return
	if _manipulation_area in gone or _manipulation_region in gone \
			or _manipulation_other_circuits.keys().any(func(circuit: Variant) -> bool: return circuit in gone) \
			or _manipulation_group_start_positions.keys().any(func(area: Variant) -> bool: return area in gone) \
			or _manipulation_explicit_members.any(func(area: AbstractCorticalArea) -> bool: return area in gone):
		_cancel_manipulation()


## World-space AABB of the object(s) being manipulated (anchor preview, region preview, group previews).
func _compute_manipulation_target_world_aabb() -> AABB:
	var have := false
	var merged := AABB()
	if _manipulation_preview != null and is_instance_valid(_manipulation_preview):
		var a := _scene.scene_bounds.compute_world_aabb(_manipulation_preview)
		if a.size != Vector3.ZERO or !a.position.is_equal_approx(Vector3.ZERO):
			merged = a if !have else merged.merge(a)
			have = true
	if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
		var ar := _scene.scene_bounds.compute_world_aabb(_manipulation_region_preview)
		if ar.size != Vector3.ZERO or !ar.position.is_equal_approx(Vector3.ZERO):
			merged = ar if !have else merged.merge(ar)
			have = true
	for gp in _manipulation_group_previews.values():
		if gp == null or not is_instance_valid(gp):
			continue
		var ag := _scene.scene_bounds.compute_world_aabb(gp)
		if ag.size != Vector3.ZERO or !ag.position.is_equal_approx(Vector3.ZERO):
			merged = ag if !have else merged.merge(ag)
			have = true
	return merged if have else AABB()


## During relocation/resize gizmo: preserve camera orientation; only push the camera back along the
## anchor-to-camera ray if the manipulation AABB no longer fits in the current frustum.
func _nudge_camera_distance_for_manipulation_if_needed() -> void:
	if _scene._pancake_cam == null or not _manipulation_active:
		return
	if _manipulation_dragging:
		return # the view must stand still under the pointer: a jump also ended the drag, which is measured from where it began
	var aabb := _compute_manipulation_target_world_aabb()
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center: Vector3 = aabb.get_center()
	var cam_pos: Vector3 = _scene._pancake_cam.global_position
	var to_cam: Vector3 = cam_pos - center
	var len_sq: float = to_cam.length_squared()
	if len_sq < 1e-8:
		return
	var view_dir: Vector3 = to_cam.normalized()
	var cam_up: Vector3 = _scene._pancake_cam.global_transform.basis.y.normalized()
	if absf(cam_up.dot(view_dir)) > 0.98:
		cam_up = Vector3.UP
		if absf(cam_up.dot(view_dir)) > 0.98:
			cam_up = Vector3.RIGHT
	var fov_used: float = _scene._pancake_cam.fov
	if fov_used < 5.0:
		fov_used = 70.0
	var vfov_rad: float = deg_to_rad(fov_used)
	var vp_size := _scene._pancake_cam.get_viewport().get_visible_rect().size
	var aspect: float = vp_size.x / max(1.0, vp_size.y)
	var hfov_rad: float = 2.0 * atan(tan(vfov_rad * 0.5) * aspect)
	var required: float = _scene.framing.compute_frame_distance_for_aabb_from_orientation(
		aabb, vfov_rad, hfov_rad, view_dir, cam_up
	)
	var current: float = sqrt(len_sq)
	# Small epsilon avoids jitter when already barely fits.
	if required <= current * 1.002:
		return
	_scene._pancake_cam.global_position = center + view_dir * required


## A location was typed for a preview: everything comes into view when the preview is not in it.
func _reframe_if_manipulation_near_viewport_edge() -> void:
	if _scene._pancake_cam == null or not _manipulation_active or _manipulation_dragging:
		return # during a drag the view must stand still under the pointer
	var aabb := _compute_manipulation_target_world_aabb()
	if aabb.size == Vector3.ZERO or (aabb.size.x + aabb.size.y + aabb.size.z) < 0.01:
		return
	var center := aabb.get_center()
	if _scene._pancake_cam.is_position_behind(center) \
			or not _scene._pancake_cam.get_viewport().get_visible_rect().has_point(_scene._pancake_cam.unproject_position(center)):
		_scene.framing.auto_frame_camera_to_objects()
	else:
		slide_handles_into_view()


const HANDLES_ROOM := {"left": 60.0, "top": 130.0, "right": 115.0, "bottom": 110.0} ## Pixels that the arrows, the tick and the cross take around the middle. More would move the view without need

## In a narrow view the arrows or the tick can be past the edge. The camera moves sideways just as far as they need.
func slide_handles_into_view() -> void:
	if not _manipulation_active or _manipulation_dragging or _manipulation_gizmo == null or not is_instance_valid(_manipulation_gizmo):
		return
	var cam: Camera3D = _scene._pancake_cam
	var middle: Vector3 = _manipulation_gizmo.global_position
	if cam.is_position_behind(middle):
		return
	var view: Vector2 = cam.get_viewport().get_visible_rect().size
	var room: float = BV.UI.theming.loaded_theme_scale.x if BV.UI != null and BV.UI.theming != null else 1.0
	var least := Vector2(HANDLES_ROOM["left"], HANDLES_ROOM["top"]) * room
	var most := view - Vector2(HANDLES_ROOM["right"], HANDLES_ROOM["bottom"]) * room
	if least.x > most.x or least.y > most.y:
		return
	var at := cam.unproject_position(middle)
	var wanted := at.clamp(least, most)
	if wanted.distance_to(at) < 1.0:
		return
	var depth: float = (middle - cam.global_position).dot(-cam.global_transform.basis.z)
	var untouched: bool = cam.global_transform.is_equal_approx(_scene.framing.framed_as)
	_scene.framing.shift_camera(cam.project_position(at, depth) - cam.project_position(wanted, depth))
	if untouched: # the user did not move the view, so it still follows what is added
		_scene.framing.framed_as = cam.global_transform
	_update_manipulation_gizmo_transform()


var _watched: GenomeObject = null

## A position typed in the panel, or an undo, wins over the arrows: they would stay behind at the old place.
## A move made here ends its session before it changes the position.
func _end_when_moved_elsewhere(what: GenomeObject) -> void:
	if is_instance_valid(_watched) and _watched.coordinates_3D_updated.is_connected(_on_moved_elsewhere):
		_watched.coordinates_3D_updated.disconnect(_on_moved_elsewhere)
	_watched = what
	_watched.coordinates_3D_updated.connect(_on_moved_elsewhere)


func _on_moved_elsewhere(_to: Vector3i) -> void:
	if _manipulation_active and not _manipulation_external_preview_mode and _watched != null and _watched in [_manipulation_area, _manipulation_region]:
		_end_manipulation_session(true)


## Starts a runtime manipulation session (move or resize) for a cortical area.
## Visuals: uses existing InteractivePreview + warning coloring.
## Persist: on mouse release, prompts confirmation and then calls FEAGI API update.
func start_cortical_area_manipulation(area: AbstractCorticalArea, mode: MANIPULATION_MODE) -> void:
	if area == null:
		return
	if _manipulation_active and _manipulation_area == area and _manipulation_mode == mode and not _manipulation_external_preview_mode and _manipulation_explicit_members.is_empty():
		return # pressed again: go on from where it is
	# One session at a time
	if _manipulation_active:
		_end_manipulation_session(true)

	_manipulation_active = true
	_manipulation_mode = mode
	_manipulation_area = area
	_end_when_moved_elsewhere(area)
	_manipulation_shift = _scene.compact_view.shift_of(area)
	_manipulation_start_pos = area.coordinates_3D + _manipulation_shift
	_manipulation_start_dims = area.dimensions_3D
	_manipulation_current_pos = _manipulation_start_pos
	_manipulation_current_dims = _manipulation_start_dims
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_start_param = 0.0
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	_manipulation_explicit_members.clear()

	_manipulation_preview = _scene.preview_placement.create_preview(
		_manipulation_start_pos,
		area.dimensions_3D,
		false,
		area.cortical_type,
		area,
		false,  # do not auto-frame on create during manipulation (gizmo already placed)
		false,  # no full auto-frame on drag (preserves camera angle); see _nudge_camera_distance_for_manipulation_if_needed
		true
	)
	_update_manipulation_position_label()

	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(
		UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE if mode == MANIPULATION_MODE.MOVE else UI_BrainMonitor_RuntimeTransformGizmo.MODE.RESIZE
	)
	_scene._node_3D_root.add_child(_manipulation_gizmo)

	_update_manipulation_gizmo_transform()
	slide_handles_into_view.call_deferred()
	_update_manipulation_capacity_warning()
	if _scene._pancake_cam != null and not _scene._pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_scene._pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)

	# Keep gizmo pinned as preview moves/resizes.
	# Lambdas stored so they can be explicitly disconnected before the preview is freed,
	# preventing "Lambda capture at index 0 was freed" when call_deferred fires after session end.
	_manipulation_moved_cb = func(p: Vector3i):
		_manipulation_current_pos = p
		_update_manipulation_group_previews(p)
		_update_manipulation_gizmo_transform()
		_lines_follow()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_preview.user_moved_preview.connect(_manipulation_moved_cb)
	_lines_follow.call_deferred() # once the others that move along are known
	_manipulation_resized_cb = func(d: Vector3i):
		_manipulation_current_dims = d
		_update_manipulation_group_resize_previews(d)
		_update_manipulation_capacity_warning()
		_update_manipulation_gizmo_transform()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_preview.user_resized_preview.connect(_manipulation_resized_cb)
	if mode == MANIPULATION_MODE.RESIZE and _is_isvi_peripheral(area):
		_setup_manipulation_group_previews(area)


## Starts a runtime manipulation session for multiple cortical areas selected by the user.
## Uses one anchor area plus group previews so a single gizmo can move all selected areas together.
func start_cortical_area_multi_manipulation(areas: Array[AbstractCorticalArea], mode: MANIPULATION_MODE = MANIPULATION_MODE.MOVE) -> void:
	if areas.is_empty():
		return
	var unique_areas: Array[AbstractCorticalArea] = []
	for area in areas:
		if area == null:
			continue
		if area not in unique_areas:
			unique_areas.append(area)
	if unique_areas.is_empty():
		return
	# Multi-area 3D manipulation currently supports MOVE only.
	if mode != MANIPULATION_MODE.MOVE:
		mode = MANIPULATION_MODE.MOVE
	var anchor_area: AbstractCorticalArea = unique_areas[0]
	start_cortical_area_manipulation(anchor_area, mode)
	if not _manipulation_active:
		return
	_manipulation_explicit_members = unique_areas.duplicate()
	# Override group members with explicit user selection instead of unit/subunit auto-grouping.
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	for member in unique_areas:
		if member == anchor_area:
			continue
		_manipulation_group_start_positions[member] = member.coordinates_3D + _scene.compact_view.shift_of(member)
		var preview: UI_BrainMonitor_InteractivePreview = _scene.preview_placement.create_preview(
			_manipulation_group_start_positions[member],
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false,
			true
		)
		_manipulation_group_previews[member] = preview


## Moves circuits and areas together with one gizmo.
func start_group_manipulation(objects: Array[GenomeObject]) -> void:
	var areas: Array[AbstractCorticalArea] = []
	var circuits: Array[BrainRegion] = []
	for object in objects:
		if object is AbstractCorticalArea and object not in areas:
			areas.append(object)
		elif object is BrainRegion and object not in circuits and not object.is_root_region():
			circuits.append(object)
	if circuits.is_empty():
		start_cortical_area_multi_manipulation(areas)
		return
	start_brain_region_manipulation(circuits[0])
	if not _manipulation_active:
		return
	for circuit in circuits.slice(1):
		var drawn := _drawn_circuit(circuit)
		_manipulation_other_circuits[circuit] = drawn.display_offset() if drawn != null else Vector3i.ZERO
		if drawn != null:
			drawn.set_collision_enabled(false)
	_manipulation_explicit_members = areas
	for area in areas:
		_manipulation_group_start_positions[area] = area.coordinates_3D + _scene.compact_view.shift_of(area)
		_manipulation_group_previews[area] = _scene.preview_placement.create_preview(
			_manipulation_group_start_positions[area], area.dimensions_3D, false, area.cortical_type, area, false, false, true)


func _drawn_circuit(circuit: BrainRegion) -> UI_BrainMonitor_BrainRegion3D:
	var drawn: Variant = _scene._brain_region_visualizations_by_ID.get(circuit.region_ID, null)
	return drawn if is_instance_valid(drawn) else null


## Starts 3D move for FEAGI invariant core areas as one row: previews move together; only power coordinates are saved to FEAGI.
func start_core_cluster_cortical_manipulation(trigger_area: AbstractCorticalArea) -> void:
	if trigger_area == null:
		return
	var modulators: Array[AbstractCorticalArea] = _scene.core_plates._collect_modulator_row_areas()
	var layout_modulators: Array[AbstractCorticalArea] = []
	var modulator_layout: Dictionary = _scene.core_plates._modulator_row_layout()
	for mod_id in modulator_layout.keys():
		layout_modulators.append(_scene._find_area_in_array_by_id(modulators, mod_id))
	var power: AbstractCorticalArea = _scene.core_plates._find_power_core_area_in_cache() if _scene.core_plates._can_apply_core_cluster_layout() else null
	var anchor: AbstractCorticalArea = power
	var members: Array[AbstractCorticalArea] = []
	if power != null:
		members = _scene.core_plates._collect_present_core_cluster_areas_ordered()
	elif trigger_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and not layout_modulators.is_empty():
		# No power anchor (child tab or power missing): the first modulator carries the row.
		anchor = layout_modulators[0]
	members.append_array(layout_modulators)
	if anchor == null or members.size() <= 1:
		start_cortical_area_manipulation(trigger_area, MANIPULATION_MODE.MOVE)
		return
	start_cortical_area_manipulation(anchor, MANIPULATION_MODE.MOVE)
	if not _manipulation_active:
		return
	_manipulation_is_core_cluster = true
	_manipulation_explicit_members = members.duplicate()
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_group_start_positions.clear()
	_clear_manipulation_group_previews()
	for member in members:
		if member == anchor:
			continue
		var start_pos: Vector3i
		if modulator_layout.has(member.cortical_ID):
			start_pos = modulator_layout[member.cortical_ID]
		else:
			start_pos = AbstractCorticalArea.core_cluster_computed_feagi_position(
				member.cortical_ID, anchor.coordinates_3D)
		start_pos += _manipulation_shift
		_manipulation_group_start_positions[member] = start_pos
		var preview: UI_BrainMonitor_InteractivePreview = _scene.preview_placement.create_preview(
			start_pos,
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false,
			true
		)
		_manipulation_group_previews[member] = preview


## Starts a runtime manipulation session for a brain region (move plates in 3D).
## Shares gizmo and drag logic with cortical area; only preview type and apply differ.
func start_brain_region_manipulation(region: BrainRegion) -> void:
	if region == null or region.is_root_region():
		if region != null and region.is_root_region():
			BV.NOTIF.add_notification("Root circuit cannot be relocated.")
		return
	if _manipulation_active:
		_end_manipulation_session(true)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = region
	_end_when_moved_elsewhere(region)
	_manipulation_area = null
	_manipulation_preview = null
	var circuit: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	_manipulation_shift = circuit.display_offset() if circuit != null and is_instance_valid(circuit) else Vector3i.ZERO
	_manipulation_start_pos = region.coordinates_3D + _manipulation_shift
	_manipulation_current_pos = _manipulation_start_pos
	_manipulation_group_anchor_pos = _manipulation_start_pos
	_manipulation_region_preview = _scene.preview_placement.create_brain_region_preview(
		region,
		_manipulation_start_pos,
		false,
		false,
		true
	)
	var region_frame: Node3D = _scene._brain_region_visualizations_by_ID.get(region.region_ID, null)
	if region_frame != null and is_instance_valid(region_frame): # the circuit itself is what moves on screen
		_manipulation_region_preview.visible = false
		if region_frame.has_method("set_collision_enabled"):
			region_frame.set_collision_enabled(false)
	if _scene._pancake_cam != null:
		_scene._pancake_cam.current = true
	_update_manipulation_position_label()
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_scene._node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	slide_handles_into_view.call_deferred()
	if _scene._pancake_cam != null and not _scene._pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_scene._pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)
	_manipulation_moved_cb = func(p: Vector3i):
		_manipulation_current_pos = p
		if is_instance_valid(circuit):
			circuit.set_display_offset(p - region.coordinates_3D)
		_update_manipulation_group_previews(p)
		_lines_follow()
		_update_manipulation_gizmo_transform()
		call_deferred("_nudge_camera_distance_for_manipulation_if_needed")
	_manipulation_region_preview.user_moved_preview.connect(_manipulation_moved_cb)


## Starts relocate gizmo for an externally managed brain-region preview (e.g., Create New Circuit window).
## This session is preview-only and does NOT apply FEAGI updates on click/enter.
func start_brain_region_preview_relocation(preview: UI_BrainMonitor_BrainRegionPreview, initial_pos: Vector3i, on_position_changed: Callable = Callable(), on_accept: Callable = Callable(), on_cancel: Callable = Callable()) -> void:
	_start_external_preview_relocation(preview, true, initial_pos, on_position_changed)
	_manipulation_external_accept = on_accept
	_manipulation_external_cancel = on_cancel


## Stops preview-only relocation gizmo session for the given preview without deleting that preview node.
func stop_brain_region_preview_relocation(preview: UI_BrainMonitor_BrainRegionPreview) -> void:
	_stop_external_preview_relocation(preview, true)


## Starts relocate gizmo for an externally managed cortical-area preview (Create Cortical Area window).
## Preview-only session: moves preview and emits callback, but never applies FEAGI updates.
func start_cortical_preview_relocation(preview: UI_BrainMonitor_InteractivePreview, initial_pos: Vector3i, on_position_changed: Callable = Callable(), on_accept: Callable = Callable(), on_cancel: Callable = Callable()) -> void:
	_start_external_preview_relocation(preview, false, initial_pos, on_position_changed)
	_reframe_if_manipulation_near_viewport_edge.call_deferred()
	_manipulation_external_accept = on_accept
	_manipulation_external_cancel = on_cancel


## Stops preview-only relocation gizmo session for the given cortical preview without deleting preview node.
func stop_cortical_preview_relocation(preview: UI_BrainMonitor_InteractivePreview) -> void:
	_stop_external_preview_relocation(preview, false)


## Shared start path for externally managed preview relocation (circuit + cortical).
func _start_external_preview_relocation(preview: Node, is_region_preview: bool, initial_pos: Vector3i, on_position_changed: Callable = Callable()) -> void:
	if preview == null or not is_instance_valid(preview):
		return
	if _manipulation_active:
		_end_manipulation_session(true)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = null
	_manipulation_area = null
	_manipulation_preview = null
	_manipulation_region_preview = null
	if is_region_preview:
		_manipulation_region_preview = preview as UI_BrainMonitor_BrainRegionPreview
	else:
		_manipulation_preview = preview as UI_BrainMonitor_InteractivePreview
	_manipulation_external_preview_mode = true
	_manipulation_external_position_changed = on_position_changed
	_manipulation_start_pos = initial_pos
	_manipulation_current_pos = initial_pos
	_manipulation_group_anchor_pos = initial_pos
	if _scene._pancake_cam != null:
		_scene._pancake_cam.current = true
	_update_manipulation_position_label()
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_scene._node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	if _scene._pancake_cam != null and not _scene._pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_scene._pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)
	if preview.has_signal("user_moved_preview"):
		_manipulation_moved_cb = func(p: Vector3i):
			_manipulation_current_pos = p
			_update_manipulation_gizmo_transform()
			call_deferred("_reframe_if_manipulation_near_viewport_edge")
			if _manipulation_external_position_changed.is_valid():
				_manipulation_external_position_changed.call(p)
		preview.user_moved_preview.connect(_manipulation_moved_cb)


## Shared stop path for externally managed preview relocation (circuit + cortical).
func _stop_external_preview_relocation(preview: Node, is_region_preview: bool) -> void:
	if preview == null:
		return
	if is_region_preview:
		if _manipulation_region_preview != preview:
			return
	else:
		if _manipulation_preview != preview:
			return
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_active = false
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_area = null
	_manipulation_region = null
	# Safety: ensure camera pan is restored if session ends while dragging.
	if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
		_scene._pancake_cam.call("set_tank_pan_enabled", true)
	if is_instance_valid(_manipulation_gizmo):
		_manipulation_gizmo.queue_free()
	_manipulation_gizmo = null
	# Disconnect stored lambda from the externally managed preview before releasing the reference;
	# prevents "Lambda capture freed" if a deferred call fires after the session ends.
	if _manipulation_moved_cb.is_valid():
		if is_instance_valid(_manipulation_preview) and _manipulation_preview.has_signal("user_moved_preview") and _manipulation_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
		if is_instance_valid(_manipulation_region_preview) and _manipulation_region_preview.has_signal("user_moved_preview") and _manipulation_region_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_region_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_external_preview_mode = false
	_manipulation_external_position_changed = Callable()
	_manipulation_external_accept = Callable()
	_manipulation_external_cancel = Callable()
	_manipulation_moved_cb = Callable()
	_manipulation_resized_cb = Callable()
	_clear_manipulation_group_previews()
	_manipulation_group_start_positions.clear()
	_manipulation_group_anchor_pos = Vector3i.ZERO
	_manipulation_explicit_members.clear()
	_manipulation_is_core_cluster = false
	if _scene._UI_layer_for_BM and _scene._UI_layer_for_BM.has_method("clear_manipulation_position"):
		_scene._UI_layer_for_BM.clear_manipulation_position()


## Cancel manipulation: reset to original position, do not save.
func _cancel_manipulation() -> void:
	if _manipulation_external_preview_mode and _manipulation_external_cancel.is_valid():
		_manipulation_external_cancel.call()
		return
	var moved := _what_is_moved()
	_end_manipulation_session(true)
	_tell_real_places(moved) # at once: this view may be closing


func _end_manipulation_session(clear_nodes: bool) -> void:
	var moved := _what_is_moved()
	var previews_belong_to_a_window := _manipulation_external_preview_mode # which frees them when it closes
	_manipulation_external_preview_mode = false
	_manipulation_external_position_changed = Callable()
	_manipulation_external_accept = Callable()
	_manipulation_external_cancel = Callable()
	_manipulation_dragging = false
	_manipulation_axis = -1
	_manipulation_active = false
	var shift: Vector3i = _manipulation_shift
	_manipulation_shift = Vector3i.ZERO
	_manipulation_mode = MANIPULATION_MODE.MOVE
	var region_to_restore: BrainRegion = _manipulation_region
	var plate_to_restore: UI_BrainMonitor_BrainRegion3D = _manipulation_plate_pair
	var plate_start: Vector3i = _manipulation_plate_start
	_manipulation_plate_pair = null
	_manipulation_plate_uuid = ""
	if clear_nodes and plate_to_restore != null and is_instance_valid(plate_to_restore):
		plate_to_restore.move_io_pair_anchor(plate_start)
	_manipulation_area = null
	_manipulation_region = null
	_clear_manipulation_group_previews()
	for circuit: BrainRegion in _manipulation_other_circuits:
		var drawn := _drawn_circuit(circuit)
		if drawn != null:
			drawn.set_collision_enabled(true)
			drawn.set_display_offset(_manipulation_other_circuits[circuit])
	_manipulation_other_circuits.clear()
	# Safety: ensure camera pan is restored if session ends while dragging.
	if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
		_scene._pancake_cam.call("set_tank_pan_enabled", true)
	# Disconnect stored lambdas before freeing previews; prevents "Lambda capture freed" errors
	# when call_deferred calls queued by the lambda fire after the session ends.
	if is_instance_valid(_manipulation_preview):
		if _manipulation_moved_cb.is_valid() and _manipulation_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
		if _manipulation_resized_cb.is_valid() and _manipulation_preview.user_resized_preview.is_connected(_manipulation_resized_cb):
			_manipulation_preview.user_resized_preview.disconnect(_manipulation_resized_cb)
	if is_instance_valid(_manipulation_region_preview):
		if _manipulation_moved_cb.is_valid() and _manipulation_region_preview.user_moved_preview.is_connected(_manipulation_moved_cb):
			_manipulation_region_preview.user_moved_preview.disconnect(_manipulation_moved_cb)
	if clear_nodes:
		if is_instance_valid(_manipulation_preview) and not previews_belong_to_a_window:
			_manipulation_preview.queue_free()
		if is_instance_valid(_manipulation_region_preview) and not previews_belong_to_a_window:
			_manipulation_region_preview.queue_free()
		if is_instance_valid(_manipulation_gizmo):
			_manipulation_gizmo.queue_free()
		if region_to_restore != null:
			var region_frame: Node3D = _scene._brain_region_visualizations_by_ID.get(region_to_restore.region_ID, null)
			if region_frame != null and is_instance_valid(region_frame):
				if region_frame.has_method("set_collision_enabled"):
					region_frame.set_collision_enabled(true)
				if region_frame is UI_BrainMonitor_BrainRegion3D:
					region_frame.set_display_offset(shift)
	if _scene._UI_layer_for_BM and _scene._UI_layer_for_BM.has_method("clear_manipulation_position"):
		_scene._UI_layer_for_BM.clear_manipulation_position()
	_drop_line_wishes()
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_gizmo = null
	_manipulation_group_start_positions.clear()
	_manipulation_group_anchor_pos = Vector3i.ZERO
	_manipulation_explicit_members.clear()
	_manipulation_is_core_cluster = false
	_manipulation_moved_cb = Callable()
	_manipulation_resized_cb = Callable()
	_tell_real_places.call_deferred(moved) # a finished move is in the cache by then, a cancelled one never was
	ended.emit()


## How far an area is from its place on screen while it is being moved. Its connection lines go along.
func dragged_by(area_id: StringName) -> Vector3:
	if not _manipulation_active or _manipulation_external_preview_mode or _manipulation_mode != MANIPULATION_MODE.MOVE or not _line_wishes.has(area_id):
		return Vector3.ZERO
	var by: Vector3i = _manipulation_current_pos - _manipulation_group_anchor_pos
	return Vector3(by.x, by.y, -by.z)


func shown_drag() -> Vector3:
	return Vector3.ZERO if _line_wishes.is_empty() else dragged_by(_line_wishes.keys()[0])


## The lines of what is being moved show, wherever the pointer is, and follow it.
func _lines_follow() -> void:
	var renderer := _scene.lines.mapping_renderer
	if renderer == null or not _manipulation_active or _manipulation_external_preview_mode:
		return
	var moving: Array = _manipulation_group_previews.keys()
	if _manipulation_area != null:
		moving.append(_manipulation_area)
	for area: AbstractCorticalArea in moving:
		if not _line_wishes.has(area.cortical_ID):
			_line_wishes[area.cortical_ID] = RefCounted.new()
			renderer.request_area(_line_wishes[area.cortical_ID], area.cortical_ID)
	if _manipulation_region != null:
		renderer.request_refresh() # everything inside the circuit moves
	elif not _line_wishes.is_empty():
		var now: Vector3 = dragged_by(_line_wishes.keys()[0])
		if renderer.shift_ends(_line_wishes, now - lines_drawn_at):
			lines_drawn_at = now


func _drop_line_wishes() -> void:
	var renderer := _scene.lines.mapping_renderer
	if renderer != null and is_instance_valid(renderer) and not _line_wishes.is_empty():
		for wish: RefCounted in _line_wishes.values():
			renderer.release_area(wish)
		renderer.request_refresh()
	_line_wishes.clear()


## What the fields in the panels follow. Previews of something new have their own window.
func _what_is_moved() -> Array[GenomeObject]:
	var out: Array[GenomeObject] = []
	if _manipulation_external_preview_mode or not _manipulation_active:
		return out
	if _manipulation_region != null:
		out.append(_manipulation_region)
	elif _manipulation_area != null:
		out.append(_manipulation_area)
	return out


func _tell_real_places(moved: Array[GenomeObject]) -> void:
	for object in moved:
		if object is AbstractCorticalArea:
			BV.UI.views.being_moved.emit(object, object.coordinates_3D, object.dimensions_3D)
		elif object is BrainRegion:
			BV.UI.views.being_moved.emit(object, object.coordinates_3D, Vector3i.ZERO)


## The view closes with a move that was not confirmed. The numbers in the panels go back.
func forget_unfinished() -> void:
	_tell_real_places(_what_is_moved())


## The drag so far, for the numbers in the panels.
func tell_shown_places() -> void:
	for object in _what_is_moved():
		BV.UI.views.being_moved.emit(object, _manipulation_current_pos - _manipulation_shift, _manipulation_current_dims)


func _setup_manipulation_group_previews(area: AbstractCorticalArea) -> void:
	var members: Array[AbstractCorticalArea] = _scene._get_unit_group_members_in_same_region(area)
	if members.size() <= 1:
		return
	var is_peripheral_resize := _manipulation_mode == MANIPULATION_MODE.RESIZE and _is_isvi_peripheral(area)
	for member in members:
		if member == area:
			continue
		if is_peripheral_resize:
			member.ensure_unit_subunit_ids_from_cortical_id()
			if member.subunit_id == 4:
				continue
		_manipulation_group_start_positions[member] = member.coordinates_3D + _scene.compact_view.shift_of(member)
		var preview: UI_BrainMonitor_InteractivePreview = _scene.preview_placement.create_preview(
			_manipulation_group_start_positions[member],
			member.dimensions_3D,
			false,
			member.cortical_type,
			member,
			false,
			false,
			true
		)
		_manipulation_group_previews[member] = preview


func _update_manipulation_group_previews(current_pos: Vector3i) -> void:
	for circuit: BrainRegion in _manipulation_other_circuits:
		var drawn := _drawn_circuit(circuit)
		if drawn != null:
			drawn.set_display_offset(_manipulation_other_circuits[circuit] + current_pos - _manipulation_group_anchor_pos)
	if _manipulation_group_previews.is_empty():
		return
	var delta = current_pos - _manipulation_group_anchor_pos
	for member in _manipulation_group_previews.keys():
		var preview: UI_BrainMonitor_InteractivePreview = _manipulation_group_previews[member]
		if preview == null or not is_instance_valid(preview):
			continue
		var start_pos: Vector3i = _manipulation_group_start_positions.get(member, member.coordinates_3D)
		preview.set_new_position(start_pos + delta)


## Updates group previews during resize (peripheral ISVI).
func _update_manipulation_group_resize_previews(new_dims: Vector3i) -> void:
	if _manipulation_group_previews.is_empty():
		return
	if _manipulation_mode != MANIPULATION_MODE.RESIZE:
		return
	for preview in _manipulation_group_previews.values():
		if preview == null or not is_instance_valid(preview):
			continue
		preview.set_new_dimensions(new_dims)


func _clear_manipulation_group_previews() -> void:
	for preview in _manipulation_group_previews.values():
		if preview != null and is_instance_valid(preview):
			preview.queue_free()
	_manipulation_group_previews.clear()


func _is_classifier_stamp_manipulation() -> bool:
	if _manipulation_area != null and _manipulation_area.is_classifier_sample_memory():
		return true
	if _manipulation_preview != null and _manipulation_preview.has_method("is_classifier_stamp_preview"):
		return _manipulation_preview.is_classifier_stamp_preview()
	return false


## Classifier stamp relocate gizmo sits below the area name (same rule as region previews under titles).
func _classifier_stamp_manipulation_gizmo_global_pos(body: StaticBody3D, axis_len: float) -> Vector3:
	var offset_x: float = (body.scale.x * 0.5) + (axis_len * 0.5)
	var half_y: float = absf(body.scale.y) * 0.5
	var label_center_y: float = DirectPointsRendererLib.friendly_name_label_center_y_from_volume_center(
		body.global_position.y,
		half_y
	)
	var label_half_height: float = UI_BrainMonitor_3DScene.SceneLabel3DLib.AREA_NAME_VISUAL_SCALE * 0.5
	var gizmo_y: float = (
		label_center_y
		- label_half_height
		- CLASSIFIER_STAMP_GIZMO_CLEARANCE_BELOW_LABEL
		- axis_len * CLASSIFIER_STAMP_GIZMO_AXIS_VERTICAL_INSET
	)
	return Vector3(body.global_position.x + offset_x, gizmo_y, body.global_position.z)


func _update_manipulation_gizmo_transform() -> void:
	if not _manipulation_active or _manipulation_gizmo == null:
		return
	if _manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair):
		var plate_anchor: Vector3 = _manipulation_plate_pair.global_position
		var plate_scale: float = _get_gizmo_scale_for_camera(plate_anchor)
		_manipulation_gizmo.scale = Vector3.ONE * plate_scale
		var plate_axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
		plate_axis_len *= plate_scale
		_manipulation_gizmo.global_position = plate_anchor
		if _scene._pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
			_update_gizmo_action_handles(plate_axis_len)
		return
	# Brain region path (shared gizmo logic; different anchor source)
	if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
		var anchor: Vector3 = _manipulation_region_preview.get_manipulation_gizmo_anchor_global()
		var gizmo_scale: float = _get_gizmo_scale_for_camera(anchor)
		_manipulation_gizmo.scale = Vector3.ONE * gizmo_scale
		var axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
		axis_len *= gizmo_scale
		_manipulation_gizmo.global_position = anchor
		if _scene._pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
			_update_gizmo_action_handles(axis_len)
		return
	# Cortical area path (unchanged)
	if _manipulation_preview == null:
		return
	var body := _scene.preview_placement.get_preview_static_body(_manipulation_preview)
	if body == null:
		return
	var base_axis_len: float = _manipulation_gizmo.get_axis_length() if _manipulation_gizmo.has_method("get_axis_length") else 0.0
	var gizmo_scale: float = _get_gizmo_scale_for_camera(body.global_position)
	var axis_len: float = base_axis_len * gizmo_scale
	# Two passes: placement depends on axis_len, so rescale at the placed position.
	for _pass in range(2):
		_manipulation_gizmo.scale = Vector3.ONE * gizmo_scale
		axis_len = base_axis_len * gizmo_scale
		if _is_classifier_stamp_manipulation():
			_manipulation_gizmo.global_position = _classifier_stamp_manipulation_gizmo_global_pos(body, axis_len)
		else:
			var offset_x: float = (body.scale.x * 0.5) + (axis_len * 0.5)
			_manipulation_gizmo.global_position = body.global_position + Vector3(offset_x, 0.0, 0.0)
		if _pass == 0:
			gizmo_scale = _get_gizmo_scale_for_camera(_manipulation_gizmo.global_position)
	if _scene._pancake_cam != null and _manipulation_gizmo.has_method("update_close_handle"):
		_update_gizmo_action_handles(axis_len)


func _update_gizmo_action_handles(axis_len: float) -> void:
	if _scene._pancake_cam == null or _manipulation_gizmo == null or not _manipulation_gizmo.has_method("update_close_handle"):
		return
	var camera_pos: Vector3 = _scene._pancake_cam.global_position
	var toward_camera := (camera_pos - _manipulation_gizmo.global_position).normalized()
	var base_world_pos := _manipulation_gizmo.global_position + Vector3(0.0, -axis_len * 0.7, 0.0) + toward_camera * (axis_len * 0.6)
	var camera_right: Vector3 = _scene._pancake_cam.global_transform.basis.x.normalized()
	var side_dir: Vector3 = camera_right - toward_camera * camera_right.dot(toward_camera)
	if side_dir.length_squared() < 0.000001:
		side_dir = toward_camera.cross(Vector3.UP).normalized()
	if side_dir.length_squared() < 0.000001:
		side_dir = Vector3.RIGHT
	side_dir = side_dir.normalized()
	var side_offset := side_dir * (axis_len * 0.30)
	var close_world_pos := base_world_pos - side_offset
	var accept_world_pos := base_world_pos + side_offset
	if _manipulation_gizmo.has_method("update_action_handles"):
		_manipulation_gizmo.update_action_handles(close_world_pos, accept_world_pos, camera_pos)
	else:
		_manipulation_gizmo.update_close_handle(close_world_pos, camera_pos)


func _get_gizmo_scale_for_camera(target_pos: Vector3) -> float:
	if _scene._pancake_cam == null:
		return 1.0
	var ui_scale: float = 1.0
	if BV != null and BV.UI != null and BV.UI.theming.loaded_theme_scale.x > 0.0:
		ui_scale = BV.UI.theming.loaded_theme_scale.x
	return UI_BrainMonitor_RuntimeTransformGizmo.screen_constant_scale(
		_manipulation_gizmo.get_axis_length() if _manipulation_gizmo != null else 0.0,
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS_SCREEN_LENGTH_PX,
		ui_scale,
		_scene._pancake_cam.world_units_per_pixel_at(target_pos)
	)


func _update_manipulation_capacity_warning() -> void:
	if not _manipulation_active or _manipulation_preview == null:
		return
	if _manipulation_mode != MANIPULATION_MODE.RESIZE:
		_manipulation_preview.set_warning_state(false)
		return
	var body := _scene.preview_placement.get_preview_static_body(_manipulation_preview)
	if body == null:
		return
	var new_dims := Vector3i(int(round(body.scale.x)), int(round(body.scale.y)), int(round(body.scale.z)))
	new_dims.x = max(1, new_dims.x)
	new_dims.y = max(1, new_dims.y)
	new_dims.z = max(1, new_dims.z)
	_manipulation_preview.set_warning_state(_would_overflow_capacity(new_dims))


func _start_manipulation_drag(hit_body: StaticBody3D, bm_input_event: UI_BrainMonitor_InputEvent_Click) -> void:
	var has_preview := _manipulation_has_target()
	if not _manipulation_active or not has_preview or _manipulation_gizmo == null:
		return
	# Prevent camera pan (left-drag) while user is dragging gizmo.
	if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
		_scene._pancake_cam.call("set_tank_pan_enabled", false)
	_manipulation_axis = int(hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS))
	_manipulation_dragging = true
	# Fixed axis origin for the entire drag; the gizmo moves with the preview, so using gizmo position
	# would cause param to shift each frame and produce choppy back-and-forth movement.
	_manipulation_axis_origin = _manipulation_gizmo.global_position
	# IMPORTANT: baseline must come from the current preview state, not the underlying cortical area,
	# because the user may be doing multiple drags before confirming/saving to FEAGI.
	_manipulation_start_pos = _manipulation_current_pos
	_manipulation_start_dims = _manipulation_current_dims
	_manipulation_start_param = _axis_param_from_ray(
		_manipulation_axis_origin,
		_axis_dir_world(_manipulation_axis),
		bm_input_event.get_ray_query()
	)
	# Parallel to the axis: there is no usable drag parameter. Do not start a drag
	# that would later subtract a camera-sized offset from the area location.
	if is_nan(_manipulation_start_param):
		_manipulation_dragging = false
		if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
			_scene._pancake_cam.call("set_tank_pan_enabled", true)
		return
	if _manipulation_gizmo.has_method("set_axis_hovered"):
		_manipulation_gizmo.set_axis_hovered(_manipulation_axis)


## The button was let go, wherever the pointer is then. The move goes on until it is confirmed.
func end_drag() -> void:
	_manipulation_dragging = false
	if _scene._pancake_cam != null:
		_scene._pancake_cam.set_tank_pan_enabled(true)
	_reframe_if_manipulation_near_viewport_edge.call_deferred() # dropped at the edge, the tick or the cross can be past it


func _process_manipulation_drag(bm_hover_event: UI_BrainMonitor_InputEvent_Hover) -> void:
	var has_preview := _manipulation_has_target()
	if not _manipulation_active or not _manipulation_dragging or not has_preview or _manipulation_gizmo == null:
		return
	var axis_dir := _axis_dir_world(_manipulation_axis)
	var ray_query := bm_hover_event.get_ray_query()
	var param := UI_BrainMonitor_RuntimeTransformGizmo.axis_drag_param(
		_manipulation_axis_origin,
		axis_dir,
		ray_query.from,
		ray_query.to
	)
	if is_nan(param):
		return
	var step_delta := int(round(param - _manipulation_start_param))
	if step_delta == 0:
		return
	# One bad sample must not teleport the area. A parallel-axis fallback used to
	# report the camera's X offset (tens of thousands of voxels) as a single step.
	var max_step := 512
	if _scene._pancake_cam != null:
		max_step = int(maxf(512.0, _scene._pancake_cam.global_position.distance_to(_manipulation_axis_origin) * 0.5))
	if absi(step_delta) > max_step:
		return

	# Apply incrementally to avoid snapping back/forth due to rounding jitter in ray projection.
	# After applying, advance the baseline so subsequent hover events are relative to the latest applied state.
	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		var new_pos := _manipulation_current_pos
		match _manipulation_axis:
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
				new_pos.x += step_delta
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
				new_pos.y += step_delta
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
				new_pos.z += step_delta
		_manipulation_current_pos = new_pos
		if _manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair):
			_manipulation_plate_pair.move_io_pair_anchor(new_pos)
		elif _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
			_manipulation_region_preview.update_position_with_new_FEAGI_coordinate(new_pos)
		else:
			_manipulation_preview.set_new_position(new_pos)
		_update_manipulation_position_label()
	else:
		var new_dims := _manipulation_current_dims
		match _manipulation_axis:
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
				new_dims.x = max(1, new_dims.x + step_delta)
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
				new_dims.y = max(1, new_dims.y + step_delta)
			UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
				new_dims.z = max(1, new_dims.z + step_delta)
		_manipulation_current_dims = new_dims
		_manipulation_preview.set_new_dimensions(new_dims)
		_update_manipulation_position_label()

	_manipulation_start_param += float(step_delta)
	_manipulation_start_pos = _manipulation_current_pos
	_manipulation_start_dims = _manipulation_current_dims
	tell_shown_places()


func _update_manipulation_position_label() -> void:
	_scene._ensure_ui_overlay()
	if _scene._UI_layer_for_BM == null:
		return
	# Do not overwrite when mouse is over gizmo (close or axis) - hover handler shows that
	if _is_mouse_over_gizmo():
		return
	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		if _manipulation_region != null and _scene._UI_layer_for_BM.has_method("show_manipulation_position_region"):
			_scene._UI_layer_for_BM.show_manipulation_position_region(_manipulation_region, _manipulation_current_pos - _manipulation_shift)
		elif _manipulation_area != null and _scene._UI_layer_for_BM.has_method("show_manipulation_position"):
			_scene._UI_layer_for_BM.show_manipulation_position(_manipulation_area, _manipulation_current_pos - _manipulation_shift)
	elif _manipulation_mode == MANIPULATION_MODE.RESIZE and _manipulation_area != null and _scene._UI_layer_for_BM.has_method("show_manipulation_dimensions"):
		_scene._UI_layer_for_BM.show_manipulation_dimensions(_manipulation_area, _manipulation_current_dims)


## Applies the move or resize that is being shown.
func _finish_manipulation_drag_and_confirm() -> void:
	if not _manipulation_active:
		return
	_manipulation_dragging = false
	# Re-enable camera pan now that gizmo drag ended.
	if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
		_scene._pancake_cam.call("set_tank_pan_enabled", true)
	# External preview mode (Create windows): commit preview position only, never send FEAGI update.
	if _manipulation_external_preview_mode:
		if _manipulation_external_accept.is_valid():
			_manipulation_external_accept.call()
			return
		# End preview relocation via the dedicated stop path so gizmo/action handles are always freed.
		if _manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview):
			_stop_external_preview_relocation(_manipulation_region_preview, true)
		elif _manipulation_preview != null and is_instance_valid(_manipulation_preview):
			_stop_external_preview_relocation(_manipulation_preview, false)
		elif is_instance_valid(_manipulation_gizmo):
			# Defensive cleanup if preview was freed externally before accept.
			_manipulation_gizmo.queue_free()
			_manipulation_gizmo = null
			_manipulation_active = false
			_manipulation_external_preview_mode = false
			_manipulation_external_position_changed = Callable()
			if _scene._UI_layer_for_BM and _scene._UI_layer_for_BM.has_method("clear_manipulation_position"):
				_scene._UI_layer_for_BM.clear_manipulation_position()
		return
	if _manipulation_plate_pair != null:
		if not is_instance_valid(_manipulation_plate_pair) or FeagiCore == null or FeagiCore.requests == null:
			_end_manipulation_session(true)
			return
		_apply_io_plate_move(_manipulation_current_pos)
		return
	# Cortical area: original guards. Brain region: separate guards.
	if _manipulation_region != null:
		if _manipulation_region_preview == null or not is_instance_valid(_manipulation_region_preview) or FeagiCore == null or FeagiCore.requests == null:
			return
	else:
		if _manipulation_area == null or _manipulation_preview == null or FeagiCore == null or FeagiCore.requests == null:
			return
	var candidate_pos := _manipulation_current_pos - _manipulation_shift
	var candidate_dims := _manipulation_current_dims

	if _manipulation_mode == MANIPULATION_MODE.MOVE:
		if _manipulation_region != null:
			_apply_region_move(candidate_pos)
		else:
			_apply_move(candidate_pos)
		return

	# RESIZE
	if candidate_dims == _manipulation_area.dimensions_3D:
		_end_manipulation_session(true)
		return
	if _would_overflow_capacity(candidate_dims):
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Resize blocked",
			"Cannot apply: resize would exceed NPU capacity.\n\nReduce dimensions or free up neurons elsewhere."
		))
		return
	_apply_resize(candidate_dims)


## The move shows at once. FEAGI is told in the background and the genome is saved after the last edit.
func _apply_move(new_pos: Vector3i) -> void:
	var is_core_cluster: bool = _manipulation_is_core_cluster
	if is_core_cluster and not (AbstractCorticalArea.is_power_area(_manipulation_area.cortical_ID) \
			or _manipulation_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR):
		_end_manipulation_session(true)
		return
	var by: Vector3i = new_pos - _manipulation_area.coordinates_3D
	var areas: Array[AbstractCorticalArea] = [_manipulation_area]
	if _manipulation_explicit_members.size() > 1 and not is_core_cluster:
		areas = _manipulation_explicit_members.duplicate()
	var moves: Dictionary = {}
	var before: Dictionary = {}
	for area in areas:
		before[area] = area.coordinates_3D
		moves[area] = area.coordinates_3D + by
	_end_manipulation_session(true)
	_scene.compact_view.hold_moves(moves)

	var refused: Array[StringName] = await FeagiCore.requests.areas.move_cortical_areas_3D(moves)
	var moved_ids: Array[StringName] = []
	var befores: Array[Vector3i] = []
	var afters: Array[Vector3i] = []
	for area: AbstractCorticalArea in moves:
		if area.cortical_ID not in refused:
			moved_ids.append(area.cortical_ID)
			befores.append(before[area])
			afters.append(moves[area])
	if not moved_ids.is_empty():
		BV.UI.undo.record_position_edit(PositionEdit.cortical_3d_moves("Move", moved_ids, befores, afters))
		FeagiCore.requests.genome.save_genome_soon()
	if is_core_cluster and is_inside_tree():
		_scene.core_plates._refresh_core_cluster_layout()
	if not refused.is_empty():
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed", "FEAGI refused to move %d of %d areas. They are back where they were.\n\n%s" % [refused.size(), moves.size(), ", ".join(refused)]))


func _manipulation_has_target() -> bool:
	return _manipulation_preview != null \
		or (_manipulation_region_preview != null and is_instance_valid(_manipulation_region_preview)) \
		or (_manipulation_plate_pair != null and is_instance_valid(_manipulation_plate_pair))


## Relocate gizmo for an agent IO plate pair. The plate and its areas follow the gizmo live.
func start_io_plate_relocation(pair: UI_BrainMonitor_BrainRegion3D) -> void:
	if pair == null or not pair.has_io_pair_spec():
		return
	var spec: Dictionary = pair.io_pair_spec()
	if not UI_BrainMonitor_3DScene.IOPlatesLib.move_available(spec):
		return
	if _manipulation_active:
		_end_manipulation_session(true)
	_manipulation_active = true
	_manipulation_mode = MANIPULATION_MODE.MOVE
	_manipulation_region = null
	_manipulation_area = null
	_manipulation_preview = null
	_manipulation_region_preview = null
	_manipulation_plate_pair = pair
	_manipulation_plate_uuid = String(spec.get("uuid", ""))
	_manipulation_plate_start = spec["anchor"]
	_manipulation_start_pos = _manipulation_plate_start
	_manipulation_current_pos = _manipulation_plate_start
	_manipulation_group_anchor_pos = _manipulation_plate_start
	if _scene._pancake_cam != null:
		_scene._pancake_cam.current = true
	_manipulation_gizmo = UI_BrainMonitor_RuntimeTransformGizmo.new()
	_manipulation_gizmo.setup(UI_BrainMonitor_RuntimeTransformGizmo.MODE.MOVE)
	_scene._node_3D_root.add_child(_manipulation_gizmo)
	_update_manipulation_gizmo_transform()
	if _scene._pancake_cam != null and not _scene._pancake_cam.camera_user_moved.is_connected(_update_manipulation_gizmo_transform):
		_scene._pancake_cam.camera_user_moved.connect(_update_manipulation_gizmo_transform)


func _apply_io_plate_move(new_pos: Vector3i) -> void:
	var uuid: String = _manipulation_plate_uuid
	var pair: UI_BrainMonitor_BrainRegion3D = _manipulation_plate_pair
	var before: Vector3i = _manipulation_plate_start
	_manipulation_plate_start = new_pos # it stays there while FEAGI is asked
	_end_manipulation_session(true) # first, or a second Enter would send it twice
	var result: FeagiRequestOutput = await FeagiCore.requests.agents.move_io_plates(uuid, new_pos)
	if result.has_errored:
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed",
			"FEAGI rejected the plate move.\n\n%s\n%s" % [details[0], details[1]]
		))
		if is_instance_valid(pair):
			pair.move_io_pair_anchor(before)
		return
	FeagiCore.requests.genome.save_genome_soon()
	BV.UI.genome_saver.unsaved = true
	if is_instance_valid(_scene) and is_inside_tree():
		_scene.io_plates.request_io_plates_refresh()


func _apply_region_move(new_pos: Vector3i) -> void:
	var region: BrainRegion = _manipulation_region
	if not _manipulation_other_circuits.is_empty() or not _manipulation_explicit_members.is_empty():
		await _apply_group_move(new_pos - region.coordinates_3D)
		return
	_end_manipulation_session(true)
	if region == null or region.current_parent_region == null:
		return
	var before: Vector3i = region.coordinates_3D
	_scene.preview_placement.hold_circuit(region, new_pos)
	region.FEAGI_change_coordinates_3D(new_pos)
	var result: FeagiRequestOutput = await FeagiCore.requests.circuits.edit_region_object(
		region, region.current_parent_region, region.friendly_name, region.description, region.coordinates_2D, new_pos)
	if result.has_errored:
		region.FEAGI_change_coordinates_3D(before)
		var details = result.decode_response_as_generic_error_code()
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed", "FEAGI refused to move this circuit. It is back where it was.\n\n%s\n%s" % [details[0], details[1]]))
		return
	var region_edit := PositionEdit.new()
	region_edit.label = "Move"
	region_edit.add_region_3d(region.region_ID, before, new_pos)
	BV.UI.undo.record_position_edit(region_edit)
	FeagiCore.requests.genome.save_genome_soon()


func _apply_group_move(by: Vector3i) -> void:
	var circuits: Array[BrainRegion] = [_manipulation_region]
	circuits.append_array(_manipulation_other_circuits.keys())
	var moves: Dictionary = {}
	var before: Dictionary = {}
	for area in _manipulation_explicit_members:
		before[area] = area.coordinates_3D
		moves[area] = area.coordinates_3D + by
	_end_manipulation_session(true)
	if by == Vector3i.ZERO:
		return
	if not moves.is_empty():
		_scene.compact_view.hold_moves(moves)
	for circuit in circuits:
		before[circuit] = circuit.coordinates_3D
		_scene.preview_placement.hold_circuit(circuit, circuit.coordinates_3D + by)
		circuit.FEAGI_change_coordinates_3D(circuit.coordinates_3D + by)
	var edit := PositionEdit.new()
	edit.label = "Move"
	var refused: PackedStringArray = []
	for circuit in circuits:
		var there: Vector3i = before[circuit] + by
		var result: FeagiRequestOutput = await FeagiCore.requests.circuits.edit_region_object(
			circuit, circuit.current_parent_region, circuit.friendly_name, circuit.description, circuit.coordinates_2D, there)
		if result.has_errored:
			circuit.FEAGI_change_coordinates_3D(before[circuit])
			refused.append(circuit.friendly_name)
		else:
			edit.add_region_3d(circuit.region_ID, before[circuit], there)
	if not moves.is_empty():
		var refused_areas: Array[StringName] = await FeagiCore.requests.areas.move_cortical_areas_3D(moves)
		for area: AbstractCorticalArea in moves:
			if area.cortical_ID in refused_areas:
				refused.append(area.friendly_name)
			else:
				edit.add_cortical_3d(area.cortical_ID, before[area], moves[area])
	if refused.size() < circuits.size() + moves.size():
		BV.UI.undo.record_position_edit(edit)
		FeagiCore.requests.genome.save_genome_soon()
	if not refused.is_empty():
		BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
			"Move failed", "FEAGI refused to move these. They are back where they were.\n\n%s" % ", ".join(refused)))


## Shows the new size at once and tells FEAGI in the background, like a move. An area FEAGI refuses goes back to its old size.
func _apply_resize(new_dims: Vector3i) -> void:
	var area: AbstractCorticalArea = _manipulation_area
	var resize_plan: Dictionary = _build_resize_plan(area, new_dims)
	if resize_plan.is_empty():
		return
	# The session ends before the first await, so a second click, Enter or Escape cannot act on it again.
	_end_manipulation_session(true)
	var targets: Array[AbstractCorticalArea] = [area]
	if _is_isvi_peripheral(area):
		targets = _scene._get_unit_group_members_in_same_region(area).filter(_is_isvi_peripheral)
	var old_sizes: Array[Dictionary] = []
	for target in targets:
		old_sizes.append(_current_size_plan(target))
		_apply_resize_to_cache(target, resize_plan)
		_clear_neuron_selections_for_area(target)
	_refresh_io_positioning_after_resize(area)
	var refused: PackedStringArray = []
	var reason := ""
	FeagiCore.requests.changes.begin("", _scene)
	for i in targets.size():
		var result: FeagiRequestOutput = await FeagiCore.requests.areas.update_cortical_area(targets[i].cortical_ID, resize_plan["payload"])
		if not result.has_errored:
			continue
		_apply_resize_to_cache(targets[i], old_sizes[i])
		refused.append(String(targets[i].friendly_name))
		reason = result.decode_response_as_generic_error_code()[1]
	FeagiCore.requests.changes.end(_scene)
	if refused.size() < targets.size():
		FeagiCore.requests.genome.save_genome_soon()
	if refused.is_empty():
		return
	_refresh_io_positioning_after_resize(area)
	BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
		"Resize failed",
		"FEAGI refused the new size, so the old size is back: %s\n\n%s" % [", ".join(refused), reason]
	))


## The size [param area] has now, in the form [method _apply_resize_to_cache] takes.
func _current_size_plan(area: AbstractCorticalArea) -> Dictionary:
	var plan: Dictionary = {"total_dims": area.dimensions_3D}
	if area is IPUCorticalArea:
		plan["per_device_dims"] = (area as IPUCorticalArea).cortical_dimensions_per_device
	elif area is OPUCorticalArea:
		plan["per_device_dims"] = (area as OPUCorticalArea).cortical_dimensions_per_device
	return plan


func _is_isvi_peripheral(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	area.ensure_unit_subunit_ids_from_cortical_id()
	var subtype := area.cortical_subtype.replace("\u0000", "").strip_edges()
	if subtype != "isvi":
		return false
	return area.subunit_id in [0, 1, 2, 3, 5, 6, 7, 8]


func _build_resize_plan(area: AbstractCorticalArea, new_dims: Vector3i) -> Dictionary:
	if area == null:
		return {}
	if area is IPUCorticalArea or area is OPUCorticalArea:
		var device_count: int = _resolve_device_count_for_resize(area, new_dims)
		if device_count <= 0:
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Resize unavailable",
				"Device count is not available for I/O cortical area '%s'." % str(area.friendly_name)
			))
			return {}
		if new_dims.z % device_count != 0:
			BV.WM.spawn_popup(ConfigurablePopupDefinition.create_single_button_close_popup(
				"Resize blocked",
				"Depth must be a multiple of device count (%d) for '%s'." % [
					device_count,
					str(area.friendly_name)
				]
			))
			return {}
		var per_device_dims = Vector3i(new_dims.x, new_dims.y, int(new_dims.z / device_count))
		return {
			"payload": {"cortical_dimensions_per_device": FEAGIUtils.vector3i_to_array(per_device_dims)},
			"per_device_dims": per_device_dims,
			"total_dims": new_dims
		}
	return {
		"payload": {"cortical_dimensions": FEAGIUtils.vector3i_to_array(new_dims)},
		"total_dims": new_dims
	}


func _apply_resize_to_cache(area: AbstractCorticalArea, resize_plan: Dictionary) -> void:
	if area == null or resize_plan.is_empty():
		return
	if resize_plan.has("total_dims"):
		area.FEAGI_change_dimensions_3D(resize_plan["total_dims"])
	if resize_plan.has("per_device_dims"):
		if area is IPUCorticalArea:
			(area as IPUCorticalArea).FEAGI_set_cortical_dimensions_per_device(resize_plan["per_device_dims"])
		elif area is OPUCorticalArea:
			(area as OPUCorticalArea).FEAGI_set_cortical_dimensions_per_device(resize_plan["per_device_dims"])


func _clear_neuron_selections_for_area(area: AbstractCorticalArea) -> void:
	if area == null or BV == null or BV.UI == null:
		return
	var brain_monitors: Array[UI_BrainMonitor_3DScene] = BV.UI.views.get_all_visible_brain_monitors()
	for bm in brain_monitors:
		if bm == null:
			continue
		var viz = bm.get_cortical_area_visualization(String(area.cortical_ID))
		if viz != null:
			viz.clear_all_neuron_selection_states()


func _refresh_io_positioning_after_resize(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	if area is IPUCorticalArea or area is OPUCorticalArea:
		UI_BrainMonitor_BrainRegion3D.refresh_all_brain_regions_positioning()


func _resolve_device_count_for_resize(area: AbstractCorticalArea, new_dims: Vector3i) -> int:
	var device_count: int = 0
	var per_device_dims: Vector3i = Vector3i.ZERO
	if area is IPUCorticalArea:
		device_count = (area as IPUCorticalArea).device_count
		per_device_dims = (area as IPUCorticalArea).cortical_dimensions_per_device
	elif area is OPUCorticalArea:
		device_count = (area as OPUCorticalArea).device_count
		per_device_dims = (area as OPUCorticalArea).cortical_dimensions_per_device
	if device_count > 0:
		return device_count
	if per_device_dims.z > 0 and new_dims.z > 0 and new_dims.z % per_device_dims.z == 0:
		return int(new_dims.z / per_device_dims.z)
	var current_dims: Vector3i = area.dimensions_3D
	if per_device_dims.z > 0 and current_dims.z > 0 and current_dims.z % per_device_dims.z == 0:
		return int(current_dims.z / per_device_dims.z)
	return -1


func _would_overflow_capacity(candidate_dims: Vector3i) -> bool:
	if _manipulation_area == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	var old_count: int = _manipulation_area.neuron_count
	var new_count: int = AbstractCorticalArea.get_neuron_count(candidate_dims, float(_manipulation_area.cortical_neuron_per_vox_count))
	var projected_total: int = FeagiCore.feagi_local_cache.neuron_count_current - old_count + new_count
	return projected_total > FeagiCore.feagi_local_cache.neuron_count_max


func _axis_dir_world(axis: int) -> Vector3:
	match axis:
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.X:
			return Vector3.RIGHT
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Y:
			return Vector3.UP
		UI_BrainMonitor_RuntimeTransformGizmo.AXIS.Z:
			# FEAGI +Z maps to Godot -Z (FORWARD) in this project (renderer flips Z).
			return Vector3.FORWARD
		_:
			return Vector3.RIGHT


## Returns the scalar parameter (in world units) along the axis line through origin that is closest to the mouse ray.
func _axis_param_from_ray(axis_origin: Vector3, axis_dir: Vector3, ray_query: PhysicsRayQueryParameters3D) -> float:
	return UI_BrainMonitor_RuntimeTransformGizmo.axis_drag_param(axis_origin, axis_dir, ray_query.from, ray_query.to)
