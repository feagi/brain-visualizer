@abstract
extends RefCounted
class_name MappingRuleSet
## The rules of one connection and what can be asked about them.

var mappings: Array[SingleMappingDefinition]:
	get: return _mappings
var number_mappings: int:
	get: return len(_mappings)

var _mappings: Array[SingleMappingDefinition]


func is_empty() -> bool:
	return _mappings.is_empty()


func is_any_mapping_plastic() -> bool:
	return _mappings.any(func(mapping: SingleMappingDefinition) -> bool: return mapping.is_plastic)


## If a rule is the associative memory morphology (a directed, learned link).
func is_any_mapping_associative_memory() -> bool:
	return _mappings.any(_is_associative)


func is_any_PSP_multiplier_positive() -> bool:
	return _mappings.any(func(mapping: SingleMappingDefinition) -> bool: return mapping.post_synaptic_current_multiplier > 0.0)


func is_any_PSP_multiplier_negative() -> bool:
	return _mappings.any(func(mapping: SingleMappingDefinition) -> bool: return mapping.post_synaptic_current_multiplier < 0.0)


func is_PSP_multiplers_mixed_sign() -> bool:
	return is_any_PSP_multiplier_negative() and is_any_PSP_multiplier_positive()


## If every rule uses episodic_memory or episodic_scan. Empty sets are not episodic.
func is_every_mapping_episodic() -> bool:
	return not is_empty() and _mappings.all(func(mapping: SingleMappingDefinition) -> bool: return mapping.is_episodic_mapping())


## If every rule is episodic or the associative memory morphology (drawn yellow).
func is_every_mapping_memory_kind() -> bool:
	return not is_empty() and _mappings.all(func(mapping: SingleMappingDefinition) -> bool:
		return mapping.is_episodic_mapping() or _is_associative(mapping))


func get_PSP_signal_type() -> MappingsCache.SIGNAL_TYPE:
	if is_PSP_multiplers_mixed_sign():
		return MappingsCache.SIGNAL_TYPE.MIXED
	return MappingsCache.SIGNAL_TYPE.INHIBITORY if is_any_PSP_multiplier_negative() else MappingsCache.SIGNAL_TYPE.EXCITATORY


static func _is_associative(mapping: SingleMappingDefinition) -> bool:
	return mapping.morphology_used != null and mapping.morphology_used.name == &"associative_memory"
