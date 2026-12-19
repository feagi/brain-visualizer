extends Node
class_name FEAGIZenohTransport
## Data stream transport for feagi-core servers, over zenoh websocket through the FeagiZenohClient
## extension (desktop) or the FEAGIZenohWebLink node and the FeagiZenohWebClient extension (web). Used
## when the legacy WebSocket agent cannot connect.
##
## There is no heartbeat. BV announces itself with a liveliness token for as long as it is
## connected, and the server counts as up for as long as its own token is seen.

enum ZENOH_HEALTH {
	NO_CONNECTION,
	CONNECTED,
	RETRYING
}

## Port feagi-core's designer brain server serves zenoh websocket on
const DEFAULT_ZENOH_PORT: int = 7446
## How long connecting may take, including the server's token first being seen
const CONNECT_TIMEOUT_SECONDS: float = 15.0
## How long the server's token may be gone before the connection is given up on
const SERVER_LOSS_TIMEOUT_SECONDS: float = 10.0

signal zenoh_health_changed(previous_health: ZENOH_HEALTH, current_health: ZENOH_HEALTH)
## Fired once per connect_zenoh(), when it either connected or gave up
signal connect_attempt_finished(success: bool)

var health: ZENOH_HEALTH:
	get: return _health
## Error of the last failed connect, empty otherwise
var last_error: String:
	get: return _last_error

## Neural activity streamed by the server as bits, drawn by the cortical areas' bit shader
var bit_visualization: FEAGIBitVisualization = null
## Gets the same packets, for everything that isn't drawn from the bits
var visualization_sink: FEAGIVisualizationSink = null

## A FeagiZenohClient (desktop) or a FEAGIZenohWebLink node (web). Both offer connect_zenoh,
## disconnect_zenoh, poll_state and take_visualization_packet
var _client: Object = null
var _health: ZENOH_HEALTH = ZENOH_HEALTH.NO_CONNECTION
var _last_error: String = ""
var _is_connecting: bool = false
var _connect_started_ms: int = 0
var _server_missing_since_ms: int = 0


func _init() -> void:
	set_process(false)
	bit_visualization = FEAGIBitVisualization.new()
	bit_visualization.name = "FEAGIBitVisualization"
	add_child(bit_visualization)


## Whether the zenoh client extension of this platform is loaded
static func is_available() -> bool:
	if OS.has_feature("web"):
		return FEAGIZenohWebLink.is_available()
	return ClassDB.class_exists("FeagiZenohClient")


## The zenoh websocket address of the FEAGI at [param full_http_address]: its host on
## [constant DEFAULT_ZENOH_PORT]. The FEAGI_ZENOH_ENDPOINT launch value overrides it: the environment
## variable on desktop, the feagi_zenoh_endpoint address bar parameter on the web. A web page reaches a
## FEAGI on https over an encrypted WebSocket, as browsers refuse plain ones there.
static func resolve_server_address(full_http_address: String) -> String:
	var configured := JavaScriptIntegrations.get_launch_value("FEAGI_ZENOH_ENDPOINT")
	if configured != "":
		return configured
	var host := full_http_address.strip_edges()
	for scheme in ["https://", "http://"]:
		if host.begins_with(scheme):
			host = host.substr(scheme.length())
	host = host.get_slice("/", 0)
	if host.begins_with("["):
		host = host.get_slice("]", 0) + "]" # IPv6, keep the brackets
	else:
		host = host.get_slice(":", 0)
	if host == "":
		host = "127.0.0.1"
	var encrypted := OS.has_feature("web") and full_http_address.strip_edges().begins_with("https://")
	return "%s%s:%d" % ["wss://" if encrypted else "", host, DEFAULT_ZENOH_PORT]


## Starts connecting to [param server_address]. [signal connect_attempt_finished] fires with the
## outcome. The neural activity the server streams goes to [member bit_visualization].
func connect_zenoh(server_address: String) -> void:
	disconnect_zenoh()
	_last_error = ""
	if not is_available():
		_finish_connect_attempt(false, "Zenoh client extension unavailable")
		return
	if OS.has_feature("web"):
		# No sockets or threads on the web: a node carries the session's bytes over a WebSocketPeer
		var web_link := FEAGIZenohWebLink.new()
		web_link.name = "FEAGIZenohWebLink"
		add_child(web_link)
		_client = web_link
	else:
		_client = ClassDB.instantiate("FeagiZenohClient")
	if _client == null:
		_finish_connect_attempt(false, "Failed to instantiate the zenoh client")
		return
	if not _client.connect_zenoh(server_address):
		var refusal := str(_client.poll_state().get("error", "connect refused"))
		_release_client()
		_finish_connect_attempt(false, refusal)
		return
	_is_connecting = true
	_connect_started_ms = Time.get_ticks_msec()
	set_process(true)


## Connects, and waits until connected or given up on. Returns whether it connected.
func connect_and_wait(server_address: String) -> bool:
	connect_zenoh(server_address)
	if not _is_connecting:
		return _health == ZENOH_HEALTH.CONNECTED
	return await connect_attempt_finished


## Leaves the network. Does not fire [signal zenoh_health_changed], like the WebSocket API.
func disconnect_zenoh() -> void:
	set_process(false)
	_is_connecting = false
	_server_missing_since_ms = 0
	_health = ZENOH_HEALTH.NO_CONNECTION
	bit_visualization.reset()
	_release_client()


func _process(_delta: float) -> void:
	if _client == null:
		set_process(false)
		return
	var status: Dictionary = _client.poll_state()
	var state: String = str(status.get("state", "idle"))
	var now_ms := Time.get_ticks_msec()

	if _is_connecting:
		match state:
			"connected":
				_set_health(ZENOH_HEALTH.CONNECTED)
				_finish_connect_attempt(true, "")
			"failed":
				_give_up(str(status.get("error", "unknown zenoh error")))
			_:
				# Still opening the session, or waiting for the server's token to arrive
				if now_ms - _connect_started_ms > int(CONNECT_TIMEOUT_SECONDS * 1000.0):
					_give_up("No FEAGI server token seen within %.0fs (state %s)" % [CONNECT_TIMEOUT_SECONDS, state])
		return

	match state:
		"connected":
			_server_missing_since_ms = 0
			_set_health(ZENOH_HEALTH.CONNECTED)
			var packet: PackedByteArray = _client.take_visualization_packet()
			if packet.size() > 0 and bit_visualization.ingest_visualization_packet(packet) and visualization_sink != null:
				visualization_sink.ingest_frame(packet)
		"waiting_for_server":
			# The server's token is gone (it stopped, or the link dropped). zenoh reconnects on its own
			if _server_missing_since_ms == 0:
				_server_missing_since_ms = now_ms
				# If it returns it may have restarted with another connectome, yet the same change counter
				bit_visualization.reset()
				print("[ZENOH] FEAGI server token gone - waiting up to %.0fs for it to return" % SERVER_LOSS_TIMEOUT_SECONDS)
			_set_health(ZENOH_HEALTH.RETRYING)
			if now_ms - _server_missing_since_ms > int(SERVER_LOSS_TIMEOUT_SECONDS * 1000.0):
				_give_up("FEAGI server token gone for over %.0fs" % SERVER_LOSS_TIMEOUT_SECONDS)
		_:
			_give_up(str(status.get("error", "zenoh connection lost (state %s)" % state)))


func _give_up(error: String) -> void:
	var was_connecting := _is_connecting
	bit_visualization.reset()
	_release_client()
	set_process(false)
	_server_missing_since_ms = 0
	if was_connecting:
		_health = ZENOH_HEALTH.NO_CONNECTION
		_finish_connect_attempt(false, error)
	else:
		_last_error = error
		push_warning("[ZENOH] %s" % error)
		_set_health(ZENOH_HEALTH.NO_CONNECTION)


## Leaves the network and lets go of the client. The web client is a node, so it leaves the tree too
func _release_client() -> void:
	if _client == null:
		return
	_client.disconnect_zenoh()
	if _client is Node:
		(_client as Node).queue_free()
	_client = null


func _finish_connect_attempt(success: bool, error: String) -> void:
	_is_connecting = false
	_last_error = error
	if not success:
		push_warning("[ZENOH] Connect failed: %s" % error)
	connect_attempt_finished.emit(success)


func _set_health(new_health: ZENOH_HEALTH) -> void:
	var prev_health := _health
	if prev_health == new_health:
		return
	_health = new_health
	zenoh_health_changed.emit(prev_health, new_health)
