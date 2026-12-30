extends Node
class_name FEAGINetworking
## Handles All Networking to and from FEAGI

# NOTE: Code outside networking reads link state through connection_state, transport_mode and
# visualization_link_health, never through a specific transport node.

enum CONNECTION_STATE {
	DISCONNECTED,
	INITIAL_HTTP_PROBING,
	INITIAL_STREAM_PROBING, ## HTTP is up; waiting for the data stream (WebSocket today, any transport)
	HEALTHY,
	RETRYING_HTTP,
	RETRYING_STREAM, ## HTTP is up; the data stream is reconnecting
	RETRYING_HTTP_STREAM
}

enum TRANSPORT_MODE {
	UNKNOWN,
	SHARED_MEMORY,
	WEBSOCKET,
	ZMQ,
	ZENOH ## feagi-core over zenoh websocket, the fallback when the legacy WebSocket agent cannot connect
}

## Which generation of FEAGI this session talks to. Decides the agent client, the stream decoder and
## which REST-backed features exist. LEGACY is today's FEAGI (feagi-agent registration, WebSocket/SHM
## Type 11); ZENOH is the feagi-interop server.
enum FEAGI_PROTOCOL {
	UNKNOWN,
	LEGACY,
	ZENOH
}

## REST-backed features that not every FEAGI generation serves.
enum FEAGI_FEATURE {
	AGENT_REGISTRY, ## /v1/agent/list, /v1/agent/capabilities/all
	DEVICE_REGISTRATIONS, ## /v1/agent/{agent_id}/device_registrations
	MANUAL_STIMULATION ## /v1/agent/manual_stimulation
}

## Health of the link carrying the data stream, whichever transport it uses.
enum VISUALIZATION_LINK_HEALTH {
	NO_CONNECTION,
	CONNECTED,
	RETRYING
}

signal connection_state_changed(prev_state: CONNECTION_STATE, current_state: CONNECTION_STATE)
signal genome_reset_request_recieved()
signal visualization_link_health_changed(prev_health: VISUALIZATION_LINK_HEALTH, current_health: VISUALIZATION_LINK_HEALTH)
signal feagi_protocol_changed(protocol: FEAGI_PROTOCOL)


var http_API: FEAGIHTTPAPI = null
var websocket_API: FEAGIWebSocketAPI = null
var zenoh_transport: FEAGIZenohTransport = null
var shm_transport: FEAGISharedMemoryTransport = null
## Transport-independent consumer of the data stream; every transport feeds it.
var visualization_sink: FEAGIVisualizationSink = null
var connection_state: CONNECTION_STATE:
	get: return _connection_state
var transport_mode: TRANSPORT_MODE:
	get: return _transport_mode
var visualization_link_health: VISUALIZATION_LINK_HEALTH:
	get: return _visualization_link_health
var feagi_protocol: FEAGI_PROTOCOL:
	get: return _feagi_protocol
## True when the last agent registration failed (including a FEAGI whose protocol BV cannot stream from).
var transport_registration_failed: bool:
	get: return _transport_registration_failed

var _connection_state: CONNECTION_STATE = CONNECTION_STATE.DISCONNECTED
var _transport_mode: TRANSPORT_MODE = TRANSPORT_MODE.UNKNOWN  # Track which transport is being used
var _visualization_link_health: VISUALIZATION_LINK_HEALTH = VISUALIZATION_LINK_HEALTH.NO_CONNECTION
var _feagi_protocol: FEAGI_PROTOCOL = FEAGI_PROTOCOL.UNKNOWN
var _feagi_endpoint_details: FeagiEndpointDetails = null  # Store endpoint details for later use
## The FeagiAgentClient of the current session. Its Rust worker sends the heartbeats; one client per session.
var _agent_client: Object = null
## Polls the client's heartbeat liveness every seconds_between_agent_heartbeats and re-registers when it died.
var _heartbeat_watcher: Timer = null
var _reconnect_timer: Timer = null
var _reconnect_in_progress: bool = false
var _transport_registration_failed: bool = false
# Disable reconnect loop only for intentional/manual disconnect flows (e.g. app shutdown).
var _auto_reconnect_enabled: bool = true
var _ws_recovery_in_progress: bool = false
var _ws_retry_watchdog_generation: int = 0
const WS_RETRY_WATCHDOG_SECONDS: float = 6.0
## FEAGI does not send more than about this many bursts a second. [FiringHistory] reads the others.
const ENOUGH_STREAM_HZ: float = 100.0
## So that a burst rate that is being typed or stepped renews the stream once.
const STREAM_RENEWAL_SECONDS: float = 1.0
## FEAGI streams at most as many bursts a second as it ran when this BV registered.
var _granted_stream_hz: float = 0.0
var _stream_renewal: Timer = null

## Web only: keeps the pagehide JS callback referenced so it is not freed.
var _pagehide_callback: JavaScriptObject = null

func _init():
	_install_pagehide_deregistration()
	http_API = FEAGIHTTPAPI.new()
	http_API.name = "FEAGIHTTPAPI"
	add_child(http_API)

	visualization_sink = FEAGIVisualizationSink.new()
	visualization_sink.name = "FEAGIVisualizationSink"
	add_child(visualization_sink)

	shm_transport = FEAGISharedMemoryTransport.new()
	shm_transport.name = "FEAGISharedMemoryTransport"
	shm_transport.visualization_sink = visualization_sink
	shm_transport.shm_visualization_enabled.connect(_on_shm_visualization_enabled)
	add_child(shm_transport)

	websocket_API = FEAGIWebSocketAPI.new()
	websocket_API.visualization_sink = visualization_sink
	websocket_API.shm_transport = shm_transport
	websocket_API.FEAGI_socket_health_changed.connect(func(_prev, _cur): _refresh_visualization_link_health())
	websocket_API.name = "FEAGIWebSocketAPI"
	websocket_API.process_mode = Node.PROCESS_MODE_DISABLED
	websocket_API.feagi_requesting_reset.connect(func(): 
		print("🔗 NETWORKING: Received feagi_requesting_reset, forwarding to FeagiCore...")
		_on_genome_reset_request()  # Handle registration cleanup before forwarding
		genome_reset_request_recieved.emit()
		print("[ok] NETWORKING: genome_reset_request_recieved signal emitted")
	)
	add_child(websocket_API)

	zenoh_transport = FEAGIZenohTransport.new()
	zenoh_transport.name = "FEAGIZenohTransport"
	zenoh_transport.visualization_sink = visualization_sink
	visualization_sink.bit_visualization = zenoh_transport.bit_visualization
	zenoh_transport.zenoh_health_changed.connect(func(_prev, _cur): _refresh_visualization_link_health())
	add_child(zenoh_transport)

## Web only, best effort: when the page is going away, deregister the live session over its open socket
## so FEAGI drops it now instead of waiting for the stale-heartbeat reaper.
func _install_pagehide_deregistration() -> void:
	if not OS.has_feature("web"):
		return
	_pagehide_callback = JavaScriptBridge.create_callback(_on_page_hide)
	var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
	window.addEventListener("pagehide", _pagehide_callback)

func _on_page_hide(_args: Array) -> void:
	stop_heartbeat()

func _on_genome_reset_request() -> void:
	# When FEAGI requests genome reset, it deregisters all agents
	# Clear our registration metadata to force re-registration on next connection attempt
	print("🔗 NETWORKING: Genome reset detected - clearing agent registration metadata")
	if has_meta("_registered_agent_id_b64"):
		remove_meta("_registered_agent_id_b64")
	if has_meta("_registration_ws_url"):
		remove_meta("_registration_ws_url")
	_clear_registration_signature()

func _on_shm_visualization_enabled(_path: String) -> void:
	# SHM is now active; BV no longer requires WebSocket connectivity for neuron visualization.
	_set_transport_mode(TRANSPORT_MODE.SHARED_MEMORY)
	# If WS was in retry mode, stop it (reduces log spam / avoids UI disconnect loops).
	websocket_API.disconnect_websocket()
	# If we were waiting on WS, treat connection as healthy (HTTP already validated). Only then: SHM can
	# open at startup before any connection exists, and marking HEALTHY there makes FeagiCore refuse to
	# load settings and connect. attempt_connection() picks up an active SHM transport by itself.
	if _connection_state == CONNECTION_STATE.INITIAL_STREAM_PROBING or _connection_state == CONNECTION_STATE.RETRYING_STREAM:
		var prev = _connection_state
		_connection_state = CONNECTION_STATE.HEALTHY
		connection_state_changed.emit(prev, CONNECTION_STATE.HEALTHY)

## Used to validate if a potential connection to FEAGI would be viable. Activates [FEAGIHTTPAPI] to do a healthcheck to verify.
## If viable, proceeds with connection. Returns if sucessful
func attempt_connection(feagi_endpoint_details: FeagiEndpointDetails) -> bool:
	if _connection_state != CONNECTION_STATE.DISCONNECTED:
		push_error("FEAGI NETWORK: Unable to commence a new connection when one is active in some form already!")
		return false
	
	# Store endpoint details for use throughout the connection lifecycle
	_feagi_endpoint_details = feagi_endpoint_details
	_auto_reconnect_enabled = true
	_transport_registration_failed = false
	_stop_reconnect_loop()
	
	# We dont want prior connections from HTTP or WS to set off other code paths, remove signal connections
	if http_API.FEAGI_http_health_changed.is_connected(_HTTP_health_changed):
		http_API.FEAGI_http_health_changed.disconnect(_HTTP_health_changed)
	if websocket_API.FEAGI_socket_health_changed.is_connected(_WS_health_changed):
		print("FEAGI NETWORK: Disconnecting previous websocket health signal connection")
		websocket_API.FEAGI_socket_health_changed.disconnect(_WS_health_changed)
	
	
	if zenoh_transport.zenoh_health_changed.is_connected(_zenoh_health_changed):
		zenoh_transport.zenoh_health_changed.disconnect(_zenoh_health_changed)
	zenoh_transport.disconnect_zenoh()

	# Check HTTP connectivity
	_connection_state = CONNECTION_STATE.INITIAL_HTTP_PROBING
	connection_state_changed.emit(CONNECTION_STATE.DISCONNECTED,  CONNECTION_STATE.INITIAL_HTTP_PROBING)
	http_API.setup(_feagi_endpoint_details.full_http_address, _feagi_endpoint_details.header)
	# Use direct await to avoid startup signal-ordering races.
	# confirm_connectivity internally performs a bounded HTTP call.
	await http_API.confirm_connectivity() # NOTE: confirm_connectivity will never allow its health to be set as retrying, so we dont neet to worry about that
	
	if http_API.http_health in [http_API.HTTP_HEALTH.NO_CONNECTION, http_API.HTTP_HEALTH.ERROR]:
		_connection_state = CONNECTION_STATE.DISCONNECTED
		connection_state_changed.emit(CONNECTION_STATE.INITIAL_HTTP_PROBING, CONNECTION_STATE.DISCONNECTED)
		push_warning("FEAGI NETWORK: Unable to commence a new connection as there was no HTTP response at endpoint %s" % _feagi_endpoint_details.full_http_address)
		_start_reconnect_loop()
		return false
	
	await _detect_feagi_protocol()

	# REST registration is deprecated; transport setup is now resolved without REST calls.
	# Ensure a previous registration/session does not block reconnect registration.
	stop_heartbeat()
	var shm_enabled: bool = await _register_agent_via_transport()
	
	# Check if SHM was already enabled during registration (early return)
	# If so, skip WebSocket connection entirely
	if shm_enabled:
		print("[FEAGI] [TRANSPORT] SHM enabled during registration - skipping WebSocket connection")
		_set_transport_mode(TRANSPORT_MODE.SHARED_MEMORY)  # Remember we're using SHM
		_connection_state = CONNECTION_STATE.HEALTHY
		connection_state_changed.emit(CONNECTION_STATE.INITIAL_HTTP_PROBING, CONNECTION_STATE.HEALTHY)
		_stop_reconnect_loop()
		# Skip to the end - signals will be connected at the bottom of the function
		# (same as normal WebSocket flow after line ~110)
		http_API.FEAGI_http_health_changed.connect(_HTTP_health_changed)
		# Note: We still connect to WS health signals in case code tries to use WS
		# but we won't actively initiate WS connections when using SHM
		websocket_API.FEAGI_socket_health_changed.connect(_WS_health_changed)
		
		return true

	if _transport_registration_failed:
		# The legacy agent could not register. Before giving up, try feagi-core's zenoh transport
		if await _try_zenoh_transport(CONNECTION_STATE.INITIAL_HTTP_PROBING):
			return true
		_connection_state = CONNECTION_STATE.DISCONNECTED
		connection_state_changed.emit(CONNECTION_STATE.INITIAL_HTTP_PROBING, CONNECTION_STATE.DISCONNECTED)
		push_error("FEAGI NETWORK: Transport registration failed; refusing direct WebSocket fallback. Ensure WS registration endpoint is reachable.")
		# A FEAGI that is still starting answers HTTP before it accepts registrations. One attempt every few seconds is no storm.
		_start_reconnect_loop()
		return false
	
	# No SHM available or not recommended - proceed with WebSocket connection
	_set_transport_mode(TRANSPORT_MODE.WEBSOCKET)  # Remember we're using WebSocket
	_connection_state = CONNECTION_STATE.INITIAL_STREAM_PROBING
	connection_state_changed.emit(CONNECTION_STATE.INITIAL_HTTP_PROBING, CONNECTION_STATE.INITIAL_STREAM_PROBING)
	websocket_API.setup(_feagi_endpoint_details.full_websocket_address)
	websocket_API.process_mode = Node.PROCESS_MODE_INHERIT
	websocket_API.connect_websocket()
	
	# NOTE: Since websocket startup can have its health set to retrying, we stay in a loop until we get a sucess or failure
	while true:
		await websocket_API.FEAGI_socket_health_changed
		if websocket_API.socket_health != websocket_API.WEBSOCKET_HEALTH.RETRYING:
			break
	
	if websocket_API.socket_health == websocket_API.WEBSOCKET_HEALTH.NO_CONNECTION:
		# The legacy WebSocket stream could not connect. Before giving up, try feagi-core's zenoh transport
		websocket_API.disconnect_websocket()
		if await _try_zenoh_transport(CONNECTION_STATE.INITIAL_STREAM_PROBING):
			return true
		_connection_state = CONNECTION_STATE.DISCONNECTED
		http_API.disconnect_http() # HTTP is active, so lets ensure its disabled
		connection_state_changed.emit(CONNECTION_STATE.INITIAL_STREAM_PROBING, CONNECTION_STATE.DISCONNECTED)
		push_error("FEAGI NETWORK: Unable to commence a new connection as there was no WS response at endpoint %s" % _feagi_endpoint_details.full_websocket_address)
		_start_reconnect_loop()
		return false
	
	# both HTTP and WS are functioning! We are good to go!
	# CRITICAL: Transition to HEALTHY state now that both HTTP and WebSocket are connected
	_connection_state = CONNECTION_STATE.HEALTHY
	connection_state_changed.emit(CONNECTION_STATE.INITIAL_STREAM_PROBING, CONNECTION_STATE.HEALTHY)
	_stop_reconnect_loop()
	
	# connect signals for future changes
	http_API.FEAGI_http_health_changed.connect(_HTTP_health_changed)
	websocket_API.FEAGI_socket_health_changed.connect(_WS_health_changed)
	
	return true

## Connects the data stream over zenoh instead of the legacy WebSocket agent. On success the session
## is HEALTHY (moving on from [param from_state]) and true is returned. On failure nothing changes.
## There is no heartbeat: BV's liveliness token and the server's token keep the session alive.
func _try_zenoh_transport(from_state: CONNECTION_STATE) -> bool:
	if not FEAGIZenohTransport.is_available():
		print("[FEAGI] [ZENOH] FeagiZenohClient extension unavailable - no zenoh fallback")
		return false
	var zenoh_address := FEAGIZenohTransport.resolve_server_address(str(_feagi_endpoint_details.full_http_address))
	print("[FEAGI] [ZENOH] Legacy transport unavailable - trying zenoh websocket at %s" % zenoh_address)
	if not await zenoh_transport.connect_and_wait(zenoh_address):
		push_warning("[FEAGI] [ZENOH] Zenoh fallback failed: %s" % zenoh_transport.last_error)
		return false
	print("[FEAGI] [ZENOH] Connected over zenoh; FEAGI server token is present")
	_enter_zenoh_session(from_state)
	return true


## Makes the connected zenoh link the session's stream and moves on from [param from_state] to HEALTHY.
func _enter_zenoh_session(from_state: CONNECTION_STATE) -> void:
	# A failed health probe leaves the protocol at legacy, which can't read the frames of this stream
	_set_feagi_protocol(FEAGI_PROTOCOL.ZENOH, "connected over zenoh")
	_transport_registration_failed = false
	_set_transport_mode(TRANSPORT_MODE.ZENOH)
	_connection_state = CONNECTION_STATE.HEALTHY
	connection_state_changed.emit(from_state, CONNECTION_STATE.HEALTHY)
	_stop_reconnect_loop()
	http_API.FEAGI_http_health_changed.connect(_HTTP_health_changed)
	zenoh_transport.zenoh_health_changed.connect(_zenoh_health_changed)


func _get_feagi_burst_frequency() -> float:
	# Query FEAGI's current burst frequency before registration
	var addr_list = http_API.get("address_list")
	if addr_list == null:
		push_warning("[FEAGI] [REG] HTTP address list not initialized")
		return 0.0
	
	var get_url: StringName = addr_list.GET_burstEngine_simulationTimestep
	var def := APIRequestWorkerDefinition.define_single_GET_call(get_url)
	var worker := http_API.make_HTTP_call(def)
	await worker.worker_done
	var out := worker.retrieve_output_and_close()
	
	if out.has_errored or out.has_timed_out:
		push_warning("[FEAGI] [REG] Failed to get burst frequency")
		return 0.0
	
	var timestep: float = out.decode_response_as_number("simulation_timestep")
	if is_nan(timestep) or timestep <= 0.0:
		push_warning("[FEAGI] [REG] Invalid timestep: " + out.decode_response_as_string())
		return 0.0
	
	# Convert timestep to frequency
	var frequency = 1.0 / timestep
	return frequency

const REGISTRATION_ANSWER_S: float = 30.0 ## As long as the native client waits for its own answer

## Whether a WebSocket server answers at [param url]. Waits without stopping BV.
static func answers_websocket(url: String, tree: SceneTree, seconds: float = REGISTRATION_ANSWER_S) -> bool:
	var peer := WebSocketPeer.new()
	if peer.connect_to_url(url) != OK:
		return false
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while peer.get_ready_state() == WebSocketPeer.STATE_CONNECTING and Time.get_ticks_msec() < until:
		await tree.process_frame
		peer.poll()
	var answers: bool = peer.get_ready_state() == WebSocketPeer.STATE_OPEN
	peer.close()
	peer.poll() # sends the goodbye
	return answers


func _register_agent_via_transport() -> bool:
	if _feagi_protocol == FEAGI_PROTOCOL.ZENOH:
		# feagi-interop has no legacy agent registration; attempt_connection falls back to zenoh.
		print("FEAGI NETWORK: This FEAGI uses the zenoh protocol; skipping legacy agent registration.")
		_transport_registration_failed = true
		return false
	# REST registration is no longer supported. Register via transport-specific client.
	# STEP 1: Query FEAGI's burst frequency
	var feagi_hz = await _get_feagi_burst_frequency()
	if feagi_hz <= 0.0:
		push_error("[FEAGI] [TRANSPORT] Failed to get FEAGI burst frequency; aborting transport registration.")
		_transport_registration_failed = true
		return false
	
	# STEP 2: Calculate target rate = min(feagi_frequency, 20)
	var requested_hz = min(feagi_hz, 20.0)
	# Ensure SHM polling has a deterministic rate.
	set_meta("_negotiated_viz_hz", requested_hz)
	# SHM may already be active from environment variables consumed by FEAGIWebSocketAPI.
	if shm_transport != null and shm_transport.is_active:
		print("[FEAGI] [TRANSPORT] SHM already active via environment configuration")
		return true

	# Perform transport registration through Rust extension (no REST endpoint).
	var is_web: bool = OS.has_feature("web")
	var client_class: String = "FeagiAgentWebClient" if is_web else "FeagiAgentClient"
	if not ClassDB.class_exists(client_class):
		push_error("[FEAGI] [TRANSPORT] %s extension unavailable." % client_class)
		_transport_registration_failed = true
		return false

	# Heartbeat timing comes from config only; a missing or invalid value fails the registration.
	var heartbeat_settings_error: String = _get_heartbeat_settings_error()
	if heartbeat_settings_error != "":
		push_error("[FEAGI] [TRANSPORT] Invalid agent heartbeat settings: %s" % heartbeat_settings_error)
		_transport_registration_failed = true
		return false

	# Web: the link node carries the Rust web client's bytes over a Godot WebSocketPeer (no threads, no sockets).
	var agent_client = FeagiAgentWebLink.new() if is_web else ClassDB.instantiate("FeagiAgentClient")
	if agent_client == null:
		push_error("[FEAGI] [TRANSPORT] Failed to instantiate %s." % client_class)
		_transport_registration_failed = true
		return false

	var resolved_ws_endpoints: Dictionary = await _resolve_ws_endpoints()
	var registration_ws_url: String = str(resolved_ws_endpoints.get("registration", "")).strip_edges()
	var advertised_viz_ws_url: String = str(resolved_ws_endpoints.get("visualization", "")).strip_edges()
	if registration_ws_url.strip_edges() == "":
		push_error("[FEAGI] [TRANSPORT] Missing WebSocket registration endpoint from /v1/network/connection_info.")
		_transport_registration_failed = true
		return false
	set_meta("_registration_ws_url", registration_ws_url)
	if advertised_viz_ws_url != "":
		_feagi_endpoint_details.full_websocket_address = advertised_viz_ws_url
	var descriptor_b64 := ""
	var auth_token_b64 := ""
	if FeagiCore.feagi_settings != null:
		descriptor_b64 = str(FeagiCore.feagi_settings.agent_descriptor_b64).strip_edges()
		auth_token_b64 = str(FeagiCore.feagi_settings.auth_token_b64).strip_edges()

	var registration_output: Dictionary
	var registration_started_ms: int = Time.get_ticks_msec()
	if not is_web and not await answers_websocket(registration_ws_url, get_tree()): # the call below stops BV until FEAGI answers
		push_error("[FEAGI] [TRANSPORT] Registration failed (nothing answers at %s)." % registration_ws_url)
		_transport_registration_failed = true
		return false
	# One client per session: stop and free the previous client (worker and socket) before the new one owns the session.
	_release_agent_client()
	_agent_client = agent_client
	if _session_to_end != "" and not is_web: # FEAGI answers again
		_agent_client.deregister_via_websocket(registration_ws_url, _session_to_end)
		_session_to_end = ""
	if is_web:
		add_child(agent_client)
		registration_output = await agent_client.register(
			registration_ws_url,
			descriptor_b64,
			auth_token_b64,
			FeagiCore.feagi_settings.seconds_between_agent_heartbeats,
			FeagiCore.feagi_settings.max_missed_agent_heartbeat_acks
		)
	else:
		registration_output = _agent_client.register_via_websocket(
			registration_ws_url,
			descriptor_b64,
			auth_token_b64,
			FeagiCore.feagi_settings.seconds_between_agent_heartbeats,
			FeagiCore.feagi_settings.max_missed_agent_heartbeat_acks
		)
	var registration_elapsed_ms: int = Time.get_ticks_msec() - registration_started_ms
	if not bool(registration_output.get("success", false)):
		var reg_error: String = str(registration_output.get("error", "unknown registration error"))
		if reg_error.contains("Client already registered"):
			push_warning("[FEAGI] [TRANSPORT] Registration reported already-registered client; will attempt to use existing visualization endpoint.")
			# If we have the visualization endpoint from previous registration or from advertised endpoint, we can continue
			if _feagi_endpoint_details.full_websocket_address.strip_edges() != "":
				# Still return false to continue with WebSocket connection setup
				return false
			else:
				_transport_registration_failed = true
				push_error("[FEAGI] [TRANSPORT] Already-registered response received, but no visualization endpoint was available.")
				return false
		_transport_registration_failed = true
		push_error("[FEAGI] [TRANSPORT] Registration failed (%s)." % reg_error)
		return false

	var registered_ws_url := str(registration_output.get("visualization_ws_url", "")).strip_edges()
	if registered_ws_url != "":
		_feagi_endpoint_details.full_websocket_address = registered_ws_url
	else:
		push_error("[FEAGI] [TRANSPORT] Registration succeeded but visualization_ws_url was empty.")
		_transport_registration_failed = true
		# The session is registered but unusable; stop its heartbeat worker instead of leaving it running.
		_release_agent_client()
		return false

	var registered_agent_id := str(registration_output.get("agent_id_b64", "")).strip_edges()
	if registered_agent_id != "":
		set_meta("_registered_agent_id_b64", registered_agent_id)
	_granted_stream_hz = feagi_hz
	_start_heartbeat_watcher()

	return false  # Return false to continue with WebSocket connection (not using SHM)

func _resolve_ws_endpoints() -> Dictionary:
	# Resolve WebSocket registration and visualization endpoints from FEAGI network connection info.
	# Use direct HTTPClient polling with hard time bounds to avoid worker signal stalls.
	var addr_list = http_API.get("address_list")
	if addr_list == null:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: address_list is null")
		return {}
	var info_url: StringName = addr_list.GET_network_connection_info
	var url_text: String = str(info_url).strip_edges()
	var url_re := RegEx.new()
	if url_re.compile("^http://([^/:]+):(\\d+)(/.*)$") != OK:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: failed to compile URL regex")
		return {}
	var match: RegExMatch = url_re.search(url_text)
	if match == null:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: invalid URL format: ", url_text)
		return {}
	var host: String = match.get_string(1)
	var port: int = int(match.get_string(2))
	var path: String = match.get_string(3)

	var client := HTTPClient.new()
	var connect_err: Error = client.connect_to_host(host, port)
	if connect_err != OK:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: connect_to_host failed=", connect_err)
		return {}

	var started_ms: int = Time.get_ticks_msec()
	while client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		var poll_err := client.poll()
		if poll_err != OK:
			print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: poll(connect) failed=", poll_err)
			client.close()
			return {}
		if Time.get_ticks_msec() - started_ms > 3000:
			print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: connect timeout exceeded 3s")
			client.close()
			return {}
		await get_tree().process_frame

	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: client not connected, status=", client.get_status())
		client.close()
		return {}

	var request_err: Error = client.request(HTTPClient.METHOD_GET, path, http_API.get_headers())
	if request_err != OK:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: request() failed=", request_err)
		client.close()
		return {}

	var request_started_ms: int = Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		var req_poll_err := client.poll()
		if req_poll_err != OK:
			print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: poll(request) failed=", req_poll_err)
			client.close()
			return {}
		if Time.get_ticks_msec() - request_started_ms > 3000:
			print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: request timeout exceeded 3s")
			client.close()
			return {}
		await get_tree().process_frame

	var response_code: int = client.get_response_code()
	var body := PackedByteArray()
	if client.has_response():
		var body_started_ms: int = Time.get_ticks_msec()
		while client.get_status() == HTTPClient.STATUS_BODY:
			var body_poll_err := client.poll()
			if body_poll_err != OK:
				print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: poll(body) failed=", body_poll_err)
				client.close()
				return {}
			var chunk: PackedByteArray = client.read_response_body_chunk()
			if chunk.size() > 0:
				body.append_array(chunk)
			if Time.get_ticks_msec() - body_started_ms > 3000:
				print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: body timeout exceeded 3s")
				client.close()
				return {}
			await get_tree().process_frame
	client.close()

	var errored: bool = response_code != 200
	var raw_response: String = body.get_string_from_utf8()
	var body_bytes: int = body.size()
	if errored:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: non-200 response_code=", response_code)
		return {}
	var extracted := _extract_ws_endpoints_from_raw_response(raw_response)
	if not extracted.is_empty():
		return extracted
	var parser := JSON.new()
	var parse_err: Error = parser.parse(raw_response.replace("\u0000", "").strip_edges())
	var info: Dictionary = {}
	if parse_err == OK and parser.data is Dictionary:
		info = parser.data
	print("[FEAGI] [TRANSPORT] connection_info parsed keys: ", info.keys() if not info.is_empty() else [])
	if info.is_empty():
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: parsed info empty")
		push_warning("[FEAGI] [TRANSPORT] connection_info decode returned empty dictionary. response_code=%s body_bytes=%s parse_err=%s" % [response_code, body_bytes, parse_err])
		return {}
	if not info.has("websocket") or typeof(info["websocket"]) != TYPE_DICTIONARY:
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: missing websocket dictionary")
		return {}
	var ws_cfg: Dictionary = info["websocket"]
	if not ws_cfg.get("enabled", false):
		print("[FEAGI] [TRANSPORT] _resolve_ws_endpoints early return: websocket transport disabled")
		return {}
	var ws_endpoints: Dictionary = {}
	if ws_cfg.has("endpoints") and typeof(ws_cfg["endpoints"]) == TYPE_DICTIONARY:
		ws_endpoints = ws_cfg["endpoints"]
	var registration_url: String = str(ws_endpoints.get("registration", "")).strip_edges()
	var visualization_url: String = str(ws_endpoints.get("visualization", "")).strip_edges()
	return {
		"registration": registration_url,
		"visualization": visualization_url
	}

func _extract_ws_endpoints_from_raw_response(raw_response: String) -> Dictionary:
	var cleaned: String = raw_response.replace("\u0000", "").strip_edges()
	if cleaned == "":
		return {}
	var reg := RegEx.new()
	if reg.compile("\"registration\"\\s*:\\s*\"(ws://[^\"]+)\"") != OK:
		return {}
	var viz := RegEx.new()
	if viz.compile("\"visualization\"\\s*:\\s*\"(ws://[^\"]+)\"") != OK:
		return {}
	var reg_match: RegExMatch = reg.search(cleaned)
	var viz_match: RegExMatch = viz.search(cleaned)
	var registration_url: String = reg_match.get_string(1).strip_edges() if reg_match != null else ""
	var visualization_url: String = viz_match.get_string(1).strip_edges() if viz_match != null else ""
	if registration_url == "" and visualization_url == "":
		return {}
	return {
		"registration": registration_url,
		"visualization": visualization_url
	}
	
## Completely disconnect all networking systems from FEAGI
## manual_disconnect=true should be used only for user/app initiated shutdown.
func disconnect_networking(manual_disconnect: bool = false) -> void:
	# Stop heartbeat before disconnecting
	stop_heartbeat()
	_auto_reconnect_enabled = not manual_disconnect
	if manual_disconnect:
		_stop_reconnect_loop()
	
	# NOTE: Signals will NOT be firing for these for their changing states
	_change_connection_state(CONNECTION_STATE.DISCONNECTED)


func _HTTP_health_changed(_prev_health: FEAGIHTTPAPI.HTTP_HEALTH, current_health: FEAGIHTTPAPI.HTTP_HEALTH) -> void:
	match current_health:
		FEAGIHTTPAPI.HTTP_HEALTH.NO_CONNECTION:
			# Only relevant time this fires is if a retrying worker fails to recover
			# NOTE: Technically also if on "confirm_connectivity" we time out, however the signal to this method is not active during that time
			# Ergo, only path to this is from HTTP_HEALTH.RETRYING
			_change_connection_state(CONNECTION_STATE.DISCONNECTED)
		
		FEAGIHTTPAPI.HTTP_HEALTH.ERROR:
			# NOTE: Not possible to get this since this is only fired during "confirm_connectivity"
			push_error("FEAGI NETWORK: Impossible condition HTTPERROR. Please report this issue if you see it!")
		
		FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE:
			# Besides during "confirm_connectivity" (which is never connected to this), this only comes from a retrying worker recovering
			# In WebSocket / zenoh transport mode, do not promote to HEALTHY unless the stream is truly connected.
			if _stream_required() and not _stream_connected():
				_change_connection_state(CONNECTION_STATE.RETRYING_STREAM)
			else:
				_change_connection_state(CONNECTION_STATE.HEALTHY)
		
		FEAGIHTTPAPI.HTTP_HEALTH.RETRYING:
			# Only path to this is from HTTP_HEALTH.CONNECTABLE
			_change_connection_state(CONNECTION_STATE.RETRYING_HTTP)


func _WS_health_changed(_previous_health: FEAGIWebSocketAPI.WEBSOCKET_HEALTH, current_health: FEAGIWebSocketAPI.WEBSOCKET_HEALTH) -> void:
	# In SHM and zenoh mode, WS connectivity is not required for neuron visualization.
	if _transport_mode == TRANSPORT_MODE.SHARED_MEMORY or _transport_mode == TRANSPORT_MODE.ZENOH:
		return
	# While globally disconnected, ignore WS retry/open noise.
	# Reconnect loop owns recovery and will call attempt_connection deterministically.
	if _connection_state == CONNECTION_STATE.DISCONNECTED:
		return
	
	# If we're using Shared Memory, ignore WebSocket health changes
	if _transport_mode == TRANSPORT_MODE.SHARED_MEMORY:
		print("FEAGI NETWORK: ℹ️ Ignoring WebSocket health change - using Shared Memory transport")
		return
	
	match current_health:
		FEAGIWebSocketAPI.WEBSOCKET_HEALTH.NO_CONNECTION:
			_invalidate_ws_retry_watchdog()
			# If HTTP is still alive, keep session in WS retry mode instead of dropping to global DISCONNECTED.
			# This avoids reconnect storms where a transient WS failure tears down healthy HTTP/session state.
			if _http_is_connectable():
				print("FEAGI NETWORK: WS NO_CONNECTION while HTTP is healthy → staying in RETRYING_STREAM")
				_change_connection_state(CONNECTION_STATE.RETRYING_STREAM)
				if _auto_reconnect_enabled and not _ws_recovery_in_progress:
					_ws_recovery_in_progress = true
					call_deferred("_recover_ws_transport_after_disconnect")
			else:
				print("FEAGI NETWORK: WS NO_CONNECTION and HTTP unavailable → Changing to DISCONNECTED")
				# Only path to this is from WEBSOCKET_HEALTH.RETRYING (again, "confirm_connectivity" has this method disconnected)
				_change_connection_state(CONNECTION_STATE.DISCONNECTED)
		
		FEAGIWebSocketAPI.WEBSOCKET_HEALTH.CONNECTED:
			_invalidate_ws_retry_watchdog()
			# Connected WS alone is not sufficient when HTTP is retrying/down.
			if _http_is_connectable():
				# Only path to this is from WEBSOCKET_HEALTH.RETRYING (again, "confirm_connectivity" has this method disconnected)
				_change_connection_state(CONNECTION_STATE.HEALTHY)
			else:
				_change_connection_state(CONNECTION_STATE.RETRYING_HTTP)
		
		FEAGIWebSocketAPI.WEBSOCKET_HEALTH.RETRYING:
			print("FEAGI NETWORK: WS RETRYING → Changing to RETRYING_STREAM")
			# Only path to this is from WEBSOCKET_HEALTH.CONNECTED
			if _http_is_connectable():
				_schedule_ws_retry_recovery_watchdog()
				_change_connection_state(CONNECTION_STATE.RETRYING_STREAM)
			else:
				_invalidate_ws_retry_watchdog()
				_change_connection_state(CONNECTION_STATE.RETRYING_HTTP_STREAM)

func _zenoh_health_changed(_previous_health: FEAGIZenohTransport.ZENOH_HEALTH, current_health: FEAGIZenohTransport.ZENOH_HEALTH) -> void:
	if _transport_mode != TRANSPORT_MODE.ZENOH:
		return
	# While globally disconnected, the reconnect loop owns recovery
	if _connection_state == CONNECTION_STATE.DISCONNECTED:
		return
	match current_health:
		FEAGIZenohTransport.ZENOH_HEALTH.NO_CONNECTION:
			# The server's token stayed gone. Start over, which tries the legacy transport first again
			print("FEAGI NETWORK: zenoh NO_CONNECTION -> Changing to DISCONNECTED")
			_change_connection_state(CONNECTION_STATE.DISCONNECTED)
		FEAGIZenohTransport.ZENOH_HEALTH.CONNECTED:
			if _http_is_connectable():
				_change_connection_state(CONNECTION_STATE.HEALTHY)
			else:
				_change_connection_state(CONNECTION_STATE.RETRYING_HTTP)
		FEAGIZenohTransport.ZENOH_HEALTH.RETRYING:
			print("FEAGI NETWORK: zenoh RETRYING (server token gone) -> Changing to RETRYING_STREAM")
			if _http_is_connectable():
				_change_connection_state(CONNECTION_STATE.RETRYING_STREAM)
			else:
				_change_connection_state(CONNECTION_STATE.RETRYING_HTTP_STREAM)


func _invalidate_ws_retry_watchdog() -> void:
	_ws_retry_watchdog_generation += 1

func _schedule_ws_retry_recovery_watchdog() -> void:
	_ws_retry_watchdog_generation += 1
	var generation: int = _ws_retry_watchdog_generation
	call_deferred("_run_ws_retry_recovery_watchdog", generation)

func _run_ws_retry_recovery_watchdog(generation: int) -> void:
	await get_tree().create_timer(WS_RETRY_WATCHDOG_SECONDS).timeout
	if generation != _ws_retry_watchdog_generation:
		return
	# Do not force transport recovery while genome reload is in flight.
	# Genome reload already performs registration/WS rebind and an overlapping
	# recovery can race with cache replacement and partial mapping refresh.
	# Same-session genome_num refresh keeps GENOME_READY, so also honor the reload flag.
	if FeagiCore and FeagiCore.is_genome_reload_in_progress():
		_schedule_ws_retry_recovery_watchdog()
		return
	if FeagiCore and FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	if _transport_mode != TRANSPORT_MODE.WEBSOCKET:
		return
	if websocket_API == null:
		return
	if websocket_API.socket_health != FEAGIWebSocketAPI.WEBSOCKET_HEALTH.RETRYING:
		return
	if not _http_is_connectable() or not _auto_reconnect_enabled or _ws_recovery_in_progress:
		return
	print("FEAGI NETWORK: WS stuck in RETRYING for %.1fs - forcing transport recovery" % WS_RETRY_WATCHDOG_SECONDS)
	_ws_recovery_in_progress = true
	await _recover_ws_transport_after_disconnect()

func _recover_ws_transport_after_disconnect() -> void:
	if _transport_mode != TRANSPORT_MODE.WEBSOCKET:
		_ws_recovery_in_progress = false
		return
	if websocket_API == null:
		_ws_recovery_in_progress = false
		return
	if not _auto_reconnect_enabled:
		_ws_recovery_in_progress = false
		return
	if not _http_is_connectable():
		_ws_recovery_in_progress = false
		return
	
	# If FEAGI dropped registration endpoint metadata, trigger full reconnect flow for a clean startup.
	# NOTE: agent_id metadata can be absent on "already registered" responses; that must not force
	# a reconnect loop because WS recovery can still proceed deterministically via registration URL.
	if not has_meta("_registration_ws_url"):
		print("FEAGI NETWORK: ⚠️ Registration endpoint metadata missing - triggering full reconnect with re-registration")
		_change_connection_state(CONNECTION_STATE.DISCONNECTED)
		if _auto_reconnect_enabled:
			_start_reconnect_loop()
		_ws_recovery_in_progress = false
		return
	
	if await _listen_to_other_viewer():
		_ws_recovery_in_progress = false
		_notify_feagicore_schedule_visualization_resync()
		return
	
	# WebSocket-only retry can get stuck after FEAGI-side agent deregistration.
	# Force a transport re-registration and then reconnect WebSocket using the fresh endpoint.
	print("FEAGI NETWORK: WS dropped while HTTP is healthy - forcing transport re-registration before reconnect")
	stop_heartbeat()
	_transport_registration_failed = false
	var shm_enabled: bool = await _register_agent_via_transport()
	
	if _transport_registration_failed:
		push_warning("FEAGI NETWORK: Transport re-registration failed during WS recovery; falling back to full reconnect loop")
		_change_connection_state(CONNECTION_STATE.DISCONNECTED)
		if _auto_reconnect_enabled:
			_start_reconnect_loop()
		_ws_recovery_in_progress = false
		return
	
	if shm_enabled:
		_set_transport_mode(TRANSPORT_MODE.SHARED_MEMORY)
		_change_connection_state(CONNECTION_STATE.HEALTHY)
		_ws_recovery_in_progress = false
		_notify_feagicore_schedule_visualization_resync()
		return
	
	if _feagi_endpoint_details != null and _feagi_endpoint_details.full_websocket_address.strip_edges() != "":
		websocket_API.setup(_feagi_endpoint_details.full_websocket_address)
	websocket_API.process_mode = Node.PROCESS_MODE_INHERIT
	# Match post-registration rebind: brief teardown so FEAGI can bind stream to fresh registration cleanly.
	websocket_API.disconnect_websocket()
	await get_tree().process_frame
	await get_tree().process_frame
	websocket_API.connect_websocket()
	_ws_recovery_in_progress = false
	_notify_feagicore_schedule_visualization_resync()


## FEAGI registers one viewer at a time, and a new one takes the place of the one before. Two that both register again
## when that happens throw each other out for ever. But FEAGI sends the stream to everyone who connects, so the one that lost
## its place just listens, and registers only once the other is gone.
var _is_listening: bool = false
const LISTEN_TRIAL_SEC: float = 3.0

## True when another viewer holds the place and its stream arrives here.
func _listen_to_other_viewer() -> bool:
	if _feagi_protocol == FEAGI_PROTOCOL.ZENOH or _transport_mode == TRANSPORT_MODE.ZENOH:
		return false # there is no viewer registration and no WebSocket stream to share
	var own_id := str(get_meta("_registered_agent_id_b64", ""))
	var agents: Array = await _registered_agents()
	if agents.is_empty() or own_id in agents:
		return false
	var registration_ws_url: Variant = get_meta("_registration_ws_url", "")
	stop_heartbeat()
	set_meta("_registration_ws_url", registration_ws_url) # still needed when it is this viewer's turn
	websocket_API.stream_owner = ""
	_prepare_websocket_transport()
	websocket_API.disconnect_websocket()
	await get_tree().process_frame
	await get_tree().process_frame
	websocket_API.connect_websocket()
	var until := Time.get_ticks_msec() + int(LISTEN_TRIAL_SEC * 1000.0)
	while websocket_API.stream_owner in ["", own_id] and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if websocket_API.stream_owner in ["", own_id]:
		return false
	print("FEAGI NETWORK: another viewer is registered with FEAGI - listening to the same stream")
	_is_listening = true
	_start_heartbeat_watcher()
	return true


## The stream also stops while the brain is paused. Only when its viewer is no longer registered is the place free.
func _check_other_viewer() -> void:
	if _ws_recovery_in_progress or Time.get_ticks_msec() - websocket_API.last_packet_ms < _heartbeat_watcher.wait_time * 1500.0:
		return
	_ws_recovery_in_progress = true
	if not _http_is_connectable() or websocket_API.stream_owner in await _registered_agents():
		_ws_recovery_in_progress = false
		return
	await _recover_ws_transport_after_disconnect()


func _registered_agents() -> Array:
	if _feagi_protocol == FEAGI_PROTOCOL.ZENOH or _transport_mode == TRANSPORT_MODE.ZENOH:
		return []
	if not _http_is_connectable() or not supports_feature(FEAGI_FEATURE.AGENT_REGISTRY):
		return []
	var worker: APIRequestWorker = http_API.make_HTTP_call(APIRequestWorkerDefinition.define_single_GET_call(http_API.address_list.GET_agent_list))
	await worker.worker_done
	var answer: FeagiRequestOutput = worker.retrieve_output_and_close()
	var agents: Variant = null if answer.has_errored or not answer.success else JSON.parse_string(answer.decode_response_as_string())
	return agents if agents is Array else []


func _notify_feagicore_schedule_visualization_resync() -> void:
	var parent_fc: Node = get_parent()
	if parent_fc != null and parent_fc.has_method("schedule_visualization_resync_after_transport"):
		parent_fc.schedule_visualization_resync_after_transport()


func _http_is_connectable() -> bool:
	return http_API != null and http_API.http_health == FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE


## Whether the current transport needs a live stream connection for the session to be HEALTHY
func _stream_required() -> bool:
	return _transport_mode == TRANSPORT_MODE.WEBSOCKET or _transport_mode == TRANSPORT_MODE.ZENOH


func _stream_connected() -> bool:
	match _transport_mode:
		TRANSPORT_MODE.WEBSOCKET:
			return websocket_API != null and websocket_API.socket_health == FEAGIWebSocketAPI.WEBSOCKET_HEALTH.CONNECTED
		TRANSPORT_MODE.ZENOH:
			return zenoh_transport != null and zenoh_transport.health == FEAGIZenohTransport.ZENOH_HEALTH.CONNECTED
		_:
			return true


func _change_connection_state(new_state: CONNECTION_STATE) -> void:
	var prev_state: CONNECTION_STATE = _connection_state
	
	# NOTE: Due to WS and HTTP possibly failing/recovering at similar times, we may do some silly things between switching from 1 or both them failing in the enum value
	var scanning_state: CONNECTION_STATE = new_state # NOTE: Since we may manipulate new_state, we dont want to mess up the match case
	match(scanning_state):
		CONNECTION_STATE.DISCONNECTED:
			# Either user requested this or something failed
			# Keep HTTP heartbeat alive for auto-reconnect monitoring
			# Only stop WebSocket - HTTP will detect when FEAGI comes back
			print("🔌 [NETWORK] Entering DISCONNECTED - keeping HTTP alive for auto-reconnect")
			# NOTE: These APIs will not emit disconnection signals from this
			# http_API.disconnect_http()  # ← KEEP HTTP ALIVE for session monitoring
			websocket_API.disconnect_websocket()
			zenoh_transport.disconnect_zenoh()
			if _auto_reconnect_enabled:
				_start_reconnect_loop()
		CONNECTION_STATE.INITIAL_HTTP_PROBING: # not possible:
			return
		CONNECTION_STATE.INITIAL_STREAM_PROBING: # not possible:
			return
		CONNECTION_STATE.HEALTHY:
			_stop_reconnect_loop()
			# HEALTHY is valid only when all required transports are actually healthy.
			var http_ok = http_API != null and http_API.http_health == FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE
			var ws_required = _stream_required()
			var ws_ok = _stream_connected()
			if not http_ok:
				if ws_required and not ws_ok:
					new_state = CONNECTION_STATE.RETRYING_HTTP_STREAM
				else:
					new_state = CONNECTION_STATE.RETRYING_HTTP
			elif ws_required and not ws_ok:
				new_state = CONNECTION_STATE.RETRYING_STREAM
		CONNECTION_STATE.RETRYING_HTTP:
			if prev_state == CONNECTION_STATE.RETRYING_STREAM: # are both actually broken?
				new_state = CONNECTION_STATE.RETRYING_HTTP_STREAM
		CONNECTION_STATE.RETRYING_STREAM:
			if prev_state == CONNECTION_STATE.RETRYING_HTTP: # are both actually broken?
				new_state = CONNECTION_STATE.RETRYING_HTTP_STREAM
	
	# Avoid no-op emissions so UI/state listeners do not process duplicate transitions.
	if prev_state == new_state:
		return
	_connection_state = new_state
	connection_state_changed.emit(prev_state, new_state)


var _session_to_end: String = "" ## A session that died before BV could sign out. Ended before the next one starts

## Stop the agent session. Deregisters from FEAGI (best effort; over the live session socket while the
## client's heartbeat worker is alive), stops the liveness watcher and the heartbeat worker, and clears the
## registration metadata so the next connect registers fresh. Name kept from the heartbeat era; the
## heartbeats themselves are sent by the Rust worker inside the FeagiAgentClient.
func stop_heartbeat() -> void:
	var registered_agent_id := ""
	if has_meta("_registered_agent_id_b64"):
		registered_agent_id = str(get_meta("_registered_agent_id_b64")).strip_edges()
	var registration_ws_url := ""
	if has_meta("_registration_ws_url"):
		registration_ws_url = str(get_meta("_registration_ws_url")).strip_edges()

	# Deregister (may fail if FEAGI already deregistered us during genome reload)
	if registered_agent_id != "" and registration_ws_url != "" and _agent_client != null:
		print("[FEAGI] [TRANSPORT] Attempting deregistration (may already be deregistered by FEAGI)")
		# Deregistration may fail if FEAGI already deregistered us (genome reload) - that's okay
		# Web: the link's stop_heartbeat (via _release_agent_client below) sends the deregistration frame
		# on its open peer before closing it; there is no separate synchronous deregister call.
		if not OS.has_feature("web"):
			if _agent_client.is_heartbeat_alive():
				_agent_client.deregister_via_websocket(registration_ws_url, registered_agent_id)
			else: # it would need a new connection, and stop BV for as long as FEAGI hangs
				_session_to_end = registered_agent_id

	# Always clear registration metadata to allow fresh registration
	if has_meta("_registered_agent_id_b64"):
		remove_meta("_registered_agent_id_b64")
	if has_meta("_registration_ws_url"):
		remove_meta("_registration_ws_url")
	_clear_registration_signature()

	_release_agent_client()


## Stop the liveness watcher, stop the client's heartbeat worker (drops its socket) and free the client.
func _release_agent_client() -> void:
	_is_listening = false
	_stop_heartbeat_watcher()
	if _agent_client != null:
		_agent_client.stop_heartbeat()
		_agent_client = null


## Returns why the configured heartbeat settings are unusable, or "" when they are valid.
func _get_heartbeat_settings_error() -> String:
	if FeagiCore.feagi_settings == null:
		return "FeagiCore settings are not loaded"
	return FeagiGeneralSettings.validate_agent_heartbeat_settings(
		FeagiCore.feagi_settings.seconds_between_agent_heartbeats,
		FeagiCore.feagi_settings.max_missed_agent_heartbeat_acks
	)


## Start the liveness watcher for the current session. Its period is the configured heartbeat interval.
func _start_heartbeat_watcher() -> void:
	if _heartbeat_watcher == null:
		_heartbeat_watcher = Timer.new()
		_heartbeat_watcher.name = "AgentHeartbeatWatcher"
		_heartbeat_watcher.autostart = false
		_heartbeat_watcher.one_shot = false
		_heartbeat_watcher.timeout.connect(_on_heartbeat_watcher_timeout)
		add_child(_heartbeat_watcher)
	_heartbeat_watcher.wait_time = FeagiCore.feagi_settings.seconds_between_agent_heartbeats
	_heartbeat_watcher.start()


func _stop_heartbeat_watcher() -> void:
	if _heartbeat_watcher != null:
		_heartbeat_watcher.stop()


## When the Rust heartbeat worker reports the session dead (FEAGI dropped us or stopped answering),
## run the existing forced transport re-registration path.
func _on_heartbeat_watcher_timeout() -> void:
	if _is_listening:
		await _check_other_viewer()
		return
	if _agent_client == null:
		_stop_heartbeat_watcher()
		return
	if _agent_client.is_heartbeat_alive():
		return
	if _ws_recovery_in_progress:
		return
	if http_API != null and http_API.is_changing_the_brain():
		return # FEAGI is busy with what BV asked for. Look again once it has answered.
	print("[FEAGI] [TRANSPORT] Agent heartbeat is dead: %s" % str(_agent_client.get_heartbeat_error()))
	_ws_recovery_in_progress = true
	await _recover_ws_transport_after_disconnect()

## Start auto-reconnect loop while disconnected.
func _start_reconnect_loop() -> void:
	if not _auto_reconnect_enabled:
		return
	if _reconnect_timer and _reconnect_timer.is_inside_tree() and not _reconnect_timer.is_stopped():
		return
	if FeagiCore.feagi_settings == null:
		push_warning("FEAGI NETWORK: Cannot start reconnect loop - settings not loaded")
		return
	var interval_seconds: float = FeagiCore.feagi_settings.seconds_between_healthcheck_pings
	print("FEAGI NETWORK: Starting reconnect loop (interval=%.2fs)" % interval_seconds)
	if _reconnect_timer == null:
		_reconnect_timer = Timer.new()
		_reconnect_timer.name = "ReconnectTimer"
		_reconnect_timer.autostart = false
		_reconnect_timer.one_shot = false
		_reconnect_timer.timeout.connect(_on_reconnect_timer_timeout)
		add_child(_reconnect_timer)
	_reconnect_timer.wait_time = interval_seconds
	_reconnect_timer.start()

## Stop auto-reconnect loop.
func _stop_reconnect_loop() -> void:
	if _reconnect_timer != null:
		_reconnect_timer.stop()

func _on_reconnect_timer_timeout() -> void:
	if _connection_state != CONNECTION_STATE.DISCONNECTED:
		_stop_reconnect_loop()
		return
	if _reconnect_in_progress:
		return
	if _feagi_endpoint_details == null:
		push_warning("FEAGI NETWORK: No endpoint details available for reconnect")
		return
	_reconnect_in_progress = true
	await FeagiCore.attempt_connection_to_FEAGI(_feagi_endpoint_details)
	_reconnect_in_progress = false


#region Visualization link (transport-neutral)

func _set_transport_mode(mode: TRANSPORT_MODE) -> void:
	_transport_mode = mode
	_refresh_visualization_link_health()


func _refresh_visualization_link_health() -> void:
	var health := VISUALIZATION_LINK_HEALTH.NO_CONNECTION
	if _transport_mode == TRANSPORT_MODE.SHARED_MEMORY:
		if shm_transport != null and shm_transport.is_active:
			health = VISUALIZATION_LINK_HEALTH.CONNECTED
	elif _transport_mode == TRANSPORT_MODE.ZENOH:
		if zenoh_transport != null:
			match zenoh_transport.health:
				FEAGIZenohTransport.ZENOH_HEALTH.CONNECTED:
					health = VISUALIZATION_LINK_HEALTH.CONNECTED
				FEAGIZenohTransport.ZENOH_HEALTH.RETRYING:
					health = VISUALIZATION_LINK_HEALTH.RETRYING
	elif websocket_API != null:
		match websocket_API.socket_health:
			FEAGIWebSocketAPI.WEBSOCKET_HEALTH.CONNECTED:
				health = VISUALIZATION_LINK_HEALTH.CONNECTED
			FEAGIWebSocketAPI.WEBSOCKET_HEALTH.RETRYING:
				health = VISUALIZATION_LINK_HEALTH.RETRYING
	if health == _visualization_link_health:
		return
	var prev_health := _visualization_link_health
	_visualization_link_health = health
	print("FEAGI NETWORK: visualization link %s → %s (transport %s)" % [
		VISUALIZATION_LINK_HEALTH.keys()[prev_health], VISUALIZATION_LINK_HEALTH.keys()[health], TRANSPORT_MODE.keys()[_transport_mode]
	])
	visualization_link_health_changed.emit(prev_health, health)


## Transport details for status displays: transport, health, retry_count, shm_path.
func get_visualization_link_status() -> Dictionary:
	var uses_ws := _transport_mode == TRANSPORT_MODE.WEBSOCKET and websocket_API != null
	return {
		"transport": TRANSPORT_MODE.keys()[_transport_mode],
		"health": VISUALIZATION_LINK_HEALTH.keys()[_visualization_link_health],
		"retry_count": websocket_API.retry_count if uses_ws else 0,
		"shm_path": shm_transport.shm_path if shm_transport != null else "",
	}


## Reconnect the stream if its transport has given up (e.g. once FEAGI health recovers). No-op otherwise.
func reconnect_visualization_link_if_down() -> void:
	if _transport_mode != TRANSPORT_MODE.WEBSOCKET or websocket_API == null:
		return
	if websocket_API.socket_health != FEAGIWebSocketAPI.WEBSOCKET_HEALTH.NO_CONNECTION:
		return
	_prepare_websocket_transport()
	websocket_API.connect_websocket()


## Start a connect if the stream is down. Returns true when there is nothing left to wait for:
## the link is connected, or the transport needs no connection.
func ensure_visualization_link_connected() -> bool:
	if _transport_mode == TRANSPORT_MODE.SHARED_MEMORY or websocket_API == null:
		return true
	if _transport_mode == TRANSPORT_MODE.ZENOH:
		# zenoh reconnects on its own; a lost server drops the session to DISCONNECTED instead
		return _stream_connected()
	if websocket_API.socket_health == FEAGIWebSocketAPI.WEBSOCKET_HEALTH.CONNECTED:
		return true
	_prepare_websocket_transport()
	# Only kick a connect if not already in RETRYING
	if websocket_API.socket_health == FEAGIWebSocketAPI.WEBSOCKET_HEALTH.NO_CONNECTION:
		websocket_API.connect_websocket()
	return false


## Registration signature rule: a registration is valid for the FEAGI genome signature (feagi session id,
## genome number) it was made under. FEAGI deregisters every agent on a genome transition, so a live
## registration whose signature equals the reload target needs no new registration, only a stream rebind.
## (0, 0) with a live registration means "made since the last clear, signature not yet known": the first
## reload target adopts it. Cleared with the registration metadata (stop_heartbeat, genome reset), so those
## paths always register again.
var _registered_feagi_session: int = 0
var _registered_genome_num: int = 0

func _clear_registration_signature() -> void:
	_registered_feagi_session = 0
	_registered_genome_num = 0

## Record the signature the current registration is valid for.
func record_registration_signature(feagi_session: int, genome_num: int) -> void:
	_registered_feagi_session = feagi_session
	_registered_genome_num = genome_num

## True when a live registration already covers the given signature (or has no signature recorded yet).
func registration_covers_signature(feagi_session: int, genome_num: int) -> bool:
	if not has_meta("_registered_agent_id_b64") or _agent_client == null:
		return false
	if _registered_feagi_session == 0 and _registered_genome_num == 0:
		return true
	return _registered_feagi_session == feagi_session and _registered_genome_num == genome_num

## Reload paths: register again only when the registration does not cover the target signature, then
## rebind the stream either way.
func reregister_if_signature_changed_and_rebind(feagi_session: int, genome_num: int) -> void:
	if registration_covers_signature(feagi_session, genome_num):
		record_registration_signature(feagi_session, genome_num)
		await rebind_visualization_stream()
		return
	await reregister_and_rebind_visualization_stream()
	record_registration_signature(feagi_session, genome_num)


## Re-register the agent, then rebind the stream to the fresh registration (genome reload, FEAGI restart).
func reregister_and_rebind_visualization_stream() -> void:
	# Over zenoh, BV's liveliness token is its registration; there is no legacy agent to re-register
	if _transport_mode == TRANSPORT_MODE.ZENOH:
		_notify_feagicore_schedule_visualization_resync()
		return
	# FEAGI refuses a new registration while this BV's current session is still live.
	stop_heartbeat()
	await _register_agent_via_transport()
	await rebind_visualization_stream()


## FEAGI's burst rate is now [param burst_hz], set here or by a robot. A stream granted for a slower rate would leave most bursts out.
func burst_rate_changed(burst_hz: float) -> void:
	if not stream_misses_bursts(_granted_stream_hz, burst_hz):
		if _stream_renewal != null:
			_stream_renewal.stop()
		return
	if _stream_renewal == null:
		_stream_renewal = Timer.new()
		_stream_renewal.one_shot = true
		_stream_renewal.timeout.connect(_renew_stream)
		add_child(_stream_renewal)
	_stream_renewal.start(STREAM_RENEWAL_SECONDS)


static func stream_misses_bursts(granted_hz: float, burst_hz: float) -> bool:
	return granted_hz > 0.0 and granted_hz < ENOUGH_STREAM_HZ and burst_hz > granted_hz * 1.02


## Longer than this and the stream is not being renewed but gone.
const RENEWAL_TAKES_SECONDS: float = 6.0
var _renewing_until_ms: int = 0

## BV restarts the stream for a faster burst rate. FEAGI is fine meanwhile.
func is_renewing_stream() -> bool:
	return Time.get_ticks_msec() < _renewing_until_ms


func _renew_stream() -> void:
	if _agent_client == null or _is_listening or _transport_mode != TRANSPORT_MODE.WEBSOCKET:
		return
	if _ws_recovery_in_progress or _reconnect_in_progress or FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		_stream_renewal.start(STREAM_RENEWAL_SECONDS)
		return
	_renewing_until_ms = Time.get_ticks_msec() + int(RENEWAL_TAKES_SECONDS * 1000.0)
	print("[FEAGI] [TRANSPORT] The burst rate rose above the stream's %.1f Hz, renewing it" % _granted_stream_hz)
	await reregister_and_rebind_visualization_stream()


## Restart the stream so FEAGI binds it to the current registration, avoiding "connected but not
## streaming" races, then schedule FeagiCore's visualization resync.
func rebind_visualization_stream() -> void:
	if _transport_mode != TRANSPORT_MODE.WEBSOCKET or websocket_API == null:
		return
	_prepare_websocket_transport()
	websocket_API.disconnect_websocket()
	await get_tree().process_frame
	await get_tree().process_frame
	websocket_API.connect_websocket()
	_notify_feagicore_schedule_visualization_resync()


func _prepare_websocket_transport() -> void:
	if _feagi_endpoint_details != null:
		websocket_API.setup(_feagi_endpoint_details.full_websocket_address)
	websocket_API.process_mode = Node.PROCESS_MODE_INHERIT
	# Ensure WS health signal is wired so this node can update its connection state
	if not websocket_API.FEAGI_socket_health_changed.is_connected(_WS_health_changed):
		websocket_API.FEAGI_socket_health_changed.connect(_WS_health_changed)

#endregion


#region FEAGI protocol (legacy vs zenoh)

## Whether the connected FEAGI serves [param feature]. Before detection this answers as legacy so
## nothing changes for today's FEAGI.
func supports_feature(feature: FEAGI_FEATURE) -> bool:
	match _feagi_protocol:
		FEAGI_PROTOCOL.ZENOH:
			# Zenoh FEAGI has no REST agent registration. The list of connected agents is still asked
			# for: the delete guard needs it, and a FEAGI without it answers 404.
			return feature == FEAGI_FEATURE.AGENT_REGISTRY
		_:
			return true


func _configured_feagi_protocol() -> FEAGI_PROTOCOL:
	var configured: String = OS.get_environment("FEAGI_PROTOCOL").strip_edges().to_lower()
	if configured == "" and FeagiCore.feagi_settings != null:
		configured = str(FeagiCore.feagi_settings.feagi_protocol).to_lower()
	match configured:
		"legacy":
			return FEAGI_PROTOCOL.LEGACY
		"zenoh":
			return FEAGI_PROTOCOL.ZENOH
		_:
			return FEAGI_PROTOCOL.UNKNOWN


## Decide which FEAGI generation answers at the HTTP address. A configured value wins. Otherwise an
## explicit "protocol" field in /v1/system/health_check is used when FEAGI provides one, and failing
## that the agent registry: legacy FEAGI serves /v1/agent/capabilities/all, feagi-interop answers 404.
func _detect_feagi_protocol() -> void:
	var configured := _configured_feagi_protocol()
	if configured != FEAGI_PROTOCOL.UNKNOWN:
		_set_feagi_protocol(configured, "configured")
		return
	var health := await _probe_get(http_API.address_list.GET_system_healthCheck)
	if health.success:
		match str(health.decode_response_as_dict().get("protocol", "")).to_lower():
			"legacy":
				_set_feagi_protocol(FEAGI_PROTOCOL.LEGACY, "health_check protocol field")
				return
			"zenoh":
				_set_feagi_protocol(FEAGI_PROTOCOL.ZENOH, "health_check protocol field")
				return
	var agent_registry := await _probe_get(http_API.address_list.GET_agent_capabilities_all)
	if agent_registry.response_code == 404:
		_set_feagi_protocol(FEAGI_PROTOCOL.ZENOH, "no agent registry (/v1/agent/capabilities/all returned 404)")
	elif agent_registry.response_code == 200:
		_set_feagi_protocol(FEAGI_PROTOCOL.LEGACY, "agent registry present")
	else:
		_set_feagi_protocol(FEAGI_PROTOCOL.LEGACY, "probe inconclusive (HTTP %d); assuming legacy" % agent_registry.response_code)


func _probe_get(address: StringName) -> FeagiRequestOutput:
	var definition := APIRequestWorkerDefinition.define_single_GET_call(address)
	definition.number_of_retries_allowed = 0
	var worker := http_API.make_HTTP_call(definition)
	await worker.worker_done
	return worker.retrieve_output_and_close()


func _set_feagi_protocol(protocol: FEAGI_PROTOCOL, reason: String) -> void:
	print("FEAGI NETWORK: FEAGI protocol %s (%s)" % [FEAGI_PROTOCOL.keys()[protocol], reason])
	if protocol == _feagi_protocol:
		return
	_feagi_protocol = protocol
	if visualization_sink != null:
		visualization_sink.select_frame_decoder_for_protocol(protocol)
	feagi_protocol_changed.emit(protocol)

#endregion
