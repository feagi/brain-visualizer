extends "res://tests/support/FakeFeagiTest.gd"
## A modulator in use: FEAGI refuses to delete it, so it is taken off its areas and connections first, and put back
## when the delete is refused all the same. Undo of the delete connects it again, and only a FEAGI older than 3.0
## needs the connection made anew for that. FEAGI 3.0 can't bring R-STDP back, so a modulator on such a connection
## stays where it is.
## Run: python3 tests/run_godot_tests.py -k test_delete_used_modulator

const USAGE := "/v1/modulator/usage/dopamine"
const DELETE := "DELETE /v1/modulator/modulator"


func _ready() -> void:
	if not await boot():
		get_tree().quit(exit_code())
		return
	var user := add_area(&"Y19fdXNlcl8=", &"user")
	var source := add_area(&"Y19fc291cmM=", &"source")
	var target := add_area(&"Y19fdGFyZ2U=", &"target")
	feagi.area_properties[String(user.cortical_ID)] = {"modulators": ["dopamine", "serotonin"]}
	feagi.modulators = {"dopamine": {"type": "synaptic.reward", "driver_cortical_id": "Y19fZHJ2cl8="}, "serotonin": {"type": "neuron.gate"}}
	var pair := {"src": String(source.cortical_ID), "dst": String(target.cortical_ID)}
	feagi.modulator_usage = {"areas": [String(user.cortical_ID)], "mappings": [pair, pair]}
	var learning := [{"morphology_id": "projector", "modulators": ["dopamine"], "plasticity_flag": true, "plasticity_mode": "rstdp",
		"plasticity_constant": 1, "synaptic_delay_bursts": 1},
		{"morphology_id": "projector", "modulators": ["dopamine"], "plasticity_flag": true, "plasticity_mode": "stdp",
		"eligibility_decay_bursts": 0, "synaptic_delay_bursts": 1}]
	feagi.mapping_rules = learning.duplicate(true)
	var steps: Array[String] = []
	FeagiCore.requests.changes.active = true
	FeagiCore.requests.changes.edited.connect(func(label: String, _parts: Array[Dictionary]) -> void: steps.append(label))

	feagi.clear()
	var output: FeagiRequestOutput = await FeagiCore.requests.modulators.delete_modulator("dopamine")
	await settle()
	var writes := _writes()
	check("deleted", output.success, output.failed_requirement_key)
	check("off the area and the connection before the delete", writes == ["area", "mapping", "delete"], writes)
	var areas_sent: Array = feagi.bodies("PUT", "/v1/cortical_area/cortical_area")
	check("the area keeps its other modulator", areas_sent.size() == 1 and areas_sent[0]["modulators"] == ["serotonin"], areas_sent)
	var mappings_sent: Array = feagi.bodies("PUT", "/v1/cortical_mapping/mapping_properties")
	check("a connection that learns is written once, so it keeps what it learned", mappings_sent.size() == 1, mappings_sent)
	var rule: Dictionary = mappings_sent[0]["mapping_string"][0] if mappings_sent.size() == 1 else {}
	check("the rule loses the reward and stops learning", rule.get("modulators") == [] and rule.get("plasticity_flag") == false, mappings_sent)
	check("said that it no longer learns", "no longer learns" in notices(), notices())
	var sent: String = "".join(feagi.texts)
	check("counts are sent as whole numbers", "\"eligibility_decay_bursts\":0" in sent and not "\"eligibility_decay_bursts\":0." in sent, sent)
	check("one step of undo", steps == ["deletion of modulator dopamine"], steps)

	feagi.failing = {DELETE: 409}
	feagi.area_properties[String(user.cortical_ID)] = {"modulators": ["dopamine", "serotonin"]}
	feagi.mapping_rules = learning.duplicate(true)
	steps.clear()
	feagi.clear()
	output = await FeagiCore.requests.modulators.delete_modulator("dopamine")
	await settle()
	writes = _writes()
	check("a refused delete is a failure", not output.success)
	check("its users get it back, the connection written once each way", writes == ["area", "mapping", "delete", "area", "mapping"], writes)
	var back: Array = feagi.area_properties[String(user.cortical_ID)]["modulators"]
	check("the area has it again", "dopamine" in back and "serotonin" in back, back)
	check("no step of undo", steps.is_empty(), steps)
	mappings_sent = feagi.bodies("PUT", "/v1/cortical_mapping/mapping_properties")
	rule = mappings_sent[-1]["mapping_string"][0] if not mappings_sent.is_empty() else {}
	check("the rule learns with the reward again", rule.get("modulators") == ["dopamine"] and rule.get("plasticity_flag") == true, rule)

	# A write that FEAGI makes, with an answer that never arrives
	for lost_write: String in ["PUT /v1/cortical_area/cortical_area", "PUT /v1/cortical_mapping/mapping_properties"]:
		var what := "the connection" if "mapping" in lost_write else "the area"
		feagi.failing = {}
		feagi.lost = {lost_write: 409}
		feagi.area_properties[String(user.cortical_ID)] = {"modulators": ["dopamine", "serotonin"]}
		feagi.mapping_rules = learning.duplicate(true)
		feagi.clear()
		output = await FeagiCore.requests.modulators.delete_modulator("dopamine")
		await settle()
		check("no delete after a lost answer for %s" % what, not output.success and "delete" not in _writes(), _writes())
		back = feagi.area_properties[String(user.cortical_ID)]["modulators"]
		check("with a lost answer for %s, the area has it" % what, "dopamine" in back and "serotonin" in back, back)
		rule = feagi.mapping_rules[0]
		check("with a lost answer for %s, the connection has it" % what, rule.get("modulators") == ["dopamine"] and rule.get("plasticity_flag") == true, rule)

	# FEAGI 3.0 and a connection that learns with R-STDP: nothing is changed, and FEAGI refuses the delete of one in use
	FeagiCore.network._set_feagi_protocol(FEAGINetworking.FEAGI_PROTOCOL.ZENOH, "test")
	feagi.newer = true
	feagi.lost = {}
	feagi.failing = {DELETE: 409}
	feagi.modulator_usage = {"areas": [String(user.cortical_ID)], "mappings": [pair]}
	feagi.area_properties[String(user.cortical_ID)] = {"modulators": ["dopamine", "serotonin"]}
	feagi.mapping_rules = learning.duplicate(true)
	steps.clear()
	feagi.clear()
	output = await FeagiCore.requests.modulators.delete_modulator("dopamine")
	await settle()
	check("with FEAGI 3.0 and R-STDP, the delete is refused", not output.success)
	check("with FEAGI 3.0 and R-STDP, neither the area nor the connection is written", _writes() == ["delete"], _writes())
	check("with FEAGI 3.0 and R-STDP, the connection learns as before", feagi.mapping_rules == learning, feagi.mapping_rules)
	check("with FEAGI 3.0 and R-STDP, no step of undo", steps.is_empty(), steps)
	check("with FEAGI 3.0 and R-STDP, no warning", not "Not everything" in notices(), notices())
	feagi.failing = {}

	# The real undo of the delete, with FEAGI 3.0 and with the older one
	add_area(&"Y19fZHJ2cl8=", &"trigger")
	# Undo reads the brain again, so FEAGI has to know the areas
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		feagi.geometry[String(area.cortical_ID)] = {"cortical_name": String(area.friendly_name), "cortical_group": "CUSTOM", "cortical_type": "custom",
			"cortical_dimensions": [4, 1, 1], "coordinates_3d": [10, 10, 10], "parent_region_id": "root"}
	var gated := learning.duplicate(true) # FEAGI 3.0 has no R-STDP
	for gated_rule: Dictionary in gated:
		gated_rule["plasticity_mode"] = "stdp"
	BV.UI.undo._set_history_accepting(true)
	for newer: bool in [true, false]:
		var version := "FEAGI 3.0" if newer else "the older FEAGI"
		FeagiCore.network._set_feagi_protocol(FEAGINetworking.FEAGI_PROTOCOL.ZENOH if newer else FEAGINetworking.FEAGI_PROTOCOL.LEGACY, "test")
		feagi.newer = newer
		feagi.modulators["dopamine"]["type"] = "synaptic.gate" if newer else "synaptic.reward"
		feagi.area_properties[String(user.cortical_ID)] = {"modulators": ["dopamine", "serotonin"], "parent_region_id": "root"}
		feagi.mapping_rules = (gated if newer else learning).duplicate(true)
		output = await FeagiCore.requests.modulators.delete_modulator("dopamine")
		await settle()
		check("with %s, deleted before the undo" % version, output.success, output.failed_requirement_key)
		var said_before := notices().count("starts learning anew")
		feagi.clear()
		await BV.UI.undo.run_position_history(false)
		await settle()
		mappings_sent = feagi.bodies("PUT", "/v1/cortical_mapping/mapping_properties")
		check("with %s, undo writes the connection %s" % [version, "once" if newer else "three times, to make it anew"],
				mappings_sent.size() == (1 if newer else 3), mappings_sent)
		rule = feagi.mapping_rules[0]
		check("with %s, undo gives the rule its modulator and learning back" % version,
				rule.get("modulators") == ["dopamine"] and rule.get("plasticity_flag") == true, rule)
		var said := notices().count("starts learning anew") - said_before
		check("with %s, %s that it learns anew" % [version, "nothing says" if newer else "it says"], said == (0 if newer else 1), notices())
	get_tree().quit(exit_code())


## The changing calls so far, one word each.
func _writes() -> Array:
	return feagi.writes().map(func(write: String) -> String:
		return "delete" if write.begins_with("DELETE") else "mapping" if "mapping_properties" in write else "area")
