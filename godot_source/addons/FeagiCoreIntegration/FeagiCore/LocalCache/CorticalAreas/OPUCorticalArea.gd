extends IOCorticalArea
class_name OPUCorticalArea
## Cortical area for processing outputs

static func create_from_template(ID: StringName, template: CorticalTemplate, new_device_count: int, visiblity: bool = true) -> OPUCorticalArea:
	return OPUCorticalArea.new(ID, template.cortical_name, template.calculate_IOPU_dimension(new_device_count), visiblity)

func _get_group() -> AbstractCorticalArea.CORTICAL_AREA_TYPE:
	return AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU

func _side() -> String:
	return "output"

func _capability_keys() -> Dictionary:
	return FeagiCore.feagi_local_cache.OPU_cortical_ID_to_capability_key
