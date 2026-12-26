extends Node
class_name UI_BrainMonitor_QuickConnectGuide
## The curve from a chosen area to the pointer, or to the area under it, while the user picks what to connect.
## In a split view the other scene draws the second half, the bridge.

const QC_GUIDE_SEGMENTS: int = 12
var _qc_guide_mesh: CylinderMesh = null
var _qc_guide_active: bool = false
var _qc_guide_node: Node3D = null
var _qc_guide_start: Vector3 = Vector3.ZERO
var _qc_guide_material: StandardMaterial3D = null
var _qc_guide_radius_thin: float = 0.10
var _qc_guide_radius_thick: float = 0.25
var _qc_guide_current_radius: float = 0.10
var _qc_guide_max_distance: float = 300.0
var _qc_guide_min_distance: float = 0.05
var _qc_guide_max_arc_height: float = 60.0
var _qc_guide_max_distance_off_target: float = 80.0
var _qc_guide_max_distance_on_target: float = 300.0
var _qc_guide_off_target_depth: float = 60.0
var _qc_bridge_off_target_depth: float = 150.0
var _qc_last_mouse_entry_pos: Vector2 = Vector2.ZERO
## Classifier destination: hold the guide end on the stamp center instead of the mouse.
var _qc_guide_end_locked: bool = false
var _qc_guide_locked_end: Vector3 = Vector3.ZERO
## Split view: the scene that shows the classifier holds the bridge end on the stamp.
var _qc_bridge_end_locked: bool = false
var _qc_bridge_locked_end: Vector3 = Vector3.ZERO
# Bridge segment for cross-view (split-screen) continuation
var _qc_bridge_active: bool = false
var _qc_bridge_node: Node3D = null
var _qc_bridge_start: Vector3 = Vector3.ZERO

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "QuickConnectGuide"
	_scene = scene


#region Quick Connect Guide Curve
## Starts a live curved guide from a source cortical area's center to the mouse pointer
func start_quick_connect_guide(source_area: AbstractCorticalArea) -> void:
	"""
	Start rendering a 3D curved guide line from the given source cortical area's center.
	The guide's end will follow the mouse tip using world ray hits while active.
	"""
	if source_area == null:
		return
	# Resolve the cortical area's visualization in this brain monitor
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(source_area.cortical_ID)
	if viz == null:
		return
	# Compute world-space start at the cortical area's center
	var start_pos: Vector3 = viz._get_cortical_area_center_position()
	if start_pos == Vector3.ZERO:
		return
	# Reset any previous guide
	stop_quick_connect_guide()
	_qc_guide_start = start_pos
	_qc_guide_node = Node3D.new()
	_qc_guide_node.name = "QC_Guide"
	_scene._node_3D_root.add_child(_qc_guide_node)
	# Create (once) a neutral, bright material similar to our connection visuals
	if _qc_guide_material == null:
		_qc_guide_material = _create_qc_guide_material()
	_qc_guide_active = true
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	# Initialize with a tiny segment to avoid a frame of emptiness
	update_quick_connect_guide(_qc_guide_start)


## Updates the live guide's end position; call on hover world hit updates.
## [param preserve_end] keeps a classifier stamp anchor from being shortened by the distance cap.
func update_quick_connect_guide(end_pos: Vector3, preserve_end: bool = false) -> void:
	"""
	Update the guide curve end point. No-ops if guide is not active.
	"""
	if not _qc_guide_active or _qc_guide_node == null:
		return
	_draw_qc_curve(_qc_guide_node, _qc_guide_start, end_pos, preserve_end or _qc_guide_end_locked)


## Hold the quick-connect end on [param area]'s volume center (the classifier stamp).
## Returns true when this scene has that volume. The source scene locks its guide;
## a split-view scene locks the bridge that continues into it.
func stick_quick_connect_end_to_area(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	var viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(area.cortical_ID)
	if viz == null:
		return false
	var end_pos: Vector3 = viz.get_volume_world_center()
	if not _qc_guide_active:
		return false
	_qc_guide_end_locked = true
	_qc_guide_locked_end = end_pos
	_qc_guide_current_radius = _qc_guide_radius_thick
	_set_quick_connect_guide_color(true)
	update_quick_connect_guide(end_pos, true)
	return true


## Drop a classifier end lock. The source guide is freed separately by [method stop_quick_connect_guide].
func release_quick_connect_end_stick() -> void:
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	_qc_bridge_end_locked = false
	_qc_bridge_locked_end = Vector3.ZERO
	if not _qc_guide_active:
		_clear_bridge_segment()


## Stops and clears the live guide curve if present
func stop_quick_connect_guide() -> void:
	"""
	Stop rendering the guide and free any guide nodes.
	"""
	_qc_guide_end_locked = false
	_qc_guide_locked_end = Vector3.ZERO
	_qc_bridge_end_locked = false
	_qc_bridge_locked_end = Vector3.ZERO
	if _qc_guide_node != null:
		_qc_guide_node.queue_free()
		_qc_guide_node = null
	_qc_guide_active = false
	_clear_bridge_segment()


## Draws the arc from start to end into [param node]. Its segments are made once and then only moved.
## [param preserve_end] leaves the endpoint on a classifier stamp instead of clamping it short.
func _draw_qc_curve(node: Node3D, start_pos: Vector3, end_pos: Vector3, preserve_end: bool = false) -> void:
	var raw_direction := end_pos - start_pos
	var raw_length := raw_direction.length()
	var distance: float = raw_length if preserve_end else clampf(raw_length, _qc_guide_min_distance, _qc_guide_max_distance)
	if not preserve_end and raw_length > distance: # avoid runaway curves
		end_pos = start_pos + raw_direction.normalized() * distance
	# Limit arc height and keep it proportional for near distances
	var arc_height := clampf(distance * 0.35, 0.5, _qc_guide_max_arc_height)
	var control := (start_pos + end_pos) / 2.0 + Vector3(0.0, arc_height, 0.0)
	if _qc_guide_mesh == null:
		_qc_guide_mesh = CylinderMesh.new() # radius and height 1, scaled per segment
		_qc_guide_mesh.top_radius = 1.0
		_qc_guide_mesh.bottom_radius = 1.0
		_qc_guide_mesh.height = 1.0
		_qc_guide_mesh.radial_segments = 6
		_qc_guide_mesh.rings = 1
	while node.get_child_count() < QC_GUIDE_SEGMENTS:
		var segment := MeshInstance3D.new()
		segment.mesh = _qc_guide_mesh
		segment.material_override = _qc_guide_material
		node.add_child(segment)
	var from := start_pos
	for i in QC_GUIDE_SEGMENTS:
		var to := _quadratic_bezier(start_pos, control, end_pos, float(i + 1) / QC_GUIDE_SEGMENTS)
		(node.get_child(i) as MeshInstance3D).transform = _qc_segment_transform(from, to, _qc_guide_current_radius)
		from = to


## A radius 1, height 1 cylinder stretched between two points.
static func _qc_segment_transform(from: Vector3, to: Vector3, radius: float) -> Transform3D:
	var direction := to - from
	var length := maxf(0.001, direction.length())
	var along := direction / length if direction.length() > 0.001 else Vector3.UP
	var side := (Vector3.FORWARD if absf(along.dot(Vector3.UP)) > 0.9 else Vector3.UP).cross(along).normalized()
	return Transform3D(Basis(side * radius, along * length, side.cross(along) * radius), (from + to) / 2.0)


## Internal: material for the guide (neutral bright, semi-transparent)
func _create_qc_guide_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	m.emission = Color(0.9, 0.9, 0.9)
	m.emission_enabled = true
	m.emission_energy_multiplier = 2.4
	m.flags_unshaded = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Bridge: create or update a segment from a local start to the current endpoint
func _update_or_create_bridge_segment(start_pos: Vector3, end_pos: Vector3) -> void:
	if _qc_bridge_node == null:
		_qc_bridge_node = Node3D.new()
		_qc_bridge_node.name = "QC_Bridge"
		_scene._node_3D_root.add_child(_qc_bridge_node)
	# Ensure we have a white guide material in this scene too
	if _qc_guide_material == null:
		_qc_guide_material = _create_qc_guide_material()
	_qc_bridge_active = true
	_draw_qc_curve(_qc_bridge_node, start_pos, end_pos, _qc_bridge_end_locked)


## Bridge: clear if exists
func _clear_bridge_segment() -> void:
	if _qc_bridge_node != null:
		_qc_bridge_node.queue_free()
		_qc_bridge_node = null
	_qc_bridge_active = false


## Internal: set color of guide based on hover validity (green on cortical, red otherwise)
func _set_quick_connect_guide_color(is_valid_target: bool) -> void:
	if _qc_guide_material == null:
		return
	# Adjust thickness instead of color to avoid confusion with conn. semantics
	_qc_guide_current_radius = _qc_guide_radius_thick if is_valid_target else _qc_guide_radius_thin
	# Optionally add a subtle emission change for feedback without semantic color
	_qc_guide_material.emission_energy = 3.0 if is_valid_target else 2.2


## Internal: quadratic Bézier interpolation used for the arc
func _quadratic_bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	# Guard against out-of-range t values due to float inaccuracy
	var tt: float = float(clamp(t, 0.0, 1.0))
	var u: float = 1.0 - tt
	return u * u * p0 + 2.0 * u * tt * p1 + tt * tt * p2
