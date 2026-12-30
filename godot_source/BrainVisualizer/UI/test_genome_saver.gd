extends SceneTree
## Shortcuts and file names for saving. Does not call FEAGI.
## Run: godot --headless -s res://BrainVisualizer/UI/test_genome_saver.gd


func _initialize() -> void:
	await process_frame # GenomeSaver uses the autoloads
	var saver: GDScript = load("res://BrainVisualizer/UI/GenomeSaver.gd")
	var ok: bool = saver.file_shortcut(KEY_S, true, false, false) == &"save" \
		and saver.file_shortcut(KEY_S, true, true, false) == &"" \
		and saver.file_shortcut(KEY_S, false, false, false) == &"" \
		and saver.file_shortcut(KEY_S, true, false, true) == &"" \
		and saver.file_shortcut(KEY_F, true, false, false) == &""
	ok = ok and saver.with_extension("C:/a/b.genome") == "C:/a/b.genome" \
		and saver.with_extension("C:/a/b.CONNECTOME", "connectome") == "C:/a/b.CONNECTOME" \
		and saver.with_extension("C:/a/v1.2") == "C:/a/v1.2.genome" \
		and saver.with_extension("C:/a/b", "genomeplus") == "C:/a/b.genomeplus" \
		and saver.with_extension("C:/a/b", "connectome") == "C:/a/b.connectome" \
		and saver.with_extension("C:/a/b.genome", "genomeplus") == "C:/a/b.genomeplus" \
		and saver.with_extension("C:/a/new.connectome.genome", "genome") == "C:/a/new.genome" \
		and saver.with_extension("C:/a/old.connectome.genomeplus", "genomeplus") == "C:/a/old.genomeplus"
	var addresses := FEAGIHTTPAddressList.new("http://x")
	var marked := "FEAGIGEN\u0001".to_utf8_buffer()
	ok = ok and saver.download_address("a.genome", addresses).ends_with("/v1/genome/download") \
		and saver.download_address("a.genomeplus", addresses).ends_with("/v1/genome/download_genome_plus") \
		and saver.download_address("a.CONNECTOME", addresses).ends_with("/v1/genome/download_connectome")
	ok = ok and saver.has_marker(marked) and not saver.has_marker("FEAGI".to_utf8_buffer()) and not saver.has_marker("{}".to_utf8_buffer())
	for extension: String in ["genome", "genomeplus", "connectome"]:
		ok = ok and saver.upload_address("a." + extension, marked, addresses).ends_with("/v1/genome/upload/file")
	ok = ok and saver.upload_address("a.connectome", "FEAGI old".to_utf8_buffer(), addresses).ends_with("/v1/connectome/upload")
	ok = ok and saver.holds_learning("a.genomeplus") and saver.holds_learning("a.Connectome") and not saver.holds_learning("a.genome") and not saver.holds_learning("")
	var chooser: Node = saver.new()
	for preset: Array in [["", "genome"], ["C:/a/b.genomeplus", "genomeplus"], ["C:/a/b.connectome", "connectome"], ["C:/a/b.genome", "genome"]]:
		chooser.path = preset[0]
		ok = ok and chooser.preset_kind() == preset[1]
	chooser.free()
	ok = ok and saver.kept_name({"title": "mine", "copied": "14:05", "day": "2026-12-27"}, "2026-12-27") == "mine, 14:05" \
		and saver.kept_name({"path": "C:/a/rover.genome", "copied": "14:05", "day": "2026-12-26"}, "2026-12-27") == "rover, 2026-12-26 14:05" \
		and saver.kept_name({"copied": "9:00"}, "2026-12-27") == "Untitled, 9:00"
	ok = ok and saver.file_shortcut(KEY_N, true, false, false) == &"new" and saver.file_shortcut(KEY_N, false, false, false) == &""
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	ok = ok and saver.first_folder("") == documents and saver.first_folder("/no/such/folder") == documents \
		and saver.first_folder(OS.get_user_data_dir()) == OS.get_user_data_dir()
	var loaded := {"operation": {"kind": "genome_loaded", "genome_title": "The Essential Genome"}}
	ok = ok and saver.is_untouched_starter({"changes": [loaded], "latest_sequence": 1})
	ok = ok and not saver.is_untouched_starter({"changes": [loaded, {"operation": {"kind": "update_cortical_area"}}], "latest_sequence": 2})
	ok = ok and not saver.is_untouched_starter({"changes": [loaded], "latest_sequence": 5}) # older entries were dropped
	ok = ok and not saver.is_untouched_starter({"changes": [{"operation": {"kind": "genome_loaded", "genome_title": "My robot"}}], "latest_sequence": 1})
	ok = ok and not saver.is_untouched_starter({}) and not saver.is_untouched_starter({"changes": [null], "latest_sequence": 1})
	var viewer := {"agent_name": "brain-visualizer", "capabilities": {"receive_neuron_visualizations": true, "visualization": {"rate_hz": 0.0}}}
	ok = ok and saver.only_viewers_connected({}) and saver.only_viewers_connected({"me": viewer, "closed": viewer})
	ok = ok and not saver.only_viewers_connected({"me": viewer, "robot": {"capabilities": {"motor": {}, "sensory": {}}}})
	ok = ok and not saver.only_viewers_connected({"me": viewer, "unknown": {"capabilities": null}}) and not saver.only_viewers_connected({"x": {"capabilities": {}}})
	ok = ok and not saver.only_viewers_connected(null) and not saver.only_viewers_connected([])
	# a modulator whose trigger area is not in the file goes, with its uses. The rest of the text stays letter for letter.
	var whole := '{"blueprint": {"_____10c-AAA=-cx-x-i": 1.0, "_____10c-BBB=-cx-m-d": {"BBB=": [{"modulators": ["do.or", "gain"], "n": 1}, {"modulators": ["do.or"]}]}}, "modulators": {"do.or": {"driver_cortical_id": "CCC=", "rest": 0}, "gain": {"driver_cortical_id": "AAA=", "rest": 1}}, "v": 3}'
	var mended: Dictionary = saver.without_dead_modulators(whole)
	ok = ok and mended["names"] == PackedStringArray(["do.or"]) and mended["text"].replace(" ", "") == '{"blueprint":{"_____10c-AAA=-cx-x-i":1.0,"_____10c-BBB=-cx-m-d":{"BBB=":[{"modulators":["gain"],"n":1},{"modulators":[]}]}},"modulators":{"gain":{"driver_cortical_id":"AAA=","rest":1}},"v":3}'
	var last: Dictionary = saver.without_dead_modulators(whole.replace("AAA=", "DDD=").replace("CCC=", "BBB=")) # the last one in the list
	ok = ok and last["names"].is_empty() and saver.without_dead_modulators("not a genome")["text"] == "not a genome"
	last = saver.without_dead_modulators(whole.replace('"driver_cortical_id": "AAA="', '"driver_cortical_id": "EEE="').replace("CCC=", "BBB="))
	ok = ok and last["names"] == PackedStringArray(["gain"]) and JSON.parse_string(last["text"])["modulators"].keys() == ["do.or"]
	# saving is refused after a restart of FEAGI, but not because a number is unknown
	ok = ok and saver.is_other_brain([5, 2], [6, 1]) and saver.is_other_brain([5, 2], []) \
		and not saver.is_other_brain([5, 2], [5, 2]) and not saver.is_other_brain([0, 0], [1, 1])
	ok = ok and saver.file_shortcut(KEY_O, true, false, false) == &"open"
	var keys: GDScript = load("res://BrainVisualizer/UI/SelectionActions.gd")
	ok = ok and keys.shortcut(KEY_DELETE, false, false, false) == &"delete" \
		and keys.shortcut(KEY_BACKSPACE, false, false, false, true) == &"delete" \
		and keys.shortcut(KEY_BACKSPACE, false, false, false, false) == &"" \
		and keys.shortcut(KEY_D, true, false, false) == &"duplicate" \
		and keys.shortcut(KEY_D, false, false, false) == &"" \
		and keys.shortcut(KEY_A, true, false, false) == &"select_all" \
		and keys.shortcut(KEY_A, false, true, false) == &"add" \
		and keys.shortcut(KEY_A, false, false, false) == &"" \
		and keys.shortcut(KEY_F2, false, false, false) == &"rename" \
		and GenomeHistory.history_shortcut(KEY_Y, true, false, false, true, false) == &"redo" \
		and GenomeHistory.history_shortcut(KEY_Y, false, false, false, true, false) == &""
	if ok:
		print("Genome saver tests: PASS")
	else:
		push_error("Genome saver tests: FAIL")
	quit(0 if ok else 1)
