extends SceneTree
## The GDScript firing store draws exactly what the Rust one draws, for the same bursts, moves and pauses.
## Run: godot --headless --path godot_source -s res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/test_firing_store_script.gd

const SIZES: Array[Vector3i] = [Vector3i(1, 1, 1), Vector3i(8, 8, 1), Vector3i(5, 1, 20), Vector3i(300, 200, 100)]
const STEPS: int = 400
const VIEWS: int = 2

var _failures: int = 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	if not ClassDB.class_exists("FeagiFiringStore"):
		push_error("FeagiFiringStore is missing: run rust_extensions/build.py")
		quit(1)
		return
	for seed_number in 6:
		_compare(seed_number)
	_test_bits()
	_test_refusals()
	if _failures == 0:
		print("PASS: the GDScript firing store")
	quit(mini(_failures, 1))


func _compare(seed_number: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed_number
	var rust: Object = ClassDB.instantiate("FeagiFiringStore")
	var script := FiringStoreScript.new()
	var meshes := {rust: [], script: []}
	for store: Object in meshes:
		for view in VIEWS:
			meshes[store].append(MultiMesh.new())
	var ids: Array[String] = []
	for i in SIZES.size():
		ids.append(Marshalls.raw_to_base64(("AREA%04d" % i).to_ascii_buffer()))
	var now := 1000
	for step in STEPS:
		now += random.randi_range(1, 120)
		var which := random.randi_range(0, SIZES.size() - 1)
		match random.randi_range(0, 9):
			0, 1:
				var dims := SIZES[which] if random.randf() < 0.9 else Vector3i(4, 4, 4)
				var where := Transform3D(Basis.from_scale(Vector3(1, 1, -1) if random.randf() < 0.5 else Vector3.ONE), Vector3(random.randi_range(-50, 50), step, 0))
				var arguments := [random.randi_range(0, VIEWS - 1), random.randi_range(0, 5), ids[which], dims, where, Vector3(0.8, 0.8, 2.0)]
				_same(rust.callv("place", arguments), script.callv("place", arguments), "place")
			2:
				var arguments := [random.randi_range(0, VIEWS - 1), random.randi_range(0, 5)]
				rust.callv("unplace", arguments)
				script.callv("unplace", arguments)
			3:
				if random.randf() < 0.1:
					rust.drop_view(0)
					script.drop_view(0)
			_:
				rust.begin_burst(now)
				script.begin_burst(now)
				var xyz: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
				for i in random.randi_range(0, 60):
					for axis in 3:
						xyz[axis].append(random.randi_range(-1, SIZES[which][axis] + 1)) # some are outside the area
				for store: Object in meshes:
					store.push_arrays(ids[which], xyz[0], xyz[1], xyz[2])
		for view in VIEWS:
			var shown: Array[int] = [rust.draw(view, meshes[rust][view], now, 30.0), script.draw(view, meshes[script][view], now, 30.0)]
			_same(shown[0], shown[1], "voxels shown in step %d" % step)
			_same(_instances(meshes[rust][view]), _instances(meshes[script][view]), "what is drawn in step %d" % step)
		_same(rust.firing_now(ids[which]), script.firing_now(ids[which]), "neurons firing now")
		_same(rust.placed(), script.placed(), "copies placed")
		if _failures > 5:
			return


## The same bits light the same voxels in both stores, with padding ignored and too few bytes refused
func _test_bits() -> void:
	var rust: Object = ClassDB.instantiate("FeagiFiringStore")
	var script := FiringStoreScript.new()
	var id := Marshalls.raw_to_base64("AREABITS".to_ascii_buffer())
	var dims := Vector3i(5, 3, 2)
	var meshes := [MultiMesh.new(), MultiMesh.new()]
	var stores := [rust, script]
	for i in 2:
		stores[i].place(0, 0, id, dims, Transform3D(), Vector3.ONE)
	for voxel in 32:
		var bits := PackedByteArray([0, 0, 0, 0])
		bits[voxel / 8] = 1 << (voxel % 8)
		for i in 2:
			stores[i].begin_burst(1000 * (voxel + 1))
			_same(stores[i].push_bits(id, bits, dims), true, "bits taken")
			stores[i].draw(0, meshes[i], 1000 * (voxel + 1), 30.0)
		_same(rust.firing_now(id), script.firing_now(id), "voxels of bit %d" % voxel)
		_same(rust.firing_now(id), 1 if voxel < 30 else 0, "bit %d" % voxel)
		_same(_instances(meshes[0]), _instances(meshes[1]), "where bit %d is drawn" % voxel)
	for store: Object in stores:
		_same(store.push_bits(id, PackedByteArray([1, 1, 1]), dims), false, "too few bytes")


func _instances(mesh: MultiMesh) -> Array:
	var rows: Array = []
	var buffer := mesh.buffer
	for i in mesh.visible_instance_count:
		rows.append(Array(buffer.slice(i * 16, i * 16 + 14)).map(func(value: float) -> int: return roundi(value * 100.0)))
	rows.sort()
	return rows


func _test_refusals() -> void:
	var store := FiringStoreScript.new()
	_same(store.place(1, 1, "", Vector3i.ONE, Transform3D(), Vector3.ONE), false, "an area without an id")
	_same(store.place(1, 1, "QUJD", Vector3i.ONE, Transform3D(Basis(), Vector3(NAN, 0, 0)), Vector3.ONE), false, "a position that is not a number")
	_same(store.push_arrays("QUJD", PackedInt32Array([1]), PackedInt32Array(), PackedInt32Array()), false, "arrays of different lengths")
	_same(store.draw(1, MultiMesh.new(), 0, 30.0), -1, "a view without areas")


func _same(expected: Variant, got: Variant, what: String) -> void:
	if expected == got:
		return
	_failures += 1
	push_error("%s: Rust %s, script %s" % [what, str(expected).left(300), str(got).left(300)])
