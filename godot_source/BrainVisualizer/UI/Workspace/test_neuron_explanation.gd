extends SceneTree
## Tests what the properties say about a neuron, the neuron search text, and which connections form a firing chain.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Workspace/test_neuron_explanation.gd

var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, got: Variant, want: Variant) -> void:
	var ok: bool = got == want
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if ok else "  got %s, want %s" % [got, want]])
	if not ok:
		_failures += 1


static func _id(letter: String) -> StringName:
	return StringName(Marshalls.utf8_to_base64("c______" + letter))


func _run() -> void:
	var explain: GDScript = load("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/NeuronExplanation.gd")
	var synapses := [
		{"source_neuron_id": 1, "source_cortical_id": "a", "source_cortical_name": "A", "source_x": 1, "weight": 2.0, "postsynaptic_potential": 3.0, "synapse_type": 0},
		{"source_neuron_id": 2, "source_cortical_id": "a", "source_cortical_name": "A", "source_x": 2, "weight": 1.0, "postsynaptic_potential": 1.0, "synapse_type": 0},
		{"source_neuron_id": 3, "source_cortical_id": "b", "source_cortical_name": "B", "weight": 5.0, "postsynaptic_potential": 2.0, "synapse_type": 1},
		{"source_cortical_id": null},
	]
	var none := func(_synapse: Dictionary) -> float: return 1.0
	var uniform := {"a": {"uniform": true, "mp_driven": false}, "b": {"uniform": true, "mp_driven": false}}
	var sources: Array = explain.sources(synapses, uniform, {}, {}, none)
	_check("one entry per area, strongest first", sources.map(func(s: Dictionary) -> String: return s["name"]), ["B", "A"])
	_check("an inhibitory synapse takes away", explain.amount_text(sources[0]), "-10")
	_check("with PSP Uniformity nothing is divided", explain.amount_text(sources[1]), "+7")
	_check("synapses are counted", sources[1]["synapses"], 2)
	_check("and kept per neuron", sources[1]["coordinates"], {Vector3i(1, 0, 0): 6.0, Vector3i(2, 0, 0): 1.0})
	var divided := {"a": {"uniform": false, "mp_driven": false}, "b": {"uniform": false, "mp_driven": false}}
	sources = explain.sources(synapses, divided, {1: {"outgoing": 3}, 2: {"outgoing": 4}}, {}, none)
	var a: Dictionary = sources.filter(func(s: Dictionary) -> bool: return s["id"] == "a")[0]
	var b: Dictionary = sources.filter(func(s: Dictionary) -> bool: return s["id"] == "b")[0]
	_check("without it, each neuron divides by its own synapses: 6/3 + 1/4", explain.amount_text(a), "+2.25")
	_check("no amount before the synapse count is known", explain.amount_text(b), "...")
	_check("nor before the area's settings are", explain.amount_text(explain.sources(synapses, {}, {}, {}, none)[0]), "...")
	var driven := {"a": {"uniform": false, "mp_driven": true}, "b": uniform["b"]}
	var known := {1: {"outgoing": 2, "threshold": 5.0}, 2: {"outgoing": 1, "threshold": 5.0}}
	a = explain.sources(synapses, driven, known, {}, none).filter(func(s: Dictionary) -> bool: return s["id"] == "a")[0]
	_check("MP Driven PSP counts from the threshold: 2*5/2 + 1*5", explain.amount_text(a), "from +10")
	a = explain.sources(synapses, driven, known, {"a": {Vector3i(1, 0, 0): 8.0, Vector3i(2, 0, 0): 6.0}}, none).filter(func(s: Dictionary) -> bool: return s["id"] == "a")[0]
	_check("and is exact once they fired: 2*8/2 + 1*6", explain.amount_text(a), "+14")
	_check("a replay link adds nothing", explain.contribution(synapses[0].merged({"edge_flag_names": ["sequential_memory"]}), 3.0, 1), 0.0)
	var modulators := {
		"gain": {"type": "synaptic.transmission_gain", "magnitude_percent": 50, "driver_cortical_id": "Dg="},
		"gate": {"type": "synaptic.gate", "magnitude_percent": 100, "driver_cortical_id": "Dt=", "graded": true, "full_scale_potential": 10},
		"reward": {"type": "synaptic.reward", "magnitude_percent": 100, "driver_cortical_id": "Dg="},
	}
	_check("a silent gain changes nothing", explain.modulator_factor(["gain"], modulators, {}), 1.0)
	_check("a firing gain of 50 percent", explain.modulator_factor(["gain", "reward"], modulators, {"dg=": 1.0}), 1.5)
	_check("a silent gate closes the connection", explain.modulator_factor(["gate", "gain"], modulators, {"dg=": 1.0}), 0.0)
	_check("a graded gate at half its scale", explain.modulator_factor(["gate"], modulators, {"dt=": 5.0}), 0.5)
	_check("the factor reaches the amount", explain.amount_text(explain.sources(synapses, uniform, {}, {}, func(_s: Dictionary) -> float: return 0.5)[1]), "+3.5")
	_check("small amounts do not read as 0", explain.number(0.00123), "0.00123")
	_check("nor round ones as fractions", [explain.number(0.0), explain.number(4.0), explain.number(250.4)], ["0", "4", "250"])
	var neuron := {"threshold": 4.0, "membrane_potential": 1.5, "incoming_synapse_count": 2, "excitability": 1.0}
	_check("fired", explain.why(neuron, true, ["A"], [], false, true), "Fired: A brought it to its threshold of 4.")
	_check("fired with Space", explain.why(neuron.merged({"by_hand": true}), true, ["A"], [], false, true), "Fired: you fired it.")
	_check("by hand", explain.why(neuron.merged({"fired_with": 1.0}), true, [], [], false, true), "Fired, though below its threshold of 4: by hand or by a device.")
	_check("no strength known", explain.why(neuron, true, [], [], false, true), "Fired: it reached its threshold of 4.")
	_check("below", explain.why(neuron, false, ["A"], [], false, true), "Silent: its potential of 1.5 is below its threshold of 4.")
	_check("at the threshold", explain.why(neuron.merged({"membrane_potential": 5.0}, true), false, ["A"], [], false, true), "Silent: at its threshold of 4, it fires with its next input.")
	_check("inhibited", explain.why(neuron, false, ["A", "B"], ["B"], false, true), "Silent: inhibited by B.")
	_check("quiet inputs", explain.why(neuron, false, [], [], false, true), "Silent: no input fired in the last second.")
	_check("no stream", explain.why(neuron, false, [], [], false, false), "Waiting for live firing from FEAGI.")
	_check("refractory", explain.why(neuron.merged({"refractory_countdown": 1}), false, ["A"], [], false, true), "Silent: refractory for 1 more burst.")
	_check("rests", explain.why(neuron.merged({"refractory_countdown": 3, "consecutive_fire_limit": 2, "consecutive_fire_count": 2}), false, [], [], false, true),
		"Silent: it fired 2 times in a row and rests for 3 more bursts.")
	_check("not connected", explain.why({"threshold": 1.0}, false, [], [], false, true), "Silent: nothing connects to it.")
	var explorer: GDScript = load("res://BrainVisualizer/UI/Workspace/Explorer.gd")
	for typed: String in ["mf_mat 3 58 0", "mf_mat 3, 58, 0", "mf_mat (3,58,0)"]:
		_check("neuron search: " + typed, explorer.split_neuron(typed), {"name": "mf_mat", "at": Vector3i(3, 58, 0)})
	_check("a name with one number is no neuron", explorer.split_neuron("layer 3"), {})
	var live: GDScript = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_LiveConnections.gd")
	var entries: Array = []
	for pair: Array in [["a", "b", false], ["b", "c", false], ["c", "a", false], ["b", "d", false], ["e", "b", true], ["x", "y", false], ["f", "b", false]]:
		entries.append({"key": pair[0] + ">" + pair[1], "src_id": _id(pair[0]), "dst_id": _id(pair[1]), "polarities": [{"inhibitory": pair[2]}]})
	var firing := {}
	for letter in "abcexyf":
		firing[_id(letter)] = true
	var keys := func(through: Dictionary) -> Array:
		var out: Array = live.chain(entries, firing, through).keys()
		out.sort()
		return out
	_check("every connection that carries firing", keys.call({}), ["a>b", "b>c", "c>a", "f>b", "x>y"])
	_check("the chain through one area, loops included", keys.call({_id("c"): true}), ["a>b", "b>c", "c>a", "f>b"])
	_check("a silent area has no chain", keys.call({_id("d"): true}), [])
	firing[&"___power"] = true
	entries.append({"key": "power>a", "src_id": &"___power", "dst_id": _id("a"), "polarities": [{"inhibitory": false}]})
	_check("brain power that feeds one area starts its chain", keys.call({_id("a"): true}), ["a>b", "b>c", "c>a", "f>b", "power>a"])
	for spare in live.POWER_LINES:
		entries.append({"key": "power>%d" % spare, "src_id": &"___power", "dst_id": _id("a"), "polarities": [{"inhibitory": false}]})
	_check("brain power that feeds many areas is left out", keys.call({_id("a"): true}), ["a>b", "b>c", "c>a", "f>b"])
	print("Neuron explanation tests: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	quit(1 if _failures > 0 else 0)
