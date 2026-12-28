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
	if _failures > 0:
		quit(1)
		return
	print("interface scale: PASS")
	quit(0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failures += 1
