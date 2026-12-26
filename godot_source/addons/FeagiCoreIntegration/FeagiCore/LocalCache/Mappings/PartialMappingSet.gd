extends RefCounted
class_name PartialMappingSet
## When a region is imported from an old genome, external connections are severed. This object stores the memory state of that connection and can serve as a template to make new established mappings.
## Since it is a hint, it cannot be edited, only consumed / destroyed

signal mappings_about_to_be_deleted(self_ref: PartialMappingSet)

var mappings: Array[SingleMappingDefinition]:
	get: return _mappings

var is_region_input: bool:
	get: return _is_region_input

var internal_target_cortical_area: AbstractCorticalArea:
	get: return _internal_target_cortical_area

var region: BrainRegion:
	get: return _region

var custom_label: StringName:
	get: return _custom_label

var number_mappings: int:
	get: return len(_mappings)

var _mappings:  Array[SingleMappingDefinition]
var _is_region_input: bool
var _internal_target_cortical_area: AbstractCorticalArea
var _region: BrainRegion
var _custom_label: StringName
var _connection_chain: ConnectionChain

## Counts hints skipped because their cortical area is not in the cache (reset by the caller that wants to know).
static var skipped_missing_area_count: int = 0

func _init(is_input_of_region: bool, mappings_suggested: Array[SingleMappingDefinition], internal_target: AbstractCorticalArea, brain_region: BrainRegion, label: StringName) -> void:
	_is_region_input = is_input_of_region
	_mappings = mappings_suggested
	_internal_target_cortical_area = internal_target
	_region = brain_region
	_custom_label = label
	_connection_chain = ConnectionChain.from_partial_mapping_set(self)

static func from_FEAGI_JSON_array(hints: Array, is_input: bool, brain_region: BrainRegion) -> Array[PartialMappingSet]:
	var mappings_collection: Dictionary = {} # Key'd by internal ID -> target ID -> Array[SingleMappingDefinition]
	var label_collection: Dictionary = {} # Key'd by internal ID -> target ID -> String
	#NOTE: Even though we wont use src and dst cortical IDs in final, we are doing this to group like mappings together!
	#TODO #WARNING labels dont make sense from feagis structure! Reach out to team about this! 
	var internal_key: StringName
	var external_key: StringName
	if is_input:
		internal_key = "dst_cortical_area_id"
		external_key = "src_cortical_area_id"
	else:
		internal_key = "src_cortical_area_id"
		external_key = "dst_cortical_area_id"
	
	# Handle both complex dictionary format and simple string array format
	if hints.size() > 0 and hints[0] is String:
		# Simple format: just cortical area IDs
		var output: Array[PartialMappingSet] = []
		# Suppressed spam log during clone
		for cortical_area_id in hints:
			var area = FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(cortical_area_id)
			if area == null:
				push_warning("CORE: Skipping partial mapping for missing cortical area %s" % cortical_area_id)
				skipped_missing_area_count += 1
				continue
			# Create a simple partial mapping set with no actual mapping data
			# This allows I/O detection to work (log suppressed during clone)
			output.append(PartialMappingSet.new(is_input, [], area, brain_region, ""))
		return output
	
	# Complex format: dictionary with mapping details
	for hint in hints:
		var mapping: SingleMappingDefinition = SingleMappingDefinition.from_FEAGI_JSON(hint)
		if mapping == null: # its rule is not in this brain
			continue
		if !hint[internal_key] in mappings_collection:
			mappings_collection[hint[internal_key]] = {}
		if !hint[external_key] in mappings_collection[hint[internal_key]]:
			var mapping_array: Array[SingleMappingDefinition] = [mapping]
			mappings_collection[hint[internal_key]][hint[external_key]] = mapping_array
		else:
			mappings_collection[hint[internal_key]][hint[external_key]].append(mapping)
	
	var output: Array[PartialMappingSet] = []
	for internal_ID in mappings_collection:
		for external_ID in mappings_collection[internal_ID]:
			var internal: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.try_to_get_cortical_area_by_ID(internal_ID)
			if internal == null:
				push_error("CORE: Unable to find internal cortical ID of %s to generate PartialMappingSet!" % [internal_ID])
				skipped_missing_area_count += 1
				continue
			output.append(PartialMappingSet.new(is_input, mappings_collection[internal_ID][external_ID], internal, brain_region, ""))#TODO Label fix
	
	return output

func FEAGI_deleted_mapping_set() -> void:
	mappings_about_to_be_deleted.emit(self)
	let_go_of_chain()

## The chain and its links hold each other, so without this they stay in memory after the hint is replaced.
func let_go_of_chain() -> void:
	_connection_chain.FEAGI_prepare_to_delete()

## Returns true if any other internal mappings are plastic
func is_any_mapping_plastic() -> bool:
	for mapping: SingleMappingDefinition in _mappings:
		if mapping.is_plastic:
			return true
	return false

## True when any mapping's rule is the associative memory morphology (a directed, learned link).
func is_any_mapping_associative_memory() -> bool:
	for mapping: SingleMappingDefinition in _mappings:
		if mapping.morphology_used != null and mapping.morphology_used.name == &"associative_memory":
			return true
	return false

## Returns true if any mapping's PSP multiplier is positive
func is_any_PSP_multiplier_positive() -> bool:
	for mapping: SingleMappingDefinition in _mappings:
		if mapping.post_synaptic_current_multiplier > 0.0:
			return true
	return false
 
## Returns true if any mapping's PSP multiplier is negative
func is_any_PSP_multiplier_negative() -> bool:
	for mapping: SingleMappingDefinition in _mappings:
		if mapping.post_synaptic_current_multiplier < 0.0:
			return true
	return false

## True when every rule uses episodic_memory or episodic_scan. Empty sets are not episodic.
func is_every_mapping_episodic() -> bool:
	if _mappings.is_empty():
		return false
	for mapping: SingleMappingDefinition in _mappings:
		if not mapping.is_episodic_mapping():
			return false
	return true

## True when every mapping's rule is episodic or the associative memory morphology (drawn yellow).
func is_every_mapping_memory_kind() -> bool:
	if _mappings.is_empty():
		return false
	for mapping: SingleMappingDefinition in _mappings:
		var associative: bool = mapping.morphology_used != null and mapping.morphology_used.name == &"associative_memory"
		if not mapping.is_episodic_mapping() and not associative:
			return false
	return true

func get_PSP_signal_type() -> MappingsCache.SIGNAL_TYPE:
	if is_any_PSP_multiplier_negative():
		if is_any_PSP_multiplier_positive():
			return MappingsCache.SIGNAL_TYPE.MIXED
		else:
			return MappingsCache.SIGNAL_TYPE.INHIBITORY
	return MappingsCache.SIGNAL_TYPE.EXCITATORY
