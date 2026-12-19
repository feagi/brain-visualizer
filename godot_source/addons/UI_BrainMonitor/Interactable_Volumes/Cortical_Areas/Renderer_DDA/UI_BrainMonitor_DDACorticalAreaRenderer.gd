extends UI_BrainMonitor_AbstractCorticalAreaRenderer
class_name UI_BrainMonitor_DDACorticalAreaRenderer
## Renders a cortical area using the DDA Shader on a Box Mesh. Makes use of textures instead of buffers which is slower, but is supported by WebGL

const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const PREFAB: PackedScene = preload("res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/CorticalArea_DDA_Body.tscn")
const WEBGL_DDA_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/WebGL_RayMarch.tres"
## Used instead of the SVO activation material while a feagi-core server streams activity as bits
const BIT_VISUALIZATION_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/BitVisualization_RayMarch.tres"
# Wireframe edge look per state (color, alpha, width in screen pixels). Line-specific; not the fill alphas.
const EDGE_IDLE_COLOR: Color = Color(0.45, 0.5, 0.6)
const EDGE_IDLE_ALPHA: float = 0.85
const EDGE_IDLE_WIDTH_PX: float = 1.25
const EDGE_IDLE_TINY_ALPHA: float = 0.9
const EDGE_IDLE_TINY_WIDTH_PX: float = 1.5
const EDGE_FAR_SMALL_WIDTH_PX: float = 2.5
const EDGE_HOVER_COLOR: Color = Color.AQUA
const EDGE_HOVER_ALPHA: float = 0.95
const EDGE_HOVER_WIDTH_PX: float = 1.75
const EDGE_SELECTED_COLOR: Color = Color.ALICE_BLUE
const EDGE_SELECTED_ALPHA: float = 0.95
const EDGE_SELECTED_WIDTH_PX: float = 2.0
const EDGE_BOTH_COLOR: Color = Color.WHITE_SMOKE
const EDGE_BOTH_ALPHA: float = 1.0
const EDGE_BOTH_WIDTH_PX: float = 2.5
const FRIENDLY_NAME_LABEL_MAX_CHARS_PER_LINE: int = 18
const FRIENDLY_NAME_LABEL_SMOOTH_SPEED: float = 10.0
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_MIN: float = 2.75
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_MAX: float = 4.5
const FRIENDLY_NAME_LABEL_BOTTOM_GAP_SCALE: float = 0.18

# TODO right now, particularly for selection, we recreate the SVO tree entirely every time a single node is added / removed. This is slow, and we should be adding / removing SVO nodes instead

var _static_body: StaticBody3D
## The material in use, either [member _svo_activation_mat] or [member _bit_activation_mat]
var _DDA_mat: ShaderMaterial
## Draws activity from per area SVOs (legacy FEAGI)
var _svo_activation_mat: ShaderMaterial
## Draws activity from the brain wide bits a feagi-core server streams. Made on first use
var _bit_activation_mat: ShaderMaterial = null
var _cortical_ID: StringName
var _friendly_name_label: Label3D

var _activation_image_dimensions: Vector2i = Vector2i(-1,-1) # ensures the first run will not have matching dimensions
var _activation_image: Image
var _activation_image_texture: ImageTexture
var _highlight_SVO: SVOTree
var _highlight_image: Image
var _highlight_image_texture: ImageTexture
var _selection_SVO: SVOTree
var _selection_image: Image
var _selection_image_texture: ImageTexture
var _is_hovered_over: bool
var _is_selected: bool
## When true, apply hover-style outline so small cortical areas remain visible at camera distance.
var _far_small_area_boost: bool = false
## When true, keep a subtle idle outline for tiny cortical areas (for example 1x1x1) at any distance.
var _idle_tiny_area_outline: bool = false
var _visualization_settings: VisualizationSettings = null
## Set at dimension change: true when x or y is small enough for the far-distance outline boost. Constant between resizes.
var _far_small_dims_candidate: bool = false
var _far_small_distance_sq: float = INF
var _last_label_outside_dir_xz: Vector2 = Vector2(0.0, 1.0)
var _friendly_name_label_target_position: Vector3 = Vector3.ZERO
var _has_friendly_name_label_target_position: bool = false
## True while the 3D scene layout sets this name's world position (UI_BrainMonitor_CorticalArea.set_name_layout_target).
## The renderer then neither lerps nor applies its own rule; it only keeps its own target current.
var name_layout_owned: bool = false

func setup(area: AbstractCorticalArea) -> void:
	if ResourceLoader.exists("res://BrainVisualizer/Configs/visualization_settings.tres"):
		_visualization_settings = load("res://BrainVisualizer/Configs/visualization_settings.tres")
	else:
		_visualization_settings = VisualizationSettings.new()
	_static_body = PREFAB.instantiate()
	_cortical_ID = area.cortical_ID
	_svo_activation_mat = _new_dda_material()
	_DDA_mat = _svo_activation_mat
	
	(_static_body.get_node("MeshInstance3D") as MeshInstance3D).material_override = _DDA_mat
	
	add_child(_static_body)
	
	# Individual per-area plates are disabled; use region plates only.
	
	_friendly_name_label = SceneLabel3D.create(
		SceneLabel3D.ROLE.AREA_NAME,
		&"AreaNameLabel"
	)
	# Visibility (hover-only for every area, including invariant cores) is set by UI_BrainMonitor_CorticalArea.
	_friendly_name_label.visible = false
	add_child(_friendly_name_label)
	# No per-frame work here: the 3D scene drives camera-dependent updates through bv_refresh_for_camera().
	set_process(false)

	# Set initial properties
	_activation_image_texture = ImageTexture.new()
	_highlight_image_texture = ImageTexture.new()
	_selection_image_texture = ImageTexture.new()
	
	_position_FEAGI_space = area.coordinates_3D # such that when calling Update dimensions, the location is correct
	update_friendly_name(area.friendly_name)
	update_dimensions(area.dimensions_3D)
	# Initialize activation texture to empty so shader never samples unset texture (avoids out-of-region red)
	_clear_activation_texture()

	var bit_visualization := _get_bit_visualization()
	if bit_visualization != null:
		bit_visualization.visualization_context_changed.connect(_on_bit_visualization_context_changed)
		_on_bit_visualization_context_changed(bit_visualization.read_start_byte_indexes)

func update_friendly_name(new_name: String) -> void:
	_friendly_name_label.text = _wrap_friendly_name_text(new_name)
	_notify_layout_inputs_changed()

func _wrap_friendly_name_text(label_text: String) -> String:
	var normalized_text := label_text.strip_edges()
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

func update_position_with_new_FEAGI_coordinate(new_FEAGI_coordinate_position: Vector3i) -> void:
	super(new_FEAGI_coordinate_position)
	
	_static_body.position = _position_godot_space
	bv_update_friendly_name_label_position()


func update_dimensions(new_dimensions: Vector3i) -> void:
	super(new_dimensions)
	_static_body.scale = _dimensions
	_static_body.position = _position_godot_space # Update position stuff too since these are based in Godot space
	
	# CRITICAL FIX: Ensure _static_body remains visible after dimension updates
	# This prevents the area from disappearing when properties are updated
	if not _static_body.visible:
		_static_body.visible = true

	bv_update_friendly_name_label_position()

	_DDA_mat.set_shader_parameter("voxel_count_x", new_dimensions.x)
	_DDA_mat.set_shader_parameter("voxel_count_y", new_dimensions.y)
	_DDA_mat.set_shader_parameter("voxel_count_z", new_dimensions.z)
	var max_dim_size: int = max(new_dimensions.x, new_dimensions.y, new_dimensions.z)
	var calculated_depth: int = ceili(log(float(max_dim_size)) / log(2.0)) # since log is with base e, ln(a) / ln(2) = log_base_2(a)
	calculated_depth = maxi(calculated_depth, 1)
	_DDA_mat.set_shader_parameter("shared_SVO_depth", calculated_depth)

	_refresh_far_small_cache()
	_far_small_area_boost = _compute_far_small_area_boost()
	_idle_tiny_area_outline = _compute_idle_tiny_area_outline()
	_apply_outline_visual_state()

	# CRITICAL FIX: Recreate SVO trees with new dimensions
	_highlight_SVO = SVOTree.create_SVOTree(new_dimensions)
	_selection_SVO = SVOTree.create_SVOTree(new_dimensions)
	
	# CRITICAL FIX: Update shader texture parameters after recreating SVOs
	# Without this, the shader uses stale/invalid texture references causing rendering to fail
	if _highlight_image_texture != null:
		_DDA_mat.set_shader_parameter("highlight_SVO", _highlight_image_texture)
	if _selection_image_texture != null:
		_DDA_mat.set_shader_parameter("selection_SVO", _selection_image_texture)
	if _activation_image_texture != null:
		_DDA_mat.set_shader_parameter("activation_SVO", _activation_image_texture)

func update_visualization_data(visualization_data: PackedByteArray) -> void:
	# Expected format: [width:u16][height:u16][FORMAT_RF image data]. Legacy Type 10 from WebSocket
	# sends raw SVO bytes (bytes.slice(8)) with NO this header; treating those bytes as header+image
	# produces wrong dimensions and garbage texture -> shader draws faint red noise (out of order/scale).
	# Reject payloads that do not match exact size and sane dimensions.
	if visualization_data.size() < 4:
		_clear_activation_texture()
		return

	var retrieved_image_dimensions: Vector2i = Vector2i(visualization_data.decode_u16(0), visualization_data.decode_u16(2))

	# Validate dimensions (sanity: avoid garbage from raw SVO being interpreted as dimensions)
	if retrieved_image_dimensions.x <= 0 or retrieved_image_dimensions.y <= 0:
		_clear_activation_texture()
		return
	const MAX_SVO_TEXTURE_SIDE: int = 4096
	if retrieved_image_dimensions.x > MAX_SVO_TEXTURE_SIDE or retrieved_image_dimensions.y > MAX_SVO_TEXTURE_SIDE:
		_clear_activation_texture()
		return

	# Exact size match: 4-byte header + FORMAT_RF image (4 bytes per pixel). Raw SVO payloads
	# from legacy Type 10 will not match, so we avoid drawing garbage activation.
	var expected_image_data_size: int = retrieved_image_dimensions.x * retrieved_image_dimensions.y * 4
	var expected_total_size: int = 4 + expected_image_data_size
	if visualization_data.size() != expected_total_size:
		_clear_activation_texture()
		return

	# Always use create_from_data + set_image for atomic texture replacement to prevent flashing
	_activation_image = Image.create_from_data(retrieved_image_dimensions.x, retrieved_image_dimensions.y, false, Image.Format.FORMAT_RF, visualization_data.slice(4))
	_activation_image_texture.set_image(_activation_image)
	_activation_image_dimensions = retrieved_image_dimensions
	_DDA_mat.set_shader_parameter("activation_SVO", _activation_image_texture)

## The bit visualization of the zenoh transport, or null when networking is not set up
func _get_bit_visualization() -> FEAGIBitVisualization:
	if FeagiCore.network == null or FeagiCore.network.zenoh_transport == null:
		return null
	return FeagiCore.network.zenoh_transport.bit_visualization

## Uses the bit material while the server's visualization context is known, reading this area's
## bits from where the context says they start. Otherwise uses the SVO material
func _on_bit_visualization_context_changed(read_start_byte_indexes: Dictionary) -> void:
	var bit_visualization := _get_bit_visualization()
	var use_bits: bool = bit_visualization != null and bit_visualization.context_change_counter >= 0
	if use_bits and _bit_activation_mat == null:
		_bit_activation_mat = load(BIT_VISUALIZATION_MAT_PATH).duplicate()
		_bit_activation_mat.set_shader_parameter("feagi_bit_visualization_bytes", bit_visualization.texture)
	var material: ShaderMaterial = _bit_activation_mat if use_bits else _svo_activation_mat
	if use_bits:
		_bit_activation_mat.set_shader_parameter("read_start_byte_index", int(read_start_byte_indexes.get(_cortical_ID, -1)))
	if material == _DDA_mat:
		return
	_switch_material(material)

## Makes [param material] the one drawn, carrying over the parameters both materials share
func _switch_material(material: ShaderMaterial) -> void:
	for parameter in [&"voxel_count_x", &"voxel_count_y", &"voxel_count_z", &"shared_SVO_depth", &"highlight_SVO", &"selection_SVO"]:
		material.set_shader_parameter(parameter, _DDA_mat.get_shader_parameter(parameter))
	_DDA_mat = material
	(_static_body.get_node("MeshInstance3D") as MeshInstance3D).material_override = _DDA_mat
	_apply_outline_visual_state()

func _clear_activation_texture() -> void:
	# Set activation to empty SVO (no nodes) so shader does not draw spurious red. Avoids faint
	# out-of-order/out-of-scale red when legacy Type 10 sends raw SVO bytes instead of header+image.
	var empty_img := Image.create_from_data(1, 1, false, Image.Format.FORMAT_RF, PackedByteArray([0, 0, 0, 0]))
	_activation_image_texture.set_image(empty_img)
	_activation_image_dimensions = Vector2i(1, 1)
	_DDA_mat.set_shader_parameter("activation_SVO", _activation_image_texture)

func world_godot_position_to_neuron_coordinate(world_godot_position: Vector3) -> Vector3i:
	const EPSILON: float = 1e-6
	# Convert world position into the cortical volume's axis frame WITHOUT undoing scale.
	# This preserves 1 world-unit == 1 voxel spacing used by the static body scale.
	var d: Vector3 = world_godot_position - _static_body.global_position
	var bx: Vector3 = _static_body.global_transform.basis.x.normalized()
	var by: Vector3 = _static_body.global_transform.basis.y.normalized()
	var bz: Vector3 = _static_body.global_transform.basis.z.normalized()
	var along: Vector3 = Vector3(d.dot(bx), d.dot(by), d.dot(bz))
	along += _static_body.scale / 2.0
	var world_godot_position_floored: Vector3i = Vector3i(floori(along.x - EPSILON), floori(along.y - EPSILON), floori(along.z - EPSILON))
	world_godot_position_floored.z = _dimensions.z - world_godot_position_floored.z - EPSILON # flip
	world_godot_position_floored = Vector3(
		clampi(world_godot_position_floored.x, 0, _dimensions.x - 1),
		clampi(world_godot_position_floored.y, 0, _dimensions.y - 1),
		clampi(world_godot_position_floored.z, 0, _dimensions.z - 1)
		) # lots of floating point shenanigans here!
	return world_godot_position_floored

## World-space center of the voxel at the given FEAGI neuron coordinate (matches world_godot_position_to_neuron_coordinate).
func feagi_neuron_coordinate_to_world_center(feagi_coord: Vector3i) -> Vector3:
	if _static_body == null:
		return Vector3.ZERO
	if _dimensions.x <= 0 or _dimensions.y <= 0 or _dimensions.z <= 0:
		return Vector3.ZERO
	# Match world_godot_position_to_neuron_coordinate: clamp to volume so JSON/API drift cannot shoot lines away.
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

## Camera-dependent refresh, called by the 3D scene (not per frame): the far-small outline boost, and the name
## target when the layout does not own the label. [param cam_position] is the camera's world position and
## [param _viewport_size] its viewport, so a second camera can refresh the same renderer later.
## Returns true while the label still has to lerp toward its target ([method bv_step_label_lerp]).
func bv_refresh_for_camera(cam_position: Vector3, _viewport_size: Vector2) -> bool:
	if _static_body == null:
		return false
	var next_boost: bool = _far_small_dims_candidate and cam_position.distance_squared_to(_static_body.global_position) >= _far_small_distance_sq
	if next_boost != _far_small_area_boost:
		_far_small_area_boost = next_boost
		_apply_outline_visual_state()
	if name_layout_owned or _friendly_name_label == null:
		return false
	var had_target := _has_friendly_name_label_target_position
	if not _update_friendly_name_label_target_position_for(cam_position):
		return false
	if not had_target:
		_friendly_name_label.position = _friendly_name_label_target_position
		return false
	return not _friendly_name_label.position.is_equal_approx(_friendly_name_label_target_position)


## True when the scene's camera pass has something to do for this renderer: the outline boost can change with distance
## (small areas only), or a visible name is not owned by the layout and follows the renderer rule.
func bv_camera_work_needed() -> bool:
	if _far_small_dims_candidate:
		return true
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


## A new loaded-once material template; each area gets its own copy because the voxel counts, depth and edge uniforms are per area.
static var _dda_material_template: ShaderMaterial = null

static func _new_dda_material() -> ShaderMaterial:
	if _dda_material_template == null:
		_dda_material_template = load(WEBGL_DDA_MAT_PATH) as ShaderMaterial
	return _dda_material_template.duplicate() as ShaderMaterial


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
	var bottom_gap: float = clampf(
		half_y * FRIENDLY_NAME_LABEL_BOTTOM_GAP_SCALE,
		FRIENDLY_NAME_LABEL_BOTTOM_GAP_MIN,
		FRIENDLY_NAME_LABEL_BOTTOM_GAP_MAX
	)
	var y_offset: float = -(half_y + bottom_gap)
	var edge_margin: float = maxf(0.75, minf(_static_body.scale.x, _static_body.scale.z) * 0.15)
	# Renderer base class extends Node (not Node3D), so compute camera relation in StaticBody3D space.
	var cam_in_body_local: Vector3 = _static_body.to_local(cam_global_position)
	var cam_dir_xz := Vector2(cam_in_body_local.x, cam_in_body_local.z)
	if cam_dir_xz.length_squared() > 0.0001:
		_last_label_outside_dir_xz = cam_dir_xz.normalized()

	var dir_xz: Vector2 = _last_label_outside_dir_xz
	var half_x: float = absf(_static_body.scale.x) * 0.5
	var half_z: float = absf(_static_body.scale.z) * 0.5
	# Support distance to rectangle boundary along direction (continuous, no axis snapping).
	var edge_distance: float = absf(dir_xz.x) * half_x + absf(dir_xz.y) * half_z
	var center_x: float = _static_body.position.x
	var center_z: float = _static_body.position.z
	var label_x: float = center_x + dir_xz.x * (edge_distance + edge_margin)
	var label_z: float = center_z + dir_xz.y * (edge_distance + edge_margin)
	_friendly_name_label_target_position = Vector3(label_x, _static_body.position.y + y_offset, label_z)
	_has_friendly_name_label_target_position = true
	return true
	
func set_cortical_area_mouse_over_highlighting(is_highlighted: bool) -> void:
	_is_hovered_over = is_highlighted
	_apply_outline_visual_state()

func set_cortical_area_selection(is_selected: bool) -> void:
	_is_selected = is_selected
	_apply_outline_visual_state()

func set_highlighted_neurons(neuron_coordinates: Array[Vector3i]) -> void:
	# This only gets called if something changes. For now lets just rebuild the SVO each time
	_highlight_SVO.reset_tree()
	for neuron_coordinate in neuron_coordinates:
		# since We give the neuron coordinate in FEAGI space, but DDA renders in godot space, we need to convert this but flipping the Z axis
		neuron_coordinate.z = _dimensions.z - neuron_coordinate.z - 1
		_highlight_SVO.add_node(neuron_coordinate)
	_highlight_image_texture.set_image(_highlight_SVO.export_as_shader_image())
	_DDA_mat.set_shader_parameter("highlight_SVO", _highlight_image_texture)

func set_neuron_selections(neuron_coordinates: Array[Vector3i]) -> void:
	_selection_SVO.reset_tree()
	for neuron_coordinate in neuron_coordinates:
		# since We give the neuron coordinate in FEAGI space, but DDA renders in godot space, we need to convert this but flipping the Z axis
		neuron_coordinate.z = _dimensions.z - neuron_coordinate.z - 1
		_selection_SVO.add_node(neuron_coordinate)
	_selection_image_texture.set_image(_selection_SVO.export_as_shader_image())
	_DDA_mat.set_shader_parameter("selection_SVO", _selection_image_texture)


## Dimension-only part of the far-small boost: the threshold test is x or y at or below the small size, and a distance.
func _refresh_far_small_cache() -> void:
	if _visualization_settings == null:
		_far_small_dims_candidate = false
		_far_small_distance_sq = INF
		return
	var t: int = _visualization_settings.small_cortical_dimension_threshold
	_far_small_dims_candidate = _dimensions.x <= t or _dimensions.y <= t
	var far: float = _visualization_settings.camera_distance_far_threshold
	_far_small_distance_sq = far * far


func _compute_far_small_area_boost() -> bool:
	if _visualization_settings == null or not is_inside_tree():
		return false
	var viewport := get_viewport()
	if viewport == null:
		return false
	var cam := viewport.get_camera_3d()
	if cam == null:
		return false
	var dist: float = cam.global_position.distance_to(_static_body.global_position)
	return _visualization_settings.should_apply_far_distance_highlight_for_dimensions(_dimensions, dist)

func _compute_idle_tiny_area_outline() -> bool:
	if _visualization_settings == null:
		return false
	return _visualization_settings.should_apply_idle_tiny_area_outline(_dimensions)

func _apply_outline_visual_state() -> void:
	# Priority: hover+selected > hover > selected > far-small boost > idle-tiny > idle
	var color: Color = EDGE_IDLE_COLOR
	var alpha: float = EDGE_IDLE_ALPHA
	var width_px: float = EDGE_IDLE_WIDTH_PX
	if _is_hovered_over and _is_selected:
		color = EDGE_BOTH_COLOR
		alpha = EDGE_BOTH_ALPHA
		width_px = EDGE_BOTH_WIDTH_PX
	elif _is_hovered_over:
		color = EDGE_HOVER_COLOR
		alpha = EDGE_HOVER_ALPHA
		width_px = EDGE_HOVER_WIDTH_PX
	elif _is_selected:
		color = EDGE_SELECTED_COLOR
		alpha = EDGE_SELECTED_ALPHA
		width_px = EDGE_SELECTED_WIDTH_PX
	elif _far_small_area_boost:
		width_px = EDGE_FAR_SMALL_WIDTH_PX
	elif _idle_tiny_area_outline:
		alpha = EDGE_IDLE_TINY_ALPHA
		width_px = EDGE_IDLE_TINY_WIDTH_PX
	_DDA_mat.set_shader_parameter("edge_color", Vector4(color.r, color.g, color.b, alpha))
	_DDA_mat.set_shader_parameter("edge_width_px", width_px)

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


# TODO other controls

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
