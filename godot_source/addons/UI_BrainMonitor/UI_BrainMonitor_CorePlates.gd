extends Node
class_name UI_BrainMonitor_CorePlates
## The core areas and the modulators in their rows, with the plates under them. Only on the view of the whole brain.

const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")

var _core_cluster_plate: MeshInstance3D = null
var _core_cluster_layout_refresh_pending: bool = false
var _modulator_plate: MeshInstance3D = null
var _last_logged_modulator_row_count: int = -1

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "CorePlates"
	_scene = scene


static var _added: Dictionary = {} ## Names of the core areas the user added to this brain


## FEAGI gives every brain all seven core areas. Brain Power always shows. The others show once they are connected or the user
## added them with Add > Core Area. Until then only the Explorer's search finds them.
static func is_shown(area: AbstractCorticalArea) -> bool:
	return AbstractCorticalArea.is_power_area(area.cortical_ID) or _added.has(AbstractCorticalArea.get_special_core_area_name(area.cortical_ID)) \
		or not area.afferent_mappings.is_empty() or not area.efferent_mappings.is_empty()


static func add(area: AbstractCorticalArea) -> void:
	_added[AbstractCorticalArea.get_special_core_area_name(area.cortical_ID)] = true
	_update_views()


## Whether the user can take [param area] away again: a connected one always shows.
static func can_hide(area: AbstractCorticalArea) -> bool:
	return not AbstractCorticalArea.is_power_area(area.cortical_ID) and area.afferent_mappings.is_empty() and area.efferent_mappings.is_empty()


static func hide(area: AbstractCorticalArea) -> void:
	_added.erase(AbstractCorticalArea.get_special_core_area_name(area.cortical_ID))
	_update_views()


## For the file that is saved or opened. The genome has no place for this.
static func added() -> Array:
	return _added.keys()


static func restore(names: Array) -> void:
	for shown_name: String in names:
		_added[shown_name] = true
	_update_views()


## Another brain is loaded.
static func forget() -> void:
	_added.clear()
	_update_views()


static func _update_views() -> void:
	for view: UI_BrainMonitor_3DScene in Engine.get_main_loop().get_nodes_in_group(UI_BrainMonitor_3DScene.GROUP):
		view.core_plates.show_or_hide()


var _show_or_hide_queued: bool = false


## Connections changed: a core area may be in use now, or not any more.
func queue_show_or_hide(_changed: Variant = null) -> void:
	if not _show_or_hide_queued:
		_show_or_hide_queued = true
		show_or_hide.call_deferred()


func show_or_hide() -> void:
	_show_or_hide_queued = false
	if not is_inside_tree() or not _can_apply_core_cluster_layout():
		return
	var changed := false
	for area: AbstractCorticalArea in _collect_present_core_cluster_areas_ordered():
		if is_shown(area) == _scene.has_cortical_area_visualization(area.cortical_ID):
			continue
		changed = true
		if is_shown(area):
			_scene._add_cortical_area(area)
		else:
			_scene._remove_cortical_area(area)
	if changed:
		_schedule_core_cluster_layout_refresh()
		_scene.framing.keep_in_frame()
		_scene.circuit_boxes.request_arrange()


func is_core_plate_shown() -> bool:
	return _core_cluster_plate != null and is_instance_valid(_core_cluster_plate) and _core_cluster_plate.visible


func _can_apply_core_cluster_layout() -> bool:
	return _scene._monitor_is_root_scene()


func _find_power_core_area_in_cache() -> AbstractCorticalArea:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if ca is AbstractCorticalArea and AbstractCorticalArea.is_power_area((ca as AbstractCorticalArea).cortical_ID):
			return ca as AbstractCorticalArea
	return null


func _find_core_area_by_special_name(special_name: String) -> AbstractCorticalArea:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return null
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if ca is AbstractCorticalArea:
			var a := ca as AbstractCorticalArea
			if AbstractCorticalArea.get_special_core_area_name(a.cortical_ID) == special_name:
				return a
	return null


func _collect_present_core_cluster_areas_ordered() -> Array[AbstractCorticalArea]:
	var out: Array[AbstractCorticalArea] = []
	for row_name in AbstractCorticalArea.CORE_CLUSTER_ROW_ORDER:
		var ca := _find_core_area_by_special_name(row_name)
		if ca != null:
			out.append(ca)
	return out


func _schedule_core_cluster_layout_refresh() -> void:
	if _core_cluster_layout_refresh_pending:
		return
	_core_cluster_layout_refresh_pending = true
	call_deferred("_deferred_refresh_core_cluster_layout")


func _deferred_refresh_core_cluster_layout() -> void:
	_core_cluster_layout_refresh_pending = false
	_refresh_core_cluster_layout()


func _on_power_core_area_coordinates_changed(_new_pos: Vector3i) -> void:
	_schedule_core_cluster_layout_refresh()


## Modulator membership depends on current_parent_region, which the cache may link after the viz is created.
func _on_modulator_parent_region_updated(_old_region, _new_region) -> void:
	_schedule_core_cluster_layout_refresh()


## Places non-power reserved cores on a fixed row relative to power and lays out the modulator trigger row; updates binder plates. Only power coords come from FEAGI.
func _refresh_core_cluster_layout() -> void:
	var power: AbstractCorticalArea = _find_power_core_area_in_cache() if _can_apply_core_cluster_layout() else null
	if power != null:
		for row_name in AbstractCorticalArea.CORE_CLUSTER_ROW_ORDER:
			if row_name == "power":
				continue
			var slave := _find_core_area_by_special_name(row_name)
			if slave == null:
				continue
			var pos := AbstractCorticalArea.core_cluster_computed_feagi_position(slave.cortical_ID, power.coordinates_3D)
			# Only the picture: the cache keeps FEAGI's own number, which the next edit sends back.
			var slave_viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(slave.cortical_ID))
			if slave_viz != null and is_instance_valid(slave_viz):
				slave_viz.set_new_position(pos)
	# Modulator trigger row: visual positions only (cache keeps stored coordinates).
	var mod_layout: Dictionary = _modulator_row_layout()
	if mod_layout.size() != _last_logged_modulator_row_count:
		_last_logged_modulator_row_count = mod_layout.size()
		print("[MOD-ROW] region=%s root=%s members=%d plate=%s" % [
			String(_scene._representing_region.region_ID) if _scene._representing_region != null else "none",
			str(_can_apply_core_cluster_layout()),
			mod_layout.size(),
			"core" if _can_apply_core_cluster_layout() else "own"])
	for mod_id in mod_layout.keys():
		var mod_viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(mod_id))
		if mod_viz != null and is_instance_valid(mod_viz):
			mod_viz.set_new_position(mod_layout[mod_id])
	call_deferred("_update_core_cluster_plate_transform")


## Where [param area] is drawn, in FEAGI's coordinates: the core areas stand in a row beside Brain Power, whatever their own number says.
func stands_at(area: AbstractCorticalArea) -> Vector3i:
	if AbstractCorticalArea.is_core_cluster_slaved_to_power_layout(area.cortical_ID) and _can_apply_core_cluster_layout():
		var power := _find_power_core_area_in_cache()
		if power != null:
			return AbstractCorticalArea.core_cluster_computed_feagi_position(area.cortical_ID, power.coordinates_3D)
	return area.coordinates_3D


## MODULATOR areas that are direct children of the region this monitor represents, without those that stand in a circuit.
func _collect_modulator_row_areas() -> Array[AbstractCorticalArea]:
	var out: Array[AbstractCorticalArea] = []
	if _scene._representing_region == null or FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return out
	for ca in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		var a := ca as AbstractCorticalArea
		if a != null and a.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR and _scene.upkeep.is_area_direct_child_of_representing_region(a) \
				and IOPlatesLib.circuit_of_area(a.cortical_ID) == &"":
			out.append(a)
	return out


## Visual FEAGI positions of the modulator row (id -> Vector3i, sorted by ID). Power-anchored on the root monitor when a power core exists, else anchored at the first modulator.
func _modulator_row_layout() -> Dictionary:
	var stored: Dictionary = {}
	for a in _collect_modulator_row_areas():
		stored[a.cortical_ID] = a.coordinates_3D
	if stored.is_empty():
		return stored
	var power: AbstractCorticalArea = _find_power_core_area_in_cache() if _can_apply_core_cluster_layout() else null
	var last := "power"
	for area in _collect_present_core_cluster_areas_ordered():
		var core := AbstractCorticalArea.get_special_core_area_name(area.cortical_ID)
		if is_shown(area) and core != "death": # that one stands to the left of the power area
			last = core
	return AbstractCorticalArea.modulator_row_layout(stored, power.coordinates_3D if power != null else null, last)


func _create_row_plate(plate_name: String) -> MeshInstance3D:
	var plate := MeshInstance3D.new()
	plate.name = plate_name
	plate.mesh = BoxMesh.new()
	plate.material_override = SceneStyle.make_solid_material(SceneStyle.BASE_COLOR)
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	SceneStyle.put_on_ground_layer(plate)
	_scene._node_3D_root.add_child(plate)
	return plate


## Sizes and places a row plate under [param areas]' volumes; hidden when fewer than [param min_members] have a volume.
func _fit_row_plate(plate: MeshInstance3D, areas: Array, min_members: int) -> void:
	var xs: Array[float] = []
	var zs: Array[float] = []
	var ys: Array[float] = []
	for ca in areas:
		var viz := _scene.get_cortical_area_visualization(String((ca as AbstractCorticalArea).cortical_ID))
		if viz == null or not is_instance_valid(viz):
			continue
		var gp: Vector3 = viz.get_volume_world_center()
		xs.append(gp.x)
		zs.append(gp.z)
		ys.append(gp.y)
	if xs.size() < min_members or xs.is_empty():
		plate.visible = false
		return
	var min_x: float = xs[0]
	var max_x: float = xs[0]
	var min_z: float = zs[0]
	var max_z: float = zs[0]
	var sum_y: float = ys[0]
	for i in range(1, xs.size()):
		min_x = minf(min_x, xs[i])
		max_x = maxf(max_x, xs[i])
		min_z = minf(min_z, zs[i])
		max_z = maxf(max_z, zs[i])
		sum_y += ys[i]
	var cy: float = sum_y / float(ys.size())
	const pad: float = 3.0
	const min_span: float = 6.0
	var width: float = maxf(max_x - min_x + pad * 2.0, min_span)
	var depth: float = maxf(max_z - min_z + pad * 2.0, min_span)
	var height: float = 0.4
	var mesh := plate.mesh as BoxMesh
	if mesh != null:
		mesh.size = Vector3(width, height, depth)
	plate.global_position = Vector3((min_x + max_x) * 0.5, cy - 1.8, (min_z + max_z) * 0.5)
	plate.visible = true


func _ensure_core_cluster_plate() -> void:
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		return
	_core_cluster_plate = _create_row_plate("CoreClusterBinderPlate")


func _ensure_modulator_plate() -> void:
	if _modulator_plate != null and is_instance_valid(_modulator_plate):
		return
	_modulator_plate = _create_row_plate("ModulatorRowPlate")


## Root: the core plate spans the core row plus the modulator row. Subregion tab: its own modulator row gets a separate plate.
func _update_core_cluster_plate_transform() -> void:
	_update_core_cluster_plate_transform_inner()
	_scene.io_plates.place_unassigned_pair_by_core_plate()


func _update_core_cluster_plate_transform_inner() -> void:
	if _scene._node_3D_root == null:
		return
	var modulators: Array[AbstractCorticalArea] = _collect_modulator_row_areas()
	if _can_apply_core_cluster_layout():
		if _modulator_plate != null and is_instance_valid(_modulator_plate):
			_modulator_plate.visible = false
		_ensure_core_cluster_plate()
		var members: Array = _collect_present_core_cluster_areas_ordered()
		members.append_array(modulators)
		_fit_row_plate(_core_cluster_plate, members, 1)
		return
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		_core_cluster_plate.visible = false
	if modulators.is_empty():
		if _modulator_plate != null and is_instance_valid(_modulator_plate):
			_modulator_plate.visible = false
		return
	_ensure_modulator_plate()
	_fit_row_plate(_modulator_plate, modulators, 1)


func _teardown_core_cluster_plate() -> void:
	if _core_cluster_plate != null and is_instance_valid(_core_cluster_plate):
		_core_cluster_plate.queue_free()
	_core_cluster_plate = null
	if _modulator_plate != null and is_instance_valid(_modulator_plate):
		_modulator_plate.queue_free()
	_modulator_plate = null
