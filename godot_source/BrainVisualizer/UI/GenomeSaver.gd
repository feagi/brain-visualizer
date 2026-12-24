extends Node
class_name GenomeSaver
## Saves the brain to a file the user picks. A .genome is the design. A .connectome also has every neuron and what was learned.
## Opens those files too, and asks before changes that are in no file are lost.
## FEAGI may run on another computer, so it sends the contents and BV writes the file.

const EXTENSIONS: PackedStringArray = ["genome", "connectome"]
const TIMEOUT_SECONDS: float = 120.0 ## a large connectome takes FEAGI a while

var path: String = "" ## Where Ctrl+S saves. Empty until the user picked a file for this brain.
var title: String = "" ## What the user calls this brain. It becomes the name of the file.
var unsaved: bool = false ## The brain changed since it was saved, opened or loaded
var use_native_dialog: bool = true
var dialog: FileDialog = null
var _folder: String = "" ## Where a brain that got a new name was saved before
var _extension: String = "genome"
var _busy: bool = false
var _asking: bool = false
var _opening: String = "" ## A file FEAGI is loading. Ctrl+S saves to it once it is there.

signal _dialog_done(chosen: String)


## Returns &"save", &"save_as", &"open", or &"".
static func file_shortcut(keycode: Key, with_command: bool, shift_pressed: bool, alt_pressed: bool) -> StringName:
	if not with_command or alt_pressed:
		return &""
	if keycode == KEY_O and not shift_pressed:
		return &"open"
	if keycode != KEY_S:
		return &""
	return &"save_as" if shift_pressed else &"save"


## [param chosen] with an extension FEAGI can load. Anything else becomes a genome.
static func with_extension(chosen: String) -> String:
	return chosen if chosen.get_extension().to_lower() in EXTENSIONS else chosen + ".genome"


func run(action: StringName) -> void:
	if action == &"open":
		await open()
	else:
		await save(action == &"save_as")


## The name in the top bar.
func shown_title() -> String:
	return title if title != "" else path.get_file().get_basename()


## The next save asks where to put the file, with the new name filled in. The file under the old name stays as it is.
func rename(new_title: String) -> void:
	new_title = new_title.strip_edges().validate_filename()
	if new_title.get_extension().to_lower() in EXTENSIONS:
		new_title = new_title.get_basename()
	if new_title == shown_title() or new_title == "":
		return
	title = new_title
	if path != "":
		_folder = path.get_base_dir()
		_extension = path.get_extension()
		path = ""
	unsaved = true


## Another brain is loaded: it must not be written over the file of the last one.
func forget() -> void:
	path = ""
	title = ""
	_folder = ""
	_extension = "genome"
	unsaved = false
	if is_instance_valid(dialog):
		_close_dialog("")


## A brain is loaded and can be used.
func brain_is_ready() -> void:
	if _opening != "":
		path = _opening
		_opening = ""


## Returns true when the brain is in a file.
func save(ask_where: bool = false) -> bool:
	if _busy or is_instance_valid(dialog):
		return false
	if not FeagiCore.can_interact_with_feagi():
		_tell("There is no brain to save yet.", true)
		return false
	if path != "" and not ask_where:
		return await save_to(path)
	var chosen := await _pick_file(FileDialog.FILE_MODE_SAVE_FILE)
	if chosen == "":
		return false
	var full := with_extension(chosen)
	if full != chosen and FileAccess.file_exists(full): # the dialog asked about another name
		_tell("%s already exists. Save again and pick it to replace it." % full.get_file(), true)
		return false
	return await save_to(full)


## Asks for a file and loads it into FEAGI in place of the brain that runs there.
func open() -> void:
	if _busy or _asking or is_instance_valid(dialog):
		return
	if FeagiCore.requests == null or FeagiCore.requests._check_network_components_ready() != null:
		_tell("BV is not connected to FEAGI.", true)
		return
	var chosen := await _pick_file(FileDialog.FILE_MODE_OPEN_FILE)
	if chosen == "":
		return
	if not (chosen.get_extension().to_lower() in EXTENSIONS):
		_tell("%s is not a .genome or .connectome file." % chosen.get_file(), true)
		return
	if FeagiCore.can_interact_with_feagi():
		var answers: PackedStringArray = ["Cancel", "Open without saving", "Save, then open"] if _would_lose_changes() else ["Cancel", "Open"]
		if _would_lose_changes() and path != "" and chosen.simplify_path().to_lower() == path.simplify_path().to_lower(): # saving first would overwrite what is asked for
			answers = ["Cancel", "Open without saving"]
		var answer := await _ask("Open Brain", "%s replaces the brain that is running in FEAGI now.%s This can't be undone." % [chosen.get_file(), _what_is_unsaved()], answers)
		if answer in ["", "Cancel"] or (answer == "Save, then open" and not await save()):
			return
	await open_from(chosen)


## Returns true when FEAGI took the file. BV reloads by itself when FEAGI reports the new brain.
func open_from(source: String) -> bool:
	if _busy:
		return false
	var contents := FileAccess.get_file_as_bytes(source)
	if contents.is_empty():
		_tell("Could not read %s: %s" % [source.get_file(), error_string(FileAccess.get_open_error()) if FileAccess.get_open_error() != OK else "it is empty."], true)
		return false
	_busy = true
	_opening = source
	_tell("Opening %s..." % source.get_file())
	var addresses: FEAGIHTTPAddressList = FeagiCore.network.http_API.address_list
	var is_connectome := source.get_extension().to_lower() == "connectome"
	var call := APIRequestWorkerDefinition.define_file_upload(addresses.POST_connectome_upload if is_connectome else addresses.POST_genome_uploadFile, source.get_file(), contents)
	call.http_timeout = TIMEOUT_SECONDS
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(call)
	await worker.worker_done
	var output: FeagiRequestOutput = worker.retrieve_output_and_close()
	_busy = false
	if output.success:
		return true
	if not output.has_timed_out: # after a timeout FEAGI may still load it
		_opening = ""
	_tell("Could not open %s: %s" % [source.get_file(), "FEAGI did not answer." if output.has_timed_out else output.decode_response_as_generic_error_code()[1]], true)
	return false


## Asks when closing BV would lose changes. Returns false when BV should stay open.
func may_quit() -> bool:
	if _asking:
		return false
	if not _would_lose_changes() or not FeagiCore.can_interact_with_feagi():
		return true
	var answer := await _ask("Quit", "Save this brain before you quit?%s" % _what_is_unsaved(), ["Cancel", "Don't save", "Save"])
	return answer == "Don't save" or (answer == "Save" and await save())


func _would_lose_changes() -> bool:
	_finish_typing()
	return unsaved or _has_unapplied_changes() or BV.WM.has_open_edits_on_the_way()


func _what_is_unsaved() -> String:
	return (" It has changes that are not in a file." if unsaved else "") + (" Some open windows have changes you have not applied, and saving does not include them." if _has_unapplied_changes() else "")


## Returns the text of the button that was pressed, or "" when the question was closed.
func _ask(title: String, message: String, answers: PackedStringArray) -> String:
	_asking = true
	var pressed := {"answer": ""}
	var buttons: Array[ConfigurablePopupButtonDefinition] = []
	for text in answers:
		buttons.append(ConfigurablePopupDefinition.create_action_button(func() -> void: pressed["answer"] = text, text))
	await BV.WM.spawn_popup(ConfigurablePopupDefinition.new(title, message, buttons)).tree_exited
	_asking = false
	return pressed["answer"]


## Returns "" when the user cancels.
func _pick_file(mode: FileDialog.FileMode) -> String:
	dialog = FileDialog.new()
	dialog.title = "Save Brain" if mode == FileDialog.FILE_MODE_SAVE_FILE else "Open Brain"
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = use_native_dialog
	dialog.filters = PackedStringArray(["*.genome ; Genome: the design", "*.connectome ; Connectome: the design and what it learned"])
	if mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.filters = PackedStringArray(["*.genome, *.connectome ; Brains"])
	if path != "":
		dialog.current_path = path
	elif mode == FileDialog.FILE_MODE_SAVE_FILE:
		dialog.current_file = "%s.%s" % [title if title != "" else "brain", _extension]
		if _folder != "":
			dialog.current_dir = _folder
	dialog.file_selected.connect(_close_dialog)
	dialog.canceled.connect(_close_dialog.bind(""))
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)
	return await _dialog_done


func _close_dialog(chosen: String) -> void:
	dialog.queue_free()
	dialog = null
	_dialog_done.emit(chosen)


## Returns true when the file is written.
func save_to(target: String) -> bool:
	if _busy:
		return false
	_busy = true
	await _finish_typing()
	var was_unsaved := unsaved
	unsaved = false # an edit while FEAGI answers sets it again
	var problem := await _write(target)
	_busy = false
	if problem != "":
		unsaved = unsaved or was_unsaved
		_tell("Could not save %s: %s" % [target.get_file(), problem], true)
		return false
	_tell("Saved %s.%s" % [target.get_file(), " Changes you have not applied in open windows are not in it." if _has_unapplied_changes() else ""])
	return true


## Returns what went wrong, or "". The old file stays until the new one is complete.
func _write(target: String) -> String:
	var addresses: FEAGIHTTPAddressList = FeagiCore.network.http_API.address_list
	var is_connectome := target.get_extension().to_lower() == "connectome"
	var call := APIRequestWorkerDefinition.define_single_GET_call(addresses.GET_connectome_downloadBytes if is_connectome else addresses.GET_genome_download)
	call.http_timeout = TIMEOUT_SECONDS
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(call)
	await worker.worker_done
	var output: FeagiRequestOutput = worker.retrieve_output_and_close()
	if output.has_timed_out:
		return "FEAGI did not answer."
	if not output.success:
		return output.decode_response_as_generic_error_code()[1]
	if output.response_body.is_empty():
		return "FEAGI sent an empty file."
	var part := target + ".part"
	var file := FileAccess.open(part, FileAccess.WRITE)
	if file == null:
		return error_string(FileAccess.get_open_error())
	var stored := file.store_buffer(output.response_body)
	file.close()
	var error := DirAccess.rename_absolute(part, target) if stored else ERR_FILE_CANT_WRITE
	if error != OK:
		DirAccess.remove_absolute(part)
		return error_string(error)
	path = target
	title = ""
	return ""


## A number still being typed counts too.
func _finish_typing() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		focused.release_focus()
	await BV.WM.apply_open_edits()


func _has_unapplied_changes() -> bool:
	for window in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is BaseDraggableWindow and window.has_unsaved_changes():
			return true
	return false


func _tell(message: String, is_error: bool = false) -> void:
	BV.NOTIF.add_notification(message, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR if is_error else NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
