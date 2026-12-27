extends RefCounted
## BV knocks before it signs in to FEAGI, and keeps running while it waits.

var _failures: int = 0
var _server := TCPServer.new()
var _taken: Array = [] ## Connections the pretend FEAGI holds
var _replies: bool = true
var _frames: int = 0


func run(tree: SceneTree) -> int:
	if _server.listen(0, "127.0.0.1") != OK:
		print("FAIL no free port")
		return 1
	var url: String = "ws://127.0.0.1:%d" % _server.get_local_port()
	tree.process_frame.connect(_serve)
	_check(await FEAGINetworking.answers_websocket(url, tree, 5.0), "a FEAGI that answers is found")
	_replies = false
	_frames = 0
	var started: int = Time.get_ticks_msec()
	_check(not await FEAGINetworking.answers_websocket(url, tree, 1.0), "one that takes the connection and says nothing is not")
	var waited: int = Time.get_ticks_msec() - started
	_check(waited >= 800 and waited < 3000, "it gives up in time (%d ms)" % waited)
	_check(_frames > 20, "BV goes on meanwhile (%d frames)" % _frames)
	tree.process_frame.disconnect(_serve)
	_server.stop()
	_check(not await FEAGINetworking.answers_websocket(url, tree, 3.0), "nothing there")
	_check(not await FEAGINetworking.answers_websocket("no address", tree, 1.0), "no address")
	return _failures


func _serve() -> void:
	_frames += 1
	if _server.is_connection_available():
		var stream: StreamPeerTCP = _server.take_connection()
		if _replies:
			var peer := WebSocketPeer.new()
			peer.accept_stream(stream)
			_taken.append(peer)
		else:
			_taken.append(stream)
	for one: Variant in _taken:
		if one is WebSocketPeer:
			(one as WebSocketPeer).poll()


func _check(ok: bool, what: String) -> void:
	print("ok " if ok else "FAIL ", what)
	if not ok:
		_failures += 1
