extends BaseDraggableWindow
class_name WindowConfigurablePopup

var asks: String = "" ## the whole question
var _message_box: RichTextLabel
var _button_container: HBoxContainer
var _enter_confirms_button_text: String = ""

func _ready() -> void:
	super()
	_message_box = _window_internals.get_node("Message")
	_button_container = _window_internals.get_node("HBoxContainer")

func is_question() -> bool:
	return true


func answer_button() -> Control:
	return _button_container.get_child(-1) if _button_container.get_child_count() > 0 else null


var _shield: Control = null ## Behind the question, over everything else, so that a question is answered before anything else is clicked


func _shield_the_rest() -> void:
	_shield = Control.new()
	_shield.name = "QuestionShield"
	_shield.mouse_filter = Control.MOUSE_FILTER_STOP
	_shield.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_parent().add_child(_shield)
	stay_in_front()
	tree_exiting.connect(_shield.queue_free)


## The window manager calls this when another window came to the front.
func stay_in_front() -> void:
	if _shield != null and get_parent() != null:
		get_parent().move_child(_shield, -1)
		get_parent().move_child(self, -1)


func setup(popup_definition: ConfigurablePopupDefinition) -> void:
	_setup_base_window(popup_definition.window_name)
	_titlebar.title = popup_definition.title
	asks = popup_definition.title + "\n" + popup_definition.message
	_message_box.text = popup_definition.message
	_message_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_apply_message_column_width(String(popup_definition.message))
	_generate_buttons(popup_definition.buttons)
	if popup_definition.buttons.size() == 1:
		(_button_container.get_child(-1) as Button).grab_focus.call_deferred() # Enter closes a message
	custom_minimum_size = popup_definition.minimum_size
	if popup_definition.buttons.size() > 1:
		_shield_the_rest()


func _apply_message_column_width(message: String) -> void:
	var font := _message_box.get_theme_font(&"normal_font")
	var font_size := _message_box.get_theme_font_size(&"normal_font_size")
	if font == null:
		font = ThemeDB.fallback_font
	if font_size <= 0:
		font_size = ThemeDB.fallback_font_size
	var column := ConfigurablePopupDefinition.message_column_width(message, font, font_size)
	if column <= 0.0:
		return
	_message_box.custom_minimum_size.x = column

func _generate_buttons(button_defs: Array[ConfigurablePopupButtonDefinition]) -> void:
	for button_def in button_defs:
		var button: Button = Button.new()
		button.text = button_def.text
		for call in button_def.pressed_callables:
			button.pressed.connect(call)
		button.pressed.connect(close_window)
		_button_container.add_child(button)
		_button_container.theme_type_variation = "Button_big"
		button.custom_minimum_size = BV.UI.theming.get_minimum_size_from_loaded_theme_variant_given_control(button, "Button_big")

func _input(event: InputEvent) -> void:
	super(event)
	if _enter_confirms_button_text == "":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			accept_event()
			_press_button_with_text(_enter_confirms_button_text)

func set_enter_confirms_button(button_text: String) -> void:
	_enter_confirms_button_text = button_text

func focus_button_with_text(button_text: String) -> bool:
	for child in _button_container.get_children():
		var button := child as Button
		if button and button.text == button_text:
			button.grab_focus()
			return true
	return false

func _press_button_with_text(button_text: String) -> bool:
	for child in _button_container.get_children():
		var button := child as Button
		if button and button.text == button_text:
			button.emit_signal("pressed")
			return true
	return false
