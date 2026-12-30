extends SceneTree
## Firing must never flash: a neuron goes dark at most three times a second, and many that stop at once fade out.

const Fade = preload("res://addons/UI_BrainMonitor/Firing/UI_BrainMonitor_FiringFade.gd")
const FADE_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/NeuronFiringFade.gdshader")
const FLASHES_A_SECOND: float = 3.0
const BIGGEST_STEP: float = 0.15 ## Of the brightness, from one frame to the next

var _failed: bool = false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var sink: Script = load("res://addons/FeagiCoreIntegration/FeagiCore/Networking/Visualization/FEAGIVisualizationSink.gd")
	_check(sink.SHOWN_MS >= 1000.0 / FLASHES_A_SECOND, "a neuron can go dark more than three times a second")
	_check(Fade.is_flash(16000, 0) and Fade.is_flash(16000, 12000), "a large part that stops at once counts as a flash")
	_check(not Fade.is_flash(16000, 15900) and not Fade.is_flash(30, 0) and not Fade.is_flash(0, 16000), "small changes and new firing are no flash")

	var seen: Array[float] = []
	var fade := Fade.new(MultiMesh.new(), ShaderMaterial.new(), func(strength: float) -> void: seen.append(strength))
	var old := MultiMesh.new()
	var free := fade.multimesh
	_check(fade.start(old) == free and fade.multimesh == old and fade.visible, "the old firing is what fades")
	for frame in 200:
		if fade.is_running:
			fade.advance(1.0 if frame == 5 else 1.0 / 60.0) # one very slow frame
	_check(not fade.is_running and not fade.visible, "it ends")
	_check(seen[0] == 1.0 and seen[-1] == 0.0, "from full to nothing")
	for index in range(1, seen.size()):
		_check(seen[index] <= seen[index - 1] and seen[index - 1] - seen[index] < BIGGEST_STEP, "no jump at step %d" % index)
	fade.free()
	_check(FADE_SHADER.code.contains("strength"), "the shader fades")
	print("Firing fade: %s" % ("FAILED" if _failed else "all passed"))
	quit(1 if _failed else 0)


func _check(good: bool, what: String) -> void:
	if not good:
		_failed = true
		push_error(what)
