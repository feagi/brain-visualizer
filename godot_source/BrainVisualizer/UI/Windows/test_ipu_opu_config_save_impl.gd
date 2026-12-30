extends RefCounted

const AGENT := &"agent"
const SECTIONS: Dictionary = {
	"input": ["input_units_and_encoder_properties", &"json_encoder_properties"],
	"output": ["output_units_and_decoder_properties", &"json_decoder_properties"],
}


static func run() -> int:
	var failures := 0
	var window: WindowIPUOPUConfig = load("res://BrainVisualizer/UI/Windows/WindowIPUOPUConfig.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(window)
	window._bind_controls()
	window._load_schema()
	if window._schema_map.is_empty():
		push_error("no schema from the extension")
		return 1
	var edited := 0
	for section: String in SECTIONS:
		var section_key: String = SECTIONS[section][0]
		var schema: Dictionary = window._get_schema_node(SECTIONS[section][1])
		for properties: Variant in _every_variant(window, schema):
			var unit: Dictionary = window._default_value_for_schema(window._get_schema_node(&"json_unit_definition"))
			var registrations := {section_key: {"device": [[unit, properties]]}, "other": {"kept": 0.123456}}
			window._agent_capabilities_map = {AGENT: {"device_registrations": registrations}}
			window._field_editors_by_agent = {}
			window._paths.clear()
			window._loaded_values.clear()
			var holder := VBoxContainer.new()
			window.add_child(holder)
			var schemas: Array[Dictionary] = [window._get_schema_node(&"json_unit_definition"), schema]
			for i in 2:
				if registrations[section_key]["device"][0][i] is Dictionary:
					window._build_parameter_editors_from_entry(registrations[section_key]["device"][0][i], holder, schemas[i], AGENT, [section_key, "device", 0, i])
			if not window._edited_registrations().is_empty():
				push_error("%s %s: untouched, but there is something to save" % [section, properties])
				failures += 1
			for path: String in window._field_editors_by_agent.get(AGENT, {}):
				var editor: EditAbstractParameter = window._field_editors_by_agent[AGENT][path]
				if not _edit(editor):
					continue
				edited += 1
				var saved: Dictionary = window._edited_registrations().get(AGENT, {})
				var expected: Dictionary = window._normalize_json_value(registrations.duplicate(true))
				WindowIPUOPUConfig.set_at_path(expected, window._paths[editor], window._value_of(editor))
				if saved != expected or saved == window._normalize_json_value(registrations):
					push_error("%s: the edit is not where it belongs" % path)
					failures += 1
				window._loaded_values[editor] = window._value_of(editor) # the next one alone
				registrations = saved if not saved.is_empty() else registrations
				window._agent_capabilities_map = {AGENT: {"device_registrations": registrations}}
			holder.free()
	print("edited fields: %d" % edited)
	if edited < 10:
		push_error("hardly any field was tested")
		failures += 1
	window.queue_free()
	return failures


static func _every_variant(window: WindowIPUOPUConfig, schema: Dictionary) -> Array:
	var output: Array = []
	var variants: Dictionary = schema.get("variants", {})
	if variants.is_empty():
		return [window._default_value_for_schema(schema)]
	for key: String in variants:
		output.append({key: window._default_value_for_schema(variants[key])})
	return output


static func _edit(editor: EditAbstractParameter) -> bool:
	for field: Node in editor.find_children("*", "", true, false):
		if field is SpinBox:
			var before: float = field.value
			field.value += 1.0
			if field.value == before:
				field.value -= 1.0
			return field.value != before
		if field is CheckBox or field is CheckButton:
			field.button_pressed = not field.button_pressed
			return true
	return false
