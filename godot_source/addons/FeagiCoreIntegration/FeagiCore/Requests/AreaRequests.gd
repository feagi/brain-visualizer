extends FEAGIRequestGroup
class_name AreaRequests
## Reading, changing and deleting areas.

const MemoryForgetting = preload("res://addons/FeagiCoreIntegration/FeagiCore/MemoryForgetting.gd")


## Moves areas in 3D with one call. [param moves]: AbstractCorticalArea -> Vector3i. They move here at once.
## Areas FEAGI did not move go back. Returns the ids of those.
func move_cortical_areas_3D(moves: Dictionary) -> Array[StringName]:
	var areas: Array[AbstractCorticalArea] = []
	areas.assign(moves.keys())
	var before: Dictionary = {}
	var request: Dictionary = {"cortical_id_list": AbstractCorticalArea.cortical_area_array_to_ID_array(areas)}
	for area in areas:
		before[area] = area.coordinates_3D
		request[area.cortical_ID] = {"coordinates_3d": FEAGIUtils.vector3i_to_array(moves[area])}
		area.moved_at = AbstractCorticalArea.MOVING
		area.FEAGI_change_coordinates_3D(moves[area])

	var not_ready: FeagiRequestOutput = _check_network_components_ready()
	var result: FeagiRequestOutput = not_ready
	if not_ready == null:
		result = await _call_feagi(APIRequestWorkerDefinition.define_single_PUT_call(
			FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, request))
	for area in areas:
		area.moved_at = Time.get_ticks_usec()
	var refused: Array[StringName] = []
	if result.success:
		return refused

	# FEAGI stops at the first area it refuses, so some may have moved. Go back, then read where they really are.
	for area in areas:
		if area.coordinates_3D == moves[area]: # not moved again meanwhile
			area.FEAGI_change_coordinates_3D(before[area])
	if not_ready == null:
		await get_cortical_areas(areas)
	for area in areas:
		if area.coordinates_3D != moves[area]:
			refused.append(area.cortical_ID)
	return refused


## Fetches the cortical area geometry without reloading the entire genome
func get_cortical_area_geometry() -> FeagiRequestOutput:
	# Network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	var cortical_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_GET_call(FeagiCore.network.http_API.address_list.GET_corticalArea_corticalArea_geometry)
	var cortical_data: FeagiRequestOutput = await _call_feagi(cortical_request)
	_return_if_HTTP_failed_and_automatically_handle(cortical_data)
	return cortical_data


## Flattens cortical-area API JSON: copies nested "properties" first, then overwrites with every
## top-level field (except the properties bag). Rust CorticalAreaInfo fields must win over stale
## duplicates still stored under properties (e.g. 1x1x1 per-device).
func _flatten_cortical_area_response_dict(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if raw.has("properties") and raw["properties"] is Dictionary:
		var nested: Dictionary = raw["properties"]
		for key in nested.keys():
			out[key] = nested[key]
	for key in raw.keys():
		if key == "properties":
			continue
		out[key] = raw[key]
	return out


## Requests an update of a cortical area's properties a single time
func get_cortical_area(checking_cortical_ID: StringName, is_news: bool = true) -> FeagiRequestOutput:
	# Fetching cortical area details
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Note: Removed the cache existence check to allow fetching missing cortical areas
	
	# Define Request
	var dict_to_send: Dictionary = {"cortical_id": checking_cortical_ID}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_corticalAreaProperties, dict_to_send)
	var asked_at: int = Time.get_ticks_usec()
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		push_error("FEAGI Requests: Unable to grab cortical area details of %s! Error: %s - %s" % [checking_cortical_ID, error_details[0], error_details[1]])
		return FEAGI_response_data
	
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var response_cortical_id: StringName = checking_cortical_ID
	if response.has("cortical_id") and response["cortical_id"] != null:
		response_cortical_id = response["cortical_id"]
	
	# Log visualization_voxel_granularity if present (suppressed)
	
	# Flatten nested properties so top-level CorticalAreaInfo fields override stale duplicates in properties.
	var properties_dict: Dictionary = _flatten_cortical_area_response_dict(response)
	properties_dict["cortical_id"] = response_cortical_id  # Add the authoritative ID to the properties dict
	if response_cortical_id != checking_cortical_ID and checking_cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		FeagiCore.feagi_local_cache.FEAGI_remap_cortical_id(checking_cortical_ID, response_cortical_id)
	
	# Check if cortical area exists in cache - if not, create it; if yes, update it
	if response_cortical_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		# Prevent incorrect reassignment to root if backend omits true parent region
		# If server reports parent_region_id as root but cache shows a non-root parent, trust cache
		var existing_area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[response_cortical_id]
		if properties_dict.has("parent_region_id"):
			var reported_parent: StringName = properties_dict["parent_region_id"]
			var current_parent: StringName = existing_area.current_parent_region.region_ID if existing_area != null and existing_area.current_parent_region != null else BrainRegion.ROOT_REGION_ID
			if reported_parent == BrainRegion.ROOT_REGION_ID and current_parent != BrainRegion.ROOT_REGION_ID:
				properties_dict["parent_region_id"] = current_parent
		var areas_cache: CorticalAreasCache = FeagiCore.feagi_local_cache.cortical_areas
		var were_suppressed: bool = areas_cache.suppress_update_notifications
		areas_cache.suppress_update_notifications = were_suppressed or not is_news
		areas_cache.FEAGI_update_cortical_area_from_dict(properties_dict, asked_at)
		areas_cache.suppress_update_notifications = were_suppressed
	else:
		# Need to create the cortical area - find the parent region first.
		# Missing parents join root only for core, IPU, and OPU.
		var incoming_parent: Variant = properties_dict.get("parent_region_id", null)
		var parent_region_id: StringName = &""
		if incoming_parent != null:
			parent_region_id = StringName(str(incoming_parent))
		
		if parent_region_id != &"" and parent_region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
			await FeagiCore.feagi_local_cache.refresh_brain_regions_from_feagi()
			if response_cortical_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
				FeagiCore.feagi_local_cache.cortical_areas.FEAGI_update_cortical_area_from_dict(properties_dict)
				return FEAGI_response_data
		if parent_region_id == &"" or parent_region_id not in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
			if AbstractCorticalArea.summary_may_join_root(properties_dict):
				var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
				if root_region == null:
					push_error("FEAGI REQUEST: Root region unavailable for cortical area '%s'" % checking_cortical_ID)
					return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
				parent_region_id = root_region.region_ID
			else:
				push_error("FEAGI REQUEST: Cortical area '%s' has no parent region and cannot join root" % checking_cortical_ID)
				return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
		
		# Check if parent region exists in cache
		if not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.has(parent_region_id):
			push_error("FEAGI REQUEST: Parent region '%s' not found in cache, cannot create cortical area '%s'" % [parent_region_id, checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("PARENT_REGION_NOT_FOUND")
		
		var parent_region_data = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[parent_region_id]
		if parent_region_data == null:
			push_error("FEAGI REQUEST: Parent region '%s' is null in cache, cannot create cortical area '%s'" % [parent_region_id, checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("PARENT_REGION_NULL")
		
		if not parent_region_data is BrainRegion:
			push_error("FEAGI REQUEST: Parent region '%s' is not a BrainRegion object (type: %s), cannot create cortical area '%s'" % [parent_region_id, type_string(typeof(parent_region_data)), checking_cortical_ID])
			return FeagiRequestOutput.requirement_fail("INVALID_PARENT_REGION")
		
		var parent_region: BrainRegion = parent_region_data as BrainRegion
		FeagiCore.feagi_local_cache.cortical_areas.FEAGI_add_cortical_area_from_dict(properties_dict, parent_region, response_cortical_id)
	return FEAGI_response_data


### Requests information on multiple cortical areas
## With [param update_cache] off, only returns the answer: updating the cache redraws the areas and tells the user.
## [param is_news]: false when BV only reads them again, so that nobody is told they changed.
func get_cortical_areas(checking_areas: Array[AbstractCorticalArea], update_cache: bool = true, is_news: bool = true) -> FeagiRequestOutput:
	# Basic FeagiCore checks first
	if !FeagiCore:
		push_error("FEAGI Requests: FeagiCore is null!")
		return FeagiRequestOutput.requirement_fail("FEAGICORE_NULL")
	
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Additional network component checks
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	# Define Request
	var asked_at: int = Time.get_ticks_usec()
	var IDs: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(checking_areas)
	var dict_to_send: Dictionary = {"cortical_id_list": IDs}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_corticalArea_multi_corticalAreaProperties, dict_to_send)

	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to grab cortical area details of %d cortical areas!" % len(checking_areas))
		return FEAGI_response_data
	if not update_cache:
		return FEAGI_response_data
	
	var areas_cache: CorticalAreasCache = FeagiCore.feagi_local_cache.cortical_areas
	var were_suppressed: bool = areas_cache.suppress_update_notifications
	areas_cache.suppress_update_notifications = were_suppressed or not is_news
	_cache_cortical_area_records(FEAGI_response_data.decode_response_as_dict(), asked_at)
	areas_cache.suppress_update_notifications = were_suppressed
	
	return FEAGI_response_data
	


## Records of many areas in one request: {cortical_id: record}, each as cortical_area_properties gives it.
## The cache is left as it is. Empty when the request fails.
func get_cortical_area_records(ids: Array[StringName]) -> Dictionary:
	var request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_corticalArea_multi_corticalAreaProperties, {"cortical_id_list": ids})
	request.only_reads = true
	var output: FeagiRequestOutput = await _call_feagi(request)
	if _return_if_HTTP_failed_and_automatically_handle(output):
		push_error("FEAGI Requests: Unable to grab the records of %d cortical areas!" % ids.size())
		return {}
	return output.decode_response_as_dict()


## Stores a multi/cortical_area_properties reply: {cortical_id: {...record...}}
func _cache_cortical_area_records(records: Dictionary, asked_at: int = CorticalAreasCache.MAX_TIME) -> void:
	for cortical_id in records.keys():
		var area_data: Dictionary = _flatten_cortical_area_response_dict(records[cortical_id])
		# Ensure cortical_id is in the dict (some responses omit it).
		# IMPORTANT: Cast to StringName so cache lookups using StringName keys work reliably.
		if not "cortical_id" in area_data:
			area_data["cortical_id"] = StringName(cortical_id)
		FeagiCore.feagi_local_cache.cortical_areas.FEAGI_update_cortical_area_from_dict(area_data, asked_at)


## {id: what FEAGI says of the area}, without those it did not answer for. Also updates the cache, without telling the user.
## One question for many areas: each question takes several frames, however short FEAGI's answer is.
func read_areas(areas: Array) -> Dictionary:
	var told: Dictionary = {}
	for start in range(0, areas.size(), AREAS_PER_READ):
		var some: Array[AbstractCorticalArea] = []
		some.assign(areas.slice(start, start + AREAS_PER_READ))
		var answer: FeagiRequestOutput = await get_cortical_areas(some, true, false)
		if answer.success and not answer.has_errored:
			told.merge(answer.decode_response_as_dict().duplicate(true))
	return told

const AREAS_PER_READ := 100 # FEAGI needs about half a second for these


## Gives every area of one unit a new unit number, which FEAGI takes as group_id; the area IDs stay.
## Succeeds only when the records FEAGI returns afterwards carry the new number.
func change_unit_number(members: Array[AbstractCorticalArea], unit_number: int) -> FeagiRequestOutput:
	var output: FeagiRequestOutput = await update_cortical_areas(members, {"group_id": unit_number})
	if output.has_errored or not output.success:
		return output
	for area in members:
		if area.unit_id != unit_number:
			return FeagiRequestOutput.requirement_fail("UNIT_NUMBER_NOT_APPLIED")
	return output


## FEAGI answers "updated" to the name cortical_neuron_per_vox_count and leaves the density as it was.
static func _use_feagis_names(properties: Dictionary) -> void:
	if properties.has("coding_signage"):
		properties["coding_signage"] = signage_for_feagi(String(properties["coding_signage"]))
	if properties.erase("cortical_synaptic_attractivity"): # FEAGI accepts it and keeps its own
		BV.NOTIF.add_notification("FEAGI does not let the synaptic attractivity of an area be changed, so it stays as it was.")
	if properties.has("cortical_neuron_per_vox_count"):
		properties["neurons_per_voxel"] = properties["cortical_neuron_per_vox_count"]
		properties.erase("cortical_neuron_per_vox_count")
	if properties.has("unit_id"):
		properties["group_id"] = properties["unit_id"]
		properties.erase("unit_id")


## FEAGI names "Misc", "Cartesian Plane" and "Pose Estimation" as signage, but refuses every change that says so.
static func signage_for_feagi(signage: String) -> String:
	return signage if signage.begins_with("Percentage") or signage == "Boolean" else "Not Applicable"


## FEAGI accepts more neurons than it has room for, and then stops answering.
func has_room(more_neurons: int) -> bool:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	if more_neurons <= 0 or cache.neuron_count_max <= 0 or maxi(cache.neuron_count_current, 0) + more_neurons <= cache.neuron_count_max:
		return true
	BV.NOTIF.add_notification("Too large: FEAGI has room for %s more neurons." % MappingRuleMath.format_count_with_commas(maxi(cache.neuron_count_max - cache.neuron_count_current, 0)), NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return false


## A new size makes the connections grow along with the neurons. FEAGI does not keep to its own limit here and fills the memory of the PC.
func has_room_for_synapses(areas: Array, properties: Dictionary) -> bool:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var room := cache.synapse_count_max - maxi(cache.synapse_count_current, 0)
	if cache.synapse_count_max <= 0 or synapses_added(areas, properties) <= maxi(room, 0):
		return true
	BV.NOTIF.add_notification("Too large: with its connections it needs more synapses than FEAGI has room for.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return false


## About how many more synapses [param areas] have after a change of their size or density.
static func synapses_added(areas: Array, properties: Dictionary) -> int:
	var added := 0.0
	for area: AbstractCorticalArea in areas:
		var now := float(area.dimensions_3D.x) * area.dimensions_3D.y * area.dimensions_3D.z * area.cortical_neuron_per_vox_count
		if now > 0.0:
			added += (area.incoming_synapse_count + area.outgoing_synapse_count) * _neurons_added([area], properties) / now
	return int(added)


static func _neurons_added(areas: Array, properties: Dictionary) -> int:
	var added := 0
	for area: AbstractCorticalArea in areas:
		var size: Vector3i = area.dimensions_3D
		if properties.get("cortical_dimensions") is Array:
			size = FEAGIUtils.array_to_vector3i(properties["cortical_dimensions"])
		added += size.x * size.y * size.z * int(properties.get("cortical_neuron_per_vox_count", area.cortical_neuron_per_vox_count))
		added -= area.dimensions_3D.x * area.dimensions_3D.y * area.dimensions_3D.z * area.cortical_neuron_per_vox_count
	return added


## Attempts to update the property of a cortical area. Ensure your properties dict is properly formatted for FEAGI!
## When [param refresh_cache_from_server] is false, the caller applies the sent values locally and refetches once the gesture ends.
func update_cortical_area(editing_ID: StringName, properties: Dictionary, refresh_cache_from_server: bool = true) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !editing_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to clone cortical area %s that is not found in cache!!" % editing_ID)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	
	var edited := [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[editing_ID]]
	if not has_room(_neurons_added(edited, properties)) or not has_room_for_synapses(edited, properties):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	_use_feagis_names(properties)
	# Define Request
	properties["cortical_id"] = editing_ID  # ensure
	
	# Double-check network components right before use (race condition protection)
	var network_check = _check_network_components_ready()
	if network_check != null:
		return network_check
	
	# Log what we're sending (suppressed)
	
	var records: Dictionary = await _read_area_records([editing_ID])
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_genome_corticalArea, properties)
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	
	if FEAGI_response_data.has_errored:
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		push_error("FEAGI Requests: Unable to update cortical area of ID %s! Error: %s - %s" % [editing_ID, error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: ❌ PUT request failed for %s - Error code: %s, Description: %s" % [editing_ID, error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: ❌ Raw response body: %s" % raw_response)
		print("🔴 FEAGI REQUEST: ❌ Request data sent: %s" % properties)
		var one_area: Array[AbstractCorticalArea] = [FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[editing_ID]]
		var refusal: Dictionary = MemoryForgetting.resize_refusal(raw_response)
		if refusal.is_empty() or properties.has("forget_memories"):
			return FEAGI_response_data
		if not await _await_forgetting_resize_confirmation(one_area, properties, refusal):
			return FeagiRequestOutput.requirement_fail("USER_CANCELLED_RESIZE")
		properties["forget_memories"] = true
		return await update_cortical_area(editing_ID, properties, refresh_cache_from_server)
	
	# Re-fetch the cortical area from FEAGI to ensure cache is synchronized with backend
	var response_dict: Dictionary = FEAGI_response_data.decode_response_as_dict()
	var updated_id: StringName = response_dict.get("cortical_id", editing_ID)
	var previous_id: StringName = response_dict.get("previous_cortical_id", editing_ID)
	if updated_id != previous_id:
		FeagiCore.feagi_local_cache.FEAGI_remap_cortical_id(previous_id, updated_id)
	_report_area_settings(updated_id, records.get(String(editing_ID), {}), properties)
	if refresh_cache_from_server:
		await get_cortical_area(updated_id)
	await _refresh_after_forgetting(response_dict)
	return FEAGI_response_data


func update_cortical_areas(editing_areas: Array[AbstractCorticalArea], properties: Dictionary) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")

	# Log what we're sending
	var cortical_ids = AbstractCorticalArea.cortical_area_array_to_ID_array(editing_areas)
	
	if not has_room(_neurons_added(editing_areas, properties)) or not has_room_for_synapses(editing_areas, properties):
		return FeagiRequestOutput.requirement_fail("NO_ROOM")
	_use_feagis_names(properties)
	# Define Request
	properties["cortical_id_list"] = cortical_ids
	var records: Dictionary = await _read_area_records(cortical_ids)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_multi_corticalArea, properties)
	
	
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	
	if FEAGI_response_data.has_errored:
		var error_details = FEAGI_response_data.decode_response_as_generic_error_code()
		var raw_response = FEAGI_response_data.decode_response_as_string()
		print("🔴 FEAGI REQUEST: API Error - Code: %s, Description: %s" % [error_details[0], error_details[1]])
		print("🔴 FEAGI REQUEST: Raw response: %s" % raw_response)
		var refusal: Dictionary = MemoryForgetting.resize_refusal(raw_response)
		if not refusal.is_empty() and not properties.has("forget_memories"):
			if not await _await_forgetting_resize_confirmation(editing_areas, properties, refusal):
				return FeagiRequestOutput.requirement_fail("USER_CANCELLED_RESIZE")
			properties["forget_memories"] = true
			return await update_cortical_areas(editing_areas, properties)
	
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to update %d cortical area!" % len(editing_areas))
		return FEAGI_response_data
	
	var sent_settings: Array = properties.keys().filter(func(key: Variant) -> bool: return String(key) != "cortical_id_list")
	FeagiCore.requests.changes.begin("%s of %d areas" % [GenomeChangeLog.name_for_settings(sent_settings), cortical_ids.size()] if cortical_ids.size() > 1 else "")
	for id in cortical_ids:
		_report_area_settings(id, records.get(String(id), {}), properties)
	FeagiCore.requests.changes.end()
	# Re-fetch all updated cortical areas from FEAGI to ensure cache is synchronized with backend
	await get_cortical_areas(editing_areas)
	await _refresh_after_forgetting(FEAGI_response_data.decode_response_as_dict())
	return FEAGI_response_data


## Asks before a resize that makes memory areas forget. [param refusal] is FEAGI's list of them.
func _await_forgetting_resize_confirmation(resizing: Array[AbstractCorticalArea], properties: Dictionary, refusal: Dictionary) -> bool:
	var cache = FeagiCore.feagi_local_cache.cortical_areas
	var listed: Array = refusal.get("memory_areas", [])
	var twin_names: Array = []
	var twins: Array = []
	var forgetting: Array = []
	for entry in listed:
		forgetting.append(cache.try_to_get_cortical_area_by_ID(StringName(str(entry.get("cortical_id", "")))))
		if entry.get("twin") != null:
			var twin: AbstractCorticalArea = cache.try_to_get_cortical_area_by_ID(StringName(str(entry["twin"])))
			if twin != null and not twin in twins:
				twins.append(twin)
				twin_names.append(String(twin.friendly_name))
	var rows: Array = []
	for i in listed.size():
		var memory: AbstractCorticalArea = forgetting[i]
		var direct: bool = bool(listed[i].get("learned_directly", false))
		var learned_from: String = ""
		if memory != null:
			for source in memory.afferent_mappings.keys():
				if source in resizing if direct else (source != memory and (source in forgetting or source in twins)):
					learned_from = String(source.friendly_name)
					break
		if learned_from.is_empty() and direct and resizing.size() == 1:
			learned_from = String(resizing[0].friendly_name)
		rows.append({
			"name": String(memory.friendly_name) if memory != null else "(area not loaded)",
			"memories": int(listed[i].get("memories", 0)),
			"learned_from": learned_from,
		})
	var to: Array = properties.get("cortical_dimensions", [])
	var resized: Array = []
	for area in resizing:
		resized.append({"name": String(area.friendly_name), "from": area.dimensions_3D, "to": Vector3i(int(to[0]), int(to[1]), int(to[2])) if to.size() == 3 else area.dimensions_3D})

	var state := {"done": false, "accepted": false}
	var b_cancel: ConfigurablePopupButtonDefinition = ConfigurablePopupDefinition.create_action_button(
		func() -> void: state["done"] = true, MemoryForgetting.CANCEL_BUTTON)
	var b_forget: ConfigurablePopupButtonDefinition = ConfigurablePopupDefinition.create_action_button(
		func() -> void:
			state["accepted"] = true
			state["done"] = true,
		MemoryForgetting.CONFIRM_BUTTON)
	var definition := ConfigurablePopupDefinition.new(
		MemoryForgetting.TITLE, StringName(MemoryForgetting.resize_message(resized, rows, twin_names, int(refusal.get("not_listed", 0)))), [b_cancel, b_forget], Vector2i(520, 0))
	var popup_window: WindowConfigurablePopup = BV.WM.spawn_popup(definition)
	popup_window.call_deferred("focus_button_with_text", MemoryForgetting.CANCEL_BUTTON)
	# Closing the window any other way is a Cancel.
	while not state["done"] and is_instance_valid(popup_window):
		await Engine.get_main_loop().process_frame
	return state["accepted"]


## Re-reads what a resize or another Temporal Depth changed besides the edited areas.
func _refresh_after_forgetting(reply: Dictionary) -> void:
	for twin_id in reply.get("resized_twins", []):
		await get_cortical_area(StringName(str(twin_id)))
	var forgot: Array[StringName] = []
	for entry in reply.get("forgotten_memories", []):
		forgot.append(StringName(str(entry.get("cortical_id", ""))))
	if forgot.is_empty():
		return
	FeagiCore.feagi_local_cache.note_memory_neurons_cleared(forgot)
	var inspector: WindowMemoryInspector = BV.WM.loaded_windows.get(WindowMemoryInspector.WINDOW_NAME, null) as WindowMemoryInspector
	if inspector != null:
		inspector.reload_if_showing(forgot)


## Attempts to delete a cortical area
func delete_cortical_area(deleting_area: AbstractCorticalArea) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	if !deleting_area.cortical_ID in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		push_error("FEAGI Requests: Unable to delete cortical area %s that is not found in cache!" % deleting_area.cortical_ID)
		return FeagiRequestOutput.requirement_fail("ID_NOT_FOUND")
	
	# Define Request
	var dict_to_send: Dictionary = {"cortical_id": deleting_area.cortical_ID}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_GE_corticalArea, dict_to_send)

	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete cortical area of ID %s!" % deleting_area.cortical_ID)
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	FeagiCore.feagi_local_cache.expect_gone([deleting_area])
	FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(deleting_area)
	await synchronize_cache_after_cortical_delete()
	return FEAGI_response_data


func mass_delete_cortical_areas(deleting_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var ID_list: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(deleting_areas)
	# The core expects {"cortical_ids": [..]} as the DELETE body.
	var area_list_strings: Array[String] = []
	for id in ID_list:
		area_list_strings.append(String(id))
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_DELETE_call(FeagiCore.network.http_API.address_list.DELETE_corticalArea_multi_corticalArea, {"cortical_ids": area_list_strings})

	FEAGI_request.http_timeout = APIRequestWorkerDefinition.CIRCUIT_TIMEOUT_SECONDS
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to delete %d cortical areass!" % len(deleting_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	FeagiCore.feagi_local_cache.expect_gone(deleting_areas)
	for deleting in deleting_areas:
		FeagiCore.feagi_local_cache.FEAGI_delete_all_mappings_involving_area_and_area(deleting)
	await synchronize_cache_after_cortical_delete()
	return FEAGI_response_data


## Same FEAGI pull used after mapping-created memory twins: geometry then mappings.
func synchronize_cache_after_cortical_delete() -> void:
	var cortical_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_cortical_areas_from_feagi()
	if cortical_refresh == null or cortical_refresh.has_errored or not cortical_refresh.success:
		push_warning("FEAGI REQUEST: Delete succeeded, but BV could not synchronize cortical areas from FEAGI.")
	var mappings_refresh: FeagiRequestOutput = await FeagiCore.feagi_local_cache.refresh_mappings_from_feagi()
	if mappings_refresh == null or mappings_refresh.has_errored or not mappings_refresh.success:
		push_warning("FEAGI REQUEST: Delete succeeded, but BV could not synchronize cortical mappings from FEAGI.")


# Send Request to reset cortical areas
func mass_reset_cortical_areas(cortical_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var ID_list: Array[StringName] = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas)
	# JSON must serialize plain strings; StringName arrays can serialize incorrectly for some runtimes.
	var area_list_strings: Array[String] = []
	for id in ID_list:
		area_list_strings.append(String(id))
	var dict_to_send: Dictionary = {
		"area_list": area_list_strings
	}
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_reset, dict_to_send)

	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to reset %d cortical areass!" % len(cortical_areas))
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	return FEAGI_response_data


func set_cortical_areas_that_are_invisible(cortical_areas: Array[AbstractCorticalArea]) -> FeagiRequestOutput:
	# Requirement checking
	if !FeagiCore.can_interact_with_feagi():
		push_error("FEAGI Requests: Not ready for requests!")
		return FeagiRequestOutput.requirement_fail("NOT_READY")
	
	# Define Request
	var array_of_IDs = AbstractCorticalArea.cortical_area_array_to_ID_array(cortical_areas)
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_PUT_call(FeagiCore.network.http_API.address_list.PUT_corticalArea_suppressCorticalVisibility, array_of_IDs)
	# Send request and await results
	var FEAGI_response_data: FeagiRequestOutput = await _call_feagi(FEAGI_request)
	if _return_if_HTTP_failed_and_automatically_handle(FEAGI_response_data):
		push_error("FEAGI Requests: Unable to set visibility for cortical areas!")
		return FEAGI_response_data
	var response: Dictionary = FEAGI_response_data.decode_response_as_dict()
	FeagiCore.feagi_local_cache.cortical_areas.FEAGI_set_invisible_cortical_areas(cortical_areas)
	return FEAGI_response_data


## Settings FEAGI reads under another name than it takes them.
const _RECORD_NAMES: Dictionary = {
	"cortical_visibility": "visible",
	"cortical_neuron_per_vox_count": "neurons_per_voxel",
	"coordinate_2d": "coordinates_2d",
}

## What a setting is while FEAGI's record leaves it out.
const _UNSET_VALUES: Dictionary = {
	"visualization_voxel_granularity": [1, 1, 1],
	"modulators": [],
}

## FEAGI knows this one as group_id, and that can be undone.
const _PERMANENT_SETTINGS: Array[String] = ["unit_id"]


## {area id: FEAGI's record}. Empty while nobody listens.
func _read_area_records(ids: Array) -> Dictionary:
	if not FeagiCore.requests.changes.active:
		return {}
	var asks := APIRequestWorkerDefinition.define_single_POST_call(
		FeagiCore.network.http_API.address_list.POST_corticalArea_multi_corticalAreaProperties, {"cortical_id_list": ids})
	asks.only_reads = true # without the old values the change could not be undone
	var output: FeagiRequestOutput = await _call_feagi(asks)
	return output.decode_response_as_dict() if output.success else {}


func _report_area_settings(id: StringName, record: Dictionary, sent: Dictionary) -> void:
	if not FeagiCore.requests.changes.active:
		return
	var after: Dictionary = {}
	for key in sent:
		if String(key) not in ["cortical_id", "cortical_id_list", "forget_memories"]: # the last one is a consent, not a setting
			after[String(key)] = sent[key]
	var known: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(id)
	FeagiCore.requests.changes.report_values(GenomeChangeLog.AREA, id, String(record.get("cortical_name", known.friendly_name if known != null else id)), settings_before(record, after), after)


## What [param record] says about the settings in [param after]. A setting it does not know is left out.
static func settings_before(record: Dictionary, after: Dictionary) -> Dictionary:
	var before: Dictionary = {}
	if record.is_empty():
		return before
	var nested: Variant = record.get("properties", {})
	var places: Array = [record, nested if nested is Dictionary else {}]
	for key in after:
		if key in _PERMANENT_SETTINGS:
			continue
		if key == "new_cortical_id":
			before[key] = record.get("cortical_id")
			continue
		for place: Dictionary in places:
			for record_name in [key, _RECORD_NAMES.get(key, key)]:
				if not before.has(key) and place.get(record_name) != null:
					before[key] = place[record_name]
		if before.has(key):
			continue
		if key == "rate_modulated_leak" and after[key] is Dictionary:
			before[key] = (after[key] as Dictionary).merged({"enabled": false}, true)
		elif _UNSET_VALUES.has(key):
			before[key] = _UNSET_VALUES[key]
	return before


## FEAGI lists the areas of a brain without saying which are replay twins of which memory. Only the memory area itself says so.
func learn_memory_twins() -> void:
	var memories: Array[AbstractCorticalArea] = []
	memories.assign(FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values().filter(func(area: AbstractCorticalArea) -> bool: return area is MemoryCorticalArea))
	if memories.is_empty() or not FeagiCore.can_interact_with_feagi():
		return
	var answer: FeagiRequestOutput = await get_cortical_areas(memories, false)
	if not answer.success:
		return
	var told: Dictionary = answer.decode_response_as_dict()
	for memory in memories:
		if is_instance_valid(memory) and told.has(String(memory.cortical_ID)):
			memory.take_memory_twins(_flatten_cortical_area_response_dict(told[String(memory.cortical_ID)]).get("memory_twin_areas"))


## After opening a genome FEAGI's area list says 0, 0 for every place in the 2D view. The saved places are in the properties.
func learn_2d_places(areas: Array) -> void:
	var unplaced: Array[AbstractCorticalArea] = []
	unplaced.assign(areas.filter(func(area: AbstractCorticalArea) -> bool: return area.coordinates_2D == Vector2i.ZERO))
	if unplaced.is_empty() or not FeagiCore.can_interact_with_feagi():
		return
	var answer: FeagiRequestOutput = await get_cortical_areas(unplaced, false)
	if not answer.success:
		return
	var told: Dictionary = answer.decode_response_as_dict()
	for area in unplaced:
		if not is_instance_valid(area) or area.coordinates_2D != Vector2i.ZERO or not told.has(String(area.cortical_ID)):
			continue
		var details: Dictionary = _flatten_cortical_area_response_dict(told[String(area.cortical_ID)])
		var place: Variant = details.get("coordinate_2d", details.get("2d_coordinate")) # the first is there once it was moved
		if place is Array and place.size() == 2 and place[0] != null and place[1] != null:
			area.FEAGI_change_coordinates_2D(Vector2i(int(place[0]), int(place[1])))
