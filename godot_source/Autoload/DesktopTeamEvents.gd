extends Node
## Team experiment events from feagi-desktop (branch badge, live teammate changes).
##
## feagi-desktop is the source of truth for whether the running team experiment is
## on the collaborative genome or an independent fork. When it launches Brain
## Visualizer it sets FEAGI_DESKTOP_EVENTS_WS_URL (a loopback WebSocket) and
## FEAGI_DESKTOP_EVENTS_RECONNECT_SECONDS. Without them (web build without the matching URL params, standalone
## launch) this node stays idle and no badge is shown.
##
## Messages (JSON text frames):
## - {"type": "team_brain_state", "team": bool, "branch": {"mode": ...}}
## - {"type": "team_main_branch_event", "event": {...}}
## - {"type": "team_members", "members": [{"agent_id": "NU-…", "display_name": "…"}]}
## - {"type": "scene_summary_request", "id": "...", "include_area_ids": bool}: the desktop asks what is
##   drawn. BV answers with one {"type": "scene_summary", "id": ...} frame built from the drawn plate
##   nodes (SceneSummary.gd). Read-only.
## - {"type": "render_stats_request", "id": "..."}: the desktop asks what BV costs to draw. BV answers
##   with one {"type": "render_stats", "id": ...} frame (BvChannelCommands.gd, RenderStats.gd). Read-only.
## - {"type": "connection_inspector_request", "id", "mode": "off|all|area", "area_id", "monitor"}: the
##   desktop asks BV to change its connection inspector view. BV answers {"type": "connection_inspector",
##   "id", "ok", ...}. This changes only BV's view, never the genome or any FEAGI state.
## BV sends nothing else: every frame it sends answers one of these requests, by id.

signal team_brain_state_changed(state: Dictionary)
signal team_main_branch_event(event: Dictionary)
signal change_history_changed

## Genome changes received this session, oldest first. Includes this member and teammates.
var change_history: Array[Dictionary] = []
## This member's changes since the history window was last closed.
var unseen_own_count: int = 0
## The same in undo steps: a step that is taken back counts no more. FEAGI lists it and its undo as two changes.
var _own_steps: int = 0
## Steps that were taken back after they had been seen, which is a change too. A new edit ends the chance to redo them.
var _own_taken_back: int = 0
var _own_lost: int = 0
var _own_undone: bool = false
## Teammates' changes since the history window was last closed.
var unseen_other_count: int = 0
## Unseen changes by display name since the history window was last closed. Includes "You".
var unseen_by_actor: Dictionary = {}
## Own plus teammate counts. Kept so older callers can read one total.
var unseen_change_count: int = 0
## True while the history window is on screen. Changes in that time are listed, not counted.
var history_window_open: bool = false
## Last FEAGI ledger sequence already copied into [member change_history].
var ledger_cursor: int = 0

const SceneSummaryLib = preload("res://addons/UI_BrainMonitor/SceneSummary.gd")
const RenderStatsLib = preload("res://addons/UI_BrainMonitor/RenderStats.gd")
const ChannelCommands = preload("res://addons/UI_BrainMonitor/BvChannelCommands.gd")

const URL_ENV: String = "FEAGI_DESKTOP_EVENTS_WS_URL"
const RECONNECT_ENV: String = "FEAGI_DESKTOP_EVENTS_RECONNECT_SECONDS"

## Last branch state received; empty until the desktop sends one.
var latest_state: Dictionary = {}
## Team members' display names by FEAGI agent id (their account id), from the desktop.
var member_names: Dictionary = {}

var _url: String = ""
var _reconnect_seconds: float = 0.0
var _socket: WebSocketPeer = null
var _retry_in: float = 0.0
## Frame times of the last ~2 s, for render_stats. Restarted by every inspector command.
var _frame_ring = RenderStatsLib.new()


func _ready() -> void:
	_url = JavaScriptIntegrations.get_launch_value(URL_ENV)
	if _url == "":
		set_process(false)
		return
	var raw_reconnect: String = JavaScriptIntegrations.get_launch_value(RECONNECT_ENV)
	if not raw_reconnect.is_valid_float() or float(raw_reconnect) <= 0.0:
		push_error("[DesktopTeamEvents] %s must be a positive number when %s is set" % [RECONNECT_ENV, URL_ENV])
		set_process(false)
		return
	_reconnect_seconds = float(raw_reconnect)
	_open()


func _open() -> void:
	_socket = WebSocketPeer.new()
	var error: int = _socket.connect_to_url(_url)
	if error != OK:
		push_warning("[DesktopTeamEvents] Could not connect to %s (error %d)" % [_url, error])
		_schedule_retry()


func _schedule_retry() -> void:
	_socket = null
	_retry_in = _reconnect_seconds


func _process(delta: float) -> void:
	_frame_ring.record_frame(Time.get_ticks_usec())
	if _socket == null:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_open()
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			while _socket.get_available_packet_count() > 0:
				handle_message(_socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			_schedule_retry()


## Dispatch one desktop message. Public so it can be exercised without a socket.
func handle_message(text: String) -> void:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var message: Dictionary = parsed
	match str(message.get("type", "")):
		"team_brain_state":
			latest_state = message
			team_brain_state_changed.emit(message)
		"team_main_branch_event":
			var event = message.get("event")
			if typeof(event) == TYPE_DICTIONARY:
				team_main_branch_event.emit(event)
		"team_members":
			_set_member_names(message.get("members", []))
		"scene_summary_request":
			_answer_scene_request(message)
		"render_stats_request":
			_send_reply(_build_render_stats_reply(message))
		"connection_inspector_request":
			_send_reply(_run_inspector_command(message))


## Reply to a read-only scene request with what the brain monitors have drawn.
func _answer_scene_request(request: Dictionary) -> void:
	_send_reply(SceneSummaryLib.build_reply(request, _find_monitors()))


func _send_reply(reply: Dictionary) -> void:
	if _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(reply))


## Render cost facts: the frame ring, engine counters, and each monitor's own snapshot.
func _build_render_stats_reply(request: Dictionary) -> Dictionary:
	var snapshots: Array = []
	for monitor in _find_monitors():
		if monitor != null and is_instance_valid(monitor) and monitor.has_method("render_stats_snapshot"):
			snapshots.append(monitor.render_stats_snapshot())
	return ChannelCommands.stats_reply(request, snapshots, _frame_ring.snapshot(float(Time.get_ticks_usec()) / 1000.0), ChannelCommands.engine_globals())


## Runs a connection inspector command on one monitor and returns the reply frame. Restarts the
## frame ring so the next stats reading covers only the new view.
func _run_inspector_command(request: Dictionary) -> Dictionary:
	var monitors: Array = _find_monitors()
	var names: Array = []
	for monitor in monitors:
		names.append(String(monitor.name) if monitor != null and is_instance_valid(monitor) else "?")
	var parsed: Dictionary = ChannelCommands.parse_inspector_request(request, names)
	if not bool(parsed.get("ok", false)):
		return ChannelCommands.error_reply("connection_inspector", request, str(parsed.get("error", "")))
	var index: int = int(parsed["monitor"])
	var result: Dictionary = BV.UI.connection_inspector.apply_connection_inspector_command(monitors[index], str(parsed["mode"]), str(parsed["area_id"]))
	_frame_ring.restart()
	return ChannelCommands.inspector_reply(request, result, index, names[index])


func _find_monitors() -> Array:
	if BV == null or BV.UI == null:
		return []
	return BV.UI.views.find_all_brain_monitors_in_scene_tree()


## New events can join a row that is already there, so the count looks back this far.
const _COUNTED_TAIL: int = 100


## The rows the history window shows for [member change_history] from [param first] on, per person.
func _rows_by_actor(first: int) -> Dictionary:
	var out := {}
	for row: Dictionary in TeamBranchText.grouped_history(change_history.slice(first)):
		var actor := _actor_label(row)
		out[actor] = int(out.get(actor, 0)) + 1
	return out


## Append ledger rows newer than [member ledger_cursor]. Returns the number added.
## Counts rise only while the history window is closed, split into this member and teammates.
func append_ledger_events(events: Array, latest_sequence: int) -> int:
	if latest_sequence > ledger_cursor:
		ledger_cursor = latest_sequence
	if events.is_empty():
		return 0
	var added := 0
	var tail := change_history.size() - _COUNTED_TAIL
	var before := _rows_by_actor(maxi(tail, 0))
	for event in events:
		if typeof(event) != TYPE_DICTIONARY:
			continue
		change_history.append(event)
		added += 1
	if not history_window_open:
		var now := _rows_by_actor(maxi(tail, 0))
		for actor: String in now:
			var more: int = maxi(now[actor] - int(before.get(actor, 0)), 0)
			if more == 0:
				continue
			unseen_by_actor[actor] = int(unseen_by_actor.get(actor, 0)) + more
			if actor == "You":
				unseen_own_count += more
			else:
				unseen_other_count += more
	_sync_unseen_total()
	change_history_changed.emit()
	return added


## The history window just opened. Chips go back to empty until it closes.
func mark_change_history_seen() -> void:
	history_window_open = true
	_forget_own_steps()
	if unseen_own_count == 0 and unseen_other_count == 0 and unseen_by_actor.is_empty():
		return
	unseen_own_count = 0
	unseen_other_count = 0
	unseen_by_actor.clear()
	_sync_unseen_total()
	change_history_changed.emit()


## Another brain is loaded. The changes so far were made to the last one.
func start_over() -> void:
	change_history.clear()
	_forget_own_steps()
	unseen_own_count = 0
	unseen_other_count = 0
	unseen_by_actor.clear()
	_sync_unseen_total()
	change_history_changed.emit()


## The history window just closed. Later ledger rows are what the chips count.
func mark_history_window_closed() -> void:
	history_window_open = false


func _is_own_change(event: Dictionary) -> bool:
	if event.has("mine"):
		return bool(event["mine"])
	return str(event.get("actor_display_name", "")) == "You"


func _actor_label(event: Dictionary) -> String:
	if _is_own_change(event):
		return "You"
	return TeamBranchText.actor_name(event, member_names)


## Replace the agent id → name map and redraw anything that names people.
func _set_member_names(members) -> void:
	if typeof(members) != TYPE_ARRAY:
		return
	var names := {}
	for member in members:
		if typeof(member) != TYPE_DICTIONARY:
			continue
		var agent := str(member.get("agent_id", "")).strip_edges()
		var name := str(member.get("display_name", "")).strip_edges()
		if agent != "" and name != "":
			names[agent] = name
	member_names = names
	change_history_changed.emit()


## BV recorded, undid (-1) or redid a step.
func count_own_step(by: int, undone: bool) -> void:
	if history_window_open:
		return
	if not undone:
		_own_lost += _own_taken_back
		_own_taken_back = 0
		_own_steps += by
	elif by < 0 and _own_steps == 0:
		_own_taken_back += 1
	elif by > 0 and _own_taken_back > 0:
		_own_taken_back -= 1
	else:
		_own_steps += by
	_own_undone = _own_undone or undone
	_sync_unseen_total()
	change_history_changed.emit()


func _forget_own_steps() -> void:
	_own_steps = 0
	_own_taken_back = 0
	_own_lost = 0
	_own_undone = false


func _sync_unseen_total() -> void:
	if _own_undone:
		unseen_own_count = _own_steps + _own_taken_back + _own_lost
		unseen_by_actor["You"] = unseen_own_count
	unseen_change_count = unseen_own_count + unseen_other_count
