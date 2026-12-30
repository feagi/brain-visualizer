extends UIPart
class_name LoadingScreen
## The screen shown while a brain loads and while BV quits.


# CRITICAL: Track whether 3D scene has been successfully instantiated
# This prevents hiding the loading screen before the 3D scene is actually ready
var scene_is_ready: bool = false
var loading_status_label: Label


var _looks_again: bool = false

## Handle brain readiness changes
func on_brain_readiness_changed(ready: bool) -> void:
	if ready:
		update_loading_status("FEAGI brain is ready")
	update_loading_screen_visibility()


func on_genome_loading_changed(_loading: bool) -> void:
	update_loading_screen_visibility()


## Handle genome availability changes
func on_genome_availability_changed(available: bool) -> void:
	update_loading_screen_visibility()


## Handle websocket health changes to show/hide loading screen
func on_websocket_health_changed(_prev_health, _current_health) -> void:
	update_loading_screen_visibility()


## Handle connection state changes to show/hide loading screen
func on_connection_state_changed(_prev_state: FEAGINetworking.CONNECTION_STATE, new_state: FEAGINetworking.CONNECTION_STATE) -> void:
	
	# Update loading status based on connection state
	match new_state:
		FEAGINetworking.CONNECTION_STATE.INITIAL_HTTP_PROBING:
			update_loading_status("Checking FEAGI health...")
		FEAGINetworking.CONNECTION_STATE.INITIAL_STREAM_PROBING:
			update_loading_status("Connecting to the FEAGI data stream...")
		FEAGINetworking.CONNECTION_STATE.HEALTHY:
			update_loading_status("Connected to FEAGI!")
		FEAGINetworking.CONNECTION_STATE.RETRYING_HTTP:
			update_loading_status("Retrying HTTP connection...")
		FEAGINetworking.CONNECTION_STATE.RETRYING_STREAM:
			update_loading_status("Retrying the FEAGI data stream...")
		FEAGINetworking.CONNECTION_STATE.RETRYING_HTTP_STREAM:
			update_loading_status("Retrying connections...")
		FEAGINetworking.CONNECTION_STATE.DISCONNECTED:
			update_loading_status("Disconnected")
	
	update_loading_screen_visibility()


## The loading screen covers the app while FEAGI adds a circuit, so nothing else can be clicked or typed
func on_circuit_add_changed(adding: bool) -> void:
	var title: Label = ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen/LoadingOverlay/VBoxContainer/Label")
	if adding:
		title.text = "Adding circuit"
		title.visible = true
		update_loading_status("FEAGI is adding the circuit to the brain. This can take a while. Until it is done, the brain is paused and doesn't control the body.")
		_input_blocker = InputBlocker.new()
		ui.get_tree().root.add_child(_input_blocker)
	else:
		title.text = " "
		title.visible = false
		if _input_blocker != null:
			_input_blocker.queue_free()
			_input_blocker = null
	update_loading_screen_visibility()


## The last child of the root gets input first, so keys such as Escape and Undo reach no window
class InputBlocker extends Node:
	func _input(event: InputEvent) -> void:
		if event is InputEventKey or event is InputEventMouseButton:
			get_viewport().set_input_as_handled()


var _input_blocker: InputBlocker = null


## Centralized function to determine if loading screen should be visible
## Loading screen is hidden ONLY when ALL conditions are met:
## 1. Connection is HEALTHY
## 2. Brain is ready 
## 3. Genome is available
## 4. Websocket is actually connected (if using websocket transport)
## 5. Genome load state is GENOME_READY (3D scene has been initialized)
func update_loading_screen_visibility() -> void:
	if FeagiCore.is_adding_circuit:
		toggle_loading_screen(true)
		return
	if FeagiCore.network.is_renewing_stream() and FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY \
			and not ui.genome_saver.is_opening() and not ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen").visible:
		if not _looks_again:
			_looks_again = true
			ui.get_tree().create_timer(FEAGINetworking.RENEWAL_TAKES_SECONDS).timeout.connect(func() -> void:
				_looks_again = false
				update_loading_screen_visibility())
		return
	var connection_healthy = FeagiCore.network.connection_state == FEAGINetworking.CONNECTION_STATE.HEALTHY
	var brain_ready = FeagiCore.feagi_local_cache.brain_readiness
	var genome_available = FeagiCore.feagi_local_cache.genome_availability
	var genome_scene_ready = FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	
	# Additional check: If using websocket transport, verify websocket is actually connected
	var websocket_ok = true
	if FeagiCore.network.transport_mode == FEAGINetworking.TRANSPORT_MODE.WEBSOCKET:
		websocket_ok = FeagiCore.network.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	
	
	# CRITICAL: Only hide loading screen when 3D scene is ACTUALLY instantiated
	# This prevents hiding the loading screen during the gap between genome_load_state becoming GENOME_READY
	# and the actual 3D scene being created via FEAGI_confirmed_genome()
	var should_hide_loading_screen = connection_healthy and brain_ready and genome_available and genome_scene_ready and scene_is_ready and websocket_ok
	
	if should_hide_loading_screen:
		update_loading_status("Ready!")
		toggle_loading_screen(false)
	else:
		# Status line (bottom of flashing-lights overlay): last writer wins unless ordered by priority below.
		# Genome loading message: set in UIManager._update_loading_screen_visibility when FEAGI health_check
		# reports genome_loading (see FEAGILocalCache.genome_loading). Show whenever that flag is true and
		# HTTP is healthy, even if brain_readiness is still true on the server during a transition.
		if ui.genome_saver.is_opening():
			update_loading_status("Opening %s..." % ui.genome_saver.opening_name())
		elif not websocket_ok and not connection_healthy:
			update_loading_status("FEAGI does not answer. BV connects again by itself.%s" % ui.genome_saver.safety_note())
		elif connection_healthy and FeagiCore.feagi_local_cache.genome_loading:
			update_loading_status("Genome loading, please wait.")
		elif not websocket_ok: # FEAGI answers, only its firing is missing, as after a new project
			update_loading_status("Waiting for the firing from FEAGI...%s" % ui.genome_saver.safety_note())
		elif not brain_ready and connection_healthy:
			update_loading_status("Awaiting FEAGI brain readiness...")
		elif not genome_scene_ready:
			if connection_healthy and brain_ready and genome_available:
				update_loading_status("Loading 3D scene...")
		elif genome_scene_ready and not scene_is_ready:
			update_loading_status("Initializing 3D scene...")
		toggle_loading_screen(true)


## Show the guide overlay with markdown content.


func toggle_loading_screen(is_on: bool) -> void:
	if is_on and not ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen").visible: # an open menu would stay in front of it
		for menu: PopupMenu in ui.find_children("*", "PopupMenu", true, false):
			menu.hide()
	ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen").visible = is_on


## Update the loading status message displayed on the loading screen
func update_loading_status(message: String) -> void:
	if loading_status_label:
		loading_status_label.text = message
		loading_status_label.mouse_filter = Control.MOUSE_FILTER_STOP
		loading_status_label.tooltip_text = _build_loading_status_tooltip()


## Builds the loading status tooltip (connection + failure details).
func _build_loading_status_tooltip() -> String:
	var endpoint = FeagiCore.network._feagi_endpoint_details
	var http_addr = endpoint.full_http_address if endpoint != null else "unknown"
	var ws_addr = endpoint.full_websocket_address if endpoint != null else "unknown"
	var link_status: Dictionary = FeagiCore.network.get_visualization_link_status()
	var transport = link_status.transport
	var ws_retry: int = link_status.retry_count
	var ws_retry_max = FeagiCore.feagi_settings.number_of_times_to_retry_WS_connections if FeagiCore.feagi_settings != null else 0
	var http_retrying = FeagiCore.network.http_API._retrying_workers.size() if FeagiCore.network.http_API != null else 0
	var shm_path: String = link_status.shm_path
	var failure_summary = _build_loading_failure_summary()
	return "FEAGI HTTP: %s\nFEAGI WS: %s\nTransport: %s\nSHM path: %s\nWS retries: %d / %d\nHTTP retrying workers: %d\nFailure status: %s" % [
		http_addr,
		ws_addr,
		transport,
		shm_path if shm_path != "" else "not active",
		ws_retry,
		ws_retry_max,
		http_retrying,
		failure_summary
	]


## Returns a concise summary of why loading is blocked.
func _build_loading_failure_summary() -> String:
	var reasons: Array[String] = []
	var connection_healthy = FeagiCore.network.connection_state == FEAGINetworking.CONNECTION_STATE.HEALTHY
	var brain_ready = FeagiCore.feagi_local_cache.brain_readiness
	var genome_available = FeagiCore.feagi_local_cache.genome_availability
	var genome_scene_ready = FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	var websocket_ok = true
	if FeagiCore.network.transport_mode == FEAGINetworking.TRANSPORT_MODE.WEBSOCKET:
		websocket_ok = FeagiCore.network.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	if not connection_healthy:
		reasons.append("connection not healthy")
	if not brain_ready:
		reasons.append("brain not ready")
	if not genome_available:
		reasons.append("no genome available")
	if not genome_scene_ready:
		reasons.append("3D scene loading")
	if genome_scene_ready and not scene_is_ready:
		reasons.append("3D scene instantiating")
	if not websocket_ok:
		reasons.append("data stream not connected")
	return "ok" if reasons.is_empty() else ", ".join(reasons)


## Show the shutdown screen with custom styling
func show_shutdown_screen() -> void:
	# Change the title from "Loading..." to "Shutting down..."
	var loading_label = ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen/LoadingOverlay/VBoxContainer/Label")
	if loading_label:
		loading_label.text = "Shutting down..."
		loading_label.visible = true
	
	# Show the screen
	toggle_loading_screen(true)
	update_loading_status("Preparing to exit...")
	
	# Force UI to update immediately
	await get_tree().process_frame
	


## Update shutdown status (forces UI refresh)
func update_shutdown_status(message: String) -> void:
	update_loading_status(message)
	# Force UI update
	await get_tree().process_frame
