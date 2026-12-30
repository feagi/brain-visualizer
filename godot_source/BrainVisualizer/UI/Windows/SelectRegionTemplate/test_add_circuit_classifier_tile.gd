extends SceneTree
## Classifier is an Integrated Circuit on the Add Circuit window, not a packaged genome.
## Run: godot --headless -s res://BrainVisualizer/UI/Windows/SelectRegionTemplate/test_add_circuit_classifier_tile.gd

const SCRIPT_PATH := "res://BrainVisualizer/UI/Windows/SelectRegionTemplate/WindowSelectRegionTemplate.gd"


func _initialize() -> void:
	var source := FileAccess.get_file_as_string(SCRIPT_PATH)
	var failures: int = 0
	if source.find("const INTEGRATED_CIRCUIT_MARK") < 0 or source.find("\"IC\"") < 0:
		push_error("The classifier row must be marked IC")
		failures += 1
	if source.find("A custom circuit you configure") < 0 or source.find("genomes or connectomes") < 0:
		push_error("The classifier row's tooltip must say you configure it, and that the others are genomes or connectomes")
		failures += 1
	if source.find("const HUB_URL: String = \"https://hub.brainsforrobots.com\"") < 0 or source.find("OS.shell_open(HUB_URL)") < 0:
		push_error("Add Circuit footer must open hub.BrainsForRobots.com in the browser")
		failures += 1
	if source.find("prefix.get_theme_font_size(\"font_size\")") < 0 or source.find("_footer_link.add_theme_font_size_override(\"font_size\", size)") < 0:
		push_error("Hub link must use the footer label font size")
		failures += 1
	var scene := FileAccess.get_file_as_string("res://BrainVisualizer/UI/Windows/SelectRegionTemplate/WindowSelectRegionTemplate.tscn")
	if scene.find("HubLink") < 0 or scene.find("hub.BrainsForRobots.com") < 0:
		push_error("Add Circuit footer must show hub.BrainsForRobots.com as a link")
		failures += 1
	if source.find(".z_index") >= 0:
		push_error("The classifier row must stay in the window draw order")
		failures += 1
	var populate_at: int = source.find("func _populate")
	var manifest_at: int = source.find("_add_packaged_circuits()", populate_at)
	var classifier_at: int = source.find("CLASSIFIER_ICON)", populate_at)
	if populate_at < 0 or manifest_at < 0 or classifier_at < manifest_at:
		push_error("The classifier row must be added after the packaged circuits")
		failures += 1
	var opener_at: int = source.find("func _open_create_classifier")
	var next_func: int = source.find("\nfunc ", opener_at + 1)
	if opener_at < 0 or next_func < 0:
		push_error("Classifier opener is missing")
		failures += 1
	else:
		var body: String = source.substr(opener_at, next_func - opener_at)
		if body.find("spawn_create_classifier_for_region") < 0:
			push_error("The classifier row must open the classifier editor")
			failures += 1
		if body.find("_upload_circuit") >= 0 or body.find("request_amalgamation") >= 0:
			push_error("Classifier must not be uploaded as a packaged genome")
			failures += 1
	if failures == 0:
		print("Add Circuit classifier tests: PASS")
		quit(0)
		return
	push_error("Add Circuit classifier tests: FAIL (%d)" % failures)
	quit(1)
