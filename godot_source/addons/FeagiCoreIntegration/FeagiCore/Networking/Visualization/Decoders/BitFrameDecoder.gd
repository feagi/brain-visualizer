extends VisualizationFrameDecoder
class_name BitFrameDecoder
## Frames of the new feagi-core, one bit per neuron for the whole brain. The bits go into the firing store,
## and are decoded only for the areas asked for. A frame must be for the context [FEAGIBitVisualization]
## has, which says where each area's bits start.
##
## Bits have no membrane potential, so p_array is left out of the decoded areas.

const _HEADER_SIZE: int = FEAGIBitVisualization.PACKET_HEADER_SIZE

## Cortical ID to the first byte of its bits in a frame and the byte after its last
var _byte_ranges: Dictionary[StringName, Vector2i] = {}


func _init(bit_visualization: FEAGIBitVisualization) -> void:
	bit_visualization.visualization_context_changed.connect(_on_context_changed)
	_on_context_changed(bit_visualization.read_start_byte_indexes)


func get_format_name() -> String:
	return "bits"


func is_available() -> bool:
	return true


func supports_firing_store() -> bool:
	return true


## One burst for each frame, also when nothing fires
func push_to_firing_store(store: RefCounted, frame: PackedByteArray, now_ms: int) -> String:
	store.begin_burst(now_ms)
	for cortical_ID: StringName in get_firing_areas(frame):
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_ID)
		if area == null:
			continue
		var byte_range: Vector2i = _byte_ranges[cortical_ID]
		store.push_bits(String(cortical_ID), frame.slice(byte_range.x, byte_range.y), area.dimensions_3D)
	return ""


func get_firing_areas(frame: PackedByteArray) -> Array[StringName]:
	var firing: Array[StringName] = []
	for cortical_ID: StringName in _byte_ranges:
		var byte_range: Vector2i = _byte_ranges[cortical_ID]
		var bytes := frame.slice(byte_range.x, byte_range.y)
		if bytes.count(0) != bytes.size():
			firing.append(cortical_ID)
	return firing


## Areas without any neuron firing are left out
func decode_areas(frame: PackedByteArray, cortical_ids: PackedStringArray = PackedStringArray()) -> Dictionary:
	var areas: Dictionary = {}
	for cortical_ID: StringName in _byte_ranges:
		if not cortical_ids.is_empty() and not cortical_ids.has(String(cortical_ID).to_lower()):
			continue
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_ID)
		if area == null:
			continue
		var byte_range: Vector2i = _byte_ranges[cortical_ID]
		var voxels := decode_voxels(frame.slice(byte_range.x, byte_range.y), area.dimensions_3D)
		if not voxels["x_array"].is_empty():
			areas[cortical_ID] = voxels
	return {"success": true, "error": "", "areas": areas}


## Coordinates of the voxels whose bit is set in [param bits], of one area: x first, then y, then z, the
## least significant bit of each byte first
static func decode_voxels(bits: PackedByteArray, dimensions: Vector3i) -> Dictionary:
	var x_array := PackedInt32Array()
	var y_array := PackedInt32Array()
	var z_array := PackedInt32Array()
	var plane: int = dimensions.x * dimensions.y
	var size: int = mini(bits.size(), ceili(plane * dimensions.z / 8.0))
	var at: int = 0
	while at < size:
		# Mostly nothing fires, so skip 8 bytes at once
		if at + 8 <= size and bits.decode_u64(at) == 0:
			at += 8
			continue
		var end: int = mini(at + 8, size)
		while at < end:
			var byte: int = bits[at]
			var voxel: int = at * 8
			while byte != 0:
				if byte & 1:
					var in_plane: int = voxel % plane
					x_array.append(in_plane % dimensions.x)
					y_array.append(in_plane / dimensions.x)
					z_array.append(voxel / plane)
				byte >>= 1
				voxel += 1
			at += 1
	return {"x_array": x_array, "y_array": y_array, "z_array": z_array}


## Areas leave no gaps between them, so each one's bits end where the next one's start
func _on_context_changed(read_start_byte_indexes: Dictionary) -> void:
	_byte_ranges.clear()
	var cortical_IDs: Array = read_start_byte_indexes.keys()
	cortical_IDs.sort_custom(func(a, b): return read_start_byte_indexes[a] < read_start_byte_indexes[b])
	for i in cortical_IDs.size():
		var start: int = _HEADER_SIZE + read_start_byte_indexes[cortical_IDs[i]]
		var end: int = 0x7FFFFFFF # slice() stops at the end of the frame
		if i + 1 < cortical_IDs.size():
			end = _HEADER_SIZE + read_start_byte_indexes[cortical_IDs[i + 1]]
		_byte_ranges[cortical_IDs[i]] = Vector2i(start, end)
