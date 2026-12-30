extends Node
class_name UI_BrainMonitor_AreaNames
## Names of areas and circuits in one 3D scene: which ones show, how large they are, and where they go so that they do not cover each other.
## While the camera moves, the names that show follow it. The full layout runs when it stops, see [method _update_area_name_labels].

const SceneLabel3DLib = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_SceneLabel3D.gd")
const AreaNameLabelVisibility = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelVisibility.gd")
const AreaNameLabelLayout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const AreaNameEntryMath = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameEntryMath.gd")

## An area that fired within this many seconds ranks above quiet areas when titles compete for space.
const AREA_NAME_FIRING_WINDOW_SEC: float = 1.0
## Stop delay, view margins and per-frame caps for the area-name layout (see [method _update_area_name_labels]).
## The camera counts as stopped this long after its key last changed; the full layout runs then.
const NAME_STOP_DELAY_MSEC: int = 150
## An area enters the view on touching it and leaves only once it is this far clear of it, so an edge area does not flicker.
const NAME_VIEW_LEAVE_MARGIN_PX: float = 48.0
## Exact measures (8-corner projection plus text size) per moving frame for names waiting to be placed. The rest wait for later frames.
const NAME_ENTRANT_EXAMINE_CAP: int = 64
## Placements per moving frame; entrants beyond it are carried to the next frame.
const NAME_ENTRANT_PLACEMENT_CAP: int = 24
var _name_tick_hidden: bool = false
## The camera key of the last tick, and whether the camera is moving (its key changed within [constant NAME_STOP_DELAY_MSEC]).
var _cam_key: PackedFloat64Array = PackedFloat64Array()
var _cam_key_valid: bool = false
var _cam_last_move_msec: int = 0
var _cam_moving: bool = false
## A full layout is due (an input changed). It runs when the camera is still.
var _name_layout_dirty: bool = true
var _name_layout_ran: bool = false
var _in_name_layout: bool = false
## Cache of every area drawn here, in parallel arrays; rebuilt when the set changes, one entry re-read when an area reports a change.
var _geo_full_dirty: bool = true
var _geo_rebuilt: bool = false
var _geo_dirty: Dictionary = {}
var _geo_refreshed: Array = []
var _geo_vizs: Array = []
var _geo_index: Dictionary = {}
var _geo_center: PackedVector3Array = PackedVector3Array()
var _geo_radius: PackedFloat32Array = PackedFloat32Array()
var _geo_has_title: PackedByteArray = PackedByteArray()
var _geo_in_view: PackedByteArray = PackedByteArray()
var _applied_title_pixel_size: float = 0.0
## Renderers that need the camera pass: a far-small outline boost, or a visible name the layout does not own (instance id -> renderer).
## Everything else is left alone while the camera moves.
var _cam_work: Dictionary = {}
## Renderers whose label still has distance to cover toward its target (instance id -> renderer).
var _converging: Dictionary = {}
## Inputs polled cheaply every frame (see [method _poll_scene_name_inputs]).
var _name_selection_connected: bool = false
var _name_selected_dirty: bool = true
var _name_selected_ids: Dictionary = {}
var _name_always_ids: Dictionary = {}
var _name_always_hash: int = 0
var _name_always_new: Array = []
var _name_scene_sig: float = 0.0
var _name_hosted_count: int = -1
var _name_viz_count: int = -1
## Moving-camera bookkeeping: names without a slot that are in view (label id -> [viz, counted in a group]), and so on.
var _nm_waiting: Dictionary = {}
var _nm_fresh: Array = []
var _nm_cursor: int = 0
var _nm_entered: Array = []
var _nm_left: Array = []
var _nm_group_of: Dictionary = {}
var _nm_groups: Dictionary = {}
var _nm_plate_ids: Dictionary = {}
var _nm_last_placed: int = 0
## The names shown now, flattened for the per-frame follow pass: keys, areas, labels, slots, and the 8 world corners of
## each area's box (so a whole frame projects with one native transform). Rebuilt when the shown set or a box changes.
var _nm_follow_dirty: bool = true
var _nm_f_keys: Array = []
var _nm_f_vizs: Array = []
var _nm_f_slots: PackedInt32Array = PackedInt32Array()
var _nm_f_corners: PackedVector3Array = PackedVector3Array()
## Screen rects of the shown names, as placed by the last follow pass (used as occupied space for entrants).
var _nm_f_rects: Array = []
## Label id -> on-screen size per pixel of unit distance, and the same for group labels. Cached from the last measure.
var _name_size_units: Dictionary = {}
var _name_group_size_units: Dictionary = {}
var _name_prev_context_id: StringName = &""
## Cortical ids connected to the areas in [member _name_always_ids]. Their names show where they fit.
var _name_connected_ids: Dictionary = {}
## Label instance id -> { viz, label } for every title the layout currently owns (offset or hidden).
var _name_layout_active: Dictionary = {}
## Label instance id -> slot held last layout. Keeps a title where it is while that spot stays free.
var _name_layout_prev_slots: Dictionary = {}
## Group labels ("12 input areas"): one Label3D per group key, reused between layouts and freed with this view.
var _area_group_labels: Dictionary = {}
var _area_group_prev_slots: Dictionary = {}
var _name_title_pixel_size: float = 0.0
## Cortical ids of the selected areas. Their names are never hidden by the layout.
const NAMES_FOR_SELECTED_MAX: int = 12 ## With more selected, their names show only where they fit
const OWN_VIEW_NAME_SCALE: float = 0.55
const AREA_GROUP_LABEL_COLOR: Color = _scene.SceneStyle.COUNT_LABEL_COLOR
## Above this many pooled group labels, the ones that are hidden get freed.
const AREA_GROUP_POOL_LIMIT: int = 32

var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "AreaNames"
	_scene = scene


## Label3D pixel_size that draws an area or region title at the Circuits / Inputs / Outputs font size.
## fixed_size titles grow with viewport height, so the world scale shrinks to hold that cap.
func _title_pixel_size_matching_top_bar(viewport: Viewport) -> float:
	var scale_here: float = 1.0 if _scene._monitor_is_root_scene() or _scene._isolated_cortical_area != null else OWN_VIEW_NAME_SCALE
	return _top_bar_title_pixel_size(viewport) * scale_here


func _top_bar_title_pixel_size(viewport: Viewport) -> float:
	if viewport == null:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var height: float = float(viewport.size.y)
	if height <= 1.0:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var header_px: float = SceneLabel3DLib.TOP_BAR_HEADER_FONT_PX
	if BV != null and BV.UI != null and BV.UI.theming.loaded_theme != null:
		var theme: Theme = BV.UI.theming.loaded_theme
		if theme.has_font_size(&"font_size", &"Label_Header"):
			header_px = float(theme.get_font_size(&"font_size", &"Label_Header"))
	var fov_deg: float = SceneLabel3DLib.REFERENCE_VERTICAL_FOV_DEG
	var keep_height: bool = true
	if _scene._pancake_cam != null:
		fov_deg = _scene._pancake_cam.fov
		keep_height = _scene._pancake_cam.keep_aspect == Camera3D.KEEP_HEIGHT
	var aspect: float = float(viewport.size.x) / height
	var vertical_fov: float = SceneLabel3DLib.vertical_fov_degrees(fov_deg, keep_height, aspect)
	var visual_scale: float = SceneLabel3DLib.visual_scale_for_screen_px(header_px, vertical_fov, height)
	if visual_scale <= 0.0:
		return SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	return visual_scale / float(SceneLabel3DLib.FONT_SIZE)


## Scene camera tick plus the area-name layout. Runs once per frame, after the camera has moved (process priority).
##
## What it does each frame, in order:
## 1. Compares a camera key (camera transform, projection, viewport size, title font size). Any change is a move: the user,
##    the intro, auto-frame, a CameraShot animation and a single direct write all count. Nothing here relies on camera_user_moved.
## 2. On a move, or for areas whose own inputs changed, runs the per-area camera work (the renderers' far-small outline
##    boost and the label target of labels the layout does not own), then steps the labels that are still converging.
## 3. Names. While the camera is still, a full layout runs when an input changed (see [method on_area_layout_inputs_changed]
##    and [method _poll_scene_name_inputs]). While it moves, shown names stay where they are (their world point follows
##    their area), names for areas entering the view are added where they fit, and the full layout runs once
##    [constant NAME_STOP_DELAY_MSEC] after the camera stops.
## This function never writes [member Label3D.visible]. The cortical area does, from should_show and layout_hidden.
func _update_area_name_labels(delta: float = 0.0) -> void:
	if _scene._pancake_cam == null or not _scene._pancake_cam.current:
		return
	if not _scene.is_visible_in_tree():
		_name_tick_hidden = true
		return
	var viewport := _scene._pancake_cam.get_viewport()
	if viewport == null:
		return
	var now_msec: int = Time.get_ticks_msec()
	if _name_tick_hidden:
		# Shown again after being hidden: nothing was tracked meanwhile, so redo everything once.
		_name_tick_hidden = false
		_cam_key_valid = false
		_geo_full_dirty = true
		_name_layout_dirty = true
	_connect_name_selection_signals()
	_notify_area_name_inputs_changed(_scene.scene_pointer.mouse_context_cortical_id)
	_scene.framing.fit_clip_planes()
	var title_pixel_size := _title_pixel_size_matching_top_bar(viewport)
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var key := _camera_key(vp_size, title_pixel_size)
	var cam_moved: bool = (not _cam_key_valid) or key != _cam_key
	if cam_moved:
		_cam_key = key
		_cam_key_valid = true
		_cam_last_move_msec = now_msec
		_cam_moving = true
	elif _cam_moving and now_msec - _cam_last_move_msec >= NAME_STOP_DELAY_MSEC:
		_cam_moving = false
		_name_layout_dirty = true # one full layout once the camera has stopped
	_name_title_pixel_size = title_pixel_size
	if _geo_full_dirty:
		_rebuild_name_geometry()
	var geo_changed: bool = _refresh_dirty_name_geometry()
	_poll_scene_name_inputs(title_pixel_size)
	if cam_moved or _geo_rebuilt:
		_geo_rebuilt = false
		_camera_pass_all(title_pixel_size, vp_size)
	elif geo_changed:
		_camera_pass_dirty(vp_size)
	_step_converging_labels(delta)
	if cam_moved or _name_layout_dirty:
		_apply_region_title_pixel_size(title_pixel_size * SceneLabel3DLib.REGION_TITLE_SCALE) # a plate built since the last pass still has another size
		_separate_region_titles()
	if _cam_moving and _name_layout_ran:
		_moving_names_step(viewport, vp_size)
	elif _name_layout_dirty:
		_name_layout_dirty = false
		_run_full_name_layout(viewport)


## Cheap per-frame key of everything the on-screen size and place of a name depends on, besides the areas themselves.
func _camera_key(vp_size: Vector2, title_pixel_size: float) -> PackedFloat64Array:
	var key := PackedFloat64Array()
	var xf: Transform3D = _scene._pancake_cam.global_transform
	for v in [xf.origin, xf.basis.x, xf.basis.y, xf.basis.z]:
		key.append(v.x)
		key.append(v.y)
		key.append(v.z)
	key.append_array(PackedFloat64Array([
		float(_scene._pancake_cam.projection), _scene._pancake_cam.fov, _scene._pancake_cam.size, float(_scene._pancake_cam.keep_aspect),
		vp_size.x, vp_size.y, title_pixel_size,
	]))
	return key


#region Area geometry cache
## Called by a cortical area when an input of the name layout changed: its body moved or resized, its title text changed,
## a focus arrow holds or released its title, or its label went back to the renderer rule.
## Only this area is re-read; the full layout waits for the camera to be still.
func on_area_layout_inputs_changed(viz: UI_BrainMonitor_CorticalArea) -> void:
	if viz == null:
		return
	_geo_dirty[viz.get_instance_id()] = viz
	if not _in_name_layout:
		_name_layout_dirty = true


## Rebuilds the cache of every area drawn here (the scene's own, the Outputs-plate copies and those hosted on region plates).
func _rebuild_name_geometry() -> void:
	_geo_full_dirty = false
	_geo_dirty.clear()
	var seen: Dictionary = {}
	var vizs: Array = []
	for viz in _scene._all_cortical_visualizations():
		if viz != null and is_instance_valid(viz) and not seen.has(viz.get_instance_id()):
			seen[viz.get_instance_id()] = true
			vizs.append(viz)
	for region_viz in _scene._brain_region_visualizations_by_ID.values():
		if region_viz == null or not is_instance_valid(region_viz) or region_viz.get("_cortical_area_visualizations") == null:
			continue
		for cortical_viz in region_viz._cortical_area_visualizations.values():
			if cortical_viz != null and is_instance_valid(cortical_viz) and not seen.has(cortical_viz.get_instance_id()):
				seen[cortical_viz.get_instance_id()] = true
				vizs.append(cortical_viz)
	_geo_vizs = vizs
	_cam_work.clear()
	_applied_title_pixel_size = 0.0 # new areas start at the default title size: the next camera pass writes it to all
	_geo_rebuilt = true
	_geo_index.clear()
	var n: int = vizs.size()
	_geo_center.resize(n)
	_geo_radius.resize(n)
	_geo_has_title.resize(n)
	_geo_in_view.resize(n)
	_geo_in_view.fill(0)
	for i in range(n):
		_geo_index[(vizs[i] as Object).get_instance_id()] = i
		_read_name_geometry(i)
	_name_layout_dirty = true
	_nm_reset_waiting()


## Reads one area's centre, bounding radius and whether it has a title into the cache.
func _read_name_geometry(i: int) -> void:
	var viz: UI_BrainMonitor_CorticalArea = _geo_vizs[i] # valid: the cache was just built, or the area just reported a change
	var box: AABB = viz.drawn_world_aabb()
	_geo_center[i] = box.get_center()
	_geo_radius[i] = box.size.length() * 0.5
	var label: Label3D = viz.get_area_name_label()
	_geo_has_title[i] = 1 if (label != null and label.text != "" and UI_BrainMonitor_CorticalArea.friendly_name_label_should_show(viz.cortical_area)) else 0
	_register_camera_work(viz)


## Puts each of the area's renderers in the camera-work set, or takes it out, by what it needs now.
func _register_camera_work(viz: UI_BrainMonitor_CorticalArea) -> void:
	var dda: Variant = viz._dda_renderer
	if dda != null:
		_register_renderer_camera_work(dda)
	var dp: Variant = viz._directpoints_renderer
	if dp != null:
		_register_renderer_camera_work(dp)


func _register_renderer_camera_work(renderer: Object) -> void:
	var id: int = renderer.get_instance_id()
	if renderer.bv_camera_work_needed():
		_cam_work[id] = renderer
	else:
		_cam_work.erase(id)


## Re-reads the areas that reported a change. An area the cache does not know yet means the set changed: rebuild.
## Returns true when any area was re-read (the camera pass then refreshes just those).
func _refresh_dirty_name_geometry() -> bool:
	if _geo_dirty.is_empty():
		return false
	if _geo_full_dirty:
		return true
	_geo_refreshed.clear()
	for id in _geo_dirty.keys():
		var viz: Variant = _geo_dirty[id]
		if viz == null or not is_instance_valid(viz):
			continue
		if not _geo_index.has(id):
			_geo_full_dirty = true
			_geo_dirty.clear()
			_rebuild_name_geometry()
			return true
		var i: int = _geo_index[id]
		_read_name_geometry(i)
		_geo_refreshed.append(viz)
		_nm_follow_dirty = true
	_geo_dirty.clear()
	return not _geo_refreshed.is_empty()


const FEW_LOOSE_AREAS: int = 3 ## So many are named instead of counted. Without a plate they never are counted.

## True once for each cortical area added, removed or re-hosted: the cache is rebuilt at the next tick.
func _mark_name_geometry_membership_changed() -> void:
	_geo_full_dirty = true
	_name_layout_dirty = true
	_nm_follow_dirty = true


#region Camera pass
## A box around every area drawn here, a little larger than they are. Empty before the first layout.
func rough_bounds() -> AABB:
	var from := Vector3.INF
	var to := -Vector3.INF
	for i in _geo_center.size():
		if _geo_radius[i] > 0.0:
			var reach := Vector3.ONE * _geo_radius[i]
			from = from.min(_geo_center[i] - reach)
			to = to.max(_geo_center[i] + reach)
	return AABB(from, to - from) if from.x <= to.x else AABB()


## Camera work for the areas that need it, and the title size for every area when it moved (a FOV tween or a new view size).
func _camera_pass_all(title_pixel_size: float, vp_size: Vector2) -> void:
	var cam_pos: Vector3 = _scene._pancake_cam.global_position
	var apply_pixel_size: bool = title_pixel_size > 0.0 and (_applied_title_pixel_size <= 0.0 or absf(title_pixel_size - _applied_title_pixel_size) / _applied_title_pixel_size > 0.02)
	if apply_pixel_size:
		_applied_title_pixel_size = title_pixel_size
		for viz in _geo_vizs:
			if viz != null and is_instance_valid(viz):
				_apply_title_pixel_size(viz, title_pixel_size)
		_apply_region_title_pixel_size(title_pixel_size * SceneLabel3DLib.REGION_TITLE_SCALE)
	for id in _cam_work.keys():
		var renderer: Variant = _cam_work[id]
		if renderer == null or not is_instance_valid(renderer):
			_cam_work.erase(id)
			continue
		if not renderer.is_inside_tree():
			continue # between two parents
		if renderer.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[id] = renderer


## Everything drawn on a plate with a large title: circuits, and the input/output plates of the root scene.
func _titled_plates() -> Array:
	var plates: Array = _scene._brain_region_visualizations_by_ID.values() + _scene.io_plates.io_plate_pairs.filter(func(pair: Variant) -> bool: return is_instance_valid(pair) and not pair.is_circuit_io())
	var external: Variant = _scene.io_plates.external_io_plates # in a circuit's own view
	if is_instance_valid(external) and external.visible:
		plates.append(external)
	return plates


## Moves circuit titles down the screen just far enough that none covers another. The upper title stays put.
func _separate_region_titles() -> void:
	var cam: Camera3D = _scene._pancake_cam
	var rows: Array = []
	for region_viz in _titled_plates():
		if region_viz == null or not is_instance_valid(region_viz) or not region_viz.has_method("set_region_title_nudge_px"):
			continue
		region_viz.set_title_behind_wall(_is_behind_a_wall(region_viz, cam.global_position))
		if not region_viz.fade_title_with_distance(cam):
			continue # nobody makes room for a name that is not there
		var home: Rect2 = region_viz.get_region_title_home_screen_rect(cam)
		if home.size != Vector2.ZERO:
			rows.append([region_viz, home])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return (a[1] as Rect2).position.y < (b[1] as Rect2).position.y)
	var placed: Array[Rect2] = []
	for row in rows:
		var rect: Rect2 = row[1]
		var moved: bool = true
		while moved:
			moved = false
			for other in placed:
				if rect.intersects(other):
					rect.position.y = other.end.y + 0.5
					moved = true
		placed.append(rect)
		row[0].set_region_title_nudge_px(rect.position.y - (row[1] as Rect2).position.y, cam)


## Is the front left corner of [param plate], where its name stands, hidden by the back wall of another circuit?
func _is_behind_a_wall(plate: UI_BrainMonitor_BrainRegion3D, eye: Vector3) -> bool:
	var corner: Vector3 = plate.title_corner()
	for other in _scene._brain_region_visualizations_by_ID.values():
		if other == null or not is_instance_valid(other) or other == plate or other.inside() == null:
			continue
		var box: AABB = other.circuit_box()
		box.position += other.global_position
		if eye.z <= box.position.z or corner.z >= box.position.z:
			continue
		var at: Vector3 = eye.lerp(corner, (eye.z - box.position.z) / (eye.z - corner.z))
		if at.x > box.position.x and at.x < box.end.x and at.y > box.position.y and at.y < box.end.y:
			return true
	return false


## Camera work for just the areas whose inputs changed.
func _camera_pass_dirty(vp_size: Vector2) -> void:
	var cam_pos: Vector3 = _scene._pancake_cam.global_position
	for viz in _geo_refreshed:
		if viz == null or not is_instance_valid(viz):
			continue
		_apply_title_pixel_size(viz, _name_title_pixel_size)
		var dda: Variant = viz._dda_renderer
		if dda != null and dda.bv_camera_work_needed() and dda.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[dda.get_instance_id()] = dda
		var dp: Variant = viz._directpoints_renderer
		if dp != null and dp.bv_camera_work_needed() and dp.bv_refresh_for_camera(cam_pos, vp_size):
			_converging[dp.get_instance_id()] = dp


## Keeps one area's title at the top-bar size, skipping sub-2% changes so a FOV tween does not rebuild every title mesh each frame.
func _apply_title_pixel_size(viz: UI_BrainMonitor_CorticalArea, title_pixel_size: float) -> void:
	if title_pixel_size <= 0.0:
		return
	var dda: Variant = viz._dda_renderer
	if dda != null:
		_set_label_pixel_size(dda._friendly_name_label, title_pixel_size)
	var dp: Variant = viz._directpoints_renderer
	if dp != null:
		_set_label_pixel_size(dp._friendly_name_label, title_pixel_size)


func _set_label_pixel_size(label: Label3D, title_pixel_size: float) -> void:
	if label == null or label.text == "":
		return
	var current: float = label.pixel_size
	if current <= 0.0 or absf(current - title_pixel_size) / current > 0.02:
		label.pixel_size = title_pixel_size


## One smoothing step for each label still converging on its target. A label drops out of the set once it has arrived.
func _step_converging_labels(delta: float) -> void:
	if _converging.is_empty():
		return
	for id in _converging.keys():
		var renderer: Variant = _converging[id]
		if renderer == null or not is_instance_valid(renderer) or not renderer.bv_step_label_lerp(delta):
			_converging.erase(id)


## Size circuit names are drawn at right now, for one that is made later. 0 before the first layout.
func region_title_pixel_size() -> float:
	return _applied_title_pixel_size * SceneLabel3DLib.REGION_TITLE_SCALE


func _apply_region_title_pixel_size(title_pixel_size: float, tolerance: float = 0.02) -> void:
	for region_viz in _titled_plates():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("apply_region_title_pixel_size"):
			region_viz.apply_region_title_pixel_size(title_pixel_size, tolerance)


#region Scene-level layout inputs
## Hooks the selection system once: a selection change is an input of the name layout.
func _connect_name_selection_signals() -> void:
	if _name_selection_connected or BV == null or BV.UI == null or BV.UI.selection_system == null:
		return
	_name_selection_connected = true
	var sel = BV.UI.selection_system
	sel.highlighted_cortical_area_added.connect(_on_name_selection_changed)
	sel.highlighted_cortical_area_removed.connect(_on_name_selection_changed)
	_name_selected_dirty = true


func _on_name_selection_changed(area: AbstractCorticalArea) -> void:
	_name_selected_dirty = true
	if area != null and area.UI_is_highlighted:
		_scene.circuit_boxes.swap_in_selected(area.cortical_ID)
	if area != null:
		_scene.circuit_boxes.show_selection_of(area.cortical_ID)


## Selected cortical ids, rebuilt only after a selection change.
func _selected_area_name_ids_cached() -> Dictionary:
	if _name_selected_dirty:
		_name_selected_dirty = false
		_name_selected_ids = _selected_area_name_ids()
	return _name_selected_ids


## Inputs that are not a single area's: the mouse-context id, pointer hover, selection, plate visibility, region titles,
## the region and hosted-area set. Each has a cheap per-frame compare (a few values; the region loop is per region, not per
## area), so there is no per-area scan. A change marks the full layout dirty, or, while the camera moves, changes only
## the affected names (see [method _moving_names_step]).
func _poll_scene_name_inputs(title_pixel_size: float) -> void:
	var always_ids: Dictionary = {}
	for id in _real_hover_area_ids().keys():
		always_ids[id] = true
	if _scene.scene_pointer.mouse_context_cortical_id != &"":
		always_ids[_scene.scene_pointer.mouse_context_cortical_id] = true
	for id in _selected_area_name_ids_cached().keys():
		always_ids[id] = true
	if always_ids.hash() != _name_always_hash or always_ids.size() != _name_always_ids.size():
		_name_always_new = []
		for id in always_ids.keys():
			if not _name_always_ids.has(id):
				_name_always_new.append(id)
		_name_always_ids = always_ids
		_name_always_hash = always_ids.hash()
		_name_connected_ids = _collect_connected_name_ids(always_ids)
		if not _cam_moving:
			_name_layout_dirty = true
	# Plate visibility, and the region frames: titles and the set of areas they host.
	var sig: float = (1.0 if (_scene.core_plates._core_cluster_plate != null and is_instance_valid(_scene.core_plates._core_cluster_plate) and _scene.core_plates._core_cluster_plate.visible) else 0.0)
	sig += (2.0 if (_scene.core_plates._modulator_plate != null and is_instance_valid(_scene.core_plates._modulator_plate) and _scene.core_plates._modulator_plate.visible) else 0.0)
	var hosted: int = 0
	for region_viz in _titled_plates():
		if region_viz == null or not is_instance_valid(region_viz):
			continue
		var region_label: Variant = region_viz.get("_region_name_label")
		if is_instance_valid(region_label) and region_label is Label3D:
			var rl := region_label as Label3D
			sig += rl.global_position.dot(Vector3(2.3, 1.1, 5.9)) + float(rl.text.hash() % 997) + (1.0 if rl.visible else 0.0)
		if region_viz.get("_cortical_area_visualizations") != null:
			hosted += region_viz._cortical_area_visualizations.size()
	if hosted != _name_hosted_count:
		_name_hosted_count = hosted
		_geo_full_dirty = true
	var viz_count: int = _scene._cortical_visualizations_by_ID.size() + _scene._cortical_visualization_twins_by_ID.size() + _scene._brain_region_visualizations_by_ID.size()
	if viz_count != _name_viz_count:
		_name_viz_count = viz_count
		_geo_full_dirty = true
	if sig != _name_scene_sig:
		_name_scene_sig = sig
		_name_layout_dirty = true


## The full layout over every area that has a title. Runs when the camera is still and an input changed, once
## [constant NAME_STOP_DELAY_MSEC] after the camera stops, and the first time there is anything to lay out.
func _run_full_name_layout(viewport: Viewport) -> void:
	var candidates: Array = []
	for i in range(_geo_vizs.size()):
		if _geo_has_title[i] == 1:
			var viz: Variant = _geo_vizs[i]
			if viz != null and is_instance_valid(viz):
				candidates.append(viz)
	_name_always_new = []
	_scene.framing.fit_scene_floor()
	_in_name_layout = true
	_layout_area_name_labels(candidates, viewport)
	_in_name_layout = false
	_name_layout_ran = true
	_nm_follow_dirty = true
	_nm_sync_after_layout(viewport.get_visible_rect().size)


#region Names while the camera moves
## Forgets the moving-camera bookkeeping (the cache was rebuilt, so every index changed).
func _nm_reset_waiting() -> void:
	_nm_waiting.clear()
	_nm_fresh.clear()
	_nm_group_of.clear()
	_nm_cursor = 0


## After a full layout: which areas count as in view, which of them have no name (they wait to be retried), and which
## group each waiting area is counted in. Entering and leaving are then tracked against this.
func _nm_sync_after_layout(vp_size: Vector2) -> void:
	_nm_update_in_view(vp_size, true)
	_nm_waiting.clear()
	_nm_fresh.clear()
	_nm_group_of.clear()
	for gkey in _nm_groups.keys():
		for member in (_nm_groups[gkey]["members"] as Dictionary).keys():
			_nm_group_of[member] = gkey
	for i in range(_geo_vizs.size()):
		if _geo_has_title[i] == 0 or _geo_in_view[i] == 0:
			continue
		var viz_v: Variant = _geo_vizs[i]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_v
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _name_layout_prev_slots.has(key):
			continue
		_nm_waiting[key] = [viz, _nm_group_of.has(key)]


## Conservative in-view test for every titled area, in bulk: the bounding sphere (centre plus radius) against the viewport.
## An area enters on touching the view and leaves only when clear of it by [constant NAME_VIEW_LEAVE_MARGIN_PX], so one
## sitting on the edge does not flicker. With [param reset] the flags are rewritten from scratch (after a full layout).
## Fills [member _nm_entered] and [member _nm_left] with geometry indices.
func _nm_update_in_view(vp_size: Vector2, reset: bool = false) -> void:
	_nm_entered.clear()
	_nm_left.clear()
	var cam: Camera3D = _scene._pancake_cam
	var ortho: bool = cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var focal: float = AreaNameEntryMath.view_focal_px(ortho, cam.fov, cam.size, cam.keep_aspect == Camera3D.KEEP_HEIGHT, vp_size)
	AreaNameEntryMath.update_in_view(cam.global_transform.affine_inverse(), cam.near, ortho, focal, vp_size, _geo_center, _geo_radius, _geo_has_title, _geo_in_view, NAME_VIEW_LEAVE_MARGIN_PX, reset, _nm_entered, _nm_left)


## One frame of names while the camera moves. Shown names keep their state and follow their areas (their world point is
## pinned). Names for areas that enter the view, and the on-screen ones that were crowded out, are tried with add-only placement.
func _moving_names_step(viewport: Viewport, vp_size: Vector2) -> void:
	var cam: Camera3D = _scene._pancake_cam
	var waiting_changed: bool = false
	_nm_update_in_view(vp_size)
	for i in _nm_left:
		var viz_left: Variant = _geo_vizs[i]
		if viz_left == null or not is_instance_valid(viz_left):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_left
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _nm_waiting.erase(key):
			waiting_changed = true
		if _name_layout_prev_slots.erase(key):
			# Clear of the view: hide it like the full layout does for an area outside the view.
			viz.set_layout_hidden(true)
			viz.clear_name_layout_target()
			_nm_follow_dirty = true
	for i in _nm_entered:
		var viz_in: Variant = _geo_vizs[i]
		if viz_in == null or not is_instance_valid(viz_in):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_in
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var key: int = label.get_instance_id()
		if _name_layout_prev_slots.has(key) or _nm_waiting.has(key):
			continue
		_nm_waiting[key] = [viz, false]
		_nm_fresh.append(key)
		_nm_group_of[key] = _nm_group_key_for(viz)
	# Shown names follow their areas: each frame they are put at the same slot of the area's new screen rect.
	_nm_follow_shown(cam, vp_size)
	# Hover, selection and the inspector latch: only the affected names change now; the rest waits for the stop.
	if not _name_always_new.is_empty():
		var unit_px: float = _fixed_size_unit_px(cam, vp_size)
		for id in _name_always_new:
			var always_viz: UI_BrainMonitor_CorticalArea = _scene.get_cortical_area_visualization(String(id))
			if always_viz != null:
				if _force_show_name_moving(always_viz, cam, vp_size, unit_px):
					waiting_changed = true
		_name_always_new = []
	var placed_any: bool = false
	if not _nm_waiting.is_empty():
		var tried: Dictionary = _nm_try_waiting(cam, vp_size)
		if tried["placed"] > 0 or tried["counted_changed"]:
			waiting_changed = true
		placed_any = tried["placed"] > 0
	if waiting_changed or placed_any:
		_nm_update_group_counts()


## A name's size in pixels per (label pixel size x unit distance pixels). Pixel size shrinks as unit_px grows, so a title keeps
## its size on screen; storing it this way keeps it right if the title size changes while the camera moves.
static func _size_px_to_units(size_px: Vector2, pixel_size: float, unit_px: float) -> Vector2:
	return size_px / maxf(pixel_size * unit_px, 0.000001)


## Rebuilds the flat arrays the follow pass reads.
func _nm_rebuild_follow() -> void:
	_nm_follow_dirty = false
	_nm_f_keys.clear()
	_nm_f_vizs.clear()
	var slots := PackedInt32Array()
	var corners := PackedVector3Array()
	for key in _name_layout_prev_slots.keys():
		var info: Variant = _name_layout_active.get(key)
		if info == null or not _name_size_units.has(key):
			continue
		var viz_v: Variant = info["viz"]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var box: AABB = (viz_v as UI_BrainMonitor_CorticalArea).drawn_world_aabb()
		if box.size == Vector3.ZERO:
			continue
		_nm_f_keys.append(key)
		_nm_f_vizs.append(viz_v)
		slots.append(int(_name_layout_prev_slots[key]))
		for c in range(8):
			corners.append(box.get_endpoint(c))
	_nm_f_slots = slots
	_nm_f_corners = corners


## Puts every shown name at its slot of its area's screen rect for this frame's camera, so names follow their areas exactly
## (the same slot, gap and viewport clipping as the full layout, so the stop layout does not move them). All the boxes'
## corners go through one native transform. A box that crosses the near plane is measured exactly instead.
func _nm_follow_shown(cam: Camera3D, vp_size: Vector2) -> void:
	if _nm_follow_dirty:
		_nm_rebuild_follow()
	_nm_f_rects = []
	var n: int = _nm_f_keys.size()
	if n == 0:
		return
	var unit_px: float = _fixed_size_unit_px(cam, vp_size)
	var cs: PackedVector3Array = cam.global_transform.affine_inverse() * _nm_f_corners
	var near_z: float = cam.near + AreaNameEntryMath.NEAR_EPSILON
	var ortho: bool = cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var keep_height: bool = cam.keep_aspect == Camera3D.KEEP_HEIGHT
	var hx: float = vp_size.x * 0.5
	var hy: float = vp_size.y * 0.5
	var focal: float = AreaNameEntryMath.view_focal_px(ortho, cam.fov, cam.size, keep_height, vp_size)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var gap: float = AreaNameLabelLayout.GAP_PX
	for k in range(n):
		var viz_v: Variant = _nm_f_vizs[k]
		if viz_v == null or not is_instance_valid(viz_v):
			continue
		var viz: UI_BrainMonitor_CorticalArea = viz_v
		var key: int = _nm_f_keys[k]
		var label: Label3D = viz.get_area_name_label()
		if label == null:
			continue
		var size_px: Vector2 = (_name_size_units[key] as Vector2) * (label.pixel_size * unit_px)
		var base: int = k * 8
		var min_x: float = INF
		var min_y: float = INF
		var max_x: float = -INF
		var max_y: float = -INF
		var min_depth: float = INF
		var crossing: bool = false
		for j in range(8):
			var c: Vector3 = cs[base + j]
			var depth: float = -c.z
			if depth < near_z:
				crossing = true
				break
			min_depth = minf(min_depth, depth)
			var sx: float
			var sy: float
			if ortho:
				sx = hx + c.x * focal
				sy = hy - c.y * focal
			else:
				var inv_d: float = focal / depth
				sx = hx + c.x * inv_d
				sy = hy - c.y * inv_d
			min_x = minf(min_x, sx)
			max_x = maxf(max_x, sx)
			min_y = minf(min_y, sy)
			max_y = maxf(max_y, sy)
		var anchor: Rect2
		var depth_used: float
		if crossing:
			var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.drawn_world_aabb())
			if m["unplaced"] or not m["on_screen"]:
				continue
			anchor = m["anchor_rect_px"]
			depth_used = float(m["depth"])
			size_px = m["label_size_px"]
		else:
			anchor = Rect2(min_x, min_y, max_x - min_x, max_y - min_y).intersection(vp_rect)
			if anchor.size.x <= 0.0 or anchor.size.y <= 0.0:
				continue # outside the view; the leave test hides it once it is clear of the margin
			depth_used = min_depth
		var slot_center := Vector2(anchor.get_center().x, anchor.end.y + gap + size_px.y * 0.5)
		if _nm_f_slots[k] == AreaNameLabelLayout.SLOT_ABOVE:
			slot_center.y = anchor.position.y - gap - size_px.y * 0.5
		viz.set_name_layout_target(cam.project_position(slot_center, maxf(depth_used, near_z)))
		_nm_f_rects.append(Rect2(slot_center - size_px * 0.5, size_px))


## Hovered, selected or context area while the camera moves: its name is never hidden. Puts it in its default slot now.
## Returns true when it was waiting (so its group count changes).
func _force_show_name_moving(viz: UI_BrainMonitor_CorticalArea, cam: Camera3D, vp_size: Vector2, unit_px: float) -> bool:
	var label: Label3D = viz.get_area_name_label()
	if label == null or label.text == "":
		return false
	var key: int = label.get_instance_id()
	if _name_layout_prev_slots.has(key):
		viz.set_layout_hidden(false)
		return false
	var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.drawn_world_aabb())
	if m["unplaced"] or not m["on_screen"]:
		return false
	viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, m["default_center_px"], float(m["depth"])))
	if label.offset != Vector2.ZERO:
		label.offset = Vector2.ZERO
	viz.set_layout_hidden(false)
	_name_layout_active[key] = {"viz": viz, "label": label}
	_name_layout_prev_slots[key] = AreaNameLabelLayout.SLOT_BELOW
	_name_size_units[key] = _size_px_to_units(m["label_size_px"], label.pixel_size, unit_px)
	_nm_follow_dirty = true
	return _nm_waiting.erase(key)


## Tries up to [constant NAME_ENTRANT_EXAMINE_CAP] waiting names (newly entered first, then the rest in turn) with add-only
## placement against everything shown now. At most [constant NAME_ENTRANT_PLACEMENT_CAP] are placed; the others stay waiting
## and are offered again on a later frame. Returns { "placed": int, "counted_changed": bool }.
func _nm_try_waiting(cam: Camera3D, vp_size: Vector2) -> Dictionary:
	var result := {"placed": 0, "counted_changed": false}
	var unit_px: float = _fixed_size_unit_px(cam, vp_size)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var picks: Array = []
	var picked: Dictionary = {}
	while not _nm_fresh.is_empty() and picks.size() < NAME_ENTRANT_EXAMINE_CAP:
		var fresh_key: int = _nm_fresh.pop_front()
		if _nm_waiting.has(fresh_key) and not picked.has(fresh_key):
			picks.append(fresh_key)
			picked[fresh_key] = true
	if picks.size() < NAME_ENTRANT_EXAMINE_CAP:
		var all_keys: Array = _nm_waiting.keys()
		var total: int = all_keys.size()
		if _nm_cursor >= total:
			_nm_cursor = 0
		var steps: int = mini(total, NAME_ENTRANT_EXAMINE_CAP - picks.size())
		for s in range(steps):
			var k: int = all_keys[(_nm_cursor + s) % total]
			if not picked.has(k):
				picks.append(k)
				picked[k] = true
		_nm_cursor = (_nm_cursor + steps) % maxi(total, 1)
	var view := AreaNameEntryMath.view_of(cam, vp_size)
	var entrants: Array = []
	var measured: Dictionary = {}
	for key in picks:
		var wait: Array = _nm_waiting[key]
		var viz: Variant = wait[0]
		if viz == null or not is_instance_valid(viz):
			_nm_waiting.erase(key)
			continue
		var label: Label3D = viz.get_area_name_label()
		if label == null or label.text == "":
			_nm_waiting.erase(key)
			continue
		var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.drawn_world_aabb(), view)
		var counted: bool = not m["unplaced"] and m["on_screen"]
		if counted != wait[1]:
			wait[1] = counted
			result["counted_changed"] = true
		if not counted:
			continue
		var priority: int = _area_name_priority(viz, _name_always_ids.has(viz.cortical_area.cortical_ID))
		if priority == AreaNameLabelLayout.PRIORITY_COUNT_ONLY or (_names_crowded and priority == AreaNameLabelLayout.PRIORITY_OTHER):
			continue
		entrants.append({
			"key": key,
			"anchor_rect_px": m["anchor_rect_px"],
			"default_center_px": m["default_center_px"],
			"label_size_px": m["label_size_px"],
			"priority": priority,
			"depth": m["depth"],
			"prev_slot": AreaNameLabelLayout.SLOT_NONE,
		})
		measured[key] = {"viz": viz, "label": label, "m": m}
	if entrants.is_empty():
		return result
	var placed: Dictionary = AreaNameLabelLayout.place_additions(entrants, _nm_occupied_rects(cam, vp_size, unit_px), vp_rect, NAME_ENTRANT_PLACEMENT_CAP)
	_nm_last_placed = int(placed["placed"])
	var names: Dictionary = placed["names"]
	for key in names.keys():
		var pr: Dictionary = names[key]
		if not pr["visible"]:
			continue
		var info: Dictionary = measured[key]
		var viz: UI_BrainMonitor_CorticalArea = info["viz"]
		var label: Label3D = info["label"]
		var m: Dictionary = info["m"]
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (pr["offset_px"] as Vector2)
		viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, slot_center, float(m["depth"])))
		if label.offset != Vector2.ZERO:
			label.offset = Vector2.ZERO
		viz.set_layout_hidden(false)
		_name_layout_active[key] = {"viz": viz, "label": label}
		_name_layout_prev_slots[key] = pr["slot"]
		_name_size_units[key] = _size_px_to_units(m["label_size_px"], label.pixel_size, unit_px)
		_nm_waiting.erase(key)
		result["placed"] += 1
		_nm_follow_dirty = true
	# Entrants not tried because of the placement cap go to the front of the next frame.
	for carried_key in placed["carried"]:
		if _nm_waiting.has(carried_key):
			_nm_fresh.push_front(carried_key)
	return result


## Screen rects of what is shown now: names, group labels and region titles, projected from where they are drawn this frame
## with their cached pixel sizes (no text measuring).
func _nm_occupied_rects(cam: Camera3D, vp_size: Vector2, unit_px: float) -> Array:
	var rects: Array = _nm_f_rects.duplicate()
	for gkey in _area_group_prev_slots.keys():
		var glabel_v: Variant = _area_group_labels.get(gkey)
		if glabel_v == null or not is_instance_valid(glabel_v) or not _name_group_size_units.has(gkey):
			continue
		var glabel := glabel_v as Label3D
		if not glabel.visible or cam.is_position_behind(glabel.global_position):
			continue
		var gsize: Vector2 = (_name_group_size_units[gkey] as Vector2) * (_name_title_pixel_size * unit_px)
		rects.append(Rect2(cam.unproject_position(glabel.global_position) - gsize * 0.5, gsize))
	for region_viz in _scene._brain_region_visualizations_by_ID.values():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_region_title_screen_rect"):
			var title_rect: Rect2 = region_viz.get_region_title_screen_rect(cam)
			if title_rect.size != Vector2.ZERO:
				rects.append(title_rect)
	return rects


## The group an entering area would be counted in, or "" when its (kind, container) has no group label. Free areas have no
## group while the camera moves: clusters are regrouped only by the full layout.
func _nm_group_key_for(viz: UI_BrainMonitor_CorticalArea) -> String:
	var container: int = _area_name_container(viz, _nm_plate_ids)
	if container == AreaNameLabelLayout.FREE_CONTAINER:
		return ""
	var gkey: String = AreaNameLabelLayout.group_key(_area_name_group_kind(viz), container)
	return gkey if _nm_groups.has(gkey) else ""


## Group labels keep live counts while the camera moves: the names waiting in each group. A group with none left hides.
func _nm_update_group_counts() -> void:
	var counts: Dictionary = {}
	for key in _nm_waiting.keys():
		var wait: Array = _nm_waiting[key]
		if not wait[1]:
			continue
		var gkey: String = String(_nm_group_of.get(key, ""))
		if gkey != "":
			counts[gkey] = int(counts.get(gkey, 0)) + 1
	# Named areas count too, as in the full layout.
	for key in _name_layout_prev_slots.keys():
		var shown: Variant = _name_layout_active.get(key)
		if shown == null or not is_instance_valid(shown["viz"]):
			continue
		var shown_gkey: String = _nm_group_key_for(shown["viz"])
		if counts.has(shown_gkey):
			counts[shown_gkey] = int(counts[shown_gkey]) + 1
	for gkey in _nm_groups.keys():
		var label_v: Variant = _area_group_labels.get(gkey)
		if label_v == null or not is_instance_valid(label_v):
			continue
		var label := label_v as Label3D
		var n: int = int(counts.get(gkey, 0))
		if n > 0:
			var text: String = AreaNameLabelLayout.group_text(int(_nm_groups[gkey]["kind"]), n)
			if label.text != text:
				label.text = text
		AreaNameLabelVisibility.fade_label(label, n > 0)


## The area is the only writer of label.visible. When the mouse-context id changes, tell the affected areas to re-run it.
func _notify_area_name_inputs_changed(ctx_id: StringName) -> void:
	var targets: Dictionary = AreaNameLabelVisibility.refresh_targets(_name_prev_context_id, ctx_id)
	_name_prev_context_id = ctx_id
	if (targets["ids"] as Array).is_empty():
		return
	var vizs: Array = _scene._all_cortical_visualizations()
	for region_viz in _titled_plates():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.get("_cortical_area_visualizations") != null:
			vizs.append_array(region_viz._cortical_area_visualizations.values())
	for viz in vizs:
		if viz == null or not is_instance_valid(viz) or viz.cortical_area == null:
			continue
		if (targets["ids"] as Array).has(viz.cortical_area.cortical_ID):
			viz.refresh_area_name_visibility()


## Screen pixels one world unit spans at "unit distance" for a fixed-size label.
## Godot draws fixed-size labels as if 1 unit from a perspective camera; orthographic uses the 90 degree equivalent.
func _fixed_size_unit_px(cam: Camera3D, viewport_size: Vector2) -> float:
	return AreaNameEntryMath.fixed_size_unit_px(cam, viewport_size)


## Cortical ids under the real pointer. [member _previously_moused_over_volumes] only holds what the pointer is over;
## the Connection Inspector latch sets the hover flag on every area but never touches this list.
func _real_hover_area_ids() -> Dictionary:
	var ids: Dictionary = {}
	for volume in _scene.scene_pointer.previously_moused_over_volumes:
		if volume != null and is_instance_valid(volume) and volume.cortical_area != null:
			ids[volume.cortical_area.cortical_ID] = true
	return ids


## ALWAYS priority (the name is never hidden): real pointer hover, the bottom-line context area, or a selected area.
func _area_name_is_always(area_id: StringName, hovered_ids: Dictionary, selected_ids: Dictionary) -> bool:
	return AreaNameLabelVisibility.name_is_always(hovered_ids.has(area_id), area_id == _scene.scene_pointer.mouse_context_cortical_id, selected_ids.has(area_id))


## A circuit opened in its own view names its areas and the outside ones on its plates. Circuits inside it keep theirs quiet.
## View > All Area Names: every area may show its name in the view of the whole brain too. Kept between runs.
static func show_all() -> bool:
	return UserLayout.read("view", "all_area_names", false)


static func set_show_all(shown: bool) -> void:
	UserLayout.write("view", "all_area_names", shown)
	for view: UI_BrainMonitor_3DScene in Engine.get_main_loop().get_nodes_in_group(UI_BrainMonitor_3DScene.GROUP):
		view.area_names._name_layout_dirty = true


func _names_always_shown_for(area: AbstractCorticalArea) -> bool:
	if _scene._monitor_is_root_scene():
		return false
	return _scene.upkeep.is_area_direct_child_of_representing_region(area) or (_scene.io_plates.external_io_plates != null and is_instance_valid(_scene.io_plates.external_io_plates) and _scene.io_plates.external_io_plates.holds_external_area(area))


## The rank of an area's name in the layout. An area with no reason to be named is only counted in its group.
func _area_name_priority(viz: UI_BrainMonitor_CorticalArea, is_always: bool) -> int:
	if is_always:
		return AreaNameLabelLayout.PRIORITY_ALWAYS
	var connected: bool = _name_connected_ids.has(viz.cortical_area.cortical_ID)
	var own_view: bool = _names_always_shown_for(viz.cortical_area)
	if not AreaNameLabelVisibility.name_has_reason(own_view or show_all(), is_always, connected, viz.focus_indicator_holds_title):
		return AreaNameLabelLayout.PRIORITY_COUNT_ONLY
	if connected or viz.focus_indicator_holds_title:
		return AreaNameLabelLayout.PRIORITY_HELD
	if not own_view and viz.seconds_since_last_firing() < AREA_NAME_FIRING_WINDOW_SEC: # own view: the same names stay up
		return AreaNameLabelLayout.PRIORITY_FIRING
	return AreaNameLabelLayout.PRIORITY_OTHER


## Cortical ids one connection away from the hovered, selected and bottom-line areas.
func _collect_connected_name_ids(focus_ids: Dictionary) -> Dictionary:
	var ids: Dictionary = {}
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return ids
	var areas: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	for id in focus_ids.keys():
		var area: AbstractCorticalArea = areas.get(id)
		if area == null:
			continue
		for other in area.afferent_mappings.keys():
			ids[(other as AbstractCorticalArea).cortical_ID] = true
		for other in area.efferent_mappings.keys():
			ids[(other as AbstractCorticalArea).cortical_ID] = true
	return ids


## The region, I/O pair or plate an area sits on; [constant AreaNameLabelLayout.FREE_CONTAINER] for an area on none.
## Free areas are then clustered by screen proximity in [method _layout_area_name_labels]. Groups are per (kind, container).
## [param plate_ids] maps cortical id to the instance id of the core-cluster or modulator plate the area is drawn on.
func _area_name_container(viz: UI_BrainMonitor_CorticalArea, plate_ids: Dictionary) -> int:
	var region_id: int = 0
	var node: Node = viz.get_parent()
	while node != null and node != _scene:
		if node is UI_BrainMonitor_BrainRegion3D:
			region_id = node.get_instance_id()
			break
		node = node.get_parent()
	var plate_id: int = int(plate_ids.get(viz.cortical_area.cortical_ID, 0))
	return AreaNameLabelLayout.resolve_container(region_id, plate_id)


## Cortical id -> instance id of the plate it is drawn on. The core-cluster plate holds the core areas and the modulators;
## when it is hidden the modulator plate holds the modulators. Areas are positioned on these plates, not parented to them.
func _area_plate_ids() -> Dictionary:
	var ids: Dictionary = {}
	var core_on: bool = _scene.core_plates._core_cluster_plate != null and is_instance_valid(_scene.core_plates._core_cluster_plate) and _scene.core_plates._core_cluster_plate.visible
	var mod_on: bool = _scene.core_plates._modulator_plate != null and is_instance_valid(_scene.core_plates._modulator_plate) and _scene.core_plates._modulator_plate.visible
	if not core_on and not mod_on:
		return ids
	var modulators: Array[AbstractCorticalArea] = _scene.core_plates._collect_modulator_row_areas()
	if core_on:
		for ca in _scene.core_plates._collect_present_core_cluster_areas_ordered():
			ids[ca.cortical_ID] = _scene.core_plates._core_cluster_plate.get_instance_id()
	for ca in modulators:
		if core_on:
			ids[ca.cortical_ID] = _scene.core_plates._core_cluster_plate.get_instance_id()
		elif mod_on:
			ids[ca.cortical_ID] = _scene.core_plates._modulator_plate.get_instance_id()
	return ids


func _area_name_group_kind(viz: UI_BrainMonitor_CorticalArea) -> int:
	# On a circuit's plates the plate says what the area is to that circuit.
	var holder: Node = viz.get_parent()
	while holder != null and holder != _scene and not holder is UI_BrainMonitor_BrainRegion3D:
		if holder.name == &"InputAreas":
			return AreaNameLabelLayout.KIND_INPUT
		if holder.name == &"OutputAreas":
			return AreaNameLabelLayout.KIND_OUTPUT
		holder = holder.get_parent()
	var t: AbstractCorticalArea.CORTICAL_AREA_TYPE = viz.cortical_area.cortical_type
	return AreaNameLabelLayout.kind_of(t == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, t == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU, viz.is_output_twin)


func _selected_area_name_ids() -> Dictionary:
	var ids: Dictionary = {}
	if BV != null and BV.UI != null and BV.UI.selection_system != null:
		for selected_area in BV.UI.selection_system.get_highlighted_cortical_areas():
			if selected_area != null:
				ids[selected_area.cortical_ID] = true
	if ids.size() > NAMES_FOR_SELECTED_MAX:
		ids.clear()
	return ids


func _layout_area_name_labels(candidates: Array, viewport: Viewport) -> void:
	var cam: Camera3D = _scene._pancake_cam
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var unit_px := _fixed_size_unit_px(cam, vp_size)
	var selected_ids: Dictionary = _selected_area_name_ids_cached()
	var hovered_ids: Dictionary = _real_hover_area_ids()

	var entries: Array = []
	var meta: Dictionary = {}
	var next_active: Dictionary = {}
	var plate_ids: Dictionary = _area_plate_ids()
	_nm_plate_ids = plate_ids
	var view := AreaNameEntryMath.view_of(cam, vp_size)
	for viz in candidates:
		var label: Label3D = viz.get_area_name_label()
		var key: int = label.get_instance_id()
		next_active[key] = {"viz": viz, "label": label}
		var m: Dictionary = AreaNameEntryMath.measure(cam, vp_size, unit_px, label, viz.drawn_world_aabb(), view)
		# Off-screen rule: an area whose box is entirely outside the viewport is not a candidate and is not counted in a group.
		if m["unplaced"] or not m["on_screen"]:
			meta[key] = {"viz": viz, "label": label, "unplaced": true}
			viz.clear_name_layout_target()
			continue
		var default_center: Vector2 = m["default_center_px"]
		var anchor_rect: Rect2 = m["anchor_rect_px"]
		var size_px: Vector2 = m["label_size_px"]
		var area_id: StringName = viz.cortical_area.cortical_ID
		var priority: int = _area_name_priority(viz, _area_name_is_always(area_id, hovered_ids, selected_ids))
		entries.append({
			"key": key,
			"anchor_rect_px": anchor_rect,
			"default_center_px": default_center,
			"label_size_px": size_px,
			"priority": priority,
			"depth": m["depth"],
			"prev_slot": int(_name_layout_prev_slots.get(key, AreaNameLabelLayout.SLOT_NONE)),
			"kind": _area_name_group_kind(viz),
			"container": _area_name_container(viz, plate_ids),
		})
		meta[key] = {"viz": viz, "label": label, "default_center_px": default_center, "depth": m["depth"], "size_px": size_px}

	# A count belongs to a plate and needs one wide enough on screen to read it on. Areas on no plate are never counted.
	var group_pixel_size: float = _name_title_pixel_size if _name_title_pixel_size > 0.0 else SceneLabel3DLib.AREA_NAME_PIXEL_SIZE
	var measure_group := func(text: String) -> Vector2:
		return AreaNameEntryMath.measure_text_px(text, group_pixel_size, unit_px)
	var group_totals: Dictionary = {}
	var group_spans: Dictionary = {}
	for entry in entries:
		if entry["container"] is int and int(entry["container"]) == AreaNameLabelLayout.FREE_CONTAINER:
			continue
		var total_key: String = AreaNameLabelLayout.group_key(int(entry["kind"]), entry["container"])
		var anchor: Rect2 = entry["anchor_rect_px"]
		group_totals[total_key] = int(group_totals.get(total_key, 0)) + 1
		group_spans[total_key] = anchor.merge(group_spans[total_key]) if group_spans.has(total_key) else anchor
	var counted_groups: Dictionary = {}
	for total_key in group_totals.keys():
		var widest: String = AreaNameLabelLayout.group_text(AreaNameLabelLayout.KIND_OUTPUT, int(group_totals[total_key]))
		if (group_spans[total_key] as Rect2).size.x >= (measure_group.call(widest) as Vector2).x:
			counted_groups[total_key] = true
	for entry in entries: # "1 area" or "2 areas" says less than their names
		if int(entry["priority"]) == AreaNameLabelLayout.PRIORITY_COUNT_ONLY and int(group_totals.get(AreaNameLabelLayout.group_key(int(entry["kind"]), entry["container"]), 0)) <= FEW_LOOSE_AREAS \
				and not (meta[entry["key"]]["viz"] as UI_BrainMonitor_CorticalArea)._is_on_brain_region_plate():
			entry["priority"] = AreaNameLabelLayout.PRIORITY_OTHER
	_names_crowded = _are_names_crowded(entries, vp_size)
	if _names_crowded:
		for entry in entries:
			if int(entry["priority"]) == AreaNameLabelLayout.PRIORITY_OTHER:
				entry["priority"] = AreaNameLabelLayout.PRIORITY_COUNT_ONLY
	var placeable: Array = []
	for entry in entries:
		if int(entry["priority"]) == AreaNameLabelLayout.PRIORITY_COUNT_ONLY and not counted_groups.has(AreaNameLabelLayout.group_key(int(entry["kind"]), entry["container"])):
			(meta[entry["key"]] as Dictionary)["unplaced"] = true
		else:
			placeable.append(entry)
	entries = placeable

	# Obstacles: region titles. The I/O arrows are not obstacles: names may cover them.
	var obstacles: Array = []
	for region_viz in _titled_plates():
		if region_viz != null and is_instance_valid(region_viz) and region_viz.has_method("get_region_title_screen_rect"):
			var title_rect: Rect2 = region_viz.get_region_title_screen_rect(cam)
			if title_rect.size != Vector2.ZERO:
				obstacles.append(title_rect)

	var laid_out := AreaNameLabelLayout.layout_with_groups(entries, obstacles, vp_rect, measure_group, _area_group_prev_slots)
	for gkey in laid_out["groups"].keys():
		if not counted_groups.has(gkey):
			laid_out["groups"].erase(gkey)
	var result: Dictionary = laid_out["names"]

	var next_slots: Dictionary = {}
	_name_size_units.clear()
	for key in meta.keys():
		var m: Dictionary = meta[key]
		var viz: UI_BrainMonitor_CorticalArea = m["viz"]
		var label: Label3D = m["label"]
		if m.has("unplaced"):
			viz.set_layout_hidden(true)
			continue
		var placed: Dictionary = result[key]
		viz.set_layout_hidden(not placed["visible"])
		if not placed["visible"]:
			continue
		next_slots[key] = placed["slot"]
		_name_size_units[key] = _size_px_to_units(m["size_px"], label.pixel_size, unit_px)
		# Screen-first: the slot center is a screen point; the name is drawn at the world point that projects there.
		var slot_center: Vector2 = (m["default_center_px"] as Vector2) + (placed["offset_px"] as Vector2)
		viz.set_name_layout_target(AreaNameEntryMath.name_world_position(cam, slot_center, float(m["depth"])))
		if label.offset != Vector2.ZERO:
			label.offset = Vector2.ZERO

	# Titles that left the candidate set go back to the default slot.
	_reset_dropped_name_layouts(_name_layout_active, next_active)
	_name_layout_active = next_active
	_name_layout_prev_slots = next_slots
	# A count covers every area of the group, named or not, so it does not change as names come and go.
	for gkey in laid_out["groups"].keys():
		var counted: Dictionary = laid_out["groups"][gkey]
		counted["text"] = AreaNameLabelLayout.group_text(int(counted["kind"]), int(group_totals.get(gkey, counted["count"])))
	_apply_area_group_labels(laid_out["groups"], meta, cam)
	# What the moving-camera pass needs: each visible group's members and cached size.
	_nm_groups.clear()
	_name_group_size_units.clear()
	for gkey in laid_out["groups"].keys():
		var g: Dictionary = laid_out["groups"][gkey]
		if not g["visible"]:
			continue
		var member_set: Dictionary = {}
		for member in g["members"]:
			member_set[member] = true
		_nm_groups[gkey] = {"kind": g["kind"], "members": member_set}
		_name_group_size_units[gkey] = _size_px_to_units((g["rect_px"] as Rect2).size, group_pixel_size, unit_px)


var _names_crowded: bool = false
const CROWDED_BELOW: float = 0.4 ## of the view's width and height. A circuit takes up about 0.9 when it opens.
const CROWDED_NAMES: float = 0.5 ## of the room the areas take up on screen

## Zoomed far out, names keep their size while the areas shrink, so that they pile up over them. Ordinary names then step
## aside. A handful of small areas has room for its names from any distance.
func _are_names_crowded(entries: Array, vp_size: Vector2) -> bool:
	var room := Rect2()
	var names_px: float = 0.0
	for entry in entries:
		var box: Rect2 = (entry["anchor_rect_px"] as Rect2).intersection(Rect2(Vector2.ZERO, vp_size))
		room = box if room.size == Vector2.ZERO else room.merge(box)
		if int(entry["priority"]) == AreaNameLabelLayout.PRIORITY_OTHER:
			var name_size: Vector2 = entry["label_size_px"]
			names_px += name_size.x * name_size.y
	var ease_px: float = 1.1 if _names_crowded else 1.0 # so that it does not flip back and forth at the limit
	return room.size.x < vp_size.x * CROWDED_BELOW * ease_px and room.size.y < vp_size.y * CROWDED_BELOW * ease_px \
		and entries.size() > 8 and names_px > room.get_area() * CROWDED_NAMES / ease_px


## Titles that left the candidate set go back to the default slot. A brain reload frees their nodes while the
## dictionary still holds them, so validity is tested on the raw value before any cast (casting a freed object errors).
static func _reset_dropped_name_layouts(active: Dictionary, next_active: Dictionary) -> void:
	for old_key in active.keys():
		if next_active.has(old_key):
			continue
		var old: Dictionary = active[old_key]
		if is_instance_valid(old["label"]):
			var old_label: Label3D = old["label"] as Label3D
			if old_label != null and old_label.offset != Vector2.ZERO:
				old_label.offset = Vector2.ZERO
		if is_instance_valid(old["viz"]):
			var old_viz: UI_BrainMonitor_CorticalArea = old["viz"] as UI_BrainMonitor_CorticalArea
			if old_viz != null:
				old_viz.clear_name_layout_target()
				old_viz.set_layout_hidden(false)


## Writes the group labels ("12 input areas") for the placed groups. The only writer of their visibility:
## the same fade as names, and a count change rewrites the text without fading again.
func _apply_area_group_labels(groups: Dictionary, meta: Dictionary, cam: Camera3D) -> void:
	var parent: Node = _scene._pancake_cam.get_parent()
	var next_slots: Dictionary = {}
	for gkey in groups.keys():
		var g: Dictionary = groups[gkey]
		if not g["visible"]:
			continue
		var depth: float = INF
		var first_viz: UI_BrainMonitor_CorticalArea = null
		for member in g["members"]:
			var mm: Dictionary = meta.get(member, {})
			if mm.has("depth"):
				depth = minf(depth, float(mm["depth"]))
				if first_viz == null:
					first_viz = mm["viz"]
		if depth == INF or first_viz == null:
			continue
		if first_viz._is_on_brain_region_plate():
			continue # the counts under the circuit's name say this
		var label: Label3D = null
		# Validity before the cast: a freed label may still sit in the pool.
		if is_instance_valid(_area_group_labels.get(gkey)):
			label = _area_group_labels[gkey] as Label3D
		if label == null:
			label = SceneLabel3DLib.create(SceneLabel3DLib.ROLE.AREA_NAME, &"AreaGroupName")
			label.modulate = AREA_GROUP_LABEL_COLOR
			label.visible = false
			parent.add_child(label)
			_area_group_labels[gkey] = label
		var text: String = g["text"]
		if label.text != text:
			label.text = text
		if _name_title_pixel_size > 0.0 and absf(label.pixel_size - _name_title_pixel_size) / maxf(label.pixel_size, 1e-9) > 0.02:
			label.pixel_size = _name_title_pixel_size
		# Plate names draw over everything on the plate; groups follow the first area they count.
		var on_plate: bool = first_viz._is_on_brain_region_plate()
		label.no_depth_test = true
		SceneLabel3DLib.apply_render_priority(label, 2 if on_plate else 1)
		# Fixed-size billboard: its world point only has to project to the middle of the placed rect.
		var center: Vector2 = (g["rect_px"] as Rect2).get_center()
		label.global_position = cam.project_position(center, depth)
		next_slots[gkey] = g["slot"]
		AreaNameLabelVisibility.fade_label(label, true)
	for gkey in _area_group_labels.keys():
		if next_slots.has(gkey):
			continue
		var stale: Label3D = null
		if is_instance_valid(_area_group_labels[gkey]):
			stale = _area_group_labels[gkey] as Label3D
		if stale == null:
			_area_group_labels.erase(gkey)
			continue
		AreaNameLabelVisibility.fade_label(stale, false)
		if _area_group_labels.size() > AREA_GROUP_POOL_LIMIT and not stale.visible:
			_area_group_labels.erase(gkey)
			stale.queue_free()
	_area_group_prev_slots = next_slots


## Repositions cortical area labels so they remain below each area but appear at the camera-facing edge of the cortical depth.
func _update_all_cortical_area_label_positions_to_camera_edge() -> void:
	# Main scene cortical visualizations
	for viz in _scene._all_cortical_visualizations():
		if viz == null or not is_instance_valid(viz):
			continue
		viz.bv_update_friendly_name_label_positions()
	
	# Cortical areas within brain region frames (plates)
	for region_viz in _scene._brain_region_visualizations_by_ID.values():
		if region_viz == null or not is_instance_valid(region_viz):
			continue
		if region_viz.get("_cortical_area_visualizations") == null:
			continue
		var cortical_visualizations = region_viz._cortical_area_visualizations
		if cortical_visualizations == null:
			continue
		for cortical_viz in cortical_visualizations.values():
			if cortical_viz == null or not is_instance_valid(cortical_viz):
				continue
			cortical_viz.bv_update_friendly_name_label_positions()
