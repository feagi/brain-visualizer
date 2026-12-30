extends UI_BrainMonitor_ScenePart
class_name UI_BrainMonitor_SceneIOPlates
## The plates of inputs and outputs: one pair for each device, and the ones of a circuit.


var external_io_plates: UI_BrainMonitor_BrainRegion3D = null

## Root-scene agent and Unassigned IO plate pairs. Empty when FEAGI does not offer the feature.
var io_plate_pairs: Array[UI_BrainMonitor_BrainRegion3D] = []
var io_plates_parsed: Dictionary = {}
var _io_plates_signature: String = ""
var _io_plates_request_in_flight: bool = false
var _io_plates_request_again: bool = false


## IPU and OPU volumes on the root scene. A drifted parent id must not hide them.
func should_show_root_io_volume(area: AbstractCorticalArea) -> bool:
	if area == null:
		return false
	if UI_BrainMonitor_3DScene.IOPlatesLib.is_hosted(io_plates_parsed, String(area.cortical_ID)):
		return false
	var is_io := (
		area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU
		or area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU
	)
	return UI_BrainMonitor_3DScene.ExternalRegionIOLib.should_draw_io_volume_on_monitor(_scene._monitor_is_root_scene(), false, is_io)


## Draws every live IPU and OPU on the root scene. Returns true when a volume was missing.
func add_root_io_volumes_from_cache() -> bool:
	if not _scene._monitor_is_root_scene():
		return false
	if _scene._node_3D_root == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	if FeagiCore.feagi_local_cache.cortical_areas == null:
		return false
	var added_any := false
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		var area := ca as AbstractCorticalArea
		if not should_show_root_io_volume(area):
			continue
		if area.cortical_ID not in _scene._cortical_visualizations_by_ID:
			added_any = true
		_scene._add_cortical_area(area)
	return added_any


func ensure_external_io_plates() -> void:
	if _scene._representing_region == null or _scene._node_3D_root == null or _scene._representing_region.is_display_only or not UI_BrainMonitor_3DScene.ExternalRegionIOLib.should_build_external_io_plates(_scene._monitor_is_root_scene()):
		_clear_external_io_plates()
		if _scene._node_3D_root != null and _scene._monitor_is_root_scene():
			add_root_io_volumes_from_cache()
			request_io_plates_refresh()
		return
	if external_io_plates != null and is_instance_valid(external_io_plates):
		var bound: BrainRegion = external_io_plates.representing_region
		if bound != null and bound.region_ID == _scene._representing_region.region_ID and bound == _scene._representing_region:
			external_io_plates.force_refresh()
			return
		_clear_external_io_plates()
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	external_io_plates = region_script.new()
	_scene._node_3D_root.add_child(external_io_plates)
	external_io_plates.circuit_box_changed.connect(_scene.compact_view.request)
	external_io_plates.setup_external_io(_scene._representing_region)


## Asks FEAGI for the per-agent IO plate layout. An error or 404 means the feature is absent:
## all inputs and outputs then stand on the "Unused" plates, so that none lie about in the root view.
func request_io_plates_refresh() -> void:
	if not _scene._monitor_is_root_scene():
		return
	if FeagiCore == null or FeagiCore.requests == null or not FeagiCore.can_interact_with_feagi():
		return
	if _io_plates_request_in_flight:
		_io_plates_request_again = true
		return
	_io_plates_request_in_flight = true
	var output: FeagiRequestOutput = await FeagiCore.requests.agents.get_io_plates()
	_io_plates_request_in_flight = false
	if not is_instance_valid(_scene) or not is_inside_tree():
		return
	var body: Variant = null
	if output != null and output.success:
		var text: String = output.decode_response_as_string().replace("\u0000", "").strip_edges()
		if not text.is_empty():
			var json := JSON.new()
			if json.parse(text) == OK:
				body = json.data
	if body == null and io_plate_pairs.any(func(pair: Variant) -> bool: return is_instance_valid(pair) and pair.is_agent_io()):
		pass # one failed answer: the agents' plates stay
	else:
		if not bool(UI_BrainMonitor_3DScene.IOPlatesLib.parse_response(body)["valid"]): # an older FEAGI does not know about agents' plates
			body = UI_BrainMonitor_3DScene.IOPlatesLib.all_unused([])
		var first: bool = io_plates_body.is_empty()
		io_plates_body = body
		if first:
			read_modulator_drivers()
		apply_io_homes()
	if _io_plates_request_again:
		_io_plates_request_again = false
		request_io_plates_refresh()


## The shape of a unit, such as segmented vision, comes with the templates. After a load they arrive when the areas are already drawn.
func on_templates_updated() -> void:
	if FeagiCore.feagi_local_cache.IPU_templates.is_empty() or not is_inside_tree():
		return
	if not io_plate_pairs.is_empty():
		_clear_io_plate_pairs()
		_io_plates_signature = ""
		queue_io_homes()
	for region_viz: Variant in _scene._brain_region_visualizations_by_ID.values() + [external_io_plates]:
		if is_instance_valid(region_viz):
			region_viz.force_refresh()


## Which area triggers which modulator. FEAGI wants those areas in the root, BV shows them with the circuit they work for.
func read_modulator_drivers() -> void:
	if not FeagiCore.can_interact_with_feagi():
		return
	var response: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
	if not is_instance_valid(_scene) or not is_inside_tree() or response == null or not response.success:
		return
	var listing: Dictionary = response.decode_response_as_dict()
	var modulated: Dictionary = {}
	for id: String in listing:
		if listing[id] is Dictionary and String(listing[id].get("driver_cortical_id", "")) != "":
			var usage: FeagiRequestOutput = await FeagiCore.requests.modulators.get_modulator_usage(id)
			if not is_instance_valid(_scene) or not is_inside_tree():
				return
			if usage != null and usage.success:
				modulated[id] = usage.decode_response_as_dict().get("areas", [])
	UI_BrainMonitor_3DScene.IOPlatesLib.register_modulators(listing, modulated)
	queue_io_homes()


var io_plates_body: Dictionary = {} ## FEAGI's last answer
var _io_homes_queued: bool = false
var io_plates_built: int = 0 ## For tests: they are only built again when something changed


## Connections changed: an input or output may belong to another circuit now, or to none.
func queue_io_homes(_changed: Variant = null) -> void:
	if not _io_homes_queued and not io_plates_body.is_empty() and _scene._monitor_is_root_scene():
		_io_homes_queued = true
		apply_io_homes.call_deferred()


func apply_io_homes() -> void:
	_io_homes_queued = false
	if io_plates_body.is_empty() or not is_inside_tree() or FeagiCore.feagi_local_cache == null:
		return
	var available: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var body: Dictionary = UI_BrainMonitor_3DScene.IOPlatesLib.with_unlisted(io_plates_body, available.values())
	var free: Array = []
	for id: String in body["unassigned"]["input_area_ids"] + body["unassigned"]["output_area_ids"]:
		if available.has(StringName(id)):
			free.append(available[StringName(id)])
	var homes: Dictionary = UI_BrainMonitor_3DScene.IOPlatesLib.circuits_of(free)
	body["unassigned"]["wired"] = free.any(func(area: AbstractCorticalArea) -> bool:
		return not homes.has(String(area.cortical_ID)) and not (area.afferent_mappings.is_empty() and area.efferent_mappings.is_empty()))
	var before: String = _io_plates_signature
	var looked_at: AbstractCorticalArea = _scene.framing.area_looked_at()
	var stood_at: Vector3 = _scene.framing.place_of(looked_at)
	var drivers: Array = available.values().filter(func(area: AbstractCorticalArea) -> bool:
		return area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and _scene.upkeep.is_area_direct_child_of_representing_region(area))
	apply_io_plates_response(UI_BrainMonitor_3DScene.IOPlatesLib.with_modulators(UI_BrainMonitor_3DScene.IOPlatesLib.placed_in_circuits(body, homes), UI_BrainMonitor_3DScene.IOPlatesLib.circuits_of(drivers, UI_BrainMonitor_3DScene.IOPlatesLib.users_of_modulators(available.values()))))
	for area: AbstractCorticalArea in drivers: # one that left its circuit is back in the row beside Brain Power
		if UI_BrainMonitor_3DScene.IOPlatesLib.circuit_of_area(area.cortical_ID) == &"" and not _scene.has_cortical_area_visualization(area.cortical_ID):
			_scene._add_cortical_area(area)
	if before != _io_plates_signature:
		_scene.core_plates._schedule_core_cluster_layout_refresh()
		_scene.framing.keep_in_frame()
		_scene.framing.follow_area(looked_at, stood_at)
		for view: UI_BrainMonitor_3DScene in BV.UI.views.get_all_visible_brain_monitors():
			if view != _scene and is_instance_valid(view.io_plates.external_io_plates):
				view.io_plates.external_io_plates.force_refresh()


const HIDDEN_BY_PLATES: float = 0.25 ## A circuit narrower than this part of the plates is lost in front of them


## In a circuit's own view: plates far wider than everything in the circuit would hide it. They then stand left of it, and stay
## there as long as they are not in the way: Apply Compact Layout must not move anything on screen.
## [param contents] are the boxes of what is in the circuit, at its genome position.
func place_external_plates(contents: Array[AABB]) -> void:
	if not is_instance_valid(external_io_plates) or not external_io_plates.visible:
		return
	var anchor: Vector3i = external_io_plates.external_anchor()
	var plates: AABB = external_io_plates.circuit_box()
	if not contents.is_empty():
		var all: AABB = contents.reduce(func(sum: AABB, box: AABB) -> AABB: return sum.merge(box))
		var left: float = anchor.x + plates.position.x
		if all.size.x < plates.size.x * HIDDEN_BY_PLATES and all.position.x < left + plates.size.x and all.end.x > left:
			anchor.x = floori(all.position.x - UI_BrainMonitor_CircuitBoxes.Arrangement.GAP - plates.end.x)
	external_io_plates.move_external_anchor(anchor)


## Puts the inputs and outputs that belong to a circuit on its base, and makes room for them there.
func place_circuit_io() -> void:
	var used: Dictionary = {}
	for pair in io_plate_pairs:
		if pair == null or not is_instance_valid(pair) or not pair.is_circuit_io():
			continue
		var circuit: UI_BrainMonitor_BrainRegion3D = _scene._brain_region_visualizations_by_ID.get(pair.io_pair_spec()["circuit"])
		if circuit == null or not is_instance_valid(circuit) or not circuit.is_inside_tree():
			continue
		used[circuit] = true
		if not circuit.moved.is_connected(place_circuit_io):
			circuit.moved.connect(place_circuit_io)
		var extent: AABB = pair.io_extent()
		circuit.set_io_room(extent.size)
		var corner: Vector3 = circuit.io_room_corner() - Vector3(extent.position.x, 0.0, 0.0)
		var anchor := Vector3i(roundi(corner.x), roundi(corner.y), roundi(-corner.z))
		if anchor != pair.io_pair_spec()["anchor"]:
			pair.move_io_pair_anchor(anchor)
	for circuit: Variant in _scene._brain_region_visualizations_by_ID.values():
		if is_instance_valid(circuit) and not used.has(circuit):
			circuit.set_io_room(Vector3.ZERO)


## Builds one plate pair per agent plus the single Unassigned pair from a response body.
## A null or malformed body (404, error) removes every pair and restores the free IO volumes.
func apply_io_plates_response(body: Variant) -> void:
	var parsed: Dictionary = UI_BrainMonitor_3DScene.IOPlatesLib.parse_response(body)
	UI_BrainMonitor_3DScene.IOPlatesLib.register_owners(parsed)
	var was_active: bool = bool(io_plates_parsed.get("valid", false))
	var signature: String = UI_BrainMonitor_3DScene.IOPlatesLib.signature(parsed)
	if not bool(parsed.get("valid", false)):
		io_plates_parsed = {}
		_io_plates_signature = ""
		_clear_io_plate_pairs()
		if was_active and _scene._node_3D_root != null:
			add_root_io_volumes_from_cache()
		return
	if signature == _io_plates_signature and io_plate_pairs.size() == parsed["pairs"].size(): # also when there are none
		return
	_clear_io_plate_pairs()
	io_plates_built += 1
	io_plates_parsed = parsed
	_io_plates_signature = signature
	_build_io_plate_pairs(parsed)
	_scene.framing.refit_opening_view()


func _build_io_plate_pairs(parsed: Dictionary) -> void:
	if _scene._node_3D_root == null or _scene._representing_region == null or not _scene._monitor_is_root_scene():
		return
	var region_script: Script = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_BrainRegion3D.gd")
	for spec in parsed["pairs"]:
		var pair: UI_BrainMonitor_BrainRegion3D = region_script.new()
		_scene._node_3D_root.add_child(pair)
		pair.circuit_box_changed.connect(_scene.circuit_boxes.request_arrange)
		pair.setup_io_pair(_scene._representing_region, spec.duplicate()) # its anchor changes
		io_plate_pairs.append(pair)
	place_circuit_io()
	place_unassigned_pair_by_core_plate()
	_scene.circuit_boxes.request_arrange()
	_scene.compact_view.request()
	BV.UI.views.update_unused_io()


const TALL_UNUSED: int = 12 ## A camera's picture this high would hide the circuits behind it


## Without agents and without the core plate, nothing stands in front of the circuits. The unused plates then go beside them.
## So do unused plates with something tall on them, such as the first camera of a new project.
func unused_io_stands_beside_circuits() -> bool:
	if _scene.core_plates.is_core_plate_shown() and not unused_io_areas().any(func(area: AbstractCorticalArea) -> bool: return area.dimensions_3D.y > TALL_UNUSED):
		return false
	return not io_plate_pairs.any(func(pair: Variant) -> bool: return is_instance_valid(pair) and pair.is_agent_io())


## FEAGI gives the unused inputs and outputs no place. They stand in line with the agents' plates, to the right of them and of
## the core plate. Without agents they stand left of the core plate, and without that to the right of the circuits.
func place_unassigned_pair_by_core_plate() -> void:
	var core := AABB()
	if _scene.core_plates._core_cluster_plate != null and is_instance_valid(_scene.core_plates._core_cluster_plate) and _scene.core_plates._core_cluster_plate.visible and _scene.core_plates._core_cluster_plate.mesh is BoxMesh:
		var core_size: Vector3 = (_scene.core_plates._core_cluster_plate.mesh as BoxMesh).size
		core = AABB(_scene.core_plates._core_cluster_plate.global_position - core_size * 0.5, core_size)
	var unused: UI_BrainMonitor_BrainRegion3D = null
	var last: UI_BrainMonitor_BrainRegion3D = null
	var right: float = core.end.x if core.size != Vector3.ZERO else -INF
	for pair in io_plate_pairs:
		if pair == null or not is_instance_valid(pair) or not pair.has_io_pair_spec() or pair.is_circuit_io():
			continue
		if pair.is_unused_io():
			unused = pair
			continue
		var end: float = pair.io_pair_spec()["anchor"].x + pair.io_pair_total_width()
		if last == null or end > last.io_pair_spec()["anchor"].x + last.io_pair_total_width():
			last = pair
		right = maxf(right, end)
	if unused == null:
		return
	var anchor: Vector3i = unused.io_pair_spec()["anchor"]
	if last != null:
		anchor = last.io_pair_spec()["anchor"]
		anchor.x = roundi(right + UI_BrainMonitor_CircuitBoxes.Arrangement.GAP)
	elif core.size != Vector3.ZERO and not unused_io_stands_beside_circuits():
		anchor = UI_BrainMonitor_3DScene.IOPlatesLib.unassigned_anchor_feagi(core.get_center(), core.size, unused.io_pair_total_width())
	else:
		var circuits := AABB()
		for circuit in _scene.circuit_boxes._region_vizs():
			var box: AABB = circuit.circuit_box()
			box.position += circuit.global_position
			circuits = box if circuits.size == Vector3.ZERO else circuits.merge(box)
		if circuits.size != Vector3.ZERO:
			var floor_y: float = circuits.position.y + UI_BrainMonitor_BrainRegion3D.IO_BASE_HEIGHT
			anchor = Vector3i(roundi(circuits.end.x + _scene.circuit_boxes.gap()), roundi(floor_y), roundi(-circuits.end.z))
	if anchor != unused.io_pair_spec()["anchor"]:
		unused.move_io_pair_anchor(anchor)
		_scene.circuit_boxes.request_arrange()


## The inputs and outputs that no agent owns.
func unused_io_areas() -> Array[AbstractCorticalArea]:
	for pair in io_plate_pairs:
		if pair != null and is_instance_valid(pair) and pair.is_unused_io():
			return pair.all_io_pair_areas()
	return []


func get_io_plate_pair_count() -> int:
	return io_plate_pairs.size()


func _clear_io_plate_pairs() -> void:
	for pair in io_plate_pairs:
		if pair == null or not is_instance_valid(pair):
			continue
		if pair.has_method("detach_shared_cortical_visualizations"):
			pair.detach_shared_cortical_visualizations()
		pair.queue_free()
	io_plate_pairs.clear()


## A cache rebuild or reconcile can free or replace the volumes the plate pairs host (the area is
## drawn again at its own FEAGI coordinates, off its plate). The plan did not change, so the
## signature check would skip a rebuild. Re-host every pair when any hosted volume is no longer the
## scene's current one.
func rebuild_io_plate_pairs_if_volumes_replaced() -> void:
	if io_plate_pairs.is_empty() or not bool(io_plates_parsed.get("valid", false)):
		return
	if _scene._node_3D_root == null or _scene._representing_region == null or not _scene._monitor_is_root_scene():
		return
	var cache_areas: Dictionary = {}
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.cortical_areas != null:
		cache_areas = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var stale := false
	for pair in io_plate_pairs:
		if pair == null or not is_instance_valid(pair):
			stale = true
			break
		var spec: Dictionary = pair.io_pair_spec()
		for id in spec.get("input_ids", []) + spec.get("output_ids", []):
			var key := StringName(id)
			if not cache_areas.has(key):
				continue
			var scene_viz: Variant = _scene._read_cortical_visualization(key)
			if scene_viz == null or pair.io_pair_volume(key) != scene_viz:
				stale = true
				break
		if stale:
			break
	if not stale:
		return
	var parsed: Dictionary = io_plates_parsed
	_clear_io_plate_pairs()
	_build_io_plate_pairs(parsed)


## Inputs, outputs and modulators stand where the plates put them, whatever their own position is. Empty for an area that can
## be moved in the main view, else where it stands.
func fixed_place_of(area: AbstractCorticalArea) -> String:
	if area == null or area.current_parent_region == null or not area.current_parent_region.is_root_region():
		return ""
	var circuit: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.get(UI_BrainMonitor_3DScene.IOPlatesLib.circuit_of_area(area.cortical_ID))
	if circuit != null:
		return "%s stands with %s and moves when that circuit does." % [area.friendly_name, circuit.friendly_name]
	return "%s stands on a plate and moves when the plate does." % area.friendly_name if io_plate_pair_holds_area(area) else ""


func io_plate_pair_holds_area(area: AbstractCorticalArea) -> bool:
	for pair in io_plate_pairs:
		if pair != null and is_instance_valid(pair) and pair.holds_external_area(area):
			return true
	return false


func _clear_external_io_plates() -> void:
	if external_io_plates == null or not is_instance_valid(external_io_plates):
		external_io_plates = null
		return
	if external_io_plates.has_method("detach_shared_cortical_visualizations"):
		external_io_plates.detach_shared_cortical_visualizations()
	external_io_plates.queue_free()
	external_io_plates = null
