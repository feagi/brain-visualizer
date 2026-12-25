extends GenomeEdit
class_name GenomeChangeEdit
## An edit as [GenomeChangeLog] reported it: parts with the values before and after.

## Changes of the same setting this close together are one gesture.
const SAME_GESTURE_MSEC: int = 700

var parts: Array[Dictionary] = []

var _last_msec: int = Time.get_ticks_msec()


func _init(edit_label: String = "", edit_parts: Array[Dictionary] = []) -> void:
	label = edit_label
	parts = edit_parts


func is_empty() -> bool:
	return parts.is_empty()


func can_undo() -> bool:
	return parts.all(func(part: Dictionary) -> bool: return part["kind"] != GenomeChangeLog.PERMANENT)


func can_redo() -> bool:
	return parts.all(func(part: Dictionary) -> bool: return part["kind"] != GenomeChangeLog.CIRCUIT_ADDED)


func merge(newer: GenomeEdit) -> bool:
	var other := newer as GenomeChangeEdit
	if other == null or other._last_msec - _last_msec > SAME_GESTURE_MSEC or parts.size() != other.parts.size():
		return false
	for i in parts.size():
		if parts[i]["kind"] != GenomeChangeLog.AREA or other.parts[i]["kind"] != GenomeChangeLog.AREA:
			return false
		if parts[i]["id"] != other.parts[i]["id"] or parts[i]["after"].keys() != other.parts[i]["after"].keys():
			return false
	for i in parts.size():
		parts[i]["after"] = other.parts[i]["after"]
	_last_msec = other._last_msec
	return true


func remap_areas(ids: Dictionary) -> void:
	for part in parts:
		if part["kind"] == GenomeChangeLog.RULE or part["kind"] == GenomeChangeLog.RULE_NAME:
			continue
		for field in ["id", "destination"]:
			if part.has(field):
				part[field] = StringName(remapped(part[field], ids))
		for field in ["before", "after"]:
			var values: Variant = part[field]
			var coded_id: Variant = values.get("new_cortical_id") if values is Dictionary else null
			part[field] = remapped(values, ids)
			if coded_id != null: # the id this very edit asks FEAGI for, not a reference to an area
				part[field]["new_cortical_id"] = coded_id
		if part.has("twins"):
			part["twins"] = remapped(part["twins"], ids)
		if part.get("snapshot") != null:
			(part["snapshot"] as GenomeEdit).remap_areas(ids)
