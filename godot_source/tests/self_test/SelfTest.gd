extends Node
## Brain Visualizer self-test against a running FEAGI. Loads the real main scene, waits for the genome,
## then checks protocol detection, the firing recorder, the live inspector, WebSocket recovery and
## shared memory. Prints [SELFTEST] PASS/FAIL lines and exits non-zero on any failure.
##
## Run (from godot_source):
##   Godot --path . --scene res://tests/self_test/SelfTest.tscn
## Modes (environment):
##   (none)                         legacy FEAGI over WebSocket: protocol, recorder, inspector, drop recovery
##   FEAGI_VIZ_NEURONS_SHM=<path>   shared memory configured at startup
##   SELFTEST_SHM_PATH=<path>       switch to shared memory mid-session
##   SELFTEST_EXPECT_PROTOCOL=ZENOH against feagi-core's designer_brain_server example, whose genome has activity
## Real mouse input is blocked while the test runs so it cannot cancel the simulated hover.

const MAIN_SCENE := "res://BrainVisualizer/BrainVisualizer.tscn"

var _link_events: Array[String] = []
var _failures: int = 0


func _ready() -> void:
	var main: Node = load(MAIN_SCENE).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().current_scene = main
	await _run()


func _log(msg: String) -> void:
	print("[SELFTEST] ", msg)


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	_log("%s %s: %s" % ["PASS" if ok else "FAIL", name, detail])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _link_name(health: int) -> String:
	return FEAGINetworking.VISUALIZATION_LINK_HEALTH.keys()[health]


func _run() -> void:
	if OS.get_environment("SELFTEST_EXPECT_PROTOCOL") == "ZENOH":
		await _test_zenoh_detection()
		_finish()
		return

	var sink: FEAGIVisualizationSink = null
	var t := 0.0
	while t < 120.0:
		if FeagiCore.network != null:
			sink = FeagiCore.network.visualization_sink
		if sink != null and FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY and BV.UI != null and sink.drawn_area_count > 0:
			break
		await _wait(1.0)
		t += 1.0
	if t >= 120.0:
		_check("startup", false, "genome/drawn areas not ready after 120s")
		_finish()
		return
	var net := FeagiCore.network
	_log("ready after %.0fs; drawn areas=%d; link=%s" % [t, sink.drawn_area_count, _link_name(net.visualization_link_health)])
	net.visualization_link_health_changed.connect(func(prev, cur): _link_events.append("%s->%s" % [_link_name(prev), _link_name(cur)]))
	await _wait(3.0)

	var all_features := true
	for feature in FEAGINetworking.FEAGI_FEATURE.values():
		all_features = all_features and net.supports_feature(feature)
	_check("protocol detection (legacy)", net.feagi_protocol == FEAGINetworking.FEAGI_PROTOCOL.LEGACY and all_features and sink.frame_decoder_name == "Type 11 (native)",
		"protocol=%s all_features_supported=%s decoder=%s" % [FEAGINetworking.FEAGI_PROTOCOL.keys()[net.feagi_protocol], all_features, sink.frame_decoder_name])

	var power: AbstractCorticalArea = null
	for cid in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		if AbstractCorticalArea.is_power_area(cid):
			power = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[cid]
	if power == null:
		_check("power area", false, "no power area in cache")
		_finish()
		return

	if OS.get_environment("FEAGI_VIZ_NEURONS_SHM") != "":
		# Shared memory configured at startup: the genome must still load and data must flow over SHM.
		await _test_shm(power, sink)
		_finish()
		return
	if OS.get_environment("SELFTEST_SHM_PATH") != "":
		await _test_recorder("websocket data before switch", power, sink)
		net.shm_transport.enable_shared_memory_visualization(OS.get_environment("SELFTEST_SHM_PATH"))
		await _wait(3.0)
		await _test_shm(power, sink)
		_finish()
		return
	await _test_recorder("recorder", power, sink)
	await _test_live_inspector(power, sink)
	await _test_ws_drop(power, sink, true)
	await _test_ws_drop(power, sink, false)
	_finish()


func _test_shm(area: AbstractCorticalArea, sink: FEAGIVisualizationSink) -> void:
	var net := FeagiCore.network
	var shm_ok := net.transport_mode == FEAGINetworking.TRANSPORT_MODE.SHARED_MEMORY and net.shm_transport.is_active
	var link_ok := net.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	var ws_idle := net.websocket_API.socket_health != FEAGIWebSocketAPI.WEBSOCKET_HEALTH.CONNECTED
	_check("shm transport", shm_ok and link_ok and ws_idle,
		"transport=%s shm_active=%s link=%s websocket=%s" % [FEAGINetworking.TRANSPORT_MODE.keys()[net.transport_mode], net.shm_transport.is_active, _link_name(net.visualization_link_health), FEAGIWebSocketAPI.WEBSOCKET_HEALTH.keys()[net.websocket_API.socket_health]])
	await _test_recorder("shm data reaches recorder", area, sink)


func _test_recorder(name: String, area: AbstractCorticalArea, sink: FEAGIVisualizationSink) -> void:
	var recorder := AreaFiringVoxelRecorder.new()
	var areas: Array[AbstractCorticalArea] = [area]
	recorder.set_monitored_areas(areas)
	var started := recorder.start_recording()
	var registered := sink.bulk_decode_registry.source_has(Type11BulkDecodeRegistry.SOURCE_RECORDER, String(area.cortical_ID))
	await _wait(3.0)
	var bursts := recorder.get_burst_update_count()
	var voxels := recorder.get_total_voxel_count()
	recorder.stop_recording()
	var cleared := not sink.bulk_decode_registry.source_has(Type11BulkDecodeRegistry.SOURCE_RECORDER, String(area.cortical_ID))
	_check(name, started and registered and bursts > 0 and voxels > 0 and cleared,
		"started=%s registered=%s bursts_in_3s=%d voxels=%d registry_cleared_on_stop=%s" % [started, registered, bursts, voxels, cleared])


func _test_live_inspector(area: AbstractCorticalArea, sink: FEAGIVisualizationSink) -> void:
	var ui = BV.UI
	# Real mouse motion over the Brain Monitor ends any hover that does not hit a voxel; keep it out.
	var root := get_tree().root
	var input_was_disabled := root.is_input_disabled()
	root.set_disable_input(true)
	if not ui.inspectors.debug_hover_live_inspector(area, Vector3i(0, 0, 0)):
		root.set_disable_input(input_was_disabled)
		_check("live inspector", false, "no Brain Monitor overlay found")
		return
	var registered := sink.bulk_decode_registry.source_has(Type11BulkDecodeRegistry.SOURCE_LIVE_INSPECTOR, String(area.cortical_ID))
	# The readout tracks the latest frame and power does not fire every burst; watch every frame for 2s.
	var sample = null
	var found_frames := 0
	var hover_frames := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000:
		await get_tree().process_frame
		if ui.inspectors.is_live_voxel_hovering:
			hover_frames += 1
		var s_now = ui.inspectors.live_inspector_firing_sample
		if s_now is Dictionary and bool(s_now.get("found", false)):
			found_frames += 1
			sample = s_now
	ui.inspectors.debug_end_live_inspector_hover()
	root.set_disable_input(input_was_disabled)
	var cleared := not sink.bulk_decode_registry.source_has(Type11BulkDecodeRegistry.SOURCE_LIVE_INSPECTOR, String(area.cortical_ID))
	_check("live inspector", registered and found_frames > 0 and cleared,
		"hover_registered=%s frames_hovering=%d frames_with_firing_sample=%d last_sample=%s registry_cleared_on_leave=%s" % [registered, hover_frames, found_frames, str(sample), cleared])


func _test_ws_drop(area: AbstractCorticalArea, sink: FEAGIVisualizationSink, graceful: bool) -> void:
	var net := FeagiCore.network
	var ws: FEAGIWebSocketAPI = net.websocket_API
	_link_events.clear()
	var kind := "graceful close" if graceful else "abrupt drop"
	_log("simulating %s (%s)" % [kind, "close frame FEAGI does not acknowledge" if graceful else "no close handshake, like a dead link"])
	ws.simulate_connection_loss(graceful)
	var t := 0.0
	var dropped := false
	var states_seen: Array[String] = []
	while t < 45.0:
		await _wait(0.5)
		t += 0.5
		var st := ws.socket_ready_state_name
		if states_seen.is_empty() or states_seen[-1] != st:
			states_seen.append(st)
			_log("socket state %s at %.1fs (ws health=%s)" % [st, t, FEAGIWebSocketAPI.WEBSOCKET_HEALTH.keys()[ws.socket_health]])
		if net.visualization_link_health != FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED:
			dropped = true
		if dropped and net.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED:
			break
	var recovered := net.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED
	_check("ws %s recovery" % kind, dropped and recovered,
		"dropped=%s recovered=%s after %.1fs link_events=%s connection_state=%s" % [dropped, recovered, t, str(_link_events), FEAGINetworking.CONNECTION_STATE.keys()[net.connection_state]])
	await _wait(3.0)
	await _test_recorder("data after %s recovery" % kind, area, sink)


## Against a server that answers like the feagi-interop (zenoh) FEAGI: detect it, gate agent features but the agent list,
## pick the decoder for its bits, and fall back to the zenoh transport (or, without the zenoh extension, refuse to register).
func _test_zenoh_detection() -> void:
	var t := 0.0
	while t < 30.0 and (FeagiCore.network == null or FeagiCore.network.feagi_protocol == FEAGINetworking.FEAGI_PROTOCOL.UNKNOWN):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	var net := FeagiCore.network
	var supported: Array[String] = []
	for feature in FEAGINetworking.FEAGI_FEATURE.values():
		if net.supports_feature(feature):
			supported.append(FEAGINetworking.FEAGI_FEATURE.keys()[feature])
	var decoder_name := net.visualization_sink.frame_decoder_name
	_check("protocol detection (zenoh stub)", net.feagi_protocol == FEAGINetworking.FEAGI_PROTOCOL.ZENOH and supported == ["AGENT_REGISTRY"] and decoder_name == "bits",
		"protocol=%s agent_features_supported=%s decoder=%s after %.1fs" % [FEAGINetworking.FEAGI_PROTOCOL.keys()[net.feagi_protocol], supported, decoder_name, t])
	if FEAGIZenohTransport.is_available():
		# Legacy registration fails, so the session falls back to the zenoh transport
		var waited := 0.0
		while waited < 30.0 and net.connection_state != FEAGINetworking.CONNECTION_STATE.HEALTHY:
			await _wait(0.5)
			waited += 0.5
		_check("zenoh fallback", net.transport_mode == FEAGINetworking.TRANSPORT_MODE.ZENOH and net.connection_state == FEAGINetworking.CONNECTION_STATE.HEALTHY
			and net.visualization_link_health == FEAGINetworking.VISUALIZATION_LINK_HEALTH.CONNECTED,
			"transport=%s connection_state=%s link=%s zenoh_error='%s'" % [FEAGINetworking.TRANSPORT_MODE.keys()[net.transport_mode],
			FEAGINetworking.CONNECTION_STATE.keys()[net.connection_state], _link_name(net.visualization_link_health), net.zenoh_transport.last_error])
		await _test_bit_visualization(net.zenoh_transport.bit_visualization, net.visualization_sink)
		await _test_activity_outside_the_bit_shader(net.visualization_sink)
		await _test_answer_shapes()
	else:
		_check("no stream registration on zenoh", net.transport_registration_failed and net.connection_state == FEAGINetworking.CONNECTION_STATE.DISCONNECTED,
			"registration_failed=%s connection_state=%s" % [net.transport_registration_failed, FEAGINetworking.CONNECTION_STATE.keys()[net.connection_state]])
	var out: FeagiRequestOutput = await FeagiCore.requests.agents.refresh_agent_capabilities_cache(true)
	_check("agent list asked for", out.failed_requirement_key != &"FEAGI_FEATURE_UNSUPPORTED",
		"refresh_agent_capabilities_cache -> failed_requirement=%s" % out.failed_requirement_key)


## What the firing store doesn't draw: Power stays lit while it fires, areas know when they fired
## last (name labels favor those), and the firing recorder gets voxels
func _test_activity_outside_the_bit_shader(sink: FEAGIVisualizationSink) -> void:
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var power: AbstractCorticalArea = null
	var others: Array[AbstractCorticalArea] = []
	for area: AbstractCorticalArea in areas.values():
		if AbstractCorticalArea.is_power_area(area.cortical_ID):
			power = area
		else:
			others.append(area)
	if power == null or others.is_empty():
		_check("power lights up", false, "needs Power and another area, has %s" % [areas.keys()])
		return

	var power_renderers: Array[Object] = power._bv_live_renderers().filter(func(renderer: Object) -> bool: return renderer.bv_reacts_to_firing())
	if power_renderers.is_empty():
		_check("power stays lit", false, "no renderer of Power answers firing")
		return
	var lit := 0
	var firing := 0
	var frames := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		await get_tree().process_frame
		frames += 1
		lit += int(power_renderers.all(func(renderer: Object) -> bool: return renderer._is_active))
		firing += int(sink.firing_store.firing_now(String(power.cortical_ID)) > 0)
	_check("power stays lit", lit == frames and firing == frames, "lit in %d and firing in %d of %d frames, hold=%.3fs" % [lit, firing, frames, sink.activity_hold_seconds])

	# The other areas only have a 3D view once their circuit is open
	for region: BrainRegion in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values():
		if not region.is_root_region():
			BV.UI.views.open_circuit_in_3d(region)
	for area in others:
		sink.last_fired_ms(area.cortical_ID) # asking once makes every later burst noted
	await _wait(3.0)
	var fired: Dictionary = {}
	for area in others:
		fired[area.friendly_name] = Time.get_ticks_msec() - sink.last_fired_ms(area.cortical_ID) < 1000
	_check("areas know when they fired", not fired.values().has(false), "fired within the last second: %s" % fired)

	await _test_recorder("recorder, power", power, sink)
	for area in others:
		await _test_recorder("recorder, %s" % area.friendly_name, area, sink)


## The new core names single values in an object and lists in a field. The refresh rate must be read, and
## reading a connection again must not lose its rules
func _test_answer_shapes() -> void:
	FeagiCore.feagi_retrieved_burst_rate(0.0)
	await FeagiCore.requests.genome.get_burst_delay()
	_check("refresh rate", FeagiCore.delay_between_bursts > 0.0, "delay_between_bursts=%s" % FeagiCore.delay_between_bursts)

	var pairs := 0
	var lost: Array[String] = []
	for source: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		for destination: AbstractCorticalArea in source.efferent_mappings.keys():
			var before: int = source.get_mapping_array_toward_cortical_area(destination).size()
			await FeagiCore.requests.mappings.get_mappings_between_2_cortical_areas(source.cortical_ID, destination.cortical_ID)
			pairs += 1
			if source.get_mapping_array_toward_cortical_area(destination).size() != before:
				lost.append("%s -> %s" % [source.friendly_name, destination.friendly_name])
	_check("connections survive a read", pairs > 0 and lost.is_empty(), "read=%d lost=%s" % [pairs, lost])

	for region: BrainRegion in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values():
		if region.is_root_region():
			continue
		var moved: FeagiRequestOutput = await FeagiCore.requests.circuits.mass_move_genome_objects_2D({region: region.coordinates_2D + Vector2i(7, 9)})
		_check("moving a circuit", moved.success, "code=%d" % moved.response_code)
		break


## Every cortical area must have a start in the streamed bits, and some of them must fire
func _test_bit_visualization(bits: FEAGIBitVisualization, sink: FEAGIVisualizationSink) -> void:
	var waited := 0.0
	while waited < 60.0 and (bits.context_change_counter < 0 or FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY):
		await _wait(0.5)
		waited += 0.5
	var starts := bits.read_start_byte_indexes
	var area_ids: Array = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys()
	var all_have_starts := not area_ids.is_empty()
	for cortical_ID in area_ids:
		all_have_starts = all_have_starts and starts.has(cortical_ID)
	_check("visualization context", all_have_starts, "change_counter=%d starts=%s cached_areas=%s" % [bits.context_change_counter, starts, area_ids])

	var fired: Dictionary = {} # how many of the samples below each area fired in
	for i in 40:
		await _wait(0.05)
		for cortical_ID in starts:
			if sink.firing_store.firing_now(String(cortical_ID)) > 0:
				fired[cortical_ID] = int(fired.get(cortical_ID, 0)) + 1
	_check("activity reaches the firing store", not fired.is_empty(), "samples each area fired in, of 40: %s" % fired)


func _finish() -> void:
	_log("DONE failures=%d" % _failures)
	await _wait(0.5)
	get_tree().quit(1 if _failures > 0 else 0)
