extends Node
class_name UI_BrainMonitor_BoxSelectSession
## Selecting areas by dragging a box over them. The geometry is in UI_BrainMonitor_BoxSelect.gd.

const BoxSelectLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_BoxSelect.gd")

@export var multi_select_key: Key = KEY_SHIFT
var _box_select = BoxSelectLib.new()

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "BoxSelectSession"
	_scene = scene


func is_box_select_active() -> bool:
	return _box_select.is_active()


func cancel_box_select() -> void:
	_cancel_box_select()


func _box_select_is_allowed() -> bool:
	if _scene.is_isolated_cortical_inspect():
		return false
	if _scene.transforms._manipulation_active:
		return false
	if _scene.quick_connect._qc_guide_active:
		return false
	if BV != null and BV.UI != null and BV.UI.selection_system != null:
		if BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT):
			return false
		if BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
			return false
	if _scene.scene_pointer.should_disable_unit_group_auto_selection_for_click():
		return false
	if _scene.scene_pointer.is_quick_connect_neuron_waiting_for_entire_area_selection():
		return false
	return true


func _update_box_select_pointer() -> void:
	_box_select.update_pointer(_scene.scene_pointer.get_bm_mouse_position())
	if _box_select.is_dragging() and _scene._UI_layer_for_BM != null:
		_scene._UI_layer_for_BM.set_box_select_rect(_box_select.get_screen_rect())


func _restore_tank_pan_after_box_select() -> void:
	if _scene._pancake_cam != null and not _scene.transforms._manipulation_dragging:
		_scene._pancake_cam.set_tank_pan_enabled(true)


func _cancel_box_select() -> void:
	if not _box_select.is_active():
		return
	_box_select.reset()
	_restore_tank_pan_after_box_select()
	if _scene._UI_layer_for_BM != null:
		_scene._UI_layer_for_BM.clear_box_select_rect()


func _try_handle_box_select_click(
	bm_input_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> bool:
	if bm_input_event.button != UI_BrainMonitor_InputEvent_Abstract.CLICK_BUTTON.MAIN:
		return false
	if bm_input_event.button_pressed:
		if not ModifierKeys.is_key_held(multi_select_key) or not _box_select_is_allowed():
			return false
		_box_select.begin_press(_scene.scene_pointer.get_bm_mouse_position())
		if _scene._pancake_cam != null:
			_scene._pancake_cam.set_tank_pan_enabled(false)
		return true
	if not _box_select.is_active():
		return false
	_box_select.update_pointer(_scene.scene_pointer.get_bm_mouse_position())
	var screen_rect: Rect2 = _box_select.get_screen_rect()
	var ended_phase: int = _box_select.finish()
	_restore_tank_pan_after_box_select()
	if _scene._UI_layer_for_BM != null:
		_scene._UI_layer_for_BM.clear_box_select_rect()
	if ended_phase == BoxSelectLib.PHASE.DRAGGING:
		_commit_box_select(screen_rect)
		return true
	_replay_deferred_shift_click(bm_input_event, currently_moused_over_volumes)
	return true


func _replay_deferred_shift_click(
	release_event: UI_BrainMonitor_InputEvent_Click,
	currently_moused_over_volumes: Array[UI_BrainMonitor_CorticalArea],
) -> void:
	var press_event: UI_BrainMonitor_InputEvent_Click = UI_BrainMonitor_InputEvent_Click.new(
		release_event.all_buttons_being_held,
		release_event.ray_start_point,
		release_event.ray_end_point,
		true,
		release_event.button_double_clicked,
		release_event.button,
		false,
		release_event.ctrl_pressed,
		release_event.shift_pressed,
		release_event.alt_pressed,
	)
	_scene.scene_pointer.process_scene_pick_click(press_event, currently_moused_over_volumes)


func _commit_box_select(screen_rect: Rect2) -> void:
	if _scene._pancake_cam == null or BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	var entries: Array = []
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz) or viz.cortical_area == null:
			continue
		var target: Node = viz.box_select_bounds_node()
		if target == null or not is_instance_valid(target):
			continue
		var aabb: AABB = _scene.scene_bounds.compute_world_aabb(target)
		if aabb.size == Vector3.ZERO and aabb.position.is_equal_approx(Vector3.ZERO):
			continue
		var points: Array[Vector2] = BoxSelectLib.project_aabb_corners(
			aabb,
			func(p: Vector3) -> bool: return _scene._pancake_cam.is_position_behind(p),
			func(p: Vector3) -> Vector2: return _scene._pancake_cam.unproject_position(p),
		)
		entries.append({
			&"object": _scene.scene_pointer.selection_object_for_cortical_area(viz.cortical_area),
			&"bounds": BoxSelectLib.screen_bounds_from_points(points),
		})
	var circuits: Array[GenomeObject] = _circuits_inside(screen_rect)
	entries = entries.filter(func(entry: Dictionary) -> bool: return not _is_in_any(entry[&"object"], circuits))
	var selected_raw: Array = BoxSelectLib.collect_overlapping_objects(entries, screen_rect)
	selected_raw.append_array(circuits)
	if selected_raw.is_empty():
		return
	var selected: Array[GenomeObject] = []
	for obj in selected_raw:
		if obj is GenomeObject:
			selected.append(obj as GenomeObject)
	if selected.is_empty():
		return
	var selection_system: SelectionSystem = BV.UI.selection_system
	selection_system.clear_all_highlighted()
	selection_system.add_many_to_highlighted(selected)
	selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_3D_SCENE, selected)


## A circuit counts only when all of its base is in [param screen_rect], because one can be dragged over to get at what stands on it.
func _circuits_inside(screen_rect: Rect2) -> Array[GenomeObject]:
	var inside: Array[GenomeObject] = []
	for viz: UI_BrainMonitor_BrainRegion3D in _scene.circuit_boxes._region_vizs():
		var base: AABB = viz.get_circuit_base_world_aabb()
		if viz.representing_region == null or base.size == Vector3.ZERO or not viz.is_visible_in_tree():
			continue
		var all_in := true
		for corner in 8:
			var at := base.get_endpoint(corner)
			if _scene._pancake_cam.is_position_behind(at) or not screen_rect.has_point(_scene._pancake_cam.unproject_position(at)):
				all_in = false
				break
		if all_in:
			inside.append(viz.representing_region)
	return inside.filter(func(circuit: GenomeObject) -> bool: return not _is_in_any(circuit, inside))


static func _is_in_any(object: GenomeObject, circuits: Array[GenomeObject]) -> bool:
	var parent: BrainRegion = object.current_parent_region if object != null else null
	while parent != null:
		if parent in circuits:
			return true
		parent = parent.current_parent_region
	return false
