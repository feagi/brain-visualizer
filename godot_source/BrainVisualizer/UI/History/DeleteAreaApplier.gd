extends RefCounted
class_name DeleteAreaApplier
## Snapshots cortical areas before delete, then recreates them and their mappings on undo.


## Reads each area from FEAGI before it is deleted. Returns null when a read fails.
## Areas whose group cannot be created again are omitted.
static func capture(areas: Array[AbstractCorticalArea]) -> DeleteAreaEdit:
	var edit := DeleteAreaEdit.new()
	var restorable: Array[AbstractCorticalArea] = []
	var ids: Array[StringName] = []
	for area in areas:
		if DeleteAreaEdit.can_recreate(String(AbstractCorticalArea.cortical_type_to_str(area.cortical_type))):
			restorable.append(area)
			ids.append(area.cortical_ID)
	if ids.is_empty():
		return edit
	# One request for all: one per area makes a large delete wait long after Confirm
	var records: Dictionary = await FeagiCore.requests.get_cortical_area_records(ids)
	for area in restorable:
		var record: Variant = records.get(String(area.cortical_ID))
		if not record is Dictionary:
			return null
		var properties: Dictionary = (record as Dictionary).duplicate(true)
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
		})
	return edit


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
		if not await _recreate(edit):
			return {"ok": false, "save_failed": false, "never_restorable": edit.never_restorable}
	var save_result: FeagiRequestOutput = await FeagiCore.requests.save_genome()
	return {"ok": true, "save_failed": save_result == null or save_result.has_errored}


static func _recreate(edit: DeleteAreaEdit) -> bool:
	# Every unit is checked before anything is created, so a refused undo leaves nothing half restored.
	var units: Array[Dictionary] = []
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
	for write in edit.mapping_writes():
		var rules: Array = write["rules"]
		if rules.is_empty():
			continue
		var mapping_result: FeagiRequestOutput = await FeagiCore.requests.restore_mapping_rules(
			StringName(String(write["source_id"])),
			StringName(String(write["destination_id"])),
			rules
		)
		if not _accepted(mapping_result):
			return false
	return true


static func _ensure_created(edit: DeleteAreaEdit, index: int) -> bool:
	var restored := edit.restored_id_at(index)
	if restored != "" and _cortical_area(StringName(restored)) != null:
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
	var parent: BrainRegion = _brain_region(StringName(String(snapshot["parent_region_id"])))
	if parent == null:
		push_error("Delete undo: parent circuit %s is not loaded" % snapshot["parent_region_id"])
		return false
	var group := String(properties.get("cortical_group", "")).to_upper()
	var created: FeagiRequestOutput = await _create_area(snapshot, properties, parent, group, parsed_position["value"], parsed_dimensions["value"])
	if not _accepted(created):
		return false
	var response: Dictionary = created.decode_response_as_dict()
	var new_id := String(response.get("cortical_id", ""))
	if new_id == "":
		push_error("Delete undo: FEAGI created %s without returning an id" % properties["cortical_name"])
		return false
	edit.set_restored_id(index, new_id)
	return true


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
		var read: FeagiRequestOutput = await FeagiCore.requests.get_cortical_area(area.cortical_ID)
		if not _accepted(read):
			return {"ok": false, "reason": "an area that stayed could not be read"}
		survivors.append(read.decode_response_as_dict())
	var metadata: FeagiRequestOutput = await FeagiCore.requests.get_cortical_template_metadata()
	if not _accepted(metadata):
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
	var created: FeagiRequestOutput = await FeagiCore.requests.add_IOPU_cortical_area(unit["template"], int(unit["device_count"]), unit["position"], bool(first["coordinates_2d_defined"]), first["coordinates_2d"], int(unit["unit_id"]), int(unit["neurons_per_voxel"]), unit["data_types"], unit["sizes"])
	if not _accepted(created):
		return false
	var wanted: Dictionary = {}
	for index in unit["indices"]:
		wanted[int(DeleteAreaEdit.find_property(edit.snapshot_at(index)["properties"], "subunit_id")["value"])] = index
	var picked: Dictionary = DeleteAreaEdit.match_created(created.decode_response_as_dict().get("areas", []), wanted)
	for index in picked["ids"].keys():
		edit.set_restored_id(index, picked["ids"][index])
	# FEAGI creates the whole unit. Areas that were already gone before this delete are removed again.
	for cortical_id in picked["extra"]:
		var area: AbstractCorticalArea = _cortical_area(StringName(cortical_id))
		if area == null or not _accepted(await FeagiCore.requests.delete_cortical_area(area)):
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
		return await FeagiCore.requests.add_custom_memory_cortical_area(cortical_name, position, dimensions, parent, coordinates_2d_defined, coordinates_2d)
	return await FeagiCore.requests.add_custom_cortical_area(cortical_name, position, dimensions, parent, coordinates_2d_defined, coordinates_2d)


static func _restore_properties(edit: DeleteAreaEdit, index: int) -> bool:
	var properties: Dictionary = edit.snapshot_at(index)["properties"]
	var created: Dictionary = {}
	if DeleteAreaEdit.has_older_settings(properties):
		var read: FeagiRequestOutput = await FeagiCore.requests.get_cortical_area(StringName(edit.restored_id_at(index)))
		if not _accepted(read):
			return false
		created = read.decode_response_as_dict()
	var payload: Dictionary = DeleteAreaEdit.update_payload(properties, created)
	payload = DeleteAreaEdit.remap_value(payload, edit.id_map())
	if payload.is_empty():
		return true
	var restored_id := StringName(edit.restored_id_at(index))
	var result: FeagiRequestOutput = await FeagiCore.requests.update_cortical_area(restored_id, payload.duplicate(true))
	if not _accepted(result):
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
		var area: AbstractCorticalArea = _cortical_area(StringName(restored))
		if area == null:
			push_error("Delete redo: restored area %s is not loaded" % restored)
			return false
		areas.append(area)
	var result: FeagiRequestOutput
	if areas.size() == 1:
		result = await FeagiCore.requests.delete_cortical_area(areas[0])
	else:
		result = await FeagiCore.requests.mass_delete_cortical_areas(areas)
	return _accepted(result)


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
	if area.cortical_subtype == "":
		return null
	return _template_by_id(StringName(area.cortical_subtype), group)


static func _template_by_id(template_id: StringName, group: String) -> CorticalTemplate:
	if template_id == &"":
		return null
	var templates: Dictionary = FeagiCore.feagi_local_cache.OPU_templates if group.to_upper() == "OPU" else FeagiCore.feagi_local_cache.IPU_templates
	var found: Variant = templates.get(template_id, null)
	if found is CorticalTemplate:
		return found as CorticalTemplate
	return null


static func _cortical_area(cortical_id: StringName) -> AbstractCorticalArea:
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var found: Variant = areas.get(cortical_id, null)
	if found is AbstractCorticalArea:
		return found as AbstractCorticalArea
	return null


static func _brain_region(region_id: StringName) -> BrainRegion:
	var regions: Dictionary = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	var found: Variant = regions.get(region_id, null)
	if found is BrainRegion:
		return found as BrainRegion
	return null


static func _accepted(result: FeagiRequestOutput) -> bool:
	return result != null and not result.has_errored and result.success and not result.failed_requirement
