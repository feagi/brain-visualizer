extends WindowConfigurablePopup
class_name WindowDownloadBrain
## Asks which kind of file to download. It is a question: it stands over a shield, and is answered before anything else.

const WINDOW_NAME: StringName = &"download_brain"
const KINDS: PackedStringArray = ["genome", "genomeplus", "connectome"] ## In the order of the options

var kind: String = "" ## What was asked for. Empty when the window was closed without downloading.

var _options: Array[CheckBox] = []
var _help_toggle: Button
var _help: Control
var _cancel: Button
var _download: Button


func setup_download(preset: String) -> void:
	_setup_base_window(WINDOW_NAME)
	asks = "Download Brain"
	_button_container = _window_internals.get_node("HBoxContainer")
	_help_toggle = _window_internals.get_node("HelpToggle")
	_help = _window_internals.get_node("Help")
	_cancel = _button_container.get_node("Cancel")
	_download = _button_container.get_node("Download")
	var group := ButtonGroup.new()
	for option_name: String in ["Genome", "GenomePlus", "Connectome"]:
		var option: CheckBox = _window_internals.get_node("%sGroup/%s" % [option_name, option_name])
		option.button_group = group
		_options.append(option)
		var description: Label = _window_internals.get_node("%sGroup/%sText/Label" % [option_name, option_name])
		description.gui_input.connect(_on_description_input.bind(option))
	_select(maxi(KINDS.find(preset), 0))
	for index in _options.size():
		_options[index].pressed.connect(_select.bind(index))
	_help_toggle.toggled.connect(_show_help)
	_cancel.pressed.connect(close_window)
	_download.pressed.connect(_on_download)
	_shield_the_rest()
	_options[KINDS.find(selected_kind())].grab_focus.call_deferred() # arrows and Tab start at the choice


func selected_kind() -> String:
	for index in _options.size():
		if _options[index].button_pressed:
			return KINDS[index]
	return KINDS[0]


func answer_button() -> Control:
	return _download


func _footer() -> Control:
	return _button_container


## Only the chosen option is a stop of the Tab key. The arrows move between the options and choose.
func _select(index: int) -> void:
	for other in _options.size():
		_options[other].set_pressed_no_signal(other == index)
		_options[other].focus_mode = Control.FOCUS_ALL if other == index else Control.FOCUS_CLICK


func _on_description_input(event: InputEvent, option: CheckBox) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_select(_options.find(option))
		option.grab_focus()


func _show_help(shown: bool) -> void:
	_help.visible = shown
	for _frame in 2: # the wrapped text knows its height after the layout
		await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	fit_into(BV.WM.room_for(self))
	var scroll := _window_margin.find_child("WindowInternalsScroll", true, false) as ScrollContainer
	if scroll != null and shown: # in a small window the help opens below what is in view
		await get_tree().process_frame
		if is_instance_valid(scroll):
			scroll.ensure_control_visible(_help)


func _on_download() -> void:
	kind = selected_kind()
	close_window()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed:
		var focused := get_viewport().gui_get_focus_owner()
		var option := _options.find(focused as CheckBox) if focused is CheckBox else -1
		if option >= 0 and key.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			accept_event()
			var next := wrapi(option + (1 if key.keycode in [KEY_DOWN, KEY_RIGHT] else -1), 0, _options.size())
			_select(next)
			_options[next].grab_focus()
			return
		if (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER) and not key.echo and focused != _cancel and focused != _help_toggle:
			accept_event()
			_on_download()
			return
	super(event)
