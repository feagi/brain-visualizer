extends Node
class_name GenomeSaver
## Saves the brain to a file the user picks. A .genome is the design. A .connectome also has every neuron and what was learned.
## Opens those files too, and asks before changes that are in no file are lost.
## FEAGI may run on another computer, so it sends the contents and BV writes the file.

const EXTENSIONS: PackedStringArray = ["genome", "connectome"]
const TIMEOUT_SECONDS: float = 120.0 ## a large connectome takes FEAGI a while

var path: String = "" ## Where Ctrl+S saves. Empty until the user picked a file for this brain.
var title: String = "" ## What the user calls this brain. It becomes the name of the file.
const OWN_CHANGE_MSEC: int = 10000 ## FEAGI reports a change within this
var _own_change_msec: int = 0
var unsaved: bool = false: ## The brain changed since it was saved, opened or loaded
	set(value):
		unsaved = value
		_own_change_msec = Time.get_ticks_msec()
		if value and is_inside_tree():
			_copy_later()
var use_native_dialog: bool = true
var dialog: FileDialog = null
var _folder: String = "" ## Where a brain that got a new name was saved before
var _extension: String = "genome"
var _busy: bool = false
var _asking: bool = false
const EXAMPLE := {"file": "drive_toward_light.genome", "title": "Drive Toward Light", "guide": "example_drive_toward_light.md"}

var _opening_example: bool = false ## It has no file of its own: Ctrl+S asks where to put it
const NEW_PROJECT: String = "new_project.genome"
const STARTER_TITLE: String = "The Essential Genome" ## The brain Neurorobotics Studio starts FEAGI with

var _opening_new: bool = false ## An empty project has no file yet
const COPY_SECONDS: float = 15.0 ## Unsaved work is copied this long after a change, in case FEAGI stops
var _copy_timer: Timer = null
var _copy_time: String = "" ## When the copy was made. Empty when there is none of this brain.
var _brain: Array = [] ## Which start of FEAGI and which of its loaded brains is open now
var _lost: Dictionary = {} ## The project that was open when FEAGI went away
var _reopening: Dictionary = {}
var _opening: String = "" ## A file FEAGI is loading. Ctrl+S saves to it once it is there.

signal _dialog_done(chosen: String)


## Returns &"save", &"save_as", &"open", &"new", or &"".
static func file_shortcut(keycode: Key, with_command: bool, shift_pressed: bool, alt_pressed: bool) -> StringName:
	if not with_command or alt_pressed:
		return &""
	if keycode == KEY_O and not shift_pressed:
		return &"open"
	if keycode == KEY_N and not shift_pressed:
		return &"new"
	if keycode != KEY_S:
		return &""
	return &"save_as" if shift_pressed else &"save"


## [param chosen] with an extension FEAGI can load. Anything else becomes a genome.
static func with_extension(chosen: String) -> String:
	if chosen.get_extension().to_lower() not in EXTENSIONS:
		return chosen + ".genome"
	var name_only := chosen.get_basename()
	if name_only.get_extension().to_lower() in EXTENSIONS: # the file window adds the chosen type behind the old one
		var single := "%s.%s" % [name_only.get_basename(), chosen.get_extension()]
		if not FileAccess.file_exists(single): # nobody was asked about replacing that file
			return single
	return chosen


func run(action: StringName) -> void:
	if action == &"open":
		await open()
	elif action == &"new":
		await new_project()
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
	_copy_time = ""
	if is_instance_valid(dialog):
		_close_dialog("")


## A brain is loaded and can be used.
func brain_is_ready() -> void:
	_brain = _loaded_brain()
	_own_change_msec = Time.get_ticks_msec()
	if _opening == "":
		return
	_lost = {}
	if not _reopening.is_empty():
		path = _reopening["path"]
		title = _reopening["title"]
		unsaved = true
		_reopening = {}
	elif _opening_new:
		pass
	elif _opening_example:
		title = EXAMPLE["title"]
		BV.WM.spawn_guide_page.call_deferred(EXAMPLE["guide"])
	else:
		path = _opening
	_opening = ""
	_opening_example = false
	_opening_new = false


## FEAGI is gone. Call before [method forget].
func connection_lost() -> void:
	if path != "" or unsaved:
		_lost = {"path": path, "title": title, "unsaved": unsaved, "copied": _copy_time, "brain": _brain}


func _loaded_brain() -> Array:
	return [FeagiCore.feagi_local_cache.feagi_session, FeagiCore.feagi_local_cache.genome_num]


## FEAGI is back. When it still runs the same brain, the project goes on as before. Otherwise BV offers to open it again.
## Returns true when it does, or when the user wants it.
func offer_lost_project() -> bool:
	if _lost.is_empty() or _asking or _busy or _opening != "":
		return false
	var lost := _lost
	_lost = {}
	if lost["brain"] == _brain:
		path = lost["path"]
		title = lost["title"]
		unsaved = lost["unsaved"]
		return true
	var name_of_it: String = lost["title"] if lost["title"] != "" else (lost["path"].get_file() if lost["path"] != "" else "Your project")
	var from_copy: bool = lost["unsaved"] and lost["copied"] != "" and FileAccess.file_exists(copy_file())
	var state := "was not saved to a file, and there is no copy of it."
	if from_copy:
		state = "can be opened again as it was at %s." % lost["copied"]
	elif lost["path"] != "":
		state = "can be opened again.%s" % (" Its changes since the last save are lost." if lost["unsaved"] else "")
	var can_open: bool = from_copy or lost["path"] != ""
	var answer := await _ask("FEAGI was restarted", "%s is no longer loaded. It %s" % [name_of_it, state], ["Not now", "Open again"] if can_open else ["OK"])
	if answer != "Open again":
		return false
	if not from_copy:
		return await open_from(lost["path"])
	_reopening = lost
	if await open_from(copy_file()):
		return true
	if _opening == "":
		_reopening = {}
	return false


func copy_file() -> String:
	return "user://unsaved_%s.genome" % FeagiCore.network.http_API.address_list.GET_genome_download.md5_text().left(8)


func _copy_later() -> void:
	if _copy_timer == null:
		_copy_timer = Timer.new()
		_copy_timer.one_shot = true
		_copy_timer.wait_time = COPY_SECONDS
		_copy_timer.timeout.connect(_copy)
		add_child(_copy_timer)
	if _copy_timer.is_stopped():
		_copy_timer.start()


func _copy() -> void:
	if not unsaved or not FeagiCore.can_interact_with_feagi():
		return
	if _busy:
		_copy_timer.start()
		return
	var began := Time.get_ticks_msec()
	if await _write(copy_file()) == "" and unsaved:
		_copy_time = Time.get_time_string_from_system().left(5)
	_copy_timer.wait_time = maxf(COPY_SECONDS, (Time.get_ticks_msec() - began) * 0.02) # a large brain takes FEAGI a while


## Loads a brain with one empty circuit.
func new_project() -> void:
	if _busy or _asking or is_instance_valid(dialog):
		return
	if FeagiCore.requests == null or FeagiCore.requests._check_network_components_ready() != null:
		_tell("BV is not connected to FEAGI.", true)
		return
	if FeagiCore.can_interact_with_feagi():
		var answers: PackedStringArray = ["Cancel", "Start without saving", "Save, then start"] if _would_lose_changes() else ["Cancel", "Start"]
		var answer := await _ask("New Project", "An empty project replaces the brain that is running in FEAGI now.%s This can't be undone." % _what_is_unsaved(), answers)
		if answer in ["", "Cancel"] or (answer == "Save, then start" and not await save()):
			return
	await _open_new_project()


func _open_new_project() -> bool:
	_opening_new = true
	var taken := await open_from(FeagiProcessManager.genome_file(NEW_PROJECT))
	if not taken and _opening == "":
		_opening_new = false
	return taken


## Studio starts FEAGI with a robot demo. While nobody has touched that, BV starts with an empty project instead.
## Returns true when FEAGI took the empty project.
func replace_untouched_starter() -> bool:
	var log_answer: FeagiRequestOutput = await FeagiCore.requests.get_genome_changes(0)
	if log_answer == null or not log_answer.success or not is_untouched_starter(log_answer.decode_response_as_dict()):
		return false
	var agents: FeagiRequestOutput = await FeagiCore.requests.get_agent_capabilities()
	if agents == null or not agents.success:
		return false
	if not only_viewers_connected(JSON.parse_string(agents.decode_response_as_string())) or _busy or unsaved:
		return false
	return await _open_new_project()


## FEAGI logs every change, from any program. An untouched starter has one entry: that it was loaded.
static func is_untouched_starter(log: Dictionary) -> bool:
	var changes: Variant = log.get("changes")
	if not changes is Array or changes.size() != 1 or int(log.get("latest_sequence", 0)) != 1 or not changes[0] is Dictionary:
		return false
	var operation: Variant = changes[0].get("operation")
	return operation is Dictionary and operation.get("kind") == "genome_loaded" and operation.get("genome_title") == STARTER_TITLE


const VIEWER_CAPABILITIES: Array[String] = ["receive_neuron_visualizations", "visualization"]

## A robot may be using the brain. BV itself is in FEAGI's list too, and stays there for a while after it was closed.
static func only_viewers_connected(agents: Variant) -> bool:
	if not agents is Dictionary:
		return false
	for agent: Variant in agents.values():
		var able: Variant = agent.get("capabilities") if agent is Dictionary else null
		if not able is Dictionary or able.is_empty() or able.keys().any(func(key: Variant) -> bool: return str(key) not in VIEWER_CAPABILITIES):
			return false
	return true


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


## A robot, a camera or an assistant changed the brain. A change made here is counted when it is made, and may be saved by now.
func _on_brain_differs() -> void:
	if not unsaved and not _busy and Time.get_ticks_msec() - _own_change_msec > OWN_CHANGE_MSEC:
		unsaved = true


## Loads the example that comes with BV, and opens the page that explains it.
func open_example() -> void:
	if _busy or _asking or is_instance_valid(dialog) or not FeagiCore.can_interact_with_feagi():
		return
	if _would_lose_changes():
		var answer := await _ask("Open Example", "The example replaces the brain that is running in FEAGI now.%s This can't be undone." % _what_is_unsaved(), ["Cancel", "Open without saving", "Save, then open"])
		if answer in ["", "Cancel"] or (answer == "Save, then open" and not await save()):
			return
	_opening_example = true
	if not await open_from(FeagiProcessManager.genome_file(EXAMPLE["file"])) and _opening == "":
		_opening_example = false


## Returns true when FEAGI took the file. BV reloads by itself when FEAGI reports the new brain.
func open_from(source: String) -> bool:
	if _busy:
		return false
	var contents := FileAccess.get_file_as_bytes(source)
	if contents.is_empty():
		_tell("Could not read %s: %s" % [source.get_file(), error_string(FileAccess.get_open_error()) if FileAccess.get_open_error() != OK else "it is empty."], true)
		return false
	if source.get_extension().to_lower() != "connectome" and not contents.get_string_from_utf8().contains("\"blueprint\""):
		_tell("%s is not a genome." % source.get_file(), true) # FEAGI would first drop the running brain and every robot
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
	if path == "" and not OS.has_feature("web"): # else it starts in BV's own folder
		dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if path != "" and mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.current_dir = path.get_base_dir() # with the name already in File, a typed path would land behind it
	elif path != "":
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
	path = target
	title = ""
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
