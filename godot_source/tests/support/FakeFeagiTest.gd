extends Node
## Base of the tests that drive Brain Visualizer's own windows against FakeFeagi. No real FEAGI is contacted:
## the main scene is added without its script, so it never looks for one, and the API points at the fake.

const FakeFeagi := preload("res://tests/support/FakeFeagi.gd")

var feagi: FakeFeagi
var root: BrainRegion
var _failures: int = 0


func boot() -> bool:
	feagi = FakeFeagi.new()
	add_child(feagi)
	var url: String = feagi.start()
	if url.is_empty():
		check("the fake FEAGI listens", false, "no loopback port")
		return false
	var main: Node = load("res://BrainVisualizer/BrainVisualizer.tscn").instantiate()
	var settings: FeagiGeneralSettings = main.FEAGI_configuration
	main.set_script(null)
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().current_scene = main
	FeagiCore.load_FEAGI_settings(settings)
	FeagiCore.network.http_API.setup(url, PackedStringArray(["Content-Type: application/json"]))
	FeagiCore._genome_load_state = FeagiCore.GENOME_LOAD_STATE.GENOME_READY
	FeagiCore.feagi_local_cache.brain_regions.FEAGI_load_all_regions_and_establish_relations_and_calculate_area_region_mapping(
		{"root": {"title": "Root", "coordinate_2d": [0, 0], "coordinate_3d": [0, 0, 0], "regions": [], "areas": []}})
	root = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[&"root"]
	await settle()
	return true


## Waits until no request has been open for a moment.
func settle() -> void:
	var quiet_since: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - quiet_since < 400:
		await get_tree().process_frame
		if feagi.busy():
			quiet_since = Time.get_ticks_msec()
		else:
			quiet_since = maxi(quiet_since, feagi.last_traffic_msec)


func check(label: String, passed: bool, detail: Variant = "") -> void:
	if passed:
		print("PASS %s" % label)
	else:
		_failures += 1
		print("FAIL %s | %s" % [label, detail])


func exit_code() -> int:
	print("%d check(s) failed" % _failures)
	return 0 if _failures == 0 else 1


## Text of the notifications raised so far.
func notices() -> String:
	var found: PackedStringArray = []
	for card in BV.NOTIF.get_children():
		for label in card.find_children("*", "Label", true, false) + card.find_children("*", "RichTextLabel", true, false):
			found.append(String(label.text))
	return " | ".join(found)


func window_of(window_name: StringName) -> Variant:
	var window: Variant = BV.WM.loaded_windows.get(window_name)
	return window if is_instance_valid(window) and not window.is_queued_for_deletion() else null


func add_area(id: StringName, area_name: StringName) -> AbstractCorticalArea:
	var cache := FeagiCore.feagi_local_cache.cortical_areas
	cache.FEAGI_add_custom_cortical_area(id, area_name, Vector3i(10, 10, 10), Vector3i(4, 1, 1), false, Vector2i.ZERO, root)
	return cache.available_cortical_areas[id]


func add_classifier(id: StringName, classifier_name: String, region: BrainRegion = null) -> GenomeClassifier:
	var classifier := GenomeClassifier.from_feagi_dict({"classifier_id": id, "name": classifier_name}, region if region != null else root)
	FeagiCore.feagi_local_cache.classifiers[id] = classifier
	feagi.classifiers.append({"classifier_id": String(id), "name": classifier_name, "parent_region_id": String(classifier.current_parent_region.region_ID)})
	return classifier
