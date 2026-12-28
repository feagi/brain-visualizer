extends AbstractCorticalArea
class_name IOCorticalArea
## What input and output areas share: devices, size per device, and the names and ranges their robot gives them.
## [IPUCorticalArea] and [OPUCorticalArea] only say which side they are.

signal cortical_device_count_updated(new_count: int, this_cortical_area: AbstractCorticalArea)
signal cortical_dimensions_per_device_updated(new_dims: Vector3i, this_cortical_area: AbstractCorticalArea)


var device_count: int:
	get: return _device_count

var cortical_dimensions_per_device: Vector3i:
	get: return _cortical_dimensions_per_device

var has_controller_ID: bool:
	get: return _genome_ID in _capability_keys()

var controller_ID: StringName:
	get: return _capability_keys().get(_genome_ID, &"")

func _init(ID: StringName, cortical_name: StringName, cortical_dimensions: Vector3i, visiblity: bool = true):
	var parent_region: BrainRegion = null
	if !FeagiCore.feagi_local_cache.brain_regions.is_root_available():
		push_error("FEAGI CORE CACHE: Unable to define root region for %s as the root region isnt loaded!" % ID)
	else:
		parent_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	super(ID, cortical_name, cortical_dimensions, parent_region, visiblity) 

## Updates all cortical details in here from a dict from FEAGI
func FEAGI_apply_detail_dictionary(data: Dictionary) -> void:
	if data == {}:
		return
	super(data)

	var nested_props: Dictionary = data["properties"] if ("properties" in data.keys() and data["properties"] is Dictionary) else {}
	# FEAGI sends null where it has no device count
	if data.get("dev_count") != null:
		FEAGI_set_device_count(int(data["dev_count"]))
	elif nested_props.get("dev_count") != null:
		FEAGI_set_device_count(int(nested_props["dev_count"]))
	
	var total: Vector3i = FEAGIUtils.to_vector3i(data.get("cortical_dimensions", dimensions_3D), "cortical_dimensions")
	var per: Vector3i
	var per_device_raw: Variant = null
	if "cortical_dimensions_per_device" in data.keys():
		per_device_raw = data["cortical_dimensions_per_device"]
	elif nested_props.has("cortical_dimensions_per_device"):
		per_device_raw = nested_props["cortical_dimensions_per_device"]
	if per_device_raw != null:
		per = FEAGIUtils.to_vector3i(per_device_raw, "cortical_dimensions_per_device")
		if total.x > 0 and total.y > 0 and total.z > 0 and _device_count > 0:
			var dx: int = maxi(1, per.x)
			var dy: int = maxi(1, per.y)
			var dz: int = maxi(1, per.z)
			var x_matches: bool = (dx * _device_count) == total.x
			var yz_match: bool = (dy == total.y and dz == total.z)
			if not (x_matches and yz_match):
				per = _infer_per_device_from_total(total)
	elif total.x > 0 and total.y > 0 and total.z > 0 and _device_count > 0:
		per = _infer_per_device_from_total(total)
	else:
		per = _cortical_dimensions_per_device
	FEAGI_set_cortical_dimensions_per_device(per)
	# If API omitted or sent stale 1x1x1 per-device while total volume is larger, infer from total.
	if _device_count > 0 and total.x > 0 and total.y > 0 and total.z > 0:
		if per == Vector3i(1, 1, 1) and total != Vector3i(1, 1, 1):
			var inferred: Vector3i = _infer_per_device_from_total(total)
			if inferred != Vector3i(1, 1, 1):
				FEAGI_set_cortical_dimensions_per_device(inferred)

	neuron_firing_parameters.FEAGI_apply_detail_dictionary(data)
	return

## Infer per-device dimensions from total with device_count scaling on X only.
func _infer_per_device_from_total(total: Vector3i) -> Vector3i:
	var px: int = (total.x / _device_count) if _device_count > 0 and total.x % _device_count == 0 else total.x
	var py: int = total.y
	var pz: int = total.z
	return Vector3i(maxi(1, px), maxi(1, py), maxi(1, pz))

func FEAGI_set_device_count(new_count: int) -> void:
	_device_count = new_count
	cortical_device_count_updated.emit(new_count, self)

func FEAGI_set_cortical_dimensions_per_device(new_dimensions: Vector3i) -> void:
	_cortical_dimensions_per_device = new_dimensions
	cortical_dimensions_per_device_updated.emit(new_dimensions, self)

## "input" or "output": where an agent lists its devices for this side.
func _side() -> String:
	return ""

## Area ID -> the key agents use for it.
func _capability_keys() -> Dictionary:
	return {}

func _matches_unit_index(configurator_capability: Dictionary) -> bool:
	if unit_id < 0:
		return true
	var unit_indices: Variant = configurator_capability.get(_side() + "_unit_indices")
	if unit_indices is not Dictionary:
		return true
	if !unit_indices.has(str(controller_ID)):
		return true
	return int(unit_indices[str(controller_ID)]) == unit_id

## Given an array of configurator capability dictionaries (recieved from agent properties), get all custom names of this cortical area
func get_custom_names(configurator_capabilities: Array[Dictionary], feagi_index: int) -> Array[StringName]:
	if !has_controller_ID:
		return []
	var output: Array[StringName] = []
	for configurator_capability in configurator_capabilities:
		if configurator_capability.get(_side()) is not Dictionary: # some agents send true or false
			continue
		if !_matches_unit_index(configurator_capability):
			continue
		var by_area: Dictionary = configurator_capability[_side()]
		if !by_area.has(str(controller_ID)):
			continue
		var devices: Dictionary = by_area[controller_ID]
		for device: Dictionary in devices.values():
			if !device.has("feagi_index"):
				continue
			if str(device["feagi_index"]).to_int() != feagi_index:
				continue
			var display_name: String = FEAGIUtils.resolve_agent_display_name(
				configurator_capability.get("agent_name", ""),
				configurator_capability.get("agent_ID", "")
			)
			var limb_desc: String = str(device.get("display_name", device.get("custom_name", ""))).strip_edges()
			if limb_desc.is_empty():
				continue
			output.append((display_name + ": " + limb_desc))
	return output

## Returns device properties (max_value, min_value, max_power, resolution, image_resolution) for the device at feagi_index.
## Used for hover display to show joint range (e.g. 0-180 deg).
func get_device_properties(configurator_capabilities: Array[Dictionary], feagi_index: int) -> Dictionary:
	if !has_controller_ID:
		return {}
	for configurator_capability in configurator_capabilities:
		if configurator_capability.get(_side()) is not Dictionary:
			continue
		if !_matches_unit_index(configurator_capability):
			continue
		var by_area: Dictionary = configurator_capability[_side()]
		if !by_area.has(str(controller_ID)):
			continue
		var devices: Dictionary = by_area[controller_ID]
		for device in devices.values():
			if !(device is Dictionary):
				continue
			var dev: Dictionary = device
			if !dev.has("feagi_index") or str(dev["feagi_index"]).to_int() != feagi_index:
				continue
			var out: Dictionary = {}
			for key: String in ["max_value", "min_value", "max_power", "resolution", "image_resolution"]:
				if dev.has(key):
					out[key] = dev[key]
			return out
	return {}

#OVERRIDDEN
func _user_can_edit_dimensions_directly() -> bool:
	return true

func _has_neuron_firing_parameters() -> bool:
	return true

var _device_count: int = 0
var _cortical_dimensions_per_device: Vector3i = Vector3i(1,1,1)


#region Neuron Firing Parameters

# Holds all Neuron Firing Parameters
var neuron_firing_parameters: CorticalPropertyNeuronFiringParameters = CorticalPropertyNeuronFiringParameters.new(self)
#endregion
