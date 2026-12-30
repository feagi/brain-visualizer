extends PanelContainer
class_name StatusBar
## The bottom row of the workspace: display switches on the left, what is under the pointer in the middle,
## totals, burst rate and the FEAGI connection on the right.

const FloatInputScript = preload("res://BrainVisualizer/UI/GenericElements/TextBoxes/FloatInput.gd")
const MEASURE_SECONDS: float = 3.0
const BURST_RATE_TOOLTIP: String = "Neural engine step rate: how many times per second the brain advances by one step."
const RATE_FIELD_TOOLTIP: String = BURST_RATE_TOOLTIP + " Type a number and press Enter to change it."

var context_label: Label ## What the pointer is on
var fps_label: Label
var _counts: Label
var _burst_rate: FloatInput
var _real_rate: Label
var _bursts_seen: int = -1
var _bursts_seen_msec: int = 0
var _measured_delay: float = -1.0
var _link: Label
var _contents: Button
var _gaps: Button
var _connections: Button
var _chain: Button


func _init() -> void:
	name = "StatusBar"
	theme_type_variation = &"WorkspaceBar"
	var row := HBoxContainer.new()
	add_child(row)
	_contents = _add_switch(row, "Circuit Contents", "Show the areas inside each circuit")
	_contents.toggled.connect(func(on: bool) -> void: if _view() != null: BV.UI.temp_root_bm.circuit_boxes.enabled = on)
	_gaps = _add_switch(row, "Compact", "Close large empty gaps between areas. Only the view changes. Edit > Apply Compact Layout saves it to the genome")
	_gaps.toggled.connect(func(on: bool) -> void: if _view() != null: _view().compact_view.enabled = on)
	_connections = _add_switch(row, "Connections", "Show every connection in this view (`)")
	_connections.toggled.connect(func(on: bool) -> void: BV.UI.connection_inspector.set_connection_inspector(on))
	_chain = _add_switch(row, "Firing Chain", "Show only the connections that carry firing now. With areas selected, only the chains that lead to them and on from them")
	_chain.toggled.connect(func(on: bool) -> void: UI_BrainMonitor_LiveConnections.show_chain = on)
	context_label = Label.new()
	context_label.name = "Context"
	context_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	context_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	context_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	context_label.clip_text = true
	context_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(context_label)
	_counts = _add_label(row)
	_counts.name = "Counts"
	row.add_child(VSeparator.new())
	var rate_name := _add_label(row)
	rate_name.text = "Neural step rate"
	rate_name.tooltip_text = BURST_RATE_TOOLTIP
	rate_name.mouse_filter = Control.MOUSE_FILTER_PASS # for its tooltip
	_burst_rate = FloatInputScript.new()
	_burst_rate.name = "BurstRate"
	_burst_rate.number_decimal_places = 2
	_burst_rate.min_value = 0.1 # FEAGI finishes a pause before it takes another rate: 100 seconds at 0.01 Hz
	_burst_rate.max_value = 1000.0 # above it BV loses FEAGI
	_burst_rate.tooltip_text = RATE_FIELD_TOOLTIP
	row.add_child(_burst_rate)
	_add_label(row).text = "Hz"
	_real_rate = _add_label(row)
	_real_rate.name = "RealBurstRate"
	_real_rate.visible = false
	_real_rate.mouse_filter = Control.MOUSE_FILTER_PASS
	_real_rate.tooltip_text = "FEAGI can't keep up with the neural step rate. This is how many bursts per second it runs."
	_real_rate.add_theme_color_override("font_color", UIColors.WARNING)
	row.add_child(VSeparator.new())
	fps_label = _add_label(row)
	fps_label.name = "FPS"
	_link = _add_label(row)
	_link.name = "Link"
	_link.mouse_filter = Control.MOUSE_FILTER_PASS # for its tooltip


func _ready() -> void:
	_burst_rate.float_confirmed.connect(_on_burst_rate_entered)
	FeagiCore.delay_between_bursts_updated.connect(_show_burst_rate)
	_show_burst_rate(FeagiCore.delay_between_bursts)
	FeagiCore.network.connection_state_changed.connect(func(_from: int, _to: int) -> void: _show_link())
	_show_link()
	var poll := Timer.new() # tabs, shortcuts and other windows change these too
	poll.wait_time = 0.25
	poll.autostart = true
	poll.timeout.connect(_show_switches)
	poll.timeout.connect(_show_counts)
	poll.timeout.connect(_show_link)
	add_child(poll)
	var measure := Timer.new()
	measure.wait_time = MEASURE_SECONDS
	measure.autostart = true
	measure.timeout.connect(_measure_burst_rate)
	add_child(measure)


## Leaves out what matters least in a narrow window.
func fit(width: float) -> void:
	var extras: Array[Control] = [_counts, fps_label, _chain, _gaps, _contents]
	for extra in extras:
		extra.visible = true
	for extra in extras:
		if get_combined_minimum_size().x <= width:
			return
		extra.visible = false


func _view() -> UI_BrainMonitor_3DScene:
	return BV.UI.views.get_active_brain_monitor()


func _add_switch(row: HBoxContainer, label: String, tip: String) -> Button:
	var button := Button.new()
	button.text = label
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE # Space fires neurons
	button.theme_type_variation = &"FlatButton"
	button.toggle_mode = true
	button.add_theme_color_override("font_color", UIColors.TEXT_DIM) # white is for a switch that is on
	button.add_theme_color_override("font_hover_color", UIColors.TEXT_DIM)
	button.add_theme_color_override("font_focus_color", UIColors.TEXT_DIM)
	row.add_child(button)
	return button


func _add_label(row: HBoxContainer) -> Label:
	var label := Label.new()
	row.add_child(label)
	return label


func _show_switches() -> void:
	var view := _view()
	for button: Button in [_contents, _gaps, _connections, _chain]:
		button.disabled = view == null
	if view == null:
		return
	_contents.disabled = view != BV.UI.temp_root_bm # a circuit's own view has nothing folded
	_contents.tooltip_text = "Show the areas inside each circuit" + (". This is for the main view. Click in it first, or press 1 to show only the main view" if _contents.disabled else "")
	_contents.set_pressed_no_signal(BV.UI.temp_root_bm.circuit_boxes.enabled)
	_gaps.set_pressed_no_signal(view.compact_view.enabled)
	_chain.set_pressed_no_signal(UI_BrainMonitor_LiveConnections.show_chain)
	_connections.set_pressed_no_signal(view.lines.is_connection_inspector_latched())


func _show_counts() -> void:
	var cache := FeagiCore.feagi_local_cache
	_counts.text = "   ".join([_counted(cache.cortical_areas.available_cortical_areas.size(), "Area"),
		_counted(cache.neuron_count_current, "Neuron"), _counted(cache.synapse_count_current, "Synapse")])


static func _counted(amount: int, what: String) -> String:
	return "%s %s%s" % [with_commas(amount), what, "" if amount == 1 else "s"]


func _show_burst_rate(delay: float) -> void:
	if delay != _measured_delay: # a measurement across the change would be of neither rate
		_measured_delay = delay
		_bursts_seen = -1
		_real_rate.visible = false
	var hz: float = 1.0 / delay if delay > 0.0 else 0.0
	_burst_rate.number_decimal_places = 2 if hz < 99.995 else 0 # 1000.00 does not fit
	_burst_rate.current_float = hz


func _measure_burst_rate() -> void:
	var count := await FeagiCore.requests.genome.get_burst_count() if FeagiCore.requests != null else -1
	var now := Time.get_ticks_msec()
	var real := (count - _bursts_seen) * 1000.0 / (now - _bursts_seen_msec) if count >= 0 and _bursts_seen >= 0 and count >= _bursts_seen else -1.0
	_bursts_seen = count
	_bursts_seen_msec = now
	_real_rate.visible = is_too_slow(real, 1.0 / FeagiCore.delay_between_bursts if FeagiCore.delay_between_bursts > 0.0 else 0.0)
	_real_rate.text = "(%d real)" % roundi(real)


## [param real] bursts per second, below 0 when unknown. A few bursts more or less in one measurement say nothing.
static func is_too_slow(real: float, wanted: float) -> bool:
	return real >= 0.0 and real < wanted * 0.9 and (wanted - real) * MEASURE_SECONDS >= 3.0


func _on_burst_rate_entered(hz: float) -> void:
	if hz <= 0.0:
		_show_burst_rate(FeagiCore.delay_between_bursts)
		BV.NOTIF.add_notification("The neural step rate has to be above 0 Hz. The old value stays.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	elif FeagiCore.requests != null:
		FeagiCore.requests.genome.update_burst_delay(1.0 / hz)


const SILENT_MSEC: int = 12000 ## BV asks every 5 seconds how FEAGI is

func _show_link() -> void:
	var state: FEAGINetworking.CONNECTION_STATE = FeagiCore.network.connection_state
	var connected: bool = state == FEAGINetworking.CONNECTION_STATE.HEALTHY
	var silent: bool = connected and Time.get_ticks_msec() - APIRequestWorker.last_answer_msec > SILENT_MSEC
	connected = connected and not silent
	_link.tooltip_text = "FEAGI has not answered for a while. BV goes on as soon as it does." if silent else ""
	_link.text = "● No answer" if silent else "● Connected" if connected else ("● Disconnected" if state == FEAGINetworking.CONNECTION_STATE.DISCONNECTED else "● Connecting")
	_link.add_theme_color_override("font_color", UIColors.GOOD if connected else UIColors.WARNING)


static func with_commas(number: int) -> String:
	var digits := str(number)
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out
