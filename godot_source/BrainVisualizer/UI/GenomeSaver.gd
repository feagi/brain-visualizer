extends Node
class_name GenomeSaver
## Saves the brain to a file the user picks. A .genome is the design, a .genomeplus also has what was learned,
## and a .connectome every neuron and synapse as well.
## Opens those files too, and asks before changes that are in no file are lost.
## FEAGI may run on another computer, so it sends the contents and BV writes the file.

const EXTENSIONS: PackedStringArray = ["genome", "genomeplus", "connectome"]
const FILE_MARKER: String = "FEAGIGEN" ## How a binary file of FEAGI starts, of all three kinds
const FILE_TYPES: Dictionary = {
	"genome": "*.genome ; Genome: the design",
	"genomeplus": "*.genomeplus ; Genome+: the design, plus what the brain has learned",
	"connectome": "*.connectome ; Connectome: the design and what it learned",
}
const TIMEOUT_SECONDS: float = 120.0 ## a large connectome takes FEAGI a while

var path: String = "" ## The file of this brain. Empty until the user picked one.
var title: String = "" ## What the user calls this brain. It becomes the name of the file.
const OWN_CHANGE_MSEC: int = 10000 ## FEAGI reports a change within this
var _own_change_msec: int = 0
var unsaved: bool = false: ## The brain changed since it was saved, opened or loaded
	set(value):
		var was := unsaved
		unsaved = value
		if value:
			_edits += 1
		_own_change_msec = Time.get_ticks_msec()
		if value and is_inside_tree():
			_copy_later()
		elif was and not value and _lost.is_empty():
			_note_copy({})
var use_native_dialog: bool = true
var dialog: FileDialog = null
var kind_window: WindowDownloadBrain = null ## The question which kind of file
var _folder: String = "" ## Where a brain that got a new name was saved before
var _extension: String = "genome"
var brings_own_views: bool = false ## A file was opened, or a new project: the tabs of the last one mean nothing here
var _busy: bool = false
var _asking: bool = false
const EXAMPLE := {"file": "drive_toward_light.genome", "title": "Drive Toward Light", "guide": "example_drive_toward_light.md"}

var _opening_example: bool = false ## It has no file of its own
const NEW_PROJECT: String = "new_project.genome"
const STARTER_TITLE: String = "The Essential Genome" ## The brain Neurorobotics Studio starts FEAGI with

var _opening_new: bool = false ## An empty project has no file yet
var _fresh: bool = false ## The brain is an empty project from New Project
const COPY_SECONDS: float = 15.0 ## Unsaved work is copied this long after a change, in case FEAGI stops
const MOST_COPY_SECONDS: float = 120.0
const LEARNING_COPY_SECONDS: float = 60.0 ## A brain that learns changes without an edit, so its copy is made again
var _copy_wait: float = COPY_SECONDS
var _copy_learns: bool = false
var _copy_in: String = "" ## The file of that copy
var _copy_timer: Timer = null
var _edits: int = 0
var _opening_session: int = 0 ## The start of FEAGI that was asked to load [member _opening]
var _kept_open: String = "" ## The file of the kept project that is open now
const MOST_KEPT: int = 5 ## Unsaved projects that stay in the File menu
var _copy_time: String = "" ## When the copy was made. Empty when there is none of this brain.
var _brain: Array = [] ## Which start of FEAGI and which of its loaded brains is open now
var _lost: Dictionary = {} ## The project that was open when FEAGI went away
var _reopening: Dictionary = {}
var _asked_for_last_run: bool = false
var _opening: String = "" ## A file FEAGI is loading. It is the file of the brain once it is there.

signal _dialog_done(chosen: String)


## Returns &"save", &"open", &"new", or &"".
static func file_shortcut(keycode: Key, with_command: bool, shift_pressed: bool, alt_pressed: bool) -> StringName:
	if not with_command or alt_pressed:
		return &""
	if keycode == KEY_O and not shift_pressed:
		return &"open"
	if keycode == KEY_N and not shift_pressed:
		return &"new"
	if keycode == KEY_S and not shift_pressed:
		return &"save"
	return &""


## [param chosen] with the ending of [param kind]. A name with the ending of another kind loses that one.
static func with_extension(chosen: String, kind: String = "genome") -> String:
	if chosen.get_extension().to_lower() == kind:
		var name_only := chosen.get_basename()
		if name_only.get_extension().to_lower() in EXTENSIONS: # the file window adds the chosen type behind the old one
			var single := "%s.%s" % [name_only.get_basename(), chosen.get_extension()]
			if not FileAccess.file_exists(single): # nobody was asked about replacing that file
				return single
		return chosen
	while chosen.get_extension().to_lower() in EXTENSIONS:
		chosen = chosen.get_basename()
	return "%s.%s" % [chosen, kind]


## Whether a file of this name holds what the brain has learned.
static func holds_learning(file: String) -> bool:
	return file.get_extension().to_lower() in ["genomeplus", "connectome"]


static func has_marker(contents: PackedByteArray) -> bool:
	return contents.slice(0, FILE_MARKER.length()) == FILE_MARKER.to_ascii_buffer()


## FEAGI refuses a file with a modulator whose trigger area was deleted. Takes such modulators out of the text of a genome.
## The rest of the text stays as it is: writing it again from the parsed data would turn whole numbers into fractions.
static func without_dead_modulators(text: String) -> Dictionary:
	var names: PackedStringArray = []
	if not text.contains("\"driver_cortical_id\""):
		return {"text": text, "names": names}
	var genome: Variant = JSON.parse_string(text)
	if not genome is Dictionary or not genome.get("modulators") is Dictionary:
		return {"text": text, "names": names}
	var areas := "\n".join(PackedStringArray((genome.get("blueprint", {}) as Dictionary).keys()))
	for id: String in genome["modulators"]:
		if areas.contains(str(genome["modulators"][id].get("driver_cortical_id", ""))):
			continue
		names.append(id)
		var quoted := JSON.stringify(id)
		var escaped := RegEx.create_from_string("([\\\\.^$|?*+()\\[\\]{}])").sub(quoted, "\\$1", true)
		var definition := escaped + "\\s*:\\s*\\{[^{}]*\"driver_cortical_id\"[^{}]*\\}"
		text = RegEx.create_from_string(",\\s*" + definition).sub(text, "", true)
		text = RegEx.create_from_string(definition + "\\s*,?").sub(text, "", true)
		for list in RegEx.create_from_string("\"modulators\"\\s*:\\s*\\[[^\\[\\]]*\\]").search_all(text):
			var entries: Variant = JSON.parse_string("{%s}" % list.get_string())["modulators"]
			if entries is Array and id in entries:
				entries.erase(id)
				text = text.replace(list.get_string(), "\"modulators\": " + JSON.stringify(entries))
	return {"text": text, "names": names}


func run(action: StringName) -> void:
	if action == &"open":
		await open()
	elif action == &"new":
		await new_project()
	else:
		await save()


## The name in the top bar.
func shown_title() -> String:
	return title if title != "" else path.get_file().get_basename()


## The next download has the new name filled in. The file under the old name stays as it is.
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
	_kept_open = ""
	_folder = ""
	_extension = "genome"
	_kept_as_genome = false
	unsaved = false
	_copy_time = ""
	if is_instance_valid(kind_window):
		kind_window.close_window()
	if is_instance_valid(dialog):
		_close_dialog("")


## A brain is loaded and can be used.
func brain_is_ready() -> void:
	brings_own_views = _opening != "" and _reopening.is_empty()
	_brain = _loaded_brain()
	_own_change_msec = Time.get_ticks_msec()
	if _opening != "" and _opening_session > 0 and _brain[0] != _opening_session: # FEAGI ended before it had loaded the file
		_opening = ""
		_opening_new = false
		_opening_example = false
		if not _reopening.is_empty():
			_lost = _reopening
			_reopening = {}
	_fresh = _opening_new
	if _opening == "":
		return
	_lost = {}
	if not _reopening.is_empty():
		path = _reopening["path"]
		title = _reopening["title"]
		unsaved = true
		if holds_learning(path) and not holds_learning(str(_reopening.get("kept", ""))):
			if title == "": # the copy has not learned what the file has, so a download does not suggest writing over it
				title = path.get_file().get_basename()
			_folder = path.get_base_dir()
			_extension = path.get_extension()
			path = ""
		_kept_open = str(_reopening.get("kept", ""))
		_reopening = {}
	elif _opening_new:
		pass
	elif _opening_example:
		title = EXAMPLE["title"]
		_show_example_guide.call_deferred()
	else:
		path = _opening
	_opening = ""
	_opening_example = false
	_opening_new = false


func _show_example_guide() -> void:
	BV.WM.spawn_guide_page(EXAMPLE["guide"])
	BV.WM._keep_out_of_view_middle.call_deferred(BV.WM.loaded_windows[WindowGuide.WINDOW_NAME], true)


## FEAGI is gone. Call before [method forget].
func connection_lost() -> void:
	if path != "" or unsaved:
		_lost = {"path": path, "title": title, "unsaved": unsaved, "copied": _copy_time, "copy": _copy_in, "learns": _copy_learns, "brain": _brain}


## What becomes of the work while FEAGI is away. Empty when there is nothing to lose.
func safety_note() -> String:
	var project := _lost if not _lost.is_empty() else {"path": path, "title": title, "unsaved": unsaved, "copied": _copy_time}
	if project["unsaved"]:
		return "\nBV has a copy of your changes from %s." % project["copied"] if project["copied"] != "" else "\nYour last changes are not in a file yet."
	return "\nYour work is saved in %s." % project["path"].get_file() if project["path"] != "" else ""


func _loaded_brain() -> Array:
	return [FeagiCore.feagi_local_cache.feagi_session, FeagiCore.feagi_local_cache.genome_num]


## FEAGI is back. When it still runs the same brain, the project goes on as before. Otherwise BV offers to open it again.
## Returns true when it does, or when the user wants it.
func offer_lost_project() -> bool:
	if not _asked_for_last_run:
		_asked_for_last_run = true
		if _lost.is_empty() and not unsaved:
			_lost = UserLayout.read("unsaved", copy_file().get_file().get_basename(), {})
	while _busy: # a save that FEAGI did not answer
		await get_tree().process_frame
	if _lost.is_empty() or _asking or _opening != "":
		return false
	var lost := _lost
	_lost = {}
	if lost["brain"] == _brain:
		path = lost["path"]
		title = lost["title"]
		unsaved = lost["unsaved"]
		return true
	var name_of_it: String = lost["title"] if lost["title"] != "" else (lost["path"].get_file() if lost["path"] != "" else "Your project")
	var from_copy: bool = lost["unsaved"] and lost["copied"] != "" and _keep_copy(lost)
	var state := "was not saved to a file, and there is no copy of it."
	if from_copy:
		state = "can be opened again as it was at %s." % lost["copied"]
		if lost.get("learns", false) and not holds_learning(str(lost["kept"])):
			state += " What it had learned is not in that copy."
	elif lost["path"] != "":
		state = "can be opened again.%s" % (" Its changes since the last save are lost." if lost["unsaved"] else "")
	var can_open: bool = from_copy or lost["path"] != ""
	var answer := await _ask("Unsaved Project" if from_copy else "FEAGI was restarted", "%s is no longer loaded. It %s" % [name_of_it, state], ["Not now", "Open again"] if can_open else ["OK"])
	if answer != "Open again":
		return false
	if not from_copy:
		return await open_from(lost["path"])
	return await _reopen(lost)


func _reopen(project: Dictionary) -> bool:
	_reopening = project
	if await open_from(str(project["kept"])):
		return true
	if _opening == "":
		_reopening = {}
	return false


## Moves the copy of a project out of the way, so that copies of the next one do not replace it. Returns true when there is one that can be opened.
func _keep_copy(project: Dictionary) -> bool:
	if project.has("kept"): # it was being opened when FEAGI ended again
		return FileAccess.file_exists(str(project["kept"]))
	var number := int(Time.get_unix_time_from_system())
	var file := ""
	var copy := str(project.get("copy", ""))
	if copy == "":
		copy = copy_file()
	while file == "" or FileAccess.file_exists(file):
		file = "%s_kept_%d.%s" % [copy_file().get_basename(), number, copy.get_extension()]
		number += 1
	if not FileAccess.file_exists(copy) or DirAccess.rename_absolute(copy, file) != OK:
		return false
	project["kept"] = file
	project["day"] = Time.get_date_string_from_system()
	var all := kept_projects()
	all.push_front(project)
	while all.size() > MOST_KEPT:
		DirAccess.remove_absolute(all.pop_back()["kept"])
	_write_kept(all)
	_note_copy({})
	return true


func _kept_key() -> String:
	return copy_file().get_file().get_basename() + "_kept"


func _write_kept(projects: Array) -> void:
	UserLayout.write("unsaved", _kept_key(), projects)


## The unsaved projects that can still be opened, the newest first.
func kept_projects() -> Array:
	if FeagiCore.network == null or FeagiCore.network.http_API == null or FeagiCore.network.http_API.address_list == null:
		return []
	var kept: Variant = UserLayout.read("unsaved", _kept_key(), [])
	if kept is Dictionary: # an older BV kept one
		if not kept.is_empty():
			kept["kept"] = copy_file().get_basename() + "_kept.genome"
		kept = [kept]
	return (kept as Array).filter(func(project: Dictionary) -> bool: return FileAccess.file_exists(str(project.get("kept", ""))))


## "mine, 14:05", or with the date when it is not from today.
static func kept_name(project: Dictionary, today: String) -> String:
	var named := str(project.get("title", ""))
	if named == "":
		named = str(project.get("path", "")).get_file().get_basename()
	var day := str(project.get("day", today))
	return "%s, %s%s" % [named if named != "" else "Untitled", "" if day == today else day + " ", project.get("copied", "")]


func open_kept(project: Dictionary) -> void:
	if project.is_empty() or _busy or _asking or is_instance_valid(dialog) or not FeagiCore.can_interact_with_feagi():
		return
	if await _would_lose_changes():
		var answer := await _ask("Open Unsaved Project", "It replaces the brain that is running in FEAGI now.%s This can't be undone." % _what_is_unsaved(), ["Cancel", "Open without saving", "Save, then open"])
		if answer in ["", "Cancel"] or (answer == "Save, then open" and not await save()):
			return
	await _reopen(project)


## The project is in another file now.
func _drop_kept() -> void:
	if _kept_open == "":
		return
	var file := _kept_open
	_kept_open = ""
	_write_kept(kept_projects().filter(func(project: Dictionary) -> bool: return project["kept"] != file))
	DirAccess.remove_absolute(file)


func copy_file() -> String:
	return "user://unsaved_%s.genome" % FeagiCore.network.http_API.address_list.GET_genome_download.md5_text().left(8)


## Written down for the next start of BV, in case this one does not end by itself.
func _note_copy(project: Dictionary) -> void:
	if is_inside_tree() and FeagiCore.network != null and FeagiCore.network.http_API.address_list != null:
		UserLayout.write("unsaved", copy_file().get_file().get_basename(), project)


func _copy_later() -> void:
	if _copy_timer == null:
		_copy_timer = Timer.new()
		_copy_timer.one_shot = true
		_copy_timer.timeout.connect(_copy)
		add_child(_copy_timer)
	if _copy_timer.is_stopped() or _copy_timer.time_left > _copy_wait:
		_copy_timer.start(_copy_wait)


func _copy() -> void:
	if not unsaved or not FeagiCore.can_interact_with_feagi():
		return
	if _busy:
		_copy_timer.start(_copy_wait)
		return
	var began := Time.get_ticks_msec()
	var learns := _can_learn()
	var file := copy_file().get_basename() + ".genomeplus" if learns else copy_file()
	var problem := await _write(file)
	if problem != "" and learns and unsaved: # better without what it learned than none
		file = copy_file()
		problem = await _write(file)
	if problem == "" and unsaved:
		_copy_time = Time.get_time_string_from_system().left(5)
		_copy_in = file
		_copy_learns = learns
		_note_copy({"path": path, "title": title, "unsaved": true, "copied": _copy_time, "copy": file, "learns": learns, "brain": _brain})
		_drop_kept()
	_copy_wait = clampf((Time.get_ticks_msec() - began) * 0.02, COPY_SECONDS, MOST_COPY_SECONDS) # a large brain takes FEAGI a while
	if unsaved and problem != "": # no edit may come to ask for it again
		_copy_timer.start(_copy_wait)
	elif unsaved and learns:
		_copy_timer.start(maxf(_copy_wait, LEARNING_COPY_SECONDS))


## Loads a brain with one empty circuit.
func new_project() -> void:
	if _busy or _asking or is_instance_valid(dialog):
		return
	if FeagiCore.requests == null or FeagiCore.requests.genome._check_network_components_ready() != null:
		_tell("BV is not connected to FEAGI.", true)
		return
	var would_lose := await _would_lose_changes()
	if _asking: # asked twice in a row
		return
	if FeagiCore.can_interact_with_feagi() and (would_lose or not _fresh): # an untouched empty project has nothing to lose
		var answers: PackedStringArray = ["Cancel", "Start without saving", "Save, then start"] if would_lose else ["Cancel", "Start"]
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
	var log_answer: FeagiRequestOutput = await FeagiCore.requests.genome.get_genome_changes(0)
	if log_answer == null or not log_answer.success or not is_untouched_starter(log_answer.decode_response_as_dict()):
		return false
	var agents: FeagiRequestOutput = await FeagiCore.requests.agents.get_agent_capabilities()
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


## Asks which kind of file and where. Returns true when the file is written.
func save() -> bool:
	if _busy or _asking or is_instance_valid(dialog):
		return false
	if not FeagiCore.can_interact_with_feagi():
		_tell("There is no brain to save yet.", true)
		return false
	var kind := await _pick_kind()
	if kind == "":
		return false
	return await _save_as_kind(kind)


func _save_as_kind(kind: String) -> bool:
	var chosen := await _pick_file(FileDialog.FILE_MODE_SAVE_FILE, kind)
	if chosen == "":
		return false
	if OS.get_name() == "Windows" and has_forbidden_sign(chosen.get_file()):
		_tell("Not saved. A file name can't contain any of these: %s" % " ".join(FORBIDDEN_SIGNS), true)
		title = without_forbidden_signs(chosen.get_file().get_basename()) if path == "" else title
		return await _save_as_kind(kind) # the window comes back, with a name that can be used
	var full := with_extension(chosen, kind)
	if full != chosen and FileAccess.file_exists(full): # the dialog asked about another name
		if await _ask("Save Brain", "%s already exists. Replace it?" % full.get_file(), ["Cancel", "Replace"]) != "Replace":
			return false
	return await save_to(full)


## The kind that is selected when the question opens.
func preset_kind() -> String:
	if not unsaved and _is_training_only_here():
		return "genomeplus"
	var last := (path.get_extension() if path != "" else _extension).to_lower()
	return last if last in EXTENSIONS else "genome"


## Returns "" when the user cancels.
func _pick_kind() -> String:
	_asking = true
	kind_window = BV.WM.spawn_download_brain(preset_kind())
	var window := kind_window
	var answered := {"kind": ""}
	window.close_window_requesed_no_arg.connect(func() -> void: answered["kind"] = window.kind)
	await window.tree_exited
	_asking = false
	return answered["kind"]


const FORBIDDEN_SIGNS: PackedStringArray = [":", "*", "?", "\"", "<", ">", "|"]


static func without_forbidden_signs(file_name: String) -> String:
	for sign_ in FORBIDDEN_SIGNS:
		file_name = file_name.replace(sign_, "_")
	return file_name


## Windows would cut the name off at some of them, and write an empty file of that name.
static func has_forbidden_sign(file_name: String) -> bool:
	return Array(FORBIDDEN_SIGNS).any(func(sign_: String) -> bool: return file_name.contains(sign_))


## Asks for a file and loads it into FEAGI in place of the brain that runs there.
func open() -> void:
	if _busy or _asking or is_instance_valid(dialog):
		return
	if FeagiCore.requests == null or FeagiCore.requests.genome._check_network_components_ready() != null:
		_tell("BV is not connected to FEAGI.", true)
		return
	var chosen := await _pick_file(FileDialog.FILE_MODE_OPEN_FILE)
	if chosen == "":
		return
	if not (chosen.get_extension().to_lower() in EXTENSIONS):
		_tell("%s is not a .genome, .genomeplus or .connectome file." % chosen.get_file(), true)
		return
	var would_lose := await _would_lose_changes()
	if FeagiCore.can_interact_with_feagi() and (would_lose or not _fresh):
		var answers: PackedStringArray = ["Cancel", "Open without saving", "Save, then open"] if would_lose else ["Cancel", "Open"]
		if would_lose and path != "" and chosen.simplify_path().to_lower() == path.simplify_path().to_lower(): # saving first would overwrite what is asked for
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
	var would_lose := await _would_lose_changes()
	if would_lose or not _fresh:
		var answers: PackedStringArray = ["Cancel", "Open without saving", "Save, then open"] if would_lose else ["Cancel", "Open"]
		var answer := await _ask("Open Example", "The example replaces the brain that is running in FEAGI now.%s This can't be undone." % _what_is_unsaved(), answers)
		if answer in ["", "Cancel"] or (answer == "Save, then open" and not await save()):
			return
	_opening_example = true
	if not await open_from(FeagiProcessManager.genome_file(EXAMPLE["file"])) and _opening == "":
		_opening_example = false


static func is_genome(text: String) -> bool:
	var parser := JSON.new() # says nothing when the text is cut off
	if parser.parse(text) != OK or not parser.data is Dictionary:
		return false
	var blueprint: Variant = parser.data.get("blueprint")
	return blueprint is Dictionary and not blueprint.is_empty()


static func upload_address(source: String, contents: PackedByteArray, addresses: FEAGIHTTPAddressList) -> StringName:
	if source.get_extension().to_lower() == "connectome" and not has_marker(contents):
		return addresses.POST_connectome_upload
	return addresses.POST_genome_uploadFile


static func download_address(target: String, addresses: FEAGIHTTPAddressList) -> StringName:
	match target.get_extension().to_lower():
		"genomeplus":
			return addresses.GET_genome_downloadGenomePlus
		"connectome":
			return addresses.GET_genome_downloadConnectome
	return addresses.GET_genome_download


## Returns true when FEAGI took the file. BV reloads by itself when FEAGI reports the new brain.
func open_from(source: String) -> bool:
	if _busy:
		_tell("BV is still saving or opening another file. Try %s again when it is done." % source.get_file(), true)
		return false
	var contents := FileAccess.get_file_as_bytes(source)
	if contents.is_empty():
		_tell("Could not read %s: %s" % [source.get_file(), error_string(FileAccess.get_open_error()) if FileAccess.get_open_error() != OK else "it is empty."], true)
		return false
	var extension := source.get_extension().to_lower()
	var binary := has_marker(contents) # FEAGI checks such a file itself, before it touches the running brain
	if not binary:
		if extension == "connectome" and contents.slice(0, 5).get_string_from_ascii() != "FEAGI":
			_tell("%s is %s." % [source.get_file(), "a genome with the wrong ending. Rename it to .genome to open it" if is_genome(contents.get_string_from_utf8()) else "not a connectome"], true)
			return false
		if extension == "genomeplus" and is_genome(contents.get_string_from_utf8()):
			_tell("%s is a genome with the wrong ending. Rename it to .genome to open it." % source.get_file(), true)
			return false
		if extension == "genomeplus" or (extension != "connectome" and not is_genome(contents.get_string_from_utf8())):
			_tell("%s is not a genome." % source.get_file(), true) # FEAGI would first drop the running brain and every robot
			return false
		if extension != "connectome":
			var repaired := without_dead_modulators(contents.get_string_from_utf8())
			if not repaired["names"].is_empty():
				contents = (repaired["text"] as String).to_utf8_buffer()
				_tell("Removed %s: the trigger area is not in the file, and FEAGI can't open it like that." % ", ".join(repaired["names"]))
	SavedViews.remember(path)
	_busy = true
	_opening = source
	_opening_session = FeagiCore.feagi_local_cache.feagi_session
	_tell("Opening %s..." % opening_name())
	var addresses: FEAGIHTTPAddressList = FeagiCore.network.http_API.address_list
	var call := APIRequestWorkerDefinition.define_file_upload(upload_address(source, contents, addresses), source.get_file(), contents)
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


func is_opening() -> bool:
	return _busy and _opening != ""


func opening_name() -> String:
	return kept_name(_reopening, Time.get_date_string_from_system()) if not _reopening.is_empty() else _opening.get_file()


## Asks when closing BV would lose changes. Returns false when BV should stay open.
func may_quit() -> bool:
	if _asking:
		return false
	SavedViews.remember(path)
	if not (await _would_lose_changes()) or not FeagiCore.can_interact_with_feagi():
		return true
	var answer := await _ask("Quit", "Save this brain before you quit?%s" % _what_is_unsaved(), ["Cancel", "Don't save", "Save"])
	if answer == "Don't save":
		_note_copy({})
	return answer == "Don't save" or (answer == "Save" and await save())


## Waits for what was typed last, so that the question can say what is not saved.
func _would_lose_changes() -> bool:
	await _finish_typing()
	return unsaved or _has_unapplied_changes() or BV.WM.has_open_edits_on_the_way() or _is_training_only_here()


func _what_is_unsaved() -> String:
	var named := title if title != "" else path.get_file() if path != "" else "The running brain"
	return (" %s has changes that are not in a file." % named if unsaved else "") + (" What it has learned is only kept in a Genome+ or connectome (File > Download)." if _can_learn() else "") + (" Some open windows have changes you have not applied, and saving does not include them." if _has_unapplied_changes() else "")


## Returns the text of the button that was pressed, or "" when the question was closed.
func _ask(title: String, message: String, answers: PackedStringArray) -> String:
	_asking = true
	var pressed := {"answer": ""}
	var buttons: Array[ConfigurablePopupButtonDefinition] = []
	for text in answers:
		buttons.append(ConfigurablePopupDefinition.create_action_button(func() -> void: pressed["answer"] = text, text))
	var question: WindowConfigurablePopup = BV.WM.spawn_popup(ConfigurablePopupDefinition.new(title, message, buttons))
	if not answers[-1].contains("without saving") and answers[-1] != "Replace": # Enter loses nothing that is not in a file
		question.set_enter_confirms_button(answers[-1])
	await question.tree_exited
	_asking = false
	return pressed["answer"]


## Returns "" when the user cancels.
func _pick_file(mode: FileDialog.FileMode, kind: String = "") -> String:
	dialog = FileDialog.new()
	dialog.title = "Save Brain" if mode == FileDialog.FILE_MODE_SAVE_FILE else "Open Brain"
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = use_native_dialog
	if mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.filters = PackedStringArray(["*.genome, *.genomeplus, *.connectome ; Brains"])
	else:
		dialog.filters = PackedStringArray([FILE_TYPES[kind]])
	if path == "" and not OS.has_feature("web"): # else it starts in BV's own folder
		dialog.current_dir = first_folder(UserLayout.read("files", "folder", ""))
	if path != "" and mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.current_dir = path.get_base_dir() # with the name already in File, a typed path would land behind it
	elif path != "":
		dialog.current_path = "%s.%s" % [path.get_basename(), kind]
	elif mode == FileDialog.FILE_MODE_SAVE_FILE:
		dialog.current_file = "%s.%s" % [title if title != "" else "brain", kind]
		if _folder != "":
			dialog.current_dir = _folder
	dialog.file_selected.connect(_close_dialog)
	dialog.canceled.connect(_close_dialog.bind(""))
	add_child(dialog)
	var view := Rect2i(BV.WM.opening_room().grow(-16.0))
	if get_viewport().gui_embed_subwindows and not use_native_dialog and view.has_area(): # over the view, like every window
		var room := view.size.min(Vector2i(960, 640))
		dialog.popup(Rect2i(view.position + (view.size - room) / 2, room))
	else:
		dialog.popup_centered_ratio(0.6)
	if mode == FileDialog.FILE_MODE_OPEN_FILE:
		_type_a_path.bind(dialog).call_deferred()
	return await _dialog_done


## The folder used last, or Documents. Godot says that a folder named "" exists, and opens BV's own folder for it.
static func first_folder(last: String) -> String:
	return last if last != "" and DirAccess.dir_exists_absolute(last) else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)


## A path can be typed at once, and a file that is not there is not met with silence.
func _type_a_path(window: FileDialog) -> void:
	await get_tree().process_frame # the window first gives the keys to its list
	if not is_instance_valid(window):
		return
	var line := window.get_line_edit()
	line.keep_editing_on_text_submit = true
	line.grab_focus()
	line.select_all() # the name of the first file is in it
	var say_if_missing := func(_typed: String = "") -> void:
		var typed := line.text.strip_edges()
		var full := typed if typed.is_absolute_path() else window.current_dir.path_join(typed)
		if typed != "" and not FileAccess.file_exists(full) and not DirAccess.dir_exists_absolute(full):
			_tell("There is no file named %s in that folder." % typed.get_file(), true)
			(func() -> void: # the window puts its own choice back
				if is_instance_valid(line):
					line.text = typed
					line.grab_focus()
					line.select_all()).call_deferred()
	line.text_submitted.connect(say_if_missing)
	window.get_ok_button().pressed.connect(say_if_missing)


func _close_dialog(chosen: String) -> void:
	if chosen != "" and not OS.has_feature("web"):
		UserLayout.write("files", "folder", chosen.get_base_dir())
	dialog.queue_free()
	dialog = null
	_dialog_done.emit(chosen)


var _told_about_learning: bool = false ## Once is enough
var _kept_as_genome: bool = false ## The user saved this brain without its training, so BV does not ask about that again


## Whether any connection between areas changes its weights while the brain runs.
func _has_learning() -> bool:
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		for connection: InterCorticalMappingSet in area.efferent_mappings.values() + area.recursive_mappings.values():
			if connection.mappings.any(func(rule: SingleMappingDefinition) -> bool: return rule.is_plastic):
				return true
	return false


## Whether the running brain may have learned something that no genome holds.
func _can_learn() -> bool:
	return _has_learning() or FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values().any(
		func(area: AbstractCorticalArea) -> bool: return area is MemoryCorticalArea)


## What the brain learned is in no file that BV knows of.
func _is_training_only_here() -> bool:
	return not _kept_as_genome and not holds_learning(path) and FeagiCore.can_interact_with_feagi() and _can_learn()


## Returns true when the file is written.
func save_to(target: String) -> bool:
	if _busy:
		return false
	_busy = true
	var brain := FeagiCore.loaded_signature()
	await _finish_typing()
	var edits := _edits
	var problem := await _write(target, brain)
	_busy = false
	if problem != "":
		_tell("Could not save %s: %s" % [target.get_file(), problem], true)
		return false
	path = target
	title = ""
	if _edits == edits: # else the brain was edited while FEAGI answered
		unsaved = false
	_drop_kept()
	SavedViews.remember(path)
	var note := " Changes you have not applied in open windows are not in it." if _has_unapplied_changes() else ""
	if BV.UI.undo.any_transform_manipulation_active():
		note += " The move you have not finished is not in it."
	_kept_as_genome = target.get_extension().to_lower() == "genome"
	if _kept_as_genome and not _told_about_learning and _has_learning():
		_told_about_learning = true
		note += " Learned weights are not in a genome. To keep them, save a Genome+ or connectome with File > Download."
	_tell("Saved %s.%s" % [target.get_file(), note])
	return true


## Returns what went wrong, or "". The old file stays until the new one is complete. After a restart FEAGI answers with
## whatever it runs then, so the file is only replaced while FEAGI still has [param brain].
func _write(target: String, brain: Array = FeagiCore.loaded_signature()) -> String:
	var addresses: FEAGIHTTPAddressList = FeagiCore.network.http_API.address_list
	var call := APIRequestWorkerDefinition.define_single_GET_call(download_address(target, addresses))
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
	if is_other_brain(brain, await FeagiCore.running_signature()): # asked after the answer, so the answer is from this brain too
		return "FEAGI was restarted or another brain was opened. The file was not changed."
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


## An unknown number (0) proves nothing, and must not keep anyone from saving.
static func is_other_brain(loaded: Array, running: Array) -> bool:
	return running.is_empty() or (loaded.all(func(number: int) -> bool: return number > 0) and running != loaded)


## A number still being typed counts too.
func _finish_typing() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		focused.release_focus()
		await get_tree().process_frame # the field hands over its value late
	await BV.WM.apply_open_edits()


func _has_unapplied_changes() -> bool:
	for window in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is BaseDraggableWindow and window.has_unsaved_changes():
			return true
	return false


func _tell(message: String, is_error: bool = false) -> void:
	BV.NOTIF.add_notification(message, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR if is_error else NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
