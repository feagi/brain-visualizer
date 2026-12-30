extends SceneTree
## A text field keeps its keys while someone types in it, and gives them back after Enter although it still has the focus.

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var failures := 0
	var line := LineEdit.new()
	root.add_child(line)
	line.grab_focus()
	line.edit()
	for step in [["while typing", true], ["after Enter", false]]:
		if step[1] == false:
			var enter := InputEventKey.new()
			enter.keycode = KEY_ENTER
			enter.pressed = true
			root.push_input(enter)
		var focused := root.gui_get_focus_owner()
		if focused != line or GenomeHistory.focus_blocks_history_shortcut(focused) != step[1]:
			failures += 1
			push_error("FAIL: %s, focus %s" % [step[0], focused])
	quit(1 if failures > 0 else 0)
