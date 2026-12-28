extends PropertiesPart
class_name AreaSummary
## The Summary section: name, circuit, type, neuron and synapse counts, size and position.


const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const CountFieldLayout = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/CorticalCountFieldLayout.gd")
const MIN_COUNT_FIELD_WIDTH_PX: float = CountFieldLayout.MIN_COUNT_FIELD_WIDTH_PX
var _memory_count_fetch_generation: int = 0
const MEMORY_COUNT_SECONDS: float = 1.0
var _named_circuit: BrainRegion = null ## The one on the Parent Circuit button


## Null when the areas are in different circuits.
func _name_circuit(circuit: BrainRegion) -> void:
	if is_instance_valid(_named_circuit) and _named_circuit.friendly_name_updated.is_connected(_on_circuit_renamed):
		_named_circuit.friendly_name_updated.disconnect(_on_circuit_renamed)
	_named_circuit = circuit
	if circuit != null:
		circuit.friendly_name_updated.connect(_on_circuit_renamed)
	_on_circuit_renamed()


## FEAGI reports 0 for the areas of an opened connectome, although their neurons are there.
func _neurons_in_all() -> int:
	return panel.cortical_area_refs.reduce(func(sum: int, area: AbstractCorticalArea) -> int:
		return sum + (area.reported_neuron_count if area.reported_neuron_count > 0 or area is MemoryCorticalArea else area.neuron_count), 0)


func _on_circuit_renamed(_name: StringName = &"") -> void:
	region_button.text = _named_circuit.shown_name if _named_circuit != null else &"Multiple Selected"


@export var section_summary: VerticalCollapsibleHiding
@export var line_cortical_name: TextInput
@export var region_button: Button
@export var _line_cortical_ID: TextInput
@export var _line_unit_code: TextInput
@export var line_unit_id: IntSpinBox
@export var _line_subunit_id: TextInput
@export var _line_cortical_type: TextInput
@export var _device_count_section: HBoxContainer
@export var device_count: IntSpinBox
@export var line_voxel_neuron_density: IntInput
@export var line_synaptic_attractivity: IntInput
@export var line_neuron_count: IntInput
@export var _line_incoming_synapse_count: IntInput
@export var _line_outgoing_synapse_count: IntInput
@export var _dimensions_label: Label
@export var vector_dimensions_spin: Vector3iSpinboxField
@export var vector_dimensions_nonspin: Vector3iField
@export var vector_position: Vector3iSpinboxField
@export var vector_visualization_voxel_granularity: Vector3iSpinboxField
@export var button_summary_send: Button


# IPU/OPU-specific decoded ID fields (created programmatically)

func init_summary() -> void:
	var type: AbstractCorticalArea.CORTICAL_AREA_TYPE =  AbstractCorticalArea.array_oc_cortical_areas_type_identification(panel.cortical_area_refs)
	if type == AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN:
		_line_cortical_type.text = "Multiple Selected"
	else:
		_line_cortical_type.text = AbstractCorticalArea.cortical_type_to_str(type)
	
	# Create IPU/OPU-specific decoded ID info section (if applicable)
	panel.role.init_io_preset_dropdown()
	panel.role.connect_io_preset_signals()
	
	# Detect and setup isvi segment management
	panel.vision.detect_and_setup_isvi_segment()
	var is_all_io = panel.are_all_io_areas()
	if line_voxel_neuron_density != null:
		var voxel_row = line_voxel_neuron_density.get_parent()
		if voxel_row != null:
			voxel_row.visible = not is_all_io
	if not is_all_io:
		line_voxel_neuron_density.min_value = 1
		panel.fields.connect_control_to_update_button(line_voxel_neuron_density, "cortical_neuron_per_vox_count", button_summary_send)
	panel.firing.line_Snooze_Period.min_value = 0
	panel.firing.line_Snooze_Period.max_value = 65535 # FEAGI has 16 bits for it: larger numbers wrap round
	panel.firing.line_Fire_Threshold.max_value = 255 # FEAGI keeps it in 8 bits: a neuron never gets a higher one
	line_synaptic_attractivity.min_value = 0 # percent
	line_synaptic_attractivity.max_value = 100
	panel.fields.connect_control_to_update_button(line_synaptic_attractivity, "cortical_synaptic_attractivity", button_summary_send)
	if line_neuron_count != null:
		line_neuron_count.editable = false
	if _line_incoming_synapse_count != null:
		_line_incoming_synapse_count.editable = false
	if _line_outgoing_synapse_count != null:
		_line_outgoing_synapse_count.editable = false
	_apply_min_count_field_width(line_neuron_count)
	_apply_min_count_field_width(_line_incoming_synapse_count)
	_apply_min_count_field_width(_line_outgoing_synapse_count)
	
	# TODO renable region button, but check to make sure all types can be moved
	
	
	if len(panel.cortical_area_refs) != 1:
		line_cortical_name.text = "Multiple Selected"
		line_cortical_name.editable = false
		var circuit: BrainRegion = panel.cortical_area_refs[0].current_parent_region
		var in_one: bool = circuit != null and panel.cortical_area_refs.all(func(area: AbstractCorticalArea) -> bool: return area.current_parent_region == circuit)
		_name_circuit(circuit if in_one else null)
		_line_cortical_ID.text = "Multiple Selected"
		if line_unit_id != null:
			line_unit_id.editable = false
			line_unit_id.set_value_no_signal(0)
		if _line_subunit_id != null:
			_line_subunit_id.text = "Multiple Selected"
		vector_position.visible = false # each has its own
		vector_position.get_parent().get_node("Label_Position").visible = false
		if vector_visualization_voxel_granularity != null:
			vector_visualization_voxel_granularity.editable = false # TODO show multiple values
		vector_dimensions_spin.visible = false
		vector_dimensions_nonspin.visible = true
		panel.fields.connect_control_to_update_button(vector_dimensions_nonspin, "cortical_dimensions", button_summary_send)
		# Note: visualization_voxel_granularity not connected for multi-select (read-only)

		
	else:
		# Single
		panel.fields.connect_control_to_update_button(line_cortical_name, "cortical_name", button_summary_send)
		panel.fields.connect_control_to_update_button(vector_position, "coordinates_3d", button_summary_send)
		if vector_visualization_voxel_granularity != null:
			panel.fields.connect_control_to_update_button(vector_visualization_voxel_granularity, "visualization_voxel_granularity", button_summary_send)

		# Always drive live 3D preview from details-panel edits in single-select mode.
		vector_position.user_updated_vector.connect(panel.placement.setup_bm_prevew.unbind(1))
		vector_dimensions_spin.user_updated_vector.connect(panel.placement.on_size_edited.unbind(1))
		if not BV.UI.views.being_moved.is_connected(_follow_drag):
			BV.UI.views.being_moved.connect(_follow_drag)

		# Connect isvi layout handler for real-time updates
		if panel.vision.is_isvi_segment:
			panel.vision.connect_isvi_layout_signals()

		if is_all_io and line_unit_id != null:
			line_unit_id.editable = true
			panel.fields.connect_control_to_update_button(line_unit_id, "unit_id", button_summary_send)

		if panel.cortical_area_refs[0].cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]:
			panel.fields.connect_control_to_update_button(device_count, "dev_count", button_summary_send)
			# isvi: one cortical area per segment; per-area voxel size is dimensions_3D, not unit-level per-device dims.
			if panel.vision.is_isvi_segment:
				panel.fields.connect_control_to_update_button(vector_dimensions_spin, "cortical_dimensions", button_summary_send)
				_dimensions_label.text = "Segment dimensions"
			else:
				panel.fields.connect_control_to_update_button(vector_dimensions_spin, "cortical_dimensions_per_device", button_summary_send)
				_dimensions_label.text = "Dimensions Per Device"
		else:
			panel.fields.connect_control_to_update_button(vector_dimensions_spin, "cortical_dimensions", button_summary_send)
		
	
	button_summary_send.pressed.connect(panel.edits.send_update.bind(button_summary_send))


## Puts the size fields at the top of [param box].
func move_size_fields(box: Node) -> void:
	for control: Control in [vector_dimensions_spin, _dimensions_label]:
		control.reparent(box, false)
		box.move_child(control, 0)


## Shows "Robot's own index: N" under the Unit Index row, only when FEAGI assigned this area a
## different unit index than the robot declared.
func _refresh_robot_own_index_line(is_all_io: bool) -> void:
	if line_unit_id == null or line_unit_id.get_parent() == null:
		return
	var unit_row: Node = line_unit_id.get_parent()
	var label: Label = unit_row.get_parent().get_node_or_null("RobotOwnIndex") as Label
	var local_index: int = -1
	if is_all_io and len(panel.cortical_area_refs) == 1:
		local_index = IOPlatesLib.local_index_for_area(String(panel.cortical_area_refs[0].cortical_ID))
	if local_index < 0:
		if label != null:
			label.visible = false
		return
	if label == null:
		label = Label.new()
		label.name = "RobotOwnIndex"
		unit_row.get_parent().add_child(label)
		unit_row.get_parent().move_child(label, unit_row.get_index() + 1)
	label.text = IOPlatesLib.local_index_text(local_index)
	label.visible = true


## Of all areas shown.
func _total(count_name: StringName) -> int:
	var total := 0
	for area in panel.cortical_area_refs:
		total += maxi(int(area.get(count_name)), 0)
	return total


func refresh_from_cache_summary() -> void:
	if len(panel.cortical_area_refs) == 1:
		panel.vision.detect_and_setup_isvi_segment()
	var is_all_io = panel.are_all_io_areas()
	if line_voxel_neuron_density != null:
		var voxel_row = line_voxel_neuron_density.get_parent()
		if voxel_row != null:
			voxel_row.visible = not is_all_io
	if not is_all_io:
		panel.fields.update_control_with_value_from_areas(line_voxel_neuron_density, "", "cortical_neuron_per_vox_count")
	panel.fields.update_control_with_value_from_areas(line_synaptic_attractivity, "", "cortical_synaptic_attractivity")
	# Reset any prior memory-specific suffix before writing the baseline total from cache.
	if line_neuron_count != null:
		line_neuron_count.suffix = ""
		line_neuron_count.tooltip_text = ""
	if line_neuron_count != null and not panel.cortical_area_refs.is_empty():
		_apply_neuron_count_display(_neurons_in_all())
	panel.fields.set_control_to_value(_line_incoming_synapse_count, _total("incoming_synapse_count"))
	panel.fields.set_control_to_value(_line_outgoing_synapse_count, _total("outgoing_synapse_count"))
	if line_unit_id != null:
		var unit_row = line_unit_id.get_parent()
		if unit_row != null:
			unit_row.visible = is_all_io
	if _line_subunit_id != null:
		var subunit_row = _line_subunit_id.get_parent()
		if subunit_row != null:
			subunit_row.visible = is_all_io
	_refresh_robot_own_index_line(is_all_io)
	
	# Debug: Check cortical_subtype value after refresh
	if len(panel.cortical_area_refs) == 1:
		var area = panel.cortical_area_refs[0]
	
	# Update IPU/OPU decoded ID info if applicable
	panel.role.refresh_io_preset()
	
	if len(panel.cortical_area_refs) != 1:
		line_cortical_name.text = "Multiple Selected"
		panel.fields.update_control_with_value_from_areas(vector_dimensions_nonspin, "", "dimensions_3D")
		panel.fields.update_control_with_value_from_areas(vector_visualization_voxel_granularity, "", "visualization_voxel_granularity")
		if _line_unit_code != null:
			_line_unit_code.text = "Multiple Selected"
		if is_all_io and line_unit_id != null:
			line_unit_id.set_value_no_signal(0)
		if is_all_io and _line_subunit_id != null:
			_line_subunit_id.text = "Multiple Selected"
		#TODO connect size vector
	else:
		# single
		line_cortical_name.set_value_from_text(panel.cortical_area_refs[0].friendly_name)
		_name_circuit(panel.cortical_area_refs[0].current_parent_region)
		_line_cortical_ID.text = panel.cortical_area_refs[0].cortical_ID
		if _line_unit_code != null:
			if is_all_io:
				_line_unit_code.text = panel.cortical_area_refs[0].cortical_subtype
			else:
				_line_unit_code.text = "-"
		if line_unit_id != null:
			if is_all_io:
				line_unit_id.set_value_no_signal(panel.cortical_area_refs[0].unit_id)
		if _line_subunit_id != null:
			if is_all_io:
				_line_subunit_id.text = str(panel.cortical_area_refs[0].subunit_id)
		vector_position.current_vector = panel.cortical_area_refs[0].coordinates_3D
		vector_position.tooltip_text = "The position in the file. The view shows this area in the row beside Brain Power." \
				if AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(panel.cortical_area_refs[0].cortical_ID) else ""
		vector_dimensions_spin.current_vector = panel.cortical_area_refs[0].dimensions_3D
		_show_unfinished_move.call_deferred()
		# Set visualization_voxel_granularity directly like position and dimensions
		if vector_visualization_voxel_granularity != null:
			var granularity_value = panel.cortical_area_refs[0].visualization_voxel_granularity
			vector_visualization_voxel_granularity.current_vector = granularity_value
		if is_all_io:
			_device_count_section.visible = true
			panel.fields.update_control_with_value_from_areas(device_count, "", "device_count")
			if panel.vision.is_isvi_segment:
				panel.fields.update_control_with_value_from_areas(vector_dimensions_spin, "", "dimensions_3D")
				if _dimensions_label != null:
					_dimensions_label.text = "Segment dimensions"
			else:
				panel.fields.update_control_with_value_from_areas(vector_dimensions_spin, "", "cortical_dimensions_per_device")
				if _dimensions_label != null:
					_dimensions_label.text = "Dimensions Per Device"
		else:
			panel.fields.update_control_with_value_from_areas(vector_dimensions_spin, "", "dimensions_3D")
		# NOTE: 3D preview is intentionally NOT created on window open.
		# It will appear when the user starts editing position/dimensions.
	refresh_memory_neuron_count_breakdown_if_needed()


## Reload the ST/LT readout when this window is showing one of the reset areas.
func reload_memory_neuron_counts_if_showing(area_ids: Array[StringName]) -> void:
	if len(panel.cortical_area_refs) != 1:
		return
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	if area == null or area.cortical_ID not in area_ids:
		return
	refresh_memory_neuron_count_breakdown_if_needed()


func refresh_memory_neuron_count_breakdown_if_needed() -> void:
	if line_neuron_count == null:
		return
	if len(panel.cortical_area_refs) != 1:
		return
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	if area == null:
		return
	if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return
	if FeagiCore == null or FeagiCore.requests == null or not FeagiCore.can_interact_with_feagi():
		return
	_memory_count_fetch_generation += 1
	var generation: int = _memory_count_fetch_generation
	await _refresh_memory_neuron_count_breakdown_async(area.cortical_ID, generation)


func _refresh_memory_neuron_count_breakdown_async(cortical_id: StringName, generation: int) -> void:
	var out: FeagiRequestOutput = await FeagiCore.requests.neurons.get_memory_cortical_area(str(cortical_id), 0, 1)
	if generation != _memory_count_fetch_generation:
		return
	if len(panel.cortical_area_refs) != 1 or line_neuron_count == null:
		return
	var area: AbstractCorticalArea = panel.cortical_area_refs[0]
	if area == null or area.cortical_ID != cortical_id:
		return
	if not out.success:
		return
	var d: Dictionary = out.decode_response_as_dict()
	var short_term_count: int = int(d.get("short_term_neuron_count", 0))
	var long_term_count: int = int(d.get("long_term_neuron_count", 0))
	# Do not use cached reported_neuron_count here; it can stay 0 after runtime
	# memory-neuron creation. Active total is always ST + LT.
	_apply_neuron_count_display(short_term_count + long_term_count, short_term_count, long_term_count)


func _apply_min_count_field_width(field: Control) -> void:
	if field == null:
		return
	field.custom_minimum_size.x = maxf(field.custom_minimum_size.x, MIN_COUNT_FIELD_WIDTH_PX)


## Grow the neuron-count field so memory readouts such as "1.5K (ST: 1K | LT: 500)" stay visible.
func _sync_neuron_count_field_width(displayed_text: String) -> void:
	if line_neuron_count == null:
		return
	var text_width: float = 0.0
	var style_padding: float = 0.0
	if line_neuron_count.is_inside_tree():
		var font: Font = line_neuron_count.get_theme_font(&"font")
		if font != null:
			var font_size: int = line_neuron_count.get_theme_font_size(&"font_size")
			text_width = font.get_string_size(displayed_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if line_neuron_count.has_theme_stylebox(&"read_only"):
			var style: StyleBox = line_neuron_count.get_theme_stylebox(&"read_only")
			style_padding = style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT)
	line_neuron_count.custom_minimum_size.x = CountFieldLayout.count_field_width_px(
		text_width,
		style_padding,
		CountFieldLayout.floor_width_for_display(displayed_text),
	)


func _apply_neuron_count_display(total_count: int, short_term_count: Variant = null, long_term_count: Variant = null) -> void:
	if line_neuron_count == null:
		return
	var compact_total: String = _format_compact_count(total_count)
	var suffix_text: String = ""
	if short_term_count != null and long_term_count != null:
		var st: int = int(short_term_count)
		var lt: int = int(long_term_count)
		suffix_text = " (ST: %s | LT: %s)" % [_format_compact_count(st), _format_compact_count(lt)]
		line_neuron_count.tooltip_text = "Total neurons: %s\nShort-term neurons: %s\nLong-term neurons: %s" % [
			_format_int_with_commas(total_count),
			_format_int_with_commas(st),
			_format_int_with_commas(lt),
		]
	else:
		line_neuron_count.tooltip_text = "Total neurons: %s" % _format_int_with_commas(total_count)
	line_neuron_count.suffix = suffix_text
	# Keep current_int numeric for callers, while rendering compact text for display.
	line_neuron_count.previous_text = str(total_count)
	var displayed_text: String = compact_total + suffix_text
	line_neuron_count.text = displayed_text
	_sync_neuron_count_field_width(displayed_text)


func _format_compact_count(value: int) -> String:
	var abs_value: int = absi(value)
	if abs_value >= 1000000000:
		return _compact_with_unit(value, 1000000000.0, "B")
	if abs_value >= 1000000:
		return _compact_with_unit(value, 1000000.0, "M")
	if abs_value >= 1000:
		return _compact_with_unit(value, 1000.0, "K")
	return str(value)


func _compact_with_unit(value: int, divisor: float, unit: String) -> String:
	var scaled: float = float(value) / divisor
	var rounded_1: float = roundf(scaled * 10.0) / 10.0
	var rounded_0: int = int(roundf(rounded_1))
	if is_equal_approx(rounded_1, float(rounded_0)):
		return str(rounded_0) + unit
	return str(rounded_1) + unit


func _format_int_with_commas(value: int) -> String:
	var negative: bool = value < 0
	var s: String = str(absi(value))
	var parts: Array[String] = []
	while s.length() > 3:
		parts.push_front(s.substr(s.length() - 3, 3))
		s = s.substr(0, s.length() - 3)
	parts.push_front(s)
	var joined: String = ",".join(parts)
	return "-" + joined if negative else joined


func _user_press_edit_region() -> void:
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_single_brain_region_selection(FeagiCore.feagi_local_cache.brain_regions.get_root_region(), panel.cortical_area_refs[0].current_parent_region)
	var window: WindowSelectGenomeObject = BV.WM.spawn_select_genome_object(config)
	window.set_title("Select a Circuit for %s" % (panel.cortical_area_refs[0].friendly_name if panel.cortical_area_refs.size() == 1 else "%d Areas" % panel.cortical_area_refs.size()))
	window.final_selection.connect(_circuit_chosen.bind(panel.cortical_area_refs.duplicate(), weakref(self)))


## [param areas]: what was selected when the window opened. A click elsewhere meanwhile replaces this panel, not what is moved.
static func _circuit_chosen(selected_objects: Array[GenomeObject], areas: Array[AbstractCorticalArea], summary_ref: WeakRef) -> void:
	var summary: Variant = summary_ref.get_ref()
	if summary != null and summary.is_inside_tree() and not summary.panel.is_queued_for_deletion() and summary.panel.cortical_area_refs == areas:
		summary._user_edit_region(selected_objects)
		return
	if selected_objects.is_empty() or not selected_objects[0] is BrainRegion:
		return
	var movable: Array[GenomeObject] = []
	movable.assign(areas.filter(func(area: AbstractCorticalArea) -> bool: return is_instance_valid(area) and area.current_parent_region != selected_objects[0]))
	if not movable.is_empty():
		FeagiCore.requests.circuits.move_objects_to_region(selected_objects[0], movable)


func _user_edit_region(selected_objects: Array[GenomeObject]) -> void:
	if selected_objects.is_empty() or selected_objects[0] == panel.cortical_area_refs[0].current_parent_region:
		return
	region_button.text = (selected_objects[0] as BrainRegion).shown_name if selected_objects[0] is BrainRegion else selected_objects[0].friendly_name
	panel.edits.add_to_dict_to_send(selected_objects[0].genome_ID, button_summary_send, "parent_region_id")


## Selected again in the middle of a move: the numbers are those of the move, not of the genome.
func _show_unfinished_move() -> void:
	if not is_inside_tree():
		return
	for view: UI_BrainMonitor_3DScene in BV.UI.views.find_all_brain_monitors_in_scene_tree():
		view.transforms.tell_shown_places()


## The numbers go along while the area is dragged in a 3D view.
func _follow_drag(object: GenomeObject, place: Vector3i, size: Vector3i) -> void:
	if panel.cortical_area_refs.size() != 1 or panel.cortical_area_refs[0] != object:
		return
	vector_position.current_vector = place
	if panel.cortical_area_refs[0].cortical_type not in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]: # theirs is per device
		vector_dimensions_spin.current_vector = size
