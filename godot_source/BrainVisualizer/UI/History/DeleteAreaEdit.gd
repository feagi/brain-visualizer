extends GenomeEdit
class_name DeleteAreaEdit
## One cortical-area delete. Each entry keeps the FEAGI property record and the mappings
## that pointed at the area. Undo creates a new id and rewrites those mappings onto it.

## The settings an undo restores. What else a record holds is read only, or is given when the area is made, and is
## not sent: FEAGI refuses a value it cannot set.
const _SETTINGS: Array[String] = [
	"neurons_per_voxel",
	"neuron_fire_threshold",
	"neuron_fire_threshold_increment",
	"firing_threshold_increment_x",
	"firing_threshold_increment_y",
	"firing_threshold_increment_z",
	"neuron_firing_threshold_limit",
	"neuron_refractory_period",
	"neuron_leak_coefficient",
	"neuron_leak_variability",
	"neuron_constant_leak",
	"rate_modulated_leak",
	"neuron_consecutive_fire_count",
	"neuron_snooze_period",
	"neuron_mp_charge_accumulation",
	"neuron_excitability",
	"neuron_post_synaptic_potential",
	"neuron_post_synaptic_potential_max",
	"neuron_degeneracy_coefficient",
	"neuron_psp_uniform_distribution",
	"neuron_mp_driven_psp",
	"neuron_init_lifespan",
	"neuron_lifespan_growth_rate",
	"neuron_longterm_mem_threshold",
	"temporal_depth",
	"memory_neuron_cap",
	"ltm_eviction",
	"sensory_hold_last_frame",
	"modulators",
	"visible",
]

## Settings of an older FEAGI that a newer one does not have. Sent only where the area made again holds another
## value, which cannot happen where FEAGI has no such setting.
const _OLDER_SETTINGS: Array[String] = [
	"burst_engine_active",
	"capture_max_bursts",
	"mp_change_mode",
	"mp_delta_quantization",
	"mp_learning_enabled",
	"mp_ratio_quantization",
	"neuron_plasticity_constant",
	"replay_trigger",
	"spike_train",
	"synapse_attractivity",
	"visualization_voxel_granularity",
]

## Cause of a refusal when a record from an older FEAGI lacks what a unit is made from.
const CAUSE_CHANNEL_DETAILS_MISSING: StringName = &"channel_details_missing"

var _areas: Array[Dictionary] = []
var modulators_gone: PackedStringArray = [] ## Left out of the last undo, because they no longer exist.
var _twins: Array = [] ## Replay twins that go with these areas. See [method DeleteAreaApplier.twins_between].
## Ids of areas a later delete removed for good. Mappings to or from them are not written back.
var _gone: Dictionary = {}
## Set when the records can never give a create request, so trying the undo again cannot help.
var never_restorable: bool = false


func _init() -> void:
	label = "deletion"


func is_empty() -> bool:
	return _areas.is_empty()


func area_count() -> int:
	return _areas.size()


func add_area(snapshot: Dictionary) -> void:
	_areas.append(snapshot)
	label = "deletion of %s" % str((snapshot.get("properties", {}) as Dictionary).get("cortical_name", "an area")) if _areas.size() == 1 else "deletion of %d areas" % _areas.size()


func snapshot_at(index: int) -> Dictionary:
	return _areas[index]


func original_id_at(index: int) -> String:
	return String(_areas[index]["original_id"])


func restored_id_at(index: int) -> String:
	return String(_areas[index].get("restored_id", ""))


func set_restored_id(index: int, restored_id: String) -> void:
	_areas[index]["restored_id"] = restored_id


func clear_restored_ids() -> void:
	for snapshot in _areas:
		snapshot["restored_id"] = ""


func remap_areas(ids: Dictionary) -> void:
	for snapshot in _areas:
		for field in ["original_id", "restored_id", "properties", "incoming"]:
			if snapshot.has(field):
				snapshot[field] = remapped(snapshot[field], ids)
	_twins = remapped(_twins, ids)


func add_twin(twin: Dictionary) -> void:
	if not _twins.any(func(known: Dictionary) -> bool: return known["twin"] == twin["twin"]):
		_twins.append(twin)


## A twin whose memory or upstream area can never come back is left out.
func twins() -> Array:
	return remapped(_twins.filter(func(twin: Dictionary) -> bool:
		return not _gone.has(String(twin["memory"])) and not _gone.has(String(twin["upstream"]))), id_map())


## Original id to the id FEAGI issued on undo. Unrestored areas map to themselves.
func id_map() -> Dictionary:
	var mapped: Dictionary = {}
	for snapshot in _areas:
		var original := String(snapshot["original_id"])
		var restored := String(snapshot.get("restored_id", ""))
		mapped[original] = restored if restored != "" else original
	return mapped


func original_ids() -> Dictionary:
	var ids: Dictionary = {}
	for snapshot in _areas:
		ids[String(snapshot["original_id"])] = true
	return ids


func forget_areas(ids: Dictionary) -> void:
	_gone.merge(ids)


static func can_recreate(cortical_group: String) -> bool:
	var group := cortical_group.to_upper()
	return group == "CUSTOM" or group == "MEMORY" or group == "IPU" or group == "OPU"


static func outgoing_map(properties: Dictionary) -> Dictionary:
	var raw: Variant = {}
	var bag: Variant = properties.get("properties", {})
	if bag is Dictionary and (bag as Dictionary).has("cortical_mapping_dst"):
		raw = (bag as Dictionary)["cortical_mapping_dst"]
	elif properties.has("cortical_mapping_dst"):
		raw = properties["cortical_mapping_dst"]
	if not (raw is Dictionary):
		return {}
	var outgoing: Dictionary = {}
	for destination_id in (raw as Dictionary).keys():
		outgoing[String(destination_id)] = _rules_array((raw as Dictionary)[destination_id])
	return outgoing


## The settings to send after create. `created` is the record of the area made again, needed for the older settings.
static func update_payload(properties: Dictionary, created: Dictionary = {}) -> Dictionary:
	var payload: Dictionary = {}
	for key in _SETTINGS:
		var setting := find_property(properties, key)
		if bool(setting.get("ok", false)):
			payload[key] = setting["value"]
	for key in _OLDER_SETTINGS:
		var older := find_property(properties, key)
		var held := find_property(created, key)
		if bool(older.get("ok", false)) and bool(held.get("ok", false)) and held["value"] != older["value"]:
			payload[key] = older["value"]
	_add_unit_area_fields(properties, payload)
	return payload


static func has_older_settings(properties: Dictionary) -> bool:
	for key in _OLDER_SETTINGS:
		if bool(find_property(properties, key).get("ok", false)):
			return true
	return false


static func find_property(properties: Dictionary, key: String) -> Dictionary:
	if properties.has(key):
		return {"ok": true, "value": properties[key]}
	var bag: Variant = properties.get("properties", {})
	if bag is Dictionary and (bag as Dictionary).has(key):
		return {"ok": true, "value": (bag as Dictionary)[key]}
	return {"ok": false}


## Not yet restored sensor and motor snapshots by unit. FEAGI makes the areas of a unit with one request.
func pending_units() -> Dictionary:
	var units: Dictionary = {}
	for index in _areas.size():
		if restored_id_at(index) != "":
			continue
		var properties: Dictionary = _areas[index]["properties"]
		var group := String(properties.get("cortical_group", "")).to_upper()
		if group != "IPU" and group != "OPU":
			continue
		var key := "%s|%s|%d" % [group, String(properties.get("cortical_subtype", "")), int(_areas[index]["unit_id"])]
		if not units.has(key):
			units[key] = []
		units[key].append(index)
	return units


## The one create request for the areas of a unit being undone, or why none can succeed.
## FEAGI creates every missing area of the unit and resizes any existing one that differs from the request,
## so the sizes of the areas that stayed (survivors, their FEAGI records) go with it.
## template is the unit's entry from genome/cortical_template.
static func plan_unit(snapshots: Array, survivors: Array, template: Dictionary) -> Dictionary:
	if snapshots.is_empty():
		return _refused("no areas to restore")
	var unit_id := int(snapshots[0]["unit_id"])
	if unit_id < 0:
		return _never_possible("the unit index is missing")
	var subunits: Variant = template.get("subunits", {})
	if not (subunits is Dictionary) or (subunits as Dictionary).is_empty():
		return _refused("the unit's template is not known")

	var sizes: Dictionary = {}
	var numbers: Dictionary = {}
	var taken: Dictionary = {}
	var channels := 0
	for record in survivors:
		var subunit := _whole(record, "subunit_id")
		var size := _size_per_device(record)
		if subunit < 0 or size.is_empty():
			return _lacks_channel_details("an area that stayed has no sub-unit or size per device", record)
		var count := _whole(record, "dev_count")
		if count >= 0:
			if channels > 0 and count != channels:
				return _refused("the areas that stayed differ in channel count, so one would be resized")
			channels = count
		taken[str(subunit)] = true
		sizes[str(subunit)] = size
		_merge_coding_numbers(record, subunits as Dictionary, numbers)

	var wanted: Dictionary = {}
	var neurons_per_voxel := -1
	var first_channels := -1
	for snapshot in snapshots:
		var record: Dictionary = snapshot["properties"]
		var subunit := _whole(record, "subunit_id")
		var size := _size_per_device(record)
		var count := _whole(record, "dev_count")
		if count < 0:
			count = _whole(record, "device_count")
		neurons_per_voxel = _whole(record, "neurons_per_voxel")
		if subunit < 0 or size.is_empty() or count < 1 or neurons_per_voxel < 1:
			return _lacks_channel_details("a deleted area has no sub-unit, size per device, channel count or neurons per voxel", record)
		if taken.has(str(subunit)):
			return _refused("sub-unit %d exists again" % subunit)
		wanted[subunit] = true
		sizes[str(subunit)] = size
		if first_channels < 0:
			first_channels = count
		_merge_coding_numbers(record, subunits as Dictionary, numbers)

	if not _complete_coding_numbers(subunits as Dictionary, numbers):
		return _never_possible("the coding number of the unit is not in the area records")
	return {
		"ok": true,
		"unit_id": unit_id,
		"device_count": channels if channels > 0 else first_channels,
		"neurons_per_voxel": neurons_per_voxel,
		"data_types": numbers,
		"sizes": sizes,
		"wanted": wanted,
	}


## Picks each restored area out of the create reply by its sub-unit. extra holds areas FEAGI made
## that were not part of this delete.
static func match_created(created: Array, wanted_by_subunit: Dictionary) -> Dictionary:
	var ids: Dictionary = {}
	var extra: Array[String] = []
	for area in created:
		if not (area is Dictionary):
			continue
		var cortical_id := String((area as Dictionary).get("cortical_id", ""))
		var subunit := _whole(area, "subunit_id")
		if cortical_id == "":
			continue
		if wanted_by_subunit.has(subunit):
			ids[wanted_by_subunit[subunit]] = cortical_id
		else:
			extra.append(cortical_id)
	return {"ids": ids, "extra": extra, "complete": ids.size() == wanted_by_subunit.size()}


static func _refused(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


static func _never_possible(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "never": true}


## No retry can complete the record, and "area" names whose it is.
static func _lacks_channel_details(reason: String, record: Dictionary) -> Dictionary:
	var refusal := _never_possible(reason)
	refusal["cause"] = CAUSE_CHANNEL_DETAILS_MISSING
	refusal["area"] = String(find_property(record, "cortical_name").get("value", ""))
	return refusal


static func _whole(record: Dictionary, key: String) -> int:
	var field := find_property(record, key)
	if not bool(field.get("ok", false)):
		return -1
	var value: Variant = field["value"]
	return int(value) if value is int or value is float else -1


static func _size_per_device(record: Dictionary) -> Array:
	var field := find_property(record, "cortical_dimensions_per_device")
	if not bool(field.get("ok", false)) or not (field["value"] is Array) or (field["value"] as Array).size() != 3:
		return []
	var size: Array = []
	for side in field["value"]:
		if not (side is int or side is float) or int(side) < 1:
			return []
		size.append(int(side))
	return size


## Each record holds the coding number of its own area. An older FEAGI's record names the coding instead.
static func _merge_coding_numbers(record: Dictionary, subunits: Dictionary, numbers: Dictionary) -> void:
	var subunit := _whole(record, "subunit_id")
	if subunit < 0:
		return
	var number := _whole(record, "data_type_config")
	if number < 0:
		number = _number_of_named_coding(record, subunits.get(str(subunit), {}))
	if number >= 0:
		numbers[str(subunit)] = number


## The one number the template gives for the coding behavior and type the record names, or -1 if the record
## does not name both or the template does not give exactly one.
static func _number_of_named_coding(record: Dictionary, subunit_template: Dictionary) -> int:
	var behavior: Variant = find_property(record, "coding_behavior").get("value")
	var positioning: Variant = find_property(record, "coding_type").get("value")
	if not (behavior is String) or not (positioning is String):
		return -1
	var numbers: Array[int] = []
	for entry in subunit_template.get("supported_data_types", []):
		if entry.get("frame_change_handling") == behavior and entry.get("percentage_positioning") == positioning:
			numbers.append(int(entry.get("config_value", -1)))
	return numbers[0] if numbers.size() == 1 else -1


## Adds the sub-units whose number follows from the template and the known ones. False if one stays open,
## as FEAGI would then refuse the request.
static func _complete_coding_numbers(subunits: Dictionary, numbers: Dictionary) -> bool:
	var known: Dictionary = {}
	for subunit in numbers.keys():
		var matched := false
		for entry in (subunits.get(subunit, {}) as Dictionary).get("supported_data_types", []):
			if int(entry.get("config_value", -1)) != int(numbers[subunit]):
				continue
			matched = true
			for part in ["frame_change_handling", "percentage_positioning"]:
				if entry.get(part) != null:
					known[part] = entry[part]
		if not matched:
			return false
	for subunit in subunits.keys():
		if numbers.has(str(subunit)):
			continue
		var fitting: Array = []
		for entry in (subunits[subunit] as Dictionary).get("supported_data_types", []):
			var fits := true
			for part in known.keys():
				if entry.get(part) != null and entry[part] != known[part]:
					fits = false
			if fits:
				fitting.append(int(entry.get("config_value", -1)))
		if fitting.size() != 1:
			return false
		numbers[str(subunit)] = fitting[0]
	return true


## A unit is created with one name, one position and one channel count, so each area gets its own back after.
static func _add_unit_area_fields(properties: Dictionary, payload: Dictionary) -> void:
	var group := String(properties.get("cortical_group", "")).to_upper()
	if group != "IPU" and group != "OPU":
		return
	for key in ["cortical_name", "dev_count"]:
		var field := find_property(properties, key)
		if bool(field.get("ok", false)) and field["value"] != null:
			payload[key] = field["value"]
	# A record read from JSON has decimals here, which FEAGI does not read as a position.
	var position: Dictionary = PositionEdit.parse_vector3i(find_property(properties, "coordinates_3d").get("value", null))
	if bool(position.get("ok", false)):
		var place: Vector3i = position["value"]
		payload["coordinates_3d"] = [place.x, place.y, place.z]


## Mapping PUTs for one undo. Edges between areas in this step are written once, from the source snapshot.
func mapping_writes() -> Array[Dictionary]:
	var originals: Dictionary = {}
	for snapshot in _areas:
		originals[String(snapshot["original_id"])] = true
	var deleted_twins: Dictionary = {}
	for twin in _twins:
		deleted_twins[String(twin["twin"])] = true
	var mapped := id_map()
	var incoming_writes: Array[Dictionary] = []
	var outgoing_writes: Array[Dictionary] = []
	for snapshot in _areas:
		var restored_self: String = mapped[String(snapshot["original_id"])]
		var incoming: Array = snapshot.get("incoming", [])
		for edge in incoming:
			if not (edge is Dictionary):
				continue
			var source_id := String((edge as Dictionary).get("source_id", ""))
			if originals.has(source_id) or deleted_twins.has(source_id):
				continue
			_append_mapping_write(incoming_writes, _mapped_id(source_id, mapped), restored_self, remap_value((edge as Dictionary).get("rules", []), mapped))
		var outgoing := outgoing_map(snapshot["properties"])
		var generated_twins := _generated_twin_ids(snapshot["properties"])
		for destination_id in outgoing.keys():
			if generated_twins.has(String(destination_id)) or deleted_twins.has(String(destination_id)):
				continue
			_append_mapping_write(outgoing_writes, restored_self, _mapped_id(String(destination_id), mapped), remap_value(outgoing[destination_id], mapped))
	# Inbound mappings are written first. A mapping into memory makes FEAGI create the replay twin.
	incoming_writes.append_array(outgoing_writes)
	var writes: Array[Dictionary] = []
	for write in incoming_writes:
		if not _gone.has(write["source_id"]) and not _gone.has(write["destination_id"]):
			writes.append(write)
	return writes


static func remap_value(value: Variant, id_map: Dictionary) -> Variant:
	if value is String or value is StringName:
		return _mapped_id(String(value), id_map)
	if value is Dictionary:
		var copied: Dictionary = {}
		for key in (value as Dictionary).keys():
			copied[key] = remap_value((value as Dictionary)[key], id_map)
		return copied
	if value is Array:
		var copied: Array = []
		for item in value:
			copied.append(remap_value(item, id_map))
		return copied
	return value


static func _mapped_id(cortical_id: String, id_map: Dictionary) -> String:
	if id_map.has(cortical_id):
		return String(id_map[cortical_id])
	return cortical_id


## Twin ids FEAGI recreates from the inbound episodic mapping. Those edges are not written back.
static func _generated_twin_ids(properties: Dictionary) -> Dictionary:
	var twins: Dictionary = {}
	var raw: Variant = properties.get("memory_twin_areas", {})
	var bag: Variant = properties.get("properties", {})
	if bag is Dictionary and (bag as Dictionary).has("memory_twin_areas"):
		raw = (bag as Dictionary)["memory_twin_areas"]
	if raw is Dictionary:
		for upstream_id in (raw as Dictionary).keys():
			twins[String((raw as Dictionary)[upstream_id])] = true
	return twins


## FEAGI creates the episodic memory-to-twin edge when an inbound memory mapping is restored.
## The twin from before the delete no longer exists, so that edge is not written back.
## Older genomes used memory_replay for the same edge.
static func _append_mapping_write(writes: Array[Dictionary], source_id: String, destination_id: String, rules: Variant) -> void:
	if not (rules is Array):
		return
	var kept: Array = []
	for rule in rules:
		if rule is Dictionary and String((rule as Dictionary).get("morphology_id", "")).to_lower() == "memory_replay":
			continue
		kept.append(rule)
	if kept.is_empty():
		return
	writes.append({
		"source_id": source_id,
		"destination_id": destination_id,
		"rules": kept,
	})


static func _rules_array(raw: Variant) -> Array:
	if raw is Array:
		return (raw as Array).duplicate(true)
	if raw is Dictionary:
		return [(raw as Dictionary).duplicate(true)]
	return []
