extends RefCounted
class_name NeuronExplanation
## What feeds one neuron, and why it fired or stayed silent. Works on the /v1/cortical_area/voxel_neurons answer of FEAGI.

const RECENT_MSEC: int = 1000 ## A neuron counts as firing this long after it fired, else the text flickers


## One entry per area that feeds the neuron, strongest first: {id, name, synapses, amount, known, least, factor, coordinates}.
## [param amount] is what all its synapses add when they fire together, and [param coordinates] the same per source neuron.
## - [param rules]: cortical id -> {uniform, mp_driven}, the area's PSP Uniformity and MP Driven PSP.
## - [param neurons]: source neuron id -> {outgoing, threshold}.
## - [param sent]: cortical id -> {coordinate -> potential that neuron last fired with}.
## - [param factor_of]: called with a synapse, gives what its modulators multiply it by.
## Not [param known] while a needed number is missing. [param least] when MP Driven PSP is on and a neuron has not fired yet:
## it is then counted at its threshold, the least it can fire with.
static func sources(synapses: Array, rules: Dictionary, neurons: Dictionary, sent: Dictionary, factor_of: Callable) -> Array[Dictionary]:
	var by_id := {}
	for synapse: Variant in synapses:
		if not synapse is Dictionary or synapse.get("source_cortical_id") == null:
			continue
		var id := String(synapse["source_cortical_id"])
		if not by_id.has(id):
			by_id[id] = {"id": id, "name": str(synapse.get("source_cortical_name", id)), "synapses": 0, "amount": 0.0,
				"known": rules.has(id), "least": false, "factor": 1.0, "coordinates": {}}
		var source: Dictionary = by_id[id]
		source["synapses"] += 1
		var at := Vector3i(int(synapse.get("source_x", 0)), int(synapse.get("source_y", 0)), int(synapse.get("source_z", 0)))
		var rule: Dictionary = rules.get(id, {})
		var neuron: Dictionary = neurons.get(int(synapse.get("source_neuron_id", -1)), {})
		var psp := float(synapse.get("postsynaptic_potential", 0.0))
		if rule.get("mp_driven", false):
			var fired_with: Variant = sent.get(id, {}).get(at)
			source["least"] = source["least"] or fired_with == null
			source["known"] = source["known"] and (fired_with != null or neuron.has("threshold"))
			psp = fired_with if fired_with != null else float(neuron.get("threshold", 0.0))
		var outgoing := 1
		if not rule.get("uniform", false):
			source["known"] = source["known"] and neuron.has("outgoing")
			outgoing = int(neuron.get("outgoing", 1))
		var factor: float = factor_of.call(synapse)
		if factor != 1.0:
			source["factor"] = factor
		var sends := contribution(synapse, psp, outgoing) * factor
		source["amount"] += sends
		source["coordinates"][at] = source["coordinates"].get(at, 0.0) + sends
	var out: Array[Dictionary] = []
	out.assign(by_id.values())
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return absf(a["amount"]) > absf(b["amount"]) if a["amount"] != b["amount"] else a["name"] < b["name"])
	return out


## What one synapse adds, as in FEAGI's synaptic_propagation.rs: weight (the connection's PSP multiplier, changed by learning)
## x [param psp], minus when inhibitory, divided by all [param outgoing] synapses of the source neuron. With PSP Uniformity
## nothing is divided: [param outgoing] is 1. A link that only replays a sequence adds nothing here.
static func contribution(synapse: Dictionary, psp: float, outgoing: int) -> float:
	if "sequential_memory" in synapse.get("edge_flag_names", []):
		return 0.0
	var size := float(synapse.get("weight", 0.0)) * psp / maxi(outgoing, 1)
	return -size if int(synapse.get("synapse_type", 0)) == 1 else size


## What the gain and gate modulators [param ids] multiply a signal by, as in FEAGI's modulator.rs.
## [param definitions]: modulator id -> its settings. [param fired_with]: driver cortical id, lower case -> potential, only while it fires.
static func modulator_factor(ids: Array, definitions: Dictionary, fired_with: Dictionary) -> float:
	var gain := 1.0
	var gate := 0.0
	var gated := false
	for id: Variant in ids:
		var settings: Dictionary = definitions.get(id, {})
		var signal_now := 0.0
		var driver := String(settings.get("driver_cortical_id", "")).to_lower()
		if fired_with.has(driver):
			signal_now = float(settings.get("magnitude_percent", 0.0)) / 100.0
			if settings.get("graded", false):
				signal_now *= minf(fired_with[driver] / maxf(float(settings.get("full_scale_potential", 1.0)), 0.000001), 1.0)
		match settings.get("type", ""):
			"synaptic.transmission_gain":
				gain *= 1.0 + signal_now
			"synaptic.gate":
				gated = true
				gate = maxf(gate, signal_now)
	return gain * gate if gated else gain


static func amount_text(source: Dictionary) -> String:
	if not source["known"]:
		return "..."
	var value: float = source["amount"]
	return "%s%s%s" % ["from " if source["least"] else "", "+" if value > 0.0 else "", number(value)]


static func amount_tooltip(source: Dictionary, rule: Dictionary) -> String:
	if not source["known"]:
		return "Reading from FEAGI"
	var lines: PackedStringArray = ["What it adds when all these synapses fire, with the PSP multiplier included"]
	lines.append("PSP Uniformity is on: every synapse gets the full amount" if rule.get("uniform", false) else \
		"PSP Uniformity is off: each neuron's output is divided among all its synapses")
	if rule.get("mp_driven", false):
		lines.append("MP Driven PSP is on: each neuron sends the membrane potential it fires with" + \
			(", at least its threshold" if source["least"] else ""))
	if source["factor"] != 1.0:
		lines.append("Its modulators multiply it by %s now" % number(source["factor"]))
	return "\n".join(lines)


static func number(value: float) -> String:
	if value == 0.0 or absf(value) >= 100.0:
		return String.num(value, 0).trim_suffix(".0")
	return String.num(value, 2 if absf(value) >= 0.1 else 2 - floori(log(absf(value)) / log(10.0))).trim_suffix(".0")


## One line. [param firing] is true when the neuron fired just now, [param firing_sources] holds the names of source areas whose
## connected neurons fired just now, [param inhibiting] those of them that inhibit. [param sees_firing] is false without a live stream.
static func why(neuron: Dictionary, firing: bool, firing_sources: Array, inhibiting: Array, is_input: bool, sees_firing: bool) -> String:
	var threshold := float(neuron.get("threshold", 0.0))
	var potential := float(neuron.get("membrane_potential", 0.0))
	if not sees_firing:
		return "Waiting for live firing from FEAGI."
	if firing:
		if neuron.get("by_hand", false):
			return "Fired: you fired it."
		if float(neuron.get("fired_with", threshold)) < threshold:
			return "Fired, though below its threshold of %s: by hand or by a device." % number(threshold)
		if firing_sources.is_empty():
			return "Fired: it reached its threshold of %s." % number(threshold)
		return "Fired: %s brought it to its threshold of %s." % [names(firing_sources), number(threshold)]
	var left := int(neuron.get("refractory_countdown", 0))
	if left > 0:
		var limit := int(neuron.get("consecutive_fire_limit", 0))
		var bursts := "%d more burst%s" % [left, "" if left == 1 else "s"]
		if limit > 0 and int(neuron.get("consecutive_fire_count", 0)) >= limit:
			return "Silent: it fired %d times in a row and rests for %s." % [limit, bursts]
		return "Silent: refractory for %s." % bursts
	if int(neuron.get("incoming_synapse_count", 0)) == 0:
		return "Silent: no input from the robot." if is_input else "Silent: nothing connects to it."
	if firing_sources.is_empty():
		return "Silent: no input fired in the last second."
	if not inhibiting.is_empty() and potential < threshold:
		return "Silent: inhibited by %s." % names(inhibiting)
	if potential >= threshold and float(neuron.get("excitability", 1.0)) < 1.0:
		return "Silent: at its threshold, but it fires only %s%% of the time." % number(float(neuron["excitability"]) * 100.0)
	if potential >= threshold: # FEAGI checks a neuron only when something arrives
		return "Silent: at its threshold of %s, it fires with its next input." % number(threshold)
	return "Silent: its potential of %s is below its threshold of %s." % [number(potential), number(threshold)]


static func names(list: Array) -> String:
	if list.size() <= 2:
		return " and ".join(PackedStringArray(list))
	return "%s, %s and %d more" % [list[0], list[1], list.size() - 2]
