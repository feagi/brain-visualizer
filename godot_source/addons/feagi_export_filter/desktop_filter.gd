@tool
extends EditorExportPlugin

const GUIDES_DIR := "res://BrainVisualizer/Guides"
## The ready-made circuits lie next to godot_source, so Godot does not see them by itself.
const CIRCUITS_SOURCE_DIR := "res://../circuits"
const CIRCUITS_PACKED_DIR := "res://circuits"
var _is_macos_export: bool = false

const REQUIRED_GDEXTENSION_MANIFESTS := [
	"res://addons/FeagiCoreIntegration/feagi_agent_client.gdextension",
	"res://addons/FeagiCoreIntegration/feagi_type_system.gdextension",
	"res://addons/FeagiCoreIntegration/feagi_zenoh_client.gdextension",
	"res://addons/feagi_shared_video/feagi_shared_video.gdextension",
]

func _get_name() -> String:
	return "FEAGI Desktop Export Filter"

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	_is_macos_export = features.has("macos")
	print("[FEAGI Export Filter] Desktop export started")
	print("[FEAGI Export Filter] Filtering out data deserializer extension")
	print("[FEAGI Export Filter] Filtering out feagi_embedded (Remote mode - embedded not needed)")
	_add_guide_files()
	_add_circuits()
	_add_required_gdextension_manifests()

## Add user guide .md and _guide_order.txt to the export.
## Godot excludes non-imported text files from the pck; these must be added explicitly.
func _add_guide_files() -> void:
	var dir := DirAccess.open(GUIDES_DIR)
	if dir == null:
		push_warning("[FEAGI Export Filter] Guides directory not found: %s" % GUIDES_DIR)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	var count := 0
	while name != "":
		if name == "." or name == "..":
			name = dir.get_next()
			continue
		var file_path := GUIDES_DIR.path_join(name)
		if dir.current_is_dir():
			name = dir.get_next()
			continue
		var ext := name.get_extension().to_lower()
		if ext != "md" and ext != "markdown" and ext != "txt":
			name = dir.get_next()
			continue
		var file := FileAccess.open(file_path, FileAccess.READ)
		if file == null:
			push_warning("[FEAGI Export Filter] Could not read guide file: %s" % file_path)
			name = dir.get_next()
			continue
		var content := file.get_as_text()
		file.close()
		add_file(file_path, content.to_utf8_buffer(), false)
		count += 1
		name = dir.get_next()
	dir.list_dir_end()
	if count > 0:
		print("[FEAGI Export Filter] Added %d guide files to export" % count)

## Pack the ready-made circuits that Add Circuit offers.
func _add_circuits() -> void:
	var source := ProjectSettings.globalize_path("res://").path_join(CIRCUITS_SOURCE_DIR.trim_prefix("res://")).simplify_path()
	if not FileAccess.file_exists(source.path_join("manifest.json")):
		push_error("[FEAGI Export Filter] Circuits not found: %s" % source)
		return
	var count := _add_folder(source, CIRCUITS_PACKED_DIR)
	print("[FEAGI Export Filter] Added %d circuit files to export" % count)

func _add_folder(source: String, packed: String) -> int:
	var count := 0
	for file_name in DirAccess.get_files_at(source):
		if file_name.get_extension().to_lower() in ["json", "png", "genome"]:
			add_file(packed.path_join(file_name), FileAccess.get_file_as_bytes(source.path_join(file_name)), false)
			count += 1
	for folder in DirAccess.get_directories_at(source):
		count += _add_folder(source.path_join(folder), packed.path_join(folder))
	return count

## Ensure required GDExtension manifests are always included in exported PCK.
## This avoids runtime "GDExtension dynamic library not found" due to manifest omission.
func _add_required_gdextension_manifests() -> void:
	var added := 0
	for manifest_path in REQUIRED_GDEXTENSION_MANIFESTS:
		# shared_video is optional on Linux/Windows CI exports, but kept on macOS.
		if manifest_path == "res://addons/feagi_shared_video/feagi_shared_video.gdextension" and not _is_macos_export:
			continue
		if not FileAccess.file_exists(manifest_path):
			push_warning("[FEAGI Export Filter] Required manifest missing: %s" % manifest_path)
			continue
		var file := FileAccess.open(manifest_path, FileAccess.READ)
		if file == null:
			push_warning("[FEAGI Export Filter] Could not read manifest: %s" % manifest_path)
			continue
		var content := file.get_as_text()
		file.close()
		add_file(manifest_path, content.to_utf8_buffer(), false)
		added += 1
	if added > 0:
		print("[FEAGI Export Filter] Added %d GDExtension manifests to export" % added)

func _export_file(path: String, type: String, features: PackedStringArray) -> void:
	# Skip the data deserializer extension file - it's only needed for web
	# The desktop binary already has it compiled in
	if path == "res://addons/feagi_rust_deserializer/feagi_data_deserializer.gdextension":
		skip()
		print("[FEAGI Export Filter] Skipped: ", path)

	# Skip feagi_embedded addon - Remote mode connects to external FEAGI, does not need in-process embedded
	# Saves ~6MB on PyPI package size
	if path.begins_with("res://addons/feagi_embedded/"):
		skip()
		return

	# shared_video is optional on Linux/Windows CI exports.
	# Keep it on macOS where the existing flow already passes.
	if not _is_macos_export and path.begins_with("res://addons/feagi_shared_video/"):
		skip()
		return

	# Skip legacy Feagi-Godot-Interface BVVersion to avoid class name conflict
	# The correct BVVersion is in BrainVisualizer/BVVersion.gd
	if path == "res://Feagi-Godot-Interface/Core/NonCache-Objects/BVVersion.gd":
		skip()
		print("[FEAGI Export Filter] Skipped legacy BVVersion: ", path)

func _export_end() -> void:
	print("[FEAGI Export Filter] Desktop export completed")

