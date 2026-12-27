extends RefCounted
class_name UserLayout
## What the user arranged: interface size and windows. Kept between runs.

const PATH := "user://layout.cfg"
static var _file: ConfigFile = null


static func read(section: String, key: String, fallback: Variant) -> Variant:
	_load()
	return _file.get_value(section, key, fallback) if _file.has_section_key(section, key) else fallback


static func write(section: String, key: String, value: Variant) -> void:
	_load()
	if _file.has_section_key(section, key) and typeof(_file.get_value(section, key)) == typeof(value) and _file.get_value(section, key) == value: # Godot cannot compare a list with a dictionary
		return
	_file.set_value(section, key, value)
	var error := _file.save(PATH)
	if error != OK:
		push_warning("Could not save the layout: %s" % error_string(error))


static func _load() -> void:
	if _file == null:
		_file = ConfigFile.new()
		_file.load(PATH) # missing on the first run
