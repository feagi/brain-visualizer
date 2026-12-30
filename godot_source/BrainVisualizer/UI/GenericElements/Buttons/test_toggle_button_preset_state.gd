extends SceneTree
## ToggleButton keeps pressed state set before it enters the tree.
## Run: python3 tests/run_godot_tests.py -k test_toggle_button_preset_state


func _initialize() -> void:
	process_frame.connect(_run_tests, CONNECT_ONE_SHOT) # autoloads exist from here on


func _run_tests() -> void:
	var ToggleScript: GDScript = load("res://BrainVisualizer/UI/GenericElements/Buttons/ToggleButton.gd")
	var toggle = ToggleScript.new()
	toggle.enable_autoscaling_with_theme = false # avoids the BV autoload
	toggle.set_toggle_no_signal(true)
	root.add_child(toggle)
	await process_frame
	if not toggle.button_pressed or toggle.texture_normal != ToggleScript.TEX_ENABLED_ON:
		push_error("ToggleButton lost pressed state set before add_child")
		quit(1)
		return
	print("ToggleButton preset state test: PASS")
	quit(0)
