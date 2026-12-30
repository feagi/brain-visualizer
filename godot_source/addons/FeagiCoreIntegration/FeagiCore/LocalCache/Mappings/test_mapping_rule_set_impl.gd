extends RefCounted


class Rules extends MappingRuleSet:
	func _init(rules: Array[SingleMappingDefinition]) -> void:
		_mappings = rules


static func run() -> int:
	var failed := 0
	var plus := _rule(&"projector", 1.0)
	var minus := _rule(&"projector", -1.0)
	var episodic := _rule(&"episodic_memory", 1.0)
	var associative := _rule(&"associative_memory", 1.0)
	var none := Rules.new([])
	failed += _check("no rules: empty, no memory, not plastic", none.is_empty() and none.number_mappings == 0 and not none.is_every_mapping_episodic()
		and not none.is_every_mapping_memory_kind() and not none.is_any_mapping_plastic())
	failed += _check("excitatory", Rules.new([plus]).get_PSP_signal_type() == MappingsCache.SIGNAL_TYPE.EXCITATORY)
	failed += _check("inhibitory", Rules.new([minus]).get_PSP_signal_type() == MappingsCache.SIGNAL_TYPE.INHIBITORY)
	failed += _check("mixed", Rules.new([plus, minus]).get_PSP_signal_type() == MappingsCache.SIGNAL_TYPE.MIXED and Rules.new([plus, minus]).is_PSP_multiplers_mixed_sign())
	failed += _check("one plastic rule is enough", Rules.new([plus, _rule(&"projector", 1.0, true)]).is_any_mapping_plastic() and not Rules.new([plus]).is_any_mapping_plastic())
	failed += _check("episodic needs every rule", Rules.new([episodic]).is_every_mapping_episodic() and not Rules.new([episodic, plus]).is_every_mapping_episodic())
	failed += _check("associative is memory, not episodic", Rules.new([episodic, associative]).is_every_mapping_memory_kind()
		and not Rules.new([episodic, associative]).is_every_mapping_episodic() and Rules.new([plus, associative]).is_any_mapping_associative_memory())
	failed += _check("a rule without its shape", not Rules.new([SingleMappingDefinition.new(null, Vector3i.ONE, 1.0, false)]).is_every_mapping_memory_kind())
	# Loaded here, as the class reads the autoloads
	var mappings: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Requests/MappingRequests.gd")
	failed += _check("a refused delete", mappings.describe_refused_change(&"A", &"B", true, true) == "Delete failed")
	failed += _check("a refused edit of a connection", mappings.describe_refused_change(&"A", &"B", false, true) == "FEAGI didn't save this connection.")
	failed += _check("a refused new connection", mappings.describe_refused_change(&"A", &"B", false, false) == "A is not connected to B.")
	return failed


static func _rule(shape: StringName, strength: float, plastic: bool = false) -> SingleMappingDefinition:
	return SingleMappingDefinition.new(BaseMorphology.new(shape, false, BaseMorphology.MORPHOLOGY_INTERNAL_CLASS.CUSTOM), Vector3i.ONE, strength, plastic)


static func _check(what: String, ok: bool) -> int:
	if ok:
		print("ok  ", what)
		return 0
	push_error("FAIL " + what)
	return 1
