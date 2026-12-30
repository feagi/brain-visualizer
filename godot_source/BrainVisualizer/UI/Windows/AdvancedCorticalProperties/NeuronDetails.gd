extends VBoxContainer
class_name NeuronDetails
## Under the layer picker, for one selected neuron: why it fired or stayed silent, its potential and threshold, and the areas
## that feed it. The synapses are read once, the state again every [constant ASK_SEC] seconds.

const ASK_SEC: float = 1.5
const MAX_PAGES: int = 10 ## of 50 synapses
const PARALLEL: int = 4 ## requests at a time
const DECODE_SOURCE: StringName = &"neuron_details"
const GROUP: StringName = &"neuron_details"

var _area: AbstractCorticalArea
var _neuron: Vector3i = Vector3i(-1, -1, -1)
var _state: Dictionary = {} # the neuron as FEAGI last reported it
var _sources: Array[Dictionary] = []
var _synapses: Array = []
var _rules: Dictionary = {} # source cortical id -> {uniform, mp_driven}
var _source_neurons: Dictionary = {} # neuron id -> {outgoing, threshold}
var _to_read: Array = []
var _modulators: Dictionary = {} # id -> settings
var _sent: Dictionary = {} # source cortical id -> {coordinate -> potential it last fired with}
var _drivers: Dictionary = {} # driver cortical id, lower case -> {msec, potential}; potential is null when the frame has none
var _asking: bool = false
var _loaded: bool = false
var _seen_burst: bool = false
var _neurons_here: int = 1
var _fired_at: int = -NeuronExplanation.RECENT_MSEC
var _fired_with: Variant = null # potential it last fired with; null when the frame only says that it fired
var _by_hand: bool = false
var _by_hand_seen: int = -1
var _source_fired_at: Dictionary = {} # source cortical id, lower case -> {coordinate -> msec}
var _why: Label
var _potential: Label
var _threshold: Label
var _inputs_title: Label
var _inputs: GridContainer
var _ask: Timer


func _init(area: AbstractCorticalArea) -> void:
	name = "NeuronDetails"
	visible = false
	_area = area
	_why = Label.new()
	_why.name = "Why"
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_why)
	var facts := GridContainer.new()
	facts.columns = 2
	add_child(facts)
	_potential = _add_fact(facts, "Membrane Potential")
	_threshold = _add_fact(facts, "Firing Threshold")
	_inputs_title = Label.new()
	add_child(_inputs_title)
	_inputs = GridContainer.new()
	_inputs.name = "Inputs"
	_inputs.columns = 3
	add_child(_inputs)


func _ready() -> void:
	_ask = Timer.new()
	_ask.wait_time = ASK_SEC
	_ask.timeout.connect(_ask_state)
	add_child(_ask)
	var show := Timer.new()
	show.wait_time = 0.2
	show.autostart = true
	show.timeout.connect(_show)
	add_child(show)
	FeagiCore.network.visualization_sink.decoded_areas.connect(_on_burst)


	add_to_group(GROUP)


func _exit_tree() -> void:
	_listen([])


## After a change to the connections: what it read of them no longer holds.
func read_again() -> void:
	if not visible or not _loaded:
		return
	_loaded = false
	_rules = {}
	_source_neurons = {}
	_to_read = []
	_modulators = {}
	_load(_neuron)


## Null, or no single neuron, hides it.
func show_neuron(neuron: Variant) -> void:
	if neuron == null:
		if visible:
			visible = false
			_neuron = Vector3i(-1, -1, -1)
			_ask.stop()
			_listen([])
		return
	if neuron == _neuron:
		return
	_neuron = neuron
	visible = true
	_state = {}
	_sources = []
	_loaded = false
	_fired_at = -NeuronExplanation.RECENT_MSEC
	_source_fired_at = {}
	_synapses = []
	_rules = {}
	_source_neurons = {}
	_to_read = []
	_modulators = {}
	_sent = {}
	_drivers = {}
	_why.text = "Loading..."
	_show_facts()
	_show_sources()
	_listen([String(_area.cortical_ID)])
	_ask.start()
	_load(_neuron)


#region Asking FEAGI

func _load(wanted: Vector3i) -> void:
	var synapses: Array = []
	for page in MAX_PAGES:
		var answer := await _read(wanted, page)
		if wanted != _neuron or not is_inside_tree():
			return
		if answer.is_empty():
			_why.text = "FEAGI has no neuron here."
			_ask.stop()
			return
		_state = answer
		synapses.append_array(answer.get("incoming_synapses", []))
		if not answer.get("incoming_synapses_has_more", false):
			break
	_synapses = synapses
	_loaded = true
	_work_out()
	_show_sources()
	await _read_rules(wanted)
	if wanted != _neuron or not is_inside_tree():
		return
	var ids: Array = [String(_area.cortical_ID)]
	ids.append_array(_rules.keys())
	for id: String in _modulators:
		ids.append(String(_modulators[id].get("driver_cortical_id", "")))
	_listen(ids)
	_show()
	for i in PARALLEL:
		_read_source_neurons(wanted)


## Reads the source areas' PSP settings (BV only knows them once an area was read) and the modulators on the connections.
func _read_rules(wanted: Vector3i) -> void:
	var areas: Array[AbstractCorticalArea] = []
	for source in _sources:
		var area := _area_of(source["id"])
		if area != null:
			areas.append(area)
	var answers := {}
	if not areas.is_empty():
		var output: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_areas(areas, false)
		if output.has_errored or output.has_timed_out:
			return # the amounts stay unknown rather than wrong
		answers = output.decode_response_as_dict()
	if areas.any(func(area: AbstractCorticalArea) -> bool: return is_instance_valid(area) and not _modulator_ids(area).is_empty()):
		var output: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
		if wanted == _neuron and not output.has_errored and not output.has_timed_out:
			_modulators = output.decode_response_as_dict()
	if wanted != _neuron:
		return
	for area in areas:
		var settings: Variant = answers.get(String(area.cortical_ID)) if is_instance_valid(area) else null
		if settings is Dictionary and settings.has("neuron_psp_uniform_distribution"):
			_rules[String(area.cortical_ID)] = {"uniform": settings["neuron_psp_uniform_distribution"] == true,
				"mp_driven": settings.get("neuron_mp_driven_psp", false) == true}
	var asked := {}
	for synapse: Dictionary in _synapses:
		var id := str(synapse.get("source_cortical_id"))
		var rule: Dictionary = _rules.get(id, {})
		if rule.is_empty() or (rule["uniform"] and not rule["mp_driven"]):
			continue
		# A memory is read by its area and number. A synapse only gives a neuron ID, so a memory source isn't read.
		if _area_of(id) is MemoryCorticalArea:
			continue
		var at := Vector3i(int(synapse.get("source_x", 0)), int(synapse.get("source_y", 0)), int(synapse.get("source_z", 0)))
		if not asked.has([id, at]):
			asked[[id, at]] = true
			_to_read.append([id, at])


## How many synapses each source neuron has, which divides its output, and the threshold it fires at.
func _read_source_neurons(wanted: Vector3i) -> void:
	while wanted == _neuron and is_inside_tree() and not _to_read.is_empty():
		var next: Array = _to_read.pop_front()
		var output: FeagiRequestOutput = await FeagiCore.requests.neurons.get_voxel_neurons(next[0], next[1].x, next[1].y, next[1].z)
		if output.has_errored or output.has_timed_out or wanted != _neuron:
			continue
		for neuron: Variant in output.decode_response_as_dict().get("neurons", []):
			if neuron is Dictionary:
				_source_neurons[int(neuron.get("neuron_id", neuron.get("id", -1)))] = {
					"outgoing": int(neuron.get("outgoing_synapse_count", 1)), "threshold": float(neuron.get("threshold", 0.0))}


func _ask_state() -> void:
	if _asking or not _loaded or not is_visible_in_tree():
		return
	_asking = true
	var wanted := _neuron
	var answer := await _read(wanted, 0)
	_asking = false
	if wanted != _neuron or answer.is_empty():
		return
	var total_before := int(_state.get("incoming_synapse_count", 0))
	_state = answer
	if int(answer.get("incoming_synapse_count", 0)) != total_before:
		_load(wanted) # connected or disconnected meanwhile
		return
	var page: Array = answer.get("incoming_synapses", []) # learning changes the weights
	if page.size() <= _synapses.size():
		_synapses = page + _synapses.slice(page.size())


func _read(at: Vector3i, page: int) -> Dictionary:
	var output: FeagiRequestOutput = await FeagiCore.requests.neurons.get_voxel_neurons(String(_area.cortical_ID), at.x, at.y, at.z, page)
	if output.has_errored or output.has_timed_out:
		return {}
	var neurons: Variant = output.decode_response_as_dict().get("neurons", [])
	_neurons_here = neurons.size() if neurons is Array else 0
	return best_connected(neurons if neurons is Array else [])


## A voxel can hold several neurons, and after a change of the density some have no input. The first with the most inputs says most.
static func best_connected(neurons: Array) -> Dictionary:
	var best: Dictionary = {}
	for neuron: Variant in neurons:
		if neuron is Dictionary and (best.is_empty() or int(neuron.get("incoming_synapse_count", 0)) > int(best.get("incoming_synapse_count", 0))):
			best = neuron
	return best


static func _area_of(cortical_id: String) -> AbstractCorticalArea:
	return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(cortical_id))


func _rules_from(source: AbstractCorticalArea) -> Array:
	var connection: InterCorticalMappingSet = _area.recursive_mappings.get(source) if source == _area else _area.afferent_mappings.get(source)
	return [] if connection == null else connection.mappings


func _modulator_ids(source: AbstractCorticalArea) -> Array:
	var ids := []
	for rule: SingleMappingDefinition in _rules_from(source):
		ids.append_array(rule.modulator_ids)
	return ids


## A synapse only tells that it has modulators (its group is not 0). Which ones follows from the connection it came from: the
## rule with modulators, and of several the one with this sign and PSP multiplier.
func _factor_of(synapse: Dictionary) -> float:
	var source := _area_of(str(synapse.get("source_cortical_id")))
	if int(synapse.get("modulation_group", 0)) == 0 or source == null:
		return 1.0
	var rules := _rules_from(source).filter(func(rule: SingleMappingDefinition) -> bool: return not rule.modulator_ids.is_empty())
	if rules.size() > 1:
		var weight := float(synapse.get("weight", 0.0)) * (-1.0 if int(synapse.get("synapse_type", 0)) == 1 else 1.0)
		var same := rules.filter(func(rule: SingleMappingDefinition) -> bool: return is_equal_approx(rule.post_synaptic_current_multiplier, weight))
		if not same.is_empty():
			rules = same
	if rules.is_empty():
		return 1.0
	var firing := {}
	for id: String in _drivers:
		if Time.get_ticks_msec() - _drivers[id]["msec"] < NeuronExplanation.RECENT_MSEC:
			# A graded modulator needs the driver's potential. Unknown is not 0, so the factor is left out.
			if _drivers[id]["potential"] == null and _needs_potential(rules[0].modulator_ids, id):
				return 1.0
			firing[id] = 0.0 if _drivers[id]["potential"] == null else _drivers[id]["potential"] # not read unless graded
	return NeuronExplanation.modulator_factor(rules[0].modulator_ids, _modulators, firing)


func _needs_potential(ids: Array, driver: String) -> bool:
	return ids.any(func(id: Variant) -> bool:
		var settings: Dictionary = _modulators.get(id, {})
		return settings.get("graded", false) and String(settings.get("driver_cortical_id", "")).to_lower() == driver)


func _work_out() -> void:
	_sources = NeuronExplanation.sources(_synapses, _rules, _source_neurons, _sent, _factor_of)

#endregion

#region Live firing

func _listen(ids: Array) -> void:
	FeagiCore.network.visualization_sink.bulk_decode_registry.set_source_ids(DECODE_SOURCE, ids)


func _on_burst(areas: Dictionary) -> void:
	if not visible:
		return
	_seen_burst = true
	var now := Time.get_ticks_msec()
	for key: Variant in areas:
		var id := String(key).to_lower()
		var data: Dictionary = areas[key]
		var x: PackedInt32Array = data.get("x_array", PackedInt32Array())
		var y: PackedInt32Array = data.get("y_array", PackedInt32Array())
		var z: PackedInt32Array = data.get("z_array", PackedInt32Array())
		if id == String(_area.cortical_ID).to_lower():
			var own := VoxelInspectorSummary.firing_membrane_at_coordinate(x, y, z, data.get("p_array", PackedFloat32Array()), _neuron)
			if own["found"]:
				_fired_at = now
				_fired_with = own["value"] if own["has_strength"] else null
				_note_fired_by_hand(now)
		if not x.is_empty() and _modulators.values().any(func(settings: Dictionary) -> bool: return String(settings.get("driver_cortical_id", "")).to_lower() == id):
			_drivers[id] = {"msec": now, "potential": data["p_array"][0] if not data.get("p_array", PackedFloat32Array()).is_empty() else null}
		for source in _sources:
			if String(source["id"]).to_lower() != id:
				continue
			var fired: Dictionary = _source_fired_at.get_or_add(id, {})
			for i in x.size():
				var at := Vector3i(x[i], y[i], z[i])
				if source["coordinates"].has(at):
					fired[at] = now
					if i < data.get("p_array", PackedFloat32Array()).size():
						_sent.get_or_add(source["id"], {})[at] = data["p_array"][i]


## The connected neurons of a source that fired just now: {any, inhibits}.
func _live(source: Dictionary) -> Dictionary:
	var sum := 0.0
	var any := false
	var fired: Dictionary = _source_fired_at.get(String(source["id"]).to_lower(), {})
	for at: Vector3i in fired:
		if Time.get_ticks_msec() - fired[at] < NeuronExplanation.RECENT_MSEC:
			any = true
			sum += source["coordinates"][at]
	return {"any": any, "inhibits": any and sum < 0.0}

#endregion

#region Showing

func _add_fact(into: GridContainer, title: String) -> Label:
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	into.add_child(label)
	var value := Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	into.add_child(value)
	return value


## Only the first firing after Space is the user's; what follows comes from the brain.
func _note_fired_by_hand(now: int) -> void:
	var by_hand: Dictionary = BV.UI.manual_firing.fired_by_hand
	var sent: int = by_hand.get("msec", -1)
	_by_hand = sent > _by_hand_seen and now - sent < 1000 and _neuron in by_hand["neurons"].get(_area.cortical_ID, [])
	if _by_hand:
		_by_hand_seen = sent


func _is_firing() -> bool:
	return Time.get_ticks_msec() - _fired_at < NeuronExplanation.RECENT_MSEC


func _show_facts() -> void:
	# A neuron that fired is back at 0, so the potential it fired with says more.
	if _state.is_empty() or (_is_firing() and _fired_with == null):
		_potential.text = ""
	else:
		_potential.text = NeuronExplanation.number(_fired_with if _is_firing() else float(_state.get("membrane_potential", 0.0)))
	_threshold.text = "" if _state.is_empty() else NeuronExplanation.number(float(_state.get("threshold", 0.0)))


func _show_sources() -> void:
	for child in _inputs.get_children():
		_inputs.remove_child(child)
		child.queue_free()
	var total := int(_state.get("incoming_synapse_count", 0))
	var read := 0
	for source in _sources:
		read += source["synapses"]
		var button := Button.new()
		button.text = source["name"]
		button.theme_type_variation = &"FlatButton"
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE # Space fires neurons
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.tooltip_text = "Go to %s" % source["name"]
		button.pressed.connect(_go_to.bind(StringName(source["id"])))
		_inputs.add_child(button)
		var count := Label.new()
		count.text = "%d synapse%s" % [source["synapses"], "" if source["synapses"] == 1 else "s"]
		count.add_theme_color_override("font_color", UIColors.TEXT_DIM)
		_inputs.add_child(count)
		var sends := Label.new()
		sends.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		sends.mouse_filter = Control.MOUSE_FILTER_PASS
		_inputs.add_child(sends)
	_inputs_title.visible = not _sources.is_empty()
	_inputs_title.text = "Inputs" if read >= total else "Inputs (first %d of %s synapses)" % [read, StatusBar.with_commas(total)]


func _show() -> void:
	if not visible or not _loaded:
		return
	var before := _sources.map(func(source: Dictionary) -> String: return source["id"])
	_work_out()
	if before != _sources.map(func(source: Dictionary) -> String: return source["id"]):
		_show_sources()
	var firing: Array = []
	var inhibiting: Array = []
	for i in _sources.size():
		var live := _live(_sources[i])
		if live["any"]:
			(inhibiting if live["inhibits"] else firing).append(_sources[i]["name"])
		var button := _inputs.get_child(i * 3) as Button
		button.add_theme_color_override("font_color", UIColors.TEXT_STRONG if live["any"] else UIColors.TEXT_FAINT)
		var sends := _inputs.get_child(i * 3 + 2) as Label
		sends.text = NeuronExplanation.amount_text(_sources[i])
		sends.tooltip_text = NeuronExplanation.amount_tooltip(_sources[i], _rules.get(_sources[i]["id"], {}))
	var fires := _is_firing()
	_why.custom_minimum_size.y = _why.get_line_height() * (3 if _neurons_here > 1 else 2) + _why.get_theme_constant("line_spacing") # so that what is below stays put
	var facts := {"by_hand": _by_hand}
	if _fired_with != null:
		facts["fired_with"] = _fired_with
	_why.text = NeuronExplanation.why(_state.merged(facts) if fires else _state, fires, firing if fires else firing + inhibiting, inhibiting,
		_area is IPUCorticalArea, _seen_burst)
	if _neurons_here > 1:
		_why.text += "\nOne of %d neurons in this voxel." % _neurons_here
	_show_facts()


func _go_to(cortical_id: StringName) -> void:
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id)
	if area != null:
		BV.UI.views.focus_searched_object(area)

#endregion
