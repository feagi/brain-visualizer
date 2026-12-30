extends SceneTree
## FEAGI refuses a change of coding that names a signage other than Percentage or Boolean, so BV says "Not Applicable" there.
## Run: godot --headless --path godot_source -s res://addons/FeagiCoreIntegration/FeagiCore/Requests/test_signage_for_feagi.gd


func _initialize() -> void:
	await process_frame
	var area_requests: GDScript = load("res://addons/FeagiCoreIntegration/FeagiCore/Requests/AreaRequests.gd")
	var expected := {"Misc": "Not Applicable", "Cartesian Plane": "Not Applicable", "Pose Estimation": "Not Applicable", "Not Applicable": "Not Applicable",
		"Boolean": "Boolean", "Percentage Signed": "Percentage Signed", "Percentage Unsigned": "Percentage Unsigned"}
	var wrong := 0
	for signage: String in expected:
		var sent := {"coding_signage": signage, "coding_behavior": "Incremental"}
		area_requests._use_feagis_names(sent)
		if sent != {"coding_signage": expected[signage], "coding_behavior": "Incremental"}:
			push_error("%s is sent as %s" % [signage, sent])
			wrong += 1
	if wrong == 0:
		print("signage for FEAGI: PASS")
	quit(1 if wrong > 0 else 0)
