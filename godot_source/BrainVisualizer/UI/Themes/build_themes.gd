extends SceneTree
## Writes the theme files for every interface scale.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Themes/build_themes.gd


func _initialize() -> void:
	await process_frame
	var builder: GDScript = load("res://BrainVisualizer/UI/Themes/ThemeBuilder.gd")
	for scale: float in builder.SCALES:
		var path: String = builder.path_for(scale)
		var uid := ResourceLoader.get_resource_uid(path) # scenes refer to the theme by it
		var error := ResourceSaver.save(builder.build(scale), path)
		if error == OK and uid != ResourceUID.INVALID_ID:
			error = ResourceSaver.set_uid(path, uid)
		if error != OK:
			push_error("Could not write %s: %s" % [path, error_string(error)])
			quit(1)
			return
		print("wrote ", path)
	quit(0)
