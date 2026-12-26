extends RefCounted
class_name IOTypes
## The kinds of inputs and outputs FEAGI offers, how to find one by typing, and the template to create one from.

## What people call these things, next to the name FEAGI gives them.
const OTHER_WORDS: Dictionary = {
	"iimg": "camera webcam image picture video", "isvi": "eye camera webcam image picture video",
	"iaud": "microphone sound hearing", "iinf": "ir distance line", "ipro": "distance ultrasonic lidar range",
	"idpt": "distance camera lidar range", "isim": "gyroscope accelerometer balance orientation", "irim": "gyroscope accelerometer balance orientation",
	"ifrc": "touch pressure", "ishk": "pain electric", "idgp": "button switch pin", "iagp": "pin voltage", "isvm": "joint angle position",
	"imid": "keyboard piano music", "iten": "words language", "ibat": "power charge", "icnt": "number", "iseg": "image camera",
	"omot": "wheel drive", "opse": "joint arm servo", "oaud": "speaker sound voice", "ogaz": "eye camera look", "omid": "piano music",
	"oten": "words language", "oimg": "image picture", "oifs": "brightness camera contrast", "ocnt": "number", "omus": "arm leg",
}


## Every kind, sorted by name: Array of {"id", "name", "is_input", "metadata"}. Empty when FEAGI does not answer.
static func read(is_input: bool) -> Array[Dictionary]:
	var addresses = FeagiCore.network.http_API.address_list # has no type there
	var request := APIRequestWorkerDefinition.define_single_GET_call(addresses.GET_corticalAreas_ipu_types if is_input else addresses.GET_corticalAreas_opu_types)
	var worker := FeagiCore.network.http_API.make_HTTP_call(request)
	await worker.worker_done
	var response: FeagiRequestOutput = worker.retrieve_output_and_close()
	var kinds: Array[Dictionary] = []
	if response.has_errored:
		push_error("IOTypes: FEAGI did not send its %s types" % ("input" if is_input else "output"))
		return kinds
	var types: Dictionary = response.decode_response_as_dict()
	for id: String in types:
		kinds.append({"id": id, "name": str(types[id].get("description", id)), "is_input": is_input, "metadata": types[id]})
	kinds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["name"].naturalnocasecmp_to(b["name"]) < 0)
	return kinds


## True when every typed word starts a word of the text.
static func matches(typed: String, text: String) -> bool:
	var words := text.to_lower().replace("(", " ").replace("-", " ").split(" ", false)
	for part in typed.to_lower().replace("-", " ").split(" ", false):
		if not Array(words).any(func(word: String) -> bool: return word.begins_with(part)):
			return false
	return true


static func finds(typed: String, kind: Dictionary) -> bool:
	return matches(typed, "%s %s %s" % [kind["name"], "input sensor" if kind["is_input"] else "output", OTHER_WORDS.get(kind["id"], "")])


## The kinds that match, first those with the typed word in the name, then those it is the main other word for.
static func best_first(typed: String, kinds: Array[Dictionary]) -> Array[Dictionary]:
	var ranked: Array = [[], [], []]
	for kind in kinds:
		if finds(typed, kind):
			var main_word: String = OTHER_WORDS.get(kind["id"], "").get_slice(" ", 0)
			ranked[0 if matches(typed, kind["name"]) else (1 if matches(typed, main_word) else 2)].append(kind)
	var sorted: Array[Dictionary] = []
	for group: Array in ranked:
		sorted.append_array(group)
	return sorted


static func make_template(kind: Dictionary) -> CorticalTemplate:
	var metadata: Dictionary = kind["metadata"]
	var resolution: Array[int] = []
	resolution.assign(metadata.get("resolution", [1, 1, 1]))
	# FEAGI sends the parts as {number: {"relative_position", "dimensions"}}. A newer schema calls them subunits.
	var parts: Dictionary = metadata.get("unit_default_topology", {})
	if parts.is_empty():
		var subunits: Dictionary = metadata.get("subunits", {})
		for number in subunits:
			parts[int(number)] = {
				"relative_position": subunits[number].get("relative_position", [0, 0, 0]),
				"dimensions": subunits[number].get("channel_dimensions_default", [1, 1, 1]),
			}
	return CorticalTemplate.new(kind["id"], true, kind["name"], metadata.get("structure", "asymmetric"), resolution, area_type(kind), null, parts)


static func area_type(kind: Dictionary) -> AbstractCorticalArea.CORTICAL_AREA_TYPE:
	return AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU if kind["is_input"] else AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
