extends RefCounted
## BV knows the built-in connection rules by the names of FEAGI 3.0 and by the ones before.


func run() -> int:
	var failed := 0
	for case: Array in [
		["a new connection, FEAGI 3.0", MappingEditorRowGeneric.usual_rule_of({&"All to All": 0, &"Projector": 0}), &"Projector"],
		["a new connection, before", MappingEditorRowGeneric.usual_rule_of({&"projector": 0, &"block_to_block": 0}), &"block_to_block"],
		["no usual rule", MappingEditorRowGeneric.usual_rule_of({&"mine": 0}), &""],
		["a rule of its own name", BuiltInRules.text_for(&"mine"), ""],
	]:
		if case[1] != case[2]:
			failed += 1
			push_error("FAIL %s: got '%s', wanted '%s'" % case)
	for rule_name: StringName in [&"All to All", &"Projector", &"Transpose XY", &"Transpose YZ", &"Transpose XZ", &"Last to First", &"First to Last", &"Sweeper", &"Tile", &"Rotator Z", &"transpose_xy", &"episodic_memory"]:
		if BuiltInRules.text_for(rule_name) == "":
			failed += 1
			push_error("FAIL no description for %s" % rule_name)
	for rule_name: StringName in [&"All to All", &"all_to_all"]:
		var rule := BaseMorphology.new(rule_name, true, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CORE)
		var mappings: Array[SingleMappingDefinition] = [SingleMappingDefinition.create_default_mapping(rule)]
		if MappingRuleMath.count_all_to_all_mapping_rules(mappings) != 1:
			failed += 1
			push_error("FAIL %s is not seen as dense" % rule_name)
	return failed
