extends GenomeDropDown
class_name RegionDropDown
## The circuits.

signal user_selected_region(region_ref: BrainRegion)


func _follow_cache() -> void:
	var regions: BrainRegionsCache = FeagiCore.feagi_local_cache.brain_regions
	_list(regions.available_brain_regions.values(), false)
	regions.region_added.connect(_add)
	regions.region_about_to_be_removed.connect(_remove)


## Null when none is chosen.
func get_selected_region() -> BrainRegion:
	return _selected_item() as BrainRegion


func set_selected_region(region: BrainRegion) -> void:
	_select_item(region)


func _name_of(region: Variant) -> String:
	return (region as BrainRegion).shown_name


func _id_of(region: Variant) -> StringName:
	return (region as BrainRegion).region_ID


func _user_picked(region: Variant) -> void:
	user_selected_region.emit(region)
