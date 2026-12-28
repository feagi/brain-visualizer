extends RefCounted
class_name DeleteAreaApplier
## Snapshots cortical areas before delete, then recreates them and their mappings on undo.


## Reads each area from FEAGI before it is deleted. Returns null when a read fails.
## Areas whose group cannot be created again are omitted.
static func capture(areas: Array[AbstractCorticalArea]) -> DeleteAreaEdit:
	var edit := DeleteAreaEdit.new()
	if FeagiCore.feagi_local_cache.IPU_templates.is_empty() or FeagiCore.feagi_local_cache.OPU_templates.is_empty():
		await FeagiCore.requests.new_areas.get_cortical_templates()
	await FeagiCore.requests.areas.learn_memory_twins()
	var told: Dictionary = await FeagiCore.requests.areas.read_areas(areas)
	for area in areas:
		if not DeleteAreaEdit.can_recreate(String(AbstractCorticalArea.cortical_type_to_str(area.cortical_type))):
			continue
		if not told.has(String(area.cortical_ID)):
			return null
		var properties: Dictionary = told[String(area.cortical_ID)]
		var group := String(properties.get("cortical_group", ""))
		if not DeleteAreaEdit.can_recreate(group):
			continue
		var template_id := ""
		if _is_io_group(group):
			var template: CorticalTemplate = _template_for_area(area, group)
			if template == null:
				continue
			template_id = String(template.ID)
		var parent_id := ""
		if area.current_parent_region != null:
			parent_id = String(area.current_parent_region.region_ID)
		elif properties.has("parent_region_id"):
			parent_id = String(properties["parent_region_id"])
		edit.add_area({
			"original_id": String(area.cortical_ID),
			"restored_id": "",
			"parent_region_id": parent_id,
			"coordinates_2d": area.coordinates_2D,
			"coordinates_2d_defined": area.is_coordinates_2D_available,
			"unit_id": area.unit_id,
			"template_id": template_id,
			"properties": properties,
			"incoming": _incoming_mappings(area),
			"ports": _ports_of(area),
		})
		for memory in area.efferent_mappings:
			for twin in await twins_between(area, memory):
				edit.add_twin(twin)
		for source in area.afferent_mappings:
			for twin in await twins_between(source, area):
				edit.add_twin(twin)
	return edit


## The replay twin that FEAGI keeps for [param source] in [param memory], as a list of one or none. FEAGI removes it with
## the connection between them, and makes it anew with default settings, without ports and without connections.
static func twins_between(source: AbstractCorticalArea, memory: AbstractCorticalArea) -> Array:
	if not memory is MemoryCorticalArea:
		return []
	var twin := HistoryLookup.cortical_area(memory.memory_twin_of(source.cortical_ID))
	if twin == null: # BV may not have been told yet
		await FeagiCore.requests.areas.learn_memory_twins()
		twin = HistoryLookup.cortical_area(memory.memory_twin_of(source.cortical_ID))
	if twin == null:
		return []
	var one: Array[AbstractCorticalArea] = [twin]
	var read: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_areas(one, false)
	var properties: Dictionary = read.decode_response_as_dict().get(String(twin.cortical_ID), {}) if read.success else {}
	var outgoing: Dictionary = {}
	for destination in twin.efferent_mappings:
		outgoing[String(destination.cortical_ID)] = SingleMappingDefinition.to_FEAGI_JSON_array(twin.efferent_mappings[destination].mappings)
	return [{
		"memory": String(memory.cortical_ID),
		"upstream": String(source.cortical_ID),
		"twin": String(twin.cortical_ID),
		"parent_region_id": String(twin.current_parent_region.region_ID) if twin.current_parent_region != null else "",
		"properties": properties,
		"ports": _ports_of(twin),
		"incoming": _incoming_mappings(twin).filter(func(edge: Dictionary) -> bool: return edge["source_id"] != String(memory.cortical_ID)),
		"outgoing": outgoing,
	}]


## Gives the twins FEAGI made anew what the ones before them had. The connection into the memory must be there.
static func restore_twins(twins: Array) -> bool:
	if twins.is_empty():
		return true
	var requests: FEAGIRequests = FeagiCore.requests
	await requests.areas.learn_memory_twins()
	for old in twins:
		var memory := HistoryLookup.cortical_area(StringName(old["memory"]))
		var upstream := HistoryLookup.cortical_area(StringName(old["upstream"]))
		if memory == null or upstream == null:
			return false
		if HistoryLookup.cortical_area(memory.memory_twin_of(upstream.cortical_ID)) == null and upstream.efferent_mappings.has(memory):
			# FEAGI makes a twin only for a new connection
			var rules: Array = GenomeChangeLog.whole_numbers(SingleMappingDefinition.to_FEAGI_JSON_array(upstream.efferent_mappings[memory].mappings))
			if not HistoryLookup.accepted(await requests.mappings.restore_mapping_rules(upstream.cortical_ID, memory.cortical_ID, [])) \
					or not HistoryLookup.accepted(await requests.mappings.restore_mapping_rules(upstream.cortical_ID, memory.cortical_ID, rules)):
				return false
			await requests.areas.learn_memory_twins()
		var twin := HistoryLookup.cortical_area(memory.memory_twin_of(upstream.cortical_ID))
		if twin == null:
			push_error("Undo: FEAGI made no replay twin of %s for %s" % [upstream.friendly_name, memory.friendly_name])
			return false
		var id := twin.cortical_ID
		if String(id) != old["twin"]:
			requests.changes.area_ids_changed.emit({old["twin"]: String(id)})
		var properties: Dictionary = old["properties"]
		var payload: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.update_payload(properties))
		for key in ["cortical_name", "coordinates_3d", "cortical_dimensions"]:
			if properties.has(key):
				payload[key] = GenomeChangeLog.whole_numbers(properties[key])
		for key in ["memory_twin_of", "memory_twin_for", "upstream_cortical_areas"]:
			payload.erase(key)
		payload = await _without_deleted_modulators(payload)
		if not payload.is_empty() and not HistoryLookup.accepted(await requests.areas.update_cortical_area(id, payload)):
			return false
		var parent := HistoryLookup.brain_region(StringName(old["parent_region_id"]))
		if parent != null and twin.current_parent_region != parent:
			var moving: Array[GenomeObject] = [twin]
			if not HistoryLookup.accepted(await requests.circuits.move_objects_to_region(parent, moving)):
				return false
		if not await _open_ports(id, old["ports"]):
			return false
		for edge in old["incoming"]:
			if not HistoryLookup.accepted(await requests.mappings.restore_mapping_rules(StringName(edge["source_id"]), id, GenomeChangeLog.whole_numbers(edge["rules"]))):
				return false
		for destination in old["outgoing"]:
			if not HistoryLookup.accepted(await requests.mappings.restore_mapping_rules(id, StringName(destination), GenomeChangeLog.whole_numbers(old["outgoing"][destination]))):
				return false
	return true


## forward deletes the restored areas again. Backward creates them and writes mappings.
static func apply(edit: DeleteAreaEdit, forward: bool) -> Dictionary:
	if edit == null or edit.is_empty():
		return {"ok": false, "save_failed": false}
	if FeagiCore == null or FeagiCore.requests == null or FeagiCore.feagi_local_cache == null:
		return {"ok": false, "save_failed": false}
	if forward:
		if not await _delete_restored(edit):
			return {"ok": false, "save_failed": false}
		edit.clear_restored_ids()
	else:
		edit.modulators_gone.clear()
		if not await _recreate(edit):
			return {"ok": false, "save_failed": false, "never_restorable": edit.never_restorable}
	FeagiCore.requests.genome.save_genome_soon()
	return {"ok": true, "save_failed": false, "gone": PackedStringArray() if forward else edit.modulators_gone, "skipped": false}


static func _recreate(edit: DeleteAreaEdit) -> bool:
	# Every unit is checked before anything is created, so a refused undo leaves nothing half restored.
	var units: Array[Dictionary] = []
	for index in edit.area_count():
		# An I/O unit comes back with all of its areas at once, so another step may have made this one already.
		var id := edit.original_id_at(index)
		if edit.restored_id_at(index) == "" and _is_io_group(String(edit.snapshot_at(index)["properties"].get("cortical_group", ""))) \
				and HistoryLookup.cortical_area(StringName(id)) != null:
			edit.set_restored_id(index, id)
	var pending := edit.pending_units()
	for key in pending.keys():
		var unit: Dictionary = await _plan_unit(edit, pending[key])
		if not bool(unit.get("ok", false)):
			edit.never_restorable = bool(unit.get("never", false))
			push_error("Delete undo: unit %s cannot be created again: %s" % [key, unit.get("reason", "")])
			return false
		units.append(unit)
	for index in edit.area_count():
		var properties: Dictionary = edit.snapshot_at(index)["properties"]
		if _is_io_group(String(properties.get("cortical_group", ""))):
			continue
		if not await _ensure_created(edit, index):
			return false
	for unit in units:
		if not await _create_unit(edit, unit):
			return false
	for index in edit.area_count():
		if not await _restore_properties(edit, index):
			return false
	if not await _restore_ports(edit):
		return false
	for write in edit.mapping_writes():
		var rules: Array = write["rules"]
		if rules.is_empty():
			continue
		var mapping_result: FeagiRequestOutput = await FeagiCore.requests.mappings.restore_mapping_rules(
			StringName(String(write["source_id"])),
			StringName(String(write["destination_id"])),
			GenomeChangeLog.whole_numbers(rules)
		)
		if not HistoryLookup.accepted(mapping_result):
			return false
	return await restore_twins(edit.twins())


## The circuits this area is a port of, the innermost first. A genome file can have connections across an edge without a
## port; FEAGI keeps them, but does not make them again without one.
static func _ports_of(area: AbstractCorticalArea) -> Array:
	var ports: Array = []
	for region in PortRequests.circuits_around(area):
		var outside := func(other: AbstractCorticalArea) -> bool: return region not in PortRequests.circuits_around(other)
		var is_input: bool = area.cortical_ID in region.designated_inputs or area.afferent_mappings.keys().any(outside)
		var is_output: bool = area.cortical_ID in region.designated_outputs or area.efferent_mappings.keys().any(outside)
		if is_input or is_output:
			ports.append({"region_id": String(region.region_ID), "input": is_input, "output": is_output})
	return ports


## FEAGI takes an area it deletes off the ports of its circuits, and refuses connections across an edge without them.
static func _restore_ports(edit: DeleteAreaEdit) -> bool:
	for index in edit.area_count():
		if not await _open_ports(StringName(edit.restored_id_at(index)), edit.snapshot_at(index).get("ports", [])):
			return false
	return true


static func _open_ports(id: StringName, ports: Array) -> bool:
	for port in ports:
		var region: BrainRegion = HistoryLookup.brain_region(StringName(String(port["region_id"])))
		if region == null:
			return false
		var inputs: Array = region.designated_inputs.filter(func(each: StringName) -> bool: return each != id)
		var outputs: Array = region.designated_outputs.filter(func(each: StringName) -> bool: return each != id)
		if port["input"]:
			inputs.append(id)
		if port["output"]:
			outputs.append(id)
		if not HistoryLookup.accepted(await FeagiCore.requests.ports.set_region_designated_io(region, inputs, outputs)):
			return false
	return true


static func _ensure_created(edit: DeleteAreaEdit, index: int) -> bool:
	var restored := edit.restored_id_at(index)
	if restored != "" and HistoryLookup.cortical_area(StringName(restored)) != null:
		return true
	if restored == "" and HistoryLookup.cortical_area(StringName(edit.original_id_at(index))) != null:
		edit.set_restored_id(index, edit.original_id_at(index))
		return true
	var snapshot: Dictionary = edit.snapshot_at(index)
	var properties: Dictionary = snapshot["properties"]
	var parsed_position: Dictionary = PositionEdit.parse_vector3i(properties.get("coordinates_3d", null))
	var parsed_dimensions: Dictionary = PositionEdit.parse_vector3i(properties.get("cortical_dimensions", null))
	if not bool(parsed_position.get("ok", false)) or not bool(parsed_dimensions.get("ok", false)):
		push_error("Delete undo: cortical area %s is missing coordinates or dimensions" % edit.original_id_at(index))
		return false
	if not properties.has("cortical_name"):
		push_error("Delete undo: cortical area %s is missing its name" % edit.original_id_at(index))
		return false
	var parent: BrainRegion = HistoryLookup.brain_region(StringName(String(snapshot["parent_region_id"])))
	if parent == null:
		push_error("Delete undo: parent circuit %s is not loaded" % snapshot["parent_region_id"])
		return false
	var group := String(properties.get("cortical_group", "")).to_upper()
	# FEAGI makes such an area only inside a circuit, but lets it move out, as it does when its circuit is deleted.
	var by_way_of: BrainRegion = await _any_circuit(parent) if parent.is_root_region() and group in ["CUSTOM", "MEMORY"] else null
	var created: FeagiRequestOutput = await _create_area(snapshot, properties, by_way_of if by_way_of != null else parent, group, parsed_position["value"], parsed_dimensions["value"])
	if by_way_of != null and HistoryLookup.accepted(created):
		var made := HistoryLookup.cortical_area(StringName(String(created.decode_response_as_dict().get("cortical_id", ""))))
		if made != null:
			await FeagiCore.requests.circuits.move_objects_to_region(parent, [made] as Array[GenomeObject])
	if by_way_of != null and by_way_of.friendly_name == PASSING_THROUGH:
		await FeagiCore.requests.circuits.delete_regions_and_raise_internals(by_way_of)
	if not HistoryLookup.accepted(created):
		return false
	var response: Dictionary = created.decode_response_as_dict()
	var new_id := String(response.get("cortical_id", ""))
	if new_id == "":
		push_error("Delete undo: FEAGI created %s without returning an id" % properties["cortical_name"])
		return false
	var old_id := edit.original_id_at(index)
	edit.set_restored_id(index, new_id)
	if new_id != old_id:
		FeagiCore.requests.changes.area_ids_changed.emit({old_id: new_id})
	return true


const PASSING_THROUGH: StringName = &"Undoing"

static func _any_circuit(root: BrainRegion) -> BrainRegion:
	for region: BrainRegion in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values():
		if not region.is_root_region() and not region.is_classifier_circuit:
			return region
	var made: FeagiRequestOutput = await FeagiCore.requests.circuits.create_region(root, [], PASSING_THROUGH, Vector2i.ZERO, Vector3i.ZERO, &"", false)
	return HistoryLookup.brain_region(StringName(String(made.decode_response_as_dict().get("region_id", "")))) if HistoryLookup.accepted(made) else null


## Reads the areas of the unit that still exist and the unit's template, then plans the create request.
static func _plan_unit(edit: DeleteAreaEdit, indices: Array) -> Dictionary:
	var snapshots: Array = []
	for index in indices:
		snapshots.append(edit.snapshot_at(index))
	var first: Dictionary = snapshots[0]
	var properties: Dictionary = first["properties"]
	var group := String(properties.get("cortical_group", "")).to_upper()
	var template: CorticalTemplate = _template_by_id(StringName(String(first.get("template_id", ""))), group)
	if template == null:
		return {"ok": false, "reason": "no I/O template"}
	var parsed_position: Dictionary = PositionEdit.parse_vector3i(properties.get("coordinates_3d", null))
	if not bool(parsed_position.get("ok", false)):
		return {"ok": false, "reason": "no coordinates", "never": true}
	var survivors: Array = []
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	for area: AbstractCorticalArea in areas.values():
		if AbstractCorticalArea.cortical_type_to_str(area.cortical_type).to_upper() != group:
			continue
		if area.cortical_subtype != String(properties.get("cortical_subtype", "")) or area.unit_id != int(first["unit_id"]):
			continue
		var read: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(area.cortical_ID, false)
		if not HistoryLookup.accepted(read):
			return {"ok": false, "reason": "an area that stayed could not be read"}
		survivors.append(read.decode_response_as_dict())
	var metadata: FeagiRequestOutput = await FeagiCore.requests.new_areas.get_cortical_template_metadata()
	if not HistoryLookup.accepted(metadata):
		return {"ok": false, "reason": "the unit templates could not be read"}
	var templates: Dictionary = metadata.decode_response_as_dict()
	if templates.get("types") is Dictionary:
		templates = templates["types"]
	var unit: Dictionary = DeleteAreaEdit.plan_unit(snapshots, survivors, templates.get(String(template.ID), {}))
	if not bool(unit.get("ok", false)):
		return unit
	unit["template"] = template
	unit["indices"] = indices
	unit["position"] = parsed_position["value"]
	return unit


static func _create_unit(edit: DeleteAreaEdit, unit: Dictionary) -> bool:
	var first: Dictionary = edit.snapshot_at(unit["indices"][0])
	var created: FeagiRequestOutput = await FeagiCore.requests.new_areas.add_IOPU_cortical_area(unit["template"], int(unit["device_count"]), unit["position"], bool(first["coordinates_2d_defined"]), first["coordinates_2d"], int(unit["unit_id"]), int(unit["neurons_per_voxel"]), unit["data_types"], unit["sizes"])
	if not HistoryLookup.accepted(created):
		return false
	var wanted: Dictionary = {}
	for index in unit["indices"]:
		wanted[int(DeleteAreaEdit.find_property(edit.snapshot_at(index)["properties"], "subunit_id")["value"])] = index
	var picked: Dictionary = DeleteAreaEdit.match_created(created.decode_response_as_dict().get("areas", []), wanted)
	for index in picked["ids"].keys():
		var new_id := String(picked["ids"][index])
		edit.set_restored_id(index, new_id)
		if new_id != edit.original_id_at(index):
			FeagiCore.requests.changes.area_ids_changed.emit({edit.original_id_at(index): new_id})
	# FEAGI creates the whole unit. Areas that were already gone before this delete are removed again.
	for cortical_id in picked["extra"]:
		var area: AbstractCorticalArea = HistoryLookup.cortical_area(StringName(cortical_id))
		if area == null or not HistoryLookup.accepted(await FeagiCore.requests.areas.delete_cortical_area(area)):
			push_warning("Delete undo: could not remove %s, which was not part of the delete" % cortical_id)
	if not bool(picked["complete"]):
		push_error("Delete undo: FEAGI did not return every area of the unit")
		return false
	return true


static func _create_area(snapshot: Dictionary, properties: Dictionary, parent: BrainRegion, group: String, position: Vector3i, dimensions: Vector3i) -> FeagiRequestOutput:
	var cortical_name := StringName(String(properties["cortical_name"]))
	var coordinates_2d: Vector2i = snapshot["coordinates_2d"]
	var coordinates_2d_defined: bool = bool(snapshot["coordinates_2d_defined"])
	if group == "MEMORY":
		return await FeagiCore.requests.new_areas.add_custom_memory_cortical_area(cortical_name, position, dimensions, parent, coordinates_2d_defined, coordinates_2d)
	return await FeagiCore.requests.new_areas.add_custom_cortical_area(cortical_name, position, dimensions, parent, coordinates_2d_defined, coordinates_2d)


## FEAGI refuses all settings of an area when they name a modulator that was deleted since.
static func _without_deleted_modulators(payload: Dictionary) -> Dictionary:
	if not payload.get("modulators") is Array or (payload["modulators"] as Array).is_empty():
		return payload
	var listing: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
	return only_modulators_in(payload, listing.decode_response_as_dict()) if HistoryLookup.accepted(listing) else payload


## [param known] is what FEAGI lists: modulator id to definition.
static func only_modulators_in(payload: Dictionary, known: Dictionary) -> Dictionary:
	var out := payload.duplicate(true)
	out["modulators"] = (payload["modulators"] as Array).filter(func(id: Variant) -> bool: return known.has(String(id)))
	return out


static func _restore_properties(edit: DeleteAreaEdit, index: int) -> bool:
	var properties: Dictionary = edit.snapshot_at(index)["properties"]
	var restored_id := StringName(edit.restored_id_at(index))
	var created: Dictionary = {}
	if DeleteAreaEdit.has_older_settings(properties):
		var read: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(restored_id, false)
		if not HistoryLookup.accepted(read):
			return false
		created = read.decode_response_as_dict()
	# Read from JSON, so 5 is 5.0 here. FEAGI skips "5.0" for a setting that counts something.
	var payload: Dictionary = GenomeChangeLog.whole_numbers(DeleteAreaEdit.remap_value(DeleteAreaEdit.update_payload(properties, created), edit.id_map()))
	if _is_io_group(String(properties.get("cortical_group", ""))): # FEAGI made it in a circuit of its own
		var area := HistoryLookup.cortical_area(restored_id)
		var parent := HistoryLookup.brain_region(StringName(String(edit.snapshot_at(index)["parent_region_id"])))
		if area != null and parent != null and area.current_parent_region != parent:
			var moving: Array[GenomeObject] = [area]
			if not HistoryLookup.accepted(await FeagiCore.requests.circuits.move_objects_to_region(parent, moving)):
				return false
	if payload.is_empty():
		return true
	var wanted: Variant = payload.get("modulators")
	payload = await _without_deleted_modulators(payload)
	for id: Variant in (wanted if wanted is Array else []):
		if id not in payload["modulators"] and String(id) not in edit.modulators_gone:
			edit.modulators_gone.append(String(id))
	var result: FeagiRequestOutput = await FeagiCore.requests.areas.update_cortical_area(restored_id, payload.duplicate(true))
	if not HistoryLookup.accepted(result):
		return false
	var response: Dictionary = result.decode_response_as_dict()
	var updated_id := String(response.get("cortical_id", restored_id))
	if updated_id != "" and updated_id != String(restored_id):
		edit.set_restored_id(index, updated_id)
	return true


static func _delete_restored(edit: DeleteAreaEdit) -> bool:
	var areas: Array[AbstractCorticalArea] = []
	for index in edit.area_count():
		var restored := edit.restored_id_at(index)
		if restored == "":
			push_error("Delete redo: area %s has not been restored" % edit.original_id_at(index))
			return false
		var area: AbstractCorticalArea = HistoryLookup.cortical_area(StringName(restored))
		if area == null:
			push_error("Delete redo: restored area %s is not loaded" % restored)
			return false
		areas.append(area)
	var result: FeagiRequestOutput
	if areas.size() == 1:
		result = await FeagiCore.requests.areas.delete_cortical_area(areas[0])
	else:
		result = await FeagiCore.requests.areas.mass_delete_cortical_areas(areas)
	return HistoryLookup.accepted(result)


static func _incoming_mappings(area: AbstractCorticalArea) -> Array:
	var incoming: Array = []
	for source in area.afferent_mappings.keys():
		if not (source is AbstractCorticalArea):
			continue
		var source_area := source as AbstractCorticalArea
		if source_area.cortical_ID == area.cortical_ID:
			continue
		var mapping_set: InterCorticalMappingSet = area.afferent_mappings[source]
		incoming.append({
			"source_id": String(source_area.cortical_ID),
			"rules": SingleMappingDefinition.to_FEAGI_JSON_array(mapping_set.mappings),
		})
	return incoming


static func _is_io_group(group: String) -> bool:
	var normalized := group.to_upper()
	return normalized == "IPU" or normalized == "OPU"


static func _template_for_area(area: AbstractCorticalArea, group: String) -> CorticalTemplate:
	var by_id: CorticalTemplate = _template_by_id(area.cortical_ID, group)
	if by_id != null:
		return by_id
	if area.cortical_subtype != "":
		return _template_by_id(StringName(area.cortical_subtype), group)
	# The first four bytes of an input's or output's id are its type.
	return _template_by_id(StringName(FEAGIUtils.id_to_bytes(area.cortical_ID).slice(0, 4).get_string_from_ascii()), group)


static func _template_by_id(template_id: StringName, group: String) -> CorticalTemplate:
	if template_id == &"":
		return null
	var templates: Dictionary = FeagiCore.feagi_local_cache.OPU_templates if group.to_upper() == "OPU" else FeagiCore.feagi_local_cache.IPU_templates
	var found: Variant = templates.get(template_id, null)
	if found is CorticalTemplate:
		return found as CorticalTemplate
	return null
