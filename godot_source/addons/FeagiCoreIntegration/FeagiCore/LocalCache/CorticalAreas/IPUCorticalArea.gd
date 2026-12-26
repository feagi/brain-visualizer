extends IOCorticalArea
class_name IPUCorticalArea
## Cortical area for processing inputs

static func create_from_template(ID: StringName, template: CorticalTemplate, new_device_count: int, visiblity: bool = true) -> IPUCorticalArea:
	return IPUCorticalArea.new(ID, template.cortical_name, template.calculate_IOPU_dimension(new_device_count), visiblity)

func _get_group() -> AbstractCorticalArea.CORTICAL_AREA_TYPE:
	return AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU

func _side() -> String:
	return "input"

func _capability_keys() -> Dictionary:
	return FeagiCore.feagi_local_cache.IPU_cortical_ID_to_capability_key
