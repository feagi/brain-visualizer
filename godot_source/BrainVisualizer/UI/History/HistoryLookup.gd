extends RefCounted
class_name HistoryLookup
## What undo and redo look up before they change the genome again.


## Null when the area is gone.
static func cortical_area(cortical_id: StringName) -> AbstractCorticalArea:
	return FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id) as AbstractCorticalArea


## Null when the circuit is gone.
static func brain_region(region_id: StringName) -> BrainRegion:
	return FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(region_id) as BrainRegion


static func accepted(result: FeagiRequestOutput) -> bool:
	return result != null and not result.has_errored and result.success and not result.failed_requirement
