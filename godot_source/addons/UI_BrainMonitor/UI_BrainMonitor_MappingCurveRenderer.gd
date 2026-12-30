extends Node3D
## Draws every Brain Monitor mapping line from a handful of MultiMesh instances, one per curve.
## One renderer per 3D scene. The scene collects each directed mapping once (key "source>destination")
## and hands it over as an entry. Hover, a Shift hold and the connection inspector only change which
## entries are drawn. All motion (streaks, moving dashes) runs in the shaders from TIME.
##
## Entry (Dictionary, see [method make_entry]): key, src_id, dst_id, dst_vis_id, start, end, recursive,
## plastic, arc, reciprocal, assoc, polarities, reward, pain, count, source, destination, half (half size of the area at
## the end, where the line stops).
## Lines say what a mapping is by their pattern and end mark: dashed is plastic, dash and dot is associative memory or a
## plastic pair, dotted is episodic, an arrow excites, a red line with a flat bar inhibits.
## With more than QUIET_FROM lines, or live ones besides, those of an area that is asked for (pointed at or selected) look as always. The others
## are quiet: thin, see-through, low, and run together in bundles (see [method _make_bundles]).
## Lines are unshaded. The node must sit under an identity transform:
## it is top_level and positions are world coordinates.

const MappingHoverHold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")
const CURVE_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurve.gdshader")
const QUIET_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveQuiet.gdshader")
const END_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingEnd.gdshader")
const SIGN_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingSign.gdshader")
const PULSE_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingPulse.gdshader")
const CURVE_HIDDEN_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveHidden.gdshader")
const END_HIDDEN_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingEndHidden.gdshader")
const PULSE_HIDDEN_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingPulseHidden.gdshader")
const CURVE_VEILED_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveVeiled.gdshader")
const END_VEILED_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingEndVeiled.gdshader")
const PULSE_VEILED_SHADER = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingPulseVeiled.gdshader")
## How strong a line is where something stands in front of it, against 1 where nothing does.
const HIDDEN_SHARE: float = 0.4
const QUIET_HIDDEN_SHARE: float = 0.6 # they are faint to begin with

const FLOATS_PER_INSTANCE: int = 20  # 12 transform + 4 colour + 4 custom
const FLOATS_PER_TAP: int = 16  # 12 transform + 4 colour
const AABB_MARGIN: float = 8.0
const LOOP_RADIUS: float = 3.0
const LOOP_HEIGHT_BASE: float = 2.0
const ASSOCIATIVE_TRAVEL_SEC: float = 4.0
const TRAVEL_SEC: float = 2.0
const LOOP_TRAVEL_SEC: float = 3.0
const LINE_COLOR: Color = Color(0.86, 0.86, 0.86)
const INHIBITORY_COLOR: Color = Color(0.86, 0.16, 0.14)
## The signal on its way along a line while its source fires.
const EXCITATORY_SIGNAL_COLOR: Color = Color(0.16, 0.86, 0.36)
const INHIBITORY_SIGNAL_COLOR: Color = Color(1.0, 0.14, 0.09)
## Into, out of and between memory areas.
const MEMORY_SIGNAL_COLOR: Color = Color(1.0, 0.80, 0.10)
## From this many lines on, those nobody asks about are drawn quietly.
const QUIET_FROM: int = 60
## End marks of quiet lines: how far they fade to gray, and their size.
const QUIET_MARK_COLOR: Color = Color(0.46, 0.46, 0.46)
const QUIET_MARK_FADE: float = 0.6
const QUIET_MARK_SIZE: float = 0.55
const QUIET_ARC: float = 0.22
## How much quieter still while an area is asked for.
const QUIET_WHILE_ASKED: float = 0.35
## Areas of one circuit this near each other (as part of its size) share their bundles.
const BUNDLE_CELL: float = 0.22
const WALL_CLEARANCE: float = 0.06 # over the top of a wall, as a part of its height
const BUNDLE_TEXTURE_WIDTH: int = 256

const PATTERN_SOLID: float = 0.0
const PATTERN_DASHED: float = 1.0
const PATTERN_DASH_DOT: float = 2.0
const PATTERN_DOTTED: float = 3.0

## Returns the entries to draw when the renderer needs fresh data. Left invalid when entries are set by hand.
var entries_provider: Callable = Callable()
## Returns the back walls that lines pass over instead of through, as flat boxes that face along Z.
var walls_provider: Callable = Callable()
var _walls: Array[AABB] = []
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

## Mappings drawn besides those of the areas that ask (see UI_BrainMonitor_LiveConnections). Used as a set.
var _live_keys: Dictionary = {}
## While the firing chain is shown, only these mappings are drawn. Null otherwise.
var _chain_keys: Variant = null
## Areas firing now. A pulse runs only along a mapping whose source fires. Null when that is not known: then all have pulses.
var _firing_ids: Variant = null

## Selected areas. Selecting draws no lines of its own, but among many lines theirs stand out.
var _selected_ids: Dictionary = {}

var _entries: Array = []
var _by_key: Dictionary = {}
var _requests: Dictionary = {}  # requester instance id -> cortical id
var _area_refcount: Dictionary = {}  # cortical id -> number of requesters
var _entries_dirty: bool = true
var _rebuild_dirty: bool = false
var _visible_keys: Array = []
var _rebuild_count: int = 0
var _last_build_usec: int = 0

## Bundles of the collected mappings: entry key + polarity -> index from 1, and each bundle's [start, end, control].
var _bundle_of: Dictionary = {}
var _bundles: Array = [] # [start, end, control, lift]. After the shared ones: lines that go over a wall by themselves.
var _shared_bundles: int = 0
var _bundles_stale: bool = true
var _counts: Dictionary = {"tubes": 0, "arcs": 0, "pulses": 0, "taps": 0}
var _materials: Array[ShaderMaterial] = []

var _quiet_mm: MultiMeshInstance3D
var _std_mm: MultiMeshInstance3D
var _arc_mm: MultiMeshInstance3D
var _pulse_mm: MultiMeshInstance3D
var _end_mm: MultiMeshInstance3D
var _sign_mm: MultiMeshInstance3D


func _init() -> void:
	name = "MappingCurveRenderer"
	top_level = true
	set_process(false)
	var curve_material := ShaderMaterial.new()
	curve_material.shader = CURVE_SHADER
	var quiet_material := ShaderMaterial.new()
	quiet_material.shader = QUIET_SHADER
	quiet_material.set_shader_parameter("width_px", 1.7)
	quiet_material.set_shader_parameter("mark_px", 11.0 * QUIET_MARK_SIZE)
	var pulse_material := ShaderMaterial.new()
	pulse_material.shader = PULSE_SHADER
	pulse_material.render_priority = 1
	var end_material := ShaderMaterial.new()
	end_material.shader = END_SHADER
	var sign_material := ShaderMaterial.new()
	for material: ShaderMaterial in [curve_material, end_material, sign_material]:
		material.render_priority = LINE_PRIORITY
	sign_material.shader = SIGN_SHADER
	_materials = [quiet_material, curve_material, pulse_material, end_material]
	_add_hidden_passes(curve_material, CURVE_HIDDEN_SHADER, CURVE_VEILED_SHADER, {"opacity": HIDDEN_SHARE})
	_quiet_hidden = _add_hidden_passes(quiet_material, CURVE_HIDDEN_SHADER, CURVE_VEILED_SHADER, {"width_px": 1.7, "mark_px": 11.0 * QUIET_MARK_SIZE})
	_add_hidden_passes(pulse_material, PULSE_HIDDEN_SHADER, PULSE_VEILED_SHADER, {"hidden_opacity": HIDDEN_SHARE})
	_add_hidden_passes(end_material, END_HIDDEN_SHADER, END_VEILED_SHADER, {"hidden_opacity": HIDDEN_SHARE})
	_quiet_mm = _make_mm("QuietLines", _make_tube_mesh(24, 3), quiet_material, true)
	_std_mm = _make_mm("Tubes", _make_tube_mesh(24, 5), curve_material, true)
	_arc_mm = _make_mm("MemoryLines", _make_tube_mesh(24, 5), curve_material, true)
	_pulse_mm = _make_mm("Pulses", _make_pulse_mesh(), pulse_material, true)
	_end_mm = _make_mm("Ends", _make_end_mesh(), end_material, true)
	_sign_mm = _make_mm("Signs", QuadMesh.new(), sign_material, false)


var _quiet_hidden: Array[ShaderMaterial] = []

## First what stands behind a solid area, then the lines, then everything else that is see-through. Lines do not count as standing
## in front of each other, so the hidden parts come before the lines leave their depth.
const HIDDEN_PRIORITY: int = -2
const LINE_PRIORITY: int = -1
const VEILED_PRIORITY: int = 1 # over the see-through areas that were painted over the lines

## Draws the same meshes again, only where a solid area stands in front of them, and where a see-through one does.
func _add_hidden_passes(material: ShaderMaterial, behind_solid: Shader, behind_see_through: Shader, parameters: Dictionary) -> Array[ShaderMaterial]:
	var added: Array[ShaderMaterial] = []
	for shader: Shader in [behind_solid, behind_see_through]:
		var hidden := ShaderMaterial.new()
		hidden.shader = shader
		for key: String in parameters:
			hidden.set_shader_parameter(key, parameters[key])
		hidden.render_priority = HIDDEN_PRIORITY if shader == behind_solid else VEILED_PRIORITY
		material.next_pass = hidden
		material = hidden
		added.append(hidden)
	_materials.append_array(added)
	return added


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


## Three tubes along z in one mesh. UV.x is the streak index (0, 1, 2).
static func _make_pulse_mesh() -> ArrayMesh:
	var one: Array = _make_tube_mesh(6, 6).surface_get_arrays(0)
	var points: PackedVector3Array = one[Mesh.ARRAY_VERTEX]
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for streak in range(3):
		for index in one[Mesh.ARRAY_INDEX]:
			indices.append(index + verts.size())
		for point in points:
			uvs.append(Vector2(float(streak), 0.0))
		verts.append_array(points)
	return _mesh_of(verts, uvs, indices)


## The arrow (UV.x = 0) with its tip at the origin, and the bar (UV.x = 1) across it. Both point along z, 1 unit long.
static func _make_end_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([Vector3.ZERO, Vector3(0.0, 0.0, -1.0)])
	var uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	var indices := PackedInt32Array()
	var sides: int = 10
	for j in range(sides):
		var phi: float = TAU * float(j) / float(sides)
		verts.append(Vector3(cos(phi) * 0.42, sin(phi) * 0.42, -1.0))
		uvs.append(Vector2.ZERO)
		var next: int = 2 + (j + 1) % sides
		indices.append_array(PackedInt32Array([0, 2 + j, next, 1, next, 2 + j]))
	var base: int = verts.size()
	for z: float in [-0.95, -0.68]:
		verts.append(Vector3(0.0, 0.0, z))
		uvs.append(Vector2.RIGHT)
		for j in range(sides):
			var phi: float = TAU * float(j) / float(sides)
			verts.append(Vector3(cos(phi) * 0.6, sin(phi) * 0.6, z))
			uvs.append(Vector2.RIGHT)
	for j in range(sides):
		var a: int = base + 1 + j
		var b: int = base + 1 + (j + 1) % sides
		var up: int = sides + 1
		indices.append_array(PackedInt32Array([base, a, b, base + up, b + up, a + up, a, a + up, b, b, a + up, b + up]))
	return _mesh_of(verts, uvs, indices)


static func _mesh_of(verts: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


#region Mapping classification (moved here from the cortical area visual)

## Visual polarities for a mapping set. Episodic rules are dotted and are not also drawn as excitatory.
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
		"half": style.get("half", Vector3.ZERO),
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
	_bundles_stale = true
	_request_rebuild()


## Marks the collected mappings stale (an area moved or a mapping changed). At most one rebuild per frame.
func request_refresh() -> void:
	_entries_dirty = true
	_settled_at = 0 # something moved: its lines go with it at once
	_request_rebuild()


## Moves the line ends at [param area_ids] while these areas are dragged, without reading all areas again.
## False when the lines are read again anyway, which finds the ends where they are by then.
func shift_ends(area_ids: Dictionary, by: Vector3) -> bool:
	if _entries_dirty:
		_request_rebuild()
		return false
	for entry: Dictionary in _entries:
		if area_ids.has(entry["src_id"]):
			entry["start"] += by
		if area_ids.has(entry["dst_vis_id"]):
			entry["end"] += by
	_settled_at = 0
	_request_rebuild()
	return true


## An area wants its incoming, outgoing and recursive lines drawn.
func request_area(requester: Object, area_id: StringName) -> void:
	var rid: int = requester.get_instance_id()
	if _requests.get(rid, &"") == area_id:
		return
	release_area(requester)
	_requests[rid] = area_id
	_area_refcount[area_id] = int(_area_refcount.get(area_id, 0)) + 1
	_request_rebuild_when_settled()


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
	_request_rebuild_when_settled()


## The pointer passes over many areas on its way. The lines on screen only make way for those of an area it stays on.
const SETTLE_MSEC: int = 100
var _settled_at: int = 0

func _request_rebuild_when_settled() -> void:
	if show_all or not _live_keys.is_empty():
		_settled_at = Time.get_ticks_msec() + SETTLE_MSEC
	_request_rebuild()


func _request_rebuild() -> void:
	_rebuild_dirty = true
	if is_inside_tree():
		set_process(true)


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() < _settled_at:
		return
	set_process(false)
	if _rebuild_dirty:
		rebuild_now()


## Builds the draw buffers now (tests and fixtures). The scene relies on the one-per-frame path.
func rebuild_now() -> void:
	var start_usec: int = Time.get_ticks_usec()
	_rebuild_dirty = false
	_rebuild_count += 1
	var wanted: bool = (show_all or not _area_refcount.is_empty() or not _live_keys.is_empty() or _chain_keys != null) and not suppressed
	if wanted:
		_collect_if_stale()
	if not wanted:
		_visible_keys.clear()
		_clear_all()
		_last_build_usec = Time.get_ticks_usec() - start_usec
		return
	_build_visible()
	_last_build_usec = Time.get_ticks_usec() - start_usec


func _collect_if_stale() -> void:
	if _entries_dirty and entries_provider.is_valid():
		var was_dirty: bool = _rebuild_dirty
		if walls_provider.is_valid():
			_walls.assign(walls_provider.call())
		set_entries(entries_provider.call())
		_rebuild_dirty = was_dirty


## Every mapping of the view, drawn or not.
func entries() -> Array:
	_collect_if_stale()
	return _entries


## Mappings to draw besides those of the areas that ask for theirs.
func set_live_keys(keys: Dictionary) -> void:
	if keys == _live_keys:
		return
	_live_keys = keys
	_request_rebuild()


## Draws exactly these mappings, whatever else asks for lines. Null goes back to normal.
func set_chain_keys(keys: Variant) -> void:
	if keys == _chain_keys:
		return
	_chain_keys = keys
	_request_rebuild()


## [param ids] is a set of the selected areas.
func set_selected_ids(ids: Dictionary) -> void:
	if ids == _selected_ids:
		return
	_selected_ids = ids
	if show_all or not _live_keys.is_empty():
		_request_rebuild()


## [param ids] is a set of the areas that fire now, or null when that is not known.
func set_firing_ids(ids: Variant) -> void:
	if ids == _firing_ids:
		return
	var before: Variant = _firing_ids
	_firing_ids = ids
	for key in _visible_keys:
		var source: StringName = _by_key[key]["src_id"]
		if before == null or ids == null or before.has(source) != ids.has(source):
			_request_rebuild()
			return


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


## Runs a pending rebuild now. Readers call this so they never see stale lines.
func flush() -> void:
	if _rebuild_dirty:
		rebuild_now()


func all_keys() -> Array:
	return _by_key.keys()


func instance_count_summary() -> Dictionary:
	return _counts

#endregion


#region Anchors

## Bezier midpoint of the mapping's first line, where a count button sits. Zero when the key is unknown.
func anchor_for(key: String) -> Vector3:
	var entry: Variant = _by_key.get(key, null)
	if entry == null:
		return Vector3.ZERO
	return anchor_of_entry(entry, _walls)


static func anchor_of_entry(entry: Dictionary, walls: Array[AABB] = []) -> Vector3:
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
	return MappingHoverHold.quadratic_bezier(sp, control, ep, 0.5) + Vector3(0.0, lift_over(walls, [sp, ep, control, 0.0], sp, ep), 0.0)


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


var _anchors: Dictionary = {} # mapping key -> where its number goes, for lines with an end mark


## Count button anchors for the drawn mappings that touch [param area_id], or for all of them.
func count_button_specs(area_id: StringName = &"") -> Array[Dictionary]:
	flush()
	var specs: Array[Dictionary] = []
	for key in _visible_keys:
		var entry: Dictionary = _by_key[key]
		if int(entry["count"]) <= 0:
			continue
		if area_id != &"" and entry["src_id"] != area_id and entry["dst_id"] != area_id and entry["dst_vis_id"] != area_id:
			continue
		specs.append({
			"world_position": _anchors.get(key, Vector3.INF) if area_id == &"" else anchor_of_entry(entry, _walls),
			"count": int(entry["count"]),
			"source": entry["source"],
			"destination": entry["destination"],
		})
	return specs

#endregion


#region Build

func _entry_is_wanted(entry: Dictionary) -> bool:
	if _chain_keys != null:
		return _chain_keys.has(entry["key"])
	if show_all:
		return true
	return _live_keys.has(entry["key"]) or _touches_asked_area(entry)


func _touches_asked_area(entry: Dictionary) -> bool:
	return _area_refcount.has(entry["src_id"]) or _area_refcount.has(entry["dst_id"]) or _area_refcount.has(entry["dst_vis_id"])


## True for a line that is drawn at full strength while the others are quiet.
func _stands_out(entry: Dictionary) -> bool:
	if not _area_refcount.is_empty():
		return _touches_asked_area(entry)
	return _selected_ids.has(entry["src_id"]) or _selected_ids.has(entry["dst_id"]) or _selected_ids.has(entry["dst_vis_id"])


func _clear_all() -> void:
	_counts = {"tubes": 0, "arcs": 0, "pulses": 0, "taps": 0}
	for node in [_quiet_mm, _std_mm, _arc_mm, _pulse_mm, _end_mm, _sign_mm]:
		var mm_node: MultiMeshInstance3D = node
		mm_node.visible = false
		mm_node.multimesh.instance_count = 0


## Which lines run together. Lines between two circuits share one bundle for each direction and kind. Lines inside a circuit
## share one when they start near each other and end near each other. A bundle's middle is moved to its own side, so
## that the way back, and lines that inhibit, stay apart from it.
func _make_bundles() -> void:
	if not _bundles_stale:
		return
	_bundles_stale = false
	_bundle_of.clear()
	_bundles.clear()
	var boxes: Dictionary = {} # circuit -> AABB of the ends of its lines
	var circuits: Dictionary = {} # entry key -> [circuit of the start, circuit of the end]
	for entry: Dictionary in _entries:
		var pair: Array = []
		for side: Array in [["source", "start"], ["destination", "end"]]:
			var area: AbstractCorticalArea = entry[side[0]]
			var circuit: StringName = area.current_parent_region.region_ID if area != null and area.current_parent_region != null else &""
			pair.append(circuit)
			boxes[circuit] = (boxes[circuit] as AABB).expand(entry[side[1]]) if boxes.has(circuit) else AABB(entry[side[1]], Vector3.ZERO)
		circuits[entry["key"]] = pair
	var groups: Dictionary = {}
	for entry: Dictionary in _entries:
		if entry["recursive"]:
			continue
		var pair: Array = circuits[entry["key"]]
		var cells: Array = []
		if pair[0] == pair[1]:
			var cell: float = maxf((boxes[pair[0]] as AABB).get_longest_axis_size() * BUNDLE_CELL, 0.001)
			cells = [Vector3i((entry["start"] / cell).floor()), Vector3i((entry["end"] / cell).floor())]
			if cells[0] == cells[1]:
				continue
		var polarities: Array = entry["polarities"]
		for i in maxi(1, polarities.size()):
			var kind: int = 0 if polarities.is_empty() else 2 if polarities[i]["episodic"] else int(polarities[i]["inhibitory"])
			groups.get_or_add([pair, cells, kind], []).append(entry)
	for group: Array in groups:
		var members: Array = groups[group]
		if members.size() < 2:
			continue
		var start := Vector3.ZERO
		var end := Vector3.ZERO
		for entry: Dictionary in members:
			start += entry["start"] / members.size()
			end += entry["end"] / members.size()
		var chord: Vector3 = end - start
		if chord.length() < 0.01:
			continue
		var aside: Vector3 = chord.cross(Vector3.UP).normalized() * chord.length() * [0.03, 0.09, 0.06][group[2]]
		var bundle: Array = [start, end, (start + end) * 0.5 + Vector3(0.0, chord.length() * QUIET_ARC, 0.0) + aside, 0.0]
		var lift: float = 0.0
		for entry: Dictionary in members:
			var ends: Array = _line_ends(entry)
			lift = maxf(lift, lift_over(_walls, bundle, ends[0], ends[1]))
			_bundle_of[[entry["key"], group[2]]] = _bundles.size() + 1
		bundle[3] = lift
		_bundles.append(bundle)
	_shared_bundles = _bundles.size()


func _upload_bundles() -> void:
	var texels := PackedFloat32Array()
	for bundle: Array in _bundles:
		texels.append_array([bundle[0].x, bundle[0].y, bundle[0].z, bundle[3], bundle[1].x, bundle[1].y, bundle[1].z, 0.0])
	var rows: int = maxi(1, ceili(_bundles.size() * 2.0 / BUNDLE_TEXTURE_WIDTH))
	texels.resize(rows * BUNDLE_TEXTURE_WIDTH * 4)
	var texture := ImageTexture.create_from_image(Image.create_from_data(BUNDLE_TEXTURE_WIDTH, rows, false, Image.FORMAT_RGBAF, texels.to_byte_array()))
	for material in _materials:
		material.set_shader_parameter("bundles", texture)


## A point of a line in [param bundle], as curve_at in UI_BrainMonitor_MappingShared works it out.
static func _bundled_point(bundle: Array, start: Vector3, end: Vector3, t: float) -> Vector3:
	return Vector3(0.0, bundle[3] * (1.0 - pow(2.0 * t - 1.0, 6.0)), 0.0) + MappingHoverHold.quadratic_bezier(bundle[0], bundle[2], bundle[1], t) + pow(1.0 - t, 5.0) * (start - bundle[0]) + pow(t, 5.0) * (end - bundle[1])


## The lift with which a line passes over every wall in its way. [param bundle] has none yet.
static func lift_over(walls: Array[AABB], bundle: Array, start: Vector3, end: Vector3) -> float:
	var lift: float = 0.0
	for wall in walls:
		var z: float = wall.position.z
		if (start.z - z) * (end.z - z) >= 0.0 or maxf(start.x, end.x) < wall.position.x or minf(start.x, end.x) > wall.end.x:
			continue
		var before: float = 0.0
		var after: float = 1.0
		for _step in 12:
			var middle: float = (before + after) * 0.5
			if (_bundled_point(bundle, start, end, middle).z - z) * (start.z - z) > 0.0:
				before = middle
			else:
				after = middle
		var at: Vector3 = _bundled_point(bundle, start, end, after)
		if at.x >= wall.position.x and at.x <= wall.end.x:
			lift = maxf(lift, (wall.end.y + wall.size.y * WALL_CLEARANCE - at.y) / maxf(1.0 - pow(2.0 * after - 1.0, 6.0), 0.1))
	return lift


func _build_visible() -> void:
	_visible_keys.clear()
	_anchors.clear()
	var wanted: Array = []
	var capacity: int = 0
	for entry in _entries:
		if not _entry_is_wanted(entry):
			continue
		wanted.append(entry)
		_visible_keys.append(entry["key"])
		capacity += maxi(1, (entry["polarities"] as Array).size())
	# The pointer on an area without lines of its own changes nothing.
	var others_live: bool = not show_all and wanted.any(_touches_asked_area) and not wanted.all(func(entry: Dictionary) -> bool: return _touches_asked_area(entry))
	var many: bool = _chain_keys == null and (others_live or wanted.size() > QUIET_FROM)
	var some_stand_out: bool = many and wanted.any(_stands_out)
	if many:
		_make_bundles()
		var opacity: float = clampf(9.0 / sqrt(float(wanted.size())), 0.2, 0.7) * (QUIET_WHILE_ASKED if some_stand_out else 1.0)
		(_quiet_mm.material_override as ShaderMaterial).set_shader_parameter("opacity", opacity)
		for hidden in _quiet_hidden:
			hidden.set_shader_parameter("opacity", opacity * QUIET_HIDDEN_SHARE)
	_bundles.resize(_shared_bundles)
	var quiet_buf := PackedFloat32Array()
	quiet_buf.resize(capacity * FLOATS_PER_INSTANCE if many else 0)
	var n_quiet: int = 0
	var n_quiet_arcs: int = 0
	var std_buf := PackedFloat32Array()
	var arc_buf := PackedFloat32Array()
	var pulse_buf := PackedFloat32Array()
	var end_buf := PackedFloat32Array()
	var sign_buf := PackedFloat32Array()
	std_buf.resize(capacity * FLOATS_PER_INSTANCE)
	arc_buf.resize(capacity * FLOATS_PER_INSTANCE)
	pulse_buf.resize(capacity * FLOATS_PER_INSTANCE)
	end_buf.resize(capacity * FLOATS_PER_INSTANCE)
	sign_buf.resize(wanted.size() * 2 * FLOATS_PER_TAP)
	var n_std: int = 0
	var n_arc: int = 0
	var n_pulse: int = 0
	var n_end: int = 0
	var n_sign: int = 0
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	var signal_colors: Array[Color] = [EXCITATORY_SIGNAL_COLOR.srgb_to_linear(), INHIBITORY_SIGNAL_COLOR.srgb_to_linear(), MEMORY_SIGNAL_COLOR.srgb_to_linear()]
	var colors: Array[Color] = []
	for fade: float in [0.0, QUIET_MARK_FADE]:
		for color: Color in [LINE_COLOR, INHIBITORY_COLOR, LINE_COLOR]:
			colors.append(color.lerp(QUIET_MARK_COLOR, fade).srgb_to_linear())
	for entry in wanted:
		var polarities: Array = entry["polarities"]
		var seed: float = entry["seed"]
		var recursive: bool = entry["recursive"]
		var plastic: bool = entry["plastic"]
		var use_arc: bool = entry["arc"]
		var assoc: bool = entry["assoc"]
		var half: Vector3 = entry["half"]
		var quiet: bool = many and not _stands_out(entry)
		var pulses: bool = _firing_ids == null or _firing_ids.has(entry["src_id"])
		var loop_offsets: Array[float] = []
		if recursive and polarities.size() > 1:
			loop_offsets = recursive_loop_height_offsets(polarities.size())
		var ends: Array = _line_ends(entry)
		var sp: Vector3 = ends[0]
		var ep: Vector3 = ends[1]
		var chord_len: float = sp.distance_to(ep)
		var mid: Vector3 = (sp + ep) * 0.5
		for i in range(maxi(1, polarities.size())):
			var inhibitory: bool = false
			var episodic: bool = false
			var arc_height: float = 0.4
			if i < polarities.size():
				var pol: Dictionary = polarities[i]
				inhibitory = pol["inhibitory"]
				episodic = pol["episodic"]
				if polarities.size() > 1:
					arc_height = float(pol["arc_height"])
			var kind: int = 2 if episodic else int(inhibitory)
			var color: Color = colors[kind]
			color.a = 1.0 if plastic else 0.0
			var pattern: float = PATTERN_DOTTED if episodic else PATTERN_DASH_DOT if use_arc else PATTERN_DASHED if plastic else PATTERN_SOLID
			var loop: float = 0.0
			var bundle: int = _bundle_of.get([entry["key"], kind], 0) if quiet and not recursive else 0
			if quiet:
				arc_height = QUIET_ARC
			var p0: Vector3 = sp
			var p1: Vector3 = mid + Vector3(0.0, chord_len * arc_height, 0.0)
			var p2: Vector3 = ep
			if bundle > 0:
				p1 = _bundles[bundle - 1][2]
			elif not recursive:
				var own: Array = [p0, p2, p1, 0.0]
				own[3] = lift_over(_walls, own, p0, p2)
				if own[3] > 0.0:
					_bundles.append(own)
					bundle = _bundles.size()
			if recursive:
				loop = 1.0
				p0 = entry["start"]
				p1 = Vector3(LOOP_RADIUS, LOOP_HEIGHT_BASE + (loop_offsets[i] if i < loop_offsets.size() else 0.0), 0.0)
				p2 = Vector3.ZERO
				low = low.min(p0 - Vector3(LOOP_RADIUS, 0.0, LOOP_RADIUS))
				high = high.max(p0 + Vector3(LOOP_RADIUS, p1.y, LOOP_RADIUS))
			else:
				low = low.min(p0.min(p1).min(p2))
				high = high.max(p0.max(p1).max(p2) + Vector3(0.0, _bundles[bundle - 1][3] if bundle > 0 else 0.0, 0.0))
			if quiet:
				_put(quiet_buf, n_quiet, p0, p1, p2, half, color, pattern, loop, seed, bundle)
				n_quiet += 1
				n_quiet_arcs += int(use_arc)
			elif use_arc:
				_put(arc_buf, n_arc, p0, p1, p2, half, color, pattern, loop, seed, bundle)
				n_arc += 1
			else:
				_put(std_buf, n_std, p0, p1, p2, half, color, pattern, loop, seed, bundle)
				n_std += 1
			if quiet and some_stand_out: # their marks would hide more than they say
				continue
			if i == 0:
				_anchors[entry["key"]] = _bundled_point(_bundles[bundle - 1], p0, p2, 0.8) if quiet and bundle > 0 else anchor_of_entry(entry, _walls)
			_put(end_buf, n_end, p0, p1, p2, half, colors[3 + kind] if quiet else color, QUIET_MARK_SIZE if quiet else 1.0, loop, seed, bundle * 2 + int(inhibitory))
			n_end += 1
			if pulses:
				var travel: float = LOOP_TRAVEL_SEC if recursive else ASSOCIATIVE_TRAVEL_SEC if use_arc else TRAVEL_SEC
				_put(pulse_buf, n_pulse, p0, p1, p2, half, signal_colors[2 if episodic or assoc else int(inhibitory)], travel, loop, seed, bundle * 2 + int(quiet))
				n_pulse += 1
		if not recursive and chord_len > 0.001 and (entry["reward"] or entry["pain"]):
			var control: Vector3 = mid + Vector3(0.0, chord_len * (QUIET_ARC if quiet else 0.4), 0.0)
			var alone: Array = [sp, ep, control, 0.0]
			alone[3] = lift_over(_walls, alone, sp, ep)
			var kind: int = int(not polarities.is_empty() and polarities[0]["inhibitory"]) if polarities.is_empty() or not polarities[0]["episodic"] else 2
			var bundle: int = _bundle_of.get([entry["key"], kind], 0) if quiet else 0
			# Beside the middle, where the count button sits. On a bundle: near the end, where its lines are apart again.
			for sign_at: Array in [["reward", 0.38, 1.0], ["pain", 0.62, 0.0]]:
				if entry[sign_at[0]]:
					var at: Vector3 = _bundled_point(alone, sp, ep, sign_at[1]) if bundle == 0 else _bundled_point(_bundles[bundle - 1], sp, ep, 0.78 + sign_at[1] * 0.2)
					_put_transform(sign_buf, n_sign, Basis.IDENTITY, at, Color(1.0, 1.0, 1.0, sign_at[2]))
					n_sign += 1
	_counts = {"tubes": n_std + n_quiet - n_quiet_arcs, "arcs": n_arc + n_quiet_arcs, "pulses": n_pulse, "taps": n_sign}
	_upload_bundles()
	quiet_buf.resize(n_quiet * FLOATS_PER_INSTANCE)
	_apply_buffer(_quiet_mm, quiet_buf, n_quiet, low, high)
	std_buf.resize(n_std * FLOATS_PER_INSTANCE)
	arc_buf.resize(n_arc * FLOATS_PER_INSTANCE)
	pulse_buf.resize(n_pulse * FLOATS_PER_INSTANCE)
	end_buf.resize(n_end * FLOATS_PER_INSTANCE)
	sign_buf.resize(n_sign * FLOATS_PER_TAP)
	_apply_buffer(_std_mm, std_buf, n_std, low, high)
	_apply_buffer(_arc_mm, arc_buf, n_arc, low, high)
	_apply_buffer(_pulse_mm, pulse_buf, n_pulse, low, high)
	_apply_buffer(_end_mm, end_buf, n_end, low, high)
	_apply_buffer(_sign_mm, sign_buf, n_sign, low, high)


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


## Writes one instance: the curve's points and the half size of the area it ends in, then colour and custom data
## (pattern or travel seconds, loop, seed, bar). See UI_BrainMonitor_MappingShared.gdshaderinc.
static func _put(
	buf: PackedFloat32Array,
	index: int,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	extra: Vector3,
	col: Color,
	pattern: float,
	loop: float,
	seed: float,
	bar: float = 0.0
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
	buf[o + 16] = pattern
	buf[o + 17] = loop
	buf[o + 18] = seed
	buf[o + 19] = bar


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
