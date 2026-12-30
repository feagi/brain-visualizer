extends PropertiesPart
class_name PlacementPreview
## Shows in the 3D views where the area will be while its size or position is edited.


var preview: UI_BrainMonitor_InteractivePreview
var _aux_previews: Array[UI_BrainMonitor_InteractivePreview] = []
var _aux_preview_to_bm: Dictionary = {}
var host_preview_bm: UI_BrainMonitor_3DScene = null


func setup_bm_prevew() -> void:
	# Determine the cortical area context (if any)
	var existing_area = panel.cortical_area_refs[0] if panel.cortical_area_refs.size() == 1 else null
	
	# Prefer BM of the cortical area's direct parent region.
	# If that tab/view is not open, use the BM currently visualizing this cortical area
	# (e.g. parent-region plate view).
	var host_bm: UI_BrainMonitor_3DScene = null
	if existing_area and existing_area.current_parent_region:
		host_bm = BV.UI.views.get_brain_monitor_for_region(existing_area.current_parent_region)
	if host_bm == null and existing_area != null:
		host_bm = BV.UI.views.get_brain_monitor_for_cortical_area(existing_area)
	if host_bm == null:
		push_error("AdvancedCorticalProperties: No brain monitor found for cortical area preview.")
		return
	
	var cortical_type = panel.cortical_area_refs[0].cortical_type if panel.cortical_area_refs.size() > 0 else AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN
	var host_preview_position: Vector3i = _get_preview_position_for_bm(host_bm, existing_area)
	if preview == null:
		# For isvi segments, don't connect move/resize signals - we handle updates manually via _on_isvi_layout_changed
		var moves: Array[Signal] = [] # a typed position comes through this function, as it may be drawn elsewhere
		var resizes: Array[Signal] = []
		if not panel.vision.is_isvi_segment:
			resizes.append(panel.summary.vector_dimensions_spin.user_updated_vector)
		var closes: Array[Signal] = [panel.close_window_requesed_no_arg, panel.summary.button_summary_send.pressed]
		# Don't auto-frame camera when opening properties of existing cortical area
		preview = host_bm.preview_placement.create_preview(host_preview_position, panel.summary.vector_dimensions_spin.current_vector, false, cortical_type, existing_area, false, true, not panel.vision.is_isvi_segment)
		preview.connect_UI_signals(moves, resizes, closes)
		# Ensure main preview is cleared when window closes
		preview.tree_exiting.connect(func(): preview = null)
		host_preview_bm = host_bm
		
		# For isvi segments, initialize previews for other segments only after the main preview exists.
		if panel.vision.is_isvi_segment:
			# Cleanup any stale previews before recreating
			for preview in panel.vision.isvi_segment_previews.values():
				if preview != null:
					preview.queue_free()
			panel.vision.isvi_segment_previews.clear()
			panel.vision.init_isvi_previews()
	else:
		# If host changed (tab switch), relocate main preview
		if preview.get_parent() != host_bm._node_3D_root:
			preview.queue_free()
			# For isvi segments, don't connect move/resize signals - we handle updates manually via _on_isvi_layout_changed
			var moves: Array[Signal] = []
			var resizes: Array[Signal] = []
			if not panel.vision.is_isvi_segment:
					resizes.append(panel.summary.vector_dimensions_spin.user_updated_vector)
			# Don't auto-frame camera when reopening properties
			preview = host_bm.preview_placement.create_preview(host_preview_position, panel.summary.vector_dimensions_spin.current_vector, false, cortical_type, existing_area, false, true, not panel.vision.is_isvi_segment)
			preview.connect_UI_signals(moves, resizes, [panel.close_window_requesed_no_arg, panel.summary.button_summary_send.pressed])
			preview.tree_exiting.connect(func(): preview = null)
			host_preview_bm = host_bm
			
			# If host changed and this is an isvi segment, re-create segment previews in the new host BM.
			if panel.vision.is_isvi_segment:
				for preview in panel.vision.isvi_segment_previews.values():
					if preview != null:
						preview.queue_free()
				panel.vision.isvi_segment_previews.clear()
				panel.vision.init_isvi_previews()
		else:
			preview.set_new_position(host_preview_position)
			preview.set_new_dimensions(panel.summary.vector_dimensions_spin.current_vector)
	_sync_aux_plate_previews(existing_area, cortical_type)


## A new size shows on the area itself at once. Only the nine areas of segmented vision change together, so they are previewed.
func on_size_edited() -> void:
	if panel.vision.is_isvi_segment or preview != null:
		setup_bm_prevew()


func close_previews() -> void:
	if is_instance_valid(preview):
		preview.queue_free()
	clear_aux_previews()
	for preview: Variant in panel.vision.isvi_segment_previews.values():
		if is_instance_valid(preview):
			preview.queue_free()
	panel.vision.isvi_segment_previews.clear()


func clear_aux_previews() -> void:
	for aux in _aux_previews:
		if aux != null:
			aux.queue_free()
	_aux_previews.clear()
	_aux_preview_to_bm.clear()


func _sync_aux_plate_previews(existing_area: AbstractCorticalArea, cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	if existing_area == null or host_preview_bm == null or BV == null or BV.UI == null:
		clear_aux_previews()
		return

	var desired_dims: Vector3i = panel.summary.vector_dimensions_spin.current_vector
	var desired_by_bm: Dictionary = {}
	var visible_bms: Array[UI_BrainMonitor_3DScene] = BV.UI.views.get_all_visible_brain_monitors()
	for bm in visible_bms:
		if bm == null or bm == host_preview_bm:
			continue
		var plate_result: Dictionary = _compute_plate_lff_for_bm(bm, existing_area)
		if bool(plate_result.get("found", false)):
			desired_by_bm[bm] = plate_result.get("lff", panel.summary.vector_position.current_vector)

	# Remove stale aux previews that no longer have a destination BM.
	for tracked_bm in _aux_preview_to_bm.keys():
		if desired_by_bm.has(tracked_bm):
			continue
		var stale_preview: UI_BrainMonitor_InteractivePreview = _aux_preview_to_bm.get(tracked_bm)
		if stale_preview != null:
			stale_preview.queue_free()
		_aux_preview_to_bm.erase(tracked_bm)

	# Create/update previews per destination BM.
	for destination_bm in desired_by_bm.keys():
		var plate_lff: Vector3i = desired_by_bm[destination_bm]
		var aux_preview: UI_BrainMonitor_InteractivePreview = _aux_preview_to_bm.get(destination_bm)
		if aux_preview == null or not is_instance_valid(aux_preview) or aux_preview.get_parent() != destination_bm._node_3D_root:
			if aux_preview != null:
				aux_preview.queue_free()
			aux_preview = destination_bm.preview_placement.create_preview(plate_lff, desired_dims, false, cortical_type, existing_area, false, true, not panel.vision.is_isvi_segment)
			aux_preview.connect_UI_signals([], [], [panel.close_window_requesed_no_arg, panel.summary.button_summary_send.pressed])
			_aux_preview_to_bm[destination_bm] = aux_preview
		else:
			aux_preview.set_new_position(plate_lff)
			aux_preview.set_new_dimensions(desired_dims)

	# Rebuild list used by cleanup/diagnostic paths.
	_aux_previews.clear()
	for preview in _aux_preview_to_bm.values():
		if preview != null:
			_aux_previews.append(preview)


## Returns preview position for a specific BM:
## - plate LFF when this area is shown as child-region I/O in that BM
## - otherwise the area's FEAGI LFF coordinates, as far off as Compact draws the area.
func _get_preview_position_for_bm(bm: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> Vector3i:
	if bm == null or area == null:
		return panel.summary.vector_position.current_vector
	var plate_result: Dictionary = _compute_plate_lff_for_bm(bm, area)
	if bool(plate_result.get("found", false)):
		return plate_result.get("lff", panel.summary.vector_position.current_vector)
	var drawn_off: Vector3i = Vector3i.ZERO if panel.vision.is_isvi_segment else bm.compact_view.shift_of(area)
	return panel.summary.vector_position.current_vector + drawn_off


# Helper: compute plate LFF coords for a given BM and area.
func _compute_plate_lff_for_bm(bm: UI_BrainMonitor_3DScene, area: AbstractCorticalArea) -> Dictionary:
	if bm == null or area == null:
		return {"found": false, "lff": panel.summary.vector_position.current_vector}
	var representing_region: BrainRegion = bm.representing_region
	if representing_region == null:
		return {"found": false, "lff": panel.summary.vector_position.current_vector}
	for child_region in representing_region.contained_regions:
		for partial_mapping in child_region.partial_mappings:
			if partial_mapping.internal_target_cortical_area == area:
				var brain_region_3d = bm._brain_region_visualizations_by_ID.get(child_region.region_ID)
				if brain_region_3d == null:
					for existing_id in bm._brain_region_visualizations_by_ID.keys():
						if str(existing_id) == str(child_region.region_ID):
							brain_region_3d = bm._brain_region_visualizations_by_ID[existing_id]
							break
				if brain_region_3d == null:
					return {"found": false, "lff": panel.summary.vector_position.current_vector}
				var io_coords = brain_region_3d.generate_io_coordinates_for_brain_region(child_region)
				var search_sets = [io_coords.inputs, io_coords.outputs]
				for set_arr in search_sets:
					for area_data in set_arr:
						if area_data.area_id == area.cortical_ID:
							var dims: Vector3i = panel.summary.vector_dimensions_spin.current_vector
							var center: Vector3i = Vector3i(area_data.new_coordinates)
							return {
								"found": true,
								"lff": Vector3i(center.x - dims.x / 2, center.y - dims.y / 2, center.z - dims.z / 2)
							}
	return {"found": false, "lff": panel.summary.vector_position.current_vector}
