extends Node
class_name FiringHistory
## Every burst, however fast the brain runs. FEAGI's live stream leaves bursts out when they come faster than it sends
## (22 of 40 a second, 96 of 1000). FEAGI also keeps the last bursts of the areas it is asked about, so while the stream
## leaves some out, a thread asks for those and [FEAGIVisualizationSink] shows what fired in them.

const PATH: String = "/v1/burst_engine/fire_history"
const MOST_AREAS: int = 64 ## FEAGI's limit for one question
const MOST_BURSTS: int = 2000 ## the same
const ASK_EVERY_MS: int = 40
const KEPT_SECONDS: float = 0.5 ## how far back FEAGI is asked to remember
const TOO_SLOW_MS: int = 250 ## a round that takes longer is falling behind the brain

## Bursts read, and bursts that were gone before they were asked for.
var bursts_read: int = 0
var bursts_missed: int = 0
var is_running: bool:
	get: return _thread != null and not _stop

var _sink: FEAGIVisualizationSink = null
var _address: String = "" ## only the thread touches it
var _thread: Thread = null
var _lock: Mutex = Mutex.new()
# Shared with the thread, only touched under the lock.
var _stop: bool = false
var _areas: PackedStringArray = []
var _burst_hz: float = 0.0
var _answers: Array[Dictionary] = []
# The stream, counted over a second.
var _packets: int = 0
var _counted_since_ms: int = 0


func _init(sink: FEAGIVisualizationSink) -> void:
	name = "FiringHistory"
	_sink = sink


## One burst came through the live stream.
func count_streamed() -> void:
	_packets += 1


## Whether [param per_second] packets are too few for a brain that runs [param burst_hz] bursts a second. Once it runs, it only
## stops when the stream has clearly caught up, so it does not switch on and off.
static func stream_leaves_out(per_second: float, burst_hz: float, running: bool) -> bool:
	return per_second < burst_hz * (0.98 if running else 0.92) - 1.0


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _counted_since_ms >= 1000:
		_check_stream(_packets * 1000.0 / (now - _counted_since_ms))
		_packets = 0
		_counted_since_ms = now
	if _thread == null:
		return
	if _stop: # it ends by itself, because FEAGI can take seconds to answer and nothing here may wait for that
		if not _thread.is_alive():
			_thread.wait_to_finish()
			_thread = null
			_answers.clear()
		return
	_lock.lock()
	var answers := _answers
	_answers = []
	_lock.unlock()
	if not answers.is_empty():
		_sink.show_history(answers)


func _check_stream(per_second: float) -> void:
	var delay := FeagiCore.delay_between_bursts
	var wanted: bool = not OS.has_feature("web") and delay > 0.0 and FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY \
		and FeagiCore.can_interact_with_feagi() and stream_leaves_out(per_second, 1.0 / delay, is_running)
	if not wanted:
		stop()
		return
	var drawn := {}
	for anchor: UI_BrainMonitor_FiringAnchor in get_tree().get_nodes_in_group(UI_BrainMonitor_FiringAnchor.GROUP):
		if FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.has(StringName(anchor.cortical_id)):
			drawn[str(anchor.cortical_id)] = true
	for area: AbstractCorticalArea in _sink.reacting_areas():
		drawn[str(area.cortical_ID)] = true
	_lock.lock()
	_areas = PackedStringArray(drawn.keys())
	_burst_hz = 1.0 / delay
	_lock.unlock()
	if _thread == null and not drawn.is_empty():
		_stop = false
		_thread = Thread.new()
		_thread.start(_ask_on_and_on.bind(FeagiCore.network.http_API.root_address, FeagiCore.network.http_API.get_headers()))


## The thread ends soon after this. It can start again once it has.
func stop() -> void:
	if _thread == null:
		return
	_lock.lock()
	_stop = true
	_lock.unlock()


func _exit_tree() -> void:
	stop()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


#region On the thread

class Group extends RefCounted:
	var last_burst: int = -1
	var asked_ms: int = 0


func _ask_on_and_on(address: String, headers: PackedStringArray) -> void:
	_address = address
	var client := HTTPClient.new()
	var groups: Array[Group] = []
	var known: PackedStringArray = []
	var too_big := {}
	while true:
		_lock.lock()
		var areas := _areas
		var hz := _burst_hz
		_lock.unlock()
		if _is_ending():
			break
		if areas != known:
			known = areas
			groups.clear()
			too_big.clear()
		var asked := Array(known).filter(func(id: String) -> bool: return not too_big.has(id))
		var began := Time.get_ticks_msec()
		var biggest := ["", 0]
		if _connected(client, address):
			for g in ceili(asked.size() / float(MOST_AREAS)):
				if not _connected(client, address): # FEAGI can close it after an answer
					break
				if g == groups.size():
					groups.append(Group.new())
				_ask(client, headers, asked.slice(g * MOST_AREAS, (g + 1) * MOST_AREAS), groups[g], hz, biggest)
		else:
			OS.delay_msec(500)
		var took := Time.get_ticks_msec() - began
		if took > TOO_SLOW_MS and biggest[1] > 0: # the stream still shows it
			too_big[biggest[0]] = true
			groups.clear()
		OS.delay_msec(maxi(ASK_EVERY_MS - took, 5))
	client.close()


func _is_ending() -> bool:
	_lock.lock()
	var ending := _stop
	_lock.unlock()
	return ending


func _connected(client: HTTPClient, address: String) -> bool:
	client.poll()
	if client.get_status() == HTTPClient.STATUS_CONNECTED:
		return true
	client.close()
	var secure := address.begins_with("https://")
	var host := address.get_slice("://", 1).trim_suffix("/")
	var port := int(host.get_slice(":", 1)) if ":" in host else (443 if secure else 80)
	if client.connect_to_host(host.get_slice(":", 0), port, TLSOptions.client() if secure else null) != OK:
		return false
	return _wait(client, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]) and client.get_status() == HTTPClient.STATUS_CONNECTED


## Waits while [param client] is in one of [param states]. False after two seconds, or when the thread is to end.
func _wait(client: HTTPClient, states: Array) -> bool:
	var until := Time.get_ticks_msec() + 2000
	client.poll()
	while client.get_status() in states:
		if Time.get_ticks_msec() > until or _is_ending():
			client.close()
			return false
		OS.delay_usec(300)
		client.poll()
	return true


func _ask(client: HTTPClient, headers: PackedStringArray, areas: Array, group: Group, hz: float, biggest: Array) -> void:
	var now := Time.get_ticks_msec()
	var bursts := ceili(hz * KEPT_SECONDS) if group.last_burst < 0 else ceili((now - group.asked_ms) * hz / 1000.0 * 1.3) + 10
	var path := "%s?areas=%s&bursts=%d" % [PATH, ",".join(areas).uri_encode(), clampi(bursts, 1, MOST_BURSTS)]
	if client.request(HTTPClient.METHOD_GET, path, headers) != OK or not _wait(client, [HTTPClient.STATUS_REQUESTING]):
		client.close()
		return
	var answer: Variant = _read_answer(client)
	if not answer is Dictionary:
		return
	group.asked_ms = now
	var newest := int(answer["current_burst"])
	var before := group.last_burst
	group.last_burst = newest
	if before < 0 or newest < before: # the first answer, or another brain
		return
	if answer.get("truncated", false):
		_follow_pages(client, headers, areas, answer, before)
	var fired := what_fired(answer["areas"], before, biggest)
	_lock.lock()
	bursts_read += newest - before - fired["missed"]
	bursts_missed += fired["missed"]
	if not (fired["areas"] as Dictionary).is_empty():
		_answers.append(fired["areas"])
	_lock.unlock()


## The answer to the request just sent, or null
func _read_answer(client: HTTPClient) -> Variant:
	var code := client.get_response_code()
	var body := PackedByteArray()
	while client.get_status() == HTTPClient.STATUS_BODY:
		if _is_ending():
			client.close()
			return null
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			OS.delay_usec(200)
		body.append_array(chunk)
	if code != 200: # an area was just deleted, or this FEAGI does not know the question
		OS.delay_msec(300)
		return null
	return JSON.parse_string(body.get_string_from_utf8())


## The new feagi-core answers in pages. Brings the bursts after [param after] that [param answer] leaves out into it,
## up to its current_burst. A page that can't be read ends this.
func _follow_pages(client: HTTPClient, headers: PackedStringArray, areas: Array, answer: Dictionary, after: int) -> void:
	var last := int(answer["current_burst"])
	var cursor := [0, 0] # since, skip
	var page := answer
	var aside := {} # what the first page told, while it is read again from the older end
	while page.get("truncated", false) and page.get("next_since") != null:
		var skip: int = 0 if page.get("next_skip") == null else int(page["next_skip"])
		var next := [maxi(int(page["next_since"]), after + 1), skip if int(page["next_since"]) > after else 0]
		if next[0] > last or next <= cursor or _is_ending():
			break
		# Without a skip the first page, newest first, is sent again from the older end
		var sent_again: bool = cursor[0] == 0 and skip == 0
		cursor = next
		var path := "%s?areas=%s&bursts=%d&since=%d" % [PATH, ",".join(areas).uri_encode(), mini(last - next[0] + 1, MOST_BURSTS), next[0]]
		if next[1] > 0:
			path += "&skip=%d" % next[1]
		if not _connected(client, _address) or client.request(HTTPClient.METHOD_GET, path, headers) != OK or not _wait(client, [HTTPClient.STATUS_REQUESTING]):
			client.close()
			break
		var read: Variant = _read_answer(client)
		if not read is Dictionary:
			break
		page = read
		if sent_again: # only now, so a page that can't be read keeps what the first one told
			for id: String in answer["areas"]:
				aside[id] = answer["areas"][id]["frames"]
				answer["areas"][id]["frames"] = []
		add_page(answer["areas"], page["areas"])
	_add_newer(answer["areas"], aside) # its newest bursts, when not every page could be read


## Appends the frames of [param page] to [param areas]. A burst that a page boundary cut in two becomes one frame again.
static func add_page(areas: Dictionary, page: Dictionary) -> void:
	for id: String in page:
		if not areas.has(id):
			areas[id] = page[id]
			continue
		var frames: Array = areas[id]["frames"]
		for frame: Dictionary in page[id]["frames"]:
			if frames.is_empty() or int(frames.back()["burst"]) != int(frame["burst"]):
				frames.append(frame)
				continue
			(frames.back()["voxels"] as Array).append_array(frame["voxels"])
			(frames.back().get("memory_neuron_ids", []) as Array).append_array(frame.get("memory_neuron_ids", []))


static func _add_newer(areas: Dictionary, aside: Dictionary) -> void:
	for id: String in aside:
		var frames: Array = areas[id]["frames"]
		for frame: Dictionary in aside[id]:
			if frames.is_empty() or int(frame["burst"]) > int(frames.back()["burst"]):
				frames.append(frame)


## What fired after burst [param after], as {"areas": {id: {x, y, z, most}}, "missed": bursts}. most = the most neurons in one burst.
static func what_fired(areas: Dictionary, after: int, biggest: Array = ["", 0]) -> Dictionary:
	var out := {}
	var missed := 0
	for id: String in areas:
		var x := PackedInt32Array()
		var y := PackedInt32Array()
		var z := PackedInt32Array()
		var most := 0
		var frames: Array = areas[id]["frames"]
		if not frames.is_empty():
			missed = maxi(missed, int(frames[0]["burst"]) - after - 1)
		for frame: Dictionary in frames:
			if int(frame["burst"]) <= after:
				continue
			var voxels: Array = frame["voxels"]
			most = maxi(most, voxels.size() + (frame.get("memory_neuron_ids", []) as Array).size())
			for voxel: Array in voxels:
				x.append(int(voxel[0]))
				y.append(int(voxel[1]))
				z.append(int(voxel[2]))
		if most > 0:
			out[id] = {"x": x, "y": y, "z": z, "most": most}
		if x.size() > biggest[1]:
			biggest[0] = id
			biggest[1] = x.size()
	return {"areas": out, "missed": missed}

#endregion
