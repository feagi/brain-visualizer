extends RefCounted
## A mapping set owns its ConnectionChain; the chain must only point back weakly.
## Otherwise set <-> chain is a RefCounted cycle and the rules (morphologies) never get freed.

const ID_A: StringName = &"aXN2aQkAAAA="
const ID_B: StringName = &"aXN2aQkAAAB="


func run() -> int:
	var failures: int = 0
	failures += _test_chain_returns_held_mapping_set()
	failures += _test_established_mapping_set_is_released()
	failures += _test_partial_mapping_set_is_released()
	if failures == 0:
		print("ConnectionChain release tests: PASS")
	else:
		push_error("ConnectionChain release tests: FAIL (%d)" % failures)
	return failures


func _region() -> BrainRegion:
	return BrainRegion.new(&"region-test", &"test", Vector2i.ZERO, Vector3i.ZERO)


func _add(cache: CorticalAreasCache, id: StringName, region: BrainRegion) -> AbstractCorticalArea:
	cache.FEAGI_add_custom_cortical_area(id, &"area", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, region, {}, true)
	return cache.available_cortical_areas[id]


func _rules() -> Array[SingleMappingDefinition]:
	var morphology := PatternMorphology.new(&"release-test-rule", false, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM, [])
	var rules: Array[SingleMappingDefinition] = [SingleMappingDefinition.create_default_mapping(morphology)]
	return rules


func _test_chain_returns_held_mapping_set() -> int:
	var cache := CorticalAreasCache.new()
	var region := _region()
	var set := InterCorticalMappingSet.new(_add(cache, ID_A, region), _add(cache, ID_B, region), _rules())
	var chain: ConnectionChain = set.connection_chain
	if chain.mapping_set != set:
		push_error("chain.mapping_set does not return the held mapping set")
		return 1
	if not chain.is_registered_to_established_mapping_set():
		push_error("chain is not registered to the held mapping set")
		return 1
	print("held mapping set: chain.mapping_set returns it, registered = true")
	return 0


func _test_established_mapping_set_is_released() -> int:
	var cache := CorticalAreasCache.new()
	var region := _region()
	var area_a: AbstractCorticalArea = _add(cache, ID_A, region)
	var area_b: AbstractCorticalArea = _add(cache, ID_B, region)
	var set := InterCorticalMappingSet.new(area_a, area_b, _rules())
	var set_ref: WeakRef = weakref(set)
	var chain_ref: WeakRef = weakref(set.connection_chain)
	var rule_ref: WeakRef = weakref(set.mappings[0].morphology_used)
	set.FEAGI_delete_this_mapping()
	set = null
	var failures: int = 0
	for pair: Array in [["mapping set", set_ref], ["connection chain", chain_ref], ["rule (PatternMorphology)", rule_ref]]:
		if (pair[1] as WeakRef).get_ref() != null:
			push_error("established mapping: %s is still alive after delete and dropping all references (leak)" % pair[0])
			failures += 1
	if failures == 0:
		print("established mapping: set, chain and rule freed")
	return failures


func _test_partial_mapping_set_is_released() -> int:
	var cache := CorticalAreasCache.new()
	var region := _region()
	var area: AbstractCorticalArea = _add(cache, ID_A, region)
	var set := PartialMappingSet.new(true, _rules(), area, region, "")
	# Same wiring as BrainRegion.FEAGI_establish_partial_mappings_from_JSONs, minus the JSON/morphology-cache lookups
	region._partial_mappings.append(set)
	set.mappings_about_to_be_deleted.connect(region._FEAGI_partical_mapping_removed)
	var chain: ConnectionChain = set._connection_chain # no public getter on PartialMappingSet
	if chain.partial_mapping_set != set or not chain.is_registered_to_partial_mapping_set():
		push_error("chain.partial_mapping_set does not return the held partial mapping set")
		return 1
	var set_ref: WeakRef = weakref(set)
	var chain_ref: WeakRef = weakref(chain)
	var rule_ref: WeakRef = weakref(set.mappings[0].morphology_used)
	set.FEAGI_deleted_mapping_set()
	set = null
	chain = null
	var failures: int = 0
	for pair: Array in [["partial mapping set", set_ref], ["rule (PatternMorphology)", rule_ref]]:
		if (pair[1] as WeakRef).get_ref() != null:
			push_error("partial mapping: %s is still alive after the region let go of it (leak)" % pair[0])
			failures += 1
	# The region's open links may still hold the chain (nothing calls FEAGI_prepare_to_delete on a partial set), so only report it.
	print("partial mapping: set and rule freed = %s; chain freed = %s (region open links may keep it)" % [failures == 0, chain_ref.get_ref() == null])
	return failures
