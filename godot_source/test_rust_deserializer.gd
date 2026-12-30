extends SceneTree
## The native decoder names frame types and survives damaged frames.
## Run: godot --headless --path godot_source -s res://test_rust_deserializer.gd

const MAX_DAMAGED_BYTES: int = 64


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var failures: int = 0
	if not ClassDB.class_exists("FeagiDataDeserializer"):
		push_error("FeagiDataDeserializer is missing: run rust_extensions/build.py")
		quit(1)
		return
	var decoder: Object = ClassDB.instantiate("FeagiDataDeserializer")
	if decoder.get_structure_type(PackedByteArray([11, 1, 0, 0])) != 11:
		push_error("A type 11 frame must be recognised")
		failures += 1
	var empty: Dictionary = decoder.decode_type_11_data(PackedByteArray([11, 1, 0, 0]))
	if not empty["success"] or not empty["areas"].is_empty():
		push_error("A frame without areas is valid and empty")
		failures += 1
	if decoder.decode_type_11_data(PackedByteArray())["success"]:
		push_error("An empty buffer is not a frame")
		failures += 1
	failures += _test_damaged_frames(decoder)
	if failures == 0:
		print("Rust deserializer tests: PASS")
	else:
		push_error("Rust deserializer tests: FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)


## Every first byte BV decodes, followed by noise of every short length. Each must come back as an answer.
func _test_damaged_frames(decoder: Object) -> int:
	var noise := RandomNumberGenerator.new()
	noise.seed = 7
	for first_byte: int in [2, 3, 11]:
		for size: int in range(1, MAX_DAMAGED_BYTES):
			var frame := PackedByteArray([first_byte])
			for i in size:
				frame.append(noise.randi_range(0, 255))
			if not decoder.decode_type_11_data(frame).has("success"):
				push_error("A damaged frame must return a result: %s" % frame.hex_encode())
				return 1
	return 0
