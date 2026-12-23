extends SceneTree
## The theme files match the palette, and text can be read in every state of every control.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Themes/test_themes.gd

const READABLE := 4.5
var _failures := 0


func _initialize() -> void:
	await process_frame
	var builder: GDScript = load("res://BrainVisualizer/UI/Themes/ThemeBuilder.gd")
	for scale: float in builder.SCALES:
		var path: String = builder.path_for(scale)
		var on_disk := _describe(load(path))
		var expected := _describe(builder.build(scale))
		for key: String in expected:
			_check(on_disk.get(key) == expected[key], "%s is out of date at %s. Run build_themes.gd" % [path, key])
		_check(on_disk.size() == expected.size(), "%s has entries of its own" % path)
	_check(is_equal_approx(builder.build(2.0).get_constant("margin_left", "MarginContainer_WindowBorder"), 32), "margins grow with the scale")
	_test_contrast(builder.build(1.0))
	if _failures > 0:
		quit(1)
		return
	print("themes: PASS")
	quit(0)


func _test_contrast(theme: Theme) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var font := "font_color" if state == "normal" else "font_%s_color" % state
		var ratio := UIColors.contrast(theme.get_color(font, "Button"), (theme.get_stylebox(state, "Button") as StyleBoxFlat).bg_color)
		_check(ratio >= READABLE, "button text when %s: %.1f to 1" % [state, ratio])
	for surface: Color in [UIColors.FIELD, UIColors.CANVAS, UIColors.PANEL]:
		for text: Color in [UIColors.TEXT, UIColors.TEXT_DIM, UIColors.TEXT_FAINT, UIColors.LINK, UIColors.ERROR, UIColors.WARNING, UIColors.GOOD]:
			_check(UIColors.contrast(text, surface) >= READABLE, "text %s on %s: %.1f to 1" % [text, surface, UIColors.contrast(text, surface)])
	for kind: Color in [UIColors.INPUT, UIColors.OUTPUT, UIColors.CUSTOM, UIColors.CORE, UIColors.MEMORY, UIColors.MODULATOR, UIColors.CLASSIFIER, UIColors.CIRCUIT, UIColors.RULE]:
		_check(UIColors.contrast(UIColors.TEXT, kind) >= READABLE, "name on a %s box: %.1f to 1" % [kind, UIColors.contrast(UIColors.TEXT, kind)])


func _describe(theme: Theme) -> Dictionary:
	var all := {}
	for type in theme.get_type_list():
		for constant in theme.get_constant_list(type):
			all["%s/%s" % [type, constant]] = theme.get_constant(constant, type)
		for font_size in theme.get_font_size_list(type):
			all["%s/%s" % [type, font_size]] = theme.get_font_size(font_size, type)
		for color in theme.get_color_list(type):
			all["%s/%s" % [type, color]] = theme.get_color(color, type).to_html()
		for style in theme.get_stylebox_list(type):
			var box := theme.get_stylebox(style, type)
			var flat := box as StyleBoxFlat
			all["%s/%s" % [type, style]] = box.get_class() if flat == null else str([
				flat.bg_color.to_html(), flat.border_color.to_html(), flat.border_width_left, flat.border_width_top,
				flat.content_margin_left, flat.content_margin_top, flat.corner_radius_top_left, flat.shadow_size, flat.draw_center,
			])
	return all


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failures += 1
