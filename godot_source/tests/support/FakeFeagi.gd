extends Node
## A FEAGI HTTP API for tests, served on a loopback port by the test itself. It records every request and
## answers the few calls the tests make; anything else gets an empty object.

var requests: Array = [] ## [method, path, body] of every request since the last clear()
var texts: PackedStringArray = [] ## Their bodies as they were sent
var delay: float = 0.05 ## Seconds before an answer, so a test can act while a request is in flight
var morphologies: Dictionary = {} ## name -> {"type", "class", "parameters"}
var usage: Array = [] ## Mappings reported as using any morphology
var classifiers: Array = [] ## Records listed by the classifier endpoint
var modulators: Dictionary = {} ## id -> definition
var modulator_usage: Dictionary = {} ## What every modulator's usage reports
var mapping_rules: Array = [] ## The rules of every connection
var regions: Dictionary = {} ## The circuit list
var geometry: Dictionary = {} ## cortical ID -> summary of the area geometry
var area_properties: Dictionary = {} ## cortical ID -> properties to report for it, on top of a CUSTOM area's
var failing: Dictionary = {} ## "METHOD /path" -> HTTP status to answer with
var newer: bool = false ## Plays FEAGI 3.0, which refuses a connection that learns with R-STDP
var lost: Dictionary = {} ## "METHOD /path" -> HTTP status to answer once, after the change was made
var last_traffic_msec: int = 0

var _server := TCPServer.new()
var _peers: Array[Dictionary] = []


func start() -> String:
	var error: Error = _server.listen(0, "127.0.0.1")
	if error != OK:
		return ""
	return "http://127.0.0.1:%d" % _server.get_local_port()


func busy() -> bool:
	return not _peers.is_empty()


func clear() -> void:
	requests.clear()
	texts.clear()


## Requests that change something, as "METHOD /path body".
func writes() -> Array:
	var out: Array = []
	for request: Array in requests:
		if request[0] in ["PUT", "DELETE"]:
			out.append("%s %s %s" % [request[0], request[1], JSON.stringify(request[2])])
	return out


## Bodies of the requests with this method and path.
func bodies(method: String, path: String) -> Array:
	var out: Array = []
	for request: Array in requests:
		if request[0] == method and request[1] == path:
			out.append(request[2])
	return out


func _process(_delta: float) -> void:
	while _server.is_connection_available():
		_peers.append({"stream": _server.take_connection(), "data": PackedByteArray(), "due": 0, "answer": PackedByteArray()})
	for peer: Dictionary in _peers.duplicate():
		var stream: StreamPeerTCP = peer["stream"]
		stream.poll()
		if stream.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.erase(peer)
			continue
		if not (peer["answer"] as PackedByteArray).is_empty():
			if Time.get_ticks_msec() >= peer["due"]:
				stream.put_data(peer["answer"])
				stream.disconnect_from_host()
				_peers.erase(peer)
				last_traffic_msec = Time.get_ticks_msec()
			continue
		var available: int = stream.get_available_bytes()
		if available > 0:
			var data: PackedByteArray = peer["data"]
			data.append_array(stream.get_data(available)[1])
			peer["data"] = data
			_read_request(peer)


func _read_request(peer: Dictionary) -> void:
	var text: String = (peer["data"] as PackedByteArray).get_string_from_utf8()
	var head_end: int = text.find("\r\n\r\n")
	if head_end < 0:
		return
	var head: PackedStringArray = text.substr(0, head_end).split("\r\n")
	var length: int = 0
	for line: String in head:
		if line.to_lower().begins_with("content-length:"):
			length = int(line.get_slice(":", 1))
	var body_text: String = text.substr(head_end + 4)
	if body_text.to_utf8_buffer().size() < length:
		return
	var method: String = head[0].get_slice(" ", 0)
	var path: String = head[0].get_slice(" ", 1).get_slice("?", 0)
	var body: Variant = JSON.parse_string(body_text) if not body_text.is_empty() else null
	requests.append([method, path, body])
	texts.append(body_text)
	last_traffic_msec = Time.get_ticks_msec()
	var status: int = failing.get("%s %s" % [method, path], 200)
	var refused: bool = newer and method == "PUT" and path == "/v1/cortical_mapping/mapping_properties" and body["mapping_string"].any(
			func(rule: Dictionary) -> bool: return rule.get("plasticity_flag") == true and str(rule.get("plasticity_mode")).to_lower() in ["rstdp", "r-stdp"])
	if refused:
		status = 400
	var reply: Variant = _answer(method, path, body) if status == 200 else {"code": "NOT_IMPLEMENTED", "message": "not implemented"}
	if refused:
		reply = {"code": 400, "message": "plasticity_mode must not be rstdp: the genome can't hold reward gated learning yet"}
	if lost.has("%s %s" % [method, path]):
		status = lost["%s %s" % [method, path]]
		lost.erase("%s %s" % [method, path])
		reply = {"code": "INTERNAL", "message": "the answer was lost"}
	var payload: PackedByteArray = JSON.stringify(reply).to_utf8_buffer()
	var answer: PackedByteArray = ("HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, payload.size()]).to_utf8_buffer()
	answer.append_array(payload)
	peer["answer"] = answer
	peer["due"] = Time.get_ticks_msec() + int(delay * 1000.0)


func _answer(method: String, path: String, body: Variant) -> Variant:
	if path.begins_with("/v1/modulator/usage/"):
		return modulator_usage
	if method == "DELETE" and path.begins_with("/v1/cortical_area/classifier/"):
		var deleted: String = path.get_file()
		classifiers = classifiers.filter(func(record: Dictionary) -> bool: return record["classifier_id"] != deleted)
	match path:
		"/v1/modulator/modulators":
			return modulators
		"/v1/cortical_mapping/mapping_properties":
			if method == "POST":
				return {"rules": mapping_rules}
			if not mapping_rules.is_empty(): # as FEAGI answers when only settings and modulators change
				mapping_rules = body["mapping_string"]
				return {"apply_mode": "in_place"}
		"/v1/morphology/morphology_usage":
			return usage
		"/v1/morphology/rename":
			morphologies[body["new_morphology_id"]] = morphologies.get(body["old_morphology_id"], {})
			morphologies.erase(body["old_morphology_id"])
		"/v1/morphology/morphology":
			if method == "PUT" and morphologies.has(body["morphology_name"]):
				morphologies[body["morphology_name"]]["parameters"] = body["morphology_parameters"]
		"/v1/morphology/morphologies":
			return morphologies
		"/v1/morphology/morphology_properties":
			var entry: Dictionary = morphologies.get(body["morphology_name"], {})
			if entry.is_empty():
				return {}
			return entry.merged({"morphology_name": body["morphology_name"]})
		"/v1/cortical_area/cortical_area":
			if method == "PUT" and body.has("modulators"):
				area_properties.get_or_add(body["cortical_id"], {})["modulators"] = body["modulators"]
		"/v1/cortical_area/multi/cortical_area":
			if method == "PUT" and body.has("group_id"): # the unit number, which the records then carry
				for area_id: String in body["cortical_id_list"]:
					area_properties.get_or_add(area_id, {})["unit_id"] = body["group_id"]
		"/v1/cortical_area/cortical_area_properties":
			return _area_record(body["cortical_id"])
		"/v1/cortical_area/multi/cortical_area_properties":
			var records: Dictionary = {}
			for area_id: String in body["cortical_id_list"]:
				records[area_id] = _area_record(area_id)
			return records
		"/v1/cortical_area/classifiers":
			return classifiers
		"/v1/region/regions_members":
			return regions
		"/v1/cortical_area/cortical_area/geometry":
			return geometry
	return {}


func _area_record(id: String) -> Dictionary:
	return {"cortical_id": id, "cortical_group": "CUSTOM"}.merged(area_properties.get(id, {}), true)
