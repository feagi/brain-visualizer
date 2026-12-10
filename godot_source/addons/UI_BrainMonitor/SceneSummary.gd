extends RefCounted
## What the Brain Visualizer has DRAWN, as a compact dictionary for assistants (read-only, no picture).
## Built from the live plate and region nodes, not from FEAGI's data, so it shows what is on screen.
## Area ids are included only on request (they make the reply large).

const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")


## One row per drawn IO plate pair. [param pair] is a UI_BrainMonitor_BrainRegion3D holding an IO pair spec.
static func plate_row(pair: Node3D, include_area_ids: bool) -> Dictionary:
	var spec: Dictionary = pair.io_pair_spec()
	var drawn: Dictionary = pair.io_pair_drawn_ids()
	var anchor: Vector3i = spec.get("anchor", Vector3i.ZERO)
	var dashed: Array[String] = []
	if bool(spec.get("input_dashed", false)):
		dashed.append("input")
	if bool(spec.get("output_dashed", false)):
		dashed.append("output")
	var row: Dictionary = {
		"kind": String(spec.get("kind", "")),
		"title": String(spec.get("title", "")),
		"owner_agent_uuid": String(spec.get("uuid", "")),
		"connected": bool(spec.get("connected", true)),
		"in_tree": pair.is_inside_tree(),
		"visible": pair.is_inside_tree() and pair.is_visible_in_tree(),
		"input_areas": (drawn["input"] as Array).size(),
		"output_areas": (drawn["output"] as Array).size(),
		"dashed": dashed,
		"anchor": [anchor.x, anchor.y, anchor.z],
	}
	if include_area_ids:
		row["input_area_ids"] = drawn["input"]
		row["output_area_ids"] = drawn["output"]
	return row


## One row per drawn region frame (not IO plate pairs).
static func region_row(frame: Node3D, include_area_ids: bool) -> Dictionary:
	var info: Dictionary = frame.region_summary()
	var row: Dictionary = {
		"region_id": info["region_id"],
		"title": info["title"],
		"in_tree": frame.is_inside_tree(),
		"visible": frame.is_inside_tree() and frame.is_visible_in_tree(),
		"areas": (info["area_ids"] as Array).size(),
	}
	if include_area_ids:
		row["area_ids"] = info["area_ids"]
	return row


## Summary of one brain monitor. [param pairs] are its IO plate pairs, [param region_frames] its
## region frames, [param scene_area_ids] the areas drawn directly in the scene.
static func summarize(pairs: Array, region_frames: Array, scene_area_ids: Array, include_area_ids: bool) -> Dictionary:
	var plates: Array[Dictionary] = []
	var seen: Dictionary = {}
	for id in scene_area_ids:
		seen[String(id)] = true
	for pair in pairs:
		if pair == null or not is_instance_valid(pair):
			continue
		var row: Dictionary = plate_row(pair, include_area_ids)
		plates.append(row)
		var drawn: Dictionary = pair.io_pair_drawn_ids()
		for id in (drawn["input"] as Array) + (drawn["output"] as Array):
			seen[String(id)] = true
	var regions: Array[Dictionary] = []
	for frame in region_frames:
		if frame == null or not is_instance_valid(frame) or frame.has_io_pair_spec():
			continue
		var region: Dictionary = region_row(frame, include_area_ids)
		regions.append(region)
		for id in frame.region_summary()["area_ids"]:
			seen[String(id)] = true
	return {
		"areas_drawn": seen.size(),
		"regions_drawn": regions.size(),
		"plates": plates,
		"region_plates": regions,
	}


## Merge several monitors' summaries into one frame body; each row says which monitor drew it.
static func merge(per_monitor: Array) -> Dictionary:
	var out: Dictionary = {"monitors": per_monitor.size(), "areas_drawn": 0, "regions_drawn": 0, "plates": [], "region_plates": []}
	for index in per_monitor.size():
		var summary: Dictionary = per_monitor[index]
		out["areas_drawn"] += int(summary.get("areas_drawn", 0))
		out["regions_drawn"] += int(summary.get("regions_drawn", 0))
		for key in ["plates", "region_plates"]:
			for row in summary.get(key, []):
				var tagged: Dictionary = (row as Dictionary).duplicate()
				tagged["monitor"] = index
				out[key].append(tagged)
	return out


## The reply frame for a scene_summary_request, from [param monitors] (nodes with scene_summary(include_ids)).
static func build_reply(request: Dictionary, monitors: Array) -> Dictionary:
	var include_ids: bool = bool(request.get("include_area_ids", false))
	var per_monitor: Array = []
	for monitor in monitors:
		if monitor != null and is_instance_valid(monitor) and monitor.has_method("scene_summary"):
			per_monitor.append(monitor.scene_summary(include_ids))
	var body: Dictionary = merge(per_monitor)
	body["type"] = "scene_summary"
	body["id"] = request.get("id", "")
	body["build"] = "web" if OS.has_feature("web") else "native"
	return body
