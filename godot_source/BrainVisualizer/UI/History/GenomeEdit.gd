extends RefCounted
class_name GenomeEdit
## One step of the undo history.


## A noun phrase: "Undid %s."
var label: String = ""


func is_empty() -> bool:
	return true


## False for a step that is in the history only so that undo does not silently skip over it.
func can_undo() -> bool:
	return true


## Takes in [param _newer] when both belong to one gesture, such as dragging a slider. True when it did.
func merge(_newer: GenomeEdit) -> bool:
	return false


## Areas got other ids. [param _ids]: old id -> new id.
func remap_areas(_ids: Dictionary) -> void:
	pass


## A copy of [param value] with every old id in it replaced, in keys and in values.
static func remapped(value: Variant, ids: Dictionary) -> Variant:
	if value is String or value is StringName:
		return ids.get(String(value), value)
	if value is Array:
		return (value as Array).map(func(item: Variant) -> Variant: return remapped(item, ids))
	if value is Dictionary:
		var copy: Dictionary = {}
		for key in value:
			copy[remapped(key, ids)] = remapped(value[key], ids)
		return copy
	return value


## False for what can be taken away but not made again.
func can_redo() -> bool:
	return true
