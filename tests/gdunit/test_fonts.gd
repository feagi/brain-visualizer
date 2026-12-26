extends GdUnitTestSuite
## A browser has no fonts to lend: every character that BV shows has to be in the fonts it brings.
const ONLY_IN_LOGS := "✅❌" # nothing on the screen uses these

func _files(folder: String) -> Array[String]:
	var found: Array[String] = []
	for sub in DirAccess.get_directories_at(folder):
		if not sub.begins_with(".") and not sub in ["gdUnit4", "tests_gdunit", "feagi_embedded"]:
			found.append_array(_files(folder.path_join(sub)))
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in ["gd", "tscn", "md"] and not file.begins_with("test_") and not file.begins_with("render_"):
			found.append(folder.path_join(file))
	return found


func test_every_character_has_a_picture() -> void:
	InterfaceTheming.add_symbol_font()
	var missing := {}
	for path in _files("res://BrainVisualizer") + _files("res://addons/UI_BrainMonitor"):
		if path.ends_with(".md") and not "/Guides/" in path:
			continue
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if path.ends_with(".gd"):
				if line.strip_edges().begins_with("#") or "print" in line or "push_" in line or "StatusReporter" in line:
					continue
				line = line.get_slice(" #", 0).get_slice("\t#", 0)
			for c in line:
				var code := c.unicode_at(0)
				if code > 126 and not c in ONLY_IN_LOGS and not ThemeDB.fallback_font.has_char(code) and not ThemeDB.fallback_font.fallbacks.any(func(f: Font) -> bool: return f.has_char(code)):
					missing["U+%X in %s" % [code, path.get_file()]] = true
	assert_dict(missing).is_empty()
