extends RefCounted
## Tests for stale area handling after remove_cortical_area when FEAGI recreates the same ID:
## signal teardown, selection drop without calling back, delete through a stale object.

const ID_A: StringName = &"aXN2aQkAAAA="
const ID_B: StringName = &"aXN2aQkAAAB="


func run() -> int:
	var failures: int = 0
	failures += _test_removed_area_has_no_connections()
	failures += _test_selection_drop_does_not_call_area()
	failures += _test_stale_delete_clears_new_object_mappings()
	if failures == 0:
		print("CorticalAreasCache stale removal tests: PASS")
	else:
		push_error("CorticalAreasCache stale removal tests: FAIL (%d)" % failures)
	return failures


func _region() -> BrainRegion:
	return BrainRegion.new(&"region-test", &"test", Vector2i.ZERO, Vector3i.ZERO)


func _add(cache: CorticalAreasCache, id: StringName, region: BrainRegion) -> AbstractCorticalArea:
	cache.FEAGI_add_custom_cortical_area(id, &"area", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, region, {}, true)
	return cache.available_cortical_areas[id]


func _connection_count(area: Object) -> int:
	var n: int = 0
	for info: Dictionary in area.get_signal_list():
		n += area.get_signal_connection_list(info["name"]).size()
	return n


class Listener extends RefCounted:
	var calls: int = 0
	func hit(_a = null, _b = null, _c = null) -> void:
		calls += 1


func _test_removed_area_has_no_connections() -> int:
	var cache := CorticalAreasCache.new()
	var region := _region()
	var old: AbstractCorticalArea = _add(cache, ID_A, region)
	var listener := Listener.new()
	var connected: int = 0
	for info: Dictionary in old.get_signal_list():
		var sig: StringName = info["name"]
		if old.get_signal_connection_list(sig).size() == 0 and info["args"].size() <= 3:
			old.connect(sig, listener.hit)
			connected += 1
	if connected == 0 or _connection_count(old) == 0:
		push_error("test setup: expected connections on area before removal")
		return 1
	cache.remove_cortical_area(ID_A)
	var fresh: AbstractCorticalArea = _add(cache, ID_A, region)
	if fresh == old:
		push_error("re-added area should be a new object")
		return 1
	if _connection_count(old) != 0:
		push_error("removed area still has %d signal connections" % _connection_count(old))
		return 1
	print("removed-area signal teardown: %d connected before, 0 after" % connected)
	return 0


func _test_selection_drop_does_not_call_area() -> int:
	var cache := CorticalAreasCache.new()
	var region := _region()
	var area: AbstractCorticalArea = _add(cache, ID_A, region)
	var selection := SelectionSystem.new()
	cache.cortical_area_about_to_be_removed.connect(selection.drop_removed_area)
	selection.add_to_highlighted(area)
	if not selection.is_highlighted(area):
		push_error("test setup: area should be highlighted")
		return 1
	var listener := Listener.new()
	area.connect(&"highlighted_state_changed", listener.hit) if area.has_signal(&"highlighted_state_changed") else null
	var emitted: Array = [0]
	selection.highlighted_cortical_area_removed.connect(func(_a): emitted[0] += 1)
	var before: int = listener.calls
	cache.remove_cortical_area(ID_A)
	if selection.is_highlighted(area):
		push_error("removed area is still highlighted")
		return 1
	if emitted[0] != 1:
		push_error("selection removal signal should fire once, got %d" % emitted[0])
		return 1
	if listener.calls != before:
		push_error("area signal fired during selection drop")
		return 1
	return 0


func _test_stale_delete_clears_new_object_mappings() -> int:
	var local := FEAGILocalCache.new()
	var region := _region()
	var old: AbstractCorticalArea = _add(local.cortical_areas, ID_A, region)
	local.cortical_areas.remove_cortical_area(ID_A)
	var fresh: AbstractCorticalArea = _add(local.cortical_areas, ID_A, region)
	var other: AbstractCorticalArea = _add(local.cortical_areas, ID_B, region)
	# Morphology-free mapping set injected directly (building rules would need the morphology cache).
	var no_rules: Array[SingleMappingDefinition] = []
	local.mapping_data._established_mappings[fresh.cortical_ID] = {other.cortical_ID: InterCorticalMappingSet.new(fresh, other, no_rules)}
	if not local.mapping_data.does_mappings_exist_between_areas(fresh, other):
		push_error("test setup: mapping on new object was not created")
		return 1
	local.FEAGI_delete_all_mappings_involving_area_and_area(old)
	if local.mapping_data.does_mappings_exist_between_areas(fresh, other):
		push_error("mapping on new object survived delete through the stale object")
		return 1
	if local.cortical_areas.available_cortical_areas.has(ID_A):
		push_error("new object was not removed")
		return 1
	return 0
