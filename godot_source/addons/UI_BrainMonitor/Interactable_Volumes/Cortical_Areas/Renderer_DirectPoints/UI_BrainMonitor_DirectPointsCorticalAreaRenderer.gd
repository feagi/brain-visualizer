@tool
extends UI_BrainMonitor_AbstractCorticalAreaRenderer
class_name UI_BrainMonitor_DirectPointsCorticalAreaRenderer
## The pickable body, name, outline and special shapes (blocks with a symbol, classifiers) of a cortical area. Its firing
## neurons are drawn by the scene's [UI_BrainMonitor_FiringField], at the place its [UI_BrainMonitor_FiringAnchor] marks.

const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const VolumeBodyLib = preload("res://addons/UI_BrainMonitor/Interactable_Volumes/UI_BrainMonitor_VolumeBody.gd")
const SpecialArea = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SpecialArea.gd")
const OUTLINE_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/BadMeshOutlineMat.tres"
const CLASSIFIER_STAMP_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DirectPoints/ClassifierStampMaterial.tres"
const FRIENDLY_NAME_LABEL_MAX_CHARS_PER_LINE: int = 18
const FRIENDLY_NAME_LABEL_SMOOTH_SPEED: float = 10.0
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_MIN: float = 2.75
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_MAX: float = 4.5
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_SCALE: float = 0.18

## Half the width of a core area's block, for the place of its name.
const BLOCK_HALF_EXTENT: float = SpecialArea.BLOCK_SIZE * 0.5
## Seconds to light up when firing starts and to fade once it stops.
const LIGHT_UP_SEC: float = 0.08
const FADE_OUT_SEC: float = 0.3

# Rendering components
var _static_body: StaticBody3D
var _firing_anchor: UI_BrainMonitor_FiringAnchor = null # null for areas that react to firing with their own shape
var _outline_mesh_instance: MeshInstance3D
var _outline_mat: ShaderMaterial
var _friendly_name_label: Label3D

# Cortical area properties
var _cortical_area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE
var _cortical_area_id: String
var _cortical_area: AbstractCorticalArea = null  # Reference to area for accessing visualization_voxel_granularity

# State tracking
var _is_hovered_over: bool = false
var _is_selected: bool = false
var _last_label_outside_dir_xz: Vector2 = Vector2(0.0, 1.0)
var _friendly_name_label_target_position: Vector3 = Vector3.ZERO
var _has_friendly_name_label_target_position: bool = false
## True while the 3D scene layout sets this name's world position (UI_BrainMonitor_CorticalArea.set_name_layout_target).
## The renderer then neither lerps nor applies its own rule; it only keeps its own target current.
var name_layout_owned: bool = false
## Label footprint rule, decided once at setup from the area id (it never changes): 0 plain, 1 a block with a symbol.
const LABEL_MODE_PLAIN: int = 0
const LABEL_MODE_BLOCK: int = 1
var _label_mode: int = LABEL_MODE_PLAIN

# Highlight and selection tracking
var _highlighted_neurons: Array[Vector3i] = []
var _selected_neurons: Array[Vector3i] = []

# Ends the firing animation of areas that react to firing with their own shape
var _visibility_timer: Timer

## Material of an area that shows firing with its own shape. Null for a box of neurons.
var _special_material: ShaderMaterial = null
var _activity_tween: Tween
var _is_active: bool = false
var _memory_half: float = MEMORY_DEFAULT_SIZE * 0.5
var _is_classifier_stamp: bool = false
var _symbol: SpecialArea.SYMBOL = SpecialArea.SYMBOL.NONE

const MEMORY_DEFAULT_SIZE: float = 3.0


func _apply_stamp_class_count(class_count: int) -> void:
	if _is_classifier_stamp and _special_material != null:
		_special_material.set_shader_parameter("class_count", float(maxi(class_count, 1)))


func _is_memory_block() -> bool:
	return _cortical_area_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and not _is_classifier_stamp


## Half the size of what is drawn for this area, seen from the area's own place. Zero for a box of neurons.
func special_half_size() -> Vector3:
	if _symbol != SpecialArea.SYMBOL.NONE:
		return Vector3(BLOCK_HALF_EXTENT, SpecialArea.BLOCK_Y + BLOCK_HALF_EXTENT, BLOCK_HALF_EXTENT)
	return Vector3.ONE * _memory_half if _is_memory_block() else Vector3.ZERO


func setup(area: AbstractCorticalArea) -> void:
	if area != null and area.is_classifier_class_memory():
		return
	# Store cortical area properties for later use
	_cortical_area_type = area.cortical_type
	_cortical_area_id = area.cortical_ID
	_symbol = SpecialArea.symbol_of(area)
	if _symbol != SpecialArea.SYMBOL.NONE:
		_label_mode = LABEL_MODE_BLOCK
	_cortical_area = area  # Store reference for accessing visualization_voxel_granularity
	_is_classifier_stamp = area.is_classifier_sample_memory()
	
	# Create static body for collision detection
	_static_body = VolumeBodyLib.new()
	_static_body.name = "DirectPointsBody"
	add_child(_static_body)
	
	# Create collision shape for the cortical area volume
	var collision_shape = CollisionShape3D.new()
	collision_shape.shape = BoxShape3D.new()
	_size_block_collision(collision_shape)
	_static_body.add_child(collision_shape)
	
	if not bv_reacts_to_firing():
		_firing_anchor = UI_BrainMonitor_FiringAnchor.new()
		_static_body.add_child(_firing_anchor)
	
	# Create outline mesh for cortical area hover/selection
	_outline_mesh_instance = MeshInstance3D.new()
	_outline_mesh_instance.name = "CorticalAreaOutline"
	# Outline inherits scale from _static_body; avoid double-scaling here.
	_outline_mesh_instance.scale = Vector3.ONE
	
	# Use different meshes based on cortical area type/ID
	if _is_classifier_stamp:
		_outline_mesh_instance.mesh = BoxMesh.new()
		_special_material = load(CLASSIFIER_STAMP_MAT_PATH).duplicate() as ShaderMaterial
		SpecialArea.style_material(_special_material)
		_apply_stamp_class_count(_classifier_stamp_depth())
	elif _is_memory_block():
		_outline_mesh_instance.mesh = BoxMesh.new()
		_special_material = SpecialArea.make_block_material(SpecialArea.SYMBOL.MEMORY)
		_show_memory(MEMORY_DEFAULT_SIZE)
	elif _symbol != SpecialArea.SYMBOL.NONE:
		_outline_mesh_instance.mesh = BoxMesh.new()
		_outline_mesh_instance.position.y = SpecialArea.BLOCK_Y
		_outline_mesh_instance.scale = Vector3.ONE * SpecialArea.BLOCK_SIZE
		_special_material = SpecialArea.make_block_material(_symbol)
	else:
		# Use standard outline material for other cortical areas
		_outline_mesh_instance.mesh = BoxMesh.new()
		_outline_mat = load(OUTLINE_MAT_PATH).duplicate()
		_outline_mesh_instance.material_override = _outline_mat
	if _special_material != null:
		_outline_mesh_instance.material_override = _special_material
		_outline_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outline_mesh_instance.visible = _special_material != null
	
	_static_body.add_child(_outline_mesh_instance)
	
	# Individual per-area plates are disabled; use region plates only.
	
	_friendly_name_label = SceneLabel3D.create(
		SceneLabel3D.ROLE.AREA_NAME,
		&"AreaNameLabel"
	)
	# Initial guess; UI_BrainMonitor_CorticalArea keeps every title, including cores, hidden until hover.
	_friendly_name_label.visible = false
	# Parent to this renderer (same as power/memory) so bv_update_friendly_name_label_position()
	# uses one coordinate space for all special areas (label below footprint, camera-aware XZ).
	add_child(_friendly_name_label)
	# No per-frame work here: the 3D scene drives camera-dependent updates through bv_refresh_for_camera().
	set_process(false)

	# Set initial properties
	_position_FEAGI_space = area.coordinates_3D
	update_friendly_name(area.friendly_name)
	update_dimensions(area.dimensions_3D)
	
	# Connect to memory area stats updates for dynamic sizing
	if _is_classifier_stamp:
		FeagiCore.feagi_local_cache.memory_area_stats_updated.connect(_on_memory_area_stats_updated)
		_apply_stamp_class_count(_classifier_stamp_depth())
		_refresh_classifier_stamp_size()
	elif area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		FeagiCore.feagi_local_cache.memory_area_stats_updated.connect(_on_memory_area_stats_updated)
		
		# Apply initial sizing if stats are already available
		if FeagiCore.feagi_local_cache.memory_area_stats.has(_cortical_area_id):
			var area_stats = FeagiCore.feagi_local_cache.memory_area_stats[_cortical_area_id]
			if area_stats.has("neuron_count"):
				var neuron_count = int(area_stats["neuron_count"])
				_update_memory_size(neuron_count)
	
	# Setup visibility timer for neuron firing timeout
	_visibility_timer = Timer.new()
	_visibility_timer.name = "NeuronVisibilityTimer"
	_visibility_timer.one_shot = true
	_visibility_timer.timeout.connect(_on_visibility_timeout)
	add_child(_visibility_timer)

	area.BV_register_renderer(self)

func update_friendly_name(new_name: String) -> void:
	_friendly_name_label.text = _wrap_friendly_name_text(new_name)
	_notify_layout_inputs_changed()

func _wrap_friendly_name_text(label_text: String) -> String:
	var normalized_text := SceneLabel3D.short_name(label_text)
	if normalized_text.is_empty():
		return ""
	var wrapped_lines := PackedStringArray()
	for raw_line in normalized_text.split("\n"):
		var words := raw_line.split(" ", false)
		if words.is_empty():
			wrapped_lines.append("")
			continue
		var current_line: String = words[0]
		for i in range(1, words.size()):
			var word: String = words[i]
			var candidate_line := "%s %s" % [current_line, word]
			if candidate_line.length() <= FRIENDLY_NAME_LABEL_MAX_CHARS_PER_LINE:
				current_line = candidate_line
			else:
				wrapped_lines.append(current_line)
				current_line = word
		wrapped_lines.append(current_line)
	return "\n".join(wrapped_lines)

func _size_block_collision(collision_shape: CollisionShape3D) -> void:
	if _is_memory_block():
		(collision_shape.shape as BoxShape3D).size = Vector3.ONE * _memory_half * 2.0
		return
	var is_block: bool = _symbol != SpecialArea.SYMBOL.NONE
	(collision_shape.shape as BoxShape3D).size = Vector3.ONE * (SpecialArea.BLOCK_SIZE if is_block else 1.0)
	collision_shape.position = Vector3(0.0, SpecialArea.BLOCK_Y if is_block else 0.0, 0.0)


func update_position_with_new_FEAGI_coordinate(new_FEAGI_coordinate_position: Vector3i) -> void:
	super(new_FEAGI_coordinate_position)
	_static_body.position = _position_godot_space
	
	bv_update_friendly_name_label_position()

func update_dimensions(new_dimensions: Vector3i) -> void:
	# Memory areas are conceptually 1x1x1 (all activity maps to (0,0,0)).
	# Classifier stamp keeps a visual size from stored memory neurons x temporal depth.
	if _is_classifier_stamp:
		new_dimensions = _classifier_stamp_visual_dimensions()
	elif _cortical_area_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		new_dimensions = Vector3i.ONE
	super(new_dimensions)
	if _is_classifier_stamp:
		_apply_stamp_class_count(_classifier_stamp_depth())

	# Update static body scale and position
	_static_body.scale = _dimensions
	_static_body.position = _position_godot_space
	bv_refresh_firing_anchor()
	
	# CRITICAL FIX: Ensure _static_body remains visible after dimension updates
	# This prevents the area from disappearing when properties are updated
	if not _static_body.visible:
		_static_body.visible = true

	# Update collision shape size (but preserve custom sizes for special areas)
	var collision_shape = _static_body.get_child(0) as CollisionShape3D
	if collision_shape and collision_shape.shape is BoxShape3D:
		_size_block_collision(collision_shape)
	
	bv_update_friendly_name_label_position()
	
	# Update outline material scaling (only for non-memory areas that use shader materials)
	if _outline_mat != null:
		_outline_mat.set_shader_parameter("thickness_scaling", Vector3(1.0, 1.0, 1.0) / _static_body.scale)
	
	# print("DirectPoints voxel renderer dimensions updated: ", new_dimensions)  # Suppressed - called too frequently

## Camera-dependent refresh, called by the 3D scene (not per frame): the name target when the layout does not own the
## label. [param cam_position] is the camera's world position and [param _viewport_size] its viewport.
## Returns true while the label still has to lerp toward its target ([method bv_step_label_lerp]).
func bv_refresh_for_camera(cam_position: Vector3, _viewport_size: Vector2) -> bool:
	if name_layout_owned or _friendly_name_label == null:
		return false
	var had_target := _has_friendly_name_label_target_position
	if not _update_friendly_name_label_target_position_for(cam_position):
		return false
	if not had_target:
		_friendly_name_label.position = _friendly_name_label_target_position
		return false
	return not _friendly_name_label.position.is_equal_approx(_friendly_name_label_target_position)


## True when the scene's camera pass has something to do for this renderer: a visible name that the layout does not own.
func bv_camera_work_needed() -> bool:
	return not name_layout_owned and _friendly_name_label != null and _friendly_name_label.visible


## One smoothing step of the label toward its target. Returns true while it still has distance to cover.
func bv_step_label_lerp(delta: float) -> bool:
	if name_layout_owned or _friendly_name_label == null or not _has_friendly_name_label_target_position:
		return false
	var alpha: float = clampf(1.0 - exp(-FRIENDLY_NAME_LABEL_SMOOTH_SPEED * delta), 0.0, 1.0)
	_friendly_name_label.position = _friendly_name_label.position.lerp(_friendly_name_label_target_position, alpha)
	if _friendly_name_label.position.is_equal_approx(_friendly_name_label_target_position):
		_friendly_name_label.position = _friendly_name_label_target_position
		return false
	return true


## Called by the body when its transform changed (any writer). Tells the cortical area's scene its layout inputs moved.
func bv_body_transform_changed() -> void:
	_notify_layout_inputs_changed()


func _notify_layout_inputs_changed() -> void:
	var viz: UI_BrainMonitor_CorticalArea = get_parent_BM_abstraction()
	if viz != null:
		viz.notify_layout_inputs_changed()


## Keeps the friendly-name label below the cortical area and continuously outside the area footprint.
## Target position tracks camera movement; the scene smooths it through bv_step_label_lerp().
func bv_update_friendly_name_label_position() -> void:
	var had_target := _has_friendly_name_label_target_position
	if not _update_friendly_name_label_target_position():
		return
	_notify_layout_inputs_changed()
	if name_layout_owned:
		return
	if not had_target:
		_friendly_name_label.position = _friendly_name_label_target_position

## World/local Y of the area-name label center for a volume whose mesh center is at [param volume_center_y].
static func friendly_name_label_center_y_from_volume_center(volume_center_y: float, half_extent_y: float) -> float:
	var bottom_gap: float = clampf(
		half_extent_y * FRIENDLY_NAME_LABEL_BOTTOM_GAP_SCALE,
		FRIENDLY_NAME_LABEL_BOTTOM_GAP_MIN,
		FRIENDLY_NAME_LABEL_BOTTOM_GAP_MAX
	)
	return volume_center_y - (half_extent_y + bottom_gap)


## Label target (renderer parent space) for a volume: below its bottom, out toward the camera side by [param outside_dir_xz].
## Shared with the render harness so tests use the live placement rule.
static func friendly_name_label_target(body_position: Vector3, half_extent: Vector3, min_xz_scale: float, outside_dir_xz: Vector2) -> Vector3:
	var label_center_y: float = friendly_name_label_center_y_from_volume_center(body_position.y, half_extent.y)
	var y_offset: float = label_center_y - body_position.y
	var edge_margin: float = maxf(0.75, min_xz_scale * 0.15)
	var edge_distance: float = absf(outside_dir_xz.x) * half_extent.x + absf(outside_dir_xz.y) * half_extent.z
	return Vector3(
		body_position.x + outside_dir_xz.x * (edge_distance + edge_margin),
		body_position.y + y_offset,
		body_position.z + outside_dir_xz.y * (edge_distance + edge_margin)
	)


func _update_friendly_name_label_target_position() -> bool:
	if _static_body == null or _friendly_name_label == null:
		return false
	var viewport := get_viewport()
	if viewport == null:
		return false
	var cam := viewport.get_camera_3d()
	if cam == null:
		return false
	return _update_friendly_name_label_target_position_for(cam.global_position)


func _update_friendly_name_label_target_position_for(cam_global_position: Vector3) -> bool:
	if _static_body == null or _friendly_name_label == null:
		return false
	var half_y: float = absf(_static_body.scale.y) * 0.5
	var half_x: float = absf(_static_body.scale.x) * 0.5
	var half_z: float = absf(_static_body.scale.z) * 0.5
	if _label_mode == LABEL_MODE_BLOCK:
		half_x = maxf(half_x, BLOCK_HALF_EXTENT * absf(_static_body.scale.x))
		half_z = maxf(half_z, BLOCK_HALF_EXTENT * absf(_static_body.scale.z))
	# Renderer base class extends Node (not Node3D), so compute camera relation in StaticBody3D space.
	var cam_in_body_local: Vector3 = _static_body.to_local(cam_global_position)
	var cam_dir_xz := Vector2(cam_in_body_local.x, cam_in_body_local.z)
	if cam_dir_xz.length_squared() > 0.0001:
		_last_label_outside_dir_xz = cam_dir_xz.normalized()
	_friendly_name_label_target_position = friendly_name_label_target(_static_body.position, Vector3(half_x, half_y, half_z), minf(_static_body.scale.x, _static_body.scale.z), _last_label_outside_dir_xz)
	_has_friendly_name_label_target_position = true
	return true

func update_visualization_data(_visualization_data: PackedByteArray) -> void:
	pass # legacy SVO data: firing is drawn by the scene's firing field

## Core and memory areas and the classifier stamp show firing with their own shape instead of voxels.
func bv_reacts_to_firing() -> bool:
	return _is_classifier_stamp or _symbol != SpecialArea.SYMBOL.NONE \
		or _cortical_area_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY


## This area fired in the newest burst: start or prolong its animation.
func bv_notify_firing(_neuron_count: int) -> void:
	_set_active(true)
	_start_visibility_timer()


func _set_active(active: bool) -> void:
	if active == _is_active or _special_material == null:
		return
	_is_active = active
	if _activity_tween != null and _activity_tween.is_valid():
		_activity_tween.kill()
	var from: float = _special_material.get_shader_parameter("activity") if _special_material.get_shader_parameter("activity") != null else 0.0
	_activity_tween = create_tween()
	_activity_tween.tween_method(_set_activity, from, 1.0 if active else 0.0, LIGHT_UP_SEC if active else FADE_OUT_SEC)


func _set_activity(amount: float) -> void:
	_special_material.set_shader_parameter("activity", amount)


## Tell the scene where to draw this area's firing. Call after a change of size or voxel granularity.
func bv_refresh_firing_anchor() -> void:
	if _firing_anchor != null and _cortical_area != null:
		_firing_anchor.configure(_cortical_area_id, Vector3i(_dimensions), _cortical_area.visualization_voxel_granularity)

## Keep the firing look until the next burst is clearly late, and never shorter than a few screen frames. This matches the
## firing store, so special areas do not blink at fast burst rates either.
func _start_visibility_timer() -> void:
	_visibility_timer.start(maxf(FeagiCore.delay_between_bursts, 0.0) * 1.5 + 0.05)

func _on_visibility_timeout() -> void:
	_set_active(false)


func world_godot_position_to_neuron_coordinate(world_godot_position: Vector3) -> Vector3i:
	"""Convert world position to neuron coordinate"""
	const EPSILON: float = 1e-6
	# Convert world position into the cortical volume's axis frame WITHOUT undoing scale.
	# This preserves 1 world-unit == 1 voxel spacing used by the static body scale.
	var d: Vector3 = world_godot_position - _static_body.global_position
	var bx: Vector3 = _static_body.global_transform.basis.x.normalized()
	var by: Vector3 = _static_body.global_transform.basis.y.normalized()
	var bz: Vector3 = _static_body.global_transform.basis.z.normalized()
	var along: Vector3 = Vector3(d.dot(bx), d.dot(by), d.dot(bz))
	along += _static_body.scale / 2.0
	
	var neuron_coord = Vector3i(
		floori(along.x - EPSILON),
		floori(along.y - EPSILON), 
		floori(along.z - EPSILON)
	)
	
	# Flip Z axis and clamp to dimensions
	neuron_coord.z = _dimensions.z - neuron_coord.z - 1
	neuron_coord = Vector3i(
		clampi(neuron_coord.x, 0, _dimensions.x - 1),
		clampi(neuron_coord.y, 0, _dimensions.y - 1),
		clampi(neuron_coord.z, 0, _dimensions.z - 1)
	)
	
	return neuron_coord

## World-space center of the voxel at the given FEAGI neuron coordinate (matches world_godot_position_to_neuron_coordinate).
func feagi_neuron_coordinate_to_world_center(feagi_coord: Vector3i) -> Vector3:
	if _static_body == null:
		return Vector3.ZERO
	if _dimensions.x <= 0 or _dimensions.y <= 0 or _dimensions.z <= 0:
		return Vector3.ZERO
	var nx := clampi(int(feagi_coord.x), 0, max(0, _dimensions.x - 1))
	var ny := clampi(int(feagi_coord.y), 0, max(0, _dimensions.y - 1))
	var nz := clampi(int(feagi_coord.z), 0, max(0, _dimensions.z - 1))
	var gz_internal := int(_dimensions.z) - nz - 1
	gz_internal = clampi(gz_internal, 0, max(0, _dimensions.z - 1))
	var local_scaled: Vector3 = Vector3(float(nx) + 0.5, float(ny) + 0.5, float(gz_internal) + 0.5) - (_static_body.scale * 0.5)
	var bx: Vector3 = _static_body.global_transform.basis.x.normalized()
	var by: Vector3 = _static_body.global_transform.basis.y.normalized()
	var bz: Vector3 = _static_body.global_transform.basis.z.normalized()
	return _static_body.global_position + (bx * local_scaled.x) + (by * local_scaled.y) + (bz * local_scaled.z)

func does_world_position_map_to_neuron_coordinate(world_position: Vector3) -> bool:
	"""Check if world position is within the cortical area bounds"""
	var d: Vector3 = world_position - _static_body.global_position
	var bx: Vector3 = _static_body.global_transform.basis.x.normalized()
	var by: Vector3 = _static_body.global_transform.basis.y.normalized()
	var bz: Vector3 = _static_body.global_transform.basis.z.normalized()
	var local_pos = Vector3(d.dot(bx), d.dot(by), d.dot(bz))
	var half_scale = _static_body.scale / 2
	
	return (local_pos.x >= -half_scale.x and local_pos.x <= half_scale.x and
			local_pos.y >= -half_scale.y and local_pos.y <= half_scale.y and
			local_pos.z >= -half_scale.z and local_pos.z <= half_scale.z)

func set_cortical_area_mouse_over_highlighting(is_highlighted: bool) -> void:
	_is_hovered_over = is_highlighted
	_update_cortical_area_outline()
	
func set_cortical_area_selection(is_selected: bool) -> void:
	_is_selected = is_selected
	_update_cortical_area_outline()

func set_highlighted_neurons(neuron_coordinates: Array[Vector3i]) -> void:
	_highlighted_neurons = neuron_coordinates.duplicate()
	_update_neuron_highlighting()

func set_neuron_selections(neuron_coordinates: Array[Vector3i]) -> void:
	_selected_neurons = neuron_coordinates.duplicate()
	_update_neuron_selection()

func clear_all_neuron_highlighting() -> void:
	_highlighted_neurons.clear()
	_update_neuron_highlighting()

func clear_all_neuron_selection() -> void:
	_selected_neurons.clear()
	_update_neuron_selection()

func _update_cortical_area_outline() -> void:
	"""Update the cortical area outline visibility and color"""
	# A box of neurons has its outline drawn by the DDA renderer.
	_outline_mesh_instance.visible = _special_material != null
	if _special_material != null:
		SpecialArea.set_outline(_special_material, _is_hovered_over, _is_selected)

func _update_neuron_highlighting() -> void:
	"""Update highlighting for specific neurons"""
	# TODO: Implement neuron-specific highlighting
	# For now, this would require modifying the MultiMesh instance colors
	# Could be implemented by tracking highlighted neurons and updating their colors
	pass

func _update_neuron_selection() -> void:
	"""Update selection for specific neurons"""
	# TODO: Implement neuron-specific selection
	# Similar to highlighting, would modify MultiMesh instance properties
	pass

func _classifier_stamp_memory_neuron_count() -> int:
	var total: int = 0
	var stats: Dictionary = {}
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		stats = FeagiCore.feagi_local_cache.memory_area_stats
		var owner: GenomeClassifier = FeagiCore.feagi_local_cache.get_classifier_owning_area(_cortical_area_id)
		if owner != null:
			for area_id in [owner.sample_memory_id, owner.class_memory_id]:
				if area_id != &"" and stats.has(area_id):
					var area_stats: Dictionary = stats[area_id]
					if area_stats.has("neuron_count"):
						total += int(area_stats["neuron_count"])
		elif stats.has(_cortical_area_id):
			var own_stats: Dictionary = stats[_cortical_area_id]
			if own_stats.has("neuron_count"):
				total = int(own_stats["neuron_count"])
	return maxi(total, 1)


func _classifier_stamp_depth() -> int:
	if _cortical_area != null:
		if _cortical_area.has_memory_parameters:
			var memory_depth: int = int(_cortical_area.memory_parameters.temporal_depth)
			if memory_depth > 0:
				return memory_depth
		var geometry_depth: int = _cortical_area.temporal_depth()
		if geometry_depth > 0:
			return geometry_depth
	return 1


func _classifier_stamp_visual_dimensions() -> Vector3i:
	return GenomeClassifier.stamp_visual_dimensions(
		_classifier_stamp_memory_neuron_count(),
		_classifier_stamp_depth()
	)


func _refresh_classifier_stamp_size() -> void:
	if not _is_classifier_stamp:
		return
	var size := _classifier_stamp_visual_dimensions()
	if size == _dimensions: # statistics arrive all the time. Redrawing would put the block back where it stood before its circuit moved
		_apply_stamp_class_count(_classifier_stamp_depth())
		return
	update_dimensions(size)


func _on_memory_area_stats_updated(stats: Dictionary) -> void:
	"""Handle memory area stats updates from health check"""
	if _is_classifier_stamp:
		_refresh_classifier_stamp_size()
		return
	if _cortical_area_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return
	
	# Check if this memory area has stats
	if _cortical_area_id not in stats:
		return
	
	var area_stats = stats[_cortical_area_id]
	if not area_stats.has("neuron_count"):
		return
	
	var neuron_count = int(area_stats["neuron_count"])
	
	# Update the size based on neuron count
	_update_memory_size(neuron_count)

func _update_memory_size(neuron_count: int) -> void:
	"""Update memory size based on neuron count"""
	if _cortical_area_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return
	if neuron_count <= 0:
		_apply_default_memory_size()
		return
	
	# The volume of the block is the number of memory neurons. The first few do not make it smaller than an empty one.
	var half_size: float = maxf(SpecialArea.memory_size(neuron_count), MEMORY_DEFAULT_SIZE) * 0.5

	# Guard against non-finite sizes to prevent invalid transforms.
	if not is_finite(half_size) or half_size < 0.0:
		_apply_default_memory_size()
		return
	
	
	_show_memory(half_size * 2.0)
	
	# If this memory area is positioned on a brain region plate, recalculate Y position
	# to keep its bottom above the plate surface as it grows
	if _is_on_brain_region_plate() and _static_body != null:
		# Constants from UI_BrainMonitor_BrainRegion3D
		const PLATE_HEIGHT: float = 1.0
		const AREA_ABOVE_PLATE_GAP: float = 3.0
		
		# Find the parent brain region to get plate position
		var brain_region_viz = _find_parent_brain_region()
		if brain_region_viz != null:
			# Get the plate node to find its actual global Y position
			var plate_node = _find_plate_node(brain_region_viz)
			if plate_node != null:
				# Plate top is at plate center Y + PLATE_HEIGHT / 2.0
				var plate_center_y = plate_node.global_position.y
				var plate_top_y = plate_center_y + PLATE_HEIGHT / 2.0
				
				# Areas should have their bottom at AREA_ABOVE_PLATE_GAP above the plate top
				# The center Y should be at: plate_top_y + AREA_ABOVE_PLATE_GAP + half_size
				var bottom_y = plate_top_y + AREA_ABOVE_PLATE_GAP
				var center_y = bottom_y + half_size
				if not is_finite(center_y):
					_apply_default_memory_size()
					return
				
				# Update the static body's global Y position to keep it afloat
				var current_pos = _static_body.global_position
				_static_body.global_position = Vector3(current_pos.x, center_y, current_pos.z)
				
				# Also update the friendly name label position
				if _friendly_name_label != null:
					var label_y_offset = -(half_size + 2.0)
					_friendly_name_label.global_position = Vector3(current_pos.x, center_y + label_y_offset, current_pos.z)

	if has_meta("_memory_size_invalid_logged"):
		remove_meta("_memory_size_invalid_logged")

func _apply_default_memory_size() -> void:
	# Default size used when stats are invalid or unavailable.
	if _cortical_area_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return
	if not has_meta("_memory_size_invalid_logged"):
		set_meta("_memory_size_invalid_logged", true)
		push_warning("Memory size invalid; using default size for %s." % _cortical_area_id)
	_show_memory(MEMORY_DEFAULT_SIZE)


## Draws the memory area at [param size], and makes it as easy to click as it is big.
func _show_memory(size: float) -> void:
	_memory_half = size * 0.5
	_outline_mesh_instance.scale = Vector3.ONE * size
	_size_block_collision(_static_body.get_child(0) as CollisionShape3D)

## Helper to find the parent brain region 3D visualization
func _find_parent_brain_region() -> UI_BrainMonitor_BrainRegion3D:
	var current := get_parent()
	while current != null:
		if current is UI_BrainMonitor_BrainRegion3D:
			return current as UI_BrainMonitor_BrainRegion3D
		current = current.get_parent()
	return null

## Helper to find the plate node (InputPlate or OutputPlate) for this area
func _find_plate_node(brain_region_viz: UI_BrainMonitor_BrainRegion3D) -> Node3D:
	# Check which container this area is in to determine which plate to use
	var container = get_parent()
	while container != null and container != brain_region_viz:
		if container.name == "InputAreas":
			return brain_region_viz.get_node_or_null("RegionAssembly/InputPlate") as Node3D
		elif container.name == "OutputAreas":
			return brain_region_viz.get_node_or_null("RegionAssembly/OutputPlate") as Node3D
		container = container.get_parent()
	
	# Fallback: try to find any plate
	return brain_region_viz.get_node_or_null("RegionAssembly/InputPlate") as Node3D

## Creates an individual plate under this cortical area if needed
func _create_individual_plate_if_needed(area: AbstractCorticalArea) -> void:
	# Individual per-area plates are disabled by design.
	return
	# 1) Skip if already on a brain region plate (avoid double plating)
	if _is_on_brain_region_plate():
		var existing_plate := _static_body.get_node_or_null("IndividualPlate")
		if existing_plate != null:
			existing_plate.queue_free()
		return

	# 2) Determine IO status from active brain regions in the scene
	var plate_type := _determine_plate_type(area)  # "input" | "output" | "none"
	if plate_type == "none":
		return

	# 3) Create plate with proper color and thickness (1.0) under the cortical area
	var plate_mesh := MeshInstance3D.new()
	plate_mesh.name = "IndividualPlate"

	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(area.dimensions_3D.x, 1.0, area.dimensions_3D.z)
	plate_mesh.mesh = box_mesh

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.flags_unshaded = true
	material.flags_transparent = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.flags_do_not_receive_shadows = true
	material.flags_disable_ambient_light = true

	match plate_type:
		"input":
			material.albedo_color = Color(1.0, 0.5, 0.0, 0.2)
		"output":
			material.albedo_color = Color(0.0, 0.4, 0.0, 0.2)

	plate_mesh.material_override = material
	plate_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate_mesh.position = Vector3(0.0, -0.5, 0.0)

	_static_body.add_child(plate_mesh)

## Checks if this cortical area is positioned on a brain region's I/O plate
func _is_on_brain_region_plate() -> bool:
	var current_parent := get_parent()
	while current_parent != null:
		if current_parent.name == "InputAreas" or current_parent.name == "OutputAreas":
			return true
		current_parent = current_parent.get_parent()
	return false

## Plate type comes from the plate container this volume sits in, never from the area id,
## so the two copies of a both-way area each take their own plate.
func _determine_plate_type(_area: AbstractCorticalArea) -> String:
	var current_parent := get_parent()
	while current_parent != null:
		match String(current_parent.name):
			"InputAreas":
				return "input"
			"OutputAreas":
				return "output"
		current_parent = current_parent.get_parent()
	return "none"

## Helper to find the brain monitor scene (accept true scene or BM_* container)
func _find_brain_monitor_scene() -> Node:
	var current := get_parent()
	while current != null:
		if current is UI_BrainMonitor_3DScene:
			return current
		if str(current.name).begins_with("BM_"):
			return current
		current = current.get_parent()
	return null

## Helper to recursively find all brain region 3D objects under a node
func _find_all_brain_regions_recursive(node: Node) -> Array[UI_BrainMonitor_BrainRegion3D]:
	var acc: Array[UI_BrainMonitor_BrainRegion3D] = []
	if node is UI_BrainMonitor_BrainRegion3D:
		acc.append(node as UI_BrainMonitor_BrainRegion3D)
	for child in node.get_children():
		acc.append_array(_find_all_brain_regions_recursive(child))
	return acc
