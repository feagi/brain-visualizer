extends RefCounted
class_name ModulatorSnapshot
## Everything about one modulator, so that undo can bring it back after it was deleted: its definition, its trigger area with
## the connections into it, and what it acts on.


## Null when FEAGI does not know the modulator or does not answer.
static func take(id: String) -> Variant:
	var requests: FEAGIRequests = FeagiCore.requests
	var driver_id := await _driver_of(id)
	var definition: Variant = await requests.modulators.read_modulator(id)
	var usage: FeagiRequestOutput = await requests.modulators.get_modulator_usage(id)
	if driver_id == "" or definition == null or usage == null or not usage.success:
		return null
	var snapshot := {"definition": GenomeChangeLog.whole_numbers(definition), "driver": driver_id, "incoming": [], "areas": [], "mappings": []}
	var driver: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(driver_id))
	if driver != null:
		snapshot["coordinates_3d"] = FEAGIUtils.vector3i_to_array(driver.coordinates_3D)
		if driver.current_parent_region != null:
			snapshot["circuit"] = String(driver.current_parent_region.region_ID)
		for source: Variant in driver.afferent_mappings:
			if source is AbstractCorticalArea:
				var into: Variant = await requests.mappings.read_mapping_rules(source.cortical_ID, driver.cortical_ID, false)
				if into is Array:
					snapshot["incoming"].append({"source": String(source.cortical_ID), "rules": into})
	var used: Dictionary = usage.decode_response_as_dict()
	for area: Variant in used.get("areas", []):
		snapshot["areas"].append(String(area))
	for pair: Dictionary in used.get("mappings", []):
		var rules: Variant = await requests.mappings.read_mapping_rules(StringName(str(pair["src"])), StringName(str(pair["dst"])), false)
		if rules is Array:
			snapshot["mappings"].append({"source": String(pair["src"]), "destination": String(pair["dst"]), "rules": rules})
	return snapshot


## Makes the modulator again. FEAGI gives its trigger a new id. False when it was not made.
static func restore(id: String, snapshot: Dictionary) -> bool:
	var requests: FEAGIRequests = FeagiCore.requests
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	if not _accepted(await requests.modulators.create_modulator(id, snapshot["definition"])):
		return false
	await cache.refresh_cortical_areas_from_feagi()
	var driver_id := await _driver_of(id)
	var driver: AbstractCorticalArea = cache.cortical_areas.available_cortical_areas.get(StringName(driver_id))
	if driver == null:
		push_error("Undo: FEAGI made no trigger area for modulator %s" % id)
		return true
	var old_id := String(snapshot["driver"])
	if old_id != driver_id:
		requests.changes.area_ids_changed.emit({old_id: driver_id})
	var complete := true
	var circuit: BrainRegion = cache.brain_regions.available_brain_regions.get(StringName(str(snapshot.get("circuit", ""))))
	if circuit != null and driver.current_parent_region != circuit:
		complete = _accepted(await requests.circuits.move_objects_to_region(circuit, [driver] as Array[GenomeObject])) and complete
	if snapshot.has("coordinates_3d"):
		complete = _accepted(await requests.areas.update_cortical_area(driver.cortical_ID, {"coordinates_3d": snapshot["coordinates_3d"]})) and complete
	for entry: Dictionary in snapshot["incoming"]:
		complete = _accepted(await requests.mappings.restore_mapping_rules(StringName(entry["source"]), StringName(driver_id), entry["rules"])) and complete
	for area_id: String in snapshot["areas"]:
		complete = await _subscribe(StringName(area_id), id) and complete
	for entry: Dictionary in snapshot["mappings"]:
		var source := driver_id if entry["source"] == old_id else String(entry["source"])
		var destination := driver_id if entry["destination"] == old_id else String(entry["destination"])
		complete = _accepted(await requests.mappings.restore_mapping_rules(StringName(source), StringName(destination), entry["rules"])) and complete
	if not complete:
		BV.NOTIF.add_notification("Not everything that used modulator %s could be connected to it again." % id, NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	return true


static func remove(id: String) -> bool:
	return _accepted(await FeagiCore.requests.modulators.delete_modulator(id, await _driver_of(id)))


## Takes the modulator off every area and connection that uses it, without a step of undo of its own. Returns what
## [method put_back] needs, with "complete" false when one of them could not be changed.
static func take_off_users(id: String) -> Dictionary:
	var requests: FEAGIRequests = FeagiCore.requests
	var taken := {"complete": true, "areas": [], "mappings": []}
	var usage: FeagiRequestOutput = await requests.modulators.get_modulator_usage(id)
	if not _accepted(usage):
		return taken # FEAGI still refuses the delete of one in use
	var used: Dictionary = usage.decode_response_as_dict()
	var areas: Array = used.get("areas", [])
	var pairs: Array = [] # FEAGI names a connection once for each rule of it that uses the modulator
	for pair: Dictionary in used.get("mappings", []):
		if pair not in pairs:
			pairs.append(pair)
	if areas.is_empty() and pairs.is_empty():
		return taken
	var listing: FeagiRequestOutput = await requests.modulators.list_modulators()
	if not _accepted(listing):
		taken["complete"] = false
		return taken
	var others: Dictionary = listing.decode_response_as_dict()
	others.erase(id)
	# All are read before the first write, so that a connection that can't be restored leaves everything as it is
	var connections: Array[Dictionary] = []
	for pair: Dictionary in pairs:
		var source := StringName(str(pair["src"]))
		var destination := StringName(str(pair["dst"]))
		var rules: Variant = await requests.mappings.read_mapping_rules(source, destination, false)
		if not rules is Array:
			taken["complete"] = false
			return taken
		connections.append({"source": source, "destination": destination, "rules": rules})
	# FEAGI 3.0 takes a connection off R-STDP but never back to it, so the modulator stays and FEAGI refuses the delete
	if MappingRequests.is_feagi_3() and connections.any(func(entry: Dictionary) -> bool: return entry["rules"].any(_learns_by_reward)):
		return taken
	requests.changes.pause()
	# Each is noted before its write: FEAGI may apply a write whose answer never arrives, and putting back twice is harmless
	for area: Variant in areas:
		taken["areas"].append(str(area))
		if not await _unsubscribe(StringName(str(area)), id):
			taken["complete"] = false
			break
	for entry: Dictionary in connections:
		if not taken["complete"]:
			break
		entry["without"] = MappingRuleMath.without_deleted_modulators(entry["rules"], others)
		taken["mappings"].append(entry)
		if not _accepted(await requests.mappings.restore_mapping_rules(entry["source"], entry["destination"], entry["without"], false)): # keeps what was learned
			taken["complete"] = false
			break
	requests.changes.resume()
	return taken


## Connects the modulator to its users again, after it could not be deleted.
static func put_back(id: String, taken: Dictionary) -> void:
	var requests: FEAGIRequests = FeagiCore.requests
	requests.changes.pause()
	var complete := true
	for area: String in taken["areas"]:
		complete = await _subscribe(StringName(area), id) and complete
	for entry: Dictionary in taken["mappings"]:
		complete = _accepted(await requests.mappings.restore_mapping_rules(entry["source"], entry["destination"], entry["rules"], false)) and complete
	requests.changes.resume()
	if not complete:
		BV.NOTIF.add_notification("Not everything that used modulator %s could be connected to it again." % id, NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


static func _unsubscribe(area_id: StringName, modulator_id: String) -> bool:
	var output: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(area_id, false)
	if not _accepted(output):
		return false
	var left: Array = modulators_of(output.decode_response_as_dict()).filter(func(id: Variant) -> bool: return str(id) != modulator_id)
	return _accepted(await FeagiCore.requests.areas.update_cortical_area(area_id, {"modulators": left}))


static func _subscribe(area_id: StringName, modulator_id: String) -> bool:
	var output: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(area_id, false)
	if not _accepted(output):
		return false
	var wanted: Array = modulators_of(output.decode_response_as_dict())
	if modulator_id in wanted:
		return true
	return _accepted(await FeagiCore.requests.areas.update_cortical_area(area_id, {"modulators": wanted + [modulator_id]}))


## The modulators in FEAGI's record of an area. FEAGI lists them one level down.
static func modulators_of(record: Dictionary) -> Array:
	var settings: Variant = record.get("properties")
	var ids: Variant = record.get("modulators", settings.get("modulators") if settings is Dictionary else null)
	return ids if ids is Array else []


static func _learns_by_reward(rule: Variant) -> bool:
	return rule is Dictionary and rule.get("plasticity_flag", false) == true and str(rule.get("plasticity_mode", "")).to_lower() in ["rstdp", "r-stdp"]


static func _driver_of(id: String) -> String:
	var listing: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
	var record: Variant = listing.decode_response_as_dict().get(id) if _accepted(listing) else null
	return str(record.get("driver_cortical_id", "")) if record is Dictionary else ""


static func _accepted(output: FeagiRequestOutput) -> bool:
	return output != null and output.success
