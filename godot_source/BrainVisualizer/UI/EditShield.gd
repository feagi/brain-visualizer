extends CanvasLayer
class_name EditShield
## Up while an undo or redo runs. A change made in between would mix with the one being taken back and could not be undone,
## so clicks and keys wait. The camera, and Ctrl+Z and Ctrl+Y, keep working.

const SAY_AFTER_SEC: float = 0.4 # most are done before anyone could read it

var _label: Label = Label.new()


func _init() -> void:
	name = "EditShield"
	layer = 120
	var panel := PanelContainer.new()
	panel.add_child(_label)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	add_child(panel)


func _ready() -> void:
	(get_child(0) as Control).theme = BV.UI.theming.loaded_theme
	var timer := Timer.new() # goes when the shield goes
	timer.one_shot = true
	timer.autostart = true
	timer.wait_time = SAY_AFTER_SEC
	timer.timeout.connect((get_child(0) as Control).show)
	add_child(timer)


func say(text: String) -> void:
	_label.text = text


func _input(event: InputEvent) -> void:
	if blocks(event):
		get_viewport().set_input_as_handled()


static func blocks(event: InputEvent) -> bool:
	if event is InputEventMouseButton: # a release must arrive, or a drag would never end
		return event.is_pressed() and (event as InputEventMouseButton).button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]
	if event is InputEventKey:
		return event.is_pressed() and GenomeHistory.history_shortcut(event.keycode, event.ctrl_pressed or event.meta_pressed, event.shift_pressed, event.alt_pressed, true, false) == &""
	return false
