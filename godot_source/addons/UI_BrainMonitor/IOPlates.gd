extends RefCounted
## Per-agent IO plate pairs on the root scene, plus one Unassigned pair.
## Pure data and wording: parses GET /v1/connectome/io_plates, builds the pair plan,
## and owns every approved string. Nothing here touches the scene tree.
##
## Contract (feagi-core, may be absent: callers treat an error or 404 as "feature absent"):
##   {"plates": [{"owner_agent_uuid", "label", "anchor": [x,y,z], "input_area_ids", "output_area_ids", "connected"}],
##    "unassigned": {"input_area_ids", "output_area_ids"}}

const KIND_AGENT: StringName = &"agent"
const KIND_UNASSIGNED: StringName = &"unassigned"
const UNASSIGNED_TITLE: String = "Unassigned"
const TAG_INPUT: String = "INPUT"
const TAG_OUTPUT: String = "OUTPUT"
const UNLOCK_BUTTON_TEXT: String = "Unlock"
const UNLOCK_TOOLTIP: String = "Move these IO areas to Unassigned and remove their wiring"
const CANCEL_BUTTON_TEXT: String = "Cancel"
## The contract gives the Unassigned pair no anchor. It sits at the fixed external-plate anchor,
## which the root scene does not otherwise use.
const UNASSIGNED_ANCHOR_FEAGI: Vector3i = Vector3i(-100, 50, 0)

## cortical id -> owner label for areas that sit on an agent plate. Read by the Delete tooltip.
static var _owner_label_by_area: Dictionary = {}


## `label`, or `Agent ` + the first 8 characters of the uuid when the label is null or empty.
static func display_label(owner_agent_uuid: String, label: Variant) -> String:
	if label is String and not (label as String).strip_edges().is_empty():
		return label as String
	return "Agent " + owner_agent_uuid.substr(0, 8)


## Parses a response body. Returns {"valid": false} for anything that is not the contract
## (including a null body from a 404). Otherwise {"valid": true, "pairs": [spec, ...]}:
## one spec per agent plate in response order, then exactly one Unassigned spec.
## spec: kind, uuid, label, title, anchor (Vector3i), input_ids, output_ids, connected,
##       input_dashed, output_dashed (a side with no areas is drawn as the dashed placeholder).
static func parse_response(body: Variant) -> Dictionary:
	if not (body is Dictionary):
		return {"valid": false}
	var root: Dictionary = body
	if not (root.get("plates") is Array) or not (root.get("unassigned") is Dictionary):
		return {"valid": false}
	var pairs: Array[Dictionary] = []
	for entry_variant in root["plates"]:
		if not (entry_variant is Dictionary):
			continue
		var entry: Dictionary = entry_variant
		var uuid: String = String(entry.get("owner_agent_uuid", ""))
		if uuid.is_empty():
			continue
		var label: String = display_label(uuid, entry.get("label"))
		var inputs: Array = _string_ids(entry.get("input_area_ids"))
		var outputs: Array = _string_ids(entry.get("output_area_ids"))
		pairs.append({
			"kind": KIND_AGENT,
			"uuid": uuid,
			"label": label,
			"title": label,
			"anchor": _anchor_from(entry.get("anchor")),
			"input_ids": inputs,
			"output_ids": outputs,
			"connected": bool(entry.get("connected", true)),
			"input_dashed": inputs.is_empty(),
			"output_dashed": outputs.is_empty(),
		})
	var unassigned: Dictionary = root["unassigned"]
	var un_inputs: Array = _string_ids(unassigned.get("input_area_ids"))
	var un_outputs: Array = _string_ids(unassigned.get("output_area_ids"))
	pairs.append({
		"kind": KIND_UNASSIGNED,
		"uuid": "",
		"label": UNASSIGNED_TITLE,
		"title": UNASSIGNED_TITLE,
		"anchor": UNASSIGNED_ANCHOR_FEAGI,
		"input_ids": un_inputs,
		"output_ids": un_outputs,
		"connected": true,
		"input_dashed": un_inputs.is_empty(),
		"output_dashed": un_outputs.is_empty(),
	})
	return {"valid": true, "pairs": pairs}


static func _string_ids(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for item in value:
			out.append(String(item))
	return out


static func _anchor_from(value: Variant) -> Vector3i:
	if value is Array and (value as Array).size() >= 3:
		var a: Array = value
		return Vector3i(int(a[0]), int(a[1]), int(a[2]))
	return Vector3i.ZERO


## Hover text for one side. [param side] is "INPUT" or "OUTPUT".
static func hover_text(spec: Dictionary, side: String) -> String:
	if spec.get("kind") == KIND_UNASSIGNED:
		return "%s IO (%s)" % [UNASSIGNED_TITLE, side]
	if bool(spec.get("connected", true)):
		return "Agent - %s (%s)" % [spec.get("label", ""), side]
	return "Agent - %s (%s, offline)" % [spec.get("label", ""), side]


## Number of IO areas that Unlock moves for this agent plate.
static func area_count(spec: Dictionary) -> int:
	var seen: Dictionary = {}
	for cortical_id in spec.get("input_ids", []):
		seen[cortical_id] = true
	for cortical_id in spec.get("output_ids", []):
		seen[cortical_id] = true
	return seen.size()


static func confirm_title(label: String) -> String:
	return "Unlock %s's IO areas?" % label


static func confirm_text(label: String, area_total: int) -> String:
	return "Its %d IO areas move to the Unassigned plates and all their connections are removed. This cannot be undone. If %s connects again, it takes these areas back without their connections." % [area_total, label]


static func delete_blocked_tooltip(label: String) -> String:
	return "Assigned to %s. Unlock its plates first to delete it." % label


## Replaces the area -> owner map from a parsed response (agent plates only).
static func register_owners(parsed: Dictionary) -> void:
	_owner_label_by_area.clear()
	if not bool(parsed.get("valid", false)):
		return
	for spec in parsed["pairs"]:
		if spec["kind"] != KIND_AGENT:
			continue
		for cortical_id in spec["input_ids"]:
			_owner_label_by_area[cortical_id] = spec["label"]
		for cortical_id in spec["output_ids"]:
			_owner_label_by_area[cortical_id] = spec["label"]


## Label of the agent that owns [param cortical_id], or "" when unassigned or the feature is absent.
static func owner_label_for_area(cortical_id: String) -> String:
	return String(_owner_label_by_area.get(cortical_id, ""))


## True when any pair (agent or Unassigned) hosts this area.
static func is_hosted(parsed: Dictionary, cortical_id: String) -> bool:
	if not bool(parsed.get("valid", false)):
		return false
	for spec in parsed["pairs"]:
		if cortical_id in spec["input_ids"] or cortical_id in spec["output_ids"]:
			return true
	return false


## Stable signature used to skip rebuilding plates when a refresh returns the same data.
static func signature(parsed: Dictionary) -> String:
	if not bool(parsed.get("valid", false)):
		return ""
	return JSON.stringify(parsed["pairs"])
