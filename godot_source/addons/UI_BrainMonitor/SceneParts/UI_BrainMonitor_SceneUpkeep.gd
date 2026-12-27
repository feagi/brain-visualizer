extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_SceneUpkeep
## Keeps the scene the same as the genome when areas and circuits come, go or change.


# Coalesces the three cache-reload handlers (genome_cache_replaced, cortical_areas_reloaded,
# brain_regions_reloaded) into a single full rebuild per frame. A hash refresh emits two of these
# back-to-back and a full genome load adds the third; without coalescing each one runs a complete
# teardown+rebuild of every cortical area in the same frame, flooding Godot's CallQueue with deferred
# calls (overflow crash) and leaving deferred work queued on just-freed nodes (dangling-callable crash).
var _cache_rebuild_pending: bool = false

## Set by genome replacement, region reloads and cortical ID remaps: the pending coalesced rebuild must be a full
## teardown. Without it the rebuild is a partial reconcile that keeps existing visuals. A full request wins the frame.
var _cache_full_rebuild_requested: bool = false
var _picks_are_of_last_brain: bool = false

## Debug counters (printed when BV_REGION_RELOAD_DEBUG is on).
var _dbg_full_teardown_count: int = 0
var _dbg_partial_reconcile_count: int = 0


func _region_reload_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_REGION_RELOAD_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"


func _invariant_core_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_INVARIANT_CORE_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"


var _moved_out: Dictionary = {}


## An area left a circuit that is drawn here. Its circuit gave the drawing back, which now stands free at its genome position.
func on_area_left_circuit(area: AbstractCorticalArea) -> void:
	_moved_out[area] = true
	_scene.circuit_boxes.request_arrange()


func drop_moved_out() -> void:
	if UI_BrainMonitor_BrainRegion3D.are_refreshes_held():
		return # its circuits have not been redrawn yet
	for area: AbstractCorticalArea in _moved_out.keys():
		var viz: UI_BrainMonitor_CorticalArea = _scene._read_cortical_visualization(area.cortical_ID)
		if viz != null and viz.get_parent() != _scene._node_3D_root:
			continue # the circuit has not given it back yet, or another one has it
		_moved_out.erase(area)
		if viz == null or _scene._isolated_cortical_area != null:
			continue
		if not (is_area_direct_child_of_representing_region(area) or is_area_input_output_of_child_region(area) or is_area_input_output_of_region(area) or should_show_feagi_invariant_core_in_this_monitor(area) or _scene.io_plates.should_show_root_io_volume(area)):
			_scene.release_external_io_visualization(viz)


func add_brain_region_frame(brain_region: BrainRegion):  # -> UI_BrainMonitor_BrainRegion3D
	if brain_region.region_ID in _scene._brain_region_visualizations_by_ID:
		push_warning("Unable to add to BM already existing brain region of ID %s!" % brain_region.region_ID)
		return null
	
	var brain_region_script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	var region_frame = brain_region_script.new()  # UI_BrainMonitor_BrainRegion3D
	_scene._node_3D_root.add_child(region_frame)
	region_frame.setup(brain_region)
	_scene._brain_region_visualizations_by_ID[brain_region.region_ID] = region_frame
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] Added plate region_id=%s parent=%s children=%d input_links=%d output_links=%d partials=%d" % [
			String(brain_region.region_ID),
			String(brain_region.current_parent_region.region_ID) if brain_region.current_parent_region != null else "none",
			brain_region.contained_cortical_areas.size(),
			brain_region.input_open_chain_links.size(),
			brain_region.output_open_chain_links.size(),
			brain_region.partial_mappings.size(),
		])
	
	# Connect region frame signals
	region_frame.region_double_clicked.connect(_on_brain_region_double_clicked)
	brain_region.about_to_be_deleted.connect(_remove_brain_region_frame.bind(brain_region))
	_scene.circuit_boxes.update()
	_scene.compact_view.request()
	_scene.framing.keep_in_frame()
	
	return region_frame


## False for an area that has no place here any more: its circuit left, or moved into another one.
func _belongs_in_this_view(area: AbstractCorticalArea) -> bool:
	return (is_area_direct_child_of_representing_region(area) and not area_hidden_as_memory_in_this_monitor(area)) \
		or is_area_input_output_of_child_region(area) or is_area_input_output_of_region(area) \
		or should_show_feagi_invariant_core_in_this_monitor(area) or _scene.io_plates.should_show_root_io_volume(area) \
		or (_scene.io_plates.external_io_plates != null and is_instance_valid(_scene.io_plates.external_io_plates) and _scene.io_plates.external_io_plates.holds_external_area(area)) \
		or _scene.io_plates.io_plate_pair_holds_area(area)


## A circuit's frame hands its areas back to the view when it goes. Those that went with the circuit would stay on the floor.
func drop_areas_of_gone_circuit() -> void:
	if _scene._representing_region == null or _scene._isolated_cortical_area != null:
		return
	var dropped := false
	for area_id in _scene._cortical_visualizations_by_ID.keys():
		var viz: Variant = _scene._cortical_visualizations_by_ID.get(area_id)
		if is_instance_valid(viz) and viz.cortical_area != null and not _belongs_in_this_view(viz.cortical_area):
			_scene._remove_cortical_area(viz.cortical_area)
			dropped = true
	if dropped: # a circuit's plate may show one of them
		_refresh_existing_region_plates_after_cortical_rebuild()


func _remove_brain_region_frame(brain_region: BrainRegion) -> void:
	if brain_region.region_ID not in _scene._brain_region_visualizations_by_ID:
		push_warning("Unable to remove from BM nonexistant brain region of ID %s!" % brain_region.region_ID)
		return
	var region_frame = _scene._brain_region_visualizations_by_ID[brain_region.region_ID]  # UI_BrainMonitor_BrainRegion3D
	if region_frame != null and is_instance_valid(region_frame):
		if region_frame.has_method("detach_shared_cortical_visualizations"):
			region_frame.detach_shared_cortical_visualizations()
		region_frame.queue_free()
	_scene._brain_region_visualizations_by_ID.erase(brain_region.region_ID)
	var on_deleted: Callable = _remove_brain_region_frame.bind(brain_region)
	if brain_region.about_to_be_deleted.is_connected(on_deleted): # it may get a new frame later
		brain_region.about_to_be_deleted.disconnect(on_deleted)
	_scene.circuit_boxes.request_arrange()
	drop_areas_of_gone_circuit.call_deferred()


func _on_brain_region_double_clicked(brain_region: BrainRegion) -> void:
	BV.WM.spawn_3d_brain_monitor_tab.call_deferred(brain_region)
	


## If [param area] stands on the input or output plate of [param region].
static func is_on_plate_of(area: AbstractCorticalArea, region: BrainRegion) -> bool:
	return area != null and region != null and (region.has_input_or_output(area) or UI_BrainMonitor_3DScene.GenomeClassifierLib.area_is_classifier_plate_face(area, region))


func is_area_input_output_of_region(area: AbstractCorticalArea) -> bool:
	return is_on_plate_of(area, _scene._representing_region)


func is_area_input_output_of_child_region(area: AbstractCorticalArea) -> bool:
	return _scene._representing_region.contained_regions.any(func(child: BrainRegion) -> bool: return is_on_plate_of(area, child))


func connect_representing_region_dynamic_signals(region: BrainRegion) -> void:
	if region == null:
		return
	if not region.cortical_area_added_to_region.is_connected(_scene._add_cortical_area):
		region.cortical_area_added_to_region.connect(_scene._add_cortical_area)
	if not region.cortical_area_removed_from_region.is_connected(_scene._remove_cortical_area):
		region.cortical_area_removed_from_region.connect(_scene._remove_cortical_area)
	if not region.subregion_added_to_region.is_connected(add_brain_region_frame):
		region.subregion_added_to_region.connect(add_brain_region_frame)
	if not region.subregion_removed_from_region.is_connected(_remove_brain_region_frame):
		region.subregion_removed_from_region.connect(_remove_brain_region_frame)
	if not region.friendly_name_updated.is_connected(_scene._on_representing_region_friendly_name_updated):
		region.friendly_name_updated.connect(_scene._on_representing_region_friendly_name_updated)


func _disconnect_representing_region_dynamic_signals(region: BrainRegion) -> void:
	if region == null or not is_instance_valid(region):
		return
	if region.cortical_area_added_to_region.is_connected(_scene._add_cortical_area):
		region.cortical_area_added_to_region.disconnect(_scene._add_cortical_area)
	if region.cortical_area_removed_from_region.is_connected(_scene._remove_cortical_area):
		region.cortical_area_removed_from_region.disconnect(_scene._remove_cortical_area)
	if region.subregion_added_to_region.is_connected(add_brain_region_frame):
		region.subregion_added_to_region.disconnect(add_brain_region_frame)
	if region.subregion_removed_from_region.is_connected(_remove_brain_region_frame):
		region.subregion_removed_from_region.disconnect(_remove_brain_region_frame)
	if region.friendly_name_updated.is_connected(_scene._on_representing_region_friendly_name_updated):
		region.friendly_name_updated.disconnect(_scene._on_representing_region_friendly_name_updated)


## After FEAGI reconnect the cache replaces BrainRegion instances; keep this scene on the live object and signals.
func _ensure_representing_region_from_cache() -> void:
	if _scene._representing_region == null:
		return
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.brain_regions == null:
		return
	var regions: BrainRegionsCache = FeagiCore.feagi_local_cache.brain_regions
	var fresh: Variant = regions.available_brain_regions.get(_scene._representing_region.region_ID)
	# Another brain has a root with another ID. The view of the root then shows the new one.
	if fresh == null and _scene._representing_region.current_parent_region == null and not _scene._representing_region.is_display_only and regions.is_root_available():
		fresh = regions.get_root_region()
		_scene.framing.opened_at_msec = Time.get_ticks_msec() # frames the new brain as it did the first one
	if fresh == null or not (fresh is BrainRegion):
		return
	var new_region: BrainRegion = fresh as BrainRegion
	if new_region == _scene._representing_region:
		return
	_disconnect_representing_region_dynamic_signals(_scene._representing_region)
	_scene._representing_region = new_region
	connect_representing_region_dynamic_signals(_scene._representing_region)
	_scene._update_tab_title_after_setup() # another brain may use the same ID for a circuit of another name


func strip_classifier_internal_memory_visuals() -> void:
	_strip_classifier_internal_memory_visuals()


## An area's classifier role or name changed after it was added (details arrive after creation, or it was renamed). When it
## now counts as a hidden classifier internal, only that area is removed. Replaces the sweep that ran on every add.
func on_area_classifier_hide_inputs_changed(area: AbstractCorticalArea) -> void:
	if area == null or area.cortical_ID not in _scene._cortical_visualizations_by_ID:
		return
	if GenomeClassifier.should_hide_area_in_brain_monitor(area):
		_scene._remove_cortical_area(area)


var _classifier_strip_pending: bool = false


## One coalesced sweep after a burst of adds: dead entries are forgotten and classifier internals hidden once, not once per add.
func schedule_classifier_strip_sweep() -> void:
	if _classifier_strip_pending:
		return
	_classifier_strip_pending = true
	_run_classifier_strip_sweep.call_deferred()


func _run_classifier_strip_sweep() -> void:
	_classifier_strip_pending = false
	if is_inside_tree():
		_strip_classifier_internal_memory_visuals()


func on_area_renamed_for_classifier_hide(_new_name: StringName, area: AbstractCorticalArea) -> void:
	on_area_classifier_hide_inputs_changed(area)


## Sweeps every area drawn here: hides classifier internals and forgets dead entries. Not run per add (see
## [method _add_cortical_area]); called after a classifier refresh (FEAGIRequests) and once, deferred, after a burst of adds.
func _strip_classifier_internal_memory_visuals() -> void:
	# Snapshot keys. Do not assign dict values to typed vars: Godot 4.5 throws
	# "Trying to assign invalid previously freed instance" after a plate teardown.
	var ids_snapshot: Array = _scene._cortical_visualizations_by_ID.keys()
	var hide_ids: Array = []
	var dead_ids: Array = []
	for cortical_id in ids_snapshot:
		var viz: UI_BrainMonitor_CorticalArea = _scene._read_cortical_visualization(cortical_id)
		if viz == null:
			dead_ids.append(cortical_id)
			continue
		var bound: AbstractCorticalArea = viz.cortical_area
		if bound != null and GenomeClassifier.should_hide_area_in_brain_monitor(bound):
			hide_ids.append(cortical_id)
	for cortical_id in dead_ids:
		_scene._cortical_visualizations_by_ID.erase(cortical_id)
	for cortical_id in hide_ids:
		var viz: UI_BrainMonitor_CorticalArea = _scene._read_cortical_visualization(cortical_id)
		if viz == null or viz.cortical_area == null:
			_scene._cortical_visualizations_by_ID.erase(cortical_id)
			continue
		_scene._remove_cortical_area(viz.cortical_area)


## Classifier internals stay off Brain Monitor; regular memories stay off the root monitor only.
func area_hidden_as_memory_in_this_monitor(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	if GenomeClassifier.should_hide_area_in_brain_monitor(area):
		return true
	if area.is_classifier_sample_memory():
		return false
	return _scene._brain_monitor_viewing_feagi_root_region() and area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY


func is_area_direct_child_of_representing_region(area: AbstractCorticalArea) -> bool:
	if area == null or _scene._representing_region == null or area.current_parent_region == null:
		return false
	if _scene._representing_region.is_display_only:
		return area in _scene._representing_region.contained_cortical_areas
	return String(area.current_parent_region.region_ID) == String(_scene._representing_region.region_ID)


## True for power/death/fatigue (etc.) when they should get a volume on this monitor. After region diffs the
## Circuit Builder may still reference a child region UUID while FEAGI root is a different id; cores stay under
## the genome root, so use [method BrainRegion.is_cortical_area_in_region_recursive] from FEAGI root, not only
## [method _brain_monitor_viewing_feagi_root_region].
func should_show_feagi_invariant_core_in_this_monitor(area: AbstractCorticalArea) -> bool:
	if area == null or not AbstractCorticalArea.is_feagi_invariant_core_area(area):
		return false
	if _scene._brain_monitor_viewing_feagi_root_region():
		if _invariant_core_debug_enabled():
			print("[INVARIANT-CORE][ALLOW] area=%s monitor_region=%s reason=explicit-root-monitor" % [
				String(area.cortical_ID),
				String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none"
			])
		return true
	# Root-tab resilience: after cache/hash refresh the root ID can transiently drift while this
	# monitor still represents the top-level region. Allow invariant cores only for top-level tabs.
	# Child brain-region tabs must never get FEAGI invariant cores.
	if _scene._representing_region != null and _scene._representing_region.current_parent_region == null:
		if _invariant_core_debug_enabled():
			print("[INVARIANT-CORE][ALLOW] area=%s monitor_region=%s reason=top-level-region-parent-null" % [
				String(area.cortical_ID),
				String(_scene._representing_region.region_ID)
			])
		return true
	if _invariant_core_debug_enabled():
		print("[INVARIANT-CORE][DENY] area=%s monitor_region=%s parent_region=%s reason=non-root-child-region-tab" % [
			String(area.cortical_ID),
			String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none",
			String(_scene._representing_region.current_parent_region.region_ID) if _scene._representing_region != null and _scene._representing_region.current_parent_region != null else "none"
		])
	return false


## Drops every cortical volume node and clears the ID map. Caller must call [method _add_missing_cortical_area_visualizations] next.
func _teardown_all_cortical_area_visualizations() -> void:
	_dbg_full_teardown_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] full cortical teardown #%d (partial reconciles so far: %d)" % [_dbg_full_teardown_count, _dbg_partial_reconcile_count])
	_scene.core_plates._teardown_core_cluster_plate()
	# Snapshot keys: do not assign dict values directly to typed vars (freed nodes throw on assignment in Godot 4.5).
	var ids_snapshot: Array = _scene._cortical_visualizations_by_ID.keys()
	for vid in ids_snapshot:
		var v_raw: Variant = _scene._cortical_visualizations_by_ID.get(vid)
		if v_raw == null or not is_instance_valid(v_raw):
			continue
		var cortical_viz: UI_BrainMonitor_CorticalArea = v_raw as UI_BrainMonitor_CorticalArea
		if cortical_viz == null:
			continue
		var area: AbstractCorticalArea = cortical_viz.cortical_area
		if area != null:
			var remove_callable := _scene._remove_cortical_area.bind(area)
			if area.about_to_be_deleted.is_connected(remove_callable):
				area.about_to_be_deleted.disconnect(remove_callable)
		cortical_viz.queue_free()
	_scene._cortical_visualizations_by_ID.clear()
	for twin_id in _scene._cortical_visualization_twins_by_ID.keys():
		var twin_raw: Variant = _scene._cortical_visualization_twins_by_ID.get(twin_id)
		if twin_raw != null and is_instance_valid(twin_raw):
			(twin_raw as Node).queue_free()
	_scene._cortical_visualization_twins_by_ID.clear()


## Full cortical rebuild (teardown of every visual): only for [signal genome_cache_replaced], brain region reloads and
## cortical ID remaps. Hash-driven cortical / classifier refreshes use [method _reconcile_cortical_visualizations_after_cache_touch].
func _rebuild_cortical_visualizations_after_cache_touch() -> void:
	_teardown_all_cortical_area_visualizations()
	add_missing_cortical_area_visualizations()


## Partial reload: keeps existing visuals; [method _add_missing_cortical_area_visualizations] removes stale / hidden
## ones and adds missing ones. Returns true when the visual set changed.
func _reconcile_cortical_visualizations_after_cache_touch() -> bool:
	var ids_before: Array = _scene._cortical_visualizations_by_ID.keys()
	add_missing_cortical_area_visualizations()
	var ids_after: Array = _scene._cortical_visualizations_by_ID.keys()
	var set_changed: bool = ids_before.size() != ids_after.size()
	if not set_changed:
		for vid in ids_after:
			if not ids_before.has(vid):
				set_changed = true
				break
	_dbg_partial_reconcile_count += 1
	if _region_reload_debug_enabled():
		print("[REGION-DBG][3DScene] partial cortical reconcile #%d visual_set_changed=%s (full teardowns so far: %d)" % [_dbg_partial_reconcile_count, str(set_changed), _dbg_full_teardown_count])
	return set_changed


## Public entry for FeagiCore after transport rebind when connectome hashes did not change (e.g. embodiment / MuJoCo).
func resync_visualization_after_transport_recovery() -> void:
	_ensure_representing_region_from_cache()
	create_missing_brain_region_visualizations()
	# Do NOT call [_rebuild_cortical_visualizations_after_cache_touch] here: it queue_frees every root cortical
	# volume for no reason. Full rebuild is reserved for genome replace, region reloads and ID remaps; hash-driven cortical/classifier refreshes only reconcile (and only when the cache saw a real change).
	create_missing_brain_region_visualizations.call_deferred()


## Cache replacement event handler - refreshes all cortical area connections AND creates new brain regions.
## Heavy teardown+rebuild is coalesced via [method _request_coalesced_cache_rebuild] so multiple cache
## signals in one frame produce a single rebuild. The suspend push here is balanced by the deferred release
## below (1:1 per handler), so the indicator-suspend depth stays correct regardless of how many signals fire.
func on_cache_replaced_refresh_all_connections() -> void:
	_picks_are_of_last_brain = true
	_scene._push_io_indicator_suspend()
	_cache_full_rebuild_requested = true
	_request_coalesced_cache_rebuild()
	_scene._release_io_indicator_suspend_after_settle.call_deferred()


## A cortical ID changed: visuals are keyed by ID, so the next coalesced rebuild is a full one.
func on_cortical_id_remapped() -> void:
	_cache_full_rebuild_requested = true


## Fires only when the cache saw a real change (area added/removed/changed, regions or classifiers changed; hash-driven
## refreshes share this path). Results in a partial reconcile unless a full rebuild was also requested this frame.
func on_cortical_areas_reloaded() -> void:
	_scene._push_io_indicator_suspend()
	_request_coalesced_cache_rebuild()
	_scene._release_io_indicator_suspend_after_settle.call_deferred()


func on_brain_regions_reloaded() -> void:
	_scene._push_io_indicator_suspend()
	_cache_full_rebuild_requested = true
	if _region_reload_debug_enabled():
		var br = FeagiCore.feagi_local_cache.brain_regions if FeagiCore != null and FeagiCore.feagi_local_cache != null else null
		print("[REGION-DBG][3DScene] brain_regions_reloaded representing=%s available_regions=%d existing_plates=%d" % [
			String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none",
			br.available_brain_regions.size() if br != null else -1,
			_scene._brain_region_visualizations_by_ID.size(),
		])
	_request_coalesced_cache_rebuild()
	_scene._release_io_indicator_suspend_after_settle.call_deferred()


## Debounced entry point for the three cache-reload handlers. Queues exactly one full rebuild for the
## next idle frame; subsequent requests in the same frame are no-ops. The cache signals fire after the
## cache is fully updated, so a single rebuild on the next frame captures the final state.
func _request_coalesced_cache_rebuild() -> void:
	if _cache_rebuild_pending:
		return
	_cache_rebuild_pending = true
	_perform_coalesced_cache_rebuild.call_deferred()


## Performs the single, coalesced full rebuild. Replaces the per-handler synchronous rebuilds.
func _perform_coalesced_cache_rebuild() -> void:
	_cache_rebuild_pending = false
	var picked: Dictionary = {} if _picks_are_of_last_brain else _scene.repeated_firing._collect_selected_neuron_coordinates_by_area().duplicate(true)
	_picks_are_of_last_brain = false
	_ensure_representing_region_from_cache()
	# CRITICAL: Check for new brain regions that need visualization after cloning / reload.
	create_missing_brain_region_visualizations()
	var full_rebuild: bool = _cache_full_rebuild_requested
	_cache_full_rebuild_requested = false
	var visuals_changed: bool = true
	if full_rebuild:
		_rebuild_cortical_visualizations_after_cache_touch()
	else:
		visuals_changed = _reconcile_cortical_visualizations_after_cache_touch()
	if visuals_changed:
		_refresh_existing_region_plates_after_cortical_rebuild()
	drop_areas_of_gone_circuit.call_deferred()
	_scene.io_plates.ensure_external_io_plates()
	_scene.io_plates.rebuild_io_plate_pairs_if_volumes_replaced()
	# Force refresh connections for hovered areas and any Shift-held mapping lines.
	for cortical_viz in _scene._all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			cortical_viz.refresh_neural_connections_if_shown()
	_scene.area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()
	_scene.core_plates._schedule_core_cluster_layout_refresh()
	_give_back_picks(picked)


## A property change can draw the areas anew. The neurons picked in them stay picked.
func _give_back_picks(picked: Dictionary) -> void:
	for id: Variant in picked:
		for viz: UI_BrainMonitor_CorticalArea in _scene._all_cortical_visualizations():
			if is_instance_valid(viz) and viz.cortical_area != null and viz.cortical_area.cortical_ID == StringName(id):
				_scene.set_selected_neurons(StringName(id), VoxelClipboardPayload.fitting(picked[id], viz.cortical_area.dimensions_3D))
				break


## Re-runs region plate population after cortical rebuild so rebuilt nodes are reparented off root.
func _refresh_existing_region_plates_after_cortical_rebuild() -> void:
	for plate_raw in _scene._brain_region_visualizations_by_ID.values():
		if plate_raw == null or not is_instance_valid(plate_raw):
			continue
		var plate: UI_BrainMonitor_BrainRegion3D = plate_raw as UI_BrainMonitor_BrainRegion3D
		if plate == null:
			continue
		plate.force_refresh()


## Creates visualizations for any new cortical areas in this region after cache refresh
func add_missing_cortical_area_visualizations() -> void:
	if not _scene._representing_region:
		return
	
	# Refresh representing region reference to the latest cache object
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.brain_regions:
		var fresh_region = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(_scene._representing_region.region_ID)
		if fresh_region and fresh_region != _scene._representing_region:
			_disconnect_representing_region_dynamic_signals(_scene._representing_region)
			_scene._representing_region = fresh_region
			connect_representing_region_dynamic_signals(_scene._representing_region)
			_scene._update_tab_title_after_setup()
	
	# Remove visualizations that no longer belong in this region.
	for area_id in _scene._cortical_visualizations_by_ID.keys():
		var viz = _scene._cortical_visualizations_by_ID.get(area_id, null)
		if viz == null or not is_instance_valid(viz):
			_scene._cortical_visualizations_by_ID.erase(area_id)
			continue
		var area = viz.cortical_area
		# Do not use is_instance_valid(RefCounted) here: valid cache objects can be misclassified,
		# which would queue_free every cortical viz and break Type 11 / DirectPoints registration.
		if area == null:
			continue
		if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
			if not FeagiCore.feagi_local_cache.cortical_areas.has_live_instance(area):
				_scene._remove_cortical_area(area)
				continue
		if not _belongs_in_this_view(area):
			_scene._remove_cortical_area(area)

	# Add areas directly in this region
	var added_any = false
	for area in _scene._representing_region.contained_cortical_areas:
		if area.cortical_ID not in _scene._cortical_visualizations_by_ID:
			added_any = true
		_scene._add_cortical_area(area)

	# Add I/O areas for this region (in case they are not directly contained)
	for link: ConnectionChainLink in _scene._representing_region.input_open_chain_links:
		if link.destination is AbstractCorticalArea:
			var dest_area := link.destination as AbstractCorticalArea
			if dest_area.cortical_ID not in _scene._cortical_visualizations_by_ID:
				added_any = true
			_scene._add_cortical_area(dest_area)

	for link: ConnectionChainLink in _scene._representing_region.output_open_chain_links:
		if link.source is AbstractCorticalArea:
			var src_area := link.source as AbstractCorticalArea
			if src_area.cortical_ID not in _scene._cortical_visualizations_by_ID:
				added_any = true
			_scene._add_cortical_area(src_area)

	for partial_mapping in _scene._representing_region.partial_mappings:
		var area = partial_mapping.internal_target_cortical_area
		if area is AbstractCorticalArea:
			var target_area := area as AbstractCorticalArea
			if target_area.cortical_ID not in _scene._cortical_visualizations_by_ID:
				added_any = true
			_scene._add_cortical_area(target_area)
	
	# Add I/O areas from child regions that should appear in this region
	for child_region in _scene._representing_region.contained_regions:
		for area in child_region.contained_cortical_areas:
			if is_on_plate_of(area, child_region):
				if area.cortical_ID not in _scene._cortical_visualizations_by_ID:
					added_any = true
				_scene._add_cortical_area(area)
		for area in UI_BrainMonitor_3DScene.GenomeClassifierLib.classifier_plate_input_areas(child_region):
			if area.cortical_ID not in _scene._cortical_visualizations_by_ID:
				added_any = true
			_scene._add_cortical_area(area)
		for area in UI_BrainMonitor_3DScene.GenomeClassifierLib.classifier_plate_output_areas(child_region):
			if area.cortical_ID not in _scene._cortical_visualizations_by_ID:
				added_any = true
			_scene._add_cortical_area(area)

	# Areas parented here whose containment list is stale after a cache refresh.
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
		for area in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
			if area.cortical_ID in _scene._cortical_visualizations_by_ID:
				continue
			if not is_area_direct_child_of_representing_region(area):
				continue
			if area_hidden_as_memory_in_this_monitor(area):
				continue
			added_any = true
			_scene._add_cortical_area(area)

	# Ensure invariant cores from cache get vizzes even when the monitor plate is a child region UUID (region diff).
	if FeagiCore.feagi_local_cache and FeagiCore.feagi_local_cache.cortical_areas:
		for area in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
			if area.cortical_ID in _scene._cortical_visualizations_by_ID:
				continue
			if should_show_feagi_invariant_core_in_this_monitor(area):
				added_any = true
				_scene._add_cortical_area(area)

	if _scene.io_plates.add_root_io_volumes_from_cache():
		added_any = true

	if added_any:
		# Preserve user camera state during cache-driven add/remove updates.
		# Only auto-frame if this monitor has never been framed yet.
		if not _scene.framing.has_auto_framed_once:
			_scene.framing.auto_frame_camera_to_objects.call_deferred()
		_scene.area_names._update_all_cortical_area_label_positions_to_camera_edge.call_deferred()


## Creates visualizations for any new brain regions that don't have them yet (e.g., after cloning)
func create_missing_brain_region_visualizations() -> void:
	if not FeagiCore.feagi_local_cache or not FeagiCore.feagi_local_cache.brain_regions:
		return
	
	var all_regions = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	if not FeagiCore.feagi_local_cache.brain_regions.is_root_available():
		return
	var debug_regions := _region_reload_debug_enabled()
	if debug_regions:
		print("[REGION-DBG][3DScene] create_missing start representing=%s total_regions=%d existing_plates=%d" % [
			String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none",
			all_regions.size(),
			_scene._brain_region_visualizations_by_ID.size(),
		])
	_prune_stale_brain_region_visualizations(all_regions, debug_regions)
	
	for region_id in all_regions.keys():
		var region = all_regions[region_id]
		# Skip existing valid plates only; if the node was freed, drop the dict entry so we can recreate.
		if region_id in _scene._brain_region_visualizations_by_ID:
			var existing_plate: Variant = _scene._brain_region_visualizations_by_ID[region_id]
			if existing_plate != null and is_instance_valid(existing_plate):
				var existing_plate_region := (existing_plate as UI_BrainMonitor_BrainRegion3D).representing_region if existing_plate is UI_BrainMonitor_BrainRegion3D else null
				if existing_plate_region == region and not _should_render_region_plate(region): # it went into another circuit
					_remove_brain_region_frame(region)
				elif existing_plate_region != region:
					# Cache replacement can reuse region IDs with new object instances; recreate plate
					# so click bodies/signals are bound to the latest region object deterministically.
					existing_plate.queue_free()
					_scene._brain_region_visualizations_by_ID.erase(region_id)
				else:
					if debug_regions:
						print("[REGION-DBG][3DScene] skip existing plate region_id=%s" % String(region_id))
					continue
			else:
				_scene._brain_region_visualizations_by_ID.erase(region_id)
		
		if not _should_render_region_plate(region):
			if debug_regions:
				print("[REGION-DBG][3DScene] skip non-renderable region_id=%s parent=%s representing=%s" % [
					String(region_id),
					String(region.current_parent_region.region_ID) if region.current_parent_region != null else "none",
					String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none",
				])
			continue
		
		# Create visualization for this new region
		add_brain_region_frame(region)
	if debug_regions:
		print("[REGION-DBG][3DScene] create_missing done existing_plates=%d" % _scene._brain_region_visualizations_by_ID.size())
	


func _should_render_region_plate(region: BrainRegion) -> bool:
	if region == null or _scene._representing_region == null:
		return false
	# Never render a floating plate for this monitor's represented region.
	if region.region_ID == _scene._representing_region.region_ID:
		return false
	# Root is represented by the monitor itself, not a child plate.
	if region.is_root_region():
		return false
	for child_region in _scene._representing_region.contained_regions:
		if child_region.region_ID == region.region_ID:
			return true
	var parent_region: BrainRegion = region.current_parent_region
	return parent_region != null and parent_region.region_ID == _scene._representing_region.region_ID


func _prune_stale_brain_region_visualizations(all_regions: Dictionary, debug_regions: bool) -> void:
	var existing_region_ids: Array = _scene._brain_region_visualizations_by_ID.keys().duplicate()
	for region_id in existing_region_ids:
		var existing_plate: Variant = _scene._brain_region_visualizations_by_ID.get(region_id, null)
		if existing_plate == null or not is_instance_valid(existing_plate):
			_scene._brain_region_visualizations_by_ID.erase(region_id)
			continue
		if not all_regions.has(region_id):
			if debug_regions:
				print("[REGION-DBG][3DScene] prune missing region_id=%s" % String(region_id))
			existing_plate.queue_free()
			_scene._brain_region_visualizations_by_ID.erase(region_id)
			continue
		var region: BrainRegion = all_regions[region_id]
		if not _should_render_region_plate(region):
			if debug_regions:
				print("[REGION-DBG][3DScene] prune non-renderable region_id=%s" % String(region_id))
			existing_plate.queue_free()
			_scene._brain_region_visualizations_by_ID.erase(region_id)


func on_mappings_reloaded_refresh_connections() -> void:
	var refreshed_count = 0
	for cortical_viz in _scene._all_cortical_visualizations():
		if cortical_viz != null and is_instance_valid(cortical_viz):
			if cortical_viz.refresh_neural_connections_if_shown():
				refreshed_count += 1
			cortical_viz._refresh_io_direction_indicator()
