extends RefCounted
class_name InterCorticalMappingSet
## A set of properties decribing the mapping connection between 2 cortical areas
## NOTE: This is essentially relegated to be created in the cache, not elsewhere

signal mappings_changed(self_mappings: InterCorticalMappingSet)
signal mappings_about_to_be_deleted(self_mappings: InterCorticalMappingSet)

var source_cortical_area: AbstractCorticalArea:
	get: return _src_cortical
var destination_cortical_area: AbstractCorticalArea:
	get: return _dst_cortical
var mappings: Array[SingleMappingDefinition]:
	get: return _mappings
var connection_chain: ConnectionChain:
	get: return _connection_chain
var number_mappings: int:
	get: return len(_mappings)
var max_number_mappings_supported: int:
	get: return _max_number_mappings_supported
var morphologies_restricted_to: Array[BaseMorphology]:
	get: return _morphologies_restricted_to
var is_limit_on_mapping_count: bool:
	get: return _max_number_mappings_supported != -1
var is_restriction_on_morphologies_used: bool:
	get: return len(_morphologies_restricted_to) != 0

var _src_cortical: AbstractCorticalArea
var _dst_cortical: AbstractCorticalArea
var _mappings: Array[SingleMappingDefinition]
var _max_number_mappings_supported: int = -1
var _morphologies_restricted_to: Array[BaseMorphology] = []
var _connection_chain: ConnectionChain

## Create Object
func _init(source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea, mappings_between_them: Array[SingleMappingDefinition]) -> void:
	_src_cortical = source_area
	_dst_cortical = destination_area
	_mappings = mappings_between_them
	#_max_number_mappings_supported = #TODO
	#_morphologies_restricted_to = 
	_connection_chain = ConnectionChain.from_established_FEAGI_mapping(self)
	if is_recursive():
		source_area.CACHE_mapping_set_register_a_recursive(self)
		mappings_about_to_be_deleted.connect(source_area.CACHE_mapping_set_deregister_a_rescursive)
		return
	destination_area.CACHE_mapping_set_register_an_afferent(self)
	source_area.CACHE_mapping_set_register_an_efferent(self)
	mappings_about_to_be_deleted.connect(destination_area.CACHE_mapping_set_deregister_an_afferent)
	mappings_about_to_be_deleted.connect(source_area.CACHE_mapping_set_deregister_an_efferent)

## Create object from FEAGI JSON data
static func from_FEAGI_JSON(mapping_properties_from_FEAGI: Array, source_area: AbstractCorticalArea, destination_area: AbstractCorticalArea) -> InterCorticalMappingSet:
	var new_mappings: Array[SingleMappingDefinition] = SingleMappingDefinition.from_FEAGI_JSON_array(mapping_properties_from_FEAGI)
	if new_mappings.is_empty() and not mapping_properties_from_FEAGI.is_empty():
		push_warning("InterCorticalMappingSet: All mappings skipped due to missing or invalid morphologies for %s -> %s" % [source_area.cortical_ID, destination_area.cortical_ID])
		return null
	return InterCorticalMappingSet.new(source_area, destination_area, new_mappings)

## True when the given rules are identical, field by field and in order, to the currently cached rules.
## Used by [MappingsCache] to avoid re-announcing a mapping whose rules did not change.
func is_same_rules_as(other_mappings: Array[SingleMappingDefinition]) -> bool:
	if len(other_mappings) != len(_mappings):
		return false
	for i in range(len(_mappings)):
		var a: SingleMappingDefinition = _mappings[i]
		var b: SingleMappingDefinition = other_mappings[i]
		if a == b:
			continue
		var morph_a: StringName = a.morphology_used.name if a.morphology_used != null else &""
		var morph_b: StringName = b.morphology_used.name if b.morphology_used != null else &""
		if morph_a != morph_b or (a.morphology_used == null) != (b.morphology_used == null):
			return false
		if a.scalar != b.scalar or a.is_plastic != b.is_plastic:
			return false
		if a.post_synaptic_current_multiplier != b.post_synaptic_current_multiplier or a.plasticity_constant != b.plasticity_constant:
			return false
		if a.LTP_multiplier != b.LTP_multiplier or a.LTD_multiplier != b.LTD_multiplier:
			return false
		if a.plasticity_window != b.plasticity_window or a.synaptic_delay_bursts != b.synaptic_delay_bursts:
			return false
		if a.plasticity_mode != b.plasticity_mode or a.eligibility_decay_bursts != b.eligibility_decay_bursts:
			return false
		if a.modulator_ids != b.modulator_ids or a.unshown_learning_settings != b.unshown_learning_settings:
			return false
	return true

## FEAGI responded with updated mappings
func FEAGI_updated_mappings_JSON(FEAGI_mappings_JSON: Array) -> void:
	var new_mappings: Array[SingleMappingDefinition] = SingleMappingDefinition.from_FEAGI_JSON_array(FEAGI_mappings_JSON)
	if new_mappings.is_empty() and not FEAGI_mappings_JSON.is_empty():
		push_warning("InterCorticalMappingSet: Skipping mapping update due to missing or invalid morphologies for %s -> %s" % [_src_cortical.cortical_ID, _dst_cortical.cortical_ID])
		return
	_mappings = new_mappings
	mappings_changed.emit(self)
	_connection_chain.FEAGI_updated_associated_mapping_set()

## FEAGI responded with updated mappings
func FEAGI_updated_mappings(new_mappings_between_areas: Array[SingleMappingDefinition]) -> void:
	_mappings = new_mappings_between_areas
	mappings_changed.emit(self)
	_connection_chain.FEAGI_updated_associated_mapping_set()

## FEAGI is stating this mapping is to be deleted, signal out the intent and then allow [MappingsCache] to free this object
func FEAGI_delete_this_mapping() -> void:
	mappings_about_to_be_deleted.emit(self)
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

func is_PSP_multiplers_mixed_sign() -> bool:
	return is_any_PSP_multiplier_negative() and is_any_PSP_multiplier_positive()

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

## Returns true if the connection maps a cortical area toward itself
func is_recursive() -> bool:
	return source_cortical_area.cortical_ID == destination_cortical_area.cortical_ID

## Returns true if there are no mappings (disconnected), about to be deleted
func is_empty() -> bool:
	return len(_mappings) == 0

## Known synaptic.reward modulator instances: instance id -> magnitude percent (negative = punishment).
## Filled by whoever lists modulators from FEAGI (the mapping editor does); the cache does not store modulators.
static var reward_modulator_magnitudes: Dictionary = {}

## Returns true if any rule in this mapping set subscribes a positive synaptic.reward modulator (R-STDP reward).
func has_any_reward_modulator() -> bool:
	return _has_reward_modulator_with_sign(false)

## Returns true if any rule in this mapping set subscribes a negative synaptic.reward modulator (punishment).
func has_any_punishment_modulator() -> bool:
	return _has_reward_modulator_with_sign(true)

func _has_reward_modulator_with_sign(negative: bool) -> bool:
	for mapping: SingleMappingDefinition in _mappings:
		for id in mapping.modulator_ids:
			if reward_modulator_magnitudes.has(id) and (float(reward_modulator_magnitudes[id]) < 0.0) == negative:
				return true
	return false


