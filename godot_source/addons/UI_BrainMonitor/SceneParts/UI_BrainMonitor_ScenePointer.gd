extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_ScenePointer
## What the mouse does in the scene: what it stands over, and what a click selects.


const QuickConnectDestinationPickLib = preload("res://BrainVisualizer/UI/Windows/QuickConnect/QuickConnectDestinationPick.gd")

# Quick Connect: live guide curve state
const RESTING_HOVER_INTERVAL_MSEC: int = 100
var _last_hover_view: Array = []
var _last_hover_msec: int = 0
var previously_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea] = []
var previously_moused_over_cortical_area_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {} # where Array is an Array of Vector3i representing Neuron Coordinates

## Cortical ID for the bottom hover line ([method UI_BrainMonitor_Overlay.mouse_over_single_cortical_area]); 3D name labels use the same condition.
var mouse_context_cortical_id: StringName = &""


func brain_monitor_sync_mouse_context_cortical_id(cortical_id: StringName) -> void:
	mouse_context_cortical_id = cortical_id


func brain_monitor_mouse_context_cortical_id() -> StringName:
	return mouse_context_cortical_id


func brain_monitor_clear_mouse_context_cortical_id() -> void:
	mouse_context_cortical_id = &""


var is_mouse_hovering_viewport: bool = false


func _is_region_plate_or_label_click_area(hit_body: Node) -> bool:
	if hit_body == null:
		return false
	match hit_body.name:
		"InputPlateClickArea", "OutputPlateClickArea", "MotherPlateClickArea", "RegionLabelClickArea":
			return true
		_:
			return false


func _is_region_description_hover_collider(hit_body: Node) -> bool:
	if hit_body == null:
		return false
	return hit_body.name == "MotherPlateClickArea" or hit_body.name == "RegionLabelClickArea"


func _show_region_description_tooltip_for_frame(region_frame: Node) -> void:
	for region_id in _scene._brain_region_visualizations_by_ID.keys():
		var other: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if other == null or not is_instance_valid(other) or other == region_frame:
			continue
		other.hide_region_description_tooltip()
	if region_frame != null and region_frame.has_method("show_region_description_tooltip"):
		region_frame.show_region_description_tooltip()


func raycast_first_description_hover_region(
	space: PhysicsDirectSpaceState3D,
	base_query: PhysicsRayQueryParameters3D,
) -> UI_BrainMonitor_BrainRegion3D:
	if space == null or base_query == null:
		return null
	var exclude: Array[RID] = []
	for _i in range(16):
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(base_query.from, base_query.to)
		q.collision_mask = base_query.collision_mask
		q.collide_with_areas = base_query.collide_with_areas
		q.collide_with_bodies = base_query.collide_with_bodies
		q.exclude = exclude
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return null
		var body: StaticBody3D = hit.get(&"collider") as StaticBody3D
		if body == null:
			return null
		if _is_region_description_hover_collider(body) and body.get_parent() is UI_BrainMonitor_BrainRegion3D:
			return body.get_parent() as UI_BrainMonitor_BrainRegion3D
		exclude.append(body.get_rid())
	return null


func pick_region_title_at_screen(mouse_pos: Vector2) -> UI_BrainMonitor_BrainRegion3D:
	if _scene._pancake_cam == null:
		return null
	var best: UI_BrainMonitor_BrainRegion3D = null
	var best_area: float = INF
	for region_id in _scene._brain_region_visualizations_by_ID.keys():
		var region_frame: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if region_frame == null or not is_instance_valid(region_frame):
			continue
		var rect: Rect2 = region_frame.get_region_title_screen_rect(_scene._pancake_cam)
		if rect.size == Vector2.ZERO or not rect.has_point(mouse_pos):
			continue
		var area: float = rect.size.x * rect.size.y
		if area < best_area:
			best_area = area
			best = region_frame
	return best


## The circuit title that hovering and clicking at [param screen_pos] means. A title may lie over the circuit's own areas:
## then the area in [param area_hit] counts, so that what lights up is also what a click selects.
func _title_in_front_of(screen_pos: Vector2, area_hit: Dictionary) -> UI_BrainMonitor_BrainRegion3D:
	var title := pick_region_title_at_screen(screen_pos)
	if title == null or area_hit.is_empty():
		return title
	var renderer := (area_hit[&"collider"] as Node).get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer
	var hit_area: UI_BrainMonitor_CorticalArea = renderer.get_parent_BM_abstraction() if renderer != null else null
	if hit_area == null or hit_area.cortical_area == null:
		return title
	var circuit: BrainRegion = hit_area.cortical_area.current_parent_region
	while circuit != null and not circuit.is_root_region():
		if circuit == title.representing_region:
			return null
		circuit = circuit.current_parent_region
	return title


func _apply_region_title_or_plate_hover(region_frame: UI_BrainMonitor_BrainRegion3D) -> void:
	if region_frame == null or region_frame.representing_region == null:
		return
	if _scene._UI_layer_for_BM != null:
		_scene._UI_layer_for_BM.show_plate_hover(region_frame.representing_region.friendly_name, "")
	_show_region_description_tooltip_for_frame(region_frame)


func hide_all_region_description_labels() -> void:
	for region_id in _scene._brain_region_visualizations_by_ID.keys():
		var region_frame: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID[region_id] as UI_BrainMonitor_BrainRegion3D
		if region_frame != null and is_instance_valid(region_frame):
			region_frame.hide_region_description_tooltip()


var _pressed_region_frame: UI_BrainMonitor_BrainRegion3D = null


func _activate_region_frame_click(
	region_frame: UI_BrainMonitor_BrainRegion3D,
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
) -> void:
	if region_frame == null or region_frame.representing_region == null:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	if bm_input_event.button_pressed:
		_pressed_region_frame = region_frame
		if bm_input_event.button_double_clicked and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and not bm_input_event.ctrl_pressed:
			_pressed_region_frame = null
			region_frame.handle_double_click()
		return
	# A circuit is large. A drag that starts on it moves the view and is no click.
	if bm_input_event.was_dragging or _pressed_region_frame != region_frame:
		return
	_pressed_region_frame = null
	if bm_input_event.ctrl_pressed and _scene.framing.focus_plane_from_held_number_keys() == &"": # as with areas: one more, or one less
		var selection := BV.UI.selection_system
		if selection.is_highlighted(region_frame.representing_region):
			selection.remove_from_highlighted(region_frame.representing_region)
		else:
			selection.add_to_highlighted(region_frame.representing_region)
		selection.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)
		return
	if bm_input_event.ctrl_pressed:
		if _scene._pancake_cam:
			var region_aabb = _scene.scene_bounds.compute_region_frame_aabb(region_frame)
			if region_aabb.size != Vector3.ZERO and (region_aabb.size.x + region_aabb.size.y + region_aabb.size.z) > 0.01:
				_scene.framing.frame_camera_to_aabb(region_aabb)
			else:
				_scene._pancake_cam.teleport_to_look_at_without_changing_angle(region_frame.global_position)
		return
	if _is_menu_click_on_group(bm_input_event, region_frame.representing_region):
		BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)
		return
	BV.UI.selection_system.clear_all_highlighted()
	BV.UI.selection_system.add_to_highlighted(region_frame.representing_region)
	BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.UNKNOWN)


## A right click on one of several selected things is for all of them.
static func _is_menu_click_on_group(click: UI_BrainMonitor_InputEvent_Click, object: GenomeObject) -> bool:
	return click.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY and BV.UI.selection_system.is_highlighted(object) \
		and BV.UI.selection_system.get_highlighted().size() > 1


## Closest cortical renderer hit along the ray. Skips plate pick volumes and any other non-cortical colliders
## (mother plate, bridges, wireframe shells, etc.) so thin DDA plates behind them still receive hover.
func raycast_first_cortical_renderer_hit(space: PhysicsDirectSpaceState3D, base_query: PhysicsRayQueryParameters3D) -> Dictionary:
	var excludes: Array[RID] = []
	const MAX_NON_CORTICAL_SKIPS: int = 48
	for _pass_idx in MAX_NON_CORTICAL_SKIPS:
		var q := PhysicsRayQueryParameters3D.new()
		q.from = base_query.from
		q.to = base_query.to
		q.collision_mask = base_query.collision_mask
		q.collide_with_areas = base_query.collide_with_areas
		q.collide_with_bodies = base_query.collide_with_bodies
		q.exclude = excludes
		var ray_hit: Dictionary = space.intersect_ray(q)
		if ray_hit.is_empty():
			return ray_hit
		var collider_variant: Variant = ray_hit.get(&"collider")
		if collider_variant == null:
			return ray_hit
		var collider_node: Node = collider_variant as Node
		if collider_node == null:
			return ray_hit
		if collider_node.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
			return ray_hit
		if collider_variant is CollisionObject3D:
			excludes.append((collider_variant as CollisionObject3D).get_rid())
			continue
		return {}
	return {}


## An area drawn inside a circuit becomes a real one once the pointer is on it. It can be picked from the next frame on.
func swap_in_area_under(space: PhysicsDirectSpaceState3D, base_query: PhysicsRayQueryParameters3D) -> void:
	if _scene.circuit_boxes.insides().is_empty():
		return
	var query := PhysicsRayQueryParameters3D.create(base_query.from, base_query.to, base_query.collision_mask)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return
	var inside := (hit[&"collider"] as Node).get_parent() as UI_BrainMonitor_CircuitInside
	if inside != null:
		_scene.circuit_boxes.swap_in(inside, inside.area_of_shape(hit[&"shape"]))


## Volume center of the classifier stamp under the ray.
## Returns [constant Vector3.INF] when the ray is not on a stamp, so a stamp at the world origin still anchors.
## Another cortical volume in front of the stamp keeps the original ray hit.
func _quick_connect_classifier_stamp_anchor(space: PhysicsDirectSpaceState3D, ray_query: PhysicsRayQueryParameters3D, first_hit: Dictionary) -> Vector3:
	var cortical_hit: Dictionary = raycast_first_cortical_renderer_hit(space, ray_query)
	if cortical_hit.is_empty():
		return Vector3.INF
	var collider: Node = cortical_hit.get(&"collider") as Node
	if collider == null:
		return Vector3.INF
	var renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer = collider.get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer
	if renderer == null:
		return Vector3.INF
	var viz: UI_BrainMonitor_CorticalArea = renderer.get_parent_BM_abstraction()
	if viz == null or viz.cortical_area == null:
		return Vector3.INF
	var other_cortical_in_front: bool = false
	if not first_hit.is_empty():
		var blocking_collider: Node = first_hit.get(&"collider") as Node
		if blocking_collider != null and blocking_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
			other_cortical_in_front = blocking_collider.get_parent() != renderer
	if not GenomeClassifier.quick_connect_should_anchor_on_stamp(viz.cortical_area.is_classifier_sample_memory(), other_cortical_in_front):
		return Vector3.INF
	return viz.get_volume_world_center()


func emit_tab_hover_event() -> void:
	if _scene._pancake_cam == null or BV == null or BV.UI == null:
		return
	var subviewport := _scene.get_node("SubViewport") as SubViewport
	if subviewport == null:
		return
	var mouse_pos := subviewport.get_mouse_position()
	var local_rect := Rect2(Vector2.ZERO, Vector2(subviewport.size))
	var is_root_bm: bool = BV.UI.temp_root_bm == _scene
	var tab_has_mouse: bool = BV.UI.views.is_mouse_over_tab_brain_monitor() if is_root_bm else false
	var under: Control = BV.UI.get_viewport().gui_get_hovered_control()
	var is_window_above: bool = under != null and BV.WM != null and BV.WM.is_ancestor_of(under)
	if is_window_above or not FEAGIUtils.should_synthesize_brain_monitor_hover(
		is_root_bm,
		tab_has_mouse,
		is_mouse_hovering_viewport,
		local_rect.has_point(mouse_pos)
	):
		if is_root_bm and tab_has_mouse:
			hide_all_region_description_labels()
		if not previously_moused_over_volumes.is_empty() or not _last_hover_view.is_empty(): # the view changed under the pointer, or a tab took its place
			_last_hover_view = []
			process_user_input([])
		return
	
	# With the pointer and camera at rest, look again only now and then, for things that moved under the pointer.
	var view := [mouse_pos, _scene._pancake_cam.global_transform, _scene._pancake_cam.fov, subviewport.size]
	var now := Time.get_ticks_msec()
	if view == _last_hover_view and now - _last_hover_msec < RESTING_HOVER_INTERVAL_MSEC:
		return
	_last_hover_view = view
	_last_hover_msec = now

	# Ensure overlay exists before processing hover
	_scene._ensure_ui_overlay()
	
	var ray_start: Vector3 = _scene._pancake_cam.project_ray_origin(mouse_pos)
	var ray_end: Vector3 = ray_start + (_scene._pancake_cam.project_ray_normal(mouse_pos) * UI_BrainMonitor_PancakeCamera.RAYCAST_LENGTH)
	
	var hover_event := UI_BrainMonitor_InputEvent_Hover.new([], ray_start, ray_end)
	process_user_input([hover_event])


func on_container_mouse_entered() -> void:
	if _scene._pancake_cam:
		_scene._pancake_cam.set_mouse_hover_state(true)
	is_mouse_hovering_viewport = true
	if BV != null and BV.UI != null:
		BV.UI.views.set_active_hover_bm(_scene)
	# Track the last entry position in this SubViewport in pixels
	var sv: SubViewport = _scene.get_node("SubViewport")
	_scene.quick_connect._qc_last_mouse_entry_pos = sv.get_mouse_position()


func on_container_mouse_exited() -> void:
	if _scene._pancake_cam:
		_scene._pancake_cam.set_mouse_hover_state(false)
	is_mouse_hovering_viewport = false
	if BV != null and BV.UI != null:
		BV.UI.views.clear_active_hover_bm(_scene)
	# Reset bridge and entry tracking when leaving this viewport
	_scene.quick_connect._clear_bridge_segment()
	_scene.quick_connect._qc_last_mouse_entry_pos = Vector2.ZERO
	_scene.box_session._cancel_box_select()
	process_user_input([]) # nothing is under the pointer now; the panels beside the view would leave the last area lit
	# Root BM sits behind Circuit Builder; mouse_exited fires while the 3D view is still hovered.
	if BV == null or BV.UI == null or BV.UI.temp_root_bm != _scene:
		hide_all_region_description_labels()
		if BV != null and BV.UI != null:
			BV.UI.inspectors.end_live_voxel_inspector_hover(_scene._UI_layer_for_BM)


func is_pointer_over_view() -> bool:
	return is_mouse_hovering_viewport


func _request_isolated_cortical_inspect(area: AbstractCorticalArea) -> void:
	if area == null or BV == null or BV.WM == null:
		return
	BV.WM.spawn_isolated_cortical_inspect(area, _scene, _click_point_in_root_viewport())


## Mouse position for this Brain Monitor, in the same root-viewport space as floating windows.
func _click_point_in_root_viewport() -> Vector2:
	var local := get_bm_mouse_position()
	var global_rect := _scene.get_global_rect()
	var viewport_size := Vector2((_scene.get_node("SubViewport") as SubViewport).size)
	if viewport_size.x > 1.0 and viewport_size.y > 1.0 and global_rect.size.x > 1.0 and global_rect.size.y > 1.0:
		local = Vector2(local.x * global_rect.size.x / viewport_size.x, local.y * global_rect.size.y / viewport_size.y)
	var point := global_rect.position + local
	var anchor_viewport := get_viewport()
	if anchor_viewport is SubViewport:
		var container := anchor_viewport.get_parent()
		if container is SubViewportContainer:
			point += (container as SubViewportContainer).get_global_position()
	return point


## Click handling when the ray hits a cortical renderer collider (primary hit only).
func _handle_cortical_pick_click_event(
	bm_input_event: UI_BrainMonitor_InputEvent_Abstract,
	hit_parent: UI_BrainMonitor_AbstractCorticalAreaRenderer,
	hit_world_location: Vector3,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var hit_parent_parent: UI_BrainMonitor_CorticalArea = hit_parent.get_parent_BM_abstraction()
	if hit_parent_parent == null:
		return
	var neuron_coordinate_clicked: Vector3i = hit_parent.world_godot_position_to_neuron_coordinate(hit_world_location)
	currently_moused_over_volumes.append(hit_parent_parent)
	var arr_test: Array[GenomeObject] = [selection_object_for_cortical_area(hit_parent_parent.cortical_area)]
	if not bm_input_event.button_pressed:
		return
	if UI_BrainMonitor_3DScene.IsolatedAreaInspectLib.is_open_gesture(
		bm_input_event.ctrl_pressed,
		bm_input_event.shift_pressed,
		bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN,
		bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY,
		bm_input_event.button_pressed,
		bm_input_event.was_dragging,
	):
		if not _scene.is_isolated_cortical_inspect():
			_request_isolated_cortical_inspect(hit_parent_parent.cortical_area)
		return
	if _scene.is_isolated_cortical_inspect():
		var isolated_plane: StringName = _scene.framing.focus_plane_from_held_number_keys()
		if bm_input_event.ctrl_pressed and isolated_plane != &"" and (bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY):
			var isolated_aabb: AABB = _scene.scene_bounds.compute_world_aabb(hit_parent)
			if isolated_aabb.size != Vector3.ZERO and (isolated_aabb.size.x + isolated_aabb.size.y + isolated_aabb.size.z) > 0.01:
				_scene.framing.frame_camera_to_aabb_with_plane(isolated_aabb, isolated_plane)
			return
		if UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.HOLD_TO_SELECT_NEURONS in bm_input_event.all_buttons_being_held and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
			if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
				return
			var isolated_selected: bool = hit_parent_parent.toggle_neuron_selection_state(neuron_coordinate_clicked)
			_scene.cortical_area_selected_neurons_changed.emit(hit_parent_parent.cortical_area, hit_parent_parent.get_neuron_selection_states())
			_scene.cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, isolated_selected)
		return
	# Cortical Area Explorer is the picker while it is open, including voxel-click mode.
	if (bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY) and _choose_area_in_open_cortical_explorer(hit_parent_parent.cortical_area):
		return
	var quick_connect_override_active: bool = BV != null and BV.UI != null and BV.UI.selection_system != null and BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT)
	var quick_connect_neuron_click_voxel_mode: bool = should_disable_unit_group_auto_selection_for_click()
	var selecting_quick_connect_neuron_voxel_with_click: bool = quick_connect_neuron_click_voxel_mode and bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN
	if (not quick_connect_override_active and UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.HOLD_TO_SELECT_NEURONS in bm_input_event.all_buttons_being_held) or selecting_quick_connect_neuron_voxel_with_click:
		if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
			return
		var is_neuron_selected: bool = hit_parent_parent.toggle_neuron_selection_state(neuron_coordinate_clicked)
		_scene.cortical_area_selected_neurons_changed.emit(hit_parent_parent.cortical_area, hit_parent_parent.get_neuron_selection_states())
		_scene.cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, is_neuron_selected)
	else:
		if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
			if not is_instance_valid(hit_parent_parent) or not hit_parent_parent.cortical_area:
				return
			# Quick Connect destination is the clicked area alone. Ctrl still multi-selects.
			if quick_connect_override_active and not bm_input_event.ctrl_pressed:
				var qc_ctx: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
				if hit_parent_parent.cortical_area.current_parent_region != _scene._representing_region:
					qc_ctx = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
				var qc_clicked: AbstractCorticalArea = hit_parent_parent.cortical_area
				var qc_object: GenomeObject = selection_object_for_cortical_area(qc_clicked)
				var qc_selection: SelectionSystem = BV.UI.selection_system
				qc_selection.clear_all_highlighted()
				qc_selection.add_to_highlighted(qc_object)
				qc_selection.select_objects(qc_ctx, [qc_object])
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and is_quick_connect_neuron_waiting_for_entire_area_selection():
					_scene.cortical_area_selected_neurons_changed_delta.emit(qc_clicked, neuron_coordinate_clicked, true)
				return
			if bm_input_event.ctrl_pressed:
				var focus_plane: StringName = _scene.framing.focus_plane_from_held_number_keys()
				if focus_plane != &"":
					if _scene._pancake_cam:
						var cortical_aabb = _scene.scene_bounds.compute_world_aabb(hit_parent)
						if cortical_aabb.size != Vector3.ZERO and (cortical_aabb.size.x + cortical_aabb.size.y + cortical_aabb.size.z) > 0.01:
							_scene.framing.frame_camera_to_aabb_with_plane(cortical_aabb, focus_plane)
						else:
							_scene._pancake_cam.teleport_to_look_at_without_changing_angle(hit_parent.global_position)
				else:
					var ctx: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
					if hit_parent_parent.cortical_area.current_parent_region != _scene._representing_region:
						ctx = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
					var clicked_area: AbstractCorticalArea = hit_parent_parent.cortical_area
					var clicked_object: GenomeObject = selection_object_for_cortical_area(clicked_area)
					var selection_system: SelectionSystem = BV.UI.selection_system
					if selection_system.is_highlighted(clicked_object):
						selection_system.remove_from_highlighted(clicked_object)
					elif clicked_object is GenomeClassifier:
						selection_system.add_to_highlighted(clicked_object)
					else:
						var unit_members: Array[AbstractCorticalArea] = _scene._get_unit_group_members(clicked_area)
						var filtered_group: Array[AbstractCorticalArea] = []
						if unit_members.size() > 1:
							var clicked_region = clicked_area.current_parent_region
							for m in unit_members:
								if m.current_parent_region == clicked_region:
									filtered_group.append(m)
						if filtered_group.size() > 1:
							for member in filtered_group:
								if not selection_system.is_highlighted(member):
									selection_system.add_to_highlighted(member)
						else:
							selection_system.add_to_highlighted(clicked_area)
					BV.UI.selection_system.select_objects(ctx)
				return
			if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN or bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
				var ctx_select: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE
				if hit_parent_parent.cortical_area.current_parent_region != _scene._representing_region:
					ctx_select = SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE_ON_PLATE
				if _is_menu_click_on_group(bm_input_event, arr_test[0]):
					BV.UI.selection_system.select_objects(ctx_select)
					return
				var to_select: Array[GenomeObject] = arr_test
				BV.UI.selection_system.clear_all_highlighted()
				for obj in to_select:
					BV.UI.selection_system.add_to_highlighted(obj)
				BV.UI.selection_system.select_objects(ctx_select, to_select)
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and is_quick_connect_neuron_waiting_for_entire_area_selection():
					_scene.cortical_area_selected_neurons_changed_delta.emit(hit_parent_parent.cortical_area, neuron_coordinate_clicked, true)
				if bm_input_event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
					BV.UI.selection_system.cortical_area_voxel_clicked(hit_parent_parent.cortical_area, neuron_coordinate_clicked)


## Handles what the mouse and keys did in this view since the last frame.
func process_user_input(events: Array[UI_BrainMonitor_InputEvent_Abstract]) -> void:
	_scene._ensure_ui_overlay()
	var space := _scene._world_3D.direct_space_state
	var over_areas: Array[UI_BrainMonitor_CorticalArea] = []
	var over_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {} # area -> Array of Vector3i, the neurons in it
	for event in events: # multiple events can happen at once
		if event is UI_BrainMonitor_InputEvent_Hover:
			_hover(event, space, over_areas, over_neurons)
		elif event is UI_BrainMonitor_InputEvent_Click:
			if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.FIRE_SELECTED_NEURONS and event.button_pressed:
				_scene.repeated_firing._handle_fire_selected_neurons_key(event.shift_pressed)
				return
			_click(event, over_areas)
	_light_up_areas(over_areas)
	_light_up_neurons(over_neurons)


## The mouse moved, or something moved under it. Adds what it stands over to [param over_areas] and [param over_neurons].
func _hover(event: UI_BrainMonitor_InputEvent_Hover, space: PhysicsDirectSpaceState3D, over_areas: Array[UI_BrainMonitor_CorticalArea], over_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array]) -> void:
	# If user is currently dragging a gizmo axis, consume hover moves to update preview.
	if _scene.transforms._manipulation_active and _scene.transforms._manipulation_dragging and UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN in event.all_buttons_being_held:
		_scene.transforms._process_manipulation_drag(event)
		return
	if _scene.box_session._box_select.is_active():
		_scene.box_session._update_box_select_pointer()
		if _scene.box_session._box_select.is_dragging():
			return
	swap_in_area_under(space, event.get_ray_query())
	var gizmo_action: StringName = _scene.transforms._get_gizmo_action_kind(_gizmo_button_under(event))
	var hit: Dictionary = space.intersect_ray(event.get_ray_query())
	if _hover_gizmo(event, gizmo_action):
		return
	_guide_quick_connect(event, space)
	# Plate volumes sit in front of neurons mounted on a region. Do not let that hover
	# swallow the neuron; live neuron and synapse inspectors use the cortical hit.
	var cortical_hover_hit: Dictionary = raycast_first_cortical_renderer_hit(space, event.get_ray_query())
	var neuron_under_cursor: bool = not cortical_hover_hit.is_empty() and _title_in_front_of(get_bm_mouse_position(), cortical_hover_hit) == null
	if not VoxelInspectorSummary.plate_hover_defers_to_neuron(neuron_under_cursor):
		var title_region: UI_BrainMonitor_BrainRegion3D = pick_region_title_at_screen(get_bm_mouse_position())
		if title_region != null:
			_apply_region_title_or_plate_hover(title_region)
			return
		var plate_region: UI_BrainMonitor_BrainRegion3D = raycast_first_description_hover_region(space, event.get_ray_query())
		if plate_region != null:
			_apply_region_title_or_plate_hover(plate_region)
			return
	if hit.is_empty():
		# Mousing over nothing right now

		_scene._UI_layer_for_BM.clear() # temp!
		hide_all_region_description_labels()

		return

	var hit_body: StaticBody3D = hit[&"collider"]
	if _is_region_plate_or_label_click_area(hit_body):
		_show_plate(hit_body)
	var showed_live_voxel_inspector := false
	if not cortical_hover_hit.is_empty():
		showed_live_voxel_inspector = _hover_area(cortical_hover_hit, over_areas, over_neurons)
	elif (not _is_region_description_hover_collider(hit_body)) and hit_body.get_parent() and hit_body.get_parent().get_script() and hit_body.get_parent().get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
		_hover_circuit(event, hit_body.get_parent())
	if not showed_live_voxel_inspector and BV != null and BV.UI != null:
		BV.UI.inspectors.end_live_voxel_inspector_hover(_scene._UI_layer_for_BM)


## The accept or close button of the move handles that is under the mouse.
func _gizmo_button_under(event: UI_BrainMonitor_InputEvent_Abstract) -> StaticBody3D:
	return _scene.transforms._raycast_close_handle(event.get_ray_query()) if _scene.transforms._manipulation_active else null


## The move handles light up under the mouse. True when the mouse is on them, so nothing behind them is looked at.
func _hover_gizmo(event: UI_BrainMonitor_InputEvent_Hover, action_kind: StringName) -> bool:
	if _scene.transforms._manipulation_active and _scene.transforms._manipulation_gizmo != null:
		if _scene.transforms._manipulation_gizmo.has_method("set_close_hovered"):
			_scene.transforms._manipulation_gizmo.set_close_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE)
		if _scene.transforms._manipulation_gizmo.has_method("set_accept_hovered"):
			_scene.transforms._manipulation_gizmo.set_accept_hovered(action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT)
	# Single gizmo ray for axis hover text + per-axis arrow scale (close/accept suppress axis highlight).
	var gizmo_hover_hit: Dictionary = {}
	var gizmo_axis_hover_index: int = -1
	if _scene.transforms._manipulation_active and _scene.transforms._manipulation_gizmo != null:
		if action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and action_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
			gizmo_hover_hit = _scene.transforms._raycast_gizmo(event.get_ray_query())
			if not gizmo_hover_hit.is_empty():
				var pick_body: StaticBody3D = gizmo_hover_hit.get(&"collider") as StaticBody3D
				if pick_body and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
					var pick_kind: StringName = pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
					if pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and pick_kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT and pick_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
						gizmo_axis_hover_index = int(pick_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS))
		if _scene.transforms._manipulation_gizmo.has_method("set_axis_hovered"):
			_scene.transforms._manipulation_gizmo.set_axis_hovered(gizmo_axis_hover_index)
	if _scene.transforms._manipulation_active and _scene._UI_layer_for_BM != null:
		if action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
			_scene._UI_layer_for_BM.show_gizmo_cancel_hover()
			return true
		if action_kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
			if _scene._UI_layer_for_BM.has_method("show_gizmo_accept_hover"):
				_scene._UI_layer_for_BM.show_gizmo_accept_hover()
			return true
		if not gizmo_hover_hit.is_empty():
			var body: StaticBody3D = gizmo_hover_hit.get(&"collider") as StaticBody3D
			if body and body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND):
				var kind: StringName = body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND)
				if kind != UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE and body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
					var axis: int = body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS)
					var is_move: bool = kind == UI_BrainMonitor_RuntimeTransformGizmo.KIND_MOVE
					_scene._UI_layer_for_BM.show_gizmo_axis_hover(axis, is_move)
					return true
	return false


## While something is being connected, the line follows the mouse, also into a second view.
func _guide_quick_connect(event: UI_BrainMonitor_InputEvent_Hover, space: PhysicsDirectSpaceState3D) -> void:
	var source_bm = BV.UI.qc_guide_source_bm
	# Compute end point and hover state if either we own the guide or we need to draw a bridge
	var need_visual := _scene.quick_connect._qc_guide_active or (source_bm != null)
	if need_visual:
		var end_point: Vector3
		var is_over_cortical: bool = false
		var anchor_on_classifier: bool = false
		# Default to thin guide when not over a cortical area.
		# Region shells and plates sit in front of areas. The line follows the area, not that shell.
		_scene.quick_connect._qc_guide_current_radius = _scene.quick_connect._qc_guide_radius_thin
		var cortical_guide_hit: Dictionary = raycast_first_cortical_renderer_hit(space, event.get_ray_query())
		var guide_hit: Dictionary = cortical_guide_hit if QuickConnectDestinationPickLib.guide_follows_cortical_hit(not cortical_guide_hit.is_empty()) else {}
		if _scene.quick_connect._qc_guide_active and _scene.quick_connect._qc_guide_end_locked:
			end_point = _scene.quick_connect._qc_guide_locked_end
			is_over_cortical = true
			anchor_on_classifier = true
			_scene.quick_connect._qc_guide_current_radius = _scene.quick_connect._qc_guide_radius_thick
		elif guide_hit.is_empty():
			# Fallback: keep at the mouse tip but limit depth (Z) relative to camera
			var rq: PhysicsRayQueryParameters3D = event.get_ray_query()
			var ray_from: Vector3 = rq.from
			var ray_to: Vector3 = rq.to
			var cam: Camera3D = _scene._pancake_cam
			var forward: Vector3 = (-cam.global_transform.basis.z).normalized()
			var from_to: Vector3 = ray_to - ray_from
			# project vector onto camera forward to get depth along view, clamp depth
			var depth_along_view: float = from_to.dot(forward)
			var clamped_depth: float = clamp(depth_along_view, 0.0, _scene.quick_connect._qc_guide_off_target_depth)
			# recompute endpoint along the ray direction but with limited depth component
			var ray_dir: Vector3 = from_to.normalized()
			# Find scale such that ray_dir's projection on forward equals clamped_depth
			var proj_on_fwd: float = max(0.0001, ray_dir.dot(forward))
			var scale: float = clamped_depth / proj_on_fwd
			end_point = ray_from + ray_dir * scale
		else:
			end_point = guide_hit[&"position"]
			var collider_parent = (guide_hit[&"collider"] as Node).get_parent()
			is_over_cortical = collider_parent is UI_BrainMonitor_AbstractCorticalAreaRenderer
			if is_over_cortical:
				_scene.quick_connect._qc_guide_current_radius = _scene.quick_connect._qc_guide_radius_thick
			var stamp_anchor: Vector3 = _quick_connect_classifier_stamp_anchor(space, event.get_ray_query(), guide_hit)
			if stamp_anchor != Vector3.INF:
				end_point = stamp_anchor
				is_over_cortical = true
				anchor_on_classifier = true
				_scene.quick_connect._qc_guide_current_radius = _scene.quick_connect._qc_guide_radius_thick
			# Cap distance when over cortical as well (using a larger cap).
			# A classifier anchor must stay on the stamp, so it is not shortened.
			elif _scene.quick_connect._qc_guide_active:
				var vec2: Vector3 = end_point - _scene.quick_connect._qc_guide_start
				var d2: float = vec2.length()
				if d2 > _scene.quick_connect._qc_guide_max_distance_on_target:
					end_point = _scene.quick_connect._qc_guide_start + vec2.normalized() * _scene.quick_connect._qc_guide_max_distance_on_target
		# Update visuals depending on which BM we are
		if _scene.quick_connect._qc_guide_active:
			# We are the source BM: update the main guide; clear any local bridge
			_scene.quick_connect._clear_bridge_segment()
			_scene.quick_connect._set_quick_connect_guide_color(is_over_cortical)
			# Save source segment for combined logging
			_scene.quick_connect.update_quick_connect_guide(end_point, anchor_on_classifier)
		elif source_bm != null and source_bm != _scene and is_mouse_hovering_viewport and GenomeClassifier.quick_connect_should_draw_cross_scene_bridge(source_bm.quick_connect._qc_guide_end_locked):
			# We are a non-source BM: draw/update the bridge segment using the SAME curve logic.
			# Skip when this viewport is not under the cursor, and once the destination end is stuck,
			# so moving into the root scene does not grow a second line.
			var sv: SubViewport = _scene.get_node("SubViewport")
			var cam2: Camera3D = _scene._pancake_cam
			var mouse2: Vector2 = sv.get_mouse_position()
			# On first entry, cache a static start on the left edge; reuse afterwards
			if _scene.quick_connect._qc_last_mouse_entry_pos == Vector2.ZERO:
				_scene.quick_connect._qc_last_mouse_entry_pos = Vector2(1.0, mouse2.y)
			var edge_px: Vector2 = _scene.quick_connect._qc_last_mouse_entry_pos
			var edge_origin: Vector3 = cam2.project_ray_origin(edge_px)
			var edge_dir: Vector3 = cam2.project_ray_normal(edge_px)
			var forward2: Vector3 = (-cam2.global_transform.basis.z).normalized()
			# Compute front-face depth of this scene's AABB along camera forward
			var front_depth: float = _scene.scene_bounds.compute_front_depth_along_forward(cam2)
			# Solve for t so that dot((edge_origin + edge_dir * t) - cam_pos, forward) = front_depth
			var cam_pos2: Vector3 = cam2.global_position
			var num: float = front_depth - (edge_origin - cam_pos2).dot(forward2)
			var denom2: float = max(0.0001, edge_dir.dot(forward2))
			var t2: float = num / denom2
			# Small epsilon forward to avoid clipping with near plane
			var epsilon2: float = 0.05
			var bridge_start: Vector3 = edge_origin + edge_dir * (t2 + epsilon2)
			# End: mouse tip in this scene (hit or forward depth), same as native logic above.
			# A chosen classifier keeps the bridge on the stamp.
			var curr_origin: Vector3 = cam2.project_ray_origin(mouse2)
			var curr_dir: Vector3 = cam2.project_ray_normal(mouse2)
			var bridge_end: Vector3 = _scene.quick_connect._qc_bridge_locked_end if _scene.quick_connect._qc_bridge_end_locked else end_point
			if _scene.quick_connect._qc_bridge_end_locked:
				is_over_cortical = true
			elif guide_hit.is_empty():
				var depth2: float = _scene.quick_connect._qc_bridge_off_target_depth
				var proj2: float = max(0.0001, curr_dir.dot(forward2))
				var scale2: float = depth2 / proj2
				bridge_end = curr_origin + curr_dir * scale2
			_scene.quick_connect._set_quick_connect_guide_color(is_over_cortical)
			# Save bridge segment for combined logging
			_scene.quick_connect._update_or_create_bridge_segment(bridge_start, bridge_end)
			# Emit combined log once both segments are available
		elif source_bm != null and source_bm != _scene:
			_scene.quick_connect._clear_bridge_segment()


## The mouse is over an area. True when the live voxel inspector shows the neuron under it.
func _hover_area(hit: Dictionary, over_areas: Array[UI_BrainMonitor_CorticalArea], over_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array]) -> bool:
	var cortical_collider: StaticBody3D = hit.get(&"collider") as StaticBody3D
	if cortical_collider != null and cortical_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
		var hit_parent: UI_BrainMonitor_AbstractCorticalAreaRenderer = cortical_collider.get_parent()
		var hit_world_location: Vector3 = hit["position"]
		var hit_parent_parent: UI_BrainMonitor_CorticalArea = hit_parent.get_parent_BM_abstraction()
		var neuron_coordinate_mousing_over: Vector3i = hit_parent.world_godot_position_to_neuron_coordinate(hit_world_location)
		if hit_parent_parent:
			over_areas.append(hit_parent_parent)
			if hit_parent_parent in over_neurons:
				if neuron_coordinate_mousing_over not in over_neurons[hit_parent_parent]:
					over_neurons[hit_parent_parent].append(neuron_coordinate_mousing_over)
			else:
				var typed_arr: Array[Vector3i] = [neuron_coordinate_mousing_over]
				over_neurons[hit_parent_parent] = typed_arr

			if _scene._UI_layer_for_BM != null:
				_scene._UI_layer_for_BM.mouse_over_single_cortical_area(hit_parent_parent.cortical_area, neuron_coordinate_mousing_over)
				if BV != null and BV.UI != null:
					BV.UI.inspectors.request_live_voxel_inspector(_scene._UI_layer_for_BM, hit_parent_parent.cortical_area, neuron_coordinate_mousing_over, get_bm_mouse_position())
					return true
	return false


## The mouse is over the frame of a circuit.
func _hover_circuit(event: UI_BrainMonitor_InputEvent_Hover, region_frame: Node) -> void:
	if region_frame:
		hide_all_region_description_labels()
		region_frame.set_hover_state(true)
		# Fallback plate detection by hit position against plate meshes (in case plate colliders weren't hit)
		if _scene._UI_layer_for_BM:
			var plate_map := {
				"Input plate": "RegionAssembly/InputPlate",
				"Output plate": "RegionAssembly/OutputPlate"
			}
			var plate_wire_map := {
				"Input plate": "RegionAssembly/InputPlate_Wireframe",
				"Output plate": "RegionAssembly/OutputPlate_Wireframe"
			}
			for plate_label in plate_map.keys():
				if region_frame.has_node(plate_map[plate_label]) or region_frame.has_node(plate_wire_map[plate_label]):
					var plate_path = plate_map[plate_label] if region_frame.has_node(plate_map[plate_label]) else plate_wire_map[plate_label]
					var plate: MeshInstance3D = region_frame.get_node(plate_path)
					if plate.mesh is BoxMesh:
						var box: BoxMesh = plate.mesh as BoxMesh
						var half_x = box.size.x * 0.5
						var half_z = box.size.z * 0.5
						# Project the view ray onto the plate's Z level for precise Z matching
						var rq: PhysicsRayQueryParameters3D = event.get_ray_query()
						var ray_from: Vector3 = rq.from
						var ray_to: Vector3 = rq.to
						var z_plate: float = plate.global_position.z
						var z_dir: float = ray_to.z - ray_from.z
						if abs(z_dir) < 0.0001:
							continue
						var t: float = (z_plate - ray_from.z) / z_dir
						if t < 0.0 or t > 1.0:
							continue
						var projected: Vector3 = ray_from.lerp(ray_to, t)
						var local: Vector3 = plate.global_transform.affine_inverse() * projected
						if abs(local.x) <= half_x and abs(local.z) <= half_z:
							var hover_name: String = "External" if region_frame.is_external_io_anchor() else region_frame.representing_region.friendly_name
							_show_plate_frame_hover(region_frame, plate_label, hover_name)
							break


## Says which plate or circuit title the mouse is on.
func _show_plate(hit_body: StaticBody3D) -> void:
	var region_frame = hit_body.get_parent()
	if region_frame and _scene._UI_layer_for_BM:
		var plate_kind := ""
		match hit_body.name:
			"InputPlateClickArea": plate_kind = "Input plate"
			"OutputPlateClickArea": plate_kind = "Output plate"
			"MotherPlateClickArea", "RegionLabelClickArea": plate_kind = ""
			_:
				plate_kind = "Plate"
		if region_frame != null and region_frame.has_method("is_external_io_anchor") and region_frame.is_external_io_anchor():
			_show_plate_frame_hover(region_frame, plate_kind, "External")
		else:
			var region_name: String = "Region"
			if region_frame and region_frame.get("representing_region") != null:
				var rep = region_frame.get("representing_region")
				var fname = rep.get("friendly_name") if rep != null else null
				if fname != null:
					region_name = str(fname)
			_scene._UI_layer_for_BM.show_plate_hover(region_name, plate_kind)
			if _is_region_description_hover_collider(hit_body):
				_show_region_description_tooltip_for_frame(region_frame)


## A mouse button or one of the keys of this view went down or up.
func _click(event: UI_BrainMonitor_InputEvent_Click, over_areas: Array[UI_BrainMonitor_CorticalArea]) -> void:
	if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.CLEAR_ALL_SELECTED_NEURONS && event.button_pressed and SelectionActions.delete_is_for_neurons():
		_clear_selected_neurons()
	if _click_gizmo(event):
		return
	if _scene.box_session._try_handle_box_select_click(event, over_areas):
		return
	# Use primary ray hit only for clicks so plate / brain-region picks stay authoritative.
	# Pass-through cortical picking is hover-only (area labels on output plates).
	process_scene_pick_click(event, over_areas)


## Escape and the like: no neuron stays selected.
func _clear_selected_neurons() -> void:
	_scene.repeated_firing._stop_continuous_selected_neuron_firing(true)
	var announced_clear: Dictionary = {}
	for bm_cortical_area in _scene._all_cortical_visualizations():
		# Check if the cortical area object is still valid before accessing it
		if not is_instance_valid(bm_cortical_area):
			continue
		var had_selected_neurons: bool = not bm_cortical_area.get_neuron_selection_states().is_empty()
		bm_cortical_area.clear_all_neuron_selection_states() # slow but I dont care right now
		if had_selected_neurons:
			SelectionActions.neurons_cleared_in = Engine.get_process_frames()
		if had_selected_neurons and bm_cortical_area.cortical_area != null and not announced_clear.has(bm_cortical_area.cortical_area.cortical_ID):
			announced_clear[bm_cortical_area.cortical_area.cortical_ID] = true
			var cleared_selection: Array[Vector3i] = []
			_scene.cortical_area_selected_neurons_changed.emit(bm_cortical_area.cortical_area, cleared_selection)
	_scene.requesting_to_clear_all_selected_neurons.emit()


## While something is being moved, a click is for the move handles, and a click beside them accepts the move. True when it was used for that.
func _click_gizmo(event: UI_BrainMonitor_InputEvent_Click) -> bool:
	# When manipulation active, raycast gizmo first (axes + close) so cortical areas/plates cannot block.
	if _scene.transforms._manipulation_active:
		if _scene.transforms._manipulation_dragging and event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and not event.button_pressed:
			_scene.transforms.end_drag()
			return true
		# Always prioritize explicit action-handle hits to avoid axis/body intersections stealing the click.
		var action_body_active := _scene.transforms._raycast_close_handle(event.get_ray_query())
		var action_kind_active: StringName = _scene.transforms._get_gizmo_action_kind(action_body_active)
		if action_kind_active != &"":
			if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and event.button_pressed:
				if action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
					_scene.transforms._cancel_manipulation()
				elif action_kind_active == UI_BrainMonitor_RuntimeTransformGizmo.KIND_ACCEPT:
					_scene.transforms._finish_manipulation_drag_and_confirm()
			return true
		var gizmo_hit: Dictionary = _scene.transforms._raycast_gizmo(event.get_ray_query())
		if not gizmo_hit.is_empty():
			var hit_body: StaticBody3D = gizmo_hit[&"collider"] as StaticBody3D
			if is_instance_valid(hit_body):
				if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) and hit_body.get_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_KIND) == UI_BrainMonitor_RuntimeTransformGizmo.KIND_CLOSE:
					if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and event.button_pressed:
						_scene.transforms._cancel_manipulation()
					return true
				if hit_body.has_meta(UI_BrainMonitor_RuntimeTransformGizmo.META_AXIS):
					if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
						if event.button_pressed:
							_scene.transforms._start_manipulation_drag(hit_body, event)
						else:
							_scene.transforms._manipulation_dragging = false
							if _scene._pancake_cam != null and _scene._pancake_cam.has_method("set_tank_pan_enabled"):
								_scene._pancake_cam.call("set_tank_pan_enabled", true)
					return true
		# Gizmo not hit: click outside, save.
		if event.button == UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and event.button_pressed:
			if not _scene.transforms.is_placing_new(): # what does not exist yet needs its Add button, the check mark or Enter
				_scene.transforms._finish_manipulation_drag_and_confirm()
			return true
	return false


## Highlights the areas under the mouse and no others.
func _light_up_areas(currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea]) -> void:
	var prev_valid_volumes: Array[UI_BrainMonitor_CorticalArea] = previously_moused_over_volumes.filter(
		func(volume): return volume != null and is_instance_valid(volume)
	)
	var curr_valid_volumes: Array[UI_BrainMonitor_CorticalArea] = currently_moused_over_volumes.filter(
		func(volume): return volume != null and is_instance_valid(volume)
	)
	for previously_moused_over_volume in prev_valid_volumes:
		if previously_moused_over_volume not in curr_valid_volumes:
			previously_moused_over_volume.set_hover_over_volume_state(false)
	for currently_moused_over_volume in curr_valid_volumes:
		if currently_moused_over_volume not in prev_valid_volumes:
			currently_moused_over_volume.set_hover_over_volume_state(true)
	previously_moused_over_volumes = curr_valid_volumes


## Highlights the neurons under the mouse and no others.
func _light_up_neurons(currently_mousing_over_neurons: Dictionary[UI_BrainMonitor_CorticalArea, Array]) -> void:
	var previous_valid: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {}
	for previous_area in previously_moused_over_cortical_area_neurons.keys():
		if previous_area != null and is_instance_valid(previous_area):
			var prev_list = previously_moused_over_cortical_area_neurons[previous_area]
			if prev_list is Array:
				previous_valid[previous_area] = prev_list
	previously_moused_over_cortical_area_neurons = previous_valid
	currently_mousing_over_neurons.merge(previous_valid, false)
	for cortical_area in currently_mousing_over_neurons.keys():
		var typed_arr: Array[UI_BrainMonitor_CorticalArea] = []
		if len(currently_mousing_over_neurons[cortical_area]) == 0:
			# Cortical area has nothing hovering over it, tell the renderer to clear it
			cortical_area.clear_hover_state_for_all_neurons()
			currently_mousing_over_neurons.erase(cortical_area)
		else:
			# cortical area has things hovering over it, tell renderer to show it
			cortical_area.set_highlighted_neurons(currently_mousing_over_neurons[cortical_area])
		currently_mousing_over_neurons[cortical_area] = typed_arr
	previously_moused_over_cortical_area_neurons = currently_mousing_over_neurons


func get_bm_mouse_position() -> Vector2:
	if _scene._pancake_cam != null and _scene._pancake_cam.pointer != Vector2.INF:
		return _scene._pancake_cam.pointer
	var sv: SubViewport = _scene.get_node("SubViewport")
	return sv.get_mouse_position()


## Checks the clicked cortical area in Cortical Area Explorer. The area itself is used, not a classifier stand-in.
func _choose_area_in_open_cortical_explorer(area: AbstractCorticalArea) -> bool:
	if area == null or BV == null or BV.WM == null:
		return false
	if WindowSelectGenomeObject.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var window: WindowSelectGenomeObject = BV.WM.loaded_windows[WindowSelectGenomeObject.WINDOW_NAME] as WindowSelectGenomeObject
	if window == null:
		return false
	return window.choose_scene_area(area)


func _quick_connect_click_prefers_cortical_volume() -> bool:
	if BV == null or BV.UI == null or BV.UI.selection_system == null:
		return false
	var selection: SelectionSystem = BV.UI.selection_system
	return QuickConnectDestinationPickLib.click_prefers_cortical_volume(
		selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT),
		selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON),
	)


func process_scene_pick_click(
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var current_space: PhysicsDirectSpaceState3D = _scene._world_3D.direct_space_state
	# Plate pick volumes sit in front of areas. Quick Connect must still receive the area click.
	if _quick_connect_click_prefers_cortical_volume():
		var cortical_hit: Dictionary = raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query())
		if not cortical_hit.is_empty():
			var cortical_collider: Node = cortical_hit.get(&"collider") as Node
			if cortical_collider != null and cortical_collider.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
				_handle_cortical_pick_click_event(
					bm_input_event,
					cortical_collider.get_parent() as UI_BrainMonitor_AbstractCorticalAreaRenderer,
					cortical_hit["position"],
					currently_moused_over_volumes,
				)
				return
	var clicked_at: Vector2 = _scene._pancake_cam.unproject_position(bm_input_event.get_ray_query().to)
	for pair in _scene.io_plates.io_plate_pairs: # the strip is small, so its name can be clicked too
		if is_instance_valid(pair) and pair.is_unused_io() and pair.get_region_title_screen_rect(_scene._pancake_cam).has_point(clicked_at):
			_on_io_plate_clicked(pair, bm_input_event)
			return
	var title_region: UI_BrainMonitor_BrainRegion3D = _title_in_front_of(clicked_at, raycast_first_cortical_renderer_hit(current_space, bm_input_event.get_ray_query()))
	if title_region != null:
		_activate_region_frame_click(title_region, bm_input_event)
		return
	var hit: Dictionary = current_space.intersect_ray(bm_input_event.get_ray_query())
	if hit.is_empty():
		if _scene._UI_layer_for_BM:
			_scene._UI_layer_for_BM.clear_plate_hover()
		return
	var hit_body: StaticBody3D = hit[&"collider"] as StaticBody3D
	if hit_body == null:
		return
	if hit_body.get_parent() is UI_BrainMonitor_AbstractCorticalAreaRenderer:
		var cortical_renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer = hit_body.get_parent()
		if cortical_renderer != null:
			_handle_cortical_pick_click_event(
				bm_input_event,
				cortical_renderer,
				hit["position"],
				currently_moused_over_volumes,
			)
	elif hit_body.get_parent() and hit_body.get_parent().get_script() and hit_body.get_parent().get_script().get_global_name() == "UI_BrainMonitor_BrainRegion3D":
		var picked_frame: UI_BrainMonitor_BrainRegion3D = hit_body.get_parent() as UI_BrainMonitor_BrainRegion3D
		if picked_frame != null and picked_frame.has_io_pair_spec():
			_on_io_plate_clicked(picked_frame, bm_input_event)
			return
		if picked_frame != null and picked_frame.is_external_io_anchor():
			return
		_activate_region_frame_click(picked_frame, bm_input_event)
	elif _is_region_plate_or_label_click_area(hit_body):
		if _scene._UI_layer_for_BM and not bm_input_event.button_pressed:
			_scene._UI_layer_for_BM.clear_plate_hover()


## Returns true when QuickConnectNeuron expects voxel selection via main click.
func should_disable_unit_group_auto_selection_for_click() -> bool:
	if BV == null or BV.WM == null:
		return false
	if WindowQuickConnectNeuron.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var quick_connect_neuron_window: Variant = BV.WM.loaded_windows[WindowQuickConnectNeuron.WINDOW_NAME]
	if quick_connect_neuron_window == null or not is_instance_valid(quick_connect_neuron_window):
		return false
	if quick_connect_neuron_window is WindowQuickConnectNeuron:
		return (quick_connect_neuron_window as WindowQuickConnectNeuron).expects_voxel_selection_on_primary_click()
	return false


## Returns true when QuickConnectNeuron expects selecting a whole cortical area with primary click.
func is_quick_connect_neuron_waiting_for_entire_area_selection() -> bool:
	if BV == null or BV.WM == null:
		return false
	if WindowQuickConnectNeuron.WINDOW_NAME not in BV.WM.loaded_windows:
		return false
	var quick_connect_neuron_window: Variant = BV.WM.loaded_windows[WindowQuickConnectNeuron.WINDOW_NAME]
	if quick_connect_neuron_window == null or not is_instance_valid(quick_connect_neuron_window):
		return false
	if quick_connect_neuron_window is WindowQuickConnectNeuron:
		return (quick_connect_neuron_window as WindowQuickConnectNeuron).expects_entire_area_selection_on_primary_click()
	return false


## TypedArray.erase / Dictionary.erase validate object arguments; a freed UI_BrainMonitor_CorticalArea
## reference must not be passed. Drops invalid keys/elements from hover-tracking structures.
func prune_invalid_cortical_refs_from_mouse_tracking() -> void:
	# Avoid Array.filter here: TypedArray + lambda can fail with "Cannot convert argument 1 from Object to Object"
	# when entries are freed during cache refresh (Godot 4.5).
	var pruned_volumes: Array[UI_BrainMonitor_CorticalArea] = []
	for v in previously_moused_over_volumes:
		if v != null and is_instance_valid(v):
			pruned_volumes.append(v)
	previously_moused_over_volumes = pruned_volumes
	var rebuilt: Dictionary[UI_BrainMonitor_CorticalArea, Array] = {}
	for k in previously_moused_over_cortical_area_neurons.keys():
		if is_instance_valid(k):
			rebuilt[k] = previously_moused_over_cortical_area_neurons[k]
	previously_moused_over_cortical_area_neurons = rebuilt


## Click on an agent plate: quick menu with Forget agent. On the unused inputs and outputs: a menu to open them.
func _on_io_plate_clicked(pair: UI_BrainMonitor_BrainRegion3D, bm_input_event: UI_BrainMonitor_InputEvent_Click) -> void:
	if pair.is_circuit_io(): # part of the circuit's base
		_activate_region_frame_click(_scene._brain_region_visualizations_by_ID.get(pair.io_pair_spec()["circuit"]), bm_input_event)
		return
	if not bm_input_event.button_pressed:
		return
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN and bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.SECONDARY:
		return
	var spec: Dictionary = pair.io_pair_spec()
	if BV == null or BV.WM == null:
		return
	if spec.get("kind") == UI_BrainMonitor_3DScene.IOPlatesLib.KIND_UNASSIGNED:
		BV.WM.spawn_io_plate_menu(spec, Callable(), Callable(), BV.UI.views.open_unused_io)
		return
	BV.WM.spawn_io_plate_menu(spec, _unlock_io_plates.bind(String(spec["uuid"])), _scene.transforms.start_io_plate_relocation.bind(pair))


func _unlock_io_plates(owner_agent_uuid: String) -> void:
	if FeagiCore == null or FeagiCore.requests == null:
		return
	await FeagiCore.requests.agents.unlock_io_plates(owner_agent_uuid)
	if is_instance_valid(_scene) and is_inside_tree():
		_scene.io_plates.request_io_plates_refresh()


## Hover text for any plate frame: agent/Unassigned pairs use the approved wording.
func _show_plate_frame_hover(region_frame: Node, plate_kind: String, fallback_name: String) -> void:
	if _scene._UI_layer_for_BM == null:
		return
	if region_frame is UI_BrainMonitor_BrainRegion3D and region_frame.is_circuit_io():
		var circuit: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(region_frame.io_pair_spec()["circuit"])
		fallback_name = String(circuit.friendly_name) if circuit != null else fallback_name
	elif region_frame != null and region_frame.has_method("has_io_pair_spec") and region_frame.has_io_pair_spec():
		var io_text: String = region_frame.io_pair_hover_text(plate_kind)
		if io_text != "":
			_scene._UI_layer_for_BM.show_io_plate_hover(io_text)
			return
	_scene._UI_layer_for_BM.show_plate_hover(fallback_name, plate_kind)


func selection_object_for_cortical_area(area: AbstractCorticalArea) -> GenomeObject:
	if area == null:
		return null
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return area
	var owner: GenomeClassifier = FeagiCore.feagi_local_cache.get_classifier_owning_area(area.cortical_ID)
	if owner == null:
		return area
	if owner.is_class_output_id(area.cortical_ID) or owner.is_answer_area_id(area.cortical_ID):
		return area
	return owner
