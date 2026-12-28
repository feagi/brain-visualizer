extends UIPart
class_name NeuronInspectors
## What the voxel and memory inspectors show: asks FEAGI about a neuron, and follows the pointer in live mode.


## True while live synapse inspector owns the view and area-to-area mapping curves must stay hidden.
var _suppress_cortical_mapping_for_live_synapse: bool = false

## Top bar "brain activity" tool: global connection curves vs voxel-level API inspector.
enum BRAIN_MONITOR_ACTIVITY_MODE { GLOBAL_NEURAL_CONNECTIONS = 0, VOXEL_INSPECTOR = 1, MEMORY_INSPECTOR = 2, CORTICAL_INSPECTOR = 3 }
var brain_monitor_activity_mode: BRAIN_MONITOR_ACTIVITY_MODE = BRAIN_MONITOR_ACTIVITY_MODE.GLOBAL_NEURAL_CONNECTIONS
var _voxel_inspector_fetch_generation: int = 0
var _live_voxel_inspector_generation: int = 0
var _live_voxel_key: String = ""
var _live_voxel_text: String = ""
var _live_voxel_inflight: bool = false
var live_voxel_hovering: bool = false
var _live_voxel_mouse_pos: Vector2 = Vector2.ZERO
var _live_voxel_overlay: UI_BrainMonitor_Overlay = null

## Brain monitor under the cursor. Synapse arcs are drawn here so plate and off-plate areas share one view.
var _live_voxel_brain_monitor: UI_BrainMonitor_3DScene = null
var _live_voxel_cortical_id: String = ""
var _live_voxel_coord: Vector3i = Vector3i.ZERO
var _live_voxel_area_name: String = ""
var _live_voxel_payload: Dictionary = {}

## True while the 3D synapse arcs were drawn for the hovered voxel, not the Inspect payload.
var _live_synapse_viz_active: bool = false
var _live_synapse_drawn_key: String = ""

## Fire-time membrane sample for the hovered voxel. Null until a visualization frame includes it.
var _live_firing_sample: Variant = null
var _memory_inspector_fetch_generation: int = 0
var _memory_neuron_fetch_generation: int = 0


func voxel_inspector_window() -> WindowVoxelInspector:
	if ui._window_manager == null:
		return null
	return ui._window_manager.loaded_windows.get(WindowVoxelInspector.WINDOW_NAME) as WindowVoxelInspector


## Called from the Voxel inspector window: fetch `/v1/cortical_area/voxel_neurons` for the chosen area and voxel.
## `synapse_page` is 0-based; outgoing/incoming synapse lists are paged together (see FEAGI API).
func request_voxel_inspector_fetch(cortical_id: StringName, coord: Vector3i, synapse_page: int = 0) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	var win := voxel_inspector_window()
	if win == null:
		ui._window_manager.spawn_voxel_inspector()
		win = voxel_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_error_line("FEAGI is not ready.")
		win.restore_pagination_after_failed_fetch()
		return
	_voxel_inspector_fetch_generation += 1
	var gen: int = _voxel_inspector_fetch_generation
	win.set_loading()
	_voxel_inspector_query_async(cortical_id, coord, synapse_page, gen)


func _voxel_inspector_query_async(cortical_id: StringName, coord: Vector3i, synapse_page: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.neurons.get_voxel_neurons(str(cortical_id), coord.x, coord.y, coord.z, synapse_page)
	if gen != _voxel_inspector_fetch_generation:
		return
	var win := voxel_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_json_content(_format_voxel_inspector_response(d))
		win.update_summary_from_response(d)
		win.set_last_successful_voxel_payload(d)
		win.update_synapse_pagination_from_response(d)
		if win.is_voxel_synapse_visualization_enabled() and not _live_synapse_viz_active:
			_voxel_inspector_apply_synapse_visualization(d)
	else:
		win.set_error_line(out.decode_response_as_generic_error_code()[1])
		win.restore_pagination_after_failed_fetch()


func _live_neuron_inspector_enabled() -> bool:
	var win := voxel_inspector_window()
	return win != null and win.is_live_inspector_enabled()


func _live_synapse_inspector_enabled() -> bool:
	var win := voxel_inspector_window()
	return win != null and win.is_live_synapse_inspector_enabled()


func _live_voxel_inspector_allowed() -> bool:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return false
	return VoxelInspectorSummary.live_hover_should_fetch(_live_neuron_inspector_enabled(), _live_synapse_inspector_enabled())


## Hover readout for voxel inspector. Does not replace the Inspect panel contents.
## Live neuron inspector shows the summary. Live synapse inspector draws the same arcs as Inspect.
func request_live_voxel_inspector(overlay: UI_BrainMonitor_Overlay, cortical_area: AbstractCorticalArea, coord: Vector3i, mouse_pos: Vector2) -> void:
	if overlay == null or cortical_area == null or not _live_voxel_inspector_allowed():
		end_live_voxel_inspector_hover(overlay)
		return
	_ensure_live_inspector_stop_overlay()
	var key: String = "%s:%d,%d,%d" % [cortical_area.cortical_ID, coord.x, coord.y, coord.z]
	var voxel_changed: bool = key != _live_voxel_key
	live_voxel_hovering = true
	_live_voxel_mouse_pos = mouse_pos
	_live_voxel_overlay = overlay
	_live_voxel_brain_monitor = overlay.owning_brain_monitor()
	var hovered_cortical_id: String = str(cortical_area.cortical_ID)
	if hovered_cortical_id != _live_voxel_cortical_id:
		_set_live_inspector_bulk_decode(hovered_cortical_id)
	_live_voxel_cortical_id = hovered_cortical_id
	_live_voxel_coord = coord
	_live_voxel_area_name = cortical_area.friendly_name
	if voxel_changed:
		_live_voxel_payload = {}
		_live_firing_sample = null
		_release_live_synapse_visualization(false)
	if key == _live_voxel_key and not _live_voxel_payload.is_empty():
		_present_live_inspector_hover()
		return
	if VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		var loading: String = VoxelInspectorSummary.format_live_inspector_status(cortical_area.friendly_name, coord, "Loading…")
		overlay.show_live_inspector(loading, mouse_pos)
	else:
		overlay.hide_live_inspector()
	if key == _live_voxel_key and _live_voxel_inflight:
		return
	if not FeagiCore.can_interact_with_feagi():
		_live_voxel_key = key
		_live_voxel_inflight = false
		if VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
			_live_voxel_text = VoxelInspectorSummary.format_live_inspector_status(cortical_area.friendly_name, coord, "FEAGI is not ready.")
			overlay.show_live_inspector(_live_voxel_text, mouse_pos)
		else:
			_live_voxel_text = ""
			overlay.hide_live_inspector()
		return
	_live_voxel_key = key
	_live_voxel_text = ""
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = true
	_live_voxel_query_async(cortical_area.friendly_name, cortical_area.cortical_ID, coord, key, _live_voxel_inspector_generation)


func _live_voxel_query_async(area_name: String, cortical_id: StringName, coord: Vector3i, key: String, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.neurons.get_voxel_neurons(str(cortical_id), coord.x, coord.y, coord.z, 0)
	if gen != _live_voxel_inspector_generation:
		return
	_live_voxel_inflight = false
	if key != _live_voxel_key or not live_voxel_hovering:
		return
	if out.success:
		_live_voxel_payload = out.decode_response_as_dict()
		_live_voxel_area_name = area_name
		_live_voxel_coord = coord
		_present_live_inspector_hover()
		return
	_release_live_synapse_visualization(true)
	if not VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		_live_voxel_text = ""
		if _live_voxel_overlay != null and is_instance_valid(_live_voxel_overlay):
			_live_voxel_overlay.hide_live_inspector()
		return
	var text: String = VoxelInspectorSummary.format_live_inspector_status(area_name, coord, out.decode_response_as_string())
	_live_voxel_text = text
	if _live_voxel_overlay != null and is_instance_valid(_live_voxel_overlay):
		_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)


## Latest visualization frame. Firing neurons report membrane potential at spike time;
## the neuron array itself is already reset to 0.

## Whether the live voxel inspector currently has a hovered voxel.
var is_live_voxel_hovering: bool:
	get: return live_voxel_hovering

## Latest fire-time sample for the hovered voxel ({found, value, count}), or null before the first frame.
var live_inspector_firing_sample: Variant:
	get: return _live_firing_sample


## Hover [param coord] of [param cortical_area] with the live neuron inspector as if the mouse were over it:
## switches to voxel-inspector mode, opens the Voxel Inspector with live readout on, and requests the hover
## on the first Brain Monitor. Returns false when no Brain Monitor overlay exists.
func debug_hover_live_inspector(cortical_area: AbstractCorticalArea, coord: Vector3i) -> bool:
	var overlay: UI_BrainMonitor_Overlay = _debug_first_brain_monitor_overlay()
	if overlay == null:
		return false
	brain_monitor_activity_mode = BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR
	var win: WindowVoxelInspector = ui._window_manager.spawn_voxel_inspector()
	win.set_live_inspector_enabled(true)
	request_live_voxel_inspector(overlay, cortical_area, coord, Vector2(200, 200))
	return true


## End a hover started by [method debug_hover_live_inspector] and turn the live readout off.
func debug_end_live_inspector_hover() -> void:
	end_live_voxel_inspector_hover(_debug_first_brain_monitor_overlay())
	var win := voxel_inspector_window()
	if win != null:
		win.set_live_inspector_enabled(false)


func _debug_first_brain_monitor_overlay() -> UI_BrainMonitor_Overlay:
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm != null and bm._UI_layer_for_BM != null:
			return bm._UI_layer_for_BM
	return null


## Have the visualization sink decode the hovered area's packets so the readout gets fire-time potentials.
func _set_live_inspector_bulk_decode(cortical_id: String) -> void:
	if FeagiCore == null or FeagiCore.network == null or FeagiCore.network.visualization_sink == null:
		return
	var ids: Array = [] if cortical_id.is_empty() else [cortical_id]
	FeagiCore.network.visualization_sink.bulk_decode_registry.set_source_ids(Type11BulkDecodeRegistry.SOURCE_LIVE_INSPECTOR, ids)


func note_live_inspector_firing_frame(areas: Dictionary) -> void:
	if not live_voxel_hovering or _live_voxel_cortical_id.is_empty():
		return
	var sample: Dictionary = _firing_sample_for_hovered_voxel(areas)
	if _firing_samples_match(_live_firing_sample, sample):
		return
	_live_firing_sample = sample
	if _live_voxel_payload.is_empty():
		return
	_publish_live_inspector_text()


func _firing_sample_for_hovered_voxel(areas: Dictionary) -> Dictionary:
	var want: String = _live_voxel_cortical_id.to_lower()
	for cortical_id in areas.keys():
		var clean: String = String(cortical_id).strip_edges().replace("'", "").replace('"', "")
		if clean.to_lower() != want:
			continue
		var area_any: Variant = areas.get(cortical_id, null)
		if not (area_any is Dictionary):
			break
		var area_data: Dictionary = area_any
		var x_array: PackedInt32Array = area_data.get("x_array", PackedInt32Array()) as PackedInt32Array
		var y_array: PackedInt32Array = area_data.get("y_array", PackedInt32Array()) as PackedInt32Array
		var z_array: PackedInt32Array = area_data.get("z_array", PackedInt32Array()) as PackedInt32Array
		var p_array: PackedFloat32Array = area_data.get("p_array", PackedFloat32Array()) as PackedFloat32Array
		return VoxelInspectorSummary.firing_membrane_at_coordinate(x_array, y_array, z_array, p_array, _live_voxel_coord)
	return {"found": false, "value": 0.0, "count": 0}


func _firing_samples_match(current: Variant, next: Dictionary) -> bool:
	var current_found: bool = current is Dictionary and bool((current as Dictionary).get("found", false))
	var next_found: bool = bool(next.get("found", false))
	if current_found != next_found:
		return false
	if not next_found:
		return true
	return int((current as Dictionary).get("count", 0)) == int(next.get("count", 0)) and is_equal_approx(float((current as Dictionary).get("value", 0.0)), float(next.get("value", 0.0)))


func _publish_live_inspector_text() -> void:
	if _live_voxel_overlay == null or not is_instance_valid(_live_voxel_overlay):
		return
	if not VoxelInspectorSummary.live_hover_shows_summary(_live_neuron_inspector_enabled()):
		_live_voxel_text = ""
		_live_voxel_overlay.hide_live_inspector()
		return
	var firing_sample: Variant = _live_firing_sample if _live_firing_sample is Dictionary and bool((_live_firing_sample as Dictionary).get("found", false)) else null
	var text: String = VoxelInspectorSummary.format_live_inspector_text(_live_voxel_area_name, _live_voxel_coord, _live_voxel_payload, firing_sample)
	if text == _live_voxel_text:
		_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)
		return
	_live_voxel_text = text
	_live_voxel_overlay.show_live_inspector(text, _live_voxel_mouse_pos)


## Summary box and/or synapse arcs for the voxel currently under the cursor.
func _present_live_inspector_hover() -> void:
	_publish_live_inspector_text()
	if not VoxelInspectorSummary.live_hover_shows_synapses(_live_synapse_inspector_enabled()):
		_release_live_synapse_visualization(true)
		return
	if _live_voxel_payload.is_empty() or _live_synapse_drawn_key == _live_voxel_key:
		return
	_live_synapse_viz_active = true
	_live_synapse_drawn_key = _live_voxel_key
	_voxel_inspector_apply_synapse_visualization(_live_voxel_payload)


func _ensure_live_inspector_stop_overlay() -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	if VoxelInspectorSummary.live_hover_should_fetch(_live_neuron_inspector_enabled(), _live_synapse_inspector_enabled()):
		ui.connection_inspector.set_live_inspector_stop_overlay(true)


## Live neuron inspector was turned off. Synapse hover keeps running when that toggle is still on.
func on_live_neuron_inspector_disabled() -> void:
	_live_voxel_text = ""
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.hide_live_voxel_inspector()
	if _live_synapse_inspector_enabled():
		_ensure_live_inspector_stop_overlay()
		return
	clear_live_voxel_inspector()


## Live synapse inspector toggled. Hover arcs use the same payload shape as Inspect.
func on_live_synapse_inspector_toggled(enabled: bool) -> void:
	if enabled:
		_set_cortical_mapping_suppressed_for_live_synapse(true)
		_ensure_live_inspector_stop_overlay()
		if live_voxel_hovering and not _live_voxel_payload.is_empty():
			_present_live_inspector_hover()
		return
	_release_live_synapse_visualization(true)
	_set_cortical_mapping_suppressed_for_live_synapse(false)
	if _live_neuron_inspector_enabled():
		_ensure_live_inspector_stop_overlay()
		return
	clear_live_voxel_inspector()


func cortical_mapping_suppressed_for_live_synapse_inspector() -> bool:
	return _suppress_cortical_mapping_for_live_synapse


## Re-applies mapping suppression when the voxel inspector is opened with the synapse toggle still on.
func sync_cortical_mapping_for_live_synapse_inspector() -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		return
	if not VoxelInspectorSummary.suppress_cortical_mapping(_live_synapse_inspector_enabled()):
		return
	_set_cortical_mapping_suppressed_for_live_synapse(true)


func _set_cortical_mapping_suppressed_for_live_synapse(suppressed: bool) -> void:
	_suppress_cortical_mapping_for_live_synapse = suppressed
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.lines.set_cortical_mapping_curves_suppressed(suppressed)


## Inspect's 3D synapse toggle. Live hover arcs take priority until the pointer leaves the voxel.
func on_voxel_synapse_visualization_toggled(enabled: bool) -> void:
	if enabled:
		if not _live_synapse_viz_active:
			request_voxel_synapse_visualization_rebuild()
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	_live_synapse_viz_active = false
	_live_synapse_drawn_key = ""
	if _live_synapse_inspector_enabled() and live_voxel_hovering and not _live_voxel_payload.is_empty():
		_live_synapse_viz_active = true
		_live_synapse_drawn_key = _live_voxel_key
		_voxel_inspector_apply_synapse_visualization(_live_voxel_payload)


func _release_live_synapse_visualization(restore_static: bool) -> void:
	var was_active: bool = _live_synapse_viz_active
	_live_synapse_viz_active = false
	_live_synapse_drawn_key = ""
	if not was_active:
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	if not restore_static:
		return
	var win := voxel_inspector_window()
	if win != null and win.is_voxel_synapse_visualization_enabled():
		request_voxel_synapse_visualization_rebuild()


## Drops the hover box and cancels an in-flight live fetch. Safe to call when the pointer leaves a voxel.
func end_live_voxel_inspector_hover(overlay: UI_BrainMonitor_Overlay) -> void:
	live_voxel_hovering = false
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = false
	_live_voxel_key = ""
	_live_voxel_text = ""
	_live_voxel_overlay = null
	_live_voxel_brain_monitor = null
	_live_voxel_payload = {}
	_live_firing_sample = null
	_live_voxel_cortical_id = ""
	_set_live_inspector_bulk_decode("")
	_release_live_synapse_visualization(true)
	if overlay != null and is_instance_valid(overlay):
		overlay.hide_live_inspector()


## Hides the hover box on every brain monitor and drops live synapse arcs.
func clear_live_voxel_inspector() -> void:
	if ui.connection_inspector.stop_overlay_for_live_inspector:
		ui.connection_inspector.set_live_inspector_stop_overlay(false)
	_release_live_synapse_visualization(true)
	if _suppress_cortical_mapping_for_live_synapse:
		_set_cortical_mapping_suppressed_for_live_synapse(false)
	live_voxel_hovering = false
	_live_voxel_inspector_generation += 1
	_live_voxel_inflight = false
	_live_voxel_key = ""
	_live_voxel_text = ""
	_live_voxel_overlay = null
	_live_voxel_brain_monitor = null
	_live_voxel_payload = {}
	_live_firing_sample = null
	_live_voxel_cortical_id = ""
	_set_live_inspector_bulk_decode("")
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.hide_live_voxel_inspector()


## Rebuild 3D voxel synapse arcs from the last successful Inspect payload (toggle on).
func request_voxel_synapse_visualization_rebuild() -> void:
	var win := voxel_inspector_window()
	if win == null:
		return
	var d: Dictionary = win.get_last_successful_voxel_payload()
	if d.is_empty():
		return
	_voxel_inspector_apply_synapse_visualization(d)


func _voxel_inspector_apply_synapse_visualization(d: Dictionary) -> void:
	var cid: String = str(d.get("cortical_id", ""))
	if cid.is_empty() or FeagiCore.feagi_local_cache == null:
		return
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(
		StringName(cid),
		null
	)
	if area == null:
		return
	var bm: UI_BrainMonitor_3DScene = _brain_monitor_for_voxel_synapse_draw(str(area.cortical_ID))
	if bm == null:
		bm = ui.views.get_brain_monitor_for_cortical_area(area)
	if bm == null:
		return
	clear_voxel_synapse_visualization_all_brain_monitors()
	bm.voxel_synapses.rebuild_voxel_synapse_visualization_from_api_payload(d)


## Prefer the hovered view when it actually displays the area, so arcs to off-plate areas stay in that view.
func _brain_monitor_for_voxel_synapse_draw(cortical_id: String) -> UI_BrainMonitor_3DScene:
	var hovered_hosts: bool = (
		_live_voxel_brain_monitor != null
		and is_instance_valid(_live_voxel_brain_monitor)
		and _live_voxel_brain_monitor.has_cortical_area_visualization(cortical_id)
	)
	if VoxelInspectorSummary.prefer_hovered_monitor_for_synapses(hovered_hosts):
		return _live_voxel_brain_monitor
	var fallback: UI_BrainMonitor_3DScene = null
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm == null or not is_instance_valid(bm):
			continue
		if not bm.has_cortical_area_visualization(cortical_id):
			continue
		if bm.is_visible_in_tree():
			return bm
		fallback = bm
	return fallback


func clear_voxel_synapse_visualization_all_brain_monitors() -> void:
	for bm in ui.views.find_all_brain_monitors_in_scene_tree():
		if bm != null and is_instance_valid(bm):
			bm.voxel_synapses.clear_voxel_synapse_visualization()


func _format_voxel_inspector_response(d: Dictionary) -> String:
	# JSON.parse() in Godot stores every number as float; stringify would show 1.0 for integers.
	var normalized: Variant = _json_floats_whole_to_int_for_display(d)
	var s: String = JSON.stringify(normalized, "\t")
	if s.length() > 4000:
		s = s.substr(0, 4000) + "\n...(truncated)"
	return s


## Recursively convert float variants that are mathematically integers to int so JSON.stringify prints 1 not 1.0.
func _json_floats_whole_to_int_for_display(v: Variant) -> Variant:
	var t: int = typeof(v)
	if t == TYPE_FLOAT:
		var f: float = v
		if not is_finite(f):
			return v
		var r: float = roundf(f)
		if is_equal_approx(f, r):
			return int(r)
		return v
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		var out: Dictionary = {}
		for k in d.keys():
			out[k] = _json_floats_whole_to_int_for_display(d[k])
		return out
	if t == TYPE_ARRAY:
		var a: Array = v
		var out: Array = []
		out.resize(a.size())
		for i in range(a.size()):
			out[i] = _json_floats_whole_to_int_for_display(a[i])
		return out
	return v


func _memory_inspector_window() -> WindowMemoryInspector:
	if ui._window_manager == null:
		return null
	return ui._window_manager.loaded_windows.get(WindowMemoryInspector.WINDOW_NAME) as WindowMemoryInspector


## Fetch `/v1/cortical_area/memory` for the selected memory cortical area (a page of its memories).
func request_memory_inspector_fetch(cortical_id: StringName, page: int = 0, page_size: int = 32) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR:
		return
	var win := _memory_inspector_window()
	if win == null:
		ui._window_manager.spawn_memory_inspector()
		win = _memory_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_error_line("FEAGI is not ready.")
		win.restore_pagination_after_failed_fetch()
		return
	_memory_inspector_fetch_generation += 1
	var gen: int = _memory_inspector_fetch_generation
	win.set_loading()
	_memory_inspector_query_async(cortical_id, page, page_size, gen)


func _memory_inspector_query_async(cortical_id: StringName, page: int, page_size: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.neurons.get_memory_cortical_area(str(cortical_id), page, page_size)
	if gen != _memory_inspector_fetch_generation:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_area_json_content(_format_voxel_inspector_response(d))
		win.update_summary_from_response(d)
		win.update_area_pagination_from_response(d)
		win.update_memory_list_from_response(d)
	else:
		win.set_error_line(out.decode_response_as_generic_error_code()[1])
		win.restore_pagination_after_failed_fetch()


## Fetch `/v1/connectome/memory_neuron` for one memory, by its area and number (detail JSON).
func request_memory_neuron_detail_fetch(cortical_id: StringName, number: int) -> void:
	if brain_monitor_activity_mode != BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if not FeagiCore.can_interact_with_feagi():
		win.set_neuron_error_line("FEAGI is not ready.")
		return
	_memory_neuron_fetch_generation += 1
	var gen: int = _memory_neuron_fetch_generation
	win.set_neuron_loading()
	_memory_neuron_query_async(cortical_id, number, gen)


func _memory_neuron_query_async(cortical_id: StringName, number: int, gen: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.neurons.get_memory_neuron(str(cortical_id), number)
	if gen != _memory_neuron_fetch_generation:
		return
	var win := _memory_inspector_window()
	if win == null:
		return
	if out.success:
		var d: Dictionary = out.decode_response_as_dict()
		win.set_neuron_json_content(_format_voxel_inspector_response(d))
		win.show_memory_details(d)
	elif out.decode_response_as_string().contains("MemoryForgotten"):
		win.set_neuron_json_content(out.decode_response_as_string())
		win.show_memory_forgotten(number)
	else:
		win.set_neuron_error_line("There is no memory neuron %d." % number if out.response_code == 404 else "FEAGI could not look up neuron %d: %s" % [number, out.decode_response_as_generic_error_code()[1]])
