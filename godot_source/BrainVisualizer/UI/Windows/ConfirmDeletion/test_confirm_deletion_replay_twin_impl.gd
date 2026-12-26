extends RefCounted
## Replay twin lookup and the delete-dialog split (twins are never deleted on their own).

const MEM: StringName = &"aXN2aQkAAAA="
const TWIN: StringName = &"aXN2aQkAAAB="
const PLAIN: StringName = &"aXN2aQkAAAC="


func run() -> int:
	var failures: int = 0
	var cache := CorticalAreasCache.new()
	var region := BrainRegion.new(&"region-test", &"test", Vector2i.ZERO, Vector3i.ZERO)
	for id in [MEM, TWIN, PLAIN]:
		cache.FEAGI_add_custom_cortical_area(id, StringName("n_" + String(id)), Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, region, {}, true)
	var mem: AbstractCorticalArea = cache.available_cortical_areas[MEM]
	var twin: AbstractCorticalArea = cache.available_cortical_areas[TWIN]
	var plain: AbstractCorticalArea = cache.available_cortical_areas[PLAIN]
	# Top-level key, then nested properties bag refresh.
	mem.FEAGI_apply_detail_dictionary({"memory_twin_areas": {"up": String(TWIN)}})
	failures += _expect(cache.find_memory_area_for_twin(twin) == mem, "lookup finds memory area (top-level key)")
	failures += _expect(cache.find_memory_area_for_twin(plain) == null, "non-twin has no memory area")
	failures += _expect(cache.find_memory_area_for_twin(mem) == null, "memory area is not its own twin")
	mem.FEAGI_apply_detail_dictionary({"properties": {"memory_twin_areas": {}}})
	failures += _expect(cache.find_memory_area_for_twin(twin) == null, "nested refresh clears twin")
	mem.FEAGI_apply_detail_dictionary({"properties": {"memory_twin_areas": {"up": String(TWIN)}}})
	failures += _expect(cache.find_memory_area_for_twin(twin) == mem, "lookup finds memory area (nested key)")

	var mixed: Array[GenomeObject] = [twin, plain]
	var split: Dictionary = WindowConfirmDeletion.split_replay_twins(mixed, cache)
	failures += _expect(split["others"] == [plain] and split["twins"] == [twin], "mixed selection deletes only the non-twin")
	var only: Array[GenomeObject] = [twin]
	split = WindowConfirmDeletion.split_replay_twins(only, cache)
	failures += _expect((split["others"] as Array).is_empty() and split["memory"][TWIN] == mem, "twin-only selection leaves nothing to delete")
	failures += _expect(WindowConfirmDeletion.twin_block_text(twin, mem) == "n_%s is a replay twin. FEAGI creates it for memory area n_%s. To remove it, delete the connection into n_%s." % [TWIN, MEM, MEM], "block text matches")
	mem.FEAGI_apply_detail_dictionary({"memory_twin_areas": {String(PLAIN): String(TWIN)}})
	mem._afferent_mappings[plain] = null
	for going: Array[AbstractCorticalArea] in [[mem] as Array[AbstractCorticalArea], [plain] as Array[AbstractCorticalArea]]:
		failures += _expect(WindowConfirmDeletion.twins_that_go_along(going, cache) == [twin], "the question names the twin that goes along")
	failures += _expect(WindowConfirmDeletion.twins_that_go_along([mem, twin] as Array[AbstractCorticalArea], cache).is_empty(), "a twin in the selection is not named twice")
	if failures == 0:
		print("Confirm deletion replay twin tests: PASS")
	else:
		push_error("Confirm deletion replay twin tests: FAIL (%d)" % failures)
	return failures


func _expect(ok: bool, label: String) -> int:
	if not ok:
		push_error("FAIL: " + label)
		return 1
	return 0
