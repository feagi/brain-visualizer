extends RefCounted
## What FEAGI says when a resize would make memory areas forget, and the question put to the user about it.

const RESIZE_REFUSAL: String = "ResizeForgetsMemories"
const TITLE: StringName = &"Resize and forget memories"
const CONFIRM_BUTTON: String = "Resize and forget"
const CANCEL_BUTTON: String = "Cancel"


## The refusal in a reply, or an empty Dictionary if the reply is another one. A list too long for
## FEAGI to send in full counts as another one: the user must see every area that forgets.
static func resize_refusal(reply: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(reply.strip_edges()) if reply.strip_edges().begins_with("{") else null
	if not parsed is Dictionary or not (parsed as Dictionary).get(RESIZE_REFUSAL) is Dictionary:
		return {}
	var refusal: Dictionary = parsed[RESIZE_REFUSAL]
	if int(refusal.get("not_listed", 0)) > 0:
		return {}
	return refusal


## [param resized]: {"name", "from": Vector3i, "to": Vector3i} per area being resized.
## [param memory_areas]: {"name", "memories", "learned_from"} per memory area, "learned_from" empty if unknown.
## [param twin_names]: the twins that get the new size too.
static func resize_message(resized: Array, memory_areas: Array, twin_names: Array) -> String:
	var lines: PackedStringArray = []
	for area in resized:
		lines.append("Resize %s from %s to %s?" % [area["name"], _size(area["from"]), _size(area["to"])])
	lines.append("")
	lines.append("These memory areas will forget their memories:")
	for memory in memory_areas:
		var count: int = int(memory["memories"])
		var line: String = "    %s   (%d %s)" % [memory["name"], count, "memory" if count == 1 else "memories"]
		if not str(memory["learned_from"]).is_empty():
			line += ", learned from %s" % memory["learned_from"]
		lines.append(line)
	for twin_name in twin_names:
		lines.append("%s gets the same size." % twin_name)
	return "\n".join(lines)


static func _size(size: Vector3i) -> String:
	return "%d x %d x %d" % [size.x, size.y, size.z]
