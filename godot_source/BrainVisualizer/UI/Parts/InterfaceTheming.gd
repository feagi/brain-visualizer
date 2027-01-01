extends UIPart
class_name InterfaceTheming
## The theme, and how large the interface is drawn.


var startup_scale_locked_by_endpoint: bool = false

## What the user picked, relative to the system's own scale, so it carries over to another monitor. 0 = automatic.
var user_scale_factor: float = 0.0

## Below 1 while the window has too little room for the full-size interface.
var room_factor: float = 0.0
var _rescale_timer: Timer = null
const RESCALE_DEBOUNCE_SEC: float = 0.25


func start() -> void:
	add_symbol_font()
	_screen_size = get_viewport().get_visible_rect().size
	get_viewport().size_changed.connect(_update_screen_size)
	_find_possible_scales()
	user_scale_factor = UserLayout.read("interface", "scale_factor", 0.0)
	_rescale_timer = Timer.new()
	_rescale_timer.one_shot = true
	_rescale_timer.wait_time = RESCALE_DEBOUNCE_SEC
	_rescale_timer.timeout.connect(_apply_interface_scale)
	add_child(_rescale_timer)
	get_viewport().size_changed.connect(_on_display_changed)
	get_window().dpi_changed.connect(_on_display_changed)
	_apply_interface_scale()
	# Restoring the window can move BV to another monitor a few frames after the start.
	_on_display_changed()


## The symbols BV shows that Godot's own font lacks. Windows and macOS lend theirs, a browser shows a box instead.
static func add_symbol_font() -> void:
	var symbols: Font = load("res://BrainVisualizer/UI/GenericResources/BVSymbols.ttf")
	if not symbols in ThemeDB.fallback_font.fallbacks:
		ThemeDB.fallback_font.fallbacks += [symbols] as Array[Font]


## Functionality related to screen size, theming, and scaling of all elements
const THEME_FOLDER: StringName = "res://BrainVisualizer/UI/Themes/"
enum THEME_COLORS { # SO MANY COLORS
	DARK
}
signal screen_size_changed(new_screen_size: Vector2)
signal theme_changed(theme: Theme) ## New theme (likely with vustom scale changes) applied
var screen_size: Vector2:  # keep as float for easy division
	get: return _screen_size
var screen_center: Vector2:
	get: return _screen_size / 2.0
var loaded_theme: Theme:
	get: return _loaded_theme
var possible_UI_scales: Array[float]:
	get: return _possible_UI_scales
var loaded_theme_scale: Vector2:
	get: return _loaded_theme_scale
## The size of the loaded theme file. [member loaded_theme_scale] is rounded to quarters, so 0.625 reads as 0.5 there.
var loaded_size: float:
	get: return _loaded_size
var _screen_size: Vector2
var _loaded_theme: Theme
var _loaded_theme_scale: Vector2 = Vector2(1.0, 1.0)
var _possible_UI_scales: Array[float] = []
var _loaded_size: float = 1.0

# Split handle textures (generated at runtime to avoid SVG import sizing quirks)
var _split_handle_v: Texture2D = null ## @cursor:critical-path - UI affordance must be deterministic across platforms
var _split_handle_h: Texture2D = null ## @cursor:critical-path - UI affordance must be deterministic across platforms


## Ensures splitter handle textures exist. We generate these at runtime to guarantee pixel size
## (SVG import settings can clamp the rendered size and make the handle appear tiny).
func _ensure_split_handle_textures() -> void:
	# Always regenerate so edits to sizes/colors apply deterministically after restart/theme reload.
	# (These textures were previously cached and could make changes appear to have no effect.)
	#
	# "Option A + B":
	# - Make the handle visually thicker (bigger bump)
	# - Keep it elegant with longer "|| / ==" marks
	# Make marks 3x longer:
	# - Vertical: increase texture height (length), keep width (thickness)
	# - Horizontal: increase texture width (length), keep height (thickness)
	_split_handle_v = _make_split_handle_texture(Vector2i(20, 216), true)  # thickness 20px, 3x length
	_split_handle_h = _make_split_handle_texture(Vector2i(216, 20), false) # thickness 20px, 3x length


## Generates an "||" (or "==") split handle icon of a known pixel size.
static func _make_split_handle_texture(size_px: Vector2i, is_vertical: bool) -> Texture2D:
	var img: Image = Image.create(size_px.x, size_px.y, false, Image.FORMAT_RGBA8)
	img.fill(UIColors.CLEAR)
	# Brighter neutral gray so it reads on dark backgrounds.
	# Slightly dimmed (per UX feedback) while remaining discoverable.
	var bar_color: Color = UIColors.GRIP
	if is_vertical:
		# Two vertical bars centered in a fixed-width texture.
		var bar_w: int = maxi(2, int(size_px.x * 0.16))
		var gap: int = maxi(2, int(size_px.x * 0.12))
		var bar_h: int = maxi(14, int(size_px.y * 0.72)) # longer mark (Option B)
		var y0: int = (size_px.y - bar_h) / 2
		var x0: int = (size_px.x - (bar_w * 2 + gap)) / 2
		img.fill_rect(Rect2i(x0, y0, bar_w, bar_h), bar_color)
		img.fill_rect(Rect2i(x0 + bar_w + gap, y0, bar_w, bar_h), bar_color)
	else:
		# Two horizontal bars centered in a fixed-height texture.
		var bar_h2: int = maxi(2, int(size_px.y * 0.16))
		var gap2: int = maxi(2, int(size_px.y * 0.12))
		var bar_w2: int = maxi(14, int(size_px.x * 0.72)) # longer mark (Option B)
		var x02: int = (size_px.x - bar_w2) / 2
		var y02: int = (size_px.y - (bar_h2 * 2 + gap2)) / 2
		img.fill_rect(Rect2i(x02, y02, bar_w2, bar_h2), bar_color)
		img.fill_rect(Rect2i(x02, y02 + bar_h2 + gap2, bar_w2, bar_h2), bar_color)
	return ImageTexture.create_from_image(img)


## Given the element node, uses the theme_variant property to retrieve the minimum size of the current theme. If there is no theme variant, fall back onto the given default option
func get_minimum_size_from_loaded_theme_variant_given_control(control: Control, fallback_type: StringName) -> Vector2i:
	if control.theme_type_variation != &"":
		fallback_type = control.theme_type_variation
	return get_minimum_size_from_loaded_theme(fallback_type)


## Given the name of the element, try to grab the minimum size defined by the currently loaded theme. If element doesnt exist, return 32x32
func get_minimum_size_from_loaded_theme(element: StringName) -> Vector2i:
	var output: Vector2i = Vector2i(32,32)
	
	if loaded_theme == null:
		push_error("THEME: Theme has not been loaded correctly, a LOT of UI elements will be broken!")
		return output
	
	if loaded_theme.has_constant("size_x", element):
		output.x = loaded_theme.get_constant("size_x", element)
	else:
		push_error("THEME: Loaded theme file is missing size_x for element %s. There will be sizing issues!" % element)
	if loaded_theme.has_constant("size_y", element):
		output.y = loaded_theme.get_constant("size_y", element)
	else:
		push_error("THEME: Loaded theme file is missing size_y for element %s. There will be sizing issues!" % element)
	return output


## Attempts to switch toa  theme file with the given scale and color. If it doesnt exist, will do nothing
func request_switch_to_theme(requested_scale: float, color: THEME_COLORS) -> void:
	var theme_file: Theme = load_theme_resource(requested_scale, color)
	if theme_file == null:
		return
	_loaded_size = requested_scale
	_load_new_theme(theme_file)


## Scale picked by the user by hand. Kept for the next start.
func request_user_theme_scale(requested_scale: float, color: THEME_COLORS) -> void:
	user_scale_factor = requested_scale / _system_scale()
	UserLayout.write("interface", "scale_factor", user_scale_factor)
	request_switch_to_theme(requested_scale, color)


## One size up ([param direction] 1) or down (-1), picked by hand. Does nothing at either end.
func step_user_theme_scale(direction: int) -> void:
	if can_step_theme_scale(direction):
		request_user_theme_scale(InterfaceScale.next_step(_loaded_size, direction, _possible_UI_scales), THEME_COLORS.DARK)


func can_step_theme_scale(direction: int) -> bool:
	return not is_equal_approx(InterfaceScale.next_step(_loaded_size, direction, _possible_UI_scales), _loaded_size)


## Goes back to following the monitor.
func use_automatic_scale() -> void:
	var was_picked := not is_scale_automatic()
	var size_before := _loaded_size
	user_scale_factor = 0.0
	startup_scale_locked_by_endpoint = false
	UserLayout.write("interface", "scale_factor", 0.0)
	_apply_interface_scale()
	if was_picked and is_equal_approx(size_before, _loaded_size):
		theme_changed.emit(_loaded_theme) # nothing reloaded, yet an open Settings window has to show Automatic


func is_scale_automatic() -> bool:
	return user_scale_factor <= 0.0


## The scale BV uses on this monitor and window size when the user has not picked one.
func get_automatic_scale() -> float:
	return InterfaceScale.automatic(_system_scale(), room_factor, OS.has_feature("web"), _possible_UI_scales)


func _system_scale() -> float:
	var screen: int = _resolve_screen_for_window(get_window())
	return InterfaceScale.system_scale(OS.get_name(), DisplayServer.screen_get_dpi(screen), _engine_display_scale())


## The window was resized or moved to another monitor. Waits until that is over.
func _on_display_changed() -> void:
	_apply_splash_scale()
	_rescale_timer.start()


func _apply_interface_scale() -> void:
	room_factor = InterfaceScale.room_factor(get_viewport().get_visible_rect().size, _system_scale(), OS.has_feature("web"), room_factor)
	if startup_scale_locked_by_endpoint:
		return
	var target: float = get_automatic_scale()
	if not is_scale_automatic():
		target = InterfaceScale.nearest(_system_scale() * user_scale_factor, _possible_UI_scales)
	if _loaded_theme == null or not is_equal_approx(target, _loaded_size):
		request_switch_to_theme(target, THEME_COLORS.DARK)


## Splash layout: one centered card (max SPLASH_CARD_MAX_W wide, SPLASH_GUTTER from the panel edges).
## Font sizes and spacing follow the smaller of the viewport's width and height. On short panels spacing
## tightens first, then the copyright line is hidden; the warning is always shown.
const SPLASH_CARD_MAX_W: float = 560.0
const SPLASH_GUTTER: float = 20.0


func _apply_splash_scale() -> void:
	var splash: Control = ui.get_node_or_null("LoadingScreenOverlayLayer/TempLoadingScreen") as Control
	if splash == null:
		return
	# k = display scale (device px per logical/CSS px); the viewport is in device px.
	var k: float = _system_scale()
	var vp: Vector2 = get_viewport().get_visible_rect().size / k
	var s: float = clampf(minf(vp.x, vp.y) / 700.0, 0.5, 1.2)
	var gutter: float = SPLASH_GUTTER
	var card_w: float = maxf(1.0, minf(SPLASH_CARD_MAX_W, vp.x - 2.0 * gutter))
	var vb: String = "LoadingOverlay/VBoxContainer/"
	var wm: String = vb + "WarningPanel/WarningMargin/"
	# path -> [base size, min size, max size] in logical px; text stays readable on short panels
	var font_sizes: Dictionary = {
		vb + "TitleLabel": [34, 22, 34], vb + "Label": [18, 14, 16], vb + "StatusLabel": [18, 14, 16],
		wm + "WarningVBox/WarningTitle": [22, 18, 22], wm + "WarningVBox/WarningBody": [16, 14, 16],
		"BottomCenterOverlay/CopyrightLabel": [14, 12, 14],
	}
	for path: String in font_sizes:
		var label: Label = splash.get_node_or_null(path) as Label
		if label == null:
			continue
		label.add_theme_font_size_override("font_size", roundi(clampf(float(font_sizes[path][0]) * s, float(font_sizes[path][1]), float(font_sizes[path][2])) * k))
	var card: VBoxContainer = splash.get_node_or_null(vb.trim_suffix("/")) as VBoxContainer
	if card != null:
		card.custom_minimum_size.x = card_w * k
		var short: bool = vp.y < 480.0
		card.add_theme_constant_override("separation", roundi(18.0 * s * k * (0.5 if short else 1.0)))
	var margin_box: MarginContainer = splash.get_node_or_null(wm.trim_suffix("/")) as MarginContainer
	if margin_box != null:
		var mh: int = roundi(20.0 * s * k)
		var mv: int = roundi((10.0 if vp.y >= 480.0 else 6.0) * s * k)
		margin_box.add_theme_constant_override("margin_left", mh)
		margin_box.add_theme_constant_override("margin_right", mh)
		margin_box.add_theme_constant_override("margin_top", mv)
		margin_box.add_theme_constant_override("margin_bottom", mv)
	var shutdown_label: Label = splash.get_node_or_null(vb + "Label") as Label
	if shutdown_label != null:
		shutdown_label.visible = not shutdown_label.text.strip_edges().is_empty()
	var copyright: Label = splash.get_node_or_null("BottomCenterOverlay/CopyrightLabel") as Label
	if copyright != null:
		var h: float = copyright.get_combined_minimum_size().y
		copyright.offset_bottom = -gutter * 0.6 * k
		copyright.offset_top = copyright.offset_bottom - h
	_update_splash_copyright_visibility.call_deferred()


## Display scale: device px per logical (CSS) px. Web reads window.devicePixelRatio; native uses the engine screen scale.
func _engine_display_scale() -> float:
	var d: float = 1.0
	if OS.has_feature("web"):
		var v: Variant = JavaScriptBridge.eval("window.devicePixelRatio")
		if v != null and float(v) > 0.0:
			d = float(v)
	else:
		d = DisplayServer.screen_get_scale(get_window().current_screen)
	return maxf(d, 0.25)


## Hides the copyright line when the card plus that line do not fit the panel height.
func _update_splash_copyright_visibility() -> void:
	await get_tree().process_frame
	var splash: Control = ui.get_node_or_null("LoadingScreenOverlayLayer/TempLoadingScreen") as Control
	if splash == null:
		return
	var card: Control = splash.get_node_or_null("LoadingOverlay/VBoxContainer") as Control
	var copyright: Label = splash.get_node_or_null("BottomCenterOverlay/CopyrightLabel") as Label
	if card == null or copyright == null:
		return
	var k: float = _system_scale()
	var strip: float = copyright.get_combined_minimum_size().y + SPLASH_GUTTER * k
	copyright.visible = card.get_combined_minimum_size().y + 2.0 * strip <= splash.size.y


## Load a theme file without switching the active UI theme.
func load_theme_resource(requested_scale: float, color: THEME_COLORS) -> Theme:
	var file_list: PackedStringArray = DirAccess.get_files_at(THEME_FOLDER)
	var color_suffix: StringName = "-" + THEME_COLORS.keys()[color] + ".tres"
	var guessing_file: StringName = ""
	for file: StringName in file_list:
		if !file.ends_with(color_suffix):
			continue
		var base: StringName = file.get_slice("-", 0)
		if base.is_valid_float() and abs(base.to_float() - requested_scale) < 0.0001:
			guessing_file = file
			break
	if guessing_file == "":
		push_error("THEME: Unable to find theme file matching scale %s and color %s!" % [requested_scale, THEME_COLORS.keys()[color]])
		return null
	var theme_file: Theme = load(THEME_FOLDER + guessing_file)
	if theme_file == null:
		push_error("THEME:  Found theme file %s but unable to parse file as a theme!" % guessing_file)
		return null
	return theme_file


## Updates the screensize 
func _update_screen_size():
	_screen_size = get_viewport().get_visible_rect().size
	screen_size_changed.emit(screen_size)
	if ui._window_manager != null:
		ui._window_manager.fit_windows.call_deferred()


func _load_new_theme(theme: Theme) -> void:
	var scalar: Vector2 = Vector2(1,1)
	
	_loaded_theme = theme
	# Ensure split handles are a consistent, visible size across all platforms/themes.
	_ensure_split_handle_textures()
	_loaded_theme.set_icon("h_grabber", "SplitContainer", _split_handle_v)
	_loaded_theme.set_icon("v_grabber", "SplitContainer", _split_handle_h)
	_loaded_theme.set_icon("h_touch_dragger", "SplitContainer", _split_handle_v)
	_loaded_theme.set_icon("v_touch_dragger", "SplitContainer", _split_handle_h)
	_loaded_theme.set_icon("grabber", "HSplitContainer", _split_handle_v)
	_loaded_theme.set_icon("grabber", "VSplitContainer", _split_handle_h)
	_loaded_theme.set_icon("touch_dragger", "HSplitContainer", _split_handle_v)
	_loaded_theme.set_icon("touch_dragger", "VSplitContainer", _split_handle_h)
	if _loaded_theme.has_constant("size_x", "generic_scale"):
		scalar.x = float(_loaded_theme.get_constant("size_x", "generic_scale")) / 4.0
	else:
		push_error("UI: Unable to find size_x under the generic_scale type of the newely loaded theme! There will be scaling issues!")
	if _loaded_theme.has_constant("size_y", "generic_scale"):
		scalar.y = float(_loaded_theme.get_constant("size_y", "generic_scale")) / 4.0
	else:
		push_error("UI: Unable to find size_y under the generic_scale type of the newely loaded theme! There will be scaling issues!")
	
	_loaded_theme_scale = scalar

	# IMPORTANT: Ensure the theme is actually applied to the active UI Control tree.
	# Many BV widgets opt-in to theme_changed and set their own theme, but core containers
	# like SplitContainer will continue using the project default theme unless we set it here.
	#
	# This is the key reason prior "make it bigger" changes appeared to have no effect.
	if has_node("/root/BrainVisualizer/UIManager/CB_Holder"):
		ui.get_node("CB_Holder").theme = _loaded_theme
		# Ensure nested UIView inherits the theme even if reparented later.
		if ui.get_node("CB_Holder").has_node("UIView"):
			ui.get_node("CB_Holder/UIView").theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/TopBar"):
		ui.get_node("TopBar").theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/MessageLayer/NotificationSystem"):
		ui.get_node("MessageLayer/NotificationSystem").theme = _loaded_theme
	if has_node("/root/BrainVisualizer/UIManager/LoadingScreenOverlayLayer/TempLoadingScreen"):
		ui.get_node("LoadingScreenOverlayLayer/TempLoadingScreen").theme = _loaded_theme

	ui.get_node("VersionLabel").theme = theme
	_apply_splash_scale()
	theme_changed.emit(theme)


func _find_possible_scales() -> void:
	_possible_UI_scales.clear()
	var file_list: PackedStringArray = DirAccess.get_files_at(THEME_FOLDER)
	for file: StringName in file_list:
		var first_part: StringName = file.get_slice("-", 0)
		if first_part.is_valid_float():
			_possible_UI_scales.append(first_part.to_float())
	_possible_UI_scales.sort()


## Resolves the display index for metrics that must match the monitor showing BV (DPI, scale),
## not the OS primary display. On macOS, [member Window.current_screen] and usable-rect probes alone
## can track the main display until the window is fully placed.
func _resolve_screen_for_window(window: Window) -> int:
	var screen_count: int = DisplayServer.get_screen_count()
	if screen_count <= 1:
		return 0
	var wid: int = window.get_window_id()
	var reported: int = DisplayServer.window_get_current_screen(wid)
	if reported >= 0 and reported < screen_count:
		return reported
	var window_center: Vector2i = window.position + (window.size / 2)
	for i in range(screen_count):
		var sp: Vector2i = DisplayServer.screen_get_position(i)
		var sz: Vector2i = DisplayServer.screen_get_size(i)
		var full_rect: Rect2i = Rect2i(sp, sz)
		if full_rect.has_point(window_center):
			return i
	var mouse_pos: Vector2i = DisplayServer.mouse_get_position()
	for i in range(screen_count):
		var sp2: Vector2i = DisplayServer.screen_get_position(i)
		var sz2: Vector2i = DisplayServer.screen_get_size(i)
		var full_rect2: Rect2i = Rect2i(sp2, sz2)
		if full_rect2.has_point(mouse_pos):
			return i
	for i in range(screen_count):
		var usable_rect: Rect2i = DisplayServer.screen_get_usable_rect(i)
		if usable_rect.has_point(window_center):
			return i
	var fallback_screen: int = window.current_screen
	if fallback_screen >= 0 and fallback_screen < screen_count:
		return fallback_screen
	return 0
