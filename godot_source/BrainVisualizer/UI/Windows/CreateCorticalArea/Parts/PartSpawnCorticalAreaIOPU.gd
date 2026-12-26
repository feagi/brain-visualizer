extends VBoxContainer
class_name PartSpawnCorticalAreaIOPU

const _IoPerDeviceDimensions = preload("res://BrainVisualizer/UI/Windows/CreateCorticalArea/Parts/IoPerDeviceDimensions.gd")

signal calculated_dimensions_updated(new_size: Vector3i)
signal location_changed_from_dropdown(new_location: Vector3i)

## What the tick and the cross beside the preview do.
var on_preview_accepted: Callable = Callable()
var on_preview_cancelled: Callable = Callable()
signal unit_id_validation_changed(is_valid: bool, message: String)

var location: Vector3iSpinboxField
var device_count: SpinBox
var unit_id: SpinBox
var data_type_variant: OptionButton
var frame_handling: OptionButton
var positioning: OptionButton
var _iopu_image: TextureRect
var _device_name_label: Label
var _unit_id_status_label: Label
var _current_dimensions_as_per_device_count: Vector3i = Vector3i(1,1,1)
var _is_IPU_not_OPU: bool
var _selected_template: CorticalTemplate = null
var _preview_boxes: Array[UI_BrainMonitor_InteractivePreview] = []  # Multiple preview boxes for multi-unit cortical types
var _active_brain_monitor = null  # Store reference to brain monitor
var _preview_close_signals: Array[Signal] = []  # Store close signals
var _relocation_anchor_preview: UI_BrainMonitor_InteractivePreview = null
var _is_syncing_from_location_fields: bool = false  # Prevent preview relocation callback from rewriting input fields during field-driven updates.
var _template_metadata: Dictionary = {}  # Fetched from /v1/genome/cortical_template
var _selected_data_type_config: int = 4  # Default: SignedPercentage(Absolute, Linear) for OPU
var _metadata_ready: bool = false  # Flag to track if template metadata has been loaded

# BREAKING CHANGE (unreleased FEAGI API):
# `cortical_template` metadata is now per-subunit (heterogeneous subunits supported).
var _subunit_configs_container: VBoxContainer = null
var _subunit_rows: Dictionary = {}  # subunit_idx -> {"variant": OptionButton, "frame": OptionButton, "pos": OptionButton, "config_map": Dictionary, "dimension_spins": Array}
var _selected_data_type_configs_by_subunit: Dictionary = {}  # subunit_idx -> config_value (int)
var _per_device_dimensions_by_subunit: Dictionary = {}  # subunit_idx -> Vector3i width, height, depth
var _per_device_dimensions_valid: bool = false

func _ready() -> void:
	location = $HBoxContainer/Fields/Location
	device_count = $HBoxContainer/Fields/ChannelCount
	unit_id = $HBoxContainer/Fields/UnitID
	data_type_variant = $HBoxContainer/Fields/DataTypeVariant
	frame_handling = $HBoxContainer/Fields/FrameHandling
	positioning = $HBoxContainer/Fields/Positioning
	_iopu_image = $HBoxContainer2/TextureRect
	_device_name_label = $HBoxContainer2/TopSection/DeviceName
	_unit_id_status_label = $UnitIDStatus
	_ensure_subunit_configs_container()
	
	# Connect to location changes to update all preview boxes
	location.user_updated_vector.connect(_on_location_changed)
	location_changed_from_dropdown.connect(_on_location_changed)
	
	# Fetch cortical template metadata from FEAGI API - MUST complete before user can select templates
	await _fetch_template_metadata()
	_metadata_ready = true
	print("PartSpawnCorticalAreaIOPU: Template metadata loaded, ready for user interaction")
	


func cortical_type_selected(cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE, preview_close_signals: Array[Signal], host_bm = null) -> void:
	_is_IPU_not_OPU = cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
	_selected_template = null
	_current_dimensions_as_per_device_count = Vector3i(1, 1, 1)
	if _device_name_label != null:
		_device_name_label.text = ""
	
	# Store brain monitor and close signals for later use (prefer root BM; never a sub-region tab by mistake).
	_active_brain_monitor = host_bm
	if _active_brain_monitor == null:
		_active_brain_monitor = BV.UI.get_temp_root_bm()
	if _active_brain_monitor == null:
		_active_brain_monitor = BV.UI.get_active_brain_monitor()
	_preview_close_signals = preview_close_signals
	for preview_signal in _preview_close_signals:
		var stop_callable := Callable(self, "_stop_preview_relocation")
		if not preview_signal.is_connected(stop_callable):
			preview_signal.connect(stop_callable)
	
	if _active_brain_monitor == null:
		push_error("PartSpawnCorticalAreaIOPU: No brain monitor available for preview creation!")
		return
	
	# Clear any existing previews
	_clear_all_previews()
	
	# Create initial placeholder preview (1x1x1 at current location)
	var move_signals: Array[Signal] = [location.user_updated_vector, location_changed_from_dropdown]
	var resize_signals: Array[Signal] = [calculated_dimensions_updated]
	_iopu_image.texture = UIManager.get_icon_texture_by_ID(&"", _is_IPU_not_OPU)
	
	var preview: UI_BrainMonitor_InteractivePreview = _active_brain_monitor.create_preview(location.current_vector, _current_dimensions_as_per_device_count, false, cortical_type, null, false, false)
	preview.connect_UI_signals(move_signals, resize_signals, preview_close_signals)
	_preview_boxes.append(preview)
	_activate_relocation_on_primary_preview()



func _clear_all_previews() -> void:
	"""Clear all existing preview boxes"""
	_stop_preview_relocation()
	for preview in _preview_boxes:
		if preview != null and is_instance_valid(preview):
			preview.queue_free()
	_preview_boxes.clear()

func _preview_dimensions_for_subunit(subunit_index: int, topology_dims: Array) -> Vector3i:
	var per_device := Vector3i.ZERO
	if _per_device_dimensions_by_subunit.has(subunit_index):
		per_device = _per_device_dimensions_by_subunit[subunit_index]
	elif topology_dims.size() >= 3:
		per_device = Vector3i(int(topology_dims[0]), int(topology_dims[1]), int(topology_dims[2]))
	if per_device.x < 1 or per_device.y < 1 or per_device.z < 1:
		return Vector3i.ZERO
	var device_total: int = int(device_count.value)
	if device_total < 1:
		return Vector3i.ZERO
	return _IoPerDeviceDimensions.total_dimensions(per_device, device_total)


func _create_preview_boxes_from_topology() -> void:
	"""Replace the add shadow with one box per subunit at the current location and size."""
	if _selected_template == null or _active_brain_monitor == null:
		return
	var specs: Array[Dictionary] = []
	var topology: Dictionary = _selected_template.unit_default_topology
	var base_position: Vector3i = location.current_vector
	if topology.is_empty():
		var only_subunit := 0
		if not _per_device_dimensions_by_subunit.is_empty():
			var only_keys: Array = _per_device_dimensions_by_subunit.keys()
			only_keys.sort()
			only_subunit = int(only_keys[0])
		var only_dims := _preview_dimensions_for_subunit(only_subunit, [])
		if only_dims != Vector3i.ZERO:
			specs.append({"position": base_position, "dimensions": only_dims, "subunit": only_subunit})
	else:
		var sorted_unit_indices: Array = topology.keys()
		sorted_unit_indices.sort()
		for unit_idx in sorted_unit_indices:
			var subunit_index: int = int(unit_idx)
			var unit_data: Dictionary = topology[unit_idx]
			var topology_dims: Array = unit_data.get("dimensions", [])
			var dims := _preview_dimensions_for_subunit(subunit_index, topology_dims)
			if dims == Vector3i.ZERO:
				push_error("PartSpawnCorticalAreaIOPU: Subunit %d has no preview dimensions" % subunit_index)
				continue
			var abs_position: Vector3i = base_position + _from_first(unit_idx)
			specs.append({"position": abs_position, "dimensions": dims, "subunit": subunit_index})
	if specs.is_empty():
		return
	# Note: location changes are applied in _on_location_changed, so these boxes do not subscribe to move signals.
	var move_signals: Array[Signal] = []
	var resize_signals: Array[Signal] = []
	_clear_all_previews()
	var cortical_type = AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU if _is_IPU_not_OPU else AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
	for spec in specs:
		var preview: UI_BrainMonitor_InteractivePreview = _active_brain_monitor.create_preview(spec["position"], spec["dimensions"], false, cortical_type, null, false, false)
		preview.set_meta("subunit_index", int(spec["subunit"]))
		preview.connect_UI_signals(move_signals, resize_signals, _preview_close_signals)
		_preview_boxes.append(preview)
	print("PartSpawnCorticalAreaIOPU: Created %d preview boxes for %s" % [_preview_boxes.size(), _selected_template.cortical_name])
	_activate_relocation_on_primary_preview()


func _activate_relocation_on_primary_preview() -> void:
	_stop_preview_relocation()
	if _active_brain_monitor == null:
		return
	for preview in _preview_boxes:
		if preview != null and is_instance_valid(preview):
			_relocation_anchor_preview = preview
			if _active_brain_monitor.transforms.has_method("start_cortical_preview_relocation"):
				_active_brain_monitor.transforms.start_cortical_preview_relocation(
					_relocation_anchor_preview,
					location.current_vector,
					Callable(self, "_on_preview_moved_via_gizmo"),
					on_preview_accepted,
					on_preview_cancelled
				)
			return


func _on_preview_moved_via_gizmo(new_coords: Vector3i) -> void:
	# Ignore callback echo while we are already applying field-driven moves to previews.
	if _is_syncing_from_location_fields:
		return
	# `new_coords` is anchor-subunit absolute position, convert it back to base location.
	var base_location: Vector3i = new_coords - _get_anchor_relative_offset()
	location.current_vector = base_location
	# Keep all non-anchor subunit previews in lockstep with the gizmo anchor preview.
	# Avoid calling _on_location_changed() here because that path updates the anchor too,
	# which emits user_moved_preview again and can recurse.
	_sync_non_anchor_previews_from_base_location(base_location)

func _sync_non_anchor_previews_from_base_location(new_location: Vector3i) -> void:
	if _selected_template == null or _preview_boxes.is_empty():
		return
	var topology: Dictionary = _selected_template.unit_default_topology
	if topology.is_empty():
		return
	var sorted_unit_indices: Array = topology.keys()
	sorted_unit_indices.sort()
	for i in range(min(sorted_unit_indices.size(), _preview_boxes.size())):
		var preview: UI_BrainMonitor_InteractivePreview = _preview_boxes[i]
		if preview == null or not is_instance_valid(preview):
			continue
		if preview == _relocation_anchor_preview:
			continue
		var unit_idx = sorted_unit_indices[i]
		var abs_position: Vector3i = new_location + _from_first(unit_idx)
		preview.set_new_position(abs_position)

func _get_anchor_relative_offset() -> Vector3i:
	"""Return the selected anchor preview relative offset from topology, or ZERO when unavailable."""
	if _selected_template == null or _relocation_anchor_preview == null:
		return Vector3i.ZERO
	var topology: Dictionary = _selected_template.unit_default_topology
	if topology.is_empty():
		return Vector3i.ZERO
	var anchor_index: int = _preview_boxes.find(_relocation_anchor_preview)
	if anchor_index < 0:
		return Vector3i.ZERO
	var sorted_unit_indices: Array = topology.keys()
	sorted_unit_indices.sort()
	if anchor_index >= sorted_unit_indices.size():
		return Vector3i.ZERO
	return _from_first(sorted_unit_indices[anchor_index])


## FEAGI adds an offset of its own to the location of every kind of device. The fields show where the first area really lands.
static func _offset_in(topology: Dictionary, subunit: Variant) -> Vector3i:
	var offset: Array = (topology.get(subunit, {}) as Dictionary).get("relative_position", [0, 0, 0])
	return Vector3i(int(offset[0]), int(offset[1]), int(offset[2])) if offset.size() >= 3 else Vector3i.ZERO


static func subunit_offset(template: CorticalTemplate, subunit: int) -> Vector3i:
	for key in template.unit_default_topology:
		if int(key) == subunit:
			return _offset_in(template.unit_default_topology, key)
	return Vector3i.ZERO


static func first_offset(template: CorticalTemplate) -> Vector3i:
	if template == null or template.unit_default_topology.is_empty():
		return Vector3i.ZERO
	return _offset_in(template.unit_default_topology, template.unit_default_topology.keys().min())


func _from_first(subunit: Variant) -> Vector3i:
	return _offset_in(_selected_template.unit_default_topology, subunit) - first_offset(_selected_template)


## What to send, so that the first area lands at the location in the fields.
func location_for_feagi() -> Vector3i:
	return location.current_vector - first_offset(_selected_template)


func _stop_preview_relocation() -> void:
	if _relocation_anchor_preview == null:
		return
	if _active_brain_monitor != null and _active_brain_monitor.transforms.has_method("stop_cortical_preview_relocation"):
		_active_brain_monitor.transforms.stop_cortical_preview_relocation(_relocation_anchor_preview)
	_relocation_anchor_preview = null

func _get_existing_neurons_per_voxel(cortical_type_key: String) -> int:
	"""Find existing cortical areas of the same type and return neurons_per_voxel from largest unit_id"""
	var existing_areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var largest_unit_id: int = -1
	var neurons_per_voxel: int = 1  # Default
	
	print("PartSpawnCorticalAreaIOPU: Looking for existing neurons_per_voxel for type: %s" % cortical_type_key)
	
	# Find the largest unit_id for this cortical type and get its neurons_per_voxel
	for cortical_id: StringName in existing_areas.keys():
		var cortical_id_str: String = String(cortical_id)
		var decoded_bytes: PackedByteArray = Marshalls.base64_to_raw(cortical_id_str)
		if decoded_bytes.size() != 8:
			continue
		
		var subtype_bytes: PackedByteArray = decoded_bytes.slice(0, 4)
		var cortical_subtype: String = subtype_bytes.get_string_from_ascii()
		
		if cortical_subtype == cortical_type_key:
			var unit_id_val: int = FEAGIUtils.io_cortical_unit_index_from_id_bytes(decoded_bytes)
			var area = existing_areas[cortical_id]
			var area_neurons_per_voxel: int = area.cortical_neuron_per_vox_count
			
			if unit_id_val > largest_unit_id:
				largest_unit_id = unit_id_val
				neurons_per_voxel = area_neurons_per_voxel
	
	print("  → Using neurons_per_voxel=%d (from unit_id=%d)" % [neurons_per_voxel, largest_unit_id])
	return neurons_per_voxel

func _drop_down_changed(cortical_template: CorticalTemplate) -> void:
	# Backward-compatibility: if invoked by legacy signal, apply selection
	_apply_template_selection(cortical_template)


func _apply_template_selection(cortical_template: CorticalTemplate) -> void:
	if cortical_template == null:
		push_warning("PartSpawnCorticalAreaIOPU: Received null cortical template")
		return
	location.current_vector += first_offset(cortical_template) - first_offset(_selected_template)
	_selected_template = cortical_template
	_iopu_image.texture = UIManager.get_icon_texture_by_ID(cortical_template.ID, _is_IPU_not_OPU)
	if _device_name_label != null:
		_device_name_label.text = str(cortical_template.cortical_name)
	
	# Set unit_id to first available value
	var first_available_id = _find_first_available_unit_id(cortical_template.ID)
	unit_id.value = first_available_id
	
	# Place the shadow where an existing area of this type already sits.
	if cortical_template.ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		location.current_vector = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[cortical_template.ID].coordinates_3D
		location_changed_from_dropdown.emit(location.current_vector)
	
	# Subunit metadata can await. The shadow is created when that load finishes,
	# using the location and per-device size chosen above.
	print("PartSpawnCorticalAreaIOPU: Populating dropdowns for template ID='%s'" % cortical_template.ID)
	_populate_subunit_dropdowns(cortical_template.ID)
	

func _on_location_changed(new_location: Vector3i) -> void:
	"""Handle location changes to update all preview boxes' positions"""
	if _selected_template == null or _preview_boxes.is_empty():
		return
	_is_syncing_from_location_fields = true
	# Get topology to recalculate positions
	var topology: Dictionary = _selected_template.unit_default_topology
	if topology.is_empty():
		# Single preview box, just update its position
		if _preview_boxes.size() > 0 and _preview_boxes[0] != null:
			_preview_boxes[0].set_new_position(new_location)
		_is_syncing_from_location_fields = false
		return
	
	# Update each preview box position based on topology
	var sorted_unit_indices: Array = topology.keys()
	sorted_unit_indices.sort()
	
	for i in range(min(sorted_unit_indices.size(), _preview_boxes.size())):
		var unit_idx = sorted_unit_indices[i]
		var abs_position: Vector3i = new_location + _from_first(unit_idx)
		
		if _preview_boxes[i] != null and is_instance_valid(_preview_boxes[i]):
			_preview_boxes[i].set_new_position(abs_position)
	_is_syncing_from_location_fields = false

func _proxy_device_count_changes(_new_device_count: int) -> void:
	if _selected_template == null:
		push_warning("PartSpawnCorticalAreaIOPU: No template selected, cannot update device count")
		return
	_apply_preview_dimensions()


func get_selected_template() -> CorticalTemplate:
	return _selected_template


func apply_preselected_template(template: CorticalTemplate) -> void:
	_apply_template_selection(template)
	# Validate unit ID after template is applied
	_validate_unit_id()

func _on_unit_id_changed(_value: float) -> void:
	_validate_unit_id()

func _find_first_available_unit_id(cortical_type_key: String) -> int:
	"""Find the first available (unused) unit ID for the given cortical type"""
	var existing_areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var used_unit_ids: Array[int] = []
	
	# Collect all used unit IDs for this cortical type
	for cortical_id: StringName in existing_areas.keys():
		var cortical_id_str: String = String(cortical_id)
		
		# Decode the base64 cortical ID
		var decoded_bytes: PackedByteArray = Marshalls.base64_to_raw(cortical_id_str)
		if decoded_bytes.size() != 8:
			continue
		
		# Extract cortical_subtype (bytes 0-3)
		var subtype_bytes: PackedByteArray = decoded_bytes.slice(0, 4)
		var cortical_subtype: String = subtype_bytes.get_string_from_ascii()
		
		# If this matches our type, record its unit_id
		if cortical_subtype == cortical_type_key:
			var existing_unit_id: int = FEAGIUtils.io_cortical_unit_index_from_id_bytes(decoded_bytes)
			used_unit_ids.append(existing_unit_id)
	
	# Find the first available ID (0-65535)
	for candidate_id in range(65536):
		if candidate_id not in used_unit_ids:
			return candidate_id
	
	# If all IDs are taken (unlikely), return 0
	return 0

func _validate_unit_id() -> void:
	if _selected_template == null:
		_unit_id_status_label.text = ""
		unit_id_validation_changed.emit(true, "")
		return

	var selected_unit_id: int = int(unit_id.value)
	var cortical_type_key: String = _selected_template.ID
	
	# Check if this cortical type + unit ID combination already exists
	var existing_areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	
	for cortical_id: StringName in existing_areas.keys():
		var cortical_id_str: String = String(cortical_id)
		
		# Decode the base64 cortical ID to extract cortical_subtype and unit_id
		var decoded_bytes: PackedByteArray = Marshalls.base64_to_raw(cortical_id_str)
		if decoded_bytes.size() != 8:
			continue  # Invalid cortical ID, skip
		
		# Extract cortical_subtype (bytes 0-3) and convert to string
		var subtype_bytes: PackedByteArray = decoded_bytes.slice(0, 4)
		var cortical_subtype: String = subtype_bytes.get_string_from_ascii()
		
		# Check if this matches our template ID
		if cortical_subtype == cortical_type_key:
			var existing_unit_id: int = FEAGIUtils.io_cortical_unit_index_from_id_bytes(decoded_bytes)
			
			if existing_unit_id == selected_unit_id:
				# Found a match - this unit ID is already used!
				var area_name: String = existing_areas[cortical_id].friendly_name
				var message: String = "⚠ Unit Index %d is already in use (%s)" % [selected_unit_id, area_name]
				_unit_id_status_label.text = message
				_unit_id_status_label.modulate = UIColors.ERROR
				unit_id_validation_changed.emit(false, message)
				return
	
	# Unit Index is available
	var message: String = "✓ Unit Index %d is available" % selected_unit_id
	_unit_id_status_label.text = message
	_unit_id_status_label.modulate = UIColors.GOOD
	unit_id_validation_changed.emit(true, "")

func get_selected_unit_id() -> int:
	return int(unit_id.value)

func get_neurons_per_voxel() -> int:
	"""Get neurons_per_voxel inherited from existing cortical areas or default to 1"""
	if _selected_template == null:
		return 1
	return _get_existing_neurons_per_voxel(_selected_template.ID)


func has_per_device_dimensions() -> bool:
	return _per_device_dimensions_valid and not _per_device_dimensions_by_subunit.is_empty()


func get_planned_neuron_count() -> int:
	return _IoPerDeviceDimensions.neuron_count(
		_per_device_dimensions_by_subunit,
		int(device_count.value),
		get_neurons_per_voxel()
	)


func get_per_device_dimensions_api_payload() -> Dictionary:
	return _IoPerDeviceDimensions.to_api_payload(_per_device_dimensions_by_subunit)

func _fetch_template_metadata() -> void:
	"""Fetch cortical template metadata from FEAGI API"""
	print("PartSpawnCorticalAreaIOPU: Fetching template metadata from FEAGI...")
	var response: FeagiRequestOutput = await FeagiCore.requests.get_cortical_template_metadata()
	if response.success:
		_template_metadata = response.decode_response_as_dict()
		print("PartSpawnCorticalAreaIOPU: ✓ Fetched template metadata for %d types" % _template_metadata.size())
		print("PartSpawnCorticalAreaIOPU: Available template keys: %s" % str(_template_metadata.keys()))
	else:
		push_error("PartSpawnCorticalAreaIOPU: ✗ Failed to fetch template metadata: %s" % response.decode_response_as_string())
		_template_metadata = {}

func _ensure_subunit_configs_container() -> void:
	"""Create the per-subunit config UI container once with collapsible panel."""
	if _subunit_configs_container != null and is_instance_valid(_subunit_configs_container):
		return
	
	# Create collapsible section wrapper
	var collapsible_wrapper = VBoxContainer.new()
	collapsible_wrapper.name = "SubunitConfigsWrapper"
	collapsible_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(collapsible_wrapper)
	
	# Create header with toggle button
	var header_container = HBoxContainer.new()
	header_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collapsible_wrapper.add_child(header_container)
	
	# Toggle button (triangle icon)
	var toggle_button = TextureButton.new()
	toggle_button.name = "CodingSettingsToggle"
	toggle_button.custom_minimum_size = Vector2(24, 24)
	toggle_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	toggle_button.texture_normal = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_S.png")
	toggle_button.texture_pressed = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_C.png")
	toggle_button.texture_hover = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_H.png")
	toggle_button.ignore_texture_size = true
	toggle_button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	header_container.add_child(toggle_button)
	
	# Header label
	var header_label = Label.new()
	header_label.text = "Advanced"
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_container.add_child(header_label)
	header_label.mouse_filter = Control.MOUSE_FILTER_STOP
	header_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	header_label.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggle_button.pressed.emit())
	
	# Create the actual container for subunit configs (initially hidden)
	_subunit_configs_container = VBoxContainer.new()
	_subunit_configs_container.name = "SubunitConfigs"
	_subunit_configs_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subunit_configs_container.visible = false  # Start collapsed
	var scroll := ScrollContainer.new() # a device of nine areas has more than fits on the screen
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_subunit_configs_container)
	collapsible_wrapper.add_child(scroll)
	var fit := func() -> void:
		scroll.visible = _subunit_configs_container.visible
		scroll.custom_minimum_size.y = minf(_subunit_configs_container.get_combined_minimum_size().y, BV.UI.screen_size.y * 0.35) if scroll.visible else 0.0
	_subunit_configs_container.minimum_size_changed.connect(fit)
	_subunit_configs_container.visibility_changed.connect(fit)
	fit.call()
	
	# Connect toggle button
	toggle_button.pressed.connect(func():
		scroll.visible = true
		var is_open = !_subunit_configs_container.visible
		_subunit_configs_container.visible = is_open
		# Update triangle direction
		if is_open:
			toggle_button.texture_normal = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Down_S.png")
			toggle_button.texture_pressed = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Down_C.png")
			toggle_button.texture_hover = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Down_H.png")
		else:
			toggle_button.texture_normal = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_S.png")
			toggle_button.texture_pressed = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_C.png")
			toggle_button.texture_hover = load("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Triangle_Right_H.png")
	)

func _clear_subunit_dropdowns() -> void:
	if _subunit_configs_container == null:
		return
	for child in _subunit_configs_container.get_children():
		child.queue_free()
	_subunit_rows.clear()
	_selected_data_type_configs_by_subunit.clear()
	_per_device_dimensions_by_subunit.clear()
	_per_device_dimensions_valid = false

func _hide_legacy_data_type_controls() -> void:
	# Hide the old single-dropdown controls; the new UI is per-subunit.
	data_type_variant.visible = false
	frame_handling.visible = false
	positioning.visible = false
	var labels_node = $HBoxContainer/Labels
	if labels_node.has_node("Label4"):
		labels_node.get_node("Label4").visible = false
	if labels_node.has_node("Label5"):
		labels_node.get_node("Label5").visible = false
	if labels_node.has_node("Label6"):
		labels_node.get_node("Label6").visible = false

func _populate_subunit_dropdowns(cortical_type_key: String) -> void:
	"""Populate per-subunit dropdowns based on FEAGI template metadata (heterogeneous subunits supported)."""
	print("PartSpawnCorticalAreaIOPU: _populate_subunit_dropdowns called with key='%s'" % cortical_type_key)
	_hide_legacy_data_type_controls()
	_clear_subunit_dropdowns()

	# Wait for metadata to be ready if it's still loading
	if not _metadata_ready:
		push_warning("PartSpawnCorticalAreaIOPU: Metadata not ready yet, waiting...")
		while not _metadata_ready:
			await get_tree().process_frame

	if cortical_type_key not in _template_metadata:
		push_error("PartSpawnCorticalAreaIOPU: No metadata for template '%s'. Cannot populate subunits." % cortical_type_key)
		var err = Label.new()
		err.text = "ERROR: Template metadata not loaded"
		_subunit_configs_container.add_child(err)
		_create_preview_boxes_from_topology()
		return

	var template_data: Dictionary = _template_metadata[cortical_type_key]
	var subunits: Dictionary = template_data.get("subunits", {})
	if subunits.is_empty():
		push_error("PartSpawnCorticalAreaIOPU: Template '%s' has no subunits. API/schema mismatch." % cortical_type_key)
		var err2 = Label.new()
		err2.text = "ERROR: No subunits in template (update FEAGI core)"
		_subunit_configs_container.add_child(err2)
		_create_preview_boxes_from_topology()
		return

	var sorted_keys: Array = subunits.keys()
	sorted_keys.sort_custom(func(a, b): return int(a) < int(b))
	var dimension_bounds_failed: bool = false

	# Add spacing at top of content
	var spacer_top = Control.new()
	spacer_top.custom_minimum_size = Vector2(0, 8)
	_subunit_configs_container.add_child(spacer_top)

	for subunit_key in sorted_keys:
		var subunit: Dictionary = subunits.get(subunit_key, {})
		var supported_types: Array = subunit.get("supported_data_types", [])
		if supported_types.is_empty():
			push_error("PartSpawnCorticalAreaIOPU: Subunit %s has no supported_data_types" % str(subunit_key))
			dimension_bounds_failed = true
			continue

		var sub_idx: int = int(subunit_key)
		var dimension_bounds: Dictionary = _IoPerDeviceDimensions.bounds_from_subunit(subunit)

		# Create a panel container for each subunit for better visual separation
		var subunit_panel = PanelContainer.new()
		subunit_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var subunit_margin = MarginContainer.new()
		subunit_margin.add_theme_constant_override("margin_left", 8)
		subunit_margin.add_theme_constant_override("margin_right", 8)
		subunit_margin.add_theme_constant_override("margin_top", 6)
		subunit_margin.add_theme_constant_override("margin_bottom", 6)
		subunit_panel.add_child(subunit_margin)
		
		var subunit_vbox = VBoxContainer.new()
		subunit_vbox.add_theme_constant_override("separation", 6)
		subunit_margin.add_child(subunit_vbox)

		if sorted_keys.size() > 1:
			var number := Label.new()
			number.text = "Area %d of %d" % [sorted_keys.find(subunit_key) + 1, sorted_keys.size()]
			subunit_vbox.add_child(number)

		var dimension_spins: Array = []
		if dimension_bounds["ok"]:
			dimension_spins = _add_per_device_dimension_fields(subunit_vbox, sub_idx, dimension_bounds)
		else:
			dimension_bounds_failed = true
			var bounds_error := Label.new()
			bounds_error.text = str(dimension_bounds["reason"])
			subunit_vbox.add_child(bounds_error)
		
		# Small separator
		var mini_spacer = Control.new()
		mini_spacer.custom_minimum_size = Vector2(0, 4)
		subunit_vbox.add_child(mini_spacer)

		# Create labeled fields for each dropdown
		var variant_dd = OptionButton.new()
		var frame_dd = OptionButton.new()
		var pos_dd = OptionButton.new()
		
		# Data Type Variant field
		var variant_container = HBoxContainer.new()
		variant_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var variant_label = Label.new()
		variant_label.text = "Data Type:"
		variant_label.custom_minimum_size = Vector2(100, 0)
		variant_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		variant_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		variant_dd.tooltip_text = "How data values are encoded (signed/unsigned/binary)"
		variant_container.add_child(variant_label)
		variant_container.add_child(variant_dd)
		subunit_vbox.add_child(variant_container)
		
		# Frame Handling field
		var frame_container = HBoxContainer.new()
		frame_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var frame_label = Label.new()
		frame_label.text = "Frame Mode:"
		frame_label.custom_minimum_size = Vector2(100, 0)
		frame_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		frame_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frame_dd.tooltip_text = "How frame changes are processed (absolute/differential)"
		frame_container.add_child(frame_label)
		frame_container.add_child(frame_dd)
		subunit_vbox.add_child(frame_container)
		
		# Positioning field (conditional)
		var pos_container = HBoxContainer.new()
		pos_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pos_label = Label.new()
		pos_label.text = "Positioning:"
		pos_label.custom_minimum_size = Vector2(100, 0)
		pos_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pos_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pos_dd.tooltip_text = "How percentage values are positioned spatially"
		pos_container.add_child(pos_label)
		pos_container.add_child(pos_dd)
		subunit_vbox.add_child(pos_container)
		
		_subunit_configs_container.add_child(subunit_panel)
		
		# Add spacing between subunits
		if subunit_key != sorted_keys[-1]:
			var spacer = Control.new()
			spacer.custom_minimum_size = Vector2(0, 8)
			_subunit_configs_container.add_child(spacer)

		var variants: Array[String] = []
		var frames: Array[String] = []
		var positionings: Array[String] = []
		var config_map: Dictionary = {}  # "variant|frame|pos" -> config_value

		for data_type in supported_types:
			var variant: String = data_type.get("variant", "")
			var frame: String = data_type.get("frame_change_handling", "")
			var pos = data_type.get("percentage_positioning", null)
			var config_val: int = int(data_type.get("config_value", 0))

			if variant != "" and variant not in variants:
				variants.append(variant)
			if frame != "" and frame not in frames:
				frames.append(frame)
			if pos != null and str(pos) not in positionings:
				positionings.append(str(pos))

			var pos_str: String = "" if pos == null else str(pos)
			var key: String = "%s|%s|%s" % [variant, frame, pos_str]
			config_map[key] = config_val

		for v in variants:
			variant_dd.add_item(v)
		for f in frames:
			frame_dd.add_item(f)

		if positionings.size() == 0:
			pos_container.visible = false
		else:
			for p in positionings:
				pos_dd.add_item(p)
			pos_container.visible = true

		_subunit_rows[sub_idx] = {
			"variant": variant_dd,
			"frame": frame_dd,
			"pos": pos_dd,
			"config_map": config_map,
			"dimension_spins": dimension_spins,
		}

		# Deterministic defaults: first option in each dropdown.
		if variants.size() > 0:
			variant_dd.select(0)
		if frames.size() > 0:
			frame_dd.select(0)
		if positionings.size() > 0:
			pos_dd.select(0)

		variant_dd.item_selected.connect(func(_i): _update_selected_subunit_config(sub_idx))
		frame_dd.item_selected.connect(func(_i): _update_selected_subunit_config(sub_idx))
		pos_dd.item_selected.connect(func(_i): _update_selected_subunit_config(sub_idx))

		_update_selected_subunit_config(sub_idx)

	_per_device_dimensions_valid = (
		not dimension_bounds_failed
		and not _per_device_dimensions_by_subunit.is_empty()
		and _per_device_dimensions_by_subunit.size() == sorted_keys.size()
	)
	_create_preview_boxes_from_topology()

func _add_per_device_dimension_fields(parent: VBoxContainer, subunit_idx: int, bounds: Dictionary) -> Array:
	## Width, height, and depth for one device. Axes with equal min and max stay locked.
	var minimum: Vector3i = bounds["minimum"]
	var maximum: Vector3i = bounds["maximum"]
	var initial: Vector3i = bounds["initial"]
	var axis_labels: PackedStringArray = ["Width", "Height", "Depth"]
	var axis_tooltips: PackedStringArray = [
		"Per-device width in voxels. Device count repeats this width along X.",
		"Per-device height in voxels.",
		"Per-device depth in voxels. For servo and motor areas this is the decoding resolution.",
	]
	var axis_values: PackedInt32Array = [initial.x, initial.y, initial.z]
	var axis_minimums: PackedInt32Array = [minimum.x, minimum.y, minimum.z]
	var axis_maximums: PackedInt32Array = [maximum.x, maximum.y, maximum.z]
	var spins: Array = []
	var size_label := Label.new()
	size_label.text = "Per-device size"
	parent.add_child(size_label)
	for axis in range(3):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var axis_label := Label.new()
		axis_label.text = axis_labels[axis]
		axis_label.custom_minimum_size = Vector2(100, 0)
		axis_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var spin := SpinBox.new()
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.min_value = axis_minimums[axis]
		spin.max_value = axis_maximums[axis]
		spin.step = 1
		spin.rounded = true
		spin.alignment = HORIZONTAL_ALIGNMENT_CENTER
		spin.value = axis_values[axis]
		var adjustable: bool = _IoPerDeviceDimensions.axis_is_adjustable(axis_minimums[axis], axis_maximums[axis])
		spin.editable = adjustable
		spin.tooltip_text = axis_tooltips[axis]
		if not adjustable:
			spin.tooltip_text += " This axis is fixed for this area."
		row.add_child(axis_label)
		row.add_child(spin)
		parent.add_child(row)
		spins.append(spin)
	_per_device_dimensions_by_subunit[subunit_idx] = initial
	var captured_idx: int = subunit_idx
	for spin in spins:
		spin.value_changed.connect(func(_value: float) -> void:
			_on_subunit_dimensions_changed(captured_idx)
		)
	return spins


func _on_subunit_dimensions_changed(subunit_idx: int) -> void:
	if not _subunit_rows.has(subunit_idx):
		return
	var spins: Array = _subunit_rows[subunit_idx]["dimension_spins"]
	if spins.size() != 3:
		return
	_per_device_dimensions_by_subunit[subunit_idx] = Vector3i(int(spins[0].value), int(spins[1].value), int(spins[2].value))
	_apply_preview_dimensions()


func _apply_preview_dimensions() -> void:
	var has_sized_preview := false
	for preview in _preview_boxes:
		if preview != null and is_instance_valid(preview) and preview.has_meta("subunit_index"):
			has_sized_preview = true
			break
	if not has_sized_preview:
		_create_preview_boxes_from_topology()
		return
	var device_count_value: int = int(device_count.value)
	for preview in _preview_boxes:
		if preview == null or not is_instance_valid(preview) or not preview.has_meta("subunit_index"):
			continue
		var subunit_idx: int = int(preview.get_meta("subunit_index"))
		if not _per_device_dimensions_by_subunit.has(subunit_idx):
			continue
		var per_device: Vector3i = _per_device_dimensions_by_subunit[subunit_idx]
		preview.set_new_dimensions(_IoPerDeviceDimensions.total_dimensions(per_device, device_count_value))


func _update_selected_subunit_config(subunit_idx: int) -> void:
	if not _subunit_rows.has(subunit_idx):
		return
	var row: Dictionary = _subunit_rows[subunit_idx]
	var variant_dd: OptionButton = row["variant"]
	var frame_dd: OptionButton = row["frame"]
	var pos_dd: OptionButton = row["pos"]
	var config_map: Dictionary = row["config_map"]

	var variant_text: String = variant_dd.get_item_text(variant_dd.selected) if variant_dd.selected >= 0 else ""
	var frame_text: String = frame_dd.get_item_text(frame_dd.selected) if frame_dd.selected >= 0 else ""

	var pos_text: String = ""
	if pos_dd.visible and pos_dd.selected >= 0:
		pos_text = pos_dd.get_item_text(pos_dd.selected)

	var key: String = "%s|%s|%s" % [variant_text, frame_text, pos_text]
	if key in config_map:
		_selected_data_type_configs_by_subunit[subunit_idx] = int(config_map[key])
	else:
		push_error("PartSpawnCorticalAreaIOPU: Invalid subunit config combo for subunit %d: '%s'" % [subunit_idx, key])
		_selected_data_type_configs_by_subunit[subunit_idx] = 0


func _populate_data_type_dropdowns(cortical_type_key: String) -> void:
	"""Populate dropdowns based on selected template's supported data types"""
	print("PartSpawnCorticalAreaIOPU: _populate_data_type_dropdowns called with key='%s'" % cortical_type_key)
	
	# Wait for metadata to be ready if it's still loading
	if not _metadata_ready:
		push_warning("PartSpawnCorticalAreaIOPU: Metadata not ready yet, waiting...")
		while not _metadata_ready:
			await get_tree().process_frame
		print("PartSpawnCorticalAreaIOPU: Metadata is now ready, continuing...")
	
	print("PartSpawnCorticalAreaIOPU: _template_metadata has %d entries" % _template_metadata.size())
	
	# Clear existing options
	data_type_variant.clear()
	frame_handling.clear()
	positioning.clear()
	
	# Check if we have metadata for this template
	if cortical_type_key not in _template_metadata:
		push_error("PartSpawnCorticalAreaIOPU: No metadata for template '%s'. Cannot create cortical area without API data." % cortical_type_key)
		push_error("PartSpawnCorticalAreaIOPU: Available keys in metadata: %s" % str(_template_metadata.keys()))
		# Show error to user
		data_type_variant.add_item("ERROR: Template metadata not loaded")
		frame_handling.add_item("ERROR: Restart Brain Visualizer")
		data_type_variant.disabled = true
		frame_handling.disabled = true
		positioning.visible = false
		return
	
	var template_data: Dictionary = _template_metadata[cortical_type_key]
	var supported_types: Array = template_data.get("supported_data_types", [])
	
	if supported_types.is_empty():
		push_error("PartSpawnCorticalAreaIOPU: Template '%s' has no supported_data_types. FEAGI API returned invalid data." % cortical_type_key)
		data_type_variant.add_item("ERROR: No supported data types")
		frame_handling.add_item("ERROR: Check FEAGI connection")
		data_type_variant.disabled = true
		frame_handling.disabled = true
		positioning.visible = false
		return
	
	# Collect unique values for each dropdown
	var variants: Array[String] = []
	var frames: Array[String] = []
	var positionings: Array[String] = []
	var config_map: Dictionary = {}  # Map (variant, frame, positioning) -> config_value
	
	for data_type in supported_types:
		var variant: String = data_type.get("variant", "")
		var frame: String = data_type.get("frame_change_handling", "")
		var pos = data_type.get("percentage_positioning", null)
		var config_val: int = data_type.get("config_value", 0)
		
		if variant not in variants:
			variants.append(variant)
		if frame not in frames:
			frames.append(frame)
		if pos != null and pos not in positionings:
			positionings.append(pos)
		
		# Store config value for this combination
		# Handle null positioning properly - use empty string instead of "null"
		var pos_str: String = "" if pos == null else str(pos)
		var key: String = "%s|%s|%s" % [variant, frame, pos_str]
		config_map[key] = config_val
	
	# Populate dropdowns and ensure they're enabled
	data_type_variant.disabled = false
	frame_handling.disabled = false
	
	for v in variants:
		data_type_variant.add_item(v)
	for f in frames:
		frame_handling.add_item(f)
	
	# Only populate positioning dropdown if the template has positioning options
	# For Misc/CartesianPlane/Boolean, positioning will be empty array
	if positionings.size() > 0:
		for p in positionings:
			positioning.add_item(p)
		positioning.visible = true
		# Find and show the label for positioning
		var positioning_label = positioning.get_parent().get_node_or_null("Label")
		if positioning_label:
			positioning_label.visible = true
	else:
		# Hide positioning dropdown for variants that don't support it
		positioning.visible = false
		var positioning_label = positioning.get_parent().get_node_or_null("Label")
		if positioning_label:
			positioning_label.visible = false
	
	# Store config map for later lookup
	data_type_variant.set_meta("config_map", config_map)
	
	# Select defaults (first option or SignedPercentage if available)
	if "SignedPercentage" in variants:
		data_type_variant.select(variants.find("SignedPercentage"))
	
	# CRITICAL: Select defaults for frame_handling and positioning BEFORE calling _update_selected_config_value()
	# Otherwise the lookup will fail because frame_text and pos_text will be empty strings
	if frames.size() > 0:
		frame_handling.select(0)  # Default to first option (usually "Absolute")
	if positionings.size() > 0:
		positioning.select(0)  # Default to first option (usually "Linear")
	
	_update_selected_config_value()

func _on_data_type_variant_changed(_index: int) -> void:
	_update_selected_config_value()

func _on_frame_handling_changed(_index: int) -> void:
	_update_selected_config_value()

func _on_positioning_changed(_index: int) -> void:
	_update_selected_config_value()

func _update_selected_config_value() -> void:
	"""Calculate the data_type_config value from selected dropdowns"""
	var variant_text: String = data_type_variant.get_item_text(data_type_variant.selected) if data_type_variant.selected >= 0 else ""
	var frame_text: String = frame_handling.get_item_text(frame_handling.selected) if frame_handling.selected >= 0 else ""
	
	# Only get positioning if the dropdown is visible and has a selection
	var pos_text: String = ""
	if positioning.visible and positioning.selected >= 0:
		pos_text = positioning.get_item_text(positioning.selected)
	
	# Try to lookup from API config map
	if data_type_variant.has_meta("config_map"):
		var config_map: Dictionary = data_type_variant.get_meta("config_map")
		var key: String = "%s|%s|%s" % [variant_text, frame_text, pos_text]
		if key in config_map:
			_selected_data_type_config = config_map[key]
			return
		else:
			# Config map lookup failed - this is a critical error
			push_error("PartSpawnCorticalAreaIOPU: Invalid data type combination '%s'. Available options:" % key)
			for k in config_map.keys():
				push_error("  - '%s' -> %d" % [k, config_map[k]])
			_selected_data_type_config = 0  # Invalid config - will fail at API
			return
	
	# No config map available - cannot proceed
	push_error("PartSpawnCorticalAreaIOPU: No config_map metadata available. Cannot determine data_type_config value.")
	_selected_data_type_config = 0  # Invalid config - will fail at API

func get_selected_data_type_config() -> int:
	"""Get the currently selected data type configuration value"""
	return _selected_data_type_config

func get_selected_data_type_configs_by_subunit() -> Dictionary:
	"""Get selected data_type_config values keyed by subunit index (int)."""
	return _selected_data_type_configs_by_subunit.duplicate()
