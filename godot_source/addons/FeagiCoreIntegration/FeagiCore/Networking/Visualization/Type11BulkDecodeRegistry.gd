extends RefCounted
class_name Type11BulkDecodeRegistry
## Cortical IDs whose Type 11 data must be decoded into arrays as well as drawn. Set by their owners (firing recorder,
## live inspector) with [method set_source_ids]. IDs are stored lowercase; the Rust filter compares case-insensitively.

const SOURCE_RECORDER: StringName = &"recorder"
const SOURCE_LIVE_INSPECTOR: StringName = &"live_inspector"

var _source_ids: Dictionary = {} # StringName source -> {lowercase cortical id: true}
var _merged: PackedStringArray = []


## Replace the IDs registered under [param source]. An empty list removes the source.
func set_source_ids(source: StringName, cortical_ids: Array) -> void:
	var ids: Dictionary = {}
	for cortical_id in cortical_ids:
		var clean := String(cortical_id).strip_edges().to_lower()
		if not clean.is_empty():
			ids[clean] = true
	if ids.is_empty():
		_source_ids.erase(source)
	else:
		_source_ids[source] = ids
	var merged: Dictionary = {}
	for source_ids in _source_ids.values():
		merged.merge(source_ids)
	_merged = PackedStringArray(merged.keys())


func clear_source(source: StringName) -> void:
	set_source_ids(source, [])


func source_has(source: StringName, cortical_id: String) -> bool:
	var ids: Dictionary = _source_ids.get(source, {})
	return ids.has(cortical_id.to_lower())


## Every cortical ID that needs decoded arrays this packet. Empty means skip the decode.
func get_ids() -> PackedStringArray:
	return _merged
