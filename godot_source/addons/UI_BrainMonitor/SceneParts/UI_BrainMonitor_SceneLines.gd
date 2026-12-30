extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_SceneLines
## The connection lines: which are drawn, from where to where, and the counts on them.


const MappingHoverHold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")
const MappingCurveRendererLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")


## Hides area-to-area mapping curves, or restores them on areas that are still hovered or Shift-held.
func set_cortical_mapping_curves_suppressed(suppressed: bool) -> void:
	if mapping_renderer != null:
		mapping_renderer.suppressed = suppressed
	for cortical_viz in _scene._all_cortical_visualizations():
		if cortical_viz == null or not is_instance_valid(cortical_viz):
			continue
		if suppressed:
			cortical_viz._hide_neural_connections()
		elif cortical_viz.neural_connections_should_show():
			cortical_viz._show_neural_connections()


## Backtick or the inspector control is drawing every mapping in this scene.
var connection_inspector_latched: bool = false

## Draws every area-to-area mapping line from a few MultiMesh instances. Owned by this scene.
var mapping_renderer: Node3D = null
var _mapping_shift_was_held: bool = false
var mapping_pinned_cortical_id: StringName = &""
var _mapping_count_buttons_active: bool = false


## Pins the hovered area's mapping lines while Shift is held, and keeps count buttons on those lines.
func sync_mapping_hover_hold() -> void:
	var shift_held := _scene.is_scroll_fast_modifier_held()
	var just_pressed := shift_held and not _mapping_shift_was_held
	_mapping_shift_was_held = shift_held
	var hovered_id := _hovered_cortical_id_for_mapping_hold()
	var next_pin := MappingHoverHold.next_pinned_cortical_id(hovered_id, mapping_pinned_cortical_id, shift_held, just_pressed)
	if next_pin != mapping_pinned_cortical_id or next_pin != &"":
		_apply_mapping_line_pin(next_pin)
	mapping_pinned_cortical_id = next_pin
	if shift_held or _mapping_count_buttons_active:
		_sync_mapping_count_buttons(shift_held)


func _hovered_cortical_id_for_mapping_hold() -> StringName:
	for volume in _scene.scene_pointer.previously_moused_over_volumes:
		if volume != null and is_instance_valid(volume) and volume.cortical_area != null:
			return volume.cortical_area.cortical_ID
	return &""


func _apply_mapping_line_pin(pinned_id: StringName) -> void:
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		# Only the primary copy holds the lines, so a both-way area draws them once.
		var pinned: bool = pinned_id != &"" and not viz.is_output_twin and viz.cortical_area != null and viz.cortical_area.cortical_ID == pinned_id
		viz.set_shift_pin_holds_connections(pinned)


func _sync_mapping_count_buttons(shift_held: bool) -> void:
	if _scene._UI_layer_for_BM == null or _scene._pancake_cam == null:
		return
	var specs: Array[Dictionary] = []
	if shift_held:
		for viz in _scene._all_cortical_visualizations():
			if viz == null or not is_instance_valid(viz):
				continue
			if not MappingHoverHold.should_show_count_buttons(viz.neural_connections_visible(), true):
				continue
			specs.append_array(viz.mapping_count_button_specs())
		# Nobody points at an area: number every line that is drawn, whatever asked for it, the nearest to the pointer first.
		if (specs.is_empty() or connection_inspector_latched) and mapping_renderer != null:
			specs = _nearest_to_pointer(mapping_renderer.count_button_specs())
		specs = _dedupe_mapping_count_specs(specs)
		for spec in specs: # the number of a loop would lie on its area and take the clicks meant for that
			if spec.get("source") == spec.get("destination"):
				for viz in _scene._all_cortical_visualizations():
					if is_instance_valid(viz) and viz.cortical_area == spec.get("source") and not viz.is_output_twin:
						spec["stay_above"] = viz.drawn_world_aabb()
						break
	_mapping_count_buttons_active = not specs.is_empty()
	_scene._UI_layer_for_BM.sync_mapping_count_buttons(specs, _scene._pancake_cam)


const MOST_COUNT_BUTTONS: int = 60


## The numbers of a big brain would cover each other, so only those around the pointer are shown.
func _nearest_to_pointer(specs: Array[Dictionary]) -> Array[Dictionary]:
	var pointer: Vector2 = (_scene.get_node("SubViewport") as SubViewport).get_mouse_position()
	var found: Array = []
	for spec in specs:
		var at: Vector3 = spec["world_position"]
		if at.is_finite() and _scene._pancake_cam.is_position_in_frustum(at):
			found.append([_scene._pancake_cam.unproject_position(at).distance_squared_to(pointer), spec])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var near: Array[Dictionary] = []
	for item: Array in found.slice(0, MOST_COUNT_BUTTONS):
		near.append(item[1])
	return near


func is_connection_inspector_latched() -> bool:
	return connection_inspector_latched


## Draws every mapping in this scene, or only those of areas that are pointed at or selected, which stand out either way.
func set_connection_inspector_latched(enabled: bool) -> void:
	connection_inspector_latched = enabled
	if mapping_renderer != null:
		mapping_renderer.show_all = enabled
	_scene.area_names._update_area_name_labels()


## Requester that holds this scene's one-area inspector view on the mapping curve renderer.
var _area_view_requester: RefCounted = null
var _area_view_area_id: StringName = &""


## True while one area's mapping lines are drawn by a command (not by hover and not by the latch).
func has_connection_inspector_area_view() -> bool:
	return _area_view_area_id != &""


## "off", "all" (latched) or "area:<id>" (one-area view). The two on-states never hold together.
func connection_inspector_state() -> String:
	if connection_inspector_latched:
		return "all"
	if _area_view_area_id != &"":
		return "area:%s" % String(_area_view_area_id)
	return "off"


## Draws one area's incoming, outgoing and recursive lines until released. The toolbar inspector
## button is not touched (the floating Stop button is the way out). Returns false when this scene
## does not draw [param area_id]. Replaces the all-mappings latch and any earlier area view.
func set_connection_inspector_area_view(area_id: StringName) -> bool:
	if mapping_renderer == null or not _scene._cortical_visualizations_by_ID.has(area_id):
		return false
	if connection_inspector_latched:
		set_connection_inspector_latched(false)
	if _area_view_requester == null:
		_area_view_requester = RefCounted.new()
	mapping_renderer.request_area(_area_view_requester, area_id)
	_area_view_area_id = area_id
	return true


## Releases the one-area view (no effect when it is not on).
func clear_connection_inspector_area_view() -> void:
	if mapping_renderer != null and _area_view_requester != null:
		mapping_renderer.release_area(_area_view_requester)
	_area_view_area_id = &""


## Redraws connection lines on the next frame, from where areas are by then.
func refresh_connection_lines() -> void:
	if mapping_renderer != null:
		mapping_renderer.request_refresh()
	_scene.voxel_synapses.request_redraw()


## The one renderer that draws this scene's area-to-area mapping lines.
func mapping_curve_renderer() -> Node3D:
	return mapping_renderer


## Collects every directed mapping in this scene once, keyed "source>destination", for the mapping curve renderer.
## Lines leave the source's Outputs-plate copy and land on the destination's Inputs-plate copy. The destination is
## remapped onto its classifier stamp. The source is not remapped (the efferent rule), so a mapping draws the same
## from either end. Hidden classifier internals, the classifier stamp aliases and the twin aliases are kept.
## The back walls of circuits. In the compact view lines keep their low, short way.
func walls_for_lines() -> Array[AABB]:
	var walls: Array[AABB] = []
	if not _scene.compact_view.enabled and _scene.circuit_boxes.showing():
		for region_viz in _scene.circuit_boxes._region_vizs():
			var wall: AABB = region_viz.back_wall()
			if wall.size != Vector3.ZERO:
				walls.append(wall)
	return walls


func collect_mapping_entries() -> Array:
	var entries: Array = []
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return entries
	var cache = FeagiCore.feagi_local_cache
	var classifiers: Dictionary = cache.classifiers
	var seen: Dictionary = {}
	var center_cache: Dictionary = {}
	_scene.transforms.lines_drawn_at = _scene.transforms.shown_drag()
	var out_cache: Dictionary = {}
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz) or viz.is_output_twin or viz.cortical_area == null:
			continue
		var area: AbstractCorticalArea = viz.cortical_area
		var area_id: StringName = area.cortical_ID
		var center: Vector3 = mapping_center_of(area_id, center_cache)
		if center == Vector3.ZERO:
			continue
		var out_anchor: Vector3 = _start_of(area_id, center_cache)
		out_cache[area_id] = out_anchor
		for destination in area.efferent_mappings.keys():
			var dest_area: AbstractCorticalArea = destination
			if UI_BrainMonitor_3DScene.GenomeClassifierLib.is_internal_only_classifier_mapping(area, dest_area, classifiers):
				continue
			var visual_dest: AbstractCorticalArea = viz._visual_area_for_connection(dest_area)
			var dest_position: Vector3 = _end_of(visual_dest.cortical_ID, center_cache)
			if dest_position == Vector3.ZERO:
				continue
			var key: String = "%s>%s" % [area_id, dest_area.cortical_ID]
			if seen.has(key):
				continue
			seen[key] = true
			entries.append(MappingCurveRendererLib.entry_from_set(
				key, area_id, dest_area.cortical_ID, visual_dest.cortical_ID, out_anchor, dest_position,
				area.efferent_mappings[dest_area]
			))
		for recursive_area in area.recursive_mappings.keys():
			var loop_key: String = "%s>%s" % [area_id, recursive_area.cortical_ID]
			if seen.has(loop_key):
				continue
			seen[loop_key] = true
			entries.append(MappingCurveRendererLib.entry_from_set(
				loop_key, area_id, recursive_area.cortical_ID, recursive_area.cortical_ID, center, center,
				area.recursive_mappings[recursive_area], true
			))
	_collect_inside_entries(entries, seen, center_cache)
	var areas: Dictionary = cache.cortical_areas.available_cortical_areas
	for classifier_raw in classifiers.values():
		var classifier: GenomeClassifier = classifier_raw
		if classifier == null:
			continue
		_collect_classifier_alias_entries(classifier, areas, entries, seen, center_cache)
	var half_cache: Dictionary = {}
	for entry: Dictionary in entries:
		entry["half"] = _mapping_half_size_of(entry["dst_vis_id"], half_cache)
	return entries


## Half size of an area as it is drawn, so that a line can stop at its surface.
func _mapping_half_size_of(area_id: StringName, half_cache: Dictionary) -> Vector3:
	if not half_cache.has(area_id):
		var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(area_id))
		var inside: UI_BrainMonitor_CircuitInside = _scene.circuit_boxes.inside_of(area_id) if viz == null else null
		half_cache[area_id] = viz.drawn_half_size() if viz != null else inside.world_size_of(area_id) * 0.5 if inside != null else Vector3.ZERO
	return half_cache[area_id]


## Lines that leave an area drawn inside a circuit.
func _collect_inside_entries(entries: Array, seen: Dictionary, center_cache: Dictionary) -> void:
	for inside in _scene.circuit_boxes.insides():
		for area in inside.areas():
			var start: Vector3 = mapping_center_of(area.cortical_ID, center_cache)
			for destination: AbstractCorticalArea in area.efferent_mappings.keys():
				var key: String = "%s>%s" % [area.cortical_ID, destination.cortical_ID]
				if seen.has(key) or UI_BrainMonitor_3DScene.GenomeClassifierLib.is_internal_only_classifier_mapping(area, destination, FeagiCore.feagi_local_cache.classifiers):
					continue
				var shown_at: AbstractCorticalArea = _visual_area_for_alias(destination)
				var end: Vector3 = _end_of(shown_at.cortical_ID, center_cache)
				if end == Vector3.ZERO:
					continue
				seen[key] = true
				entries.append(MappingCurveRendererLib.entry_from_set(
					key, area.cortical_ID, destination.cortical_ID, shown_at.cortical_ID, start, end, area.efferent_mappings[destination]))
			for itself: AbstractCorticalArea in area.recursive_mappings.keys():
				var loop_key: String = "%s>%s" % [area.cortical_ID, itself.cortical_ID]
				if start == Vector3.ZERO or seen.has(loop_key):
					continue
				seen[loop_key] = true
				entries.append(MappingCurveRendererLib.entry_from_set(
					loop_key, area.cortical_ID, itself.cortical_ID, itself.cortical_ID, start, start, area.recursive_mappings[itself], true))


## Stamp has no NPU afferents, so sample and class inputs are drawn onto the stamp. Stamp to output twins are drawn too.
func _collect_classifier_alias_entries(classifier: GenomeClassifier, areas: Dictionary, entries: Array, seen: Dictionary, center_cache: Dictionary) -> void:
	var sample_area: AbstractCorticalArea = areas.get(classifier.sample_memory_id, null)
	if sample_area != null and sample_area.is_classifier_sample_memory():
		var stamp_position: Vector3 = mapping_center_of(sample_area.cortical_ID, center_cache)
		if stamp_position != Vector3.ZERO:
			var dest_ids: Array[StringName] = [classifier.sample_memory_id, classifier.class_memory_id]
			for source_id in classifier.inbound_visual_source_ids():
				var source_area: AbstractCorticalArea = areas.get(source_id, null)
				if source_area == null:
					continue
				var visual_source: AbstractCorticalArea = _visual_area_for_alias(source_area)
				var source_position: Vector3 = _start_of(visual_source.cortical_ID, center_cache)
				if source_position == Vector3.ZERO:
					continue
				var mapping_set: InterCorticalMappingSet = null
				var matched_dest_id: StringName = classifier.sample_memory_id
				for dest_id in dest_ids:
					var dest_area: AbstractCorticalArea = areas.get(dest_id, null)
					if dest_area != null and source_area.efferent_mappings.has(dest_area):
						mapping_set = source_area.efferent_mappings[dest_area]
						matched_dest_id = dest_id
						break
				var key: String = "%s>%s" % [source_id, matched_dest_id]
				if seen.has(key):
					continue
				seen[key] = true
				entries.append(MappingCurveRendererLib.entry_from_set(
					key, source_id, matched_dest_id, sample_area.cortical_ID, source_position, stamp_position, mapping_set
				))
	var stamp: AbstractCorticalArea = classifier.get_stamp_area()
	if stamp == null:
		return
	var stamp_center: Vector3 = mapping_center_of(stamp.cortical_ID, center_cache)
	if stamp_center == Vector3.ZERO:
		return
	for twin in classifier.get_visible_output_areas():
		if twin == null:
			continue
		var twin_center: Vector3 = mapping_center_of(twin.cortical_ID, center_cache)
		if twin_center == Vector3.ZERO:
			continue
		var twin_key: String = "%s>%s" % [stamp.cortical_ID, twin.cortical_ID]
		if seen.has(twin_key):
			continue
		seen[twin_key] = true
		entries.append(MappingCurveRendererLib.entry_from_set(
			twin_key, stamp.cortical_ID, twin.cortical_ID, twin.cortical_ID, stamp_center, twin_center, null
		))


## Hidden classifier internals draw on the stamp.
func _visual_area_for_alias(area: AbstractCorticalArea) -> AbstractCorticalArea:
	var resolved: GenomeObject = UI_BrainMonitor_3DScene.GenomeClassifierLib.resolve_visual_connectable(area, FeagiCore.feagi_local_cache.classifiers)
	if resolved is AbstractCorticalArea:
		return resolved as AbstractCorticalArea
	if resolved is GenomeClassifier:
		var stamp: AbstractCorticalArea = (resolved as GenomeClassifier).get_stamp_area()
		if stamp != null:
			return stamp
	return area


## An area on both plates has two copies. Its lines leave from the Outputs plate and arrive on the Inputs plate. On the plates
## of External Connections it is the other way round: Inputs are the areas that feed this circuit.
func _start_of(area_id: StringName, center_cache: Dictionary) -> Vector3:
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(area_id))
	return mapping_center_of(area_id, center_cache) if viz == null or _is_external(viz) else viz._output_anchor_position() + _scene.transforms.dragged_by(area_id)


func _end_of(area_id: StringName, center_cache: Dictionary) -> Vector3:
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(area_id))
	return viz._output_anchor_position() + _scene.transforms.dragged_by(area_id) if viz != null and _is_external(viz) else mapping_center_of(area_id, center_cache)


func _is_external(viz: UI_BrainMonitor_CorticalArea) -> bool:
	var plates: UI_BrainMonitor_BrainRegion3D = _scene.io_plates.external_io_plates
	return plates != null and is_instance_valid(plates) and plates.is_ancestor_of(viz)


## World center of an area's Inputs-plate (primary) volume, read once per collection pass.
func mapping_center_of(area_id: StringName, center_cache: Dictionary) -> Vector3:
	if center_cache.has(area_id):
		return center_cache[area_id]
	var found: Vector3 = Vector3.ZERO
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(area_id))
	if viz != null:
		found = viz._get_cortical_area_center_position()
	else:
		var inside: UI_BrainMonitor_CircuitInside = _scene.circuit_boxes.inside_of(area_id)
		if inside != null:
			found = inside.world_center_of(area_id)
	if found != Vector3.ZERO: # zero is an area that is not on screen
		found += _scene.transforms.dragged_by(area_id)
	center_cache[area_id] = found
	return found


## Drops a pair of mapping count buttons that two copies of one area both reported.
func _dedupe_mapping_count_specs(specs: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary = {}
	var unique: Array[Dictionary] = []
	for spec in specs:
		var source: AbstractCorticalArea = spec.get("source") as AbstractCorticalArea
		var destination: AbstractCorticalArea = spec.get("destination") as AbstractCorticalArea
		if source == null or destination == null:
			unique.append(spec)
			continue
		var key: String = "%s>%s" % [source.cortical_ID, destination.cortical_ID]
		if seen.has(key):
			continue
		seen[key] = true
		unique.append(spec)
	return unique


## Manual force refresh of all cortical area connections (for debugging/troubleshooting)
func force_refresh_all_cortical_connections() -> void:
	_scene.upkeep.on_mappings_reloaded_refresh_connections()
