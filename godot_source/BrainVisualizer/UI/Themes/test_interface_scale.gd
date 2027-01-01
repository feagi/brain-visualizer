extends SceneTree
## The interface follows the system's scale setting on every kind of monitor.
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Themes/test_interface_scale.gd

const SCALE := preload("res://BrainVisualizer/UI/Themes/InterfaceScale.gd")
const STEPS: Array[float] = [0.5, 0.625, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
var _failures := 0


func _initialize() -> void:
	for monitor: Array in [
		["1366x768", Vector2(1366, 768), 1.0], ["1080p", Vector2(1920, 1080), 1.0], ["1080p", Vector2(1920, 1080), 1.25],
		["1080p", Vector2(1920, 1080), 1.5], ["1440p", Vector2(2560, 1440), 1.0], ["1440p", Vector2(2560, 1440), 1.25],
		["1440p", Vector2(2560, 1440), 1.5], ["ultrawide", Vector2(3440, 1440), 1.0], ["4K", Vector2(3840, 2160), 1.0],
		["4K", Vector2(3840, 2160), 1.5], ["4K", Vector2(3840, 2160), 1.75], ["4K", Vector2(3840, 2160), 2.0],
		["4K laptop", Vector2(3840, 2160), 2.5], ["4K portrait", Vector2(2160, 3840), 1.5],
	]:
		var set_to: float = monitor[2]
		var system := SCALE.system_scale("Windows", roundi(96 * set_to), 1.0)
		var maximized: Vector2 = monitor[1] - Vector2(0, 79 * set_to) # task bar and title bar
		for window: Vector2 in [monitor[1], maximized]:
			var got := SCALE.automatic(system, SCALE.room_factor(window, system, false), false, STEPS)
			_check(absf(got - set_to * SCALE.DESKTOP_DENSITY) <= 0.17, "%s at %d%%, window %s: got %s" % [monitor[0], set_to * 100, window, got])
	_check(SCALE.automatic(1.0, 1.0, false, STEPS) == 0.75, "a window with room has the normal size")
	_check(SCALE.automatic(1.0, SCALE.room_factor(Vector2(900, 700), 1.0, false), false, STEPS) == 0.625, "a small window shrinks the interface, and its text can still be read")
	_check(SCALE.automatic(2.0, 1.0, false, STEPS) > SCALE.automatic(1.0, 1.0, false, STEPS), "a denser screen gets a larger interface")
	_check(SCALE.automatic(1.5, 1.0, true, STEPS) == 1.5, "a browser keeps its own size")
	_check(SCALE.system_scale("macOS", 220, 2.0) == 2.0, "a Retina screen draws at 2")
	_check(SCALE.system_scale("Linux", 109, 1.0) == 1.0, "a 27 inch 1440p monitor on Linux draws at 1")
	_check(SCALE.system_scale("Web", 96, 1.5) == 1.5, "a browser draws at its pixel ratio")
	_check(SCALE.room_factor(Vector2(1000, 700), 1.0, true) == 0.75, "a web panel shrinks")
	_check(SCALE.room_factor(Vector2(400, 700), 1.0, true) == 1.0, "a narrow web column does not")
	_check(SCALE.room_factor(Vector2(1230, 900), 1.0, false, 1.0) == 1.0, "just under the limit nothing changes yet")
	_check(SCALE.room_factor(Vector2(1190, 900), 1.0, false, 1.0) == SCALE.DESKTOP_SHRINK, "well under it the interface shrinks")
	_check(SCALE.next_step(1.0, 1, STEPS) == 1.25, "one size up")
	_check(SCALE.next_step(1.0, -1, STEPS) == 0.75, "one size down")
	_check(SCALE.next_step(0.625, 1, STEPS) == 0.75 and SCALE.next_step(0.625, -1, STEPS) == 0.5, "the smallest sizes can be left again")
	_check(SCALE.next_step(1.0000001, 1, STEPS) == 1.25 and SCALE.next_step(0.9999999, -1, STEPS) == 0.75, "float rounding does not make a size its own neighbor")
	_check(SCALE.next_step(3.0, 1, STEPS) == 3.0, "nothing above the largest size")
	_check(SCALE.next_step(0.5, -1, STEPS) == 0.5, "nothing below the smallest size")
	_check(SCALE.next_step(1.1, 1, STEPS) == 1.25 and SCALE.next_step(1.1, -1, STEPS) == 1.0, "a size between two steps goes to the one in that direction")
	await process_frame # the theming needs the window
	var layout: GDScript = load("res://BrainVisualizer/UI/UserLayout.gd")
	var saved: float = layout.read("interface", "scale_factor", 0.0) # stepping saves the size, so the user's is put back
	_check(_test_stepping(), "the stepping test stopped before its end")
	layout.write("interface", "scale_factor", saved) # here, so a script error in the test cannot skip it
	if _failures > 0:
		quit(1)
		return
	print("interface scale: PASS")
	quit(0)


## Steps a real [InterfaceTheming] across 0.625, which the theme's own scale reads as 0.5.
func _test_stepping() -> bool:
	var ui: Node = load("res://BrainVisualizer/UI/UIManager.gd").new()
	var version := Control.new()
	version.name = "VersionLabel"
	ui.add_child(version)
	var theming: Node = ui.theming
	root.add_child(theming)
	theming._find_possible_scales()
	theming.request_user_theme_scale(0.5, theming.THEME_COLORS.DARK)
	var walked: Array[float] = []
	for direction: int in [1, 1, -1, -1]:
		theming.step_user_theme_scale(direction)
		walked.append(theming.loaded_size)
	_check(walked == [0.625, 0.75, 0.625, 0.5], "stepping up and down across 0.625 went %s" % [walked])
	theming.free()
	ui.free()
	return true


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failures += 1
