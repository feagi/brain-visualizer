extends SceneTree
## What an exported BV needs from outside Godot's own file list, and what must stay out of it.
## Run: godot --headless -s res://addons/feagi_export_filter/test_exported_files.gd

const CIRCUITS := "res://../circuits"
const RULE_PICTURE := "res://BrainVisualizer/UI/GenericElements/Morphology_Views/UIMorphologyImage/UIMorphologyImage.gd"
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(good: bool, what: String) -> void:
	if not good:
		failures += 1
		push_error(what)


func _run() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../circuits").simplify_path()
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	_check(manifest is Dictionary and not manifest.get("circuits", {}).is_empty(), "There are ready-made circuits to pack")
	for circuit: String in (manifest.get("circuits", {}) if manifest is Dictionary else {}):
		_check(FileAccess.file_exists(folder.path_join(circuit).path_join("genome.genome")), "%s has its genome" % circuit)
		_check(FileAccess.file_exists(folder.path_join(manifest["circuits"][circuit]["icon_path"])), "%s has its picture" % circuit)
	var filter := FileAccess.get_file_as_string("res://addons/feagi_export_filter/desktop_filter.gd")
	_check(filter.contains("\t_add_circuits()\n"), "The export packs the circuits")
	_check(FileAccess.get_file_as_string("res://export_web.sh").contains("$PROJECT_DIR/../circuits"), "The web export's clean copy has the circuits next to it")

	var picture: GDScript = load(RULE_PICTURE)
	_check(picture.picture_of(&"projector") is Texture2D, "A rule with a picture gets it")
	_check(picture.picture_of(&"All to All") is Texture2D, "Also under the name that FEAGI 3.0 gives it")
	_check(picture.picture_of(&"no such rule") == null, "A rule without a picture gets none")

	var presets := ConfigFile.new()
	_check(presets.load("res://export_presets.cfg") == OK, "The presets can be read")
	for section in presets.get_sections():
		if section.ends_with(".options"):
			continue
		var title: String = presets.get_value(section, "name")
		_check("Resources/genomes/*.genome" in presets.get_value(section, "include_filter"), "%s has the genomes of New Project and Open Example" % title)
		_check("*/test_*.gd" in presets.get_value(section, "exclude_filter"), "%s leaves the tests out" % title)
	print("%d failures" % failures)
	quit(1 if failures else 0)
