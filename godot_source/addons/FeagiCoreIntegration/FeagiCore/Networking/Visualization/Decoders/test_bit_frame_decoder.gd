extends SceneTree
## Entry point: run with
##   Godot --headless --path godot_source --script res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/Decoders/test_bit_frame_decoder.gd
## The decoder is loaded after the first frame so autoloads (FeagiCore) exist when it compiles.

const ZENOH_DIR: String = "res://addons/FeagiCoreIntegration/FeagiCore/Networking/Zenoh/"
const DECODER_PATH: String = "res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/Decoders/BitFrameDecoder.gd"

var _failures: int = 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var decoder_script: GDScript = load(DECODER_PATH)
	_test_voxels(decoder_script)
	_test_firing_areas(decoder_script)
	print("test_bit_frame_decoder: %d failures" % _failures)
	quit(1 if _failures > 0 else 0)


## Against a plain loop over every voxel, for sizes that do and don't fill their last byte
func _test_voxels(decoder_script: GDScript) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 1
	for dimensions: Vector3i in [Vector3i(1, 1, 1), Vector3i(3, 5, 7), Vector3i(10, 10, 10), Vector3i(64, 2, 1), Vector3i(1, 1, 100)]:
		for density: float in [0.0, 0.02, 0.5, 1.0]:
			var bits := PackedByteArray()
			bits.resize(ceili(dimensions.x * dimensions.y * dimensions.z / 32.0) * 4) # the core pads areas to 4 bytes
			var expected: Array[Vector3i] = []
			var voxel: int = 0
			for z in dimensions.z:
				for y in dimensions.y:
					for x in dimensions.x:
						if random.randf() < density:
							bits[voxel / 8] |= 1 << (voxel % 8)
							expected.append(Vector3i(x, y, z))
						voxel += 1
			_check("voxels of %s at %s" % [dimensions, density], _coordinates(decoder_script.decode_voxels(bits, dimensions)) == expected)
	_check("no bits", _coordinates(decoder_script.decode_voxels(PackedByteArray(), Vector3i(4, 4, 4))).is_empty())


func _test_firing_areas(decoder_script: GDScript) -> void:
	var bit_visualization: Node = load(ZENOH_DIR + "FEAGIBitVisualization.gd").new()
	var decoder: RefCounted = decoder_script.new(bit_visualization)
	var frame := PackedByteArray([0, 1, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0, 2, 0,  1, 0, 0, 0])
	_check("no context, nothing fires", decoder.get_firing_areas(frame).is_empty())
	# Not in the order of the bits
	bit_visualization._set_context({&"last": 12, &"quiet": 0, &"middle": 4})
	var firing: Array = decoder.get_firing_areas(frame)
	_check("firing areas, got %s" % [firing], firing.size() == 2 and firing.has(&"last") and firing.has(&"middle"))
	frame.fill(0)
	_check("silence", decoder.get_firing_areas(frame).is_empty())
	_check("frame shorter than its context", decoder.get_firing_areas(PackedByteArray([0, 1, 0])).is_empty())
	bit_visualization._set_context({&"quiet": 0, &"middle": 4})
	frame[15] = 1
	_check("a new context moves the areas", decoder.get_firing_areas(frame) == [&"middle"])
	bit_visualization.free()


func _coordinates(voxels: Dictionary) -> Array[Vector3i]:
	var coordinates: Array[Vector3i] = []
	for i in voxels["x_array"].size():
		coordinates.append(Vector3i(voxels["x_array"][i], voxels["y_array"][i], voxels["z_array"][i]))
	return coordinates


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["PASS" if ok else "FAIL", what])
