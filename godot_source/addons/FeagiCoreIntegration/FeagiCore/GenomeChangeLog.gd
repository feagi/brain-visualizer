extends RefCounted
class_name GenomeChangeLog
## Collects what every accepted edit changed, with the values from before it, so that it can be taken back.
## [FEAGIRequests] reports here. This class knows nothing about windows or undo: whoever keeps a history listens to [signal edited].
##
## A part is {kind, id, before, after}. No "before" means the edit created it, no "after" means the edit deleted it.

## One finished edit. [param label] is a noun phrase, such as "resize of Vision".
signal edited(label: String, parts: Array[Dictionary])
## FEAGI gave cortical areas new ids. [param ids]: old id -> new id.
signal area_ids_changed(ids: Dictionary)

const AREA: StringName = &"area" ## before / after: {setting: value}
const AREA_CREATED: StringName = &"area created"
const BURST_RATE: StringName = &"burst rate" ## before / after: seconds between bursts
const CIRCUIT: StringName = &"circuit" ## before / after: {field: value}
const CIRCUIT_CREATED: StringName = &"circuit created"
const CIRCUIT_ADDED: StringName = &"circuit added" ## With members that BV cannot make again. Undo deletes it, redo is not offered
const CLASSIFIER: StringName = &"classifier" ## before / after: {field: value}
const CLASSIFIER_CREATED: StringName = &"classifier created" ## before / after: {name, coordinates_3d, parent_region_id}, or null
const MAPPING: StringName = &"mapping" ## id: source, destination: id, before / after: the list of rules
const MEMBERSHIP: StringName = &"membership" ## before / after: {area or circuit id: id of the circuit it is in}
const MODULATOR: StringName = &"modulator" ## before / after: the definition
const MODULATOR_CREATED: StringName = &"modulator created" ## before / after: a [ModulatorSnapshot], or null
const MODULATOR_NAME: StringName = &"modulator name"
const PERMANENT: StringName = &"permanent" ## Cannot be taken back.
const RULE: StringName = &"rule" ## before / after: {type, parameters}, or null
const RULE_NAME: StringName = &"rule name"

## Off while nobody can use the reports, so that no edit pays for reading its old values.
var active: bool = false:
	get: return active and _paused == 0

## Set by whoever keeps the history: func(kind, id) -> bool. Takes the newest step out of it when that did nothing but create
## [param id], so that something made and dropped again leaves no trace. False when it is not the newest step.
var forget_creation: Callable = Callable()

var _paused: int = 0


## Until [method resume], for changes that belong to a step which is reported as a whole. May overlap.
func pause() -> void:
	_paused += 1


func resume() -> void:
	_paused = maxi(_paused - 1, 0)


var _open_groups: Array[WeakRef] = [] ## Who opened each. Null for [FEAGIRequests] itself, which always gets to its end.
var _group_label: String = ""
var _group_parts: Array[Dictionary] = []


## Everything reported until the matching [method end] is one edit. Groups may contain groups; the outer label counts.
## A window passes itself as [param opener]: closing it while it waits for FEAGI means it never gets to its [method end].
func begin(label: String = "", opener: Object = null) -> void:
	close_abandoned()
	if _open_groups.is_empty():
		_group_label = label
		_group_parts = []
	_open_groups.append(weakref(opener) if opener != null else null)


## Names the step that is being recorded, when only later it is known what it holds.
func name_step(label: String) -> void:
	if not _open_groups.is_empty():
		_group_label = label


func end(opener: Object = null) -> void:
	for i in range(_open_groups.size() - 1, -1, -1):
		var group: WeakRef = _open_groups[i]
		if (group == null and opener == null) or (group != null and opener != null and group.get_ref() == opener):
			_open_groups.remove_at(i)
			break
	_emit_when_closed()


## True while an edit is not complete, so that it is no step yet.
func is_open() -> bool:
	close_abandoned()
	return not _open_groups.is_empty()


## Ends the groups of windows that are gone.
func close_abandoned() -> void:
	if _open_groups.is_empty():
		return
	_open_groups = _open_groups.filter(func(group: WeakRef) -> bool: return group == null or group.get_ref() != null)
	_emit_when_closed()


func _emit_when_closed() -> void:
	if not _open_groups.is_empty() or _group_parts.is_empty():
		return
	var parts := _group_parts
	_group_parts = []
	edited.emit(_group_label, parts)


func report(label: String, part: Dictionary) -> void:
	if not active:
		return
	close_abandoned()
	if not _open_groups.is_empty():
		if _group_label == "":
			_group_label = label
		_group_parts.append(part)
		return
	var parts: Array[Dictionary] = [part]
	edited.emit(label, parts)


func report_permanent(label: String) -> void:
	report(label, {"kind": PERMANENT, "id": &"", "before": null, "after": null})


## Reports the fields of [param subject] that got another value. A field whose old value is unknown makes the edit permanent.
func report_values(kind: StringName, id: StringName, subject: String, before: Dictionary, after: Dictionary) -> void:
	if not active:
		return
	# First settings of an area made in the same edit: undo deletes the area, and redo brings it back with them.
	if kind == AREA and _group_parts.any(func(part: Dictionary) -> bool: return part["kind"] == AREA_CREATED and StringName(part["id"]) == id):
		return
	var old_values: Dictionary = {}
	var new_values: Dictionary = {}
	for key in after:
		if not before.has(key):
			report_permanent("%s of %s" % [name_for_settings(after.keys()), subject])
			return
		var old_value: Variant = whole_numbers(before[key])
		var new_value: Variant = whole_numbers(after[key])
		if same_value(old_value, new_value):
			continue
		old_values[key] = old_value
		new_values[key] = new_value
	if not new_values.is_empty():
		report("%s of %s" % [name_for_settings(new_values.keys()), subject], {"kind": kind, "id": id, "before": old_values, "after": new_values})


## JSON has one kind of number, so FEAGI's 5 is read as 5.0 and would be sent back as "5.0". FEAGI skips that for a setting
## that counts something. Returns a copy with every whole number as an int; FEAGI accepts those for decimal settings too.
static func whole_numbers(value: Variant) -> Variant:
	if value is float and value == floorf(value) and absf(value) < 9.0e15:
		return int(value)
	if value is Array:
		return (value as Array).map(whole_numbers)
	if value is Dictionary:
		var copy: Dictionary = {}
		for key in value:
			copy[key] = whole_numbers(value[key])
		return copy
	if value is StringName:
		return String(value)
	return value


## FEAGI keeps some settings with less precision than they were sent with, so nearly equal numbers count as equal.
static func same_value(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return is_equal_approx(a, b)
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not same_value(a[i], b[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		return a.size() == b.size() and a.keys().all(func(key: Variant) -> bool: return b.has(key) and same_value(a[key], b[key]))
	return typeof(a) == typeof(b) and a == b


## What a change of these settings is called: "move", "resize", "firing threshold change".
## As the properties panel calls them, where that differs from the key.
const SETTING_NAMES: Dictionary = {
	"neuron_fire_threshold": "firing threshold", "neuron_firing_threshold_limit": "firing threshold limit",
	"neuron_fire_threshold_increment": "firing threshold increment", "neuron_leak_coefficient": "leak constant",
	"neuron_degeneracy_coefficient": "degeneracy constant", "neuron_mp_charge_accumulation": "MP accumulation",
	"neuron_psp_uniform_distribution": "PSP uniformity", "neuron_mp_driven_psp": "MP driven PSP",
	"neuron_post_synaptic_potential": "post-synaptic potential", "neuron_post_synaptic_potential_max": "PSP max",
	"cortical_neuron_per_vox_count": "voxel neuron density", "neuron_init_lifespan": "initial neuron lifespan",
	"neuron_longterm_mem_threshold": "longterm memory threshold", "memory_neuron_cap": "max neurons",
	"mp_delta_quantization": "delta quantization", "mp_ratio_quantization": "ratio quantization",
	"unit_id": "unit index", "group_id": "unit index", "dev_count": "device count",
}


static func name_for_settings(keys: Array) -> String:
	var names: Array[String] = []
	for key in keys:
		var text := String(key)
		var setting := ""
		if text == "coordinates_3d":
			setting = "move"
		elif text.begins_with("cortical_dimensions"):
			setting = "resize"
		elif text.begins_with("designated_"):
			setting = "port change"
		elif text in ["cortical_name", "title", "name"]:
			setting = "rename"
		elif SETTING_NAMES.has(text):
			setting = SETTING_NAMES[text] + " change"
		else:
			setting = text.trim_prefix("neuron_").trim_prefix("cortical_").replace("_", " ") + " change"
		if setting not in names:
			names.append(setting)
	return names[0] if names.size() == 1 else "settings change"
