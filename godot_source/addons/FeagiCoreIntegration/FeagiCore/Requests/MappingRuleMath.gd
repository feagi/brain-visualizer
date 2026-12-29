extends RefCounted
class_name MappingRuleMath
## What connection rules amount to: how many synapses, how strong, and which can stay. Only calculates, asks FEAGI nothing.


## Names of the rule for dense cartesian connectivity (every source neuron to every destination neuron): since FEAGI 3.0, and before.
const ALL_TO_ALL_MORPHOLOGY_IDS: Array[StringName] = [&"All to All", &"all_to_all"]


## Count mapping rules that use the all_to_all morphology.
static func count_all_to_all_mapping_rules(mappings: Array[SingleMappingDefinition]) -> int:
	var count: int = 0
	for mapping: SingleMappingDefinition in mappings:
		if mapping == null or mapping.morphology_used == null:
			continue
		if mapping.morphology_used.name in ALL_TO_ALL_MORPHOLOGY_IDS:
			count += 1
	return count


## Estimate synapses created by all_to_all: source_neurons * destination_neurons per rule.
static func estimate_all_to_all_synapse_count(
	source_area: AbstractCorticalArea,
	destination_area: AbstractCorticalArea,
	all_to_all_rule_count: int,
) -> int:
	if all_to_all_rule_count <= 0:
		return 0
	var source_neurons: int = maxi(source_area.neuron_count, 0)
	var destination_neurons: int = maxi(destination_area.neuron_count, 0)
	return source_neurons * destination_neurons * all_to_all_rule_count


## Format a non-negative integer with thousands separators for warning dialogs.
static func format_count_with_commas(number: int) -> String:
	var number_str: String = str(maxi(number, 0))
	var formatted_str: String = ""
	var digit_count: int = 0
	for i in range(number_str.length() - 1, -1, -1):
		formatted_str = number_str[i] + formatted_str
		digit_count += 1
		if digit_count % 3 == 0 and i != 0:
			formatted_str = "," + formatted_str
	return formatted_str


## Describe an area's dimensions and neuron count for the all_to_all warning body.
static func format_area_neuron_summary(area: AbstractCorticalArea) -> String:
	var dims: Vector3i = area.dimensions_3D
	return "%s (%d×%d×%d = %s neurons)" % [
		String(area.friendly_name),
		dims.x,
		dims.y,
		dims.z,
		format_count_with_commas(area.neuron_count),
	]


const DENSE_SYNAPSES: int = 100000 ## Fewer than this FEAGI makes without noticeable load, so there is nothing to ask


## The modulators of each rule, sorted.
static func modulators_of(rules: Array) -> Array:
	return rules.map(func(rule: Variant) -> Array:
		var ids: Variant = rule.get("modulators") if rule is Dictionary else null
		var out: Array = (ids as Array).map(func(id: Variant) -> String: return str(id)) if ids is Array else []
		out.sort()
		return out)


## [param known] is what FEAGI lists: modulator id to definition. Reward learning without a reward never changes a weight,
## so such a rule becomes one that does not learn.
static func without_deleted_modulators(rules: Array, known: Dictionary) -> Array:
	var out: Array = rules.duplicate(true)
	for rule: Variant in out:
		if not rule is Dictionary:
			continue
		var ids: Array = (rule["modulators"] as Array).filter(func(id: Variant) -> bool: return known.has(str(id))) if rule.get("modulators") is Array else []
		if rule.has("modulators"):
			rule["modulators"] = ids
		if rule.get("plasticity_mode", "") != "rstdp" or ids.any(func(id: Variant) -> bool: return known[str(id)] is Dictionary and "synaptic.reward" in known[str(id)].values()):
			continue
		if rule.get("morphology_id", "") == "associative_memory": # FEAGI only has these with learning
			rule["plasticity_mode"] = "stdp"
			continue
		for key: String in ["plasticity_mode", "plasticity_constant", "ltp_multiplier", "ltd_multiplier", "plasticity_window", "eligibility_decay_bursts"]:
			rule.erase(key)
		rule["plasticity_flag"] = false
	return out


static func with_stored_numbers(rules: Array, stored: String) -> Array:
	var parts: PackedStringArray = stored.split("\"morphology_id\"")
	var out: Array = rules.duplicate(true)
	for i in out.size():
		if not out[i] is Dictionary:
			continue
		var rule: Dictionary = out[i]
		var part: String = parts[i + 1] if i + 1 < parts.size() else ""
		for key: String in ["morphology_scalar", "postSynapticCurrent_multiplier", "synaptic_delay_bursts"]:
			if not rule.has(key):
				continue
			var at: int = part.find("\"%s\":" % key)
			if at < 0:
				if key == "synaptic_delay_bursts" and part != "" and int(rule[key]) == 1:
					rule.erase(key)
				elif key != "postSynapticCurrent_multiplier":
					rule[key] = _as_number(rule[key], false)
				continue
			var from: int = at + key.length() + 3
			var text: String = part.substr(from, part.find("]" if part[from] == "[" else ",", from) - from) if key != "synaptic_delay_bursts" \
					else part.substr(from, 12).get_slice(",", 0).get_slice("}", 0)
			rule[key] = _as_number(rule[key], text.contains(".") or text.contains("e"))
	return out


static func _as_number(value: Variant, fraction: bool) -> Variant:
	if value is Array:
		return value.map(func(one: Variant) -> Variant: return _as_number(one, fraction))
	if not (value is float or value is int):
		return value
	return float(value) if fraction or float(value) != roundf(float(value)) else int(value)


const RULES_WITHOUT_SYNAPSES: Array[String] = ["episodic_memory", "episodic_scan", "associative_memory", "sequential_memory", "memory_replay", "classifier_sample", "classifier_class"]


## Whether FEAGI took rules that fit none of the neurons. Rules of memory areas never make synapses at this point.
static func connects_nothing(rules: Array[Dictionary], answer: Dictionary) -> bool:
	return not rules.is_empty() and int(answer.get("synapse_count", 1)) == 0 \
			and not rules.any(func(rule: Dictionary) -> bool: return String(rule.get("morphology_id", "")) in RULES_WITHOUT_SYNAPSES)


## How many neurons of [param area] the rules can use at that end. All of them, unless every rule is a pattern that names positions.
static func neurons_in_rules(area: AbstractCorticalArea, rules: Array[Dictionary], is_source: bool) -> int:
	var known: Dictionary = FeagiCore.feagi_local_cache.morphologies.available_morphologies
	var voxels := 0
	for rule in rules:
		var pattern := known.get(StringName(str(rule.get("morphology_id", ""))), null) as PatternMorphology
		if pattern == null:
			return _neurons_of(area)
		voxels += voxels_in_patterns(pattern.patterns, area.dimensions_3D, is_source)
	return clampi(voxels * maxi(area.cortical_neuron_per_vox_count, 1), 1, _neurons_of(area))


static func voxels_in_patterns(patterns: Array[PatternVector3Pairs], dimensions: Vector3i, is_source: bool) -> int:
	var single := {}
	var spread := 0
	for pair in patterns:
		var side: PatternVector3 = pair.incoming if is_source else pair.outgoing
		var tokens: Array[PatternVal] = [side.x, side.y, side.z]
		if tokens.all(func(token: PatternVal) -> bool: return token.isInt):
			single[Vector3i(tokens[0].data, tokens[1].data, tokens[2].data)] = true
			continue
		var count := 1
		for axis in 3:
			count *= 1 if tokens[axis].isInt else dimensions[axis]
		spread += count
	return mini(single.size() + spread, dimensions.x * dimensions.y * dimensions.z)


static func _neurons_of(area: AbstractCorticalArea) -> int:
	return area.dimensions_3D.x * area.dimensions_3D.y * area.dimensions_3D.z * maxi(area.cortical_neuron_per_vox_count, 1)


## What a neuron that is reached gets on average when all of [param sources] fire and each divides [param output] among its synapses.
static func share(output: float, sources: int, destinations: int, synapses: int) -> float:
	return output * mini(sources, synapses) / maxi(mini(destinations, synapses), 1)
