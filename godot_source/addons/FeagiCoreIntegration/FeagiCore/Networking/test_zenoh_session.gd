extends SceneTree
## A zenoh link taken after the health probe left the protocol at legacy: the session is a zenoh one.
## Run: python3 tests/run_godot_tests.py -k test_zenoh_session


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	# Loaded once the autoloads are there, as the class reads them
	var Networking: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/FEAGINetworking.gd")
	var net: Node = Networking.new()
	net._set_feagi_protocol(Networking.FEAGI_PROTOCOL.LEGACY, "test")
	net._enter_zenoh_session(Networking.CONNECTION_STATE.INITIAL_STREAM_PROBING)
	var ok: bool = net.feagi_protocol == Networking.FEAGI_PROTOCOL.ZENOH and net.visualization_sink.frame_decoder_name == "bits"
	print("ok   the protocol is zenoh and the frames are bits" if ok else "FAIL protocol=%s decoder=%s" % [net.feagi_protocol, net.visualization_sink.frame_decoder_name])
	net.free()
	quit(0 if ok else 1)
