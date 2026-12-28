extends UIPart
class_name OpenViews
## The 2D and 3D views that are open: finding the right one, opening circuits in them, and what the pointer is over.


## A drag in a 3D view shows [param object] there. FEAGI hears of it only when the move is finished.
signal being_moved(object: GenomeObject, position: Vector3i, size: Vector3i)

const MOUSE_CONTEXT_MARGIN_PX: int = 10
const MOUSE_CONTEXT_HEIGHT_PX: int = 44
var mouse_context_label: Label
var active_hover_bm: UI_BrainMonitor_3DScene = null


## Marks which brain monitor currently owns hover updates.
func set_active_hover_bm(bm: UI_BrainMonitor_3DScene) -> void:
	active_hover_bm = bm


## Clears hover ownership and the label when a BM loses hover.
func clear_active_hover_bm(bm: UI_BrainMonitor_3DScene) -> void:
	if active_hover_bm != bm:
		return
	active_hover_bm = null
	if mouse_context_label:
		mouse_context_label.text = ""


## Updates the global hover label from the active brain monitor only.
func update_mouse_context(text: String, source_bm: UI_BrainMonitor_3DScene) -> void:
	if mouse_context_label == null:
		return
	if active_hover_bm != null and source_bm != active_hover_bm:
		return
	mouse_context_label.text = text
	mouse_context_label.tooltip_text = text # it is cut when long


## Clears the global hover label if the active monitor requests it.
func clear_mouse_context(source_bm: UI_BrainMonitor_3DScene) -> void:
	if mouse_context_label == null:
		return
	if active_hover_bm != null and source_bm != active_hover_bm:
		return
	mouse_context_label.text = ""


## Hide the region split when a genome replace removed every Brain Monitor tab.
func collapse_split_if_region_tabs_empty() -> void:
	if ui._root_UI_view == null:
		return
	var secondary: UITabContainer = ui._root_UI_view.get_secondary_tab_container()
	if secondary == null:
		return
	if not FEAGIUtils.should_close_split_after_stale_region_tabs(secondary.get_tab_count()):
		return
	close_split_view()


## Returns the main brain monitor instance - alternative getter for external access
func get_temp_root_bm() -> UI_BrainMonitor_3DScene:
	return ui.temp_root_bm


## Rebuilds cortical visualization and DirectPoints registration on every Brain Monitor after WS/SHM transport recovery.
func resync_all_brain_monitors_after_transport_recovery() -> void:
	var done: Dictionary = {}
	for bm in find_all_brain_monitors_in_scene_tree():
		if bm == null:
			continue
		var bm_id: int = bm.get_instance_id()
		if done.has(bm_id):
			continue
		done[bm_id] = true
		if bm is UI_BrainMonitor_3DScene:
			bm.upkeep.resync_visualization_after_transport_recovery()
	if ui.temp_root_bm != null and is_instance_valid(ui.temp_root_bm):
		var root_id: int = ui.temp_root_bm.get_instance_id()
		if not done.has(root_id) and ui.temp_root_bm is UI_BrainMonitor_3DScene:
			ui.temp_root_bm.upkeep.resync_visualization_after_transport_recovery()


## Areas in the root scene use the top-bar camera. Areas inside a sub-circuit open that circuit tab first.
func focus_searched_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	_select_alone(area)
	var parent := area.current_parent_region
	var parent_is_root := parent != null and parent.is_root_region()
	if not GlobalSearchCatalog.area_opens_circuit_tab(parent != null, parent_is_root):
		if ui.top_bar != null:
			ui.top_bar.focus_menu_cortical_area(area)
		return
	var monitor := open_circuit_in_3d(parent)
	if monitor == null:
		return
	if not monitor.is_scene_setup_complete():
		monitor.framing.enable_startup_camera_intro = false
		await monitor.scene_setup_finished
	if not is_instance_valid(monitor):
		return
	monitor.framing.focus_on_cortical_area(area)
	monitor.preview_placement.flash_indicator_for_cortical_area(area)


## What was just added is what the user goes on with. [param answer] is what FEAGI said to the request.
func select_new_area(answer: FeagiRequestOutput) -> void:
	if answer == null or answer.has_errored or not answer.success:
		return
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(str(answer.decode_response_as_dict().get("cortical_id", ""))), null)
	if area != null:
		_select_alone(area)


## What was looked for is also what the properties and the next command are about.
func _select_alone(object: GenomeObject) -> void:
	if ui.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) or ui.selection_system.is_highlighted(object):
		return
	ui.selection_system.clear_all_highlighted()
	ui.selection_system.add_to_highlighted(object)


## Shows [param object] (a cortical area, a brain region or a classifier) in the Brain Monitor the way
## global search does when it is selected. A classifier is drawn as its stamp area (sample memory), so it
## takes the cortical area path. Shared by global search and the circuit schematic's shift-click.
func focus_searched_object(object: Object) -> void:
	if object is AbstractCorticalArea:
		focus_searched_cortical_area(object as AbstractCorticalArea)
	elif object is BrainRegion:
		_select_alone(object as BrainRegion)
		if ui.top_bar != null:
			ui.top_bar.focus_menu_region(object as BrainRegion)
	elif object is GenomeClassifier:
		var classifier: GenomeClassifier = object as GenomeClassifier
		var stamp: AbstractCorticalArea = classifier.get_stamp_area()
		if stamp == null:
			push_warning("Show in Brain Monitor: classifier %s has no stamp area in the cache" % classifier.friendly_name)
			return
		focus_searched_cortical_area(stamp)


## Opens [param region] in its own 3D tab, or brings that tab to the front. Every way of opening a circuit comes through here.
## The 2D Circuit Builder is not opened along with it. It stays if the user already has it on screen.
## [param width] is how wide its side of the split gets. 0 leaves that as it is.
func open_circuit_in_3d(region: BrainRegion, width: float = 0.0) -> UI_BrainMonitor_3DScene:
	if ui._root_UI_view == null or region == null:
		return null
	if not region.is_display_only and not FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.has(region.region_ID): # deleted
		return null
	var using_2d: bool = is_split_view_open() and ui._root_UI_view.is_2d_pane_shown()
	if ui._root_UI_view.mode != UIView.MODE.SPLIT:
		ui._root_UI_view.setup_as_split()
	ui._root_UI_view.show_2d_pane(using_2d)
	var monitor := ui._root_UI_view.show_or_create_BM_of_region(region, ui._root_UI_view.get_secondary_tab_container())
	_open_split_view()
	if width > 0.0:
		(ui.get_node("CB_Holder") as TempSplit).widen_second(width)
	SelectionActions.use_view(monitor) # Shift+A right after it adds in there
	return monitor


## Opens [param region] in the 2D Circuit Builder, beside the 3D tabs if there are any.
func open_circuit_in_2d(region: BrainRegion) -> void:
	if ui._root_UI_view == null or region == null:
		return
	ui._root_UI_view.show_or_create_CB_of_region(region, ui._root_UI_view._get_primary_child() as UITabContainer)
	_open_split_view()


## A 3D view that a tab or the Circuit Builder covers comes into sight, so that what starts there can be seen.
func bring_to_front(view: UI_BrainMonitor_3DScene) -> void:
	var temp_split: TempSplit = ui.get_node_or_null("CB_Holder") as TempSplit
	if view == null or temp_split == null:
		return
	if view != ui.temp_root_bm:
		if not view.is_visible_in_tree():
			open_circuit_in_3d(view.representing_region)
	elif temp_split.current_state == TempSplit.STATES.CB_FULL:
		show_split(TempSplit.STATES.CB_HORIZONTAL)


func _open_split_view() -> void:
	var temp_split: TempSplit = ui.get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null or temp_split.current_state != TempSplit.STATES.CB_CLOSED:
		return
	temp_split.set_view(TempSplit.STATES.CB_HORIZONTAL)
	if ui._top_bar != null:
		ui._top_bar.show_split_view_state(TempSplit.STATES.CB_HORIZONTAL)


func show_split(state: TempSplit.STATES) -> void:
	(ui.get_node("CB_Holder") as TempSplit).set_view(state)
	if ui._top_bar != null:
		ui._top_bar.show_split_view_state(state)


func close_split_view() -> void:
	var temp_split: TempSplit = ui.get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null:
		return
	temp_split.close_split_view()
	if ui._top_bar != null:
		ui._top_bar.show_split_view_state(TempSplit.STATES.CB_CLOSED)


const UNUSED_IO_ID: StringName = &"bv_unused_io"
var _unused_io: BrainRegion = null ## Set of the areas in the "Unused" view


## Opens the inputs and outputs that no agent owns in a 3D tab. FEAGI has no circuit for them, so there is no Circuit Builder tab.
func open_unused_io() -> void:
	var root := FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root == null or ui._root_UI_view == null:
		return
	if _unused_io == null or _unused_io.current_parent_region != root:
		_unused_io = BrainRegion.make_display_only(UNUSED_IO_ID, "Unused", root)
	update_unused_io()
	open_circuit_in_3d(_unused_io)


## Agents came or went.
func update_unused_io() -> void:
	if _unused_io != null and ui.temp_root_bm != null:
		_unused_io.set_display_only_areas(ui.temp_root_bm.io_plates.unused_io_areas())


## 1 hides the split, 2 opens a vertical split, 3 opens a horizontal split.
## Hiding only collapses the container, so the circuit and monitor tabs remain.
func apply_split_layout_digit(digit: int) -> void:
	var state: int = KeybindCatalog.split_state_for_digit(digit)
	if state < 0:
		return
	var temp_split: TempSplit = ui.get_node_or_null("CB_Holder") as TempSplit
	if temp_split == null or (int(temp_split.current_state) == state and not temp_split.is_dragged_shut()):
		return
	temp_split.set_view(state as TempSplit.STATES)
	for builder: CircuitBuilder in temp_split.find_children("*", "CircuitBuilder", true, false): # its room has another shape now
		builder.fit_to_new_shape()
	if ui._top_bar != null:
		ui._top_bar.show_split_view_state(state as TempSplit.STATES)


## Gets the currently active brain monitor (either main or currently focused tab)
func get_active_brain_monitor() -> UI_BrainMonitor_3DScene:
	# First try to find the currently active tab brain monitor
	var active_tab_bm = _find_active_tab_brain_monitor()
	if active_tab_bm != null and active_tab_bm.is_visible_in_tree(): # Main View Only hides the tabs but keeps them
		return active_tab_bm
	
	# Fall back to main brain monitor if no tab is active
	return ui.temp_root_bm


## True when the main split container shows Circuit Builder + Brain Monitor (not single full-width or hidden).
func is_split_view_open() -> bool:
	if not ui.has_node("CB_Holder"):
		return false
	var ts: Node = ui.get_node("CB_Holder")
	if ts is TempSplit:
		var split: TempSplit = ts as TempSplit
		return split.visible and split.current_state != TempSplit.STATES.CB_CLOSED
	return false


## Root-viewport occlusion rect for the split dragger lane (the "invisible" slider strip between panes).
## Placement samplers should avoid this region because objects created there appear under/inside the divider area.
func get_split_view_occlusion_rects_in_root_viewport() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not ui.has_node("CB_Holder"):
		return out
	var ts_node: Node = ui.get_node("CB_Holder")
	if not (ts_node is TempSplit):
		return out
	var split: TempSplit = ts_node as TempSplit
	if not split.is_visible_in_tree() or split.collapsed:
		return out
	# Only when dragger is shown in interactive split layouts.
	if split.dragger_visibility != SplitContainer.DRAGGER_VISIBLE:
		return out
	var sep: int = 20
	if split.theme != null:
		sep = int(split.get_theme_constant("separation", "SplitContainer"))
	var origin: Vector2 = split.get_global_position()
	var s: Vector2 = split.size
	var lane: Rect2
	if split.vertical:
		# Top/bottom panes: horizontal dragger lane.
		lane = Rect2(
			Vector2(origin.x, origin.y + float(split.split_offset) - float(sep) * 0.5),
			Vector2(maxf(1.0, s.x), maxf(1.0, float(sep)))
		)
	else:
		# Left/right panes: vertical dragger lane.
		lane = Rect2(
			Vector2(origin.x + float(split.split_offset) - float(sep) * 0.5, origin.y),
			Vector2(maxf(1.0, float(sep)), maxf(1.0, s.y))
		)
	# Small safety grow so we don't place exactly at divider edge.
	out.append(lane.grow(3.0))
	return out


## Rect behind the split divider line in root viewport space.
## Vertical split (top/bottom panes): blacklist area BELOW divider line.
## Horizontal split (left/right panes): blacklist area RIGHT of divider line.
func get_split_view_behind_line_occlusion_rect_in_root_viewport() -> Rect2:
	if not ui.has_node("CB_Holder") or not is_split_view_open():
		return Rect2()
	var ts_node: Node = ui.get_node("CB_Holder")
	if not (ts_node is TempSplit):
		return Rect2()
	var split: TempSplit = ts_node as TempSplit
	if not split.is_visible_in_tree() or split.collapsed:
		return Rect2()
	var viewport_rect: Rect2 = get_viewport().get_visible_rect()
	if not viewport_rect.has_area():
		return Rect2()
	var sep: int = 20
	if split.theme != null:
		sep = int(split.get_theme_constant("separation", "SplitContainer"))
	if split.vertical:
		# top/bottom: divider is horizontal at Y (global in root viewport space).
		var divider_y: float = split.get_global_position().y + float(split.split_offset)
		var start_y: float = divider_y + float(sep) * 0.5
		var h: float = (viewport_rect.position.y + viewport_rect.size.y) - start_y
		if h <= 0.0:
			return Rect2()
		return Rect2(
			Vector2(viewport_rect.position.x, start_y),
			Vector2(viewport_rect.size.x, h)
		)
	# left/right: divider is vertical at X
	var divider_x: float = split.get_global_position().x + float(split.split_offset)
	var start_x: float = divider_x + float(sep) * 0.5
	var w: float = (viewport_rect.position.x + viewport_rect.size.x) - start_x
	if w <= 0.0:
		return Rect2()
	return Rect2(
		Vector2(start_x, viewport_rect.position.y),
		Vector2(w, viewport_rect.size.y)
	)


## Picks a Brain Monitor tab from [param tab_container]; prefers current tab if it is a BM, else first BM tab.
func _pick_brain_monitor_from_tab_container_prefer_current(tab_container: UITabContainer) -> UI_BrainMonitor_3DScene:
	if tab_container == null or tab_container.get_tab_count() < 1:
		return null
	var cur: Control = tab_container.get_tab_control(tab_container.current_tab) as Control
	if cur is UI_BrainMonitor_3DScene:
		return cur as UI_BrainMonitor_3DScene
	var n: int = tab_container.get_tab_count()
	for i in n:
		var c: Control = tab_container.get_tab_control(i) as Control
		if c is UI_BrainMonitor_3DScene:
			return c as UI_BrainMonitor_3DScene
	return null


## When split view is on, finds a BM inside [UIView] (secondary panel first). These nodes draw above [member temp_root_bm]'s tree branch.
func _find_brain_monitor_in_split_layout() -> UI_BrainMonitor_3DScene:
	if ui._root_UI_view == null or ui._root_UI_view.mode != UIView.MODE.SPLIT:
		return null
	var secondary: UITabContainer = ui._root_UI_view.get_secondary_tab_container()
	if secondary != null:
		var bm_sec: UI_BrainMonitor_3DScene = _pick_brain_monitor_from_tab_container_prefer_current(secondary)
		if bm_sec != null:
			return bm_sec
	var primary_child: Control = ui._root_UI_view._get_primary_child()
	if primary_child is UITabContainer:
		return _pick_brain_monitor_from_tab_container_prefer_current(primary_child as UITabContainer)
	if primary_child is UIView:
		var nested: Array[UITabContainer] = (primary_child as UIView).get_recursive_UITabContainer_children()
		for tc in nested:
			var b: UI_BrainMonitor_3DScene = _pick_brain_monitor_from_tab_container_prefer_current(tc)
			if b != null:
				return b
	return null


## True when [param bm] is rendered inside the split container branch (above temp_root/test branch).
func _is_brain_monitor_under_cb_holder(bm: UI_BrainMonitor_3DScene) -> bool:
	if bm == null or not ui.has_node("CB_Holder"):
		return false
	var holder: Node = ui.get_node("CB_Holder")
	return holder.is_ancestor_of(bm)


## Visible brain monitor currently rendered inside [CB_Holder]. Prefer this in split mode.
func _find_visible_brain_monitor_under_cb_holder() -> UI_BrainMonitor_3DScene:
	var all_bms: Array[UI_BrainMonitor_3DScene] = find_all_brain_monitors_in_scene_tree()
	for bm in all_bms:
		if bm != null and bm.is_visible_in_tree() and _is_brain_monitor_under_cb_holder(bm):
			return bm
	return null


## Any brain monitor under [CB_Holder] (visible preferred, then first match).
func _find_any_brain_monitor_under_cb_holder() -> UI_BrainMonitor_3DScene:
	var first_any: UI_BrainMonitor_3DScene = null
	for bm in find_all_brain_monitors_in_scene_tree():
		if not _is_brain_monitor_under_cb_holder(bm):
			continue
		if first_any == null:
			first_any = bm
		if bm.is_visible_in_tree():
			return bm
	return first_any


func get_active_hover_brain_monitor() -> UI_BrainMonitor_3DScene:
	return active_hover_bm


## True when the cursor is inside a visible Brain Monitor tab, not [member temp_root_bm].
func is_mouse_over_tab_brain_monitor() -> bool:
	for bm in find_all_brain_monitors_in_scene_tree():
		if bm == null or not is_instance_valid(bm) or bm == ui.temp_root_bm:
			continue
		if not bm.is_visible_in_tree():
			continue
		if bm.is_mouse_inside_subviewport():
			return true
	return false


## Brain monitor to use for new-circuit preview placement: [member temp_root_bm] lives under [code]test[/code] and renders **behind** [CB_Holder], so when split (or any embedded BM) exists, prefer those instances.
func get_brain_monitor_for_new_circuit_preview() -> UI_BrainMonitor_3DScene:
	# Non-split layouts:
	# - If user is interacting with a BM, use that BM (hovered or active BM tab).
	# - Otherwise default to main-scene BM.
	if not is_split_view_open():
		var hovered_any: UI_BrainMonitor_3DScene = get_active_hover_brain_monitor()
		if hovered_any != null and hovered_any.is_visible_in_tree():
			return hovered_any
		var active_tab_bm: UI_BrainMonitor_3DScene = _find_active_tab_brain_monitor()
		if active_tab_bm != null and active_tab_bm.is_visible_in_tree():
			return active_tab_bm
		if ui.temp_root_bm != null and ui.temp_root_bm.is_visible_in_tree():
			return ui.temp_root_bm
		var active_any: UI_BrainMonitor_3DScene = get_active_brain_monitor()
		if active_any != null and active_any.is_visible_in_tree():
			return active_any
		return ui.temp_root_bm

	if is_split_view_open():
		# 1) Best signal: BM currently under mouse in split branch.
		var hovered: UI_BrainMonitor_3DScene = get_active_hover_brain_monitor()
		if hovered != null and _is_brain_monitor_under_cb_holder(hovered):
			return hovered
		# 2) Current tab selection in split layout (secondary-first traversal).
		var split_bm: UI_BrainMonitor_3DScene = _find_brain_monitor_in_split_layout()
		if split_bm != null and _is_brain_monitor_under_cb_holder(split_bm):
			return split_bm
		# 3) Active tab BM if it belongs to split branch.
		var tab_bm: UI_BrainMonitor_3DScene = _find_active_tab_brain_monitor()
		if tab_bm != null and _is_brain_monitor_under_cb_holder(tab_bm):
			return tab_bm
		# 4) Fallbacks inside split branch.
		var split_visible_bm: UI_BrainMonitor_3DScene = _find_visible_brain_monitor_under_cb_holder()
		if split_visible_bm != null:
			return split_visible_bm
		var split_any_bm: UI_BrainMonitor_3DScene = _find_any_brain_monitor_under_cb_holder()
		if split_any_bm != null:
			return split_any_bm
	var active: UI_BrainMonitor_3DScene = get_active_brain_monitor()
	if active != null:
		return active
	return ui.temp_root_bm


## Find the brain monitor that should display this cortical area using EXACT same logic as _add_cortical_area()
func get_brain_monitor_for_cortical_area(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	if cortical_area == null:
		return get_active_brain_monitor()

	# Prefer the brain monitor that directly contains this cortical area (its direct parent region)
	var direct_parent_bm := _find_brain_monitor_for_area_direct_parent(cortical_area)
	if direct_parent_bm != null:
		return direct_parent_bm

	# Fallback: Use the broader acceptance logic (may include root monitor)
	var target_brain_monitor = _find_brain_monitor_using_add_cortical_area_logic(cortical_area)
	if target_brain_monitor != null:
		return target_brain_monitor
	
	# Fallback to active brain monitor
	return get_active_brain_monitor()


## Find brain monitor using the exact same logic as UI_BrainMonitor_3DScene._add_cortical_area()
func _find_brain_monitor_using_add_cortical_area_logic(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	# Check main brain monitor first (root region)
	if ui.temp_root_bm != null and _would_brain_monitor_accept_cortical_area(ui.temp_root_bm, cortical_area):
		return ui.temp_root_bm
	
	# Search all brain monitors in the scene tree
	var all_brain_monitors = find_all_brain_monitors_in_scene_tree()
	for bm in all_brain_monitors:
		if _would_brain_monitor_accept_cortical_area(bm, cortical_area):
			return bm
	
	return null


## Returns all visible brain monitors in the scene tree
func get_all_visible_brain_monitors() -> Array[UI_BrainMonitor_3DScene]:
	var all_bms: Array[UI_BrainMonitor_3DScene] = find_all_brain_monitors_in_scene_tree()
	var visible_bms: Array[UI_BrainMonitor_3DScene] = []
	for bm in all_bms:
		if bm != null and bm.is_visible_in_tree():
			visible_bms.append(bm)
	return visible_bms


## Finds a brain monitor whose representing region directly contains the cortical area
func _find_brain_monitor_for_area_direct_parent(cortical_area: AbstractCorticalArea) -> UI_BrainMonitor_3DScene:
	if cortical_area == null:
		return null
	# Search all visible brain monitors first, prefer a more specific region over root
	var candidates: Array[UI_BrainMonitor_3DScene] = get_all_visible_brain_monitors()
	for bm in candidates:
		var rep = bm._representing_region
		if rep != null and rep.is_cortical_area_in_region_directly(cortical_area):
			return bm
	return null


## Returns the brain monitor that represents the given region (visible preferred)
func get_brain_monitor_for_region(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	if region == null:
		return null
	var all_bms: Array[UI_BrainMonitor_3DScene] = find_all_brain_monitors_in_scene_tree()
	var region_id_str: String = str(region.region_ID)
	var fallback: UI_BrainMonitor_3DScene = null
	for bm in all_bms:
		if bm == null or bm._representing_region == null:
			continue
		if str(bm._representing_region.region_ID) == region_id_str:
			if bm.is_visible_in_tree():
				return bm
			fallback = bm
	return fallback


## Every 3D scene in the tree (root scene and open tabs), in tree order. Called each frame, so it reads a group instead of
## searching the tree.
func find_all_brain_monitors_in_scene_tree() -> Array[UI_BrainMonitor_3DScene]:
	var all_brain_monitors: Array[UI_BrainMonitor_3DScene] = []
	if is_inside_tree():
		all_brain_monitors.assign(get_tree().get_nodes_in_group(UI_BrainMonitor_3DScene.GROUP))
	return all_brain_monitors


## If the 3D scene has a place for this area: in its circuit, or on the plate of a circuit inside it.
func _would_brain_monitor_accept_cortical_area(brain_monitor: UI_BrainMonitor_3DScene, cortical_area: AbstractCorticalArea) -> bool:
	if brain_monitor == null or cortical_area == null or brain_monitor._representing_region == null:
		return false
	return brain_monitor._representing_region.is_cortical_area_in_region_directly(cortical_area) \
		or brain_monitor.upkeep.is_area_input_output_of_child_region(cortical_area)


## The first tab of this kind that is in front in one of the panes, or null.
func _find_active_tab(kind: Script) -> Control:
	if ui._root_UI_view == null:
		return null
	for tab_container: UITabContainer in ui._root_UI_view.get_recursive_UITabContainer_children():
		if tab_container.get_tab_count() > 0 and is_instance_of(tab_container.get_current_tab_control(), kind):
			return tab_container.get_current_tab_control()
	return null


func _find_active_tab_brain_monitor() -> UI_BrainMonitor_3DScene:
	return _find_active_tab(UI_BrainMonitor_3DScene) as UI_BrainMonitor_3DScene


func find_active_tab_circuit_builder() -> CircuitBuilder:
	return _find_active_tab(CircuitBuilder) as CircuitBuilder


## Brings the whole-genome Circuit Schematic tab to the front, opening it beside the main circuit's
## Circuit Builder when it isn't open yet. Shows the circuit panel if it is hidden.
func show_circuit_schematic() -> void:
	if ui._root_UI_view == null:
		return
	ui._root_UI_view.show_2d_pane(true)
	_open_split_view()
	var tabs: Array[UITabContainer] = ui._root_UI_view.get_recursive_UITabContainer_children()
	for tab_container in tabs:
		if tab_container != null and tab_container.show_circuit_schematic_if_open():
			return
	var target: UITabContainer = null
	var root_region: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if root_region != null:
		target = ui._root_UI_view.return_UITabContainer_holding_CB_of_given_region(root_region)
	if target == null and not tabs.is_empty():
		target = tabs[0]
	if target != null:
		target.spawn_circuit_schematic()


## Circuit Builder that represents the given region, or null if that tab is not open.
func get_circuit_builder_for_region(region: BrainRegion) -> CircuitBuilder:
	if region == null or ui._root_UI_view == null:
		return null
	var tabs: Array[UITabContainer] = ui._root_UI_view.get_recursive_UITabContainer_children()
	var fallback: CircuitBuilder = null
	for tab_container in tabs:
		if tab_container == null:
			continue
		var cb: CircuitBuilder = tab_container.return_CB_of_region(region)
		if cb == null:
			continue
		if cb.is_visible_in_tree():
			return cb
		fallback = cb
	return fallback
