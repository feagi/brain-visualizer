extends RefCounted
class_name FiringStoreScript
## FeagiFiringStore written in GDScript, for builds without that Rust class (web). The same rules as firing_activity.rs:
## a voxel shows while it is part of the newest burst, and for at least [constant MIN_SHOWN_MS] after it fired.
## Slower than the Rust class, so it is only used when that one is missing.

const MIN_SHOWN_MS: int = 50
const FLOATS_PER_INSTANCE: int = 16
const MIN_CAPACITY: int = 1024
const REMEMBERED_BURSTS: int = 256

class Area extends RefCounted:
	var dims: Vector3i
	var live: Dictionary = {} # voxel index -> burst in which it last fired

class Placement extends RefCounted:
	var area: String
	var origin: Transform3D # its axes step from voxel to voxel
	var edges: Basis # the drawn voxel

class View extends RefCounted:
	var placements: Dictionary = {} # key -> Placement
	var drawn_revision: int = 0

var _areas: Dictionary = {} # cortical id -> Area
var _counts: Dictionary = {} # cortical id -> [burst, neurons]
var _views: Dictionary = {} # id -> View
var _bursts: Array[Vector2i] = [] # (burst, arrival in ms), oldest first
var _burst: int = 0
var _oldest_shown: int = 0
var _revision: int = 0


func place(view: int, key: int, cortical_id: String, dimensions: Vector3i, voxel_origin: Transform3D, voxel_size: Vector3) -> bool:
	if cortical_id.is_empty() or not voxel_origin.is_finite() or not voxel_size.is_finite():
		return false
	var dims := dimensions.max(Vector3i.ONE)
	var area: Area = _areas.get(cortical_id)
	if area == null or area.dims != dims: # a change of size forgets what was firing
		area = Area.new()
		area.dims = dims
		_areas[cortical_id] = area
	var placement := Placement.new()
	placement.area = cortical_id
	placement.origin = voxel_origin
	var flip := -1.0 if voxel_origin.basis.determinant() < 0.0 else 1.0 # FEAGI depth runs the other way
	placement.edges = Basis(voxel_origin.basis.x * voxel_size.x, voxel_origin.basis.y * voxel_size.y, voxel_origin.basis.z * voxel_size.z * flip)
	if not _views.has(view):
		_views[view] = View.new()
	(_views[view] as View).placements[key] = placement
	_revision += 1
	return true


func unplace(view: int, key: int) -> void:
	if not _views.has(view) or not (_views[view] as View).placements.has(key):
		return
	var removed: Placement = _views[view].placements[key]
	_views[view].placements.erase(key)
	_revision += 1
	for other: View in _views.values():
		for placement: Placement in other.placements.values():
			if placement.area == removed.area:
				return
	_areas.erase(removed.area)


func drop_view(view: int) -> void:
	if not _views.has(view):
		return
	for key: int in _views[view].placements.keys():
		unplace(view, key)
	_views.erase(view)


func begin_burst(now_ms: int) -> void:
	_burst += 1
	_bursts.append(Vector2i(_burst, now_ms))
	if _bursts.size() > REMEMBERED_BURSTS:
		_bursts.pop_front()
	_revision += 1


func push_arrays(cortical_id: String, x: PackedInt32Array, y: PackedInt32Array, z: PackedInt32Array) -> bool:
	if x.size() != y.size() or x.size() != z.size():
		return false
	_counts[cortical_id] = [_burst, x.size()]
	var area: Area = _areas.get(cortical_id)
	if area == null:
		return true
	var last := area.dims - Vector3i.ONE
	var row := area.dims.x
	var layer := area.dims.x * area.dims.y
	var live := area.live
	for i in x.size():
		live[clampi(x[i], 0, last.x) + row * clampi(y[i], 0, last.y) + layer * clampi(z[i], 0, last.z)] = _burst
	return true


## One bit per voxel: x first, then y, then z, lowest bit first. Bits past the last voxel are ignored. False, with
## nothing taken, when there are too few bytes.
func push_bits(cortical_id: String, bits: PackedByteArray, dimensions: Vector3i) -> bool:
	var dims := dimensions.max(Vector3i.ZERO)
	var voxels := dims.x * dims.y * dims.z
	@warning_ignore("integer_division")
	var bytes := (voxels + 7) / 8
	if bits.size() < bytes:
		return false
	var x := PackedInt32Array()
	var y := PackedInt32Array()
	var z := PackedInt32Array()
	for at in bytes:
		var byte := bits[at]
		var voxel := at * 8
		while byte != 0 and voxel < voxels:
			if byte & 1:
				@warning_ignore("integer_division")
				var row := voxel / dims.x
				x.append(voxel % dims.x)
				y.append(row % dims.y)
				@warning_ignore("integer_division")
				z.append(row / dims.y)
			byte >>= 1
			voxel += 1
	return push_arrays(cortical_id, x, y, z)


func placed() -> int:
	var total := 0
	for view: View in _views.values():
		total += view.placements.size()
	return total


func firing_now(cortical_id: String) -> int:
	var count: Variant = _counts.get(cortical_id)
	return count[1] if count != null and count[0] == _burst else 0


## Brings [param mesh] up to date for [param view]. Returns how many voxels it shows, or -1 when nothing changed.
func draw(view_id: int, mesh: MultiMesh, now_ms: int, timestep_ms: float) -> int:
	_drop_old(now_ms, timestep_ms)
	var view: View = _views.get(view_id)
	if view == null or view.drawn_revision == _revision:
		return -1
	view.drawn_revision = _revision
	var shown := 0
	for placement: Placement in view.placements.values():
		shown += (_areas[placement.area] as Area).live.size()
	var capacity := mesh.instance_count
	var needed := maxi(shown, MIN_CAPACITY)
	if capacity < needed or capacity > needed * 8:
		capacity = nearest_po2(needed)
		mesh.instance_count = 0
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = false
		mesh.use_custom_data = true
		mesh.instance_count = capacity
	if shown > 0:
		var buffer := PackedFloat32Array()
		buffer.resize(capacity * FLOATS_PER_INSTANCE)
		var at := 0
		for placement: Placement in view.placements.values():
			at = _write(buffer, at, placement)
		mesh.buffer = buffer
	mesh.visible_instance_count = shown
	return shown


func _write(buffer: PackedFloat32Array, at: int, placement: Placement) -> int:
	var area: Area = _areas[placement.area]
	var row := area.dims.x
	var layer := area.dims.x * area.dims.y
	var deepest := float(maxi(area.dims.z - 1, 1))
	var count := float(area.live.size())
	var ex := placement.edges.x
	var ey := placement.edges.y
	var ez := placement.edges.z
	for voxel: int in area.live:
		var z := voxel / layer
		var where := placement.origin * Vector3(voxel % row, voxel / row % area.dims.y, z)
		buffer[at] = ex.x
		buffer[at + 1] = ey.x
		buffer[at + 2] = ez.x
		buffer[at + 3] = where.x
		buffer[at + 4] = ex.y
		buffer[at + 5] = ey.y
		buffer[at + 6] = ez.y
		buffer[at + 7] = where.y
		buffer[at + 8] = ex.z
		buffer[at + 9] = ey.z
		buffer[at + 10] = ez.z
		buffer[at + 11] = where.z
		buffer[at + 12] = count
		buffer[at + 13] = z / deepest
		at += FLOATS_PER_INSTANCE
	return at


func _drop_old(now_ms: int, timestep_ms: float) -> void:
	var oldest := _find_oldest_shown(now_ms, timestep_ms)
	if oldest == _oldest_shown:
		return
	_oldest_shown = oldest
	var dropped := false
	for area: Area in _areas.values():
		for voxel: int in area.live.keys():
			if area.live[voxel] < oldest:
				area.live.erase(voxel)
				dropped = true
	if dropped:
		_revision += 1


func _find_oldest_shown(now_ms: int, timestep_ms: float) -> int:
	if _bursts.is_empty():
		return _burst + 1
	for burst in _bursts:
		if now_ms - burst.y < MIN_SHOWN_MS:
			return burst.x
	# The newest burst stays until the next one is clearly late, so a neuron firing on every burst does not blink.
	var newest: Vector2i = _bursts.back()
	var late := maxf(timestep_ms, _usual_gap_ms()) * 1.5 + MIN_SHOWN_MS
	return newest.x if now_ms - newest.y < late else newest.x + 1


func _usual_gap_ms() -> float:
	var gaps: Array[int] = []
	for i in range(_bursts.size() - 1, maxi(_bursts.size() - 9, 0), -1):
		gaps.append(maxi(_bursts[i].y - _bursts[i - 1].y, 0))
	gaps.sort()
	return gaps[gaps.size() / 2] if not gaps.is_empty() else 0.0
