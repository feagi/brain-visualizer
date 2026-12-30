extends SceneTree
## BV opens where it was, also after Windows numbers the monitors anew, and never where nobody can reach it.

const WindowState = preload("res://Autoload/WindowStateManager.gd")


func _init() -> void:
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 1920, 1040), Rect2i(-2560, 0, 2560, 1400)]
	var fails := 0
	for case: Array in [
		[Rect2i(100, 100, 1600, 900), true, "on the main monitor"],
		[Rect2i(-2000, 200, 1600, 900), true, "on the one to the left"],
		[Rect2i(-300, 50, 1600, 900), true, "across two"],
		[Rect2i(3000, 100, 1600, 900), false, "on a monitor that is gone"],
		[Rect2i(100, -900, 1600, 900), false, "title bar above the screen"],
		[Rect2i(1900, 100, 1600, 900), false, "only a sliver to grab"],
		[Rect2i(-32000, -32000, 1600, 900), false, "where Windows keeps minimized ones"],
	]:
		if WindowState.can_be_reached(case[0], monitors) != case[1]:
			fails += 1
			push_error("FAIL: %s" % case[2])
	print("PASS" if fails == 0 else "FAIL")
	quit(1 if fails > 0 else 0)
