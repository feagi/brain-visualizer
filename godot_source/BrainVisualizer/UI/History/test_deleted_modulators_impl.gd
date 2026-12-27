extends RefCounted


static func run() -> int:
	var failed := 0
	var parts: Array[Dictionary] = [
		{"kind": GenomeChangeLog.MODULATOR, "id": &"leak_1", "before": {"magnitude_percent": 1}, "after": {"magnitude_percent": 2}},
		{"kind": GenomeChangeLog.AREA, "id": &"a", "before": {"modulators": []}, "after": {"modulators": ["leak_1", "easy"]}},
		{"kind": GenomeChangeLog.MAPPING, "id": &"a", "destination": &"b", "before": [{"modulators": ["leak_1"]}], "after": []},
		{"kind": GenomeChangeLog.MODULATOR_NAME, "id": &"", "before": "old", "after": "easy"},
	]
	var gone: PackedStringArray = []
	var left := GenomeChangeApplier.without_deleted_modulators(parts, ["easy"], false, gone)
	failed += _check("the change of the deleted one is left out", left.size() == 3)
	failed += _check("an area keeps the others", left[0]["after"]["modulators"] == ["easy"])
	failed += _check("a connection loses it", left[1]["before"][0]["modulators"].is_empty())
	failed += _check("the parts stay the same objects, for new area ids", is_same(left[0], parts[1]))
	failed += _check("it is named once", gone == PackedStringArray(["leak_1"]))
	gone.clear()
	GenomeChangeApplier.without_deleted_modulators(left, ["easy"], false, gone)
	failed += _check("nothing is gone the second time", gone.is_empty())
	var made: Array[Dictionary] = [{"kind": GenomeChangeLog.MODULATOR_CREATED, "id": &"new", "before": null, "after": {}},
		{"kind": GenomeChangeLog.AREA, "id": &"a", "before": {"modulators": []}, "after": {"modulators": ["new"]}}]
	gone.clear()
	left = GenomeChangeApplier.without_deleted_modulators(made, [], true, gone)
	failed += _check("one that this step makes is not missing", left.size() == 2 and gone.is_empty() and left[1]["after"]["modulators"] == ["new"])
	left = GenomeChangeApplier.without_deleted_modulators(made, [], false, gone)
	failed += _check("one that is gone can't be taken back", left.size() == 1 and gone == PackedStringArray(["new"]))
	var renamed: Array[Dictionary] = [{"kind": GenomeChangeLog.MODULATOR_NAME, "id": &"", "before": "gain_1", "after": "boost"},
		{"kind": GenomeChangeLog.MODULATOR, "id": &"boost", "before": {"magnitude_percent": 1}, "after": {"magnitude_percent": 99}}]
	gone.clear()
	left = GenomeChangeApplier.without_deleted_modulators(renamed, ["gain_1"], true, gone)
	failed += _check("a rename and its new values are both redone", left.size() == 2 and gone.is_empty())
	left = GenomeChangeApplier.without_deleted_modulators(renamed, [], true, gone)
	failed += _check("a renamed one that is gone stays gone", left.is_empty())
	var learning := {"morphology_id": "all_to_all", "plasticity_flag": true, "plasticity_mode": "rstdp", "plasticity_constant": 2, "modulators": ["reward_1", "gate_1"]}
	var known := {"reward_1": {"type": "synaptic.reward"}, "gate_1": {"type": "synaptic.gate"}}
	failed += _check("a rule with its reward stays as it is", MappingRuleMath.without_deleted_modulators([learning], known) == [learning])
	known.erase("reward_1")
	var rule: Dictionary = MappingRuleMath.without_deleted_modulators([learning], known)[0]
	failed += _check("without a reward it does not learn", rule["plasticity_flag"] == false and not rule.has("plasticity_mode"))
	failed += _check("and keeps the modulators that are left", rule["modulators"] == ["gate_1"])
	failed += _check("the rule that was given is not changed", learning["plasticity_mode"] == "rstdp" and learning["modulators"].size() == 2)
	learning["morphology_id"] = "associative_memory"
	failed += _check("an associative memory always learns", MappingRuleMath.without_deleted_modulators([learning], known)[0]["plasticity_mode"] == "stdp")
	var settings := {"modulators": ["reward_1", "gate_1"], "neuron_fire_threshold": 2}
	failed += _check("an area that comes back does so without deleted ones", DeleteAreaApplier.only_modulators_in(settings, known) == {"modulators": ["gate_1"], "neuron_fire_threshold": 2})
	failed += _check("what was remembered of it stays whole", settings["modulators"].size() == 2)
	return 1 if failed > 0 else 0


static func _check(what: String, ok: bool) -> int:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	return 0 if ok else 1
