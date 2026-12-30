extends Node
class_name UI_BrainMonitor_VoxelSynapses
## Lines from an inspected neuron to the neurons it is connected to.

## Voxel Inspector: arcs from inspected voxel to peer voxels (reuses cortical connection curve materials).
var _voxel_synapse_curve_nodes: Array[Node3D] = []
## Parent for voxel synapse curves only; excluded from _compute_world_aabb so framing stays on regions/cortical areas.
var _voxel_synapse_overlay: Node3D = null

var _scene: UI_BrainMonitor_3DScene = null
var _drawn_from: Dictionary = {} ## the answer of FEAGI that the lines on screen show
var _redraw_queued: bool = false


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "VoxelSynapses"
	_scene = scene


func _ensure_voxel_synapse_overlay() -> Node3D:
	if _voxel_synapse_overlay != null and is_instance_valid(_voxel_synapse_overlay):
		return _voxel_synapse_overlay
	if _scene._node_3D_root == null:
		return null
	var overlay := Node3D.new()
	overlay.name = "VoxelSynapseOverlay"
	overlay.set_meta("bv_exclude_from_scene_aabb", true)
	_scene._node_3D_root.add_child(overlay)
	_voxel_synapse_overlay = overlay
	return overlay


## Something moved: the lines go with it.
func request_redraw() -> void:
	if not _drawn_from.is_empty() and not _redraw_queued:
		_redraw_queued = true
		_redraw.call_deferred()


func _redraw() -> void:
	_redraw_queued = false
	if not _drawn_from.is_empty() and is_inside_tree():
		rebuild_voxel_synapse_visualization_from_api_payload(_drawn_from)


func clear_voxel_synapse_visualization() -> void:
	_drawn_from = {}
	for n in _voxel_synapse_curve_nodes:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_voxel_synapse_curve_nodes.clear()


## JSON numbers are often float (e.g. 3.0); coerce so voxel indices match the genome volume.
func _synapse_payload_coord_to_int(v: Variant) -> int:
	if v == null:
		return 0
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT:
		return int(round(v))
	if typeof(v) == TYPE_STRING:
		return int(round(String(v).to_float()))
	return int(round(float(v)))


func _psp_byte_is_inhibitory(psp_value: Variant) -> bool:
	var p: int = int(round(float(psp_value)))
	p = p & 0xFF
	if p >= 128:
		p -= 256
	return p < 0


## Inhibitory/excitatory classification for voxel synapse visuals.
## FEAGI payloads may encode inhibition via `synapse_type` (authoritative), while PSP can stay positive.
func _synapse_is_inhibitory(syn: Dictionary) -> bool:
	if syn.has("synapse_type"):
		var st: int = _synapse_payload_coord_to_int(syn.get("synapse_type", 0))
		# FEAGI convention: 0 = excitatory, 1 = inhibitory
		if st == 1:
			return true
		if st == 0:
			return false
	return _psp_byte_is_inhibitory(syn.get("postsynaptic_potential", 0))


func _voxel_synapses_array_from_payload(v: Variant) -> Array:
	if v is Array:
		return v
	return []


## Extract queried voxel coordinate from payload.
## Prefer `voxel_coordinate` (canonical API response field), then fall back to top-level x/y/z.
func _payload_query_voxel_coord(d: Dictionary) -> Vector3i:
	var vc_raw: Variant = d.get("voxel_coordinate", null)
	if vc_raw is Array:
		var vc: Array = vc_raw
		if vc.size() >= 3:
			return Vector3i(
				_synapse_payload_coord_to_int(vc[0]),
				_synapse_payload_coord_to_int(vc[1]),
				_synapse_payload_coord_to_int(vc[2])
			)
	return Vector3i(
		_synapse_payload_coord_to_int(d.get("x", 0)),
		_synapse_payload_coord_to_int(d.get("y", 0)),
		_synapse_payload_coord_to_int(d.get("z", 0))
	)


## Extract a neuron coordinate from one entry in `neurons[]`; fallback to `default_coord` if fields are missing.
func _payload_neuron_coord(nd: Dictionary, default_coord: Vector3i) -> Vector3i:
	if nd.has("x") and nd.has("y") and nd.has("z"):
		return Vector3i(
			_synapse_payload_coord_to_int(nd.get("x", default_coord.x)),
			_synapse_payload_coord_to_int(nd.get("y", default_coord.y)),
			_synapse_payload_coord_to_int(nd.get("z", default_coord.z))
		)
	return default_coord


## Builds arcs from `/v1/cortical_area/voxel_neurons` JSON: outgoing from query voxel to targets, incoming from sources to query voxel.
func rebuild_voxel_synapse_visualization_from_api_payload(d: Dictionary) -> void:
	clear_voxel_synapse_visualization()
	var q_cid: String = str(d.get("cortical_id", ""))
	if q_cid.is_empty():
		return
	var q_viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(q_cid)
	if q_viz == null:
		return
	var q_coord: Vector3i = _payload_query_voxel_coord(d)
	var qx: int = q_coord.x
	var qy: int = q_coord.y
	var qz: int = q_coord.z
	var overlay := _ensure_voxel_synapse_overlay()
	if overlay == null:
		return
	_drawn_from = d
	var line_idx: int = 0
	var neurons_raw: Variant = d.get("neurons", [])
	if not (neurons_raw is Array):
		return
	for neuron in neurons_raw:
		if not (neuron is Dictionary):
			continue
		var nd: Dictionary = neuron
		var neuron_coord: Vector3i = _payload_neuron_coord(nd, Vector3i(qx, qy, qz))
		var neuron_world: Vector3 = q_viz.feagi_voxel_center_world_position(neuron_coord)
		for syn in _voxel_synapses_array_from_payload(nd.get("outgoing_synapses")):
			if syn is Dictionary:
				_add_one_voxel_synapse_line(q_viz, neuron_world, syn as Dictionary, true, line_idx, overlay)
				line_idx += 1
		for syn in _voxel_synapses_array_from_payload(nd.get("incoming_synapses")):
			if syn is Dictionary:
				_add_one_voxel_synapse_line(q_viz, neuron_world, syn as Dictionary, false, line_idx, overlay)
				line_idx += 1


func _add_one_voxel_synapse_line(
	query_viz: UI_BrainMonitor_CorticalArea,
	query_world: Vector3,
	syn: Dictionary,
	is_outgoing: bool,
	line_idx: int,
	parent_3d: Node3D
) -> void:
	var peer_cid: String
	var px: int
	var py: int
	var pz: int
	if is_outgoing:
		peer_cid = str(syn.get("target_cortical_id", "")).strip_edges()
		px = _synapse_payload_coord_to_int(syn.get("target_x", 0))
		py = _synapse_payload_coord_to_int(syn.get("target_y", 0))
		pz = _synapse_payload_coord_to_int(syn.get("target_z", 0))
	else:
		peer_cid = str(syn.get("source_cortical_id", "")).strip_edges()
		px = _synapse_payload_coord_to_int(syn.get("source_x", 0))
		py = _synapse_payload_coord_to_int(syn.get("source_y", 0))
		pz = _synapse_payload_coord_to_int(syn.get("source_z", 0))
	if peer_cid.is_empty():
		return
	var query_cid: String = ""
	if query_viz.cortical_area != null:
		query_cid = String(query_viz.cortical_area.cortical_ID)
	var peer_viz: UI_BrainMonitor_CorticalArea = query_viz if peer_cid == query_cid else _scene.get_cortical_area_visualization(peer_cid)
	if peer_viz == null:
		return
	var peer_world: Vector3 = peer_viz.feagi_voxel_center_world_position(Vector3i(px, py, pz))
	var start_w: Vector3
	var end_w: Vector3
	if is_outgoing:
		start_w = query_world
		end_w = peer_world
	else:
		start_w = peer_world
		end_w = query_world
	# Build voxel synapse curves in world-space (top_level) so parent transform changes cannot skew endpoints.
	var start_p: Vector3 = start_w
	var end_p: Vector3 = end_w
	if start_p.distance_squared_to(end_p) < 1e-8:
		# Same voxel (self-synapse): short vertical stub so the Bezier pipeline stays non-degenerate.
		end_p = start_w + Vector3(0.0, 0.4, 0.0)
	var is_inhibitory: bool = _synapse_is_inhibitory(syn)
	var dir_tag: String = "out" if is_outgoing else "in"
	var line_id: StringName = StringName("VS_%d_%s" % [line_idx, dir_tag])
	# Same Bezier arc for intra-area (recursive) and inter-area: voxel center to voxel center.
	var curve: Node3D = query_viz.create_voxel_level_synapse_visualization_curve(start_p, end_p, line_id, is_inhibitory, 0.0)
	curve.top_level = true
	parent_3d.add_child(curve)
	_voxel_synapse_curve_nodes.append(curve)
