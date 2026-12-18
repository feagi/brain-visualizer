extends Node
class_name UI_BrainMonitor_CorticalArea
## Class for rendering cortical areas in the Brain monitor
# NOTE: We will leave adding, removing, or changing parent region to the Brain Monitor itself, since those interactions affect multiple objects

const SceneLabel3D = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameLabelVisibility = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelVisibility.gd")
const BoxSelectLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_BoxSelect.gd")
const MappingHoverHold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")
const MappingCurveRenderer = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")

var cortical_area: AbstractCorticalArea:
	get: return _representing_cortial_area

var renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer:
	get: return _dda_renderer

var is_volume_moused_over: bool:
	get: return _is_volume_moused_over

## True while a focus arrow is pointing at this area. The title stays up for that same time.
var focus_indicator_holds_title: bool:
	get: return _focus_title_holds > 0

## True while the screen layout has no free spot for this area's title. Set only by the 3D scene's label layout.
## The title is drawn when [method friendly_name_label_should_show] holds and this is false.
var layout_hidden: bool:
	get: return _layout_hidden

## True for the Outputs-plate copy of a both-way area. The Inputs-plate copy is the scene's primary copy.
## Both copies are full, live instances of the same area. Set before [method setup].
var is_output_twin: bool = false

var _representing_cortial_area: AbstractCorticalArea
var _dda_renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer  # For translucent voxel structure
var _directpoints_renderer: UI_BrainMonitor_AbstractCorticalAreaRenderer  # For individual neuron firing

var _is_volume_moused_over: bool
var _layout_hidden: bool = false
var _focus_title_holds: int = 0
var _hovered_neuron_coordinates: Array[Vector3i] = [] # wouldnt a dictionary be faster?
var _selected_neuron_coordinates: Array[Vector3i] = [] #TODO we should clear this and the hover on dimension changes!

# Neural connection visualization. Area-to-area lines are drawn by the scene's mapping curve renderer;
# this area only asks it to show or hide the lines that touch it.
var _are_connections_visible: bool = false
var _mapping_renderer_ref: WeakRef = null
var _pulse_tweens: Array[Tween] = []  # Pulse tweens of voxel synapse curves
## Shift is holding this area's mapping lines after the pointer left.
var _shift_pin_holds_connections: bool = false
const META_CURVE_ANCHOR := "curve_anchor_local"

# I/O direction indicator (magenta pulsing arrow above boundary areas)
var _io_direction_indicator: Node3D = null
var _io_direction_indicator_material: StandardMaterial3D = null
var _io_direction_indicator_mode: StringName = &"none" # "none" | "input" | "output" | "bidirectional"
var _io_direction_indicator_base_scale: Vector3 = Vector3.ONE
var _io_direction_indicator_label: Label3D = null
# One-shot diagnostic: if a plate-mounted area receives FEAGI position updates, signal wiring regressed.
var _plate_signal_drift_log_emitted: bool = false
# Per-instance deferred-call guards: prevent duplicate queue entries during bulk cortical area creation.
var _io_indicator_refresh_pending: bool = false
var _friendly_name_refresh_pending: bool = false
# Caps the scale-compensation retry loop so a persistently-zero parent scale cannot
# keep this area's deferred slot permanently occupied in the CallQueue.
var _io_indicator_scale_retries: int = 0

# Tunables for arrow look/feel
const IO_ARROW_COLOR: Color = Color(0.827, 0.706, 0.196, 0.85)  # Mustard yellow, semi-transparent
const IO_ARROW_EMISSION_COLOR: Color = Color(0.827, 0.706, 0.196, 1.0)
const IO_ARROW_PULSE_PERIOD_MS: float = 3000.0
const IO_ARROW_ALPHA_MIN: float = 0.15
const IO_ARROW_ALPHA_MAX: float = 0.75
const IO_ARROW_EMISSION_MIN: float = 1.2
const IO_ARROW_EMISSION_MAX: float = 3.2
const IO_ARROW_SIZE_MULTIPLIER: float = 3.0
const IO_ARROW_SIZE_MIN_RADIUS: float = 0.07
const IO_ARROW_SIZE_MAX_RADIUS: float = 0.22
const IO_ARROW_SIZE_MIN_SHAFT_H: float = 0.18
const IO_ARROW_SIZE_MAX_SHAFT_H: float = 0.85
const IO_ARROW_SIZE_MIN_HEAD_H: float = 0.12
const IO_ARROW_SIZE_MAX_HEAD_H: float = 0.55
const IO_ARROW_SHAFT_RADIUS_MULTIPLIER: float = 0.50
const IO_ARROW_LABEL_Y_GAP_MULT: float = 0.65  # Extra spacing above arrow head(s), in head-height units
const IO_ARROW_MIN_PARENT_SCALE_FOR_COMPENSATION: float = 0.05
const IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION: float = 4.0

# Distance-based scaling for pulse spheres (flow animation)
const PULSE_DISTANCE_SCALE_ENABLED: bool = true
const PULSE_DISTANCE_REF: float = 50.0
const PULSE_DISTANCE_MIN_SCALE: float = 0.7
const PULSE_DISTANCE_MAX_SCALE: float = 5.0

## Scale a pulse sphere based on distance to the active camera to keep visibility at range
func _apply_distance_scale_to_pulse(pulse_sphere: MeshInstance3D) -> void:
	if not PULSE_DISTANCE_SCALE_ENABLED or pulse_sphere == null or not is_instance_valid(pulse_sphere):
		return
	# Check if the node is in the scene tree before accessing global_position
	if not pulse_sphere.is_inside_tree():
		# Node not in tree yet, use default scale and defer scaling until next frame when it should be in tree
		pulse_sphere.scale = Vector3(PULSE_DISTANCE_MIN_SCALE, PULSE_DISTANCE_MIN_SCALE, PULSE_DISTANCE_MIN_SCALE)
		call_deferred("_apply_distance_scale_to_pulse", pulse_sphere)
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var cam := viewport.get_camera_3d()
	if cam == null:
		return
	var dist: float = cam.global_position.distance_to(pulse_sphere.global_position)
	var s: float = clamp(dist / PULSE_DISTANCE_REF, PULSE_DISTANCE_MIN_SCALE, PULSE_DISTANCE_MAX_SCALE)
	pulse_sphere.scale = Vector3(s, s, s)


## Node whose meshes define the Shift+drag hit volume.
## Memory areas have no DDA cube, so the DirectPoints sphere is the volume.
func box_select_bounds_node() -> Node:
	return BoxSelectLib.bounds_node_for_area(_dda_renderer, _directpoints_renderer)


func setup(defined_cortical_area: AbstractCorticalArea) -> void:
	_representing_cortial_area = defined_cortical_area
	name = "CA_" + defined_cortical_area.cortical_ID
	
	# Create renderers based on cortical area type
	if (_representing_cortial_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY or 
		_representing_cortial_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR or
		AbstractCorticalArea.is_feagi_invariant_core_area(_representing_cortial_area) or
		_should_use_png_icon(_representing_cortial_area) or
		_representing_cortial_area.is_classifier_sample_memory()):
		# Memory, Power, Death, and PNG icon areas use only DirectPoints renderer (no DDA cube)
		_directpoints_renderer = UI_BrainMonitor_DirectPointsCorticalAreaRenderer.new()
		add_child(_directpoints_renderer)
		_directpoints_renderer.setup(_representing_cortial_area)
		# print("   🎯 Using ONLY DirectPoints renderer for: ", _representing_cortial_area.cortical_ID)  # Suppressed - causes output overflow
		# print("   🚫 NO DDA renderer created - should have no cube!")  # Suppressed - causes output overflow
	else:
		# Standard areas use DDA renderer for translucent voxel structure
		_dda_renderer = _create_renderer_depending_on_cortical_area_type(_representing_cortial_area)
		add_child(_dda_renderer)
		_dda_renderer.setup(_representing_cortial_area)
		
		# Create DirectPoints renderer for individual neuron firing
		_directpoints_renderer = UI_BrainMonitor_DirectPointsCorticalAreaRenderer.new()
		add_child(_directpoints_renderer)
		_directpoints_renderer.setup(_representing_cortial_area)
		# print("   🎯 Using BOTH DDA and DirectPoints renderers for: ", _representing_cortial_area.cortical_ID)  # Suppressed - causes output overflow
	
	_bind_classifier_stamp_label(defined_cortical_area)
	# setup signals to update properties automatically for renderers
	if _dda_renderer != null:
		if not defined_cortical_area.friendly_name_updated.is_connected(_dda_renderer.update_friendly_name):
			defined_cortical_area.friendly_name_updated.connect(_dda_renderer.update_friendly_name)
		if not defined_cortical_area.coordinates_3D_updated.is_connected(_dda_renderer.update_position_with_new_FEAGI_coordinate):
			defined_cortical_area.coordinates_3D_updated.connect(_dda_renderer.update_position_with_new_FEAGI_coordinate)
		if not defined_cortical_area.dimensions_3D_updated.is_connected(_dda_renderer.update_dimensions):
			defined_cortical_area.dimensions_3D_updated.connect(_dda_renderer.update_dimensions)
	
	if _directpoints_renderer != null:
		# Death / fatigue (slaved to power row): cache may carry non-layout FEAGI coords from API; visual position is
		# owned by [_refresh_core_cluster_layout] via [method UI_BrainMonitor_3DScene.get_cortical_area_visualization]
		# + [method set_new_position]. Do not move the mesh on every coordinates_3D_updated or selection refetch.
		if not AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(defined_cortical_area.cortical_ID):
			if not defined_cortical_area.coordinates_3D_updated.is_connected(_directpoints_renderer.update_position_with_new_FEAGI_coordinate):
				defined_cortical_area.coordinates_3D_updated.connect(_directpoints_renderer.update_position_with_new_FEAGI_coordinate)
		if not defined_cortical_area.dimensions_3D_updated.is_connected(_directpoints_renderer.update_dimensions):
			defined_cortical_area.dimensions_3D_updated.connect(_directpoints_renderer.update_dimensions)
	
	# Mirror SelectionSystem highlight state to 3D renderer selection outline/highlight.
	if not defined_cortical_area.UI_highlighted_state_updated.is_connected(_on_ui_highlighted_state_updated):
		defined_cortical_area.UI_highlighted_state_updated.connect(_on_ui_highlighted_state_updated)
	_on_ui_highlighted_state_updated(defined_cortical_area.UI_is_highlighted)
	
	# Connect legacy SVO visualization data to DDA renderer (for translucent structure)
	if _dda_renderer != null:
		if not defined_cortical_area.recieved_new_neuron_activation_data.is_connected(_dda_renderer.update_visualization_data):
			defined_cortical_area.recieved_new_neuron_activation_data.connect(_dda_renderer.update_visualization_data)
	
	# Connect direct points data to DirectPoints renderer (for individual firing neurons)
	if _directpoints_renderer.has_method("_on_received_direct_neural_points"):
		if not defined_cortical_area.recieved_new_direct_neural_points.is_connected(_directpoints_renderer._on_received_direct_neural_points):
			defined_cortical_area.recieved_new_direct_neural_points.connect(_directpoints_renderer._on_received_direct_neural_points)
			# print("🔗 CONNECTED: Type 11 (Direct Neural Points) signal for DirectPoints renderer")  # Suppressed - causes output overflow
	
	# Connect bulk direct points data for optimized processing
	if _directpoints_renderer.has_method("_on_received_direct_neural_points_bulk"):
		if not defined_cortical_area.recieved_new_direct_neural_points_bulk.is_connected(_directpoints_renderer._on_received_direct_neural_points_bulk):
			defined_cortical_area.recieved_new_direct_neural_points_bulk.connect(_directpoints_renderer._on_received_direct_neural_points_bulk)
			# print("🚀 CONNECTED: Type 11 (Bulk Neural Points) signal for optimized DirectPoints rendering")  # Suppressed - causes output overflow

	# Register DirectPoints renderer resources for the desktop WS fast-path (Rust -> MultiMesh).
	# This does NOT change web export behavior (web uses WASM path).
	if _directpoints_renderer != null and _directpoints_renderer.has_method("bv_get_multimesh"):
		var mm := _directpoints_renderer.call("bv_get_multimesh") as MultiMesh
		var dims := _directpoints_renderer.call("bv_get_dimensions") as Vector3
		defined_cortical_area.BV_register_directpoints_renderer(_directpoints_renderer, mm, dims)
		
		# If renderer resources aren't ready yet (rare timing), retry registration on a deferred tick.
		# This is important for memory areas: desktop WS Type11 fast-path only updates areas with a registered MultiMesh.
		if mm == null or dims == Vector3.ZERO:
			_schedule_directpoints_fastpath_registration_retry(defined_cortical_area)
	
	# print("✅ DUAL RENDERER SETUP: DDA (translucent structure) + DirectPoints (individual neurons)")  # Suppressed - causes output overflow

	# Connect to cache reload events to refresh connection curves
	if FeagiCore.feagi_local_cache:
		if not FeagiCore.feagi_local_cache.genome_cache_replaced.is_connected(_on_cache_reloaded):
			FeagiCore.feagi_local_cache.genome_cache_replaced.connect(_on_cache_reloaded)
			# print("🔗 CONNECTED: Cache reload signal for connection curve refresh")  # Suppressed - causes output overflow
	
	# Connect to mapping change signals for real-time updates
	if defined_cortical_area:
		if not defined_cortical_area.afferent_input_cortical_area_added.is_connected(_on_mapping_changed):
			defined_cortical_area.afferent_input_cortical_area_added.connect(_on_mapping_changed)
		if not defined_cortical_area.afferent_input_cortical_area_removed.is_connected(_on_mapping_changed):
			defined_cortical_area.afferent_input_cortical_area_removed.connect(_on_mapping_changed)
		if not defined_cortical_area.efferent_input_cortical_area_added.is_connected(_on_mapping_changed):
			defined_cortical_area.efferent_input_cortical_area_added.connect(_on_mapping_changed)
		if not defined_cortical_area.efferent_input_cortical_area_removed.is_connected(_on_mapping_changed):
			defined_cortical_area.efferent_input_cortical_area_removed.connect(_on_mapping_changed)
		if not defined_cortical_area.recursive_cortical_area_added.is_connected(_on_mapping_changed):
			defined_cortical_area.recursive_cortical_area_added.connect(_on_mapping_changed)
		if not defined_cortical_area.recursive_cortical_area_removed.is_connected(_on_mapping_changed):
			defined_cortical_area.recursive_cortical_area_removed.connect(_on_mapping_changed)
		# print("🔗 CONNECTED: Mapping change signals for real-time curve updates")  # Suppressed - causes output overflow

	# Keep I/O direction indicator updated as the area moves/resizes (and after initial parenting settles).
	if defined_cortical_area:
		if not defined_cortical_area.coordinates_3D_updated.is_connected(_refresh_io_direction_indicator):
			defined_cortical_area.coordinates_3D_updated.connect(_refresh_io_direction_indicator)
		if not defined_cortical_area.dimensions_3D_updated.is_connected(_refresh_io_direction_indicator):
			defined_cortical_area.dimensions_3D_updated.connect(_refresh_io_direction_indicator)
	# Guards prevent duplicate deferred calls when hundreds of cortical areas initialize in the same frame.
	if not _io_indicator_refresh_pending:
		_io_indicator_refresh_pending = true
		call_deferred("_refresh_io_direction_indicator")
	if not _friendly_name_refresh_pending:
		_friendly_name_refresh_pending = true
		call_deferred("_update_friendly_name_label_visibility_for_hover")

	# Cache-level update signals (lightweight refreshes).
	if FeagiCore.feagi_local_cache:
		var cache = FeagiCore.feagi_local_cache
		if not cache.genome_cache_replaced.is_connected(_on_cache_reloaded):
			cache.genome_cache_replaced.connect(_on_cache_reloaded)
		if not cache.mappings_reloaded.is_connected(_on_cache_reloaded):
			cache.mappings_reloaded.connect(_on_cache_reloaded)
		if not cache.cortical_areas_reloaded.is_connected(_on_cache_reloaded):
			cache.cortical_areas_reloaded.connect(_on_cache_reloaded)
		if not cache.brain_regions_reloaded.is_connected(_on_cache_reloaded):
			cache.brain_regions_reloaded.connect(_on_cache_reloaded)

func _exit_tree() -> void:
	# Unregister desktop WS fast-path references only on actual teardown.
	#
	# IMPORTANT:
	# - This node is frequently re-parented (e.g. when brain-region plates "move" I/O areas onto plates).
	# - Re-parenting triggers `_exit_tree()` even though the node is not being destroyed.
	# - If we unregister on re-parent, FEAGI's desktop Type 11 fast-path no longer has a MultiMesh target,
	#   so neuron activity appears "missing" until a new BrainMonitor tab is opened and re-registers.
	#
	# `is_queued_for_deletion()` is true for real teardown (queue_free / scene shutdown), but false for re-parent.
	if _representing_cortial_area != null and is_queued_for_deletion():
		_representing_cortial_area.BV_unregister_directpoints_renderer(_directpoints_renderer)

func _process(_delta: float) -> void:
	# Pulse the I/O indicator (if present) without relying on Tweens (robust to re-parenting).
	if _io_direction_indicator_material == null or _io_direction_indicator == null:
		return
	if not is_instance_valid(_io_direction_indicator):
		_io_direction_indicator = null
		_io_direction_indicator_material = null
		_io_direction_indicator_base_scale = Vector3.ONE
		set_process(false)
		return
	var phase: float = float(Time.get_ticks_msec()) / IO_ARROW_PULSE_PERIOD_MS
	var s: float = 0.5 - 0.5 * cos(phase * TAU)  # 0..1 smooth pulse
	var c := _io_direction_indicator_material.albedo_color
	c.a = lerpf(IO_ARROW_ALPHA_MIN, IO_ARROW_ALPHA_MAX, s)
	_io_direction_indicator_material.albedo_color = c
	_io_direction_indicator_material.emission_energy = lerpf(IO_ARROW_EMISSION_MIN, IO_ARROW_EMISSION_MAX, s)
	# Keep the arrow from inheriting cortical-area scaling, but clamp compensation to avoid
	# transient refresh/reparent frames producing oversized indicator flashes.
	var stable_base := Vector3(
		clampf(_io_direction_indicator_base_scale.x, 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION),
		clampf(_io_direction_indicator_base_scale.y, 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION),
		clampf(_io_direction_indicator_base_scale.z, 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION)
	)
	_io_direction_indicator.scale = stable_base * lerpf(0.95, 1.05, s)

func _schedule_directpoints_fastpath_registration_retry(defined_cortical_area: AbstractCorticalArea) -> void:
	# Keep retries bounded and quiet.
	if defined_cortical_area == null or _directpoints_renderer == null:
		return
	if not has_meta("_bv_fastpath_reg_retry"):
		set_meta("_bv_fastpath_reg_retry", 0)
	var attempt: int = int(get_meta("_bv_fastpath_reg_retry"))
	if attempt >= 10:
		return
	set_meta("_bv_fastpath_reg_retry", attempt + 1)
	call_deferred("_retry_directpoints_fastpath_registration", defined_cortical_area)

func _retry_directpoints_fastpath_registration(defined_cortical_area: AbstractCorticalArea) -> void:
	if defined_cortical_area == null or _directpoints_renderer == null:
		return
	if not _directpoints_renderer.has_method("bv_get_multimesh"):
		return
	var mm := _directpoints_renderer.call("bv_get_multimesh") as MultiMesh
	var dims := _directpoints_renderer.call("bv_get_dimensions") as Vector3
	defined_cortical_area.BV_register_directpoints_renderer(_directpoints_renderer, mm, dims)

## Creates/updates a magenta pulsing arrow above boundary I/O areas.
## - Input: arrow points down toward the area
## - Output: arrow points up away from the area
## - Both: bidirectional (double-headed)
## Skips indicators for areas currently positioned on brain-region plates.
func _refresh_io_direction_indicator(_unused = null) -> void:
	_io_indicator_refresh_pending = false
	_io_indicator_scale_retries = 0
	if not _io_direction_indicators_allowed_by_scene():
		_clear_io_direction_indicator()
		return
	# Skip indicators for plate-positioned areas (explicit user requirement).
	if _is_on_brain_region_plate():
		_clear_io_direction_indicator()
		return

	var region := _get_containing_region_context()
	if region == null or _representing_cortial_area == null:
		_clear_io_direction_indicator()
		return

	# Determine IO directionality: connections from/to areas outside the containing region.
	var is_input := _has_afferent_from_outside_region(_representing_cortial_area, region)
	var is_output := _has_efferent_to_outside_region(_representing_cortial_area, region)

	# Always show on IPU/OPU areas (directional override).
	if _representing_cortial_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
		is_input = true
	if _representing_cortial_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		is_output = true

	var mode: StringName = &"none"
	if is_input and is_output:
		mode = &"bidirectional"
	elif is_input:
		mode = &"input"
	elif is_output:
		mode = &"output"

	if mode == &"none":
		_clear_io_direction_indicator()
		return

	# If mode changed, rebuild geometry.
	if mode != _io_direction_indicator_mode:
		_clear_io_direction_indicator()
		_io_direction_indicator_mode = mode
		_create_io_direction_indicator(mode)

	_update_io_direction_indicator_transform(mode)

func _create_io_direction_indicator(mode: StringName) -> void:
	var parent_body := _get_best_static_body_for_indicator()
	if parent_body == null:
		return

	var root := Node3D.new()
	root.name = "IODirectionIndicator"

	# Shared material for unibody arrow (single mesh, unshaded, transparent, emissive).
	var mat := StandardMaterial3D.new()
	mat.flags_unshaded = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.albedo_color = IO_ARROW_COLOR
	mat.emission = IO_ARROW_EMISSION_COLOR
	mat.emission_energy = IO_ARROW_EMISSION_MIN

	var body := MeshInstance3D.new()
	body.name = "ArrowBody"
	body.mesh = _build_unibody_arrow_mesh(
		mode,
		IO_ARROW_SIZE_MIN_RADIUS,
		IO_ARROW_SIZE_MIN_SHAFT_H,
		IO_ARROW_SIZE_MIN_HEAD_H
	)
	body.material_override = mat
	root.add_child(body)

	parent_body.add_child(root)
	_io_direction_indicator = root
	_io_direction_indicator_material = mat
	_io_direction_indicator_label = _create_io_direction_indicator_label(mode)
	set_process(true)

func _update_io_direction_indicator_transform(mode: StringName) -> void:
	if _io_direction_indicator == null or not is_instance_valid(_io_direction_indicator):
		return

	var parent_body := _get_best_static_body_for_indicator()
	if parent_body == null:
		return

	# Compute visual bounds in WORLD space (so sizing is not affected by parent scaling).
	var bounds_world := _compute_world_visual_aabb(parent_body, _io_direction_indicator)
	if bounds_world.size.length() < 0.001:
		_clear_io_direction_indicator()
		return
	var top_y_world: float = bounds_world.position.y + bounds_world.size.y
	# Sizing decision must ignore Z (explicit requirement). Use only X/Y dimensions.
	var base_width_x: float = maxf(0.01, bounds_world.size.x)
	var base_height_y: float = maxf(0.01, bounds_world.size.y)

	# Scale arrow relative to the cortical area's actual rendered size.
	var radius: float = clampf(
		base_width_x * 0.12 * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MIN_RADIUS * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MAX_RADIUS * IO_ARROW_SIZE_MULTIPLIER
	)
	var shaft_h: float = clampf(
		base_height_y * 0.35 * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MIN_SHAFT_H * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MAX_SHAFT_H * IO_ARROW_SIZE_MULTIPLIER
	)
	var head_h: float = clampf(
		base_height_y * 0.18 * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MIN_HEAD_H * IO_ARROW_SIZE_MULTIPLIER,
		IO_ARROW_SIZE_MAX_HEAD_H * IO_ARROW_SIZE_MULTIPLIER
	)
	var gap: float = clampf(base_height_y * 0.08, 0.10, 0.45)

	_update_io_direction_indicator_geometry(mode, radius, shaft_h, head_h)

	# Place indicator immediately above the cortical area (small gap) in WORLD coordinates.
	var total_height: float = shaft_h + head_h
	if mode == &"bidirectional":
		total_height = shaft_h + (2.0 * head_h)
	var center_y_world: float = top_y_world + gap + (total_height * 0.5)
	
	# Align X with the friendly-name label's plated positioning (when available).
	var label := _get_friendly_name_label()
	var edge_world: Vector3 = parent_body.global_position
	if label != null and is_instance_valid(label):
		# Use the label's X/Z position since it is already camera-aware (snapped to camera-facing edge).
		edge_world = Vector3(label.global_position.x, edge_world.y, label.global_position.z)
	else:
		# Fall back to the same camera-facing-edge logic used by the label renderers.
		var viewport := get_viewport()
		if viewport != null:
			var cam := viewport.get_camera_3d()
			if cam != null:
				var cam_in_body_local: Vector3 = parent_body.to_local(cam.global_position)
				var z_sign: float = -1.0 if cam_in_body_local.z < 0.0 else 1.0
				# parent_body.global_transform.basis.z already includes scale; half-depth is basis.z * 0.5.
				var half_depth_vec_world: Vector3 = parent_body.global_transform.basis.z * 0.5
				var edge_pos_world: Vector3 = parent_body.global_position + (z_sign * half_depth_vec_world)
				edge_world = Vector3(edge_pos_world.x, edge_world.y, edge_pos_world.z)

	_io_direction_indicator.global_position = Vector3(edge_world.x, center_y_world, edge_world.z)

	# Prevent inherited non-uniform scaling (especially Z) from thickening the arrow.
	# Use parent local scale (stable across refresh/reparent churn) instead of global scale.
	var parent_scale: Vector3 = parent_body.scale
	if (
		absf(parent_scale.x) < IO_ARROW_MIN_PARENT_SCALE_FOR_COMPENSATION
		or absf(parent_scale.y) < IO_ARROW_MIN_PARENT_SCALE_FOR_COMPENSATION
		or absf(parent_scale.z) < IO_ARROW_MIN_PARENT_SCALE_FOR_COMPENSATION
	):
		# During cache refresh there can be transient tiny scales; keep the previous stable scale
		# value and retry once. The retry counter prevents an infinite re-queue loop if the parent
		# scale never recovers (e.g. a permanently-zero-scale node during teardown).
		const MAX_SCALE_RETRIES: int = 3
		if _io_indicator_scale_retries < MAX_SCALE_RETRIES and not _io_indicator_refresh_pending:
			_io_indicator_scale_retries += 1
			_io_indicator_refresh_pending = true
			call_deferred("_refresh_io_direction_indicator")
		return
	_io_direction_indicator_base_scale = Vector3(
		clampf(1.0 / absf(parent_scale.x), 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION),
		clampf(1.0 / absf(parent_scale.y), 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION),
		clampf(1.0 / absf(parent_scale.z), 0.001, IO_ARROW_MAX_INVERSE_SCALE_COMPENSATION)
	)
	_update_io_direction_indicator_label(mode, shaft_h, head_h)
	_update_io_direction_indicator_label_visibility()

	# Orient direction
	if mode == &"input":
		# Input arrow points DOWN toward the area.
		_io_direction_indicator.rotation = Vector3(PI, 0.0, 0.0)
	elif mode == &"output":
		# Output arrow points UP away from the area.
		_io_direction_indicator.rotation = Vector3.ZERO
	else:
		# Bidirectional indicator is symmetric; keep upright.
		_io_direction_indicator.rotation = Vector3.ZERO

## The one writer of the area-name label position while the 3D scene lays names out. [param world] is the point the label is
## drawn at (the scene computes it from the screen slot). Converted to the label's parent space and written at once;
## the renderers stop lerping and applying their own rule until [method clear_name_layout_target].
func set_name_layout_target(world: Vector3) -> void:
	for renderer in [_dda_renderer, _directpoints_renderer]:
		if renderer != null:
			renderer.name_layout_owned = true
	var label := _get_friendly_name_label()
	if label == null:
		return
	var parent := label.get_parent() as Node3D
	label.position = world if parent == null else parent.global_transform.affine_inverse() * world


## Gives the label back to the renderer's own rule (hover-only name with no layout).
func clear_name_layout_target() -> void:
	var was_owned: bool = has_name_layout_target()
	for renderer in [_dda_renderer, _directpoints_renderer]:
		if renderer != null:
			renderer.name_layout_owned = false
	if was_owned:
		notify_layout_inputs_changed() # the renderer rule takes the label back; its target is refreshed on the next camera pass


func has_name_layout_target() -> bool:
	return (_dda_renderer != null and _dda_renderer.name_layout_owned) or (_directpoints_renderer != null and _directpoints_renderer.name_layout_owned)


## The 3D scene this area is drawn in (cached), or null while the area is outside any scene.
var _owner_scene_cache: Node = null

func _owner_scene() -> Node:
	if _owner_scene_cache != null and is_instance_valid(_owner_scene_cache):
		return _owner_scene_cache
	var node: Node = get_parent()
	while node != null:
		if node is UI_BrainMonitor_3DScene:
			_owner_scene_cache = node
			return node
		node = node.get_parent()
	return null


## Tells the 3D scene that an input of the area-name layout changed (body position or scale, title text, focus hold,
## or the label going back to the renderer rule). The scene re-reads only this area, and lays names out once the camera is still.
func notify_layout_inputs_changed() -> void:
	var scene: Node = _owner_scene()
	if scene != null:
		scene.on_area_layout_inputs_changed(self)


## Writes the label position in its parent's space, unless the scene layout owns it (then the layout's next pass decides).
func set_friendly_name_label_local_position(local_position: Vector3) -> void:
	if has_name_layout_target():
		return
	for renderer in [_dda_renderer, _directpoints_renderer]:
		if renderer != null and renderer.get("_friendly_name_label") != null:
			(renderer._friendly_name_label as Label3D).position = local_position


func _get_friendly_name_label() -> Label3D:
	# These renderer members are used elsewhere (e.g., UI_BrainMonitor_3DScene), so it's safe to reference.
	if _dda_renderer != null and _dda_renderer.get("_friendly_name_label") != null:
		return _dda_renderer._friendly_name_label
	if _directpoints_renderer != null and _directpoints_renderer.get("_friendly_name_label") != null:
		return _directpoints_renderer._friendly_name_label
	return null

func _create_io_direction_indicator_label(mode: StringName) -> Label3D:
	if _io_direction_indicator == null or not is_instance_valid(_io_direction_indicator):
		return null
	var label := Label3D.new()
	label.name = "IODirectionLabel"
	# Keep label independent of arrow rotation/scale so it always appears above in world space.
	label.top_level = true
	label.font_size = 256
	label.modulate = Color.WHITE
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.alpha_scissor_threshold = 0.5
	label.no_depth_test = false
	label.render_priority = 2  # Render after the arrow geometry
	label.visible = false  # Only shown on hover
	label.text = _io_direction_indicator_label_text(mode)
	_io_direction_indicator.add_child(label)
	return label

func _io_direction_indicator_label_text(mode: StringName) -> String:
	if mode == &"input":
		return "Input Area"
	if mode == &"output":
		return "Output Area"
	if mode == &"bidirectional":
		return "Input/Output Area"
	return ""

func _update_io_direction_indicator_label(mode: StringName, shaft_h: float, head_h: float) -> void:
	if _io_direction_indicator_label == null or not is_instance_valid(_io_direction_indicator_label):
		return
	if _io_direction_indicator == null or not is_instance_valid(_io_direction_indicator):
		return
	_io_direction_indicator_label.text = _io_direction_indicator_label_text(mode)
	# Position label above the arrow in WORLD space (avoids inheriting arrow flips/scales).
	var total_h: float = shaft_h + head_h
	if mode == &"bidirectional":
		total_h = shaft_h + (2.0 * head_h)
	var y_above: float = (total_h / 2.0) + (head_h * IO_ARROW_LABEL_Y_GAP_MULT)
	_io_direction_indicator_label.global_position = _io_direction_indicator.global_position + Vector3(0.0, y_above, 0.0)

func _update_io_direction_indicator_label_visibility() -> void:
	if _io_direction_indicator_label == null or not is_instance_valid(_io_direction_indicator_label):
		return
	# Only show label when the cortical area itself is hovered (consistent with hover highlighting).
	_io_direction_indicator_label.visible = _is_volume_moused_over and _io_direction_indicator_mode != &"none"

func _update_io_direction_indicator_geometry(mode: StringName, radius: float, shaft_h: float, head_h: float) -> void:
	var body := _io_direction_indicator.get_node_or_null("ArrowBody") as MeshInstance3D
	if body == null:
		return
	body.mesh = _build_unibody_arrow_mesh(mode, radius, shaft_h, head_h)

func _build_unibody_arrow_mesh(mode: StringName, base_radius: float, shaft_h: float, head_h: float) -> ArrayMesh:
	var shaft_radius := base_radius * IO_ARROW_SHAFT_RADIUS_MULTIPLIER
	var tip_radius := maxf(0.001, base_radius * 0.06)
	var head_radius := base_radius * 1.35
	var transition_h := maxf(0.01, head_h * 0.35)

	var profile: Array[Vector2] = []
	if mode == &"bidirectional":
		var total_h := shaft_h + (2.0 * head_h)
		var bottom_tip_y := -total_h * 0.5
		var bottom_head_base_y := bottom_tip_y + head_h
		var shaft_top_y := bottom_head_base_y + shaft_h
		var top_tip_y := total_h * 0.5
		profile = [
			Vector2(tip_radius, bottom_tip_y),
			Vector2(head_radius * 0.22, bottom_tip_y + head_h * 0.22),
			Vector2(head_radius * 0.52, bottom_tip_y + head_h * 0.52),
			Vector2(head_radius, bottom_head_base_y),
			Vector2(lerpf(head_radius, shaft_radius, 0.55), bottom_head_base_y + transition_h * 0.55),
			Vector2(shaft_radius, bottom_head_base_y + transition_h),
			Vector2(shaft_radius, shaft_top_y - transition_h),
			Vector2(lerpf(head_radius, shaft_radius, 0.55), shaft_top_y - transition_h * 0.55),
			Vector2(head_radius, shaft_top_y),
			Vector2(head_radius * 0.52, shaft_top_y + head_h * 0.48),
			Vector2(head_radius * 0.22, shaft_top_y + head_h * 0.78),
			Vector2(tip_radius, top_tip_y),
		]
	else:
		var total_h := shaft_h + head_h
		var shaft_bottom_y := -total_h * 0.5
		var shaft_top_y := shaft_bottom_y + shaft_h
		var tip_y := total_h * 0.5
		profile = [
			Vector2(shaft_radius, shaft_bottom_y),
			Vector2(shaft_radius, shaft_top_y - transition_h),
			Vector2(lerpf(head_radius, shaft_radius, 0.55), shaft_top_y - transition_h * 0.55),
			Vector2(head_radius, shaft_top_y),
			Vector2(head_radius * 0.52, shaft_top_y + head_h * 0.48),
			Vector2(head_radius * 0.22, shaft_top_y + head_h * 0.78),
			Vector2(tip_radius, tip_y),
		]
	return _build_revolved_profile_mesh(profile, 14)

func _build_revolved_profile_mesh(profile: Array[Vector2], radial_segments: int) -> ArrayMesh:
	if profile.size() < 2:
		return ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for ring_idx in range(profile.size()):
		var radius := maxf(0.0, profile[ring_idx].x)
		var y := profile[ring_idx].y
		for seg_idx in range(radial_segments):
			var t := float(seg_idx) / float(radial_segments)
			var angle := t * TAU
			var x := cos(angle) * radius
			var z := sin(angle) * radius
			st.set_uv(Vector2(t, float(ring_idx) / float(profile.size() - 1)))
			st.add_vertex(Vector3(x, y, z))

	for ring_idx in range(profile.size() - 1):
		var ring_start := ring_idx * radial_segments
		var next_ring_start := (ring_idx + 1) * radial_segments
		for seg_idx in range(radial_segments):
			var next_seg := (seg_idx + 1) % radial_segments
			var a := ring_start + seg_idx
			var b := ring_start + next_seg
			var c := next_ring_start + seg_idx
			var d := next_ring_start + next_seg
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)

	st.generate_normals()
	return st.commit()

## Computes a merged local-space AABB for all MeshInstance3D descendants under `root`.
## Falls back to a small default AABB if no meshes are found yet.
func _compute_local_visual_aabb(root: Node3D) -> AABB:
	var merged := AABB()
	var has_any := false
	if root == null or not is_instance_valid(root):
		return AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))

	var root_inv := root.global_transform.affine_inverse()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n := stack.pop_back()
		for child in n.get_children():
			stack.append(child)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			var aabb := mi.get_aabb()
			# Transform AABB into root-local space.
			var rel_xform := root_inv * mi.global_transform
			var local_aabb: AABB = _aabb_transformed_by_transform3d(aabb, rel_xform)
			if not has_any:
				merged = local_aabb
				has_any = true
			else:
				merged = merged.merge(local_aabb)

	if not has_any:
		return AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))
	return merged

## Transform an AABB by a Transform3D by transforming its 8 corners and recomputing bounds.
func _aabb_transformed_by_transform3d(aabb: AABB, xform: Transform3D) -> AABB:
	var p: Vector3 = aabb.position
	var s: Vector3 = aabb.size
	var min_v := Vector3(INF, INF, INF)
	var max_v := Vector3(-INF, -INF, -INF)

	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := Vector3(
					p.x + (s.x if ix == 1 else 0.0),
					p.y + (s.y if iy == 1 else 0.0),
					p.z + (s.z if iz == 1 else 0.0)
				)
				var tc: Vector3 = xform * corner
				min_v = Vector3(minf(min_v.x, tc.x), minf(min_v.y, tc.y), minf(min_v.z, tc.z))
				max_v = Vector3(maxf(max_v.x, tc.x), maxf(max_v.y, tc.y), maxf(max_v.z, tc.z))

	return AABB(min_v, max_v - min_v)

func _clear_io_direction_indicator() -> void:
	_io_direction_indicator_mode = &"none"
	if _io_direction_indicator != null and is_instance_valid(_io_direction_indicator):
		_io_direction_indicator.queue_free()
	_io_direction_indicator = null
	_io_direction_indicator_material = null
	_io_direction_indicator_base_scale = Vector3.ONE
	_io_direction_indicator_label = null
	set_process(false)

## Computes a merged WORLD-space AABB for all MeshInstance3D descendants under `root`.
func _compute_world_visual_aabb(root: Node3D, exclude_root: Node = null) -> AABB:
	var merged := AABB()
	var has_any := false
	if root == null or not is_instance_valid(root):
		return AABB(Vector3.ZERO, Vector3.ONE)

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n := stack.pop_back()
		if exclude_root != null:
			if n == exclude_root or exclude_root.is_ancestor_of(n):
				continue
		for child in n.get_children():
			stack.append(child)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			var aabb := mi.get_aabb()
			var world_aabb: AABB = _aabb_transformed_by_transform3d(aabb, mi.global_transform)
			if not has_any:
				merged = world_aabb
				has_any = true
			else:
				merged = merged.merge(world_aabb)

	if not has_any:
		return AABB(Vector3.ZERO, Vector3.ZERO)
	return merged

func _get_best_static_body_for_indicator() -> StaticBody3D:
	if _dda_renderer != null and _dda_renderer.get("_static_body") != null and _dda_renderer._static_body != null:
		return _dda_renderer._static_body
	if _directpoints_renderer != null and _directpoints_renderer.get("_static_body") != null and _directpoints_renderer._static_body != null:
		return _directpoints_renderer._static_body
	return null

func _is_on_brain_region_plate() -> bool:
	# Prefer renderer-side detection (keeps consistent with plate logic in renderers).
	if _directpoints_renderer != null and _directpoints_renderer.has_method("_is_on_brain_region_plate"):
		return bool(_directpoints_renderer.call("_is_on_brain_region_plate"))
	if _dda_renderer != null and _dda_renderer.has_method("_is_on_brain_region_plate"):
		return bool(_dda_renderer.call("_is_on_brain_region_plate"))
	# Fallback: climb parent chain and look for plate containers (InputAreas/OutputAreas).
	var current_parent := get_parent()
	while current_parent != null:
		if current_parent.name == "InputAreas" or current_parent.name == "OutputAreas":
			return true
		current_parent = current_parent.get_parent()
	return false

func _io_direction_indicators_allowed_by_scene() -> bool:
	var current := get_parent()
	while current != null:
		if current is UI_BrainMonitor_3DScene:
			var bm := current as UI_BrainMonitor_3DScene
			if bm.has_method("are_io_direction_indicators_allowed"):
				return bm.are_io_direction_indicators_allowed()
			return true
		current = current.get_parent()
	return true

func _get_containing_region_context() -> BrainRegion:
	# Prefer the nearest brain-region frame (subregion context). Otherwise, use the main BM 3D scene's region.
	var current := get_parent()
	while current != null:
		if current is UI_BrainMonitor_BrainRegion3D:
			var viz: UI_BrainMonitor_BrainRegion3D = current
			return viz.representing_region
		if current is UI_BrainMonitor_3DScene:
			var bm := current as UI_BrainMonitor_3DScene
			return bm.representing_region
		current = current.get_parent()
	return null

func _has_afferent_from_outside_region(area: AbstractCorticalArea, region: BrainRegion) -> bool:
	if area == null or region == null:
		return false
	for source_area: AbstractCorticalArea in area.afferent_mappings.keys():
		if source_area == null:
			continue
		if not region.is_cortical_area_in_region_recursive(source_area):
			return true
	return false

func _has_efferent_to_outside_region(area: AbstractCorticalArea, region: BrainRegion) -> bool:
	if area == null or region == null:
		return false
	for dest_area: AbstractCorticalArea in area.efferent_mappings.keys():
		if dest_area == null:
			continue
		if not region.is_cortical_area_in_region_recursive(dest_area):
			return true
	return false

## Sets new position (in FEAGI space)
func set_new_position(new_position: Vector3i) -> void:
	# Strategic diagnostic for runtime drift:
	# Plate-mounted areas should not be driven by direct coordinates_3D_updated callbacks.
	if _is_on_brain_region_plate() and not _plate_signal_drift_log_emitted:
		_plate_signal_drift_log_emitted = true
		var parent_name := String(get_parent().name) if get_parent() != null else "none"
		var connected_self := false
		var connected_dda := false
		var connected_dp := false
		if _representing_cortial_area != null:
			connected_self = _representing_cortial_area.coordinates_3D_updated.is_connected(set_new_position)
			if _dda_renderer != null:
				connected_dda = _representing_cortial_area.coordinates_3D_updated.is_connected(_dda_renderer.update_position_with_new_FEAGI_coordinate)
			if _directpoints_renderer != null:
				connected_dp = _representing_cortial_area.coordinates_3D_updated.is_connected(_directpoints_renderer.update_position_with_new_FEAGI_coordinate)
		print("[REGION-DBG][PlateDrift] plate area received set_new_position id=%s parent=%s new_feagi=%s conn_self=%s conn_dda=%s conn_dp=%s" % [
			String(_representing_cortial_area.cortical_ID) if _representing_cortial_area != null else "none",
			parent_name,
			str(new_position),
			str(connected_self),
			str(connected_dda),
			str(connected_dp),
		])
	if _dda_renderer != null:
		_dda_renderer.update_position_with_new_FEAGI_coordinate(new_position)
	if _directpoints_renderer != null:
		_directpoints_renderer.update_position_with_new_FEAGI_coordinate(new_position)

## Repositions the area name labels so they sit below the cortical area but at the camera-facing edge of its depth.
func bv_update_friendly_name_label_positions() -> void:
	if _dda_renderer != null:
		_dda_renderer.bv_update_friendly_name_label_position()
	if _directpoints_renderer != null:
		_directpoints_renderer.bv_update_friendly_name_label_position()


## Every area title, including invariant cores, stays hidden until hover, a focus arrow, or a Ctrl hold over this view.
static func friendly_name_label_always_visible_for(_area: AbstractCorticalArea) -> bool:
	return AreaNameLabelVisibility.always_visible()


## True when the 3D area title should be drawn.
## Every area is a candidate; the scene's label layout decides which names fit.
static func friendly_name_label_should_show(_area: AbstractCorticalArea) -> bool:
	return AreaNameLabelVisibility.should_show()


## Shows the area title for as long as one focus arrow points here.
func hold_focus_indicator_title() -> void:
	_focus_title_holds += 1
	_update_friendly_name_label_visibility_for_hover()
	notify_layout_inputs_changed()


## Hides the area title again when its focus arrow goes away, unless hover still wants it.
func release_focus_indicator_title() -> void:
	_focus_title_holds = maxi(0, _focus_title_holds - 1)
	_update_friendly_name_label_visibility_for_hover()
	notify_layout_inputs_changed()


func bv_friendly_name_label_always_visible() -> bool:
	return friendly_name_label_always_visible_for(_representing_cortial_area)


## Toggles the 3D cortical area name label (not the brain region title).
func _update_friendly_name_label_visibility_for_hover() -> void:
	_friendly_name_refresh_pending = false
	# The single writer of title visibility: the wanted state, unless the screen layout found no free spot.
	var show_area_name := friendly_name_label_should_show(_representing_cortial_area) and not _layout_hidden
	if _dda_renderer != null and _dda_renderer.get("_friendly_name_label") != null:
		AreaNameLabelVisibility.fade_label(_dda_renderer.get("_friendly_name_label") as Label3D, show_area_name)
	if _directpoints_renderer != null and _directpoints_renderer.get("_friendly_name_label") != null:
		var dp_label := _directpoints_renderer.get("_friendly_name_label") as Label3D
		# Dual-renderer areas use the DDA label only; keep DirectPoints label hidden.
		AreaNameLabelVisibility.fade_label(dp_label, show_area_name if _dda_renderer == null else false)
	_apply_friendly_name_label_depth_policy()
	if show_area_name and not has_name_layout_target():
		notify_layout_inputs_changed() # a name drawn by the renderer rule needs the scene's camera pass to keep its target current


## Called by the 3D scene when a scene-level input of the title rule changed (mouse-context area).
func refresh_area_name_visibility() -> void:
	_update_friendly_name_label_visibility_for_hover()


## Called by the 3D scene's label layout. Refreshes the title's visibility only when the flag changes.
func set_layout_hidden(hidden: bool) -> void:
	if hidden == _layout_hidden:
		return
	_layout_hidden = hidden
	_update_friendly_name_label_visibility_for_hover()


## The title label that is on screen for this area (the DDA one when both renderers exist), or null.
func get_area_name_label() -> Label3D:
	return _get_friendly_name_label()


## Seconds since the DirectPoints renderer last saw this area fire, or a large number when it never has.
func seconds_since_last_firing() -> float:
	if _directpoints_renderer == null or not _directpoints_renderer.has_meta("_last_fire_time"):
		return 1.0e9
	return Time.get_ticks_msec() / 1000.0 - float(_directpoints_renderer.get_meta("_last_fire_time"))


## Plate meshes occlude labels unless depth test is disabled; genome scene keeps normal depth on titles.
func _apply_friendly_name_label_depth_policy() -> void:
	var on_plate := _is_on_brain_region_plate()
	var ndt := on_plate
	var prio := 2 if on_plate else 1
	if _dda_renderer != null and _dda_renderer.get("_friendly_name_label") != null:
		var dda_lbl := _dda_renderer.get("_friendly_name_label") as Label3D
		dda_lbl.no_depth_test = ndt
		SceneLabel3D.apply_render_priority(dda_lbl, prio)
	if _directpoints_renderer != null and _directpoints_renderer.get("_friendly_name_label") != null:
		var dp_lbl := _directpoints_renderer.get("_friendly_name_label") as Label3D
		dp_lbl.no_depth_test = ndt
		SceneLabel3D.apply_render_priority(dp_lbl, prio)


func set_hover_over_volume_state(is_moused_over: bool) -> void:
	if is_moused_over == _is_volume_moused_over:
		return
	_is_volume_moused_over = is_moused_over
	if _dda_renderer != null:
		_dda_renderer.set_cortical_area_mouse_over_highlighting(is_moused_over)
	if _directpoints_renderer != null:
		_directpoints_renderer.set_cortical_area_mouse_over_highlighting(is_moused_over)
	_update_friendly_name_label_visibility_for_hover()
	_update_io_direction_indicator_label_visibility()
	_sync_connection_visibility()

func set_highlighted_neurons(neuron_coordinates: Array[Vector3i]) -> void:
		_hovered_neuron_coordinates = neuron_coordinates
		if _dda_renderer != null:
			_dda_renderer.set_highlighted_neurons(neuron_coordinates)
		if _directpoints_renderer != null:
			_directpoints_renderer.set_highlighted_neurons(neuron_coordinates)

func clear_hover_state_for_all_neurons() -> void:
	if len(_hovered_neuron_coordinates) != 0:
		_hovered_neuron_coordinates = []
		if _dda_renderer != null:
			_dda_renderer.set_highlighted_neurons(_hovered_neuron_coordinates)
		if _directpoints_renderer != null:
			_directpoints_renderer.set_highlighted_neurons(_hovered_neuron_coordinates)

func set_neuron_selection_state(neuron_coordinate: Vector3i, is_selected: bool) -> void:
	var index: int = _selected_neuron_coordinates.find(neuron_coordinate)
	if (index != -1 && is_selected):
		return #nothing to change
	if is_selected:
		_selected_neuron_coordinates.append(neuron_coordinate)
	else:
		_selected_neuron_coordinates.remove_at(index)
	if _dda_renderer != null:
		_dda_renderer.set_neuron_selections(_selected_neuron_coordinates)
	if _directpoints_renderer != null:
		_directpoints_renderer.set_neuron_selections(_selected_neuron_coordinates)

# flips the neuron coordinate selection state, and returns the new state (if its selected now)
func toggle_neuron_selection_state(neuron_coordinate: Vector3i) -> bool:
	var index: int = _selected_neuron_coordinates.find(neuron_coordinate)
	var is_selected: bool
	if index == -1:
		_selected_neuron_coordinates.append(neuron_coordinate)
		is_selected = true
	else:
		_selected_neuron_coordinates.remove_at(index)
		is_selected = false
	if _dda_renderer != null:
		_dda_renderer.set_neuron_selections(_selected_neuron_coordinates)
	if _directpoints_renderer != null:
		_directpoints_renderer.set_neuron_selections(_selected_neuron_coordinates)
	return is_selected

func clear_all_neuron_selection_states() -> void:
	if len(_selected_neuron_coordinates) != 0:
		_selected_neuron_coordinates =  []
		if _dda_renderer != null:
			_dda_renderer.set_neuron_selections(_selected_neuron_coordinates)
		if _directpoints_renderer != null:
			_directpoints_renderer.set_neuron_selections(_selected_neuron_coordinates)

func get_neuron_selection_states() -> Array[Vector3i]:
	return _selected_neuron_coordinates

func _on_ui_highlighted_state_updated(is_highlighted: bool) -> void:
	if _dda_renderer != null and _dda_renderer.has_method("set_cortical_area_selection"):
		_dda_renderer.set_cortical_area_selection(is_highlighted)
	if _directpoints_renderer != null and _directpoints_renderer.has_method("set_cortical_area_selection"):
		_directpoints_renderer.set_cortical_area_selection(is_highlighted)

func _create_renderer_depending_on_cortical_area_type(defined_cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_AbstractCorticalAreaRenderer:
	# Special cases: Memory and Power cortical areas use DirectPoints rendering
	if defined_cortical_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		return UI_BrainMonitor_DirectPointsCorticalAreaRenderer.new()
	elif AbstractCorticalArea.is_power_area(defined_cortical_area.cortical_ID):
		return UI_BrainMonitor_DirectPointsCorticalAreaRenderer.new()
	else:
		# Use DDA renderer for all other cortical area types
		return UI_BrainMonitor_DDACorticalAreaRenderer.new()

## Asks the scene's mapping curve renderer to draw every line that touches this area.
func _show_neural_connections() -> void:
	if _cortical_mapping_blocked_by_live_synapse_inspector():
		return
	if _are_connections_visible:
		return
	if _representing_cortial_area == null:
		return
	var renderer: Node = _mapping_renderer()
	if renderer == null:
		return
	renderer.request_area(self, _representing_cortial_area.cortical_ID)
	_mapping_renderer_ref = weakref(renderer)
	_are_connections_visible = true


## Withdraws this area's request. Lines other areas still ask for stay drawn.
func _hide_neural_connections() -> void:
	if not _are_connections_visible:
		return
	_are_connections_visible = false
	var renderer: Node = _mapping_renderer_ref.get_ref() if _mapping_renderer_ref != null else null
	if renderer != null:
		renderer.release_area(self)


## The scene's one mapping curve renderer, or null when this area is not in a scene.
func _mapping_renderer() -> Node:
	var scene: UI_BrainMonitor_3DScene = _find_3d_scene()
	if scene == null:
		return null
	return scene.mapping_curve_renderer()


## True while this area's mapping lines are in the scene.
func neural_connections_visible() -> bool:
	return _are_connections_visible


## True when hover or a Shift hold wants this area's mapping lines drawn.
func neural_connections_should_show() -> bool:
	return MappingHoverHold.should_show_connections(_is_volume_moused_over, _shift_pin_holds_connections)


## Keeps mapping lines after the pointer leaves, for as long as Shift stays down.
func set_shift_pin_holds_connections(pinned: bool) -> void:
	if pinned == _shift_pin_holds_connections:
		return
	_shift_pin_holds_connections = pinned
	_sync_connection_visibility()


func _sync_connection_visibility() -> void:
	if neural_connections_should_show():
		_show_neural_connections()
		return
	_hide_neural_connections()


## Marks the lines that hover or a Shift hold still wants as stale. Returns true when this area wants lines.
## The renderer rebuilds once per frame however many areas ask.
func refresh_neural_connections_if_shown() -> bool:
	if is_queued_for_deletion():
		return false
	if not neural_connections_should_show():
		return false
	if _cortical_mapping_blocked_by_live_synapse_inspector():
		return false
	var renderer: Node = _mapping_renderer()
	if renderer == null:
		return false
	if not _are_connections_visible:
		_show_neural_connections()
	renderer.request_refresh()
	return true


## World-space anchors for the Shift-held mapping count buttons, read from the renderer.
func mapping_count_button_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	if not _are_connections_visible or _representing_cortial_area == null:
		return specs
	var renderer: Node = _mapping_renderer_ref.get_ref() if _mapping_renderer_ref != null else null
	if renderer == null:
		return specs
	return renderer.count_button_specs(_representing_cortial_area.cortical_ID)


## Live synapse inspector uses the same view, so area-to-area mapping curves stay hidden.
func _cortical_mapping_blocked_by_live_synapse_inspector() -> bool:
	return BV != null and BV.UI != null and BV.UI.cortical_mapping_suppressed_for_live_synapse_inspector()


## World-space center of this cortical volume (renderer [StaticBody3D]). [UI_BrainMonitor_CorticalArea] is a [Node], not [Node3D], so use this instead of [member Node3D.global_position].
func get_volume_world_center() -> Vector3:
	return _get_cortical_area_center_position()


## World bounds of the cortical volume. Labels and connection curves are not part of this box.
func get_volume_world_aabb() -> AABB:
	var body := _volume_static_body()
	if body == null:
		return AABB()
	var xf := body.global_transform
	var size := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length())
	if size.x + size.y + size.z < 0.01:
		return AABB()
	return AABB(xf.origin - size * 0.5, size)


func _volume_static_body() -> StaticBody3D:
	if _dda_renderer != null and _dda_renderer._static_body != null:
		return _dda_renderer._static_body
	if _directpoints_renderer != null and _directpoints_renderer._static_body != null:
		return _directpoints_renderer._static_body
	return null

## Get the center position of this cortical area in world space
func _get_cortical_area_center_position() -> Vector3:
	# print("     🔍 Getting position for: ", _representing_cortial_area.cortical_ID)  # Suppressed - too frequent
	# print("     🔍 _dda_renderer: ", _dda_renderer != null)  # Suppressed - too frequent  
	# print("     🔍 _directpoints_renderer: ", _directpoints_renderer != null)  # Suppressed - too frequent
	
	if _representing_cortial_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		print("     🔮 MEMORY AREA position retrieval...")
	
	# Use the renderer's static body position as the center
	if _dda_renderer != null and _dda_renderer._static_body != null:
		var pos = _dda_renderer._static_body.global_position
		# print("     ✅ DDA renderer position: ", pos)  # Suppressed - too frequent
		return pos
	elif _directpoints_renderer != null and _directpoints_renderer._static_body != null:
		var pos = _directpoints_renderer._static_body.global_position
		# print("     ✅ DirectPoints renderer position: ", pos)  # Suppressed - too frequent
		return pos
	else:
		print("     ❌ No renderer or static body available for: ", _representing_cortial_area.cortical_ID)
		if _dda_renderer != null:
			print("     🔍 DDA renderer exists but _static_body is: ", _dda_renderer._static_body)
		if _directpoints_renderer != null:
			print("     🔍 DirectPoints renderer exists but _static_body is: ", _directpoints_renderer._static_body)
		return Vector3.ZERO

## Get the center position of another cortical area by finding its renderer in the scene
## [param as_line_source] picks the Outputs-plate copy of a both-way [param area] (a line leaving it).
## Otherwise the Inputs-plate copy is used (a line arriving at it).
func _get_cortical_area_center_position_for_area(area: AbstractCorticalArea, as_line_source: bool = false) -> Vector3:
	# 🚨 FIX: Use main 3D scene's cortical area registry instead of parent searching
	# This fixes connection visualization for I/O areas moved to brain region containers
	
	# Find the main 3D scene by traversing up the tree
	var current_node = self
	var main_3d_scene: UI_BrainMonitor_3DScene = null
	
	while current_node != null:
		current_node = current_node.get_parent()
		if current_node is UI_BrainMonitor_3DScene:
			main_3d_scene = current_node as UI_BrainMonitor_3DScene
			break
	
	if main_3d_scene == null:
		print("   ⚠️ Could not find main 3D scene for cortical area lookup")
		return Vector3.ZERO
	
	# Use the 3D scene's cortical area registry to find the target
	var lookup_area: AbstractCorticalArea = _visual_area_for_connection(area)
	var target_visualization = null
	if as_line_source:
		target_visualization = main_3d_scene.get_output_cortical_area_visualization(lookup_area.cortical_ID)
	else:
		target_visualization = main_3d_scene.get_cortical_area_visualization(lookup_area.cortical_ID)
	
	if target_visualization == null:
		print("   ⚠️ Could not find cortical area visualization for: ", area.cortical_ID)
		return Vector3.ZERO
	
	# Get position from the target's renderer  
	return target_visualization._get_cortical_area_center_position()


## Where lines that arrive at this area end: the Inputs-plate copy.
func _input_anchor_position() -> Vector3:
	if is_output_twin and _representing_cortial_area != null:
		var scene: UI_BrainMonitor_3DScene = _find_3d_scene()
		if scene != null:
			var primary: UI_BrainMonitor_CorticalArea = scene.get_cortical_area_visualization(_representing_cortial_area.cortical_ID)
			if primary != null and primary != self:
				var primary_position: Vector3 = primary._get_cortical_area_center_position()
				if primary_position != Vector3.ZERO:
					return primary_position
	return _get_cortical_area_center_position()


## Where lines that leave this area start: the Outputs-plate copy.
func _output_anchor_position() -> Vector3:
	if not is_output_twin and _representing_cortial_area != null:
		var scene: UI_BrainMonitor_3DScene = _find_3d_scene()
		if scene != null:
			var twin: UI_BrainMonitor_CorticalArea = scene.get_output_twin_visualization(_representing_cortial_area.cortical_ID)
			if twin != null and twin != self:
				var twin_position: Vector3 = twin._get_cortical_area_center_position()
				if twin_position != Vector3.ZERO:
					return twin_position
	return _get_cortical_area_center_position()


func _find_3d_scene() -> UI_BrainMonitor_3DScene:
	var current_node: Node = get_parent()
	while current_node != null:
		if current_node is UI_BrainMonitor_3DScene:
			return current_node as UI_BrainMonitor_3DScene
		current_node = current_node.get_parent()
	return null


## Volume center of [param area] itself. Does not remap internals onto the stamp.
func _get_area_volume_center(area: AbstractCorticalArea) -> Vector3:
	if area == null:
		return Vector3.ZERO
	var current_node = self
	var main_3d_scene: UI_BrainMonitor_3DScene = null
	while current_node != null:
		current_node = current_node.get_parent()
		if current_node is UI_BrainMonitor_3DScene:
			main_3d_scene = current_node as UI_BrainMonitor_3DScene
			break
	if main_3d_scene == null:
		return Vector3.ZERO
	var target_visualization = main_3d_scene.get_cortical_area_visualization(area.cortical_ID)
	if target_visualization == null:
		return Vector3.ZERO
	return target_visualization._get_cortical_area_center_position()


## Stamp label follows the classifier name, not the hidden cortical-area name.
func _bind_classifier_stamp_label(area: AbstractCorticalArea) -> void:
	if area == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return
	var owner: GenomeClassifier = FeagiCore.feagi_local_cache.get_classifier_owning_area(area.cortical_ID)
	if owner == null or not owner.is_stamp_host_id(area.cortical_ID):
		return
	if _directpoints_renderer != null:
		_directpoints_renderer.update_friendly_name(owner.friendly_name)
		if not owner.friendly_name_updated.is_connected(_directpoints_renderer.update_friendly_name):
			owner.friendly_name_updated.connect(_directpoints_renderer.update_friendly_name)
	if _dda_renderer != null:
		_dda_renderer.update_friendly_name(owner.friendly_name)
		if not owner.friendly_name_updated.is_connected(_dda_renderer.update_friendly_name):
			owner.friendly_name_updated.connect(_dda_renderer.update_friendly_name)


## Hidden internals draw on the stamp. The class-map twin stays its own volume.
func _visual_area_for_connection(area: AbstractCorticalArea) -> AbstractCorticalArea:
	if area == null:
		return area
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return area
	var resolved: GenomeObject = GenomeClassifier.resolve_visual_connectable(
		area, FeagiCore.feagi_local_cache.classifiers
	)
	if resolved is AbstractCorticalArea:
		return resolved as AbstractCorticalArea
	if resolved is GenomeClassifier:
		var stamp: AbstractCorticalArea = (resolved as GenomeClassifier).get_stamp_area()
		if stamp != null:
			return stamp
	return area


func _is_hidden_classifier_internal_mapping(source: AbstractCorticalArea, destination: AbstractCorticalArea) -> bool:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	return GenomeClassifier.is_internal_only_classifier_mapping(source, destination, FeagiCore.feagi_local_cache.classifiers)


## World-space center of a voxel given FEAGI neuron coordinates (same convention as hover highlighting).
func feagi_voxel_center_world_position(feagi_coord: Vector3i) -> Vector3:
	if _dda_renderer != null:
		return _dda_renderer.feagi_neuron_coordinate_to_world_center(feagi_coord)
	if _directpoints_renderer != null:
		return _directpoints_renderer.feagi_neuron_coordinate_to_world_center(feagi_coord)
	return Vector3.ZERO

## Single Bezier arc for voxel-level synapse preview (reuses cortical connection styling; no genome mapping set).
## Includes directional pulse circles; tween callback self-terminates if nodes are freed by overlay clear.
## `start_world` / `end_world` are positions in the **parent's local space** (Brain Monitor uses `_node_3D_root.to_local(global)`).
func create_voxel_level_synapse_visualization_curve(
	start_world: Vector3,
	end_world: Vector3,
	line_id: StringName,
	is_inhibitory: bool,
	min_arc_height: float = 0.0
) -> Node3D:
	return _create_connection_curve_variant(start_world, end_world, line_id, is_inhibitory, 0.4, min_arc_height)

## Single solid Bezier arc with travelling pulses. Only the voxel synapse inspector draws this way;
## area-to-area mapping lines are drawn by [UI_BrainMonitor_MappingCurveRenderer].
## arc_height_multiplier controls the curve bend height relative to distance (e.g. 0.4 = 40% of distance).
func _create_connection_curve_variant(
	start_pos: Vector3,
	end_pos: Vector3,
	connection_id: StringName,
	is_inhibitory: bool,
	arc_height_multiplier: float,
	min_arc_height: float = 0.0
) -> Node3D:
	var connection_node = Node3D.new()
	connection_node.name = ("INH_STD_" if is_inhibitory else "EXC_STD_") + connection_id
	var distance = (end_pos - start_pos).length()
	var arc_height = distance * arc_height_multiplier
	if min_arc_height > 0.0:
		arc_height = maxf(arc_height, min_arc_height)
	var control_point = (start_pos + end_pos) / 2.0 + Vector3(0, arc_height, 0)
	connection_node.set_meta(META_CURVE_ANCHOR, _quadratic_bezier(start_pos, control_point, end_pos, 0.5))
	var curve_points: Array[Vector3] = []
	var num_segments = 12
	var segment_material = _create_curve_material(is_inhibitory)
	for i in range(num_segments):
		var point1 = _quadratic_bezier(start_pos, control_point, end_pos, float(i) / float(num_segments))
		var point2 = _quadratic_bezier(start_pos, control_point, end_pos, float(i + 1) / float(num_segments))
		if i == 0:
			curve_points.append(point1)
		curve_points.append(point2)
		connection_node.add_child(_create_curve_segment(point1, point2, i, segment_material))
	_create_pulse_animation(connection_node, curve_points, connection_id, is_inhibitory)
	return connection_node

## Calculate point on quadratic Bezier curve
func _quadratic_bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	var u = 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2

## Create a single segment of the curve
func _create_curve_segment(start_pos: Vector3, end_pos: Vector3, segment_index: int, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "CurveSegment_" + str(segment_index)
	
	# Calculate segment properties
	var direction = (end_pos - start_pos)
	var segment_length = direction.length()
	var center_pos = (start_pos + end_pos) / 2.0
	
	# Create cylinder mesh for this segment
	var cylinder_mesh = CylinderMesh.new()
	cylinder_mesh.top_radius = 0.15  # Thinner for elegant curve
	cylinder_mesh.bottom_radius = 0.15
	cylinder_mesh.height = segment_length
	cylinder_mesh.radial_segments = 6
	cylinder_mesh.rings = 1
	
	mesh_instance.mesh = cylinder_mesh
	mesh_instance.position = center_pos
	
	# Rotate segment to align with direction
	if direction.length() > 0.001:
		var normalized_direction = direction.normalized()
		var up_vector = Vector3.UP
		if abs(normalized_direction.dot(Vector3.UP)) > 0.9:
			up_vector = Vector3.FORWARD
		
		var right_vector = up_vector.cross(normalized_direction).normalized()
		var corrected_up = normalized_direction.cross(right_vector).normalized()
		var basis = Basis(right_vector, normalized_direction, corrected_up)
		mesh_instance.basis = basis
	
	mesh_instance.material_override = material
	return mesh_instance

## Create material for curve segments based on inhibitory/excitatory properties
func _create_curve_material(is_inhibitory: bool = false, is_episodic: bool = false) -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	
	if is_episodic:
		# Episodic connections - Yellow
		material.albedo_color = Color(1.0, 0.92, 0.15, 0.9)
		material.emission = Color(0.95, 0.8, 0.05)
	elif is_inhibitory:
		# Inhibitory connections - Red color
		material.albedo_color = Color(1.0, 0.2, 0.2, 0.9)  # Bright red
		material.emission = Color(0.8, 0.1, 0.1)
	else:
		# Excitatory (non-inhibitory) connections - Green color
		material.albedo_color = Color(0.2, 1.0, 0.3, 0.9)  # Bright green
		material.emission = Color(0.1, 0.8, 0.2)
	
	material.emission_enabled = true
	material.emission_energy = 2.0
	material.flags_unshaded = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

## Create pulse animation along the curve
## [param pulse_albedo] / [param pulse_emission] default to white (regular synapse connections); associative arcs pass red.
func _create_pulse_animation(
	curve_node: Node3D,
	curve_points: Array[Vector3],
	connection_id: StringName,
	is_inhibitory: bool = false,
	pulse_albedo: Color = Color(1.0, 1.0, 1.0, 0.8),
	pulse_emission: Color = Color(1.0, 1.0, 1.0),
	pulse_travel_time_sec: float = 2.0
) -> void:
	if curve_points.is_empty():
		return
	
	# Create multiple pulse spheres for continuous animation
	var num_pulses = 3  # Multiple pulses traveling at once
	
	for pulse_index in range(num_pulses):
		# Create a glowing pulse sphere
		var pulse_sphere = MeshInstance3D.new()
		pulse_sphere.name = "Pulse_" + str(pulse_index)
		
		# Create sphere mesh
		var sphere_mesh = SphereMesh.new()
		sphere_mesh.radius = 0.3
		sphere_mesh.height = 0.6
		sphere_mesh.radial_segments = 8
		sphere_mesh.rings = 4
		pulse_sphere.mesh = sphere_mesh
		
		# Create bright pulsing material (white by default; red for associative direction pulses)
		var pulse_material = StandardMaterial3D.new()
		pulse_material.albedo_color = pulse_albedo
		pulse_material.emission = pulse_emission
		
		pulse_material.emission_enabled = true
		pulse_material.emission_energy = 4.0
		pulse_material.flags_unshaded = true
		pulse_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pulse_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD  # Additive for glow
		pulse_sphere.material_override = pulse_material
		
		# Start pulse at beginning of curve
		pulse_sphere.position = curve_points[0]
		curve_node.add_child(pulse_sphere)
		# Initial distance-based scaling
		_apply_distance_scale_to_pulse(pulse_sphere)
		
		# Create animation tween
		# Bound to the node it animates (not self) so it dies with that node; the node may not be in the tree yet, so bind_node is used instead of Node.create_tween().
		var pulse_tween = create_tween().bind_node(pulse_sphere)
		pulse_tween.set_loops()  # Infinite loop
		_pulse_tweens.append(pulse_tween)
		
		# Stagger the pulses so they don't all start together
		var delay = pulse_index * 0.5  # 0.5 second delay between pulses
		var travel_time: float = pulse_travel_time_sec
		
		# Add initial delay for staggering
		if delay > 0:
			pulse_tween.tween_interval(delay)
		
		# Animate the pulse along the curve points (callable variable avoids multiline-lambda + comma parse issues)
		var pulse_cb = func(progress: float):
			var point_index = int(progress * (curve_points.size() - 1))
			var local_progress = (progress * (curve_points.size() - 1)) - point_index
			
			# Interpolate between current and next point
			if point_index < curve_points.size() - 1:
				var current_point = curve_points[point_index]
				var next_point = curve_points[point_index + 1]
				pulse_sphere.position = current_point.lerp(next_point, local_progress)
			else:
				pulse_sphere.position = curve_points[-1]  # End point
			# Update size relative to camera distance while moving
			_apply_distance_scale_to_pulse(pulse_sphere)
			
			# Pulse the glow intensity
			var glow_intensity = 3.0 + sin(Time.get_ticks_msec() / 100.0) * 1.5
			pulse_material.emission_energy = glow_intensity
		
		pulse_tween.tween_method(pulse_cb, 0.0, 1.0, travel_time)
		
		# Add a brief pause at the end before restarting
		pulse_tween.tween_interval(0.3)

## Vertical offsets for coexisting recursive-loop polarities.
static func recursive_loop_height_offsets(polarity_count: int) -> Array[float]:
	return MappingCurveRenderer.recursive_loop_height_offsets(polarity_count)


## Check if a cortical area should use PNG icon rendering
func _should_use_png_icon(area: AbstractCorticalArea) -> bool:
	# Check for special core areas (supports both old and new formats)
	if AbstractCorticalArea.is_death_area(area.cortical_ID):
		return true
	
	# Add more cortical area IDs here that should use PNG icons (using old format for now)
	var png_icon_areas = ["_health", "_energy", "_status"]  # Expandable list
	return area.cortical_ID in png_icon_areas

## Cleanup method to disconnect signals and prevent memory leaks
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_hide_neural_connections()
		_cleanup_cache_connections()
	elif what == NOTIFICATION_PARENTED:
		# Apply the hover-only title rule once this area is in the tree.
		if not _friendly_name_refresh_pending:
			_friendly_name_refresh_pending = true
			call_deferred("_update_friendly_name_label_visibility_for_hover")

func _cleanup_cache_connections() -> void:
	# Disconnect cache reload signal
	if FeagiCore.feagi_local_cache:
		var cache = FeagiCore.feagi_local_cache
		if cache.genome_cache_replaced.is_connected(_on_cache_reloaded):
			cache.genome_cache_replaced.disconnect(_on_cache_reloaded)
		if cache.mappings_reloaded.is_connected(_on_cache_reloaded):
			cache.mappings_reloaded.disconnect(_on_cache_reloaded)
		if cache.cortical_areas_reloaded.is_connected(_on_cache_reloaded):
			cache.cortical_areas_reloaded.disconnect(_on_cache_reloaded)
		if cache.brain_regions_reloaded.is_connected(_on_cache_reloaded):
			cache.brain_regions_reloaded.disconnect(_on_cache_reloaded)
	
	# Disconnect mapping change signals if cortical area still exists
	if _representing_cortial_area:
		if _representing_cortial_area.afferent_input_cortical_area_added.is_connected(_on_mapping_changed):
			_representing_cortial_area.afferent_input_cortical_area_added.disconnect(_on_mapping_changed)
		if _representing_cortial_area.afferent_input_cortical_area_removed.is_connected(_on_mapping_changed):
			_representing_cortial_area.afferent_input_cortical_area_removed.disconnect(_on_mapping_changed)
		if _representing_cortial_area.efferent_input_cortical_area_added.is_connected(_on_mapping_changed):
			_representing_cortial_area.efferent_input_cortical_area_added.disconnect(_on_mapping_changed)
		if _representing_cortial_area.efferent_input_cortical_area_removed.is_connected(_on_mapping_changed):
			_representing_cortial_area.efferent_input_cortical_area_removed.disconnect(_on_mapping_changed)
		if _representing_cortial_area.recursive_cortical_area_added.is_connected(_on_mapping_changed):
			_representing_cortial_area.recursive_cortical_area_added.disconnect(_on_mapping_changed)
		if _representing_cortial_area.recursive_cortical_area_removed.is_connected(_on_mapping_changed):
			_representing_cortial_area.recursive_cortical_area_removed.disconnect(_on_mapping_changed)
		if _representing_cortial_area.coordinates_3D_updated.is_connected(_refresh_io_direction_indicator):
			_representing_cortial_area.coordinates_3D_updated.disconnect(_refresh_io_direction_indicator)
		if _representing_cortial_area.dimensions_3D_updated.is_connected(_refresh_io_direction_indicator):
			_representing_cortial_area.dimensions_3D_updated.disconnect(_refresh_io_direction_indicator)

#region Cache Event Handlers

## Called when the cache is reloaded to refresh connection curves
func _on_cache_reloaded() -> void:
	# A node being torn down during a cache rebuild must not enqueue more deferred work:
	# the queued callable would target a freed object once queue_free completes.
	if is_queued_for_deletion():
		return
	# If we're currently showing connections, refresh them with updated cache data
	refresh_neural_connections_if_shown()
	# Defer the IO indicator refresh; during genome reload hundreds of cache signals
	# fire per area, so batching into one deferred call prevents queue saturation.
	if not _io_indicator_refresh_pending:
		_io_indicator_refresh_pending = true
		call_deferred("_refresh_io_direction_indicator")

## Called when mapping connections change in real-time
func _on_mapping_changed(_area = null, _mapping_set = null) -> void:
	if is_queued_for_deletion():
		return
	# If we're currently showing connections, refresh them immediately
	refresh_neural_connections_if_shown()
	# Defer the IO indicator refresh; during genome load thousands of mapping-change
	# signals can fire across all areas in one frame. One deferred call per area is enough.
	if not _io_indicator_refresh_pending:
		_io_indicator_refresh_pending = true
		call_deferred("_refresh_io_direction_indicator")
		
#endregion
