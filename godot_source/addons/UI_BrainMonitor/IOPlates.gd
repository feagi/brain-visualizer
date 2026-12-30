extends RefCounted
## Per-agent IO plate pairs on the root scene, plus one "Unused" pair for the areas that no agent owns.
## FEAGI calls those "unassigned". The pair is left out when there are none.
## Pure data and wording: parses GET /v1/connectome/io_plates, builds the pair plan,
## and owns every approved string. Nothing here touches the scene tree.
##
## Contract (feagi-core, may be absent: callers treat an error or 404 as "feature absent"):
##   {"plates": [{"owner_agent_uuid", "label", "anchor": [x,y,z], "input_area_ids", "output_area_ids", "connected"}],
##    "unassigned": {"input_area_ids", "output_area_ids"}}
## A plate may also carry the optional "local_indexes": {"<area id>": <int>}, present only for areas
## whose assigned unit index differs from the index the robot declared.

const KIND_AGENT: StringName = &"agent"
const KIND_UNASSIGNED: StringName = &"unassigned"
const KIND_CIRCUIT: StringName = &"circuit" ## No agent owns these. They stand in the circuit they are connected to
const UNASSIGNED_TITLE: String = "Unused"
const WIRED_TITLE: String = "Inputs and Outputs" ## When some of them are wired straight to each other, so not all are unused
const UNASSIGNED_OPEN_TOOLTIP: String = "Open in 3D Tab"
## Shown smaller and packed tighter than a circuit.
const UNASSIGNED_TITLE_SCALE: float = 0.6
const UNASSIGNED_AREA_GAP: float = 2.0
const TAG_INPUT: String = "INPUT"
const TAG_OUTPUT: String = "OUTPUT"
const FORGET_MENU_TEXT: String = "Forget agent"
const FORGET_CONFIRM_TEXT: String = "Forget"
const FORGET_TOOLTIP: String = "Forget this agent: move its IO areas to Unused and remove their wiring"
const CANCEL_BUTTON_TEXT: String = "Cancel"
const MOVE_TOOLTIP: String = "Relocate these IO plates"
## The contract gives the Unassigned pair no anchor. The scene places it from the core plate
## (see [method unassigned_anchor_feagi]). This value is only used until the core plate exists.
const UNASSIGNED_FALLBACK_ANCHOR_FEAGI: Vector3i = Vector3i(-100, 50, 0)
## Gap between the Unassigned pair's right edge and the core plate's left edge, and extra setback
## in depth beyond the core plate's depth, in voxels.
const UNASSIGNED_CORE_GAP: float = 20.0

## cortical id -> owner label for areas that sit on an agent plate. Read by the Delete tooltip.
static var _owner_label_by_area: Dictionary = {}
## cortical id -> the robot's own index, only for areas whose assigned unit index differs.
static var _local_index_by_area: Dictionary = {}
## cortical id -> id of the circuit it stands in, for areas without an agent. FEAGI itself keeps them in the root.
static var _circuit_by_area: Dictionary = {}


## `label`, or "Unnamed robot" when it is null or empty
static func display_label(label: Variant) -> String:
	if label is String and not (label as String).strip_edges().is_empty():
		return label as String
	return FEAGIUtils.UNNAMED_ROBOT


## The small line under a robot's name, "ID …" + the last 6 characters. The first ones are the time the ID was made.
static func id_line(owner_agent_uuid: String) -> String:
	return "ID …" + owner_agent_uuid.right(6)


## Parses a response body. Returns {"valid": false} for anything that is not the contract
## (including a null body from a 404). Otherwise {"valid": true, "pairs": [spec, ...]}:
## one spec per agent plate in response order, then one Unassigned spec when it has areas.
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
		var label: String = display_label(entry.get("label"))
		var inputs: Array = _string_ids(entry.get("input_area_ids"))
		var outputs: Array = _string_ids(entry.get("output_area_ids"))
		pairs.append({
			"kind": KIND_AGENT,
			"uuid": uuid,
			"label": label,
			"title": label,
			"id_line": id_line(uuid),
			"anchor": _anchor_from(entry.get("anchor")),
			"input_ids": inputs,
			"output_ids": outputs,
			"connected": bool(entry.get("connected", true)),
			"local_indexes": _local_indexes_from(entry.get("local_indexes")),
			"input_dashed": inputs.is_empty(),
			"output_dashed": outputs.is_empty(),
		})
	for entry: Dictionary in root.get("circuits", []):
		pairs.append({
			"kind": KIND_CIRCUIT,
			"uuid": "",
			"circuit": StringName(entry["region_id"]),
			"label": "",
			"title": "",
			"anchor": UNASSIGNED_FALLBACK_ANCHOR_FEAGI,
			"input_ids": _string_ids(entry["input_area_ids"]),
			"output_ids": _string_ids(entry["output_area_ids"]),
			"connected": true,
			"input_dashed": false,
			"output_dashed": false,
		})
	var unassigned: Dictionary = root["unassigned"]
	var un_inputs: Array = _string_ids(unassigned.get("input_area_ids"))
	var un_outputs: Array = _string_ids(unassigned.get("output_area_ids"))
	if un_inputs.is_empty() and un_outputs.is_empty():
		return {"valid": true, "pairs": pairs}
	var title: String = WIRED_TITLE if bool(unassigned.get("wired", false)) else UNASSIGNED_TITLE
	pairs.append({
		"kind": KIND_UNASSIGNED,
		"uuid": "",
		"label": title,
		"title": title,
		"anchor": UNASSIGNED_FALLBACK_ANCHOR_FEAGI,
		"input_ids": un_inputs,
		"output_ids": un_outputs,
		"connected": true,
		"input_dashed": un_inputs.is_empty(),
		"output_dashed": un_outputs.is_empty(),
	})
	return {"valid": true, "pairs": pairs}


## What to show when FEAGI is too old to say which agent owns what: every input and output is unused. Same form as a response body.
static func all_unused(areas: Array) -> Dictionary:
	return with_unlisted({"plates": [], "unassigned": {"input_area_ids": [], "output_area_ids": []}}, areas)


## A copy of [param body] in which every input and output that FEAGI does not mention has no agent.
static func with_unlisted(body: Dictionary, areas: Array) -> Dictionary:
	var listed: Dictionary = {}
	for group: Variant in body["plates"] + [body["unassigned"]]:
		if group is Dictionary:
			for id in _string_ids(group.get("input_area_ids")) + _string_ids(group.get("output_area_ids")):
				listed[id] = true
	var inputs: Array = _string_ids(body["unassigned"].get("input_area_ids"))
	var outputs: Array = _string_ids(body["unassigned"].get("output_area_ids"))
	for area: AbstractCorticalArea in areas:
		if listed.has(String(area.cortical_ID)):
			continue
		if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
			inputs.append(String(area.cortical_ID))
		elif area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
			outputs.append(String(area.cortical_ID))
	inputs.sort()
	outputs.sort()
	return {"plates": body["plates"], "unassigned": {"input_area_ids": inputs, "output_area_ids": outputs}}


## The circuit each of these areas is connected to most: cortical id -> region id. [param also] has more areas they work with,
## by cortical id. Areas of one unit, such as the
## nine of segmented vision, stay together, also when only some of them are connected. Without connections there is no entry.
static func circuits_of(areas: Array, also: Dictionary = {}) -> Dictionary:
	var votes: Dictionary = {} # unit -> {region id -> number of connected areas}
	var unit_of: Dictionary = {}
	for area: AbstractCorticalArea in areas:
		var unit: String = _unit_of(area)
		unit_of[String(area.cortical_ID)] = unit
		var count: Dictionary = votes.get_or_add(unit, {})
		for partner: Variant in area.afferent_mappings.keys() + area.efferent_mappings.keys() + also.get(area.cortical_ID, []):
			var circuit: BrainRegion = _outermost_circuit(partner as AbstractCorticalArea)
			if circuit != null:
				count[circuit.region_ID] = int(count.get(circuit.region_ID, 0)) + 1
	var found: Dictionary = {}
	for id: String in unit_of:
		var best: StringName = &""
		var most: int = 0
		var regions: Array = votes[unit_of[id]].keys()
		regions.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b)) # equal counts: always the same one
		for region_id: StringName in regions:
			if votes[unit_of[id]][region_id] > most:
				most = votes[unit_of[id]][region_id]
				best = region_id
		if most > 0:
			found[id] = best
	return found


## Areas of one unit, such as the nine of segmented vision, have the same key.
static func _unit_of(area: AbstractCorticalArea) -> String:
	return String(area.cortical_ID) if area.unit_id < 0 else "%s|%s|%d" % [area.cortical_type, area.normalized_subtype(), area.unit_id]


## The areas in [param all] that belong to a unit of an input or output in [param some], but are not in it.
static func rest_of_units(some: Array, all: Array) -> Array[AbstractCorticalArea]:
	var kinds: Array = [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU]
	var units: Dictionary = {}
	for area: AbstractCorticalArea in some:
		if area.cortical_type in kinds:
			units[_unit_of(area)] = true
	var rest: Array[AbstractCorticalArea] = []
	if not units.is_empty():
		for area: AbstractCorticalArea in all:
			if area.cortical_type in kinds and area not in some and units.has(_unit_of(area)):
				rest.append(area)
	return rest


static func _outermost_circuit(area: AbstractCorticalArea) -> BrainRegion:
	var region: BrainRegion = area.current_parent_region if area != null else null
	while region != null and region.current_parent_region != null and not region.current_parent_region.is_root_region():
		region = region.current_parent_region
	return null if region == null or region.is_root_region() else region


## A copy of [param body] with the unassigned areas in [param homes] moved to their circuit's own list.
static func placed_in_circuits(body: Dictionary, homes: Dictionary) -> Dictionary:
	var circuits: Dictionary = {}
	var left: Dictionary = {"wired": bool(body["unassigned"].get("wired", false))}
	for side: String in ["input_area_ids", "output_area_ids"]:
		left[side] = []
		for id: String in _string_ids(body["unassigned"].get(side)):
			if homes.has(id):
				var entry: Dictionary = circuits.get_or_add(homes[id], {"region_id": String(homes[id]), "input_area_ids": [], "output_area_ids": []})
				entry[side].append(id)
			else:
				left[side].append(id)
	return {"plates": body["plates"], "circuits": circuits.values(), "unassigned": left}


static var _drivers: Dictionary = {} ## modulator id -> cortical id of the area that triggers it
static var _modulated_areas: Dictionary = {} ## modulator id -> cortical ids of the areas it acts on as a whole


## [param listing] is FEAGI's list of modulators, [param modulated] their area subscriptions.
static func register_modulators(listing: Dictionary, modulated: Dictionary) -> void:
	_drivers.clear()
	_modulated_areas = modulated
	for id: Variant in listing:
		if listing[id] is Dictionary and String(listing[id].get("driver_cortical_id", "")) != "":
			_drivers[String(id)] = StringName(String(listing[id]["driver_cortical_id"]))


## Cortical id of a trigger area -> the areas its modulators act on, and both ends of the connections they act on.
static func users_of_modulators(areas: Array) -> Dictionary:
	var users: Dictionary = {}
	if _drivers.is_empty():
		return users
	for area: AbstractCorticalArea in areas:
		for set_of_rules: InterCorticalMappingSet in area.efferent_mappings.values():
			for rule: SingleMappingDefinition in set_of_rules.mappings:
				for id: String in rule.modulator_ids:
					if _drivers.has(id):
						users.get_or_add(_drivers[id], []).append_array([set_of_rules.source_cortical_area, set_of_rules.destination_cortical_area])
		for id: String in _drivers:
			if String(area.cortical_ID) in _modulated_areas.get(id, []):
				users.get_or_add(_drivers[id], []).append(area)
	return users


## A copy of [param body] with trigger areas added to the inputs of the circuit in [param homes].
static func with_modulators(body: Dictionary, homes: Dictionary) -> Dictionary:
	var circuits: Dictionary = {}
	for entry: Dictionary in body.get("circuits", []):
		circuits[StringName(entry["region_id"])] = entry.duplicate(true)
	var ids: Array = homes.keys()
	ids.sort()
	for id: String in ids:
		circuits.get_or_add(homes[id], {"region_id": String(homes[id]), "input_area_ids": [], "output_area_ids": []})["input_area_ids"].append(id)
	return {"plates": body["plates"], "circuits": circuits.values(), "unassigned": body["unassigned"]}


## The circuit an input or output without an agent, or the trigger area of a modulator, stands in, or "".
static func circuit_of_area(cortical_id: StringName) -> StringName:
	return _circuit_by_area.get(String(cortical_id), &"")


## Areas that stand in this circuit though FEAGI keeps them in the root.
static func areas_standing_in(region_id: StringName) -> Array[AbstractCorticalArea]:
	var found: Array[AbstractCorticalArea] = []
	for id: String in _circuit_by_area:
		if _circuit_by_area[id] == region_id:
			var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(id))
			if area != null:
				found.append(area)
	return found


static func _string_ids(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for item in value:
			out.append(String(item))
	return out


static func _local_indexes_from(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if value is Dictionary:
		for key in value:
			if value[key] is int or value[key] is float:
				out[String(key)] = int(value[key])
	return out


## Agent plates can be relocated; the Unassigned pair cannot.
static func move_available(spec: Dictionary) -> bool:
	return spec.get("kind") == KIND_AGENT


static func _anchor_from(value: Variant) -> Vector3i:
	if value is Array and (value as Array).size() >= 3:
		var a: Array = value
		return Vector3i(int(a[0]), int(a[1]), int(a[2]))
	return Vector3i.ZERO


## Hover text for one side. [param side] is "INPUT" or "OUTPUT".
static func hover_text(spec: Dictionary, side: String) -> String:
	if spec.get("kind") == KIND_UNASSIGNED:
		return "%ss that are not part of a circuit yet" % side.capitalize()
	if bool(spec.get("connected", true)):
		return "Agent - %s (%s)" % [spec.get("label", ""), side]
	return "Agent - %s (%s, offline)" % [spec.get("label", ""), side]


## Number of IO areas that Forget moves for this agent plate.
static func area_count(spec: Dictionary) -> int:
	var seen: Dictionary = {}
	for cortical_id in spec.get("input_ids", []):
		seen[cortical_id] = true
	for cortical_id in spec.get("output_ids", []):
		seen[cortical_id] = true
	return seen.size()


static func confirm_title(label: String) -> String:
	return "Forget %s?" % label


static func confirm_text(label: String, area_total: int) -> String:
	return "Its %d IO areas move to Unused and all their connections are removed. This cannot be undone. If %s connects again, it gets new plates without connections." % [area_total, label]


static func delete_blocked_tooltip(label: String) -> String:
	return "Assigned to %s. Forget the agent first to delete it." % label


## Replaces the area -> owner map from a parsed response (agent plates only).
static func register_owners(parsed: Dictionary) -> void:
	_owner_label_by_area.clear()
	_local_index_by_area.clear()
	_circuit_by_area.clear()
	if not bool(parsed.get("valid", false)):
		return
	for spec in parsed["pairs"]:
		if spec["kind"] == KIND_CIRCUIT:
			for cortical_id in spec["input_ids"] + spec["output_ids"]:
				_circuit_by_area[cortical_id] = spec["circuit"]
		if spec["kind"] != KIND_AGENT:
			continue
		for cortical_id in spec["input_ids"]:
			_owner_label_by_area[cortical_id] = spec["label"]
		for cortical_id in spec["output_ids"]:
			_owner_label_by_area[cortical_id] = spec["label"]
		for cortical_id in spec.get("local_indexes", {}):
			_local_index_by_area[cortical_id] = int(spec["local_indexes"][cortical_id])


## Label of the agent that owns [param cortical_id], or "" when unassigned or the feature is absent.
static func owner_label_for_area(cortical_id: String) -> String:
	return String(_owner_label_by_area.get(cortical_id, ""))


## The robot's own index for [param cortical_id], or -1 when FEAGI kept the robot's index (or the
## feature is absent).
static func local_index_for_area(cortical_id: String) -> int:
	return int(_local_index_by_area.get(cortical_id, -1))


## Line shown in the area details for a differing index.
static func local_index_text(local_index: int) -> String:
	return "Robot's own index: %d" % local_index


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



## FEAGI front-left anchor of the Unassigned pair, from the core plate's world box (Godot space:
## [param core_center], [param core_size]) and the pair's total width. The pair sits to the LEFT of
## the core plate with [constant UNASSIGNED_CORE_GAP] between its right edge and the core plate's
## left edge, and is set back in depth by the core plate's depth plus the same gap, so the two never
## overlap. FEAGI z is the negated Godot z, and a pair extends toward +z from its anchor.
static func unassigned_anchor_feagi(core_center: Vector3, core_size: Vector3, pair_width: float) -> Vector3i:
	var core_left_x: float = core_center.x - core_size.x * 0.5
	var core_front_feagi_z: float = -(core_center.z + core_size.z * 0.5)
	var x: float = core_left_x - UNASSIGNED_CORE_GAP - pair_width
	var y: float = core_center.y - core_size.y * 0.5
	var z: float = core_front_feagi_z + core_size.z + UNASSIGNED_CORE_GAP
	return Vector3i(roundi(x), roundi(y), roundi(z))


## Relative position of subunit [param subunit_id] in a template topology
## ({index: {"relative_position": [x,y,z], ...}}; keys may be ints or strings, as JSON gives).
## Returns a Vector3, or null when the template or subunit is unknown.
static func template_dimensions(topology: Dictionary, subunit_id: int) -> Variant:
	var entry: Variant = null
	if topology.has(subunit_id):
		entry = topology[subunit_id]
	elif topology.has(str(subunit_id)):
		entry = topology[str(subunit_id)]
	if not (entry is Dictionary):
		return null
	var d: Variant = (entry as Dictionary).get("dimensions")
	if d is Array and (d as Array).size() >= 3:
		var a: Array = d
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return null


## Template default size (the topology's "dimensions", channel_dimensions_default) of a subunit, or null.
static func template_relative_position(topology: Dictionary, subunit_id: int) -> Variant:
	var entry: Variant = null
	if topology.has(subunit_id):
		entry = topology[subunit_id]
	elif topology.has(str(subunit_id)):
		entry = topology[str(subunit_id)]
	if not (entry is Dictionary):
		return null
	var rel: Variant = (entry as Dictionary).get("relative_position")
	if rel is Array and (rel as Array).size() >= 3:
		var a: Array = rel
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return null


## Lays IO areas out as cortical-group blocks along +X on a plate.
## [param entries]: one Dictionary per area: id, subtype (String), unit (int, -1 unknown),
## subunit (int), size (Vector3, drawn size), rel (Vector3 template min corner, or null), tdim (Vector3 template size, or null).
## A group is every area with the same subtype and unit index. Members keep their template
## arrangement (rank per axis; equal coordinate = same row/column) on all three axes, placed with
## the areas' real sizes: cells are the largest member per row/column, [param buffer] apart, each
## member centered in its cell; the block's lowest row rests on the plate (y = [param above_gap]). Blocks are ordered by subtype, then unit index, and sit
## [param buffer] apart. A group without a template for every member falls back to a row.
## Returns {"corners": {id: Vector3}, "plate_width": float, "plate_depth": float}; corners are
## front-left-lowest corners relative to the plate's front-left corner. Empty input gives zeros.
static func block_layout(entries: Array, buffer: float, side_margin: float, front_back_margin: float, above_gap: float) -> Dictionary:
	var groups: Dictionary = {}
	for entry in entries:
		var unit: int = int(entry.get("unit", -1))
		var key: String = "%s|%08d" % [String(entry.get("subtype", "")).to_lower(), unit] if unit >= 0 else "solo|%s" % String(entry["id"])
		if not groups.has(key):
			groups[key] = []
		groups[key].append(entry)
	var keys: Array = groups.keys()
	keys.sort()
	var corners: Dictionary = {}
	var cursor_x: float = side_margin
	var max_depth: float = 0.0
	var first: bool = true
	for key in keys:
		var members: Array = groups[key]
		members.sort_custom(func(a, b): return int(a.get("subunit", 0)) < int(b.get("subunit", 0)))
		# Template gives only the ARRANGEMENT: per axis, members rank by template coordinate into
		# grid indexes (equal coordinate = same row/column). Real sizes set the cell sizes.
		var complete: bool = true
		for m in members:
			if m.get("rel") == null:
				complete = false
		var idx: Array = []
		if members.size() > 1 and not complete:
			for i in members.size():
				idx.append([i, 0, 0])
		else:
			for m in members:
				idx.append([0, 0, 0])
			for axis in 3:
				# Template intervals [rel, rel + template size] merge into clusters (overlap =
				# same row/column; touching stays separate). Grid index = cluster rank.
				var spans: Array = []
				for i in members.size():
					var r: float = (members[i]["rel"] as Vector3)[axis] if members[i].get("rel") != null else 0.0
					var t: float = (members[i]["tdim"] as Vector3)[axis] if members[i].get("tdim") != null else 0.0
					spans.append([r, r + t, i])
				spans.sort_custom(func(x, y): return x[0] < y[0])
				var cluster: int = -1
				var c_start: float = 0.0
				var c_end: float = 0.0
				for sp in spans:
					if cluster < 0 or not (sp[0] < c_end or sp[0] == c_start):
						cluster += 1
						c_start = sp[0]
						c_end = sp[1]
					else:
						c_end = maxf(c_end, sp[1])
					idx[sp[2]][axis] = cluster
		var cell_size: Array = [{}, {}, {}]
		for i in members.size():
			var sz: Vector3 = members[i]["size"]
			for axis in 3:
				cell_size[axis][idx[i][axis]] = maxf(float(cell_size[axis].get(idx[i][axis], 0.0)), sz[axis])
		var cell_start: Array = [{}, {}, {}]
		var extent := Vector3.ZERO
		for axis in 3:
			var run: float = 0.0
			var order: Array = cell_size[axis].keys()
			order.sort()
			for k in order:
				cell_start[axis][k] = run
				run += float(cell_size[axis][k]) + buffer
			extent[axis] = run - buffer
		var lo := Vector3.ZERO
		var hi := extent
		if not first:
			cursor_x += buffer
		first = false
		for i in members.size():
			var sz2: Vector3 = members[i]["size"]
			var off := Vector3.ZERO
			for axis in 3:
				var k2: int = idx[i][axis]
				off[axis] = float(cell_start[axis][k2]) + (float(cell_size[axis][k2]) - sz2[axis]) * 0.5
			corners[String(members[i]["id"])] = Vector3(cursor_x + off.x, above_gap + off.y, front_back_margin + off.z)
		cursor_x += hi.x - lo.x
		max_depth = maxf(max_depth, hi.z - lo.z)
	if corners.is_empty():
		return {"corners": corners, "plate_width": 0.0, "plate_depth": 0.0}
	return {"corners": corners, "plate_width": cursor_x + side_margin, "plate_depth": max_depth + front_back_margin * 2.0}
