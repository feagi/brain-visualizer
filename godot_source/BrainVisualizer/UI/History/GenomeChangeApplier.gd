extends RefCounted
class_name GenomeChangeApplier
## Writes the parts of a [GenomeChangeEdit] to FEAGI: the values from before it for undo, those from after it for redo.


static func apply(edit: GenomeChangeEdit, forward: bool) -> Dictionary:
	var written: Array[Dictionary] = []
	var ordered := in_writing_order(edit.parts, forward)
	for part in ordered:
		if ports_come_last(edit.parts) and _is_ports(part):
			var same := ordered.filter(func(other: Dictionary) -> bool: return _is_ports(other) and StringName(other["id"]) == StringName(part["id"]))
			if not is_same(part, same.back()):
				continue
			part = final_ports(same, forward) # now, because areas that came back may have new ids
		if await _write(part, forward):
			written.append(part)
			continue
		# All or nothing: put back what this step already wrote.
		written.reverse()
		for done in written:
			await _write(done, not forward)
		return {"ok": false, "save_failed": false}
	FeagiCore.requests.save_genome_soon()
	return {"ok": true, "save_failed": false}


## Undo runs backwards. Ports come last when areas or circuits come and go, because only a member can be a port.
static func in_writing_order(parts: Array[Dictionary], forward: bool) -> Array[Dictionary]:
	var ordered: Array[Dictionary] = parts.duplicate()
	if not forward:
		ordered.reverse()
	if not ports_come_last(parts):
		return ordered
	var ports := ordered.filter(_is_ports)
	ordered = ordered.filter(func(part: Dictionary) -> bool: return not _is_ports(part))
	ordered.append_array(ports)
	return ordered


static func ports_come_last(parts: Array[Dictionary]) -> bool:
	return parts.any(func(part: Dictionary) -> bool: return part["kind"] in [GenomeChangeLog.MEMBERSHIP, GenomeChangeLog.CIRCUIT_CREATED])


## One part out of all port changes of one circuit, in writing order. FEAGI refuses the lists in between once members have moved.
static func final_ports(changes: Array[Dictionary], forward: bool) -> Dictionary:
	var merged: Dictionary = changes[0].duplicate(true)
	for change in changes.slice(1):
		merged["after" if forward else "before"].merge(change["after" if forward else "before"], true)
		merged["before" if forward else "after"].merge(change["before" if forward else "after"], false)
	return merged


static func _is_ports(part: Dictionary) -> bool:
	var values: Variant = part["after"]
	return part["kind"] == GenomeChangeLog.CIRCUIT and (values.has("designated_inputs") or values.has("designated_outputs"))


static func _write(part: Dictionary, forward: bool) -> bool:
	var wanted: Variant = part["after"] if forward else part["before"]
	var current: Variant = part["before"] if forward else part["after"]
	var requests: FEAGIRequests = FeagiCore.requests
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var id := StringName(part["id"])
	match part["kind"]:
		GenomeChangeLog.AREA:
			if not _accepted(await requests.update_cortical_area(id, (wanted as Dictionary).duplicate(true))):
				return false
			if (wanted as Dictionary).has("modulators"):
				requests.modulators_changed.emit()
			return true
		GenomeChangeLog.AREA_CREATED:
			return await _create_areas(part) if wanted != null else await _delete_areas(part, current)
		GenomeChangeLog.BURST_RATE:
			return _accepted(await requests.update_burst_delay(wanted))
		GenomeChangeLog.CIRCUIT:
			return await _write_circuit(cache.brain_regions.available_brain_regions.get(id, null), wanted, _is_ports(part))
		GenomeChangeLog.CIRCUIT_CREATED:
			return await _create_circuit(id, wanted) if wanted != null else await _delete_circuit(id)
		GenomeChangeLog.MEMBERSHIP:
			return await _move_members(wanted)
		GenomeChangeLog.MAPPING:
			if not _accepted(await requests.restore_mapping_rules(id, StringName(part["destination"]), wanted)):
				return false
			if (wanted as Array).is_empty():
				await requests._refresh_classifier_after_input_unmap(cache.cortical_areas.available_cortical_areas.get(StringName(part["destination"]), null))
				return true
			return await DeleteAreaApplier.restore_twins(part.get("twins", []))
		GenomeChangeLog.RULE:
			if wanted != null:
				return _accepted(await requests.write_rule(id, wanted, current == null))
			await requests.get_morphology_usage(id) # a delete is refused until BV knows that nothing uses the rule
			var rule: BaseMorphology = cache.morphologies.available_morphologies.get(id, null)
			return rule == null or _accepted(await requests.delete_morphology(rule))
		GenomeChangeLog.RULE_NAME:
			return _accepted(await requests.rename_morphology(StringName(current), StringName(wanted)))
		GenomeChangeLog.MODULATOR:
			if not _accepted(await requests.update_modulator(String(id), wanted)):
				return false
			await cache.refresh_cortical_areas_from_feagi()
			return true
		GenomeChangeLog.MODULATOR_NAME:
			if not _accepted(await requests.rename_modulator(current, wanted)):
				return false
			await cache.refresh_cortical_areas_from_feagi()
			return true
		GenomeChangeLog.CLASSIFIER:
			var classifier: GenomeClassifier = cache.classifiers.get(id, null)
			return classifier != null and _accepted(await requests.write_classifier_fields(classifier, wanted))
	push_error("Undo: nothing writes a %s" % part["kind"])
	return false


static func _write_circuit(region: BrainRegion, wanted: Dictionary, is_ports: bool) -> bool:
	if is_ports:
		if region == null: # the same step deleted it, and its ports with it
			return true
		return _accepted(await FeagiCore.requests.set_region_designated_io(region,
			wanted.get("designated_inputs", region.designated_inputs), wanted.get("designated_outputs", region.designated_outputs)))
	if region == null:
		return false
	return _accepted(await FeagiCore.requests.edit_region_object(
		region, region.current_parent_region,
		StringName(wanted.get("title", region.friendly_name)),
		StringName(wanted.get("description", region.description)),
		FEAGIUtils.array_to_vector2i(wanted["coordinates_2d"]) if wanted.has("coordinates_2d") else region.coordinates_2D,
		FEAGIUtils.array_to_vector3i(wanted["coordinates_3d"]) if wanted.has("coordinates_3d") else region.coordinates_3D))


## Creates the circuit empty, under the id it had. Its members are parts of their own.
static func _create_circuit(id: StringName, definition: Dictionary) -> bool:
	var regions: Dictionary = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	var parent: BrainRegion = regions.get(StringName(definition["parent_region_id"]), null)
	if parent == null:
		return false
	var nothing: Array[GenomeObject] = []
	if not _accepted(await FeagiCore.requests.create_region(parent, nothing, StringName(definition["title"]),
			FEAGIUtils.array_to_vector2i(definition["coordinates_2d"]), FEAGIUtils.array_to_vector3i(definition["coordinates_3d"]), id, false)):
		return false
	if definition["description"] == "":
		return true
	return await _write_circuit(regions.get(id, null), {"description": definition["description"]}, false)


static func _delete_circuit(id: StringName) -> bool:
	var region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(id, null)
	return region == null or _accepted(await FeagiCore.requests.delete_regions_and_raise_internals(region))


static func _move_members(circuit_of: Dictionary) -> bool:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var by_circuit: Dictionary = {}
	for id in circuit_of:
		var member: GenomeObject = cache.brain_regions.available_brain_regions.get(StringName(id), cache.cortical_areas.available_cortical_areas.get(StringName(id), null))
		if member == null:
			return false
		if not by_circuit.has(circuit_of[id]):
			var members: Array[GenomeObject] = []
			by_circuit[circuit_of[id]] = members
		by_circuit[circuit_of[id]].append(member)
	for id in by_circuit:
		var target: BrainRegion = cache.brain_regions.available_brain_regions.get(StringName(id), null)
		if target == null or not _accepted(await FeagiCore.requests.move_objects_to_region(target, by_circuit[id])):
			return false
	return true


static func _create_areas(part: Dictionary) -> bool:
	var snapshot: DeleteAreaEdit = part.get("snapshot", null)
	if snapshot == null:
		return false
	return bool((await DeleteAreaApplier.apply(snapshot, false))["ok"])


## Keeps what the areas were just before, so that they can come back with everything set on them since.
static func _delete_areas(part: Dictionary, ids: Array) -> bool:
	var areas: Array[AbstractCorticalArea] = []
	for id in ids:
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(id), null)
		if area != null:
			areas.append(area)
	if areas.is_empty():
		return true
	var snapshot: DeleteAreaEdit = await DeleteAreaApplier.capture(areas)
	if snapshot == null or snapshot.area_count() < areas.size():
		return false
	part["snapshot"] = snapshot
	return _accepted(await FeagiCore.requests.delete_cortical_area(areas[0]) if areas.size() == 1 else await FeagiCore.requests.mass_delete_cortical_areas(areas))


## True when everything in these circuits can be created again.
static func can_restore_circuits(regions: Array[BrainRegion]) -> bool:
	for region in regions:
		var circuits: Array[BrainRegion] = region.get_all_subregions_recursive()
		circuits.append(region)
		for circuit in circuits:
			if circuit.is_classifier_circuit or not circuit.contained_classifiers.is_empty():
				return false
			for area in circuit.contained_cortical_areas:
				if not DeleteAreaEdit.can_recreate(String(AbstractCorticalArea.cortical_type_to_str(area.cortical_type))):
					return false
	return true


## The step that a delete of [param region] with everything in it will be. Null when an area cannot be read.
static func capture_circuit_delete(region: BrainRegion) -> GenomeChangeEdit:
	await FeagiCore.requests.learn_memory_twins()
	var circuits: Array[BrainRegion] = []
	FeagiCore.requests._collect_regions_deepest_first(region, circuits)
	var areas: Array[AbstractCorticalArea] = []
	var ids: Array = []
	for circuit in circuits:
		for area in circuit.contained_cortical_areas:
			if FeagiCore.feagi_local_cache.cortical_areas.find_memory_area_for_twin(area) == null: # FEAGI makes the twins again
				areas.append(area)
				ids.append(String(area.cortical_ID))
	var parts: Array[Dictionary] = []
	if not areas.is_empty():
		var snapshot: DeleteAreaEdit = await DeleteAreaApplier.capture(areas)
		if snapshot == null or snapshot.area_count() < areas.size():
			return null
		parts.append({"kind": GenomeChangeLog.AREA_CREATED, "id": StringName(ids[0]), "before": ids, "after": null, "snapshot": snapshot})
	for circuit in circuits:
		parts.append({"kind": GenomeChangeLog.CIRCUIT_CREATED, "id": circuit.region_ID, "before": FEAGIRequests._circuit_definition(circuit), "after": null})
	circuits.reverse() # undo starts at the end: a circuit can only use a port that the one inside it already has
	for circuit in circuits:
		if not circuit.designated_inputs.is_empty() or not circuit.designated_outputs.is_empty():
			parts.append({"kind": GenomeChangeLog.CIRCUIT, "id": circuit.region_ID,
				"before": {"designated_inputs": GenomeChangeLog.whole_numbers(circuit.designated_inputs), "designated_outputs": GenomeChangeLog.whole_numbers(circuit.designated_outputs)},
				"after": {"designated_inputs": [], "designated_outputs": []}})
	return GenomeChangeEdit.new("deletion of circuit %s" % region.friendly_name, parts)


static func _accepted(result: FeagiRequestOutput) -> bool:
	return result != null and not result.has_errored and result.success and not result.failed_requirement
