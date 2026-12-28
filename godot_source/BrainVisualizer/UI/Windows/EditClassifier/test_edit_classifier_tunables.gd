extends SceneTree
## Edit Classifier tunable expander contract.
## Avoids instantiating WindowEditClassifier (BaseDraggableWindow needs BV autoload).
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Windows/EditClassifier/test_edit_classifier_tunables.gd

const Tunables = preload("res://BrainVisualizer/UI/Windows/EditClassifier/EditClassifierTunables.gd")


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var failures: int = 0
	failures += _test_three_section_titles()
	failures += _test_memory_keys_match_cortical_details()
	failures += _test_associative_keys()
	failures += _test_memory_payload_filters_unknown_keys()
	failures += _test_associative_overrides_keep_existing_rule()
	failures += _test_collapsible_prefab_matches_cortical_details()
	failures += _test_section_open_state_survives_rebuild()
	failures += _test_toggle_ignores_source_texture_size()
	failures += _test_window_fits_content_inside_available_height()
	failures += _test_memory_count_matches_cortical_details()
	failures += _test_numeric_defaults_are_one()
	failures += _test_class_memory_firing_threshold()
	failures += _test_every_setting_has_a_tooltip()
	failures += _test_reward_labels_stay_off_peripheral_terms()
	failures += _test_tooltips_wrap_to_a_column()
	failures += _test_help_opens_classifier_guide_section()
	failures += _test_shared_area_choice_keeps_dropdowns_aligned()
	failures += _test_area_dropdowns_open_explorer()
	failures += _test_sources_split_by_sign()
	failures += _test_empty_sources_default_to_answer_modulators()
	failures += _test_sources_change_ignores_order()
	failures += _test_bursts_to_remember()
	if failures == 0:
		print("Edit classifier tunable tests: PASS")
		quit(0)
	else:
		push_error("Edit classifier tunable tests: FAIL (%d)" % failures)
		quit(1)


func _test_three_section_titles() -> int:
	var titles: PackedStringArray = Tunables.section_titles()
	if titles.size() != 4:
		push_error("edit classifier must have exactly four tunable sections")
		return 1
	if titles[0] != "Sample Memory Area":
		push_error("first section must be Sample Memory Area")
		return 1
	if titles[1] != "Class Memory Area":
		push_error("second section must be Class Memory Area")
		return 1
	if titles[2] != "Associative Memory Parameters":
		push_error("third section must be Associative Memory Parameters")
		return 1
	if titles[3] != Tunables.SECTION_REWARD or Tunables.SECTION_REWARD != "Reward Training":
		push_error("fourth section must be Reward Training")
		return 1
	return 0


func _test_memory_keys_match_cortical_details() -> int:
	var keys: PackedStringArray = Tunables.memory_feagi_keys()
	for required in ["neuron_init_lifespan", "neuron_lifespan_growth_rate", "neuron_longterm_mem_threshold", "temporal_depth", "mp_learning_enabled"]:
		if not keys.has(required):
			push_error("memory section missing cortical-details key %s" % required)
			return 1
	if keys.has("neuron_fire_threshold") or keys.has("cortical_id"):
		push_error("memory sections must not expose class-input firing keys")
		return 1
	return 0


func _test_class_memory_firing_threshold() -> int:
	var class_specs: Array[Dictionary] = Tunables.memory_specs_for_section(Tunables.SECTION_CLASS_MEMORY)
	var kernel_specs: Array[Dictionary] = Tunables.memory_specs_for_section(Tunables.SECTION_KERNEL_MEMORY)
	if class_specs.size() != kernel_specs.size() + 1 or kernel_specs.size() != Tunables.MEMORY_FIELD_SPECS.size():
		push_error("only class memory may add Firing Threshold")
		return 1
	var spec: Dictionary = class_specs[class_specs.size() - 1]
	if String(spec["key"]) != "neuron_fire_threshold" or String(spec["label"]) != "Firing Threshold" or String(spec["kind"]) != "float":
		push_error("class memory must expose a float Firing Threshold on neuron_fire_threshold")
		return 1
	if String(spec.get("tooltip", "")).is_empty() or float(spec.get("min", -1.0)) != 0.0:
		push_error("Firing Threshold needs a tooltip and min 0")
		return 1
	# Load: a stored 0 or a decimal is kept, null falls back to 0.
	if float(Tunables.numeric_or_default(0.0, spec)) != 0.0 or float(Tunables.numeric_or_default(2.5, spec)) != 2.5:
		push_error("Firing Threshold must keep 0 and decimals")
		return 1
	if float(Tunables.numeric_or_default(null, spec)) != 0.0:
		push_error("missing Firing Threshold must load as 0")
		return 1
	# Save: same payload as the other class memory tunables.
	var payload: Dictionary = Tunables.memory_update_payload({
		"neuron_init_lifespan": 40,
		"neuron_fire_threshold": 2.5,
		"cortical_id": "drop",
	}, class_specs)
	if payload.size() != 2 or float(payload.get("neuron_fire_threshold", -1.0)) != 2.5 or payload.get("neuron_init_lifespan", 0) != 40:
		push_error("class memory payload must carry neuron_fire_threshold with the other tunables")
		return 1
	if Tunables.memory_update_payload({"neuron_fire_threshold": 2.5}, kernel_specs).has("neuron_fire_threshold"):
		push_error("sample memory payload must not carry neuron_fire_threshold")
		return 1
	return 0


func _test_every_setting_has_a_tooltip() -> int:
	for spec in Tunables.MEMORY_FIELD_SPECS:
		if String(spec.get("tooltip", "")).is_empty():
			push_error("memory field %s needs a tooltip" % String(spec["key"]))
			return 1
	for spec in Tunables.CLASS_MEMORY_EXTRA_FIELD_SPECS:
		if String(spec.get("tooltip", "")).is_empty():
			push_error("class memory field %s needs a tooltip" % String(spec["key"]))
			return 1
	for spec in Tunables.ASSOCIATIVE_FIELD_SPECS:
		if String(spec.get("tooltip", "")).is_empty():
			push_error("associative field %s needs a tooltip" % String(spec["key"]))
			return 1
	for title in Tunables.section_titles():
		if Tunables.section_tooltip(title).is_empty():
			push_error("section %s needs a tooltip" % title)
			return 1
	for label in ["Classifier ID", "Sample Inputs", "Class Outputs", "Error Area", "Correct Area", "Learn from right/wrong answers", "Correct answer from", "Answer delay (bursts)", "Learn only while this fires", "Confidence output", "Reward", "Punishment"]:
		if Tunables.setting_tooltip(label).is_empty():
			push_error("setting %s needs a tooltip" % label)
			return 1
	return 0


func _test_reward_labels_stay_off_peripheral_terms() -> int:
	for label in ["Correct answer from", "Learn only while this fires", "Confidence output", "Answer delay (bursts)"]:
		var text: String = label.to_lower()
		if text.contains("opu") or text.contains("ipu") or text.contains("line") or text.contains("feedback"):
			push_error("reward label uses a mixed term: %s" % label)
			return 1
	return 0


func _test_tooltips_wrap_to_a_column() -> int:
	var wrapped: String = Tunables.wrap_tooltip("Answer area carries the correct class for the scanning instance being graded and a quiet area is not pain.")
	if not wrapped.contains("\n"):
		push_error("long tooltips must break onto more than one line")
		return 1
	for line in wrapped.split("\n"):
		if line.length() > Tunables.TOOLTIP_COLUMNS:
			push_error("tooltip line is wider than the column: %s" % line)
			return 1
	var kept: String = Tunables.wrap_tooltip("Short tip.")
	if kept != "Short tip.":
		push_error("short tooltips must stay on one line")
		return 1
	return 0


func _test_associative_keys() -> int:
	var keys: PackedStringArray = Tunables.associative_feagi_keys()
	for required in ["plasticity_window", "plasticity_constant", "ltp_multiplier", "ltd_multiplier", "synaptic_delay_bursts"]:
		if not keys.has(required):
			push_error("associative section missing key %s" % required)
			return 1
	if keys.has("morphology_id") or keys.has("morphology_scalar"):
		push_error("associative tunables must not retarget morphology structure")
		return 1
	return 0


func _test_memory_payload_filters_unknown_keys() -> int:
	var payload: Dictionary = Tunables.memory_update_payload({
		"neuron_init_lifespan": 40,
		"temporal_depth": 3,
		"cortical_id": "should-drop",
		"neuron_fire_threshold": 99,
	})
	if payload.get("neuron_init_lifespan", 0) != 40:
		push_error("payload must keep lifespan")
		return 1
	if payload.get("temporal_depth", 0) != 3:
		push_error("payload must keep temporal_depth")
		return 1
	if payload.has("cortical_id") or payload.has("neuron_fire_threshold"):
		push_error("payload must drop non-memory keys")
		return 1
	return 0


func _test_associative_overrides_keep_existing_rule() -> int:
	var existing: Dictionary = {
		"morphology_id": "associative_memory",
		"morphology_scalar": [1, 1, 1],
		"postSynapticCurrent_multiplier": 1.0,
		"plasticity_flag": true,
		"plasticity_constant": 1.0,
		"ltp_multiplier": 1.0,
		"ltd_multiplier": 1.0,
		"plasticity_window": 3,
		"synaptic_delay_bursts": 1,
	}
	var patched: Dictionary = Tunables.apply_associative_overrides(existing, {
		"plasticity_window": 7,
		"plasticity_constant": 2,
		"ltp_multiplier": 3,
		"ltd_multiplier": 4,
	})
	if patched.get("morphology_id", "") != "associative_memory":
		push_error("associative apply must keep morphology_id")
		return 1
	if patched.get("synaptic_delay_bursts", 0) != 1:
		push_error("associative apply must keep structural mapping fields")
		return 1
	if int(patched.get("plasticity_window", 0)) != 7:
		push_error("associative apply must write plasticity_window")
		return 1
	if float(patched.get("plasticity_constant", 0.0)) != 2.0:
		push_error("associative apply must write plasticity_constant")
		return 1
	if not bool(patched.get("plasticity_flag", false)):
		push_error("associative apply must keep plasticity on")
		return 1
	return 0


func _test_collapsible_prefab_matches_cortical_details() -> int:
	var prefab: PackedScene = load("res://BrainVisualizer/UI/GenericElements/Collapsable/VerticalCollapsibleHiding.tscn")
	if prefab == null:
		push_error("VerticalCollapsibleHiding prefab missing")
		return 1
	for title in Tunables.section_titles():
		var section: VerticalCollapsibleHiding = prefab.instantiate()
		section.section_text = StringName(title)
		section.start_open = false
		root.add_child(section)
		var title_label: Label = section.get_node("VerticalCollapsible/HBoxContainer/Section_Title")
		title_label.text = title
		if title_label.text != title:
			push_error("collapsible title was not applied")
			section.queue_free()
			return 1
		if section.is_open:
			push_error("tunable sections must start collapsed")
			section.queue_free()
			return 1
		if section.get_control() == null:
			push_error("collapsible must expose PutThingsHere for tunable fields")
			section.queue_free()
			return 1
		section.queue_free()
	return 0


## Mirrors WindowEditClassifier._add_collapsible: start_open from the remembered map, toggles write back.
func _build_remembered_section(title: String) -> VerticalCollapsibleHiding:
	var prefab: PackedScene = load("res://BrainVisualizer/UI/GenericElements/Collapsable/VerticalCollapsibleHiding.tscn")
	var section: VerticalCollapsibleHiding = prefab.instantiate()
	section.section_text = StringName(title)
	section.start_open = Tunables.is_section_open(title)
	root.add_child(section)
	section.toggled.connect(func(open: bool) -> void: Tunables.remember_section_open(title, open))
	return section


func _test_section_open_state_survives_rebuild() -> int:
	Tunables.reset_remembered_sections()
	var first: Array[VerticalCollapsibleHiding] = []
	for title in Tunables.section_titles():
		first.append(_build_remembered_section(title))
	var titles: PackedStringArray = Tunables.section_titles()
	first[1].is_open = true
	first[3].is_open = true
	first[3].is_open = false
	for section in first:
		section.queue_free()
	var rebuilt: Array[VerticalCollapsibleHiding] = []
	for title in titles:
		rebuilt.append(_build_remembered_section(title))
	var failures: int = 0
	for i in titles.size():
		if rebuilt[i].is_open != (i == 1):
			push_error("section %s open state wrong after rebuild" % titles[i])
			failures += 1
		rebuilt[i].queue_free()
	Tunables.reset_remembered_sections()
	return failures


func _test_toggle_ignores_source_texture_size() -> int:
	var toggle := TextureButton.new()
	Tunables.configure_theme_toggle(toggle)
	if not toggle.ignore_texture_size:
		push_error("memory toggle must ignore the 486x256 source art")
		return 1
	if toggle.stretch_mode != TextureButton.STRETCH_SCALE:
		push_error("memory toggle must scale into the theme rect")
		return 1
	if toggle.custom_minimum_size.x != 60 or toggle.custom_minimum_size.y != 0:
		push_error("memory toggle must use the cortical-details minimum size")
		return 1
	if toggle.theme_type_variation != &"ToggleButton":
		push_error("memory toggle must use the ToggleButton theme variation")
		return 1
	return 0


func _test_window_fits_content_inside_available_height() -> int:
	# viewport 1000, top bar ends at 48, HUD is 44 + 10*2 + 8 = 72. Available = 880.
	var available: int = Tunables.available_window_height(1000, 48, 44, 10)
	if available != 880:
		push_error("available height must sit between the top bar and the bottom HUD")
		return 1
	if Tunables.fitted_window_height(420, available) != 420:
		push_error("collapsed window must stay at content height")
		return 1
	if Tunables.fitted_window_height(1400, available) != 880:
		push_error("expanded window must stop at the usable BV height")
		return 1
	if Tunables.fitted_window_top(200, 420, 48, 928) != 200:
		push_error("a fitting window must keep its current top")
		return 1
	if Tunables.fitted_window_top(700, 420, 48, 928) != 508:
		push_error("a window that would pass the HUD must move up")
		return 1
	return 0


func _test_memory_count_matches_cortical_details() -> int:
	if Tunables.memory_neuron_total(1, 0) != 1:
		push_error("memory total must be short-term plus long-term, never a stale separate count")
		return 1
	if Tunables.memory_count_display(Tunables.memory_neuron_total(1, 0), 1, 0) != "1 (ST: 1 | LT: 0)":
		push_error("one short-term neuron must display as 1 (ST: 1 | LT: 0), not 0")
		return 1
	if Tunables.memory_count_display(12, 4, 8) != "12 (ST: 4 | LT: 8)":
		push_error("memory count must show total with short-term and long-term suffix")
		return 1
	if Tunables.memory_count_display(1500, 1000, 500) != "1.5K (ST: 1K | LT: 500)":
		push_error("memory count must compact thousands the same way as cortical details")
		return 1
	if Tunables.memory_count_tooltip(1200, 200, 1000) != "Total neurons: 1,200\nShort-term neurons: 200\nLong-term neurons: 1,000":
		push_error("memory count tooltip must spell out the three counts")
		return 1
	return 0


func _test_numeric_defaults_are_one() -> int:
	for spec in Tunables.MEMORY_FIELD_SPECS:
		if String(spec.get("kind", "int")) == "bool":
			continue
		if int(spec.get("min", 0)) < 1:
			push_error("%s must not allow 0" % String(spec["key"]))
			return 1
		if int(Tunables.spec_numeric_default(spec)) != 1:
			push_error("%s default must be 1" % String(spec["key"]))
			return 1
		if int(Tunables.numeric_or_default(0, spec)) != 1:
			push_error("%s must treat 0 as the default of 1" % String(spec["key"]))
			return 1
	for spec in Tunables.ASSOCIATIVE_FIELD_SPECS:
		if float(Tunables.spec_numeric_default(spec)) != 1.0:
			push_error("%s default must be 1" % String(spec["key"]))
			return 1
		if float(Tunables.numeric_or_default(0, spec)) != 1.0:
			push_error("%s must treat 0 as the default of 1" % String(spec["key"]))
			return 1
		if String(spec["kind"]) != "int" and int(spec.get("decimals", 3)) != 0:
			push_error("%s must be a whole number, FEAGI refuses fractions" % String(spec["key"]))
			return 1
		if String(spec["key"]) in ["plasticity_window", "synaptic_delay_bursts"] and int(spec.get("min", 0)) < 1:
			push_error("%s must not allow 0" % String(spec["key"]))
			return 1
		if String(spec["key"]) in ["ltp_multiplier", "ltd_multiplier"] and [spec.get("min"), spec.get("max")] != [-128, 127]:
			push_error("%s must stay within -128 to 127" % String(spec["key"]))
			return 1
	if int(Tunables.numeric_or_default(-3, Tunables.ASSOCIATIVE_FIELD_SPECS[2])) != -3:
		push_error("associative values must keep an explicit non-zero value")
		return 1
	if int(Tunables.numeric_or_default(9, Tunables.MEMORY_FIELD_SPECS[0])) != 9:
		push_error("memory ints must keep an explicit non-zero value")
		return 1
	return 0


func _test_help_opens_classifier_guide_section() -> int:
	if Tunables.CLASSIFIER_GUIDE_FILE != "integrated_circuits.md":
		push_error("classifier help must open the integrated circuits guide")
		return 1
	if Tunables.CLASSIFIER_GUIDE_HEADING != "Edit a Classifier":
		push_error("classifier help must open the Edit a Classifier section")
		return 1
	var guide_path := "res://BrainVisualizer/Guides/" + Tunables.CLASSIFIER_GUIDE_FILE
	if not FileAccess.file_exists(guide_path):
		push_error("classifier guide file is missing: %s" % guide_path)
		return 1
	var guide := FileAccess.open(guide_path, FileAccess.READ)
	if guide == null:
		push_error("classifier guide file could not be read")
		return 1
	var text := guide.get_as_text()
	guide.close()
	if not text.contains("## " + Tunables.CLASSIFIER_GUIDE_HEADING):
		push_error("integrated circuits guide is missing the Edit a Classifier section")
		return 1
	if not text.contains("Learn from right/wrong answers"): # the rows with the area explorer button are hidden
		push_error("classifier guide must describe reward training as the window shows it")
		return 1
	return 0


func _test_shared_area_choice_keeps_dropdowns_aligned() -> int:
	if Tunables.cortical_area_choice_label("vision", Vector3i(2, 3, 1)) != "vision 2x3x1":
		push_error("area dropdown label must be name plus voxel size")
		return 1
	if Tunables.AREA_EXPLORER_BUTTON_TOOLTIP.is_empty():
		push_error("area explorer button needs a tooltip")
		return 1
	var ids: Array[StringName] = [&""]
	var first := OptionButton.new()
	var second := OptionButton.new()
	first.add_item("None")
	second.add_item("None")
	var options: Array = [first, second]
	if Tunables.ensure_shared_area_choice(ids, &"", "unused", options) != -1:
		push_error("an empty area id must not be added")
		return 1
	if Tunables.ensure_shared_area_choice(ids, &"outside", "outside 4x4x1", options) != 1:
		push_error("an area outside the current list must be appended")
		return 1
	if first.item_count != 2 or second.item_count != 2 or ids.size() != 2:
		push_error("shared area dropdowns must stay the same length")
		return 1
	if Tunables.ensure_shared_area_choice(ids, &"outside", "outside 4x4x1", options) != 1:
		push_error("picking the same area again must keep its index")
		return 1
	if first.item_count != 2:
		push_error("a repeated area pick must not duplicate the dropdown item")
		return 1
	return 0


func _test_area_dropdowns_open_explorer() -> int:
	var source := FileAccess.get_file_as_string("res://BrainVisualizer/UI/Windows/EditClassifier/WindowEditClassifier.gd")
	if source.is_empty():
		push_error("classifier editor script could not be read")
		return 1
	for label in ["Correct answer from", "Learn only while this fires", "Confidence output"]:
		if not source.contains('_labeled_cortical_area("%s"' % label):
			push_error("%s must use the explorer edit icon" % label)
			return 1
	if source.contains('_labeled_cortical_area("Parent Circuit"'):
		push_error("Parent Circuit is not a cortical area dropdown")
		return 1
	if not source.contains("config_for_single_cortical_area_selection"):
		push_error("area edit icon must open single-area Cortical Area Explorer")
		return 1
	if not source.contains("get_root_region"):
		push_error("area explorer must start at the root circuit")
		return 1
	if load("res://BrainVisualizer/UI/Windows/EditClassifier/WindowEditClassifier.gd") == null:
		push_error("classifier editor script failed to parse")
		return 1
	return 0


func _test_sources_split_by_sign() -> int:
	var ids: Array[String] = ["joy", "ouch", "unknown", "flat"]
	var split: Dictionary = Tunables.split_sources_by_sign(ids, {"joy": 100.0, "ouch": -50.0, "flat": 0.0})
	if split["reward"] != ["joy", "unknown", "flat"] or split["punishment"] != ["ouch"]:
		push_error("negative modulators belong to Punishment, everything else to Reward, got %s" % str(split))
		return 1
	return 0


func _test_empty_sources_default_to_answer_modulators() -> int:
	var empty: Array[String] = []
	var defaults: Array[String] = Tunables.default_sources(empty, {"correct_answer": "c1 correct answer", "error": "c1 error"})
	if defaults != ["c1 correct answer", "c1 error"]:
		push_error("no applied sources must show the classifier's own answer modulators, got %s" % str(defaults))
		return 1
	var applied: Array[String] = ["joy"]
	if Tunables.default_sources(applied, {"correct_answer": "x", "error": "y"}) != ["joy"]:
		push_error("applied sources must be kept as they are")
		return 1
	if Tunables.default_sources(empty, {}) != []:
		push_error("a failed answer-modulator request must leave the rows empty")
		return 1
	return 0


func _test_sources_change_ignores_order() -> int:
	var a: Array[String] = ["b", "a"]
	var b: Array[String] = ["a", "b"]
	var c: Array[String] = ["a"]
	if Tunables.sources_changed(a, b):
		push_error("the same sources in another order are not a change")
		return 1
	if not Tunables.sources_changed(c, b):
		push_error("a removed source is a change")
		return 1
	return 0


func _test_bursts_to_remember() -> int:
	if Tunables.bursts_to_remember(9, 1.0, 100, 1) != 92: # measured with FEAGI: 88 is forgotten, 94 is kept
		push_error("9 bursts, 1 more each time, for good at 100: 92 bursts")
		return 1
	if Tunables.bursts_to_remember(9, 10.0, 100, 3) != 13 or Tunables.bursts_to_remember(100, 1.0, 100, 1) != 1:
		push_error("a faster growth and a long first lifespan take fewer bursts")
		return 1
	if Tunables.bursts_to_remember(9, 0.0, 100, 1) != 0:
		push_error("without growth nothing is kept")
		return 1
	return 0
