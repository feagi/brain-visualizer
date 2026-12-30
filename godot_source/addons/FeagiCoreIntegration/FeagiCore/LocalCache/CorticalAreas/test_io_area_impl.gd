extends RefCounted

const ROBOT: Dictionary = {
	"agent_name": "Arm", "agent_ID": "a",
	"input": {"servo": {"0": {"feagi_index": 0, "custom_name": "elbow", "max_value": 10, "min_value": -10}}},
	"output": {"motor": {"0": {"feagi_index": 1, "custom_name": "wrist", "max_power": 3, "unknown": 1}}},
	"output_unit_indices": {"motor": 2},
}


static func run() -> int:
	var failed := 0
	if FeagiCore.feagi_local_cache == null:
		FeagiCore.feagi_local_cache = FEAGILocalCache.new()
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	cache._IPU_cortical_ID_to_capability_key = {&"in": &"servo"}
	cache._OPU_cortical_ID_to_capability_key = {&"out": &"motor"}
	var input := IPUCorticalArea.new(&"in", &"In", Vector3i.ONE)
	var output := OPUCorticalArea.new(&"out", &"Out", Vector3i.ONE)
	var robots: Array[Dictionary] = [ROBOT, {"input": true, "output": false}]
	failed += _check("each knows its key", input.controller_ID == &"servo" and output.controller_ID == &"motor")
	failed += _check("an unknown area has none", not IPUCorticalArea.new(&"x", &"X", Vector3i.ONE).has_controller_ID)
	failed += _check("input name", str(input.get_custom_names(robots, 0)).contains("Arm: elbow"))
	failed += _check("no name for another device", input.get_custom_names(robots, 1).is_empty())
	failed += _check("output name", str(output.get_custom_names(robots, 1)).contains("Arm: wrist"))
	failed += _check("input range", input.get_device_properties(robots, 0) == {"max_value": 10, "min_value": -10})
	failed += _check("output power", output.get_device_properties(robots, 1) == {"max_power": 3})
	output._unit_id = 1
	failed += _check("another unit's motor is not this one", output.get_device_properties(robots, 1).is_empty())
	output._unit_id = 2
	failed += _check("its own unit's is", not output.get_device_properties(robots, 1).is_empty())
	output.FEAGI_set_device_count(4)
	failed += _check("size per device", output._infer_per_device_from_total(Vector3i(8, 1, 10)) == Vector3i(2, 1, 10))
	failed += _check("types", input.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU and output.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU)
	failed += _check("three numbers", FEAGIUtils.to_vector3i([1, 2, 3], "t") == Vector3i(1, 2, 3) and FEAGIUtils.to_vector3i({"x": 1, "y": 2, "z": 3}, "t") == Vector3i(1, 2, 3) and FEAGIUtils.to_vector3i({"width": 1, "height": 2, "depth": 3}, "t") == Vector3i(1, 2, 3))
	failed += _check("two numbers", FEAGIUtils.to_vector2i([1, 2], "t") == Vector2i(1, 2) and FEAGIUtils.to_vector2i({"x": 1, "y": 2}, "t") == Vector2i(1, 2))
	failed += _check("one number scales all three", SingleMappingDefinition._scalar_from(2.0) == Vector3i(2, 2, 2) and SingleMappingDefinition._scalar_from([1, 2, 3]) == Vector3i(1, 2, 3))
	return 1 if failed > 0 else 0


static func _check(what: String, ok: bool) -> int:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	return 0 if ok else 1
