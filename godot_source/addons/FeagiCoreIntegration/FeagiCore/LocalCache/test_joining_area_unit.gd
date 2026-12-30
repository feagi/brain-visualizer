extends "res://tests/support/FakeFeagiTest.gd"
## An input area that appears while BV runs gets its unit from its record, as area geometry doesn't say it.

const AREA := &"aXN2aQkAAwA="
const NO_UNIT := &"aXN2aQkAAQA="
const HEALTH := {"brain_regions_hash": 1, "cortical_areas_hash": 1, "brain_geometry_hash": 1}
const RECORDS := "/v1/cortical_area/multi/cortical_area_properties"

var _reloads: int = 0


func _ready() -> void:
	if await boot():
		await _run()
	get_tree().quit(exit_code())


func _run() -> void:
	var cache := FeagiCore.feagi_local_cache
	cache.cortical_areas_reloaded.connect(func() -> void: _reloads += 1)
	feagi.regions = {"root": {"title": "Root", "parent_region_id": null, "coordinate_2d": [0, 0], "coordinate_3d": [0, 0, 0], "regions": [], "areas": [AREA]}}
	feagi.geometry = {AREA: {"cortical_name": "eye", "cortical_group": "IPU", "cortical_type": "sensory", "cortical_dimensions": [4, 4, 1], "coordinates_3d": [0, 0, 0]}}
	feagi.area_properties = {AREA: {"cortical_group": "IPU", "cortical_subtype": "isvi", "unit_id": 3, "subunit_id": 0}}

	feagi.failing["POST " + RECORDS] = 501
	await cache.refresh_cortical_areas_from_feagi()
	var area: AbstractCorticalArea = cache.cortical_areas.available_cortical_areas.get(AREA)
	check("the joining area is added", area != null)
	if area == null:
		return
	check("a failed read is asked once", feagi.bodies("POST", RECORDS).size() == 1 and area.unit_id < 0, feagi.bodies("POST", RECORDS).size())

	feagi.failing.clear()
	feagi.clear()
	_reloads = 0
	await _health_answer()
	check("the next health answer brings the unit", area.unit_id == 3 and area.subunit_id == 0, area.unit_id)
	check("and reports the areas as reloaded", _reloads == 1, _reloads)

	feagi.clear()
	await cache.refresh_cortical_areas_from_feagi()
	check("a known unit is not asked for again", feagi.bodies("POST", RECORDS).is_empty())

	feagi.regions["root"]["areas"].append(NO_UNIT)
	feagi.geometry[NO_UNIT] = feagi.geometry[AREA].merged({"cortical_name": "eye without unit"}, true)
	feagi.area_properties[NO_UNIT] = {"cortical_group": "IPU", "cortical_subtype": "isvi"}
	feagi.clear()
	await cache.refresh_cortical_areas_from_feagi()
	check("a record without a unit is read", feagi.bodies("POST", RECORDS).size() == 1, feagi.bodies("POST", RECORDS).size())
	feagi.clear()
	await _health_answer()
	check("and not asked for again by itself", feagi.bodies("POST", RECORDS).is_empty(), feagi.requests)


## A health answer with unchanged hashes, taken as in a running session
func _health_answer() -> void:
	var cache := FeagiCore.feagi_local_cache
	cache._genome_availability = true
	cache._brain_readiness = true
	cache._last_genome_change_time = 0
	FeagiCore.network.http_API._http_health = FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE
	cache._process_hash_change_detection(HEALTH)
	await settle()
