extends PropertiesPart
class_name SegmentedVisionLayout
## Keeps the nine areas of segmented vision together when one of them is moved or resized.


# isvi segmented vision variables
var is_isvi_segment: bool = false
var isvi_all_segments: Array[AbstractCorticalArea] = []
var isvi_segment_previews: Dictionary = {}  # Maps subunit_id to preview object
var _isvi_original_z_values: Dictionary = {}  # Maps subunit_id to original z coordinate (captured at detection)
var isvi_would_overflow: bool = false  # True if current resize would exceed NPU capacity


## Ensure isvi layout signals are connected once.
func connect_isvi_layout_signals() -> void:
	if panel.summary.vector_position == null or panel.summary.vector_dimensions_spin == null:
		return
	var layout_callable := _on_isvi_layout_changed.unbind(1)
	if not panel.summary.vector_position.user_updated_vector.is_connected(layout_callable):
		panel.summary.vector_position.user_updated_vector.connect(layout_callable)
	if not panel.summary.vector_dimensions_spin.user_updated_vector.is_connected(layout_callable):
		panel.summary.vector_dimensions_spin.user_updated_vector.connect(layout_callable)


## Detect if this is an isvi segment and gather all segments in the group.
## Uses shared get_unit_group_members for reliable subunit discovery.
func detect_and_setup_isvi_segment() -> void:
	is_isvi_segment = false
	isvi_all_segments.clear()
	_isvi_original_z_values.clear()

	if len(panel.cortical_area_refs) != 1:
		return

	var area = panel.cortical_area_refs[0]
	area.ensure_unit_subunit_ids_from_cortical_id()

	if area.normalized_subtype() != "isvi":
		return

	is_isvi_segment = true

	var all_cortical_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	isvi_all_segments = area.get_unit_group_members(all_cortical_areas)
	for cortical_area in isvi_all_segments:
		_isvi_original_z_values[cortical_area.subunit_id] = cortical_area.coordinates_3D.z


## Calculate layout positions (x, y only) for all segments in an isvi group
## Returns Dictionary of subunit_id -> Vector2i (x, y position)
## Note: Z coordinates are NOT calculated - caller must preserve original z values
func _calculate_isvi_layout(center_pos: Vector3i, center_dims: Vector3i, peripheral_dims: Vector3i) -> Dictionary:
	var layout = {}
	
	# Gap = max of peripheral width/height
	var gap = maxi(peripheral_dims.x, peripheral_dims.y)
	
	# Center (subunit_id=4) stays at its position (x, y only)
	layout[4] = Vector2i(center_pos.x, center_pos.y)
	
	# Unit ID layout:
	# [6:TL] [7:TC] [8:TR]
	# [3:ML] [4:CC] [5:MR]
	# [0:BL] [1:BC] [2:BR]
	
	var center_x = center_pos.x
	var center_y = center_pos.y
	
	# Bottom row (y = center_y - peripheral_dims.y - gap)
	var bottom_y = center_y - peripheral_dims.y - gap
	layout[0] = Vector2i(center_x - peripheral_dims.x - gap, bottom_y)  # Bottom-Left
	layout[1] = Vector2i(center_x + (center_dims.x - peripheral_dims.x) / 2, bottom_y)  # Bottom-Center
	layout[2] = Vector2i(center_x + center_dims.x + gap, bottom_y)  # Bottom-Right
	
	# Middle row (y = vertically centered with center segment)
	var middle_y = center_y + (center_dims.y - peripheral_dims.y) / 2
	layout[3] = Vector2i(center_x - peripheral_dims.x - gap, middle_y)  # Middle-Left
	layout[5] = Vector2i(center_x + center_dims.x + gap, middle_y)  # Middle-Right
	
	# Top row (y = center_y + center_dims.y + gap)
	var top_y = center_y + center_dims.y + gap
	layout[6] = Vector2i(center_x - peripheral_dims.x - gap, top_y)  # Top-Left
	layout[7] = Vector2i(center_x + (center_dims.x - peripheral_dims.x) / 2, top_y)  # Top-Center
	layout[8] = Vector2i(center_x + center_dims.x + gap, top_y)  # Top-Right
	
	return layout


## Check if resizing isvi segments would exceed NPU capacity
## Returns true if would overflow, false if safe
func _check_isvi_resize_capacity(center_dims: Vector3i, peripheral_dims: Vector3i, editing_center: bool) -> bool:
	# Get health check data from cache properties
	var neuron_max: int = FeagiCore.feagi_local_cache.neuron_count_max
	var neuron_current: int = FeagiCore.feagi_local_cache.neuron_count_current
	
	if neuron_max <= 0 or neuron_current < 0:
		return false  # Allow if capacity data unavailable
	
	# Calculate neuron delta
	var old_neuron_count: int = 0
	var new_neuron_count: int = 0
	
	# Find center and a peripheral segment
	var center_segment: AbstractCorticalArea = null
	var peripheral_segment: AbstractCorticalArea = null
	for segment in isvi_all_segments:
		if segment.subunit_id == 4:
			center_segment = segment
		elif segment.subunit_id == 0:
			peripheral_segment = segment
	
	if not center_segment or not peripheral_segment:
		return false  # Can't check without segments
	
	if editing_center:
		# Editing center - only center neurons change
		var old_center_dims = center_segment.dimensions_3D
		old_neuron_count = old_center_dims.x * old_center_dims.y * old_center_dims.z
		new_neuron_count = center_dims.x * center_dims.y * center_dims.z
	else:
		# Editing peripheral - all 8 peripherals change
		var old_peripheral_dims = peripheral_segment.dimensions_3D
		old_neuron_count = old_peripheral_dims.x * old_peripheral_dims.y * old_peripheral_dims.z * 8
		new_neuron_count = peripheral_dims.x * peripheral_dims.y * peripheral_dims.z * 8
	
	var neuron_delta = new_neuron_count - old_neuron_count
	var projected_total = neuron_current + neuron_delta
	
	# Check against backend-reported max (no frontend safety margin)
	# Backend is responsible for enforcing its own capacity limits and overhead
	if projected_total > neuron_max:
		print("🚨 NPU CAPACITY OVERFLOW - Projected: %d/%d neurons (%.1f%% capacity)" % [projected_total, neuron_max, (float(projected_total) / neuron_max) * 100.0])
		return true  # Would overflow
	
	return false  # Safe to proceed


## Initialize previews for all isvi segments (called on first load)
func init_isvi_previews() -> void:
	if not is_isvi_segment or len(isvi_all_segments) == 0:
		return
	
	if not panel.placement.preview or not panel.placement.host_preview_bm:
		return
	
	# Create previews for all OTHER segments (not the one being edited) at their CURRENT positions
	for segment in isvi_all_segments:
		# Skip the segment being edited (it's already shown via the main preview)
		if segment.cortical_ID == panel.cortical_area_refs[0].cortical_ID:
			continue
		
		# Create preview at segment's CURRENT position and dimensions
		var segment_pos = segment.coordinates_3D
		var segment_dims = segment.dimensions_3D
		var cortical_type = segment.cortical_type
		var closes_only: Array[Signal] = [panel.close_window_requesed_no_arg, panel.summary.button_summary_send.pressed]
		
		# Don't auto-frame camera when creating isvi segment previews
		var new_preview = panel.placement.host_preview_bm.preview_placement.create_preview(segment_pos, segment_dims, false, cortical_type, segment, false)
		new_preview.connect_UI_signals([], [], closes_only)
		
		# Store this preview
		isvi_segment_previews[segment.subunit_id] = new_preview
		
		# Cleanup when it's destroyed
		var subunit_id_copy = segment.subunit_id  # Capture for closure
		new_preview.tree_exiting.connect(func(): isvi_segment_previews.erase(subunit_id_copy))


## Triggered when dimensions or position change for an isvi segment
func _on_isvi_layout_changed() -> void:
	if not is_isvi_segment or len(isvi_all_segments) == 0:
		return
	
	# Get the segment being edited
	var edited_segment = panel.cortical_area_refs[0]
	
	# Calculate position delta (for synchronized movement)
	var old_pos = edited_segment.coordinates_3D
	var new_pos = panel.summary.vector_position.current_vector
	var position_delta = new_pos - old_pos
	
	
	# Get center segment and a peripheral segment for dimension calculations
	var center_segment: AbstractCorticalArea = null
	var peripheral_segment: AbstractCorticalArea = null
	
	for segment in isvi_all_segments:
		if segment.subunit_id == 4:
			center_segment = segment
		elif segment.subunit_id == 0:
			peripheral_segment = segment
	
	if not center_segment or not peripheral_segment:
		print("UI: Cannot calculate isvi layout - missing segments")
		return
	
	# Get current dimensions from UI or cache
	var center_dims: Vector3i
	var peripheral_dims: Vector3i
	
	if edited_segment.subunit_id == 4:
		# Editing center segment
		center_dims = panel.summary.vector_dimensions_spin.current_vector
		peripheral_dims = peripheral_segment.dimensions_3D
	else:
		# Editing peripheral segment
		center_dims = center_segment.dimensions_3D
		peripheral_dims = panel.summary.vector_dimensions_spin.current_vector
	
	# Check if dimensions changed (for layout recalculation)
	var dims_changed = false
	if edited_segment.subunit_id == 4:
		dims_changed = (center_dims != center_segment.dimensions_3D)
	else:
		dims_changed = (peripheral_dims != peripheral_segment.dimensions_3D)
	
	# Check NPU capacity if dimensions changed
	if dims_changed:
		# Without waiting for FEAGI: the edit could be sent before its layout is known
		isvi_would_overflow = _check_isvi_resize_capacity(center_dims, peripheral_dims, edited_segment.subunit_id == 4)
	else:
		isvi_would_overflow = false  # Movement doesn't change neuron count
	
	var new_layout: Dictionary
	
	if dims_changed:
		# Dimensions changed - recalculate layout based on new center position
		new_layout = _calculate_isvi_layout(new_pos if edited_segment.subunit_id == 4 else center_segment.coordinates_3D, center_dims, peripheral_dims)
	else:
		# Only position changed - apply delta to all segments
		new_layout = {}
		for segment in isvi_all_segments:
			new_layout[segment.subunit_id] = segment.coordinates_3D + position_delta
	
	# Update positions for all segments (add to pending updates)
	for segment in isvi_all_segments:
		if segment.subunit_id in new_layout:
			var pos_dict: Dictionary
			
			if dims_changed:
				# Dimensions changed (resizing) - layout returns Vector2i, preserve ORIGINAL z
				var xy_pos: Vector2i = new_layout[segment.subunit_id]
				var original_z = _isvi_original_z_values.get(segment.subunit_id, segment.coordinates_3D.z)
				pos_dict = {"x": xy_pos.x, "y": xy_pos.y, "z": original_z}
			else:
				# Only position changed (movement) - layout returns Vector3i with delta applied
				var xyz_pos: Vector3i = new_layout[segment.subunit_id]
				pos_dict = {"x": xyz_pos.x, "y": xyz_pos.y, "z": xyz_pos.z}
			
			# Add to update dict for this specific cortical area
			if not (segment.cortical_ID in panel.edits.growing_cortical_update):
				panel.edits.growing_cortical_update[segment.cortical_ID] = {}
			panel.edits.growing_cortical_update[segment.cortical_ID]["coordinates_3d"] = pos_dict
	
	# Also update dimension for all peripherals ONLY IF dimensions actually changed
	if panel.cortical_area_refs[0].subunit_id == 4 and dims_changed:
		panel.edits.growing_cortical_update[center_segment.cortical_ID]["cortical_dimensions"] = {"x": center_dims.x, "y": center_dims.y, "z": center_dims.z}
	if panel.cortical_area_refs[0].subunit_id != 4 and dims_changed:
		for segment in isvi_all_segments:
			if segment.subunit_id != 4:  # All peripherals
				if not (segment.cortical_ID in panel.edits.growing_cortical_update):
					panel.edits.growing_cortical_update[segment.cortical_ID] = {}
				panel.edits.growing_cortical_update[segment.cortical_ID]["cortical_dimensions"] = {
					"x": peripheral_dims.x,
					"y": peripheral_dims.y,
					"z": peripheral_dims.z
				}
	
	# Enable/disable the update button based on overflow state
	panel.summary.button_summary_send.disabled = isvi_would_overflow
	
	# Update button tooltip to show warning
	if isvi_would_overflow:
		panel.summary.button_summary_send.tooltip_text = "⚠️ Cannot apply: Resize would exceed NPU capacity!\nReduce dimensions or free up neurons elsewhere."
	else:
		panel.summary.button_summary_send.tooltip_text = "Apply changes to FEAGI"
	
	# Update previews visually
	_update_isvi_visual_previews(new_layout, center_dims, peripheral_dims, dims_changed)
	
	if isvi_would_overflow:
		print("UI: ⚠️ WARNING - isvi layout would exceed NPU capacity! Apply button disabled.")


## Update visual previews for all isvi segments
func _update_isvi_visual_previews(layout: Dictionary, center_dims: Vector3i, peripheral_dims: Vector3i, is_resize: bool) -> void:
	if not panel.placement.preview or not panel.placement.host_preview_bm:
		return
	
	# Update main preview for the segment being edited
	if panel.cortical_area_refs[0].subunit_id in layout:
		var preview_pos: Vector3i
		
		if is_resize:
			# Resizing - layout returns Vector2i (x, y), add ORIGINAL z
			var xy_pos: Vector2i = layout[panel.cortical_area_refs[0].subunit_id]
			var original_z = _isvi_original_z_values.get(panel.cortical_area_refs[0].subunit_id, panel.cortical_area_refs[0].coordinates_3D.z)
			preview_pos = Vector3i(xy_pos.x, xy_pos.y, original_z)
		else:
			# Movement - layout returns Vector3i with delta applied
			preview_pos = layout[panel.cortical_area_refs[0].subunit_id]
		
		panel.placement.preview.set_new_position(preview_pos)
		if panel.cortical_area_refs[0].subunit_id == 4:
			panel.placement.preview.set_new_dimensions(center_dims)
		else:
			panel.placement.preview.set_new_dimensions(peripheral_dims)
		
		# Set warning color if would overflow
		panel.placement.preview.set_warning_state(isvi_would_overflow)
	
	# Create or update previews for ALL segments in the group
	# Note: The main preview handles the segment being edited, so we create previews for the other 8
	for segment in isvi_all_segments:
		
		# Skip the segment being edited - it's already shown via the main preview
		if segment.cortical_ID == panel.cortical_area_refs[0].cortical_ID:
			continue
		
		if segment.subunit_id not in layout:
			continue
		
		var segment_pos_final: Vector3i
		
		if is_resize:
			# Resizing - layout returns Vector2i (x, y), add ORIGINAL z
			var xy_pos: Vector2i = layout[segment.subunit_id]
			var original_z = _isvi_original_z_values.get(segment.subunit_id, segment.coordinates_3D.z)
			segment_pos_final = Vector3i(xy_pos.x, xy_pos.y, original_z)
		else:
			# Movement - layout returns Vector3i with delta applied
			segment_pos_final = layout[segment.subunit_id]
		
		var segment_dims = center_dims if segment.subunit_id == 4 else peripheral_dims
		
		
		# Check if we already have a preview for this segment
		if segment.subunit_id in isvi_segment_previews:
			var existing_preview = isvi_segment_previews[segment.subunit_id]
			if existing_preview != null:
				existing_preview.set_new_position(segment_pos_final)
				existing_preview.set_new_dimensions(segment_dims)
				existing_preview.set_warning_state(isvi_would_overflow)
			else:
				# Preview was deleted, remove from dict
				isvi_segment_previews.erase(segment.subunit_id)
		else:
			# Create new preview for this segment
			var cortical_type = segment.cortical_type
			var closes_only: Array[Signal] = [panel.close_window_requesed_no_arg, panel.summary.button_summary_send.pressed]
			# Don't auto-frame camera when creating isvi segment previews during layout changes
			var new_preview = panel.placement.host_preview_bm.preview_placement.create_preview(segment_pos_final, segment_dims, false, cortical_type, segment, false)
			new_preview.connect_UI_signals([], [], closes_only)
			new_preview.set_warning_state(isvi_would_overflow)
			
			# Store this preview
			isvi_segment_previews[segment.subunit_id] = new_preview
			
			# Cleanup when it's destroyed
			var subunit_id_copy = segment.subunit_id  # Capture for closure
			new_preview.tree_exiting.connect(func(): isvi_segment_previews.erase(subunit_id_copy))
