extends Node
## Edits a running test brain through Brain Visualizer's own windows and compares what FEAGI holds
## afterwards with what the window shows. It creates and deletes areas: use a throwaway server only.
##
## Run (from godot_source), with feagi-core's designer_brain_server example as the server:
##   LIVE_EDIT_TEST=1 FEAGI_API_URL=http://127.0.0.1:<port> FEAGI_ZENOH_ENDPOINT=127.0.0.1:<port> \
##     Godot --headless --path . --scene res://tests/live_edit/LiveEditTest.tscn
## LIVE_EDIT_PART=connections or areas runs one half; both halves can run side by side.
## Prints [EDIT] PASS/FAIL lines and exits non-zero on any failure.

const MAIN_SCENE := "res://BrainVisualizer/BrainVisualizer.tscn"
const NUMBER_KEYS: Array[String] = ["plasticity_constant", "ltp_multiplier", "ltd_multiplier", "plasticity_window"]

var _failures: int = 0
var _prefix: String = "T%d" % (Time.get_ticks_msec() + OS.get_process_id())
var _seen_messages: Array[String] = []


func _ready() -> void:
	if OS.get_environment("LIVE_EDIT_TEST") != "1":
		push_error("Set LIVE_EDIT_TEST=1. This test creates and deletes areas on the connected FEAGI.")
		get_tree().quit(2)
		return
	var main: Node = load(MAIN_SCENE).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().current_scene = main
	await _run()
	print("[EDIT] done, failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("[EDIT] %s | %s | %s" % ["PASS" if ok else "FAIL", label, detail])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Straight to FEAGI, past Brain Visualizer's cache. Returns [code, value].
func _core(method: HTTPClient.Method, path: String, body: Variant = null) -> Array:
	var http := HTTPRequest.new()
	add_child(http)
	var url: String = String(FeagiCore.network.http_API.address_list.POST_corticalMappings_mappingProperties)
	url = url.substr(0, url.find("/v1/")) + "/v1/" + path
	http.request(url, ["Content-Type: application/json"], method, "" if body == null else JSON.stringify(body))
	var result: Array = await http.request_completed
	http.queue_free()
	return [result[1], JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())]


func _core_rules(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> Array:
	var reply: Array = await _core(HTTPClient.METHOD_POST, "cortical_mapping/mapping_properties", {"src_cortical_area": src.cortical_ID, "dst_cortical_area": dst.cortical_ID})
	if reply[1] is Dictionary and reply[1].get("rules") is Array:
		return reply[1]["rules"]
	return reply[1] if reply[1] is Array else []


func _core_has_area(id: StringName) -> bool:
	var reply: Array = await _core(HTTPClient.METHOD_GET, "region/regions_members")
	for region: Dictionary in (reply[1] as Dictionary).values():
		if String(id) in region["areas"]:
			return true
	return false


func _core_dimensions(id: StringName) -> Array:
	var reply: Array = await _core(HTTPClient.METHOD_POST, "cortical_area/cortical_area_properties", {"cortical_id": id})
	return reply[1].get("cortical_dimensions", []) if reply[1] is Dictionary else []


## Any message on screen: popups and notification cards. Closes popups so the next step starts clean.
func _take_messages() -> String:
	var found: Array[String] = []
	for card in BV.NOTIF.get_children():
		for label in card.find_children("*", "Label", true, false) + card.find_children("*", "RichTextLabel", true, false):
			var text := String(label.text).strip_edges()
			if text != "" and text not in _seen_messages:
				_seen_messages.append(text)
				found.append("notice: " + text)
	for window in BV.WM.loaded_windows.values():
		if is_instance_valid(window) and window is WindowConfigurablePopup:
			found.append("popup: %s / %s" % [window._titlebar.title, window._message_box.text.replace("\n", " ")])
			window.close_window()
	return "none" if found.is_empty() else "; ".join(found)


func _is_open(window_name: StringName) -> bool:
	return window_name in BV.WM.loaded_windows and is_instance_valid(BV.WM.loaded_windows[window_name]) and not BV.WM.loaded_windows[window_name].is_queued_for_deletion()


func _area(area_name: String) -> AbstractCorticalArea:
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if area.friendly_name == area_name:
			return area
	return null


func _create(area_name: String, region: BrainRegion, position: Vector3i) -> AbstractCorticalArea:
	BV.WM.spawn_create_cortical_with_type_for_region(region, AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM)
	await _wait(0.3)
	var window: WindowCreateCorticalArea = BV.WM.loaded_windows[WindowCreateCorticalArea.WINDOW_NAME]
	window._custom_definition.cortical_name.text = area_name
	window._custom_definition.location.current_vector = position
	window._custom_definition.dimensions.current_vector = Vector3i(4, 1, 1)
	window._add_button.pressed.emit()
	for _i in 20:
		await _wait(0.1)
		if _area(area_name) != null or not _add_pending(window):
			break
	await _wait(0.2)
	return _area(area_name)


## False once the window has its answer and is ready for another press.
func _add_pending(window: Variant) -> bool:
	return is_instance_valid(window) and window._add_button.disabled


## Types into a field the way a user does: text, then Enter.
func _type(field: LineEdit, text: String) -> void:
	field.text = text
	field.text_submitted.emit(text)


func _open_editor(src: AbstractCorticalArea, dst: AbstractCorticalArea) -> WindowMappingEditor:
	await FeagiCore.requests.mappings.get_mappings_between_2_cortical_areas(src.cortical_ID, dst.cortical_ID)
	var window: WindowMappingEditor = BV.WM.spawn_mapping_editor(src, dst)
	await _wait(0.4)
	return window


func _row(window: WindowMappingEditor) -> MappingEditorRowGeneric:
	var rows := window._generic_mapping_settings._all_rows()
	return rows[0] if not rows.is_empty() else null


func _set_mode(row: MappingEditorRowGeneric, mode: int) -> void:
	row._select_plasticity_mode(mode)
	row._plasticity_mode.item_selected.emit(row._plasticity_mode.selected)


func _numbers(rule: Dictionary) -> Array:
	return NUMBER_KEYS.map(func(key: String): return float(rule[key]) if rule.get(key) != null else null)


func _shown(row: MappingEditorRowGeneric) -> Array:
	return [float(row._plasticity_constant.previous_text), float(row._LTP_multiplier.previous_text), float(row._LTD_multiplier.previous_text), float(row._plasticity_window.previous_text)]


## Presses Set, then reads FEAGI and a freshly opened window. Returns {rule, count, row, open, messages}.
func _apply_and_compare(window: WindowMappingEditor, src: AbstractCorticalArea, dst: AbstractCorticalArea) -> Dictionary:
	window._set_mapping_button.pressed.emit()
	await _wait(0.6)
	var out := {"open": _is_open(WindowMappingEditor.WINDOW_NAME), "messages": _take_messages()}
	var rules: Array = await _core_rules(src, dst)
	out["count"] = rules.size()
	out["rule"] = rules[0] if not rules.is_empty() else {}
	if out["open"]:
		BV.WM.force_close_window(WindowMappingEditor.WINDOW_NAME)
		await _wait(0.1)
	# The window as it opens right after the change, from the cache alone.
	var from_cache: WindowMappingEditor = BV.WM.spawn_mapping_editor(src, dst)
	await _wait(0.3)
	var cached := _row(from_cache)
	out["cache_psp"] = cached._PSP.current_float if cached != null else NAN
	out["cache_numbers"] = _shown(cached) if cached != null else []
	out["window"] = await _open_editor(src, dst)
	out["row"] = _row(out["window"])
	return out


func _describe(r: Dictionary) -> String:
	var row: MappingEditorRowGeneric = r["row"]
	var held: Dictionary = r["rule"]
	return "FEAGI: rules=%d psp=%s on=%s mode=%s numbers=%s | window: mode=%s numbers=%s | stayed open=%s | message=%s" % [
		r["count"], held.get("postSynapticCurrent_multiplier"), held.get("plasticity_flag"), held.get("plasticity_mode"), _numbers(held) if not held.is_empty() else [],
		row._get_selected_plasticity_mode() if row != null else "no row", _shown(row) if row != null else [], r["open"], r["messages"]]


func _run() -> void:
	var waited := 0.0
	while waited < 60.0 and not (FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY and BV.UI != null):
		await _wait(0.5)
		waited += 0.5
	if waited >= 60.0:
		_check("startup", false, "genome not ready after 60 s")
		return
	await _wait(3.0)
	_take_messages()

	var root: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	var region: BrainRegion = root.contained_regions[0]

	# Areas
	var areas: Array[AbstractCorticalArea] = []
	var part := OS.get_environment("LIVE_EDIT_PART")
	for i in 5:
		areas.append(await _create("%s_%d" % [_prefix, i], region, Vector3i(20 + i * 10, 20, 20)))
	var all_there := not areas.has(null)
	if all_there:
		for area in areas:
			all_there = all_there and await _core_has_area(area.cortical_ID)
	_check("create 5 areas in a circuit", all_there, "all in FEAGI and in the window's list=%s, message=%s" % [all_there, _take_messages()])
	if not all_there:
		return
	var refused := await _create(_prefix + "_root", root, Vector3i(20, 40, 20))
	var stayed: bool = _is_open(WindowCreateCorticalArea.WINDOW_NAME)
	var told := _take_messages()
	await _wait(0.2) # so the window is laid out around the text
	if stayed:
		var label: Label = BV.WM.loaded_windows[WindowCreateCorticalArea.WINDOW_NAME]._validation_message_label
		if label.text != "":
			told = "in the window: %s (lines=%d, shown=%d, label=%s, window=%s)" % [label.text, label.get_line_count(), label.get_visible_line_count(), label.size, BV.WM.loaded_windows[WindowCreateCorticalArea.WINDOW_NAME].size]
	_check("create an area in the root circuit (refused)", refused == null and told != "none", "created=%s, window stayed open=%s, message=%s" % [refused != null, stayed, told])
	BV.WM.force_close_window(WindowCreateCorticalArea.WINDOW_NAME)
	await _wait(0.3)
	# A memory area, which this core can't create anywhere yet
	BV.WM.spawn_create_cortical_with_type_for_region(root, AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
	await _wait(0.3)
	var window: WindowCreateCorticalArea = BV.WM.loaded_windows[WindowCreateCorticalArea.WINDOW_NAME]
	window._memory_definition.cortical_name.text = _prefix + "_memory"
	window._add_button.pressed.emit()
	await _wait(1.0)
	var is_kept: bool = _is_open(WindowCreateCorticalArea.WINDOW_NAME)
	_check("create a memory area (refused)", is_kept and window._validation_message_label.text != "", "window stayed open=%s, in the window: %s, message=%s" % [is_kept, window._validation_message_label.text if is_kept else "", _take_messages()])
	# This core has no classifiers yet, so only the fields of the Edit Classifier window are tried
	var classifier_window: WindowEditClassifier = load("res://BrainVisualizer/UI/Windows/EditClassifier/WindowEditClassifier.tscn").instantiate()
	var typed: Dictionary = {}
	for spec: Dictionary in EditClassifierTunables.ASSOCIATIVE_FIELD_SPECS:
		var field: Control = classifier_window._make_spec_control(spec)
		add_child(field)
		classifier_window._apply_spec_value(field, spec, 2)
		typed[spec["key"]] = []
		for text: String in ["1.5", "40000", "-300"]:
			_type(field as LineEdit, text)
			typed[spec["key"]].append((field as LineEdit).text)
		field.queue_free()
	classifier_window.free()
	_check("Edit Classifier fields given 1.5, 40000, -300", typed == {"plasticity_window": ["2", "32767", "1"], "plasticity_constant": ["2", "40000", "-300"], "ltp_multiplier": ["2", "127", "-128"], "ltd_multiplier": ["2", "127", "-128"], "synaptic_delay_bursts": ["2", "40000", "1"]}, str(typed))
	# The two texts, from the answers a core gives
	for reply: String in ["\"RegionNotAllowed\"", "\"SomethingElse\""]:
		window._show_creation_refused(FeagiRequestOutput.response_error_response(reply.to_utf8_buffer(), false), root)
		await _wait(0.1)
		print("[EDIT] INFO | memory area refused with %s | in the window: %s (lines=%d, shown=%d)" % [reply, window._validation_message_label.text, window._validation_message_label.get_line_count(), window._validation_message_label.get_visible_line_count()])
	BV.WM.force_close_window(WindowCreateCorticalArea.WINDOW_NAME)

	if part != "areas":
		await _edit_connections(areas[0], areas[1])
	if part != "connections":
		await _resize(areas[0], areas[1])
	await _delete([areas[4]], "delete one area")
	await _delete([areas[0], areas[1], areas[2]], "delete three areas at once")
	_check("the area not selected is still there", await _core_has_area(areas[3].cortical_ID) and _area(_prefix + "_3") != null, "")
	await _delete([areas[3]], "delete the last test area")


func _edit_connections(a: AbstractCorticalArea, b: AbstractCorticalArea) -> void:
	var window := await _open_editor(a, b)
	window._generic_mapping_settings._add_mapping_row()
	_row(window)._morphologies.set_selected_morphology_by_name(&"Projector")
	var r := await _apply_and_compare(window, a, b)
	_check("create a connection", r["count"] == 1 and r["row"] != null and not r["open"], _describe(r))
	if r["count"] != 1:
		return

	window = r["window"]
	_type(_row(window)._PSP, "2.5")
	_type(_row(window)._synaptic_delay, "4")
	r = await _apply_and_compare(window, a, b)
	_check("change strength and delay", float(r["rule"]["postSynapticCurrent_multiplier"]) == 2.5 and int(r["rule"]["synaptic_delay_bursts"]) == 4 and r["row"]._PSP.current_float == 2.5 and r["row"]._synaptic_delay.current_int == 4, _describe(r))

	window = r["window"]
	_set_mode(_row(window), MappingEditorRowGeneric._MODE_STDP)
	r = await _apply_and_compare(window, a, b)
	_check("switch learning on (STDP)", r["rule"]["plasticity_flag"] == true and r["row"]._get_selected_plasticity_mode() == MappingEditorRowGeneric._MODE_STDP and _numbers(r["rule"]) == _shown(r["row"]), _describe(r))

	window = r["window"]
	_type(_row(window)._plasticity_constant, "2")
	_type(_row(window)._LTP_multiplier, "3")
	_type(_row(window)._LTD_multiplier, "4")
	_type(_row(window)._plasticity_window, "7")
	r = await _apply_and_compare(window, a, b)
	_check("change learning values to 2/3/4/7", _numbers(r["rule"]) == [2.0, 3.0, 4.0, 7.0] and _shown(r["row"]) == [2.0, 3.0, 4.0, 7.0], _describe(r))

	for field_name: String in ["_plasticity_constant", "_LTP_multiplier", "_LTD_multiplier"]:
		window = r["window"]
		_type(_row(window).get(field_name), "1.5")
		var shown_before: String = _row(window).get(field_name).text
		r = await _apply_and_compare(window, a, b)
		_check("type 1.5 in %s" % field_name.trim_prefix("_"), shown_before != "1.5" and shown_before != "1.500" and not r["open"], "field shows '%s' after typing; %s" % [shown_before, _describe(r)])
	for edge: Array in [["_LTP_multiplier", "300", 127.0, 1], ["_LTD_multiplier", "-300", -128.0, 2], ["_plasticity_window", "40000", 32767.0, 3]]:
		window = r["window"]
		_type(_row(window).get(edge[0]), edge[1])
		r = await _apply_and_compare(window, a, b)
		_check("type %s in %s" % [edge[1], String(edge[0]).trim_prefix("_")], not r["open"] and _numbers(r["rule"])[edge[3]] == edge[2] and _shown(r["row"])[edge[3]] == edge[2], _describe(r))
	window = r["window"]
	_type(_row(window)._LTP_multiplier, "3")
	_type(_row(window)._LTD_multiplier, "4")
	_type(_row(window)._plasticity_window, "7")
	r = await _apply_and_compare(window, a, b)

	# Values the window has no field for must survive a save.
	var raw := {"morphology_id": "Projector", "morphology_scalar": [1, 1, 1], "postSynapticCurrent_multiplier": 2.5, "plasticity_flag": true, "plasticity_mode": "stdp",
		"plasticity_constant": 2, "ltp_multiplier": 3, "ltd_multiplier": 4, "plasticity_window": 7, "synaptic_delay_bursts": 4, "plasticity_eta": 0.5, "max_weight": 9.0}
	var put: Array = await _core(HTTPClient.METHOD_PUT, "cortical_mapping/mapping_properties", {"src_cortical_area": a.cortical_ID, "dst_cortical_area": b.cortical_ID, "mapping_string": [raw]})
	var stored: Dictionary = (await _core_rules(a, b))[0]
	window = await _open_editor(a, b)
	_type(_row(window)._PSP, "3")
	r = await _apply_and_compare(window, a, b)
	var hidden_keys: Array[String] = ["plasticity_eta", "max_weight", "one_sided_firing"]
	var before := hidden_keys.map(func(k: String): return stored.get(k))
	var after := hidden_keys.map(func(k: String): return r["rule"].get(k))
	_check("keep eta, max weight, one-sided firing on a save", put[0] == 200 and before == after, "PUT=%s, FEAGI before=%s after=%s" % [put[0], before, after])
	var kept: Array = after

	window = r["window"]
	_set_mode(_row(window), MappingEditorRowGeneric._MODE_OFF)
	r = await _apply_and_compare(window, a, b)
	_check("switch learning off", r["rule"]["plasticity_flag"] == false and r["row"]._get_selected_plasticity_mode() == MappingEditorRowGeneric._MODE_OFF and _numbers(r["rule"]) == [2.0, 3.0, 4.0, 7.0] and _shown(r["row"]) == [2.0, 3.0, 4.0, 7.0], _describe(r))
	window = r["window"]
	_set_mode(_row(window), MappingEditorRowGeneric._MODE_STDP)
	r = await _apply_and_compare(window, a, b)
	_check("switch learning back on keeps 2/3/4/7 and the hidden values", hidden_keys.map(func(k: String): return r["rule"].get(k)) == kept and _numbers(r["rule"]) == [2.0, 3.0, 4.0, 7.0] and _shown(r["row"]) == [2.0, 3.0, 4.0, 7.0], _describe(r))

	# Settings the window offers and the core may refuse.
	window = r["window"]
	_row(window)._scalar.current_vector = Vector3i(2, 1, 1)
	r = await _apply_and_compare(window, a, b)
	_check("scalar 2/1/1 is stored, or the user is told", not r["open"] or r["messages"] != "none", _describe(r))
	# Other refusals, asked of the core directly
	for changed: Dictionary in [{"plasticity_flag": true, "plasticity_mode": "rstdp"}, {"modulators": ["x"]}, {"morphology_id": "no_such_rule"}]:
		var rule: Dictionary = {"morphology_id": "projector", "morphology_scalar": [1, 1, 1], "postSynapticCurrent_multiplier": 1, "plasticity_flag": false}
		rule.merge(changed, true)
		var reply: Array = await _core(HTTPClient.METHOD_PUT, "cortical_mapping/mapping_properties", {"src_cortical_area": a.cortical_ID, "dst_cortical_area": b.cortical_ID, "mapping_string": [rule]})
		var text: String = MappingRequests.describe_unsaved_connection(FeagiRequestOutput.response_error_response(str(reply[1]).to_utf8_buffer(), false))
		print("[EDIT] INFO | refused %s | FEAGI said %s | the user reads: %s" % [changed, reply, text])
	var frozen := await FeagiCore.requests.learning.set_mapping_plasticity_frozen(a, b, true)
	print("[EDIT] INFO | learning switch (freeze) reply | success=%s code=%s body=%s" % [frozen.success, frozen.response_code, frozen.decode_response_as_generic_error_code()])
	var reset := await FeagiCore.requests.learning.reset_mapping_weights(a, b)
	print("[EDIT] INFO | reset weights reply | success=%s code=%s body=%s" % [reset.success, reset.response_code, reset.decode_response_as_generic_error_code()])
	_take_messages()

	window = r["window"]
	_row(window)._on_mapping_delete_press()
	await _wait(0.3)
	r = await _apply_and_compare(window, a, b)
	_check("remove the connection", r["count"] == 0 and r["row"] == null and not r["open"], _describe(r))
	BV.WM.force_close_window(WindowMappingEditor.WINDOW_NAME)


func _resize(a: AbstractCorticalArea, b: AbstractCorticalArea) -> void:
	var window := await _open_editor(a, b)
	window._generic_mapping_settings._add_mapping_row()
	_row(window)._morphologies.set_selected_morphology_by_name(&"Projector")
	await _apply_and_compare(window, a, b)
	BV.WM.force_close_window(WindowMappingEditor.WINDOW_NAME)
	var one: Array[AbstractCorticalArea] = [a]
	BV.WM.spawn_adv_cortical_properties(one)
	await _wait(1.0)
	var properties: AdvancedCorticalProperties = BV.WM.loaded_windows[AdvancedCorticalProperties.WINDOW_NAME]
	properties.summary.vector_dimensions_spin._field_x.value = 6
	properties.summary.vector_dimensions_spin._field_y.value = 3
	await _wait(0.1)
	properties.summary.button_summary_send.pressed.emit()
	await _wait(2.0)
	var held := await _core_dimensions(a.cortical_ID)
	_check("resize an area to 6/3/1", held.map(func(v): return int(v)) == [6, 3, 1] and a.dimensions_3D == Vector3i(6, 3, 1), "FEAGI=%s window's list=%s message=%s" % [held, a.dimensions_3D, _take_messages()])
	_check("the connection survives the resize", (await _core_rules(a, b)).size() == 1, "rules=%d" % (await _core_rules(a, b)).size())
	BV.WM.force_close_window(AdvancedCorticalProperties.WINDOW_NAME)


func _delete(targets: Array, label: String) -> void:
	var ids: Array = targets.map(func(area: AbstractCorticalArea): return area.cortical_ID)
	var objects: Array[GenomeObject] = []
	objects.assign(targets)
	await BV.WM.spawn_confirm_deletion(objects)
	await _wait(0.3)
	BV.WM.loaded_windows[WindowConfirmDeletion.WINDOW_NAME]._yes_pressed()
	await _wait(2.0)
	var in_core := 0
	var in_window := 0
	for id: StringName in ids:
		in_core += 1 if await _core_has_area(id) else 0
		in_window += 1 if id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas else 0
	_check(label, in_core == 0 and in_window == 0 and not _is_open(WindowConfirmDeletion.WINDOW_NAME), "left in FEAGI=%d, left in window=%d, message=%s" % [in_core, in_window, _take_messages()])
