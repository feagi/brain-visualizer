extends SceneTree
## Shortcuts and file names for saving. Does not call FEAGI.
## Run: godot --headless -s res://BrainVisualizer/UI/test_genome_saver.gd


func _initialize() -> void:
	await process_frame # GenomeSaver uses the autoloads
	var saver: GDScript = load("res://BrainVisualizer/UI/GenomeSaver.gd")
	var ok: bool = saver.file_shortcut(KEY_S, true, false, false) == &"save" \
		and saver.file_shortcut(KEY_S, true, true, false) == &"save_as" \
		and saver.file_shortcut(KEY_S, false, false, false) == &"" \
		and saver.file_shortcut(KEY_S, true, false, true) == &"" \
		and saver.file_shortcut(KEY_F, true, false, false) == &"" \
		and saver.with_extension("C:/a/b.genome") == "C:/a/b.genome" \
		and saver.with_extension("C:/a/b.CONNECTOME") == "C:/a/b.CONNECTOME" \
		and saver.with_extension("C:/a/v1.2") == "C:/a/v1.2.genome"
	ok = ok and saver.file_shortcut(KEY_N, true, false, false) == &"new" and saver.file_shortcut(KEY_N, false, false, false) == &""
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
	ok = ok and saver.file_shortcut(KEY_O, true, false, false) == &"open"
	var keys: GDScript = load("res://BrainVisualizer/UI/SelectionActions.gd")
	ok = ok and keys.shortcut(KEY_DELETE, false, false, false) == &"delete" \
		and keys.shortcut(KEY_BACKSPACE, false, false, false, true) == &"delete" \
		and keys.shortcut(KEY_BACKSPACE, false, false, false, false) == &"" \
		and keys.shortcut(KEY_D, true, false, false) == &"duplicate" \
		and keys.shortcut(KEY_D, false, false, false) == &"" \
		and keys.shortcut(KEY_A, true, false, false) == &"select_all" \
		and keys.shortcut(KEY_F2, false, false, false) == &"rename" \
		and GenomeHistory.history_shortcut(KEY_Y, true, false, false, true, false) == &"redo" \
		and GenomeHistory.history_shortcut(KEY_Y, false, false, false, true, false) == &""
	if ok:
		print("Genome saver tests: PASS")
	else:
		push_error("Genome saver tests: FAIL")
	quit(0 if ok else 1)
