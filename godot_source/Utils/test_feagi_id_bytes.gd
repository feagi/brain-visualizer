extends SceneTree
## IDs in standard base64 and in the URL safe form give the same bytes.
## godot --headless --path godot_source --script res://Utils/test_feagi_id_bytes.gd

var _checks := 0
var _failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	# The area class reads the FeagiCore autoload, so it is loaded once the autoloads are there
	await process_frame
	var area_class = load("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/CorticalAreas/AbstractCorticalArea.gd")
	# Two area IDs a new FEAGI gave, one with "_" and one with "-", and two of today's form
	for id in ["AQA1C_l2hTE=", "AQDpA_N4x-g=", "AQBXKFV5lPc=", "X19fcG93ZXI=", "aXN2aQkAAAA="]:
		var standard: String = id.replace("-", "+").replace("_", "/")
		_check("%s gives 8 bytes" % id, FEAGIUtils.id_to_bytes(id).size() == 8)
		_check("%s matches its standard form" % id, FEAGIUtils.id_to_bytes(id) == Marshalls.base64_to_raw(standard))
	_check("power still reads as its name", area_class._utf8_label_from_base64_cortical_token("X19fcG93ZXI=") == "___power")

	# An agent ID: instance (4), manufacturer (20), name (20), version (4)
	var bytes := PackedByteArray([251, 239, 190, 255])
	for text in ["Neuraville", "arm????>>>>"]:
		var part: PackedByteArray = text.to_ascii_buffer()
		part.resize(20)
		bytes.append_array(part)
	bytes.append_array(PackedByteArray([1, 0, 0, 0]))
	var standard := Marshalls.raw_to_base64(bytes)
	var url_safe := standard.replace("+", "-").replace("/", "_")
	_check("the agent ID holds both - and _", url_safe.contains("-") and url_safe.contains("_"))
	for id in [standard, url_safe]:
		_check("agent name from %s" % id.left(12), FEAGIUtils.decode_agent_name_from_id(id) == "arm????>>>>")
		_check("an ID is not taken as a name", FEAGIUtils.resolve_agent_display_name(id, id) == "arm????>>>>")
	_check("a long name with _ stays a name", FEAGIUtils.resolve_agent_display_name("my_robot_arm_controller_1", url_safe) == "my_robot_arm_controller_1")

	print("%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)

func _check(label: String, passed: bool) -> void:
	_checks += 1
	if not passed:
		_failed += 1
		print("FAILED: " + label)
