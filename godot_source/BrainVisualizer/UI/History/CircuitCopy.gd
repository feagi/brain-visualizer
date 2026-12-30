extends RefCounted
class_name CircuitCopy
## Finishes a circuit that FEAGI has just added as a copy or from a file: the connections to what is outside it, which
## FEAGI leaves out, and one undo step for all of it.


## The circuit that is new since [param known_circuits], or null. Circuits inside it are new too, but have a new parent.
static func new_circuit(known_circuits: Array) -> BrainRegion:
	for region: BrainRegion in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values():
		if region.region_ID not in known_circuits and not region.is_root_region() and region.current_parent_region != null \
				and region.current_parent_region.region_ID in known_circuits:
			return region
	return null


## {area of [param original]: its counterpart in [param copy]}. A copy keeps names, sizes and the places inside each circuit.
static func counterparts(original: BrainRegion, copy: BrainRegion) -> Dictionary:
	var pairs: Dictionary = {}
	var left: Array = copy.contained_cortical_areas.duplicate()
	for area in original.contained_cortical_areas:
		var same: Array = left.filter(func(other: AbstractCorticalArea) -> bool: return other.friendly_name == area.friendly_name and other.dimensions_3D == area.dimensions_3D)
		if same.is_empty():
			continue
		pairs[area] = same[0]
		left.erase(same[0])
	var circuits_left: Array = copy.contained_regions.duplicate()
	for circuit in original.contained_regions:
		var same: Array = circuits_left.filter(func(other: BrainRegion) -> bool: return other.friendly_name == circuit.friendly_name)
		if same.is_empty():
			continue
		pairs.merge(counterparts(circuit, same[0]))
		circuits_left.erase(same[0])
	return pairs


## [[source, destination, rules]] that the copy lacks: every connection that crosses the edge of the original, with the
## inner end replaced by its counterpart. And those inside that FEAGI leaves out, because their reward was deleted.
static func outside_connections(pairs: Dictionary) -> Array:
	var missing: Array = []
	for area: AbstractCorticalArea in pairs:
		var other: AbstractCorticalArea = pairs[area]
		if not area.recursive_mappings.is_empty() and other.recursive_mappings.is_empty():
			missing.append([other, other, area.recursive_mappings.values()[0].mappings])
		for target: AbstractCorticalArea in area.efferent_mappings:
			if target not in pairs and not other.efferent_mappings.has(target):
				missing.append([other, target, area.efferent_mappings[target].mappings])
			elif target in pairs and not other.efferent_mappings.has(pairs[target]) and area.efferent_mappings[target].mappings.any(
					func(rule: SingleMappingDefinition) -> bool: return rule.plasticity_mode == "rstdp"):
				missing.append([other, pairs[target], area.efferent_mappings[target].mappings])
		for source: AbstractCorticalArea in area.afferent_mappings:
			if source not in pairs and not other.afferent_mappings.has(source):
				missing.append([source, other, area.afferent_mappings[source].mappings])
	return missing


## FEAGI copies a memory twin as a plain area and then makes the real twin beside it. This deletes the plain ones, after
## their connections have gone to the real twin.
static func remove_double_twins(copy: BrainRegion) -> void:
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var doubles: Array[AbstractCorticalArea] = []
	var circuits: Array[BrainRegion] = [copy]
	circuits.append_array(copy.get_all_subregions_recursive())
	var areas: Array[AbstractCorticalArea] = []
	for circuit in circuits:
		areas.append_array(circuit.contained_cortical_areas)
	var memories: Array = cache.cortical_areas.available_cortical_areas.values().filter(func(area: AbstractCorticalArea) -> bool: return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)
	if memories.is_empty():
		return
	await FeagiCore.requests.areas.read_areas(memories) # says which twins are their own
	var plain: Array = areas.filter(func(area: AbstractCorticalArea) -> bool: return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM and cache.cortical_areas.find_memory_area_for_twin(area) == null)
	var told: Dictionary = await FeagiCore.requests.areas.read_areas(plain)
	for area: AbstractCorticalArea in plain:
		if not told.has(String(area.cortical_ID)):
			continue
		var upstream := StringName(str(told[String(area.cortical_ID)].get("properties", {}).get("memory_twin_of", "")))
		for memory: AbstractCorticalArea in memories:
			var twin: AbstractCorticalArea = cache.cortical_areas.available_cortical_areas.get(memory.memory_twin_of(upstream), null)
			if twin not in areas: # that of the original
				twin = null
			if twin == null and upstream != &"": # what it is the twin of was copied too, and has another id now
				var alike: Array = areas.filter(func(other: AbstractCorticalArea) -> bool: return other != area and other.friendly_name == area.friendly_name \
						and cache.cortical_areas.find_memory_area_for_twin(other) == memory)
				twin = alike[0] if not alike.is_empty() else null
			if twin == null or twin == area:
				continue
			for target: AbstractCorticalArea in area.efferent_mappings.keys():
				if not twin.efferent_mappings.has(target):
					var rules: Array[SingleMappingDefinition] = area.efferent_mappings[target].mappings
					await FeagiCore.requests.mappings.set_mappings_between_corticals(twin, target, rules)
			await FeagiCore.requests.areas.update_cortical_area(twin.cortical_ID, {"cortical_name": String(area.friendly_name),
				"coordinates_3d": [area.coordinates_3D.x, area.coordinates_3D.y, area.coordinates_3D.z],
				"cortical_dimensions": [area.dimensions_3D.x, area.dimensions_3D.y, area.dimensions_3D.z]}) # the plain one is where the original's twin was
			doubles.append(area)
			break
	for area in doubles:
		await FeagiCore.requests.areas.delete_cortical_area(area)


## [param step] turned round: what undoes a deletion makes the thing.
static func as_creation(step: GenomeChangeEdit, label: String) -> GenomeChangeEdit:
	var parts: Array[Dictionary] = []
	for part in step.parts:
		var turned := part.duplicate()
		turned["before"] = part["after"]
		turned["after"] = part["before"]
		parts.append(turned)
	parts.reverse()
	return GenomeChangeEdit.new(label, parts)


## The circuits inside [param original], each with its counterpart inside [param copy].
static func inner_counterparts(original: BrainRegion, copy: BrainRegion) -> Dictionary:
	var pairs: Dictionary = {}
	var left: Array = copy.contained_regions.duplicate()
	for circuit in original.contained_regions:
		var same: Array = left.filter(func(other: BrainRegion) -> bool: return other.friendly_name == circuit.friendly_name)
		if not same.is_empty():
			pairs[circuit] = same[0]
			pairs.merge(inner_counterparts(circuit, same[0]))
			left.erase(same[0])
	return pairs


## FEAGI also pushes an area aside when its spot is taken for a moment while it copies. A copy has the places of [param original].
static func take_places_of(original: BrainRegion, copy: BrainRegion) -> void:
	var moves: Dictionary = {}
	var pairs: Dictionary = counterparts(original, copy)
	for area: AbstractCorticalArea in pairs:
		if pairs[area].coordinates_3D != area.coordinates_3D:
			moves[pairs[area]] = area.coordinates_3D
	if not moves.is_empty():
		await FeagiCore.requests.areas.move_cortical_areas_3D(moves)
	var circuits: Dictionary = inner_counterparts(original, copy)
	for one: BrainRegion in circuits:
		var twin: BrainRegion = circuits[one]
		if twin.coordinates_3D != one.coordinates_3D:
			await FeagiCore.requests.circuits.edit_region_object(twin, twin.current_parent_region, twin.friendly_name, twin.description, twin.coordinates_2D, one.coordinates_3D)


## FEAGI adds the place of the new circuit to everything in it, but a place inside a circuit counts from the circuit.
static func take_off_origin(circuit: BrainRegion, origin: Vector3i) -> void:
	if origin == Vector3i.ZERO:
		return
	var moves: Dictionary = {}
	var circuits: Array[BrainRegion] = [circuit]
	circuits.append_array(circuit.get_all_subregions_recursive())
	for one in circuits:
		for area in one.contained_cortical_areas:
			moves[area] = area.coordinates_3D - origin
	if not moves.is_empty():
		await FeagiCore.requests.areas.move_cortical_areas_3D(moves)
	for one in circuits.slice(1):
		await FeagiCore.requests.circuits.edit_region_object(one, one.current_parent_region, one.friendly_name, one.description, one.coordinates_2D, one.coordinates_3D - origin)


## Returns how many connections could not be made. [param only_system]: only those with inputs, outputs and core areas.
static func connect_outside(original: BrainRegion, copy: BrainRegion, only_system: bool = false) -> int:
	return await connect_missing(counterparts(original, copy), only_system)


static func is_system(area: AbstractCorticalArea) -> bool:
	return area.cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.CORE]


static func connect_missing(pairs: Dictionary, only_system: bool = false) -> int:
	var refused := 0
	await FeagiCore.requests.areas.learn_memory_twins()
	var areas: CorticalAreasCache = FeagiCore.feagi_local_cache.cortical_areas
	var twins: Array = pairs.keys().filter(func(area: AbstractCorticalArea) -> bool: return areas.find_memory_area_for_twin(area) != null).map(func(area: AbstractCorticalArea) -> AbstractCorticalArea: return pairs[area])
	for connection in outside_connections(pairs):
		if only_system and connection[0] != connection[1] and not is_system(connection[0]) and not is_system(connection[1]):
			continue
		if areas.find_memory_area_for_twin(connection[1]) != null \
				or (connection[1] in twins and connection[0].cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY):
			continue # only its memory area leads to a twin, and FEAGI makes that connection
		var rules: Array[SingleMappingDefinition] = []
		rules.assign(connection[2])
		var made: FeagiRequestOutput = await FeagiCore.requests.mappings.set_mappings_between_corticals(connection[0], connection[1], rules, false) # the caller counts them
		if made.user_declined:
			continue # they chose not to have this one: not a failure to copy it
		if made.has_errored or made.failed_requirement or not made.success:
			refused += 1
	return refused
