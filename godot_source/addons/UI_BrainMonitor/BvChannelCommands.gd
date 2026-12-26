extends RefCounted
## Request parsing and reply shaping for Studio's assistant tools on the desktop events channel:
## `connection_inspector_request` and `render_stats_request` (see DesktopTeamEvents.gd).
## Pure functions over plain data, so they run headless without a socket or a scene.
## Monitor index = position in the brain monitor list, the same index the scene summary tags.


static func error_reply(reply_type: String, request: Dictionary, message: String) -> Dictionary:
	return {"type": reply_type, "id": request.get("id", ""), "ok": false, "error": message}


## "0 = Name, 1 = Other" for error messages.
static func monitor_list(names: Array) -> String:
	var parts: Array[String] = []
	for index in names.size():
		parts.append("%d = %s" % [index, str(names[index])])
	return ", ".join(parts)


## Validates a connection_inspector_request against the monitors BV has ([param monitor_names]).
## Returns {"ok": true, "mode", "area_id", "monitor"} or {"ok": false, "error"}.
static func parse_inspector_request(request: Dictionary, monitor_names: Array) -> Dictionary:
	var mode: String = str(request.get("mode", ""))
	if mode not in ["off", "all", "area"]:
		return {"ok": false, "error": "unknown mode '%s': use off, all or area" % mode}
	var area_id: String = str(request.get("area_id", "")).strip_edges()
	if mode == "area" and area_id == "":
		return {"ok": false, "error": "area_id is required when mode is area"}
	if monitor_names.is_empty():
		return {"ok": false, "error": "this Brain Visualizer has no brain monitor yet"}
	var monitor: int = -1
	var raw = request.get("monitor")
	if raw == null:
		if monitor_names.size() > 1:
			return {"ok": false, "error": "monitor is required: this Brain Visualizer has %d monitors (%s)" % [monitor_names.size(), monitor_list(monitor_names)]}
		monitor = 0
	else:
		if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
			return {"ok": false, "error": "monitor must be an index (%s)" % monitor_list(monitor_names)}
		monitor = int(raw)
		if monitor < 0 or monitor >= monitor_names.size():
			return {"ok": false, "error": "no monitor %d (%s)" % [monitor, monitor_list(monitor_names)]}
	return {"ok": true, "mode": mode, "area_id": area_id, "monitor": monitor}


## The render_stats reply: [param ring_snapshot] and [param globals] are shared by every monitor
## row (the frame and the renderer are one per BV), each row adds that monitor's own facts.
## [param monitor_snapshots] holds one dictionary per monitor, in monitor order.
static func stats_reply(request: Dictionary, monitor_snapshots: Array, ring_snapshot: Dictionary, globals: Dictionary) -> Dictionary:
	var rows: Array = []
	for index in monitor_snapshots.size():
		var row: Dictionary = {"monitor": index}
		row.merge(ring_snapshot)
		row.merge(globals)
		row.merge(monitor_snapshots[index])
		rows.append(row)
	return {
		"type": "render_stats",
		"id": request.get("id", ""),
		"build": "web" if OS.has_feature("web") else "native",
		"monitors": rows,
	}


## Facts the engine gives for the whole BV, not per monitor.
static func engine_globals() -> Dictionary:
	return {
		"max_fps": Engine.max_fps,
		"cpu_process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		"draw_calls": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	}


## The connection_inspector reply for a command that ran: [param result] comes from
## UIManager.connection_inspector.apply_connection_inspector_command.
static func inspector_reply(request: Dictionary, result: Dictionary, monitor: int, monitor_name: String) -> Dictionary:
	if not bool(result.get("ok", false)):
		return error_reply("connection_inspector", request, str(result.get("error", "the command failed")))
	var reply: Dictionary = {"type": "connection_inspector", "id": request.get("id", ""), "ok": true,
		"monitor": monitor, "scene": monitor_name}
	reply["state"] = result.get("state", "off")
	reply["suppressed"] = bool(result.get("suppressed", false))
	reply["closed_voxel_inspector"] = bool(result.get("closed_voxel_inspector", false))
	return reply
