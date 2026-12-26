extends RefCounted


class Screen extends RefCounted:
	var shown: Array[String] = []
	func show_shutdown_screen() -> void:
		await Engine.get_main_loop().process_frame
	func update_shutdown_status(text: String) -> void:
		shown.append(text)
		await Engine.get_main_loop().process_frame


class Embedded extends RefCounted:
	var stopped := 0
	func shutdown() -> void:
		stopped += 1


static func run() -> int:
	var failed := 0
	var screen := Screen.new()
	var feagi := Embedded.new()
	ShutdownManager.register_ui_manager(screen)
	ShutdownManager.register_embedded_instance(feagi)
	ShutdownManager.request_shutdown()
	failed += _check("FEAGI is stopped before the call returns", feagi.stopped == 1)
	failed += _check("nothing was shown", screen.shown.is_empty())
	failed += _check("and it is over", not ShutdownManager._shutdown_in_progress)
	ShutdownManager.register_embedded_instance(feagi)
	var over: Array[int] = [0]
	ShutdownManager.shutdown_completed.connect(func() -> void: over[0] += 1)
	await ShutdownManager.request_shutdown_async()
	failed += _check("the normal one stops FEAGI too", feagi.stopped == 2 and over[0] == 1)
	failed += _check("and shows each step", screen.shown.has("Stopping embedded FEAGI...") and screen.shown.back() == "Shutdown complete!")
	await ShutdownManager.request_shutdown_async()
	failed += _check("asked again, it does nothing", feagi.stopped == 2 and over[0] == 1)
	failed += _check("quitting has no code that deletes files", not _deletes_files("res://Autoload/ShutdownManager.gd"))
	return 1 if failed > 0 else 0


## Read from the code, because the deleting there once was did nothing when run from the editor, as tests are.
static func _deletes_files(script_path: String) -> bool:
	var code := FileAccess.get_file_as_string(script_path)
	return code.is_empty() or code.contains("DirAccess") or code.contains(".remove") or code.contains("move_to_trash")


static func _check(what: String, ok: bool) -> int:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	return 0 if ok else 1
