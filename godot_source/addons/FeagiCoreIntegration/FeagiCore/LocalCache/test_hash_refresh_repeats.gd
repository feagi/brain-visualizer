extends SceneTree
## A change reported by the health poll is read every time, not only the first time.
## Run: godot --headless --path godot_source -s res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/test_hash_refresh_repeats.gd

const CACHE_PATH := "res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/FEAGILocalCache.gd"


func _initialize() -> void:
	await process_frame
	var script := GDScript.new()
	script.source_code = """extends "%s"
var reads := 0
func _refresh_structure_from_feagi(_announce := false) -> FeagiRequestOutput:
	reads += 1
	await Engine.get_main_loop().process_frame
	return FeagiRequestOutput.generic_success()
""" % CACHE_PATH
	if script.reload() != OK:
		push_error("test cache does not compile")
		quit(1)
		return
	var cache = script.new()
	cache._previous_structure_hash = 1
	for change in [2, 3, 4]:
		cache._previous_structure_hash = cache._check_hash_and_queue(&"structure_hash", change, cache._previous_structure_hash, &"_refresh_structure_from_feagi")
		for i in 5:
			await process_frame
	if cache.reads != 3 or cache._previous_structure_hash != 4:
		push_error("three changes gave %d reads, last seen %d" % [cache.reads, cache._previous_structure_hash])
		quit(1)
		return
	# A robot adds its areas while the brain is still being read.
	cache = script.new()
	cache._remember_hashes({"brain_regions_hash": 1, "cortical_areas_hash": 1, "brain_geometry_hash": 1})
	cache._check_hash_and_queue(&"structure_hash", cache._structure_hash_from({"brain_regions_hash": 1, "cortical_areas_hash": 2, "brain_geometry_hash": 1}), cache._previous_structure_hash, &"_refresh_structure_from_feagi")
	for i in 5:
		await process_frame
	if cache.reads != 1:
		push_error("areas added during loading gave %d reads" % cache.reads)
		quit(1)
		return
	# The first connection of a brain that had none.
	cache = script.new()
	cache._remember_hashes({"cortical_mappings_hash": 0})
	cache._check_hash_and_queue(&"cortical_mappings_hash", 5, cache._previous_cortical_mappings_hash, &"_refresh_structure_from_feagi")
	for i in 5:
		await process_frame
	if cache.reads != 1:
		push_error("the first connection gave %d reads" % cache.reads)
		quit(1)
		return
	print("hash refresh repeats: PASS")
	quit(0)
