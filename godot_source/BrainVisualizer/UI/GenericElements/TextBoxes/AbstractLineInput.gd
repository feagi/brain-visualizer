extends LineEdit
class_name AbstractLineInput
## Base Abstract class for other specific types of user inputs (floats, ints, etc)

signal user_update_accepted() ## text update form user accepted
signal user_interacted()

@export var prefix: String = "" ## What to add before the value
@export var suffix: String = "" ## What to add after the value
@export var string_representing_invalid: String = "*"
@export var confirm_when_focus_lost: bool = true ## If thew user clicks off the line edit, should we take that as an enter attempt?

var previous_text: String
## True while applying prefix/suffix or programmatic text so cache refresh does not mark Apply dirty.
var _suppress_user_interacted: bool = false
## True once the user typed since the last confirm. Only clicking through a field is not an edit.
var _typed_since_confirm: bool = false
var _double_clicked: bool = false
var _just_entered: bool = false

func _ready():
	previous_text = text
	focus_entered.connect(_on_focus_enter)
	text_submitted.connect(_on_exiting_typing_mode)
	text_changed.connect(_on_text_changed_maybe_user)
	if confirm_when_focus_lost:
		focus_exited.connect(_on_focus_lost)


## Apply-button dirty signal: user typing only. Programmatic writes set [_suppress_user_interacted].
func _on_text_changed_maybe_user(_irrelevant: String) -> void:
	if _suppress_user_interacted:
		return
	_typed_since_confirm = true
	_just_entered = false
	user_interacted.emit()
	

func set_text_as_invalid() -> void:
	previous_text = string_representing_invalid
	_suppress_user_interacted = true
	text = string_representing_invalid
	_suppress_user_interacted = false

func set_value_from_text(input: String) -> void:
	_accept_text_change(_set_input_text_valid(input))

## Formats the input to something acceptable for the use, or returns an empty string if this isn't possible
func _set_input_text_valid(_input_text: String) -> String:
	# OVERRIDE with specific function here
	return ""

func _proxy_emit_confirmed_value(value_as_string: String) -> void:
	# OVERRIDE with specific signal to emit here
	pass

func _get_current_text() -> String:
	var body: String = text
	if suffix != "" and body.ends_with(suffix):
		body = body.substr(0, body.length() - suffix.length())
	if prefix != "" and body.begins_with(prefix):
		body = body.substr(prefix.length())
	return body

func _enter_typing_mode() -> void:
	_suppress_user_interacted = true
	text = _get_current_text()
	_suppress_user_interacted = false

func _accept_text_change(new_text: String) -> void:
	previous_text = new_text
	_suppress_user_interacted = true
	text = prefix + new_text + suffix
	_suppress_user_interacted = false

func _reject_text_change(replacing_text: String = previous_text) -> void:
	_suppress_user_interacted = true
	text = prefix + replacing_text + suffix
	_suppress_user_interacted = false

## The first click selects the whole number, the next one puts the caret in it. So does a double click, which would pick only
## one word: a number with a point or a minus sign has several.
func _select_all_on_double_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_double_clicked = event.double_click
		elif _double_clicked or (_just_entered and not has_selection()): # LineEdit sets its caret on release too
			_just_entered = false
			select_all.call_deferred()


## Puts back the value from before the typing. False when nothing was typed.
func cancel_typing() -> bool:
	if not _typed_since_confirm:
		return false
	_typed_since_confirm = false
	_reject_text_change()
	return true

func _on_focus_enter() -> void:
	_just_entered = true
	_enter_typing_mode()

func _on_focus_lost() -> void:
	if _typed_since_confirm:
		_on_exiting_typing_mode()
		return
	# Nothing typed: only put the prefix and suffix back.
	var shown: String = _set_input_text_valid(_get_current_text())
	if shown != "":
		_accept_text_change(shown)
	else:
		_reject_text_change()

## A number that is not allowed is replaced. Without a word it would look like it was accepted.
func _explain_change(typed: String, used: String) -> void:
	var bv: Node = get_node_or_null(^"/root/BV") if is_inside_tree() else null # by path: unit tests run without autoloads
	if typed == "" or typed == string_representing_invalid or bv == null or bv.NOTIF == null:
		return
	var note: String = _note_for(typed, used)
	if note != "":
		bv.NOTIF.add_notification(note)


## Overridden by number fields. Empty when [param typed] was taken as it is.
func _note_for(_typed: String, _used: String) -> String:
	return ""


func _on_exiting_typing_mode(_irrelevant = null) -> void:
	var typed: String = _get_current_text().strip_edges() if _typed_since_confirm else ""
	_typed_since_confirm = false
	var user_text: String = _set_input_text_valid(_get_current_text())
	_explain_change(typed, user_text)
	if user_text != "":
		_accept_text_change(user_text)
		user_update_accepted.emit()
		_proxy_emit_confirmed_value(user_text)
	else:
		_reject_text_change()
	
