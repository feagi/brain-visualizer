extends Node3D
## Draws every Brain Monitor mapping line from a handful of MultiMesh instances, one per curve.
## One renderer per 3D scene. The scene collects each directed mapping once (key "source>destination")
## and hands it over as an entry. Hover, a Shift hold and the connection inspector only change which
## entries are drawn. All motion (pulses, dash wave, electric jitter) runs in the shaders from TIME.
##
## Entry (Dictionary, see [method make_entry]): key, src_id, dst_id, dst_vis_id, start, end, recursive,
## plastic, arc, reciprocal, assoc, polarities, reward, pain, count, source, destination.
## Lines are opaque and unshaded at every count. The node must sit under an identity transform:
## it is top_level and positions are world coordinates.

const MappingHoverHold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")
const CURVE_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurve.gdshader")
const PULSE_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingPulse.gdshader")

const FLOATS_PER_INSTANCE: int = 20  # 12 transform + 4 colour + 4 custom
const FLOATS_PER_TAP: int = 16  # 12 transform + 4 colour
const TUBE_RADIUS: float = 0.15
const PLASTIC_TUBE_RADIUS: float = 0.09
const AABB_MARGIN: float = 8.0
const LOOP_RADIUS: float = 3.0
const LOOP_HEIGHT_BASE: float = 2.0
## associative_memory electric arc: run motion at half frequency vs other electric arcs.
const ASSOCIATIVE_ARC_FREQ_SCALE: float = 0.5
const ASSOCIATIVE_PULSE_COLOR: Color = Color(1.0, 0.18, 0.18, 0.88)
const REGULAR_PULSE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.8)
const EXCITATORY_COLOR: Color = Color(0.3, 1.0, 0.45, 1.0)
const INHIBITORY_COLOR: Color = Color(1.0, 0.25, 0.25, 1.0)
const EPISODIC_COLOR: Color = Color(1.0, 0.92, 0.2, 1.0)
const ARC_EXCITATORY_COLOR: Color = Color(0.4, 0.9, 1.0, 1.0)
const ARC_INHIBITORY_COLOR: Color = Color(0.9, 0.4, 1.0, 1.0)
const ARC_EPISODIC_COLOR: Color = Color(1.0, 0.9, 0.15, 1.0)
const RSTDP_TAP_LENGTH: float = 1.6
const RSTDP_TAP_RADIUS: float = 0.18
const RSTDP_TAP_REWARD_COLOR: Color = Color(0.18, 1.0, 0.45, 1.0)
const RSTDP_TAP_PUNISHMENT_COLOR: Color = Color(1.0, 0.20, 0.30, 1.0)

const STYLE_SOLID: float = 0.0
const STYLE_PLASTIC: float = 1.0
const STYLE_ARC: float = 2.0
const STYLE_LOOP: float = 3.0
const STYLE_PLASTIC_LOOP: float = 4.0

## Returns the entries to draw when the renderer needs fresh data. Left invalid when entries are set by hand.
var entries_provider: Callable = Callable()
## True while every mapping is drawn (connection inspector latched).
var show_all: bool = false:
	set(value):
		if value == show_all:
			return
		show_all = value
		_request_rebuild()
## True while the live synapse inspector hides area-to-area lines.
var suppressed: bool = false:
	set(value):
		if value == suppressed:
			return
		suppressed = value
		_request_rebuild()

var _entries: Array = []
var _by_key: Dictionary = {}
var _requests: Dictionary = {}  # requester instance id -> cortical id
var _area_refcount: Dictionary = {}  # cortical id -> number of requesters
var _entries_dirty: bool = true
var _rebuild_dirty: bool = false
var _visible_keys: Array = []
var _rebuild_count: int = 0
var _last_build_usec: int = 0

var _std_mm: MultiMeshInstance3D
var _arc_mm: MultiMeshInstance3D
var _pulse_mm: MultiMeshInstance3D
var _stem_mm: MultiMeshInstance3D
var _bulb_mm: MultiMeshInstance3D


func _init() -> void:
	name = "MappingCurveRenderer"
	top_level = true
	set_process(false)
	var curve_material := ShaderMaterial.new()
	curve_material.shader = CURVE_SHADER
	var pulse_material := ShaderMaterial.new()
	pulse_material.shader = PULSE_SHADER
	var tap_material := StandardMaterial3D.new()
	tap_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tap_material.vertex_color_use_as_albedo = true
	_std_mm = _make_mm("Tubes", _make_tube_mesh(16, 5), curve_material, true)
	_arc_mm = _make_mm("ElectricArcs", _make_tube_mesh(40, 4), curve_material, true)
	_pulse_mm = _make_mm("Pulses", _make_pulse_mesh(), pulse_material, true)
	var stem := CylinderMesh.new()
	stem.top_radius = RSTDP_TAP_RADIUS
	stem.bottom_radius = RSTDP_TAP_RADIUS
	stem.height = RSTDP_TAP_LENGTH
	stem.radial_segments = 8
	stem.rings = 1
	var bulb := SphereMesh.new()
	bulb.radius = RSTDP_TAP_RADIUS * 1.8
	bulb.height = bulb.radius * 2.0
	bulb.radial_segments = 12
	bulb.rings = 8
	_stem_mm = _make_mm("TapStems", stem, tap_material, false)
	_bulb_mm = _make_mm("TapBulbs", bulb, tap_material, false)


func _make_mm(node_name: String, mesh: Mesh, material: Material, custom_data: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom_data
	mm.mesh = mesh
	mm.instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	add_child(node)
	return node


## Unit tube along z in [0, 1]; x and y hold the unit ring that the shader scales and orients.
static func _make_tube_mesh(segments: int, radial: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(segments + 1):
		var t: float = float(i) / float(segments)
		for j in range(radial):
			var phi: float = TAU * float(j) / float(radial)
			verts.append(Vector3(cos(phi), sin(phi), t))
	for i in range(segments):
		for j in range(radial):
			var a: int = i * radial + j
			var b: int = i * radial + (j + 1) % radial
			var c: int = (i + 1) * radial + j
			var d: int = (i + 1) * radial + (j + 1) % radial
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Three unit spheres in one mesh. UV.x is the pulse index (0, 1, 2).
static func _make_pulse_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var segs: int = 6
	var rings: int = 4
	for pulse in range(3):
		var base: int = verts.size()
		for r in range(rings + 1):
			var theta: float = PI * float(r) / float(rings)
			for s in range(segs):
				var phi: float = TAU * float(s) / float(segs)
				verts.append(Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi)))
				uvs.append(Vector2(float(pulse), 0.0))
		for r in range(rings):
			for s in range(segs):
				var a: int = base + r * segs + s
				var b: int = base + r * segs + (s + 1) % segs
				var c: int = base + (r + 1) * segs + s
				var d: int = base + (r + 1) * segs + (s + 1) % segs
				indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


#region Mapping classification (moved here from the cortical area visual)

## Visual polarities for a mapping set. Episodic rules are yellow and are not also drawn as green.
## Each entry is {inhibitory, episodic, arc_height}. Coexisting kinds use different arc heights.
static func visual_polarities(mapping_set: InterCorticalMappingSet) -> Array[Dictionary]:
	var has_excitatory := false
	var has_inhibitory := false
	var has_episodic := false
	if mapping_set != null:
		for mapping in mapping_set.mappings:
			if mapping.is_episodic_mapping():
				has_episodic = true
			elif mapping.post_synaptic_current_multiplier < 0.0:
				has_inhibitory = true
			else:
				has_excitatory = true
	var kind_count := int(has_excitatory) + int(has_inhibitory) + int(has_episodic)
	var excitatory_height := 0.4
	var episodic_height := 0.4
	var inhibitory_height := 0.4
	if kind_count > 1:
		excitatory_height = 0.46
		episodic_height = 0.40
		inhibitory_height = 0.34
	var kinds: Array[Dictionary] = []
	if has_excitatory:
		kinds.append({"inhibitory": false, "episodic": false, "arc_height": excitatory_height})
	if has_episodic:
		kinds.append({"inhibitory": false, "episodic": true, "arc_height": episodic_height})
	if has_inhibitory:
		kinds.append({"inhibitory": true, "episodic": false, "arc_height": inhibitory_height})
	return kinds


## True if any mapping in the set is plastic (associative_memory is inherently plastic).
static func is_set_plastic(mapping_set: InterCorticalMappingSet) -> bool:
	if mapping_set == null or mapping_set.mappings.is_empty():
		return false
	for mapping in mapping_set.mappings:
		if mapping.morphology_used != null and mapping.morphology_used.name == &"associative_memory":
			return true
		if mapping.is_plastic:
			return true
	return false


## True when the destination also has a plastic efferent mapping back to the source.
static func has_reciprocal_plastic_pair(mapping_set: InterCorticalMappingSet, plastic: bool) -> bool:
	if not plastic or mapping_set == null:
		return false
	var source_area: AbstractCorticalArea = mapping_set.source_cortical_area
	var destination_area: AbstractCorticalArea = mapping_set.destination_cortical_area
	if source_area == null or destination_area == null:
		return false
	var reciprocal_set = destination_area.efferent_mappings.get(source_area, null)
	if reciprocal_set == null:
		return false
	return is_set_plastic(reciprocal_set)


## Vertical offsets for coexisting recursive-loop polarities.
static func recursive_loop_height_offsets(polarity_count: int) -> Array[float]:
	var height_offsets: Array[float] = []
	if polarity_count == 2:
		height_offsets.append(0.6)
		height_offsets.append(-0.6)
		return height_offsets
	height_offsets.append(0.6)
	height_offsets.append(0.0)
	height_offsets.append(-0.6)
	return height_offsets


## Builds an entry from a real mapping set (null for a classifier visual alias with no set).
static func entry_from_set(
	key: String,
	src_id: StringName,
	dst_id: StringName,
	dst_vis_id: StringName,
	start: Vector3,
	end: Vector3,
	mapping_set: InterCorticalMappingSet,
	recursive: bool = false
) -> Dictionary:
	var plastic: bool = is_set_plastic(mapping_set)
	var reciprocal: bool = has_reciprocal_plastic_pair(mapping_set, plastic)
	var assoc: bool = mapping_set != null and mapping_set.is_any_mapping_associative_memory()
	var has_count_source: bool = mapping_set != null and mapping_set.number_mappings > 0 \
			and mapping_set.source_cortical_area != null and mapping_set.destination_cortical_area != null
	return make_entry(key, src_id, dst_id, dst_vis_id, start, end, {
		"recursive": recursive,
		"plastic": plastic,
		"arc": plastic and (assoc or reciprocal) and not recursive,
		"reciprocal": reciprocal and not recursive,
		"assoc": assoc,
		"polarities": visual_polarities(mapping_set),
		"reward": mapping_set != null and mapping_set.has_any_reward_modulator(),
		"pain": mapping_set != null and mapping_set.has_any_punishment_modulator(),
		"count": mapping_set.number_mappings if has_count_source else 0,
		"source": mapping_set.source_cortical_area if has_count_source else null,
		"destination": mapping_set.destination_cortical_area if has_count_source else null,
	})


## Builds an entry from plain values. [param style] keys are optional; see [method entry_from_set].
static func make_entry(
	key: String,
	src_id: StringName,
	dst_id: StringName,
	dst_vis_id: StringName,
	start: Vector3,
	end: Vector3,
	style: Dictionary = {}
) -> Dictionary:
	var polarities: Array = style.get("polarities", [])
	return {
		"key": key,
		"src_id": src_id,
		"dst_id": dst_id,
		"dst_vis_id": dst_vis_id,
		"start": start,
		"end": end,
		"recursive": bool(style.get("recursive", false)),
		"plastic": bool(style.get("plastic", false)),
		"arc": bool(style.get("arc", false)),
		"reciprocal": bool(style.get("reciprocal", false)),
		"assoc": bool(style.get("assoc", false)),
		"polarities": polarities,
		"reward": bool(style.get("reward", false)),
		"pain": bool(style.get("pain", false)),
		"count": int(style.get("count", 0)),
		"source": style.get("source", null),
		"destination": style.get("destination", null),
		"seed": float(key.hash() % 100000) * 0.001,
	}

#endregion


#region Requests from the scene and from areas

## Replaces the collected mappings. Rebuilds on the next frame.
## A key that arrives twice (once from each end of the mapping) is kept once.
func set_entries(entries: Array) -> void:
	_entries = []
	_by_key.clear()
	for entry in entries:
		if _by_key.has(entry["key"]):
			continue
		_by_key[entry["key"]] = entry
		_entries.append(entry)
	_entries_dirty = false
	_request_rebuild()


## Marks the collected mappings stale (an area moved or a mapping changed). At most one rebuild per frame.
func request_refresh() -> void:
	_entries_dirty = true
	_request_rebuild()


## An area wants its incoming, outgoing and recursive lines drawn.
func request_area(requester: Object, area_id: StringName) -> void:
	var rid: int = requester.get_instance_id()
	if _requests.get(rid, &"") == area_id:
		return
	release_area(requester)
	_requests[rid] = area_id
	_area_refcount[area_id] = int(_area_refcount.get(area_id, 0)) + 1
	_request_rebuild()


## The area no longer wants its lines drawn.
func release_area(requester: Object) -> void:
	if requester == null:
		return
	var rid: int = requester.get_instance_id()
	if not _requests.has(rid):
		return
	var area_id: StringName = _requests[rid]
	_requests.erase(rid)
	var left: int = int(_area_refcount.get(area_id, 1)) - 1
	if left <= 0:
		_area_refcount.erase(area_id)
	else:
		_area_refcount[area_id] = left
	_request_rebuild()


func _request_rebuild() -> void:
	_rebuild_dirty = true
	if is_inside_tree():
		set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	if _rebuild_dirty:
		rebuild_now()


## Builds the draw buffers now (tests and fixtures). The scene relies on the one-per-frame path.
func rebuild_now() -> void:
	var start_usec: int = Time.get_ticks_usec()
	_rebuild_dirty = false
	_rebuild_count += 1
	var wanted: bool = (show_all or not _area_refcount.is_empty()) and not suppressed
	if wanted and _entries_dirty and entries_provider.is_valid():
		var fresh: Array = entries_provider.call()
		set_entries(fresh)
		_rebuild_dirty = false
	if not wanted:
		_visible_keys.clear()
		_clear_all()
		_last_build_usec = Time.get_ticks_usec() - start_usec
		return
	_build_visible()
	_last_build_usec = Time.get_ticks_usec() - start_usec


func rebuild_count() -> int:
	return _rebuild_count


func last_build_msec() -> float:
	return float(_last_build_usec) / 1000.0


## Number of mappings currently drawn.
func visible_mapping_count() -> int:
	flush()
	return _visible_keys.size()


## Keys ("source>destination") of the mappings currently drawn.
func visible_keys() -> Array:
	flush()
	return _visible_keys.duplicate()


## True when a pending rebuild is still waiting for the next frame.
func rebuild_pending() -> bool:
	return _rebuild_dirty


## Runs a pending rebuild now. Readers call this so they never see stale lines.
func flush() -> void:
	if _rebuild_dirty:
		rebuild_now()


func all_keys() -> Array:
	return _by_key.keys()


func instance_count_summary() -> Dictionary:
	return {
		"tubes": _std_mm.multimesh.instance_count,
		"arcs": _arc_mm.multimesh.instance_count,
		"pulses": _pulse_mm.multimesh.instance_count,
		"taps": _stem_mm.multimesh.instance_count,
	}

#endregion


#region Anchors

## Bezier midpoint of the mapping's first line, where a count button sits. Zero when the key is unknown.
func anchor_for(key: String) -> Vector3:
	var entry: Variant = _by_key.get(key, null)
	if entry == null:
		return Vector3.ZERO
	return anchor_of_entry(entry)


static func anchor_of_entry(entry: Dictionary) -> Vector3:
	var polarities: Array = entry["polarities"]
	if entry["recursive"]:
		var offset: float = 0.0
		if polarities.size() > 1:
			offset = recursive_loop_height_offsets(polarities.size())[0]
		return MappingHoverHold.loop_anchor(entry["start"], LOOP_HEIGHT_BASE + offset)
	var arc_height: float = 0.4
	if polarities.size() > 1:
		arc_height = float(polarities[0]["arc_height"])
	var ends: Array = _line_ends(entry)
	var sp: Vector3 = ends[0]
	var ep: Vector3 = ends[1]
	var control: Vector3 = (sp + ep) * 0.5 + Vector3(0.0, sp.distance_to(ep) * arc_height, 0.0)
	return MappingHoverHold.quadratic_bezier(sp, control, ep, 0.5)


## Reciprocal plastic pairs are pushed sideways so both directions stay readable.
static func _line_ends(entry: Dictionary) -> Array:
	var sp: Vector3 = entry["start"]
	var ep: Vector3 = entry["end"]
	if entry["reciprocal"]:
		var chord: Vector3 = ep - sp
		var chord_len: float = chord.length()
		if chord_len > 0.0001:
			var perp: Vector3 = chord.cross(Vector3.UP)
			if perp.length() < 0.0001:
				perp = chord.cross(Vector3.FORWARD)
			perp = perp.normalized()
			var off: Vector3 = perp * clampf(0.12 * chord_len, 0.2, 4.0)
			sp += off
			ep += off
	return [sp, ep]


## Count button anchors for the drawn mappings that touch [param area_id].
func count_button_specs(area_id: StringName) -> Array[Dictionary]:
	flush()
	var specs: Array[Dictionary] = []
	for key in _visible_keys:
		var entry: Dictionary = _by_key[key]
		if int(entry["count"]) <= 0:
			continue
		if entry["src_id"] != area_id and entry["dst_id"] != area_id and entry["dst_vis_id"] != area_id:
			continue
		specs.append({
			"world_position": anchor_of_entry(entry),
			"count": int(entry["count"]),
			"source": entry["source"],
			"destination": entry["destination"],
		})
	return specs

#endregion


#region Build

func _entry_is_wanted(entry: Dictionary) -> bool:
	if show_all:
		return true
	return _area_refcount.has(entry["src_id"]) or _area_refcount.has(entry["dst_id"]) or _area_refcount.has(entry["dst_vis_id"])


func _clear_all() -> void:
	for node in [_std_mm, _arc_mm, _pulse_mm, _stem_mm, _bulb_mm]:
		var mm_node: MultiMeshInstance3D = node
		mm_node.visible = false
		mm_node.multimesh.instance_count = 0


func _build_visible() -> void:
	_visible_keys.clear()
	var wanted: Array = []
	var capacity: int = 0
	var tap_capacity: int = 0
	for entry in _entries:
		if not _entry_is_wanted(entry):
			continue
		wanted.append(entry)
		_visible_keys.append(entry["key"])
		capacity += maxi(1, (entry["polarities"] as Array).size())
		if not entry["recursive"]:
			tap_capacity += int(entry["reward"]) + int(entry["pain"])
	var std_buf := PackedFloat32Array()
	var arc_buf := PackedFloat32Array()
	var pulse_buf := PackedFloat32Array()
	var tap_stem_buf := PackedFloat32Array()
	var tap_bulb_buf := PackedFloat32Array()
	std_buf.resize(capacity * FLOATS_PER_INSTANCE)
	arc_buf.resize(capacity * FLOATS_PER_INSTANCE)
	pulse_buf.resize(capacity * FLOATS_PER_INSTANCE)
	tap_stem_buf.resize(tap_capacity * FLOATS_PER_TAP)
	tap_bulb_buf.resize(tap_capacity * FLOATS_PER_TAP)
	var n_std: int = 0
	var n_arc: int = 0
	var n_pulse: int = 0
	var n_stem: int = 0
	var n_bulb: int = 0
	var std_min := Vector3(INF, INF, INF)
	var std_max := Vector3(-INF, -INF, -INF)
	var arc_min := std_min
	var arc_max := std_max
	var tap_min := std_min
	var tap_max := std_max
	for entry in wanted:
		var polarities: Array = entry["polarities"]
		var seed: float = entry["seed"]
		var recursive: bool = entry["recursive"]
		var plastic: bool = entry["plastic"]
		var use_arc: bool = entry["arc"]
		var assoc: bool = entry["assoc"]
		var pol_count: int = maxi(1, polarities.size())
		var loop_offsets: Array[float] = []
		if recursive and polarities.size() > 1:
			loop_offsets = recursive_loop_height_offsets(polarities.size())
		var ends: Array = _line_ends(entry)
		var sp: Vector3 = ends[0]
		var ep: Vector3 = ends[1]
		var chord_len: float = sp.distance_to(ep)
		var mid: Vector3 = (sp + ep) * 0.5
		for i in range(pol_count):
			var inhibitory: bool = false
			var episodic: bool = false
			var arc_height: float = 0.4
			if i < polarities.size():
				var pol: Dictionary = polarities[i]
				inhibitory = pol["inhibitory"]
				episodic = pol["episodic"]
				if polarities.size() > 1:
					arc_height = float(pol["arc_height"])
			if recursive:
				var center: Vector3 = entry["start"]
				var loop_height: float = LOOP_HEIGHT_BASE + (loop_offsets[i] if i < loop_offsets.size() else 0.0)
				var circumference: float = TAU * LOOP_RADIUS
				var col: Color = _line_color(inhibitory, episodic, false)
				var radius: float = PLASTIC_TUBE_RADIUS if plastic else TUBE_RADIUS
				_put(std_buf, n_std, center, Vector3(LOOP_RADIUS, loop_height, 0.0), Vector3.ZERO,
						Vector3(circumference, radius, 0.0), col,
						STYLE_PLASTIC_LOOP if plastic else STYLE_LOOP, seed, 1.0)
				n_std += 1
				_put(pulse_buf, n_pulse, center, Vector3(LOOP_RADIUS, loop_height, 0.0), Vector3.ZERO,
						Vector3.ZERO, REGULAR_PULSE_COLOR, 3.0, seed, 1.0)
				n_pulse += 1
				var lo: Vector3 = center - Vector3(LOOP_RADIUS, 0.0, LOOP_RADIUS) + Vector3(0.0, minf(loop_height, 0.0), 0.0)
				var hi: Vector3 = center + Vector3(LOOP_RADIUS, 0.0, LOOP_RADIUS) + Vector3(0.0, maxf(loop_height, 0.0), 0.0)
				std_min = std_min.min(lo)
				std_max = std_max.max(hi)
				continue
			var control: Vector3 = mid + Vector3(0.0, chord_len * arc_height, 0.0)
			var length: float = (2.0 * chord_len + sp.distance_to(control) + control.distance_to(ep)) / 3.0
			if use_arc:
				var freq: float = ASSOCIATIVE_ARC_FREQ_SCALE if assoc else 1.0
				_put(arc_buf, n_arc, sp, control, ep, Vector3(length, TUBE_RADIUS, 0.0),
						_line_color(inhibitory, episodic, true), STYLE_ARC, seed, freq)
				n_arc += 1
				var jitter: float = maxf(0.35, length * 0.03)
				arc_min = arc_min.min(sp.min(control).min(ep) - Vector3.ONE * jitter)
				arc_max = arc_max.max(sp.max(control).max(ep) + Vector3.ONE * jitter)
				if assoc:
					_put(pulse_buf, n_pulse, sp, control, ep, Vector3.ZERO, ASSOCIATIVE_PULSE_COLOR,
							2.0 / ASSOCIATIVE_ARC_FREQ_SCALE, seed, 0.0)
					n_pulse += 1
			else:
				_put(std_buf, n_std, sp, control, ep,
						Vector3(length, PLASTIC_TUBE_RADIUS if plastic else TUBE_RADIUS, 0.0),
						_line_color(inhibitory, episodic, false),
						STYLE_PLASTIC if plastic else STYLE_SOLID, seed, 1.0)
				n_std += 1
				std_min = std_min.min(sp.min(control).min(ep))
				std_max = std_max.max(sp.max(control).max(ep))
				_put(pulse_buf, n_pulse, sp, control, ep, Vector3.ZERO, REGULAR_PULSE_COLOR, 2.0, seed, 0.0)
				n_pulse += 1
		# The pulses use the same hull as the tubes, so one bound per bucket covers them.
		if (entry["reward"] or entry["pain"]) and not recursive:
			var tap_counts: Array = _append_taps(entry, tap_stem_buf, n_stem, tap_bulb_buf, n_bulb)
			n_stem = tap_counts[0]
			n_bulb = tap_counts[1]
			var tap_mid: Vector3 = MappingHoverHold.curve_midpoint(entry["start"], entry["end"])
			tap_min = tap_min.min(tap_mid - Vector3.ONE * (RSTDP_TAP_LENGTH * 2.5))
			tap_max = tap_max.max(tap_mid + Vector3.ONE * (RSTDP_TAP_LENGTH * 2.5))
	std_buf.resize(n_std * FLOATS_PER_INSTANCE)
	arc_buf.resize(n_arc * FLOATS_PER_INSTANCE)
	pulse_buf.resize(n_pulse * FLOATS_PER_INSTANCE)
	tap_stem_buf.resize(n_stem * FLOATS_PER_TAP)
	tap_bulb_buf.resize(n_bulb * FLOATS_PER_TAP)
	var pulse_min: Vector3 = std_min.min(arc_min)
	var pulse_max: Vector3 = std_max.max(arc_max)
	_apply_buffer(_std_mm, std_buf, n_std, std_min, std_max)
	_apply_buffer(_arc_mm, arc_buf, n_arc, arc_min, arc_max)
	_apply_buffer(_pulse_mm, pulse_buf, n_pulse, pulse_min, pulse_max, 6.0)
	_apply_buffer(_stem_mm, tap_stem_buf, n_stem, tap_min, tap_max)
	_apply_buffer(_bulb_mm, tap_bulb_buf, n_bulb, tap_min, tap_max)


func _apply_buffer(node: MultiMeshInstance3D, buf: PackedFloat32Array, count: int, bound_min: Vector3, bound_max: Vector3, extra_margin: float = 0.0) -> void:
	var mm: MultiMesh = node.multimesh
	if count == 0:
		node.visible = false
		mm.instance_count = 0
		return
	mm.instance_count = count
	mm.buffer = buf
	var margin: Vector3 = Vector3.ONE * (AABB_MARGIN + extra_margin)
	# The instance transforms hold curve points, so culling must read these real bounds.
	mm.custom_aabb = AABB(bound_min - margin, (bound_max - bound_min) + margin * 2.0)
	node.visible = true


static func _line_color(inhibitory: bool, episodic: bool, arc: bool) -> Color:
	if arc:
		if episodic:
			return ARC_EPISODIC_COLOR
		return ARC_INHIBITORY_COLOR if inhibitory else ARC_EXCITATORY_COLOR
	if episodic:
		return EPISODIC_COLOR
	return INHIBITORY_COLOR if inhibitory else EXCITATORY_COLOR


## Writes one instance: columns P0, P1, P2 and extra (length, radius), then colour and custom data.
## Custom data is (style, seed, freq) for tubes and (travel seconds, seed, kind: 0 curve or 1 loop) for pulses.
static func _put(
	buf: PackedFloat32Array,
	index: int,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	extra: Vector3,
	col: Color,
	style: float,
	seed: float,
	freq: float
) -> void:
	var o: int = index * FLOATS_PER_INSTANCE
	buf[o] = p0.x
	buf[o + 1] = p1.x
	buf[o + 2] = p2.x
	buf[o + 3] = extra.x
	buf[o + 4] = p0.y
	buf[o + 5] = p1.y
	buf[o + 6] = p2.y
	buf[o + 7] = extra.y
	buf[o + 8] = p0.z
	buf[o + 9] = p1.z
	buf[o + 10] = p2.z
	buf[o + 11] = extra.z
	buf[o + 12] = col.r
	buf[o + 13] = col.g
	buf[o + 14] = col.b
	buf[o + 15] = col.a
	buf[o + 16] = style
	buf[o + 17] = seed
	buf[o + 18] = freq
	buf[o + 19] = 0.0


## RSTDP reward and punishment markers: a stem and a bulb at the curve midpoint, drawn as plain transforms.
func _append_taps(entry: Dictionary, stem_buf: PackedFloat32Array, n_stem: int, bulb_buf: PackedFloat32Array, n_bulb: int) -> Array:
	var start_pos: Vector3 = entry["start"]
	var end_pos: Vector3 = entry["end"]
	var distance: float = start_pos.distance_to(end_pos)
	if distance < 0.001:
		return [n_stem, n_bulb]
	var control: Vector3 = (start_pos + end_pos) * 0.5 + Vector3(0.0, distance * 0.4, 0.0)
	var curve_mid: Vector3 = MappingHoverHold.quadratic_bezier(start_pos, control, end_pos, 0.5)
	var tangent: Vector3 = 2.0 * 0.5 * (control - start_pos) + 2.0 * 0.5 * (end_pos - control)
	if tangent.length() < 0.001:
		return [n_stem, n_bulb]
	tangent = tangent.normalized()
	var up_ref: Vector3 = Vector3.UP
	if absf(tangent.dot(up_ref)) > 0.95:
		up_ref = Vector3.FORWARD
	var perp: Vector3 = tangent.cross(up_ref).cross(tangent).normalized()
	if perp.dot(Vector3.UP) < 0.0:
		perp = -perp
	var has_reward: bool = entry["reward"]
	var has_pain: bool = entry["pain"]
	if has_reward:
		var node_pos: Vector3 = curve_mid
		if has_pain:
			node_pos += perp * (RSTDP_TAP_LENGTH * 0.5)
		_put_tap(stem_buf, n_stem, bulb_buf, n_bulb, node_pos, perp, RSTDP_TAP_REWARD_COLOR)
		n_stem += 1
		n_bulb += 1
	if has_pain:
		_put_tap(stem_buf, n_stem, bulb_buf, n_bulb, curve_mid, -perp, RSTDP_TAP_PUNISHMENT_COLOR)
		n_stem += 1
		n_bulb += 1
	return [n_stem, n_bulb]


static func _put_tap(stem_buf: PackedFloat32Array, n_stem: int, bulb_buf: PackedFloat32Array, n_bulb: int, node_pos: Vector3, dir: Vector3, col: Color) -> void:
	var up_ref: Vector3 = Vector3.UP
	if absf(dir.dot(up_ref)) > 0.95:
		up_ref = Vector3.FORWARD
	var right_vec: Vector3 = up_ref.cross(dir).normalized()
	var corrected_up: Vector3 = dir.cross(right_vec).normalized()
	_put_transform(stem_buf, n_stem, Basis(right_vec, dir, corrected_up), node_pos + dir * (RSTDP_TAP_LENGTH * 0.5), col)
	_put_transform(bulb_buf, n_bulb, Basis.IDENTITY, node_pos + dir * RSTDP_TAP_LENGTH, col)


static func _put_transform(buf: PackedFloat32Array, index: int, basis: Basis, origin: Vector3, col: Color) -> void:
	var o: int = index * FLOATS_PER_TAP
	buf[o] = basis.x.x
	buf[o + 1] = basis.y.x
	buf[o + 2] = basis.z.x
	buf[o + 3] = origin.x
	buf[o + 4] = basis.x.y
	buf[o + 5] = basis.y.y
	buf[o + 6] = basis.z.y
	buf[o + 7] = origin.y
	buf[o + 8] = basis.x.z
	buf[o + 9] = basis.y.z
	buf[o + 10] = basis.z.z
	buf[o + 11] = origin.z
	buf[o + 12] = col.r
	buf[o + 13] = col.g
	buf[o + 14] = col.b
	buf[o + 15] = col.a

#endregion
