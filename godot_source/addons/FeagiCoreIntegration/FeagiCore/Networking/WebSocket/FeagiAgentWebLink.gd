extends Node
class_name FeagiAgentWebLink
## Web-export carrier for the FEAGI agent registration + heartbeat session.
##
## Browsers have no raw sockets and the web build has no threads, so the Rust class
## FeagiAgentWebClient runs the SDK state machine and this node only carries its bytes over one
## Godot WebSocketPeer. Each frame it reports the peer's open/close/fail, pushes received packets in,
## sends the client's outbound frames, honours its close request, and calls tick().
## Exposes the same liveness methods as FeagiAgentClient (is_heartbeat_alive, get_heartbeat_error,
## stop_heartbeat) so the heartbeat watcher in FEAGINetworking.gd reads it unchanged.

signal registration_finished(result: Dictionary)

var _client: Object = null
var _peer: WebSocketPeer = null
var _opened: bool = false
var _closed_reported: bool = false
var _registering: bool = false


## True when the Rust web client class is present in this build.
static func is_available() -> bool:
	return ClassDB.class_exists("FeagiAgentWebClient")


## Register over the registration WebSocket. Same Dictionary shape as FeagiAgentClient.register_via_websocket:
## success (bool), error (String), visualization_ws_url (String), agent_id_b64 (String).
func register(
	registration_ws_url: String,
	agent_descriptor_b64: String,
	auth_token_b64: String,
	heartbeat_interval_s: float,
	max_missed_heartbeat_acks: int
) -> Dictionary:
	if not is_available():
		return _failure("FeagiAgentWebClient extension unavailable.")
	_client = ClassDB.instantiate("FeagiAgentWebClient")
	if _client == null:
		return _failure("Failed to instantiate FeagiAgentWebClient.")
	var begun: Dictionary = _client.begin_registration(
		registration_ws_url, agent_descriptor_b64, auth_token_b64,
		heartbeat_interval_s, max_missed_heartbeat_acks
	)
	if not bool(begun.get("success", false)):
		return _failure(str(begun.get("error", "begin_registration failed")))
	_peer = WebSocketPeer.new()
	var err: int = _peer.connect_to_url(str(begun.get("url", registration_ws_url)))
	if err != OK:
		_client.link_failed("connect_to_url error %d" % err)
		return _failure("Could not open the registration WebSocket (error %d)." % err)
	_registering = true
	set_process(true)
	return await registration_finished


func is_heartbeat_alive() -> bool:
	return _client != null and _client.is_heartbeat_alive()


func get_heartbeat_error() -> String:
	if _client == null:
		return ""
	return str(_client.get_heartbeat_error())


## Synchronous stop (same contract as FeagiAgentClient.stop_heartbeat). When the client queued a
## deregistration frame it is sent on the still-open peer here, before the peer is closed. Returns
## true when a deregistration frame was sent. FEAGI's answer is not awaited. Frees this node.
func stop_heartbeat() -> bool:
	var sent := false
	if _registering:
		_finish(_failure("Registration cancelled."))
	if _client != null:
		var queued: bool = _client.stop_heartbeat()
		if queued and _peer != null and _opened:
			_peer.poll()
			if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
				for frame in _client.take_outbound():
					_peer.send(frame)
					sent = true
				_peer.poll()
	if _peer != null:
		_peer.close()
		_peer = null
	_client = null
	set_process(false)
	queue_free()
	return sent


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	if _peer == null or _client == null:
		set_process(false)
		return
	_peer.poll()
	var state: int = _peer.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _opened:
			_opened = true
			_client.link_opened()
		while _peer.get_available_packet_count() > 0:
			_client.push_inbound(_peer.get_packet())
		for frame in _client.take_outbound():
			_peer.send(frame)
		if _client.take_close_request():
			_peer.close()
	elif state == WebSocketPeer.STATE_CLOSED and not _closed_reported:
		_closed_reported = true
		if _opened:
			_client.link_closed()
		else:
			_client.link_failed("WebSocket closed before opening (code %d)" % _peer.get_close_code())
	var report: Dictionary = _client.tick()
	if _registering:
		var s: String = str(report.get("state", ""))
		if s == "registered":
			_finish({
				"success": true,
				"error": "",
				"visualization_ws_url": str(report.get("visualization_ws_url", "")),
				"agent_id_b64": str(report.get("agent_id_b64", "")),
			})
		elif s == "failed":
			_finish(_failure(str(report.get("error", "registration failed"))))
			if _peer != null:
				_peer.close()
	elif _closed_reported:
		set_process(false)


func _finish(result: Dictionary) -> void:
	_registering = false
	registration_finished.emit(result)


func _failure(message: String) -> Dictionary:
	return {"success": false, "error": message, "visualization_ws_url": "", "agent_id_b64": ""}
