extends Node
class_name FEAGIZenohWebLink
## Web-export carrier for the zenoh session of a feagi-core server.
##
## Browsers have no raw sockets and the web build has no threads, so the Rust class
## FeagiZenohWebClient runs the zenoh session and this node only carries its bytes over one Godot
## WebSocketPeer. Each frame it reports the peer's open and close, pushes every waiting message in,
## writes the messages the client wants sent, and ticks it. Offers the four methods
## [FEAGIZenohTransport] calls on the desktop FeagiZenohClient.
##
## It reconnects by itself while a connection is still wanted. A hidden page stops drawing, so it
## sends nothing and the server drops it after its lease. While it is away after having been
## connected, [method poll_state] answers waiting_for_server, so the transport's own rule for a
## missing server applies unchanged.

## Largest burst of waiting messages the peer may hold, in bytes. One visualization packet of a big
## brain is about 205 KB, and the page may be slow for a moment
const INBOUND_BUFFER_BYTES: int = 8 * 1024 * 1024
## Our own messages are small: the handshake, the declarations, keep-alives
const OUTBOUND_BUFFER_BYTES: int = 64 * 1024
## Most messages the peer may hold waiting for the next frame
const MAX_QUEUED_PACKETS: int = 2048
## Pauses before reconnecting, in seconds. The last one repeats. Reset once connected
const RECONNECT_PAUSES_SECONDS: Array[float] = [0.5, 1.0, 2.0, 4.0]

var _client: RefCounted = null
var _peer: WebSocketPeer = null
var _url: String = ""
## The transport wants a connection, so a lost one is made again
var _wanted: bool = false
var _peer_opened: bool = false
## The zenoh session was open at least once since connect_zenoh
var _was_connected: bool = false
var _pause_left: float = 0.0
var _pause_index: int = 0
var _last_error: String = ""


## Whether the FeagiZenohWebClient extension is loaded
static func is_available() -> bool:
	return ClassDB.class_exists("FeagiZenohWebClient")


## Starts connecting to [param server_address] and keeps connecting while wanted. Returns false if the
## address is invalid or a connection is already wanted. Watch [method poll_state] for the outcome
func connect_zenoh(server_address: String) -> bool:
	if _wanted:
		return false
	if not is_available():
		_last_error = "FeagiZenohWebClient extension unavailable"
		return false
	var client: RefCounted = ClassDB.instantiate("FeagiZenohWebClient")
	if client == null:
		_last_error = "Failed to instantiate FeagiZenohWebClient"
		return false
	var begun: Dictionary = client.begin(server_address)
	if not bool(begun.get("success", false)):
		_last_error = str(begun.get("error", "begin failed"))
		return false
	_client = client
	_url = str(begun.get("url", ""))
	_last_error = ""
	_wanted = true
	_was_connected = false
	_pause_index = 0
	_pause_left = 0.0
	_open_peer()
	set_process(true)
	return true


## Leaves the network: the close message goes out on the open socket, then the socket closes
func disconnect_zenoh() -> void:
	_wanted = false
	set_process(false)
	if _client != null and _peer != null and _peer_opened:
		_client.request_close()
		_peer.poll()
		if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			for message: PackedByteArray in _client.take_outbound():
				_peer.send(message)
			_peer.poll()
	if _peer != null:
		_peer.close()
		_peer = null
	_peer_opened = false
	_client = null
	_was_connected = false
	_last_error = ""


## The client's state (idle, connecting, waiting_for_server, connected, failed, error,
## server_count, received_packet_count). While away after having been connected it says
## waiting_for_server, whatever the client reports
func poll_state() -> Dictionary:
	if _client == null:
		return {
			"state": "failed" if _last_error != "" else "idle",
			"error": _last_error,
			"server_count": 0,
			"received_packet_count": 0,
		}
	var status: Dictionary = _client.poll_state()
	var state: String = str(status.get("state", "idle"))
	if state == "connected" or state == "waiting_for_server":
		_was_connected = true
	elif _wanted and _was_connected:
		status["state"] = "waiting_for_server"
		status["server_count"] = 0
	return status


## The newest visualization sample since the last call, or an empty array if none came
func take_visualization_packet() -> PackedByteArray:
	if _client == null:
		return PackedByteArray()
	return _client.take_visualization_packet()


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if not _wanted or _client == null:
		set_process(false)
		return
	if _peer == null:
		_pause_left -= delta
		if _pause_left <= 0.0:
			_open_peer()
		return

	_peer.poll()
	var now_ms: int = Time.get_ticks_msec()
	match _peer.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _peer_opened:
				_peer_opened = true
				_client.link_opened(now_ms)
			# Every waiting message, so the buffer never fills while the page is busy
			while _peer.get_available_packet_count() > 0:
				_client.push_inbound(_peer.get_packet(), now_ms)
			_client.tick(now_ms)
			for message: PackedByteArray in _client.take_outbound():
				_peer.send(message)
			var state: String = str(_client.poll_state().get("state", "idle"))
			if state == "connected" or state == "waiting_for_server":
				_was_connected = true
				_pause_index = 0
			elif state == "failed":
				# The session ended (an error, the server closing it). Close and make a new one, without
				# waiting for a server that may be gone to answer the close
				_peer.close()
				_drop_peer()
		WebSocketPeer.STATE_CLOSED:
			_drop_peer()


func _open_peer() -> void:
	_peer = WebSocketPeer.new()
	_peer.inbound_buffer_size = INBOUND_BUFFER_BYTES
	_peer.outbound_buffer_size = OUTBOUND_BUFFER_BYTES
	_peer.max_queued_packets = MAX_QUEUED_PACKETS
	_peer_opened = false
	var error: int = _peer.connect_to_url(_url)
	if error != OK:
		_peer = null
		push_warning("[ZENOH] Could not open the WebSocket %s (error %d)" % [_url, error])
		_schedule_reconnect()


## Lets go of a closed or closing peer and plans the next one
func _drop_peer() -> void:
	if _peer_opened:
		_client.link_closed()
	_peer = null
	_peer_opened = false
	_schedule_reconnect()


func _schedule_reconnect() -> void:
	_pause_left = RECONNECT_PAUSES_SECONDS[mini(_pause_index, RECONNECT_PAUSES_SECONDS.size() - 1)]
	_pause_index += 1
