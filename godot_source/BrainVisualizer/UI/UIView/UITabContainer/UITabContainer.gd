extends TabContainer
class_name UITabContainer

var PREFAB_CIRCUITBUILDER: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.tscn") #TODO using non const instead of const due to cyclid dependency issue currently
const SCENE_BRAIN_MONITOR_PATH: StringName = "res://addons/UI_BrainMonitor/BrainMonitor.tscn"
const ICON_CB: Texture2D = preload("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Circuit_Builder_S.png")
const ICON_SCHEMATIC: Texture2D = preload("res://BrainVisualizer/UI/GenericResources/ButtonIcons/circuit_schematic_S.png")
const ICON_BM: Texture2D = preload("res://BrainVisualizer/UI/GenericResources/ButtonIcons/Brain_Visualizer_S.png")
const TAB_ICON_MAX_WIDTH_BASE_PX: int = 20
const TAB_H_SEPARATION_BASE_PX: int = 12
const TAB_LEFT_PADDING_BASE_PX: int = 6
const TAB_TOOLTIP_DELAY_SEC: float = 0.45
## Above [TopBar] tooltip CanvasLayer (100); see [member CustomTopBarTooltipManager.tooltip_canvas_layer].
const TAB_TOOLTIP_CANVAS_LAYER: int = 101

signal all_tabs_removed() ## Emitted when all tabs are removed, this container should be destroyed
signal requested_view_region_as_CB(region: BrainRegion, request_origin: UITabContainer)
signal requested_view_region_as_BM(region: BrainRegion, request_origin: UITabContainer)


var _tab_bar: TabBar
var _tooltip_manager: Node
var _tab_tooltip_timer: Timer
var _pending_tab_idx_for_tooltip: int = -1

func _ready():
	_tab_bar = get_tab_bar()
	_tab_bar.select_with_rmb = true
	_tab_bar.tab_close_pressed.connect(_on_user_close_tab)
	PREFAB_CIRCUITBUILDER = load("res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.tscn") #TODO using non const instead of const due to cyclid dependency issue currently
	tab_changed.connect(_on_top_tab_change)
	child_order_changed.connect(name_tabs, CONNECT_DEFERRED)
	
	_setup_custom_tooltip_manager()
	
	# Ensure TabContainer + TabBar participate in BV's theme-driven UI scaling.
	BV.UI.theming.theme_changed.connect(_theme_updated)
	_theme_updated(BV.UI.theming.loaded_theme)

func _theme_updated(new_theme: Theme) -> void:
	# TabContainer does not automatically participate in the theme_changed flow unless we opt-in.
	# Applying theme here ensures tab headers (Circuit Builder / Brain Region 3D viewer tabs) scale with +/- UI magnification.
	theme = new_theme
	if _tab_bar != null:
		_tab_bar.theme = new_theme
		_apply_tab_icon_max_width()
		var scaled_sep: int = int(round(float(TAB_H_SEPARATION_BASE_PX) * BV.UI.theming.loaded_theme_scale.x))
		_tab_bar.add_theme_constant_override("h_separation", scaled_sep)
		var scaled_padding: int = int(round(float(TAB_LEFT_PADDING_BASE_PX) * BV.UI.theming.loaded_theme_scale.x))
		var selected_tab = _tab_bar.get_theme_stylebox("tab_selected")
		if selected_tab != null:
			var selected_override = selected_tab.duplicate()
			selected_override.content_margin_left = scaled_padding
			_tab_bar.add_theme_stylebox_override("tab_selected", selected_override)
		var unselected_tab = _tab_bar.get_theme_stylebox("tab_unselected")
		if unselected_tab != null:
			var unselected_override = unselected_tab.duplicate()
			unselected_override.content_margin_left = scaled_padding
			_tab_bar.add_theme_stylebox_override("tab_unselected", unselected_override)

func _apply_tab_icon_max_width() -> void:
	if _tab_bar == null:
		return
	var scaled_width: int = int(round(float(TAB_ICON_MAX_WIDTH_BASE_PX) * BV.UI.theming.loaded_theme_scale.x))
	for i in range(get_tab_count()):
		_tab_bar.set_tab_icon_max_width(i, scaled_width)

func setup(inital_tabs: Array[Control]) -> void:
	for tab in inital_tabs:
		_add_control_view_as_tab(tab)

## SPECIFCIALLY creates a CB of a region, and then adds it to this UITabContainer
func spawn_CB_of_region(region: BrainRegion) -> void:
	if GenomeClassifier.region_hides_interior(region):
		return
	if does_contain_CB_of_region(region):
		push_error("UI UITabCOntainer: This tab container already contains region ID %s!" % region.region_ID)
		return
	var new_cb: CircuitBuilder = PREFAB_CIRCUITBUILDER.instantiate()
	_add_control_view_as_tab(new_cb)
	# setup() after add_child: GraphEdit requires in-tree _connection_layer when GraphElements are added.
	new_cb.setup(region)
	new_cb.request_initial_fit()

## Adds the whole-genome [CircuitSchematic] as a tab and brings it to the top.
func spawn_circuit_schematic() -> void:
	if return_circuit_schematic() != null:
		push_error("UI UITabContainer: This tab container already holds the Circuit Schematic!")
		return
	var schematic: CircuitSchematic = CircuitSchematic.new()
	_add_control_view_as_tab(schematic)
	schematic.request_initial_fit()

## Brings the [CircuitSchematic] tab to the top if this container holds it. Returns whether it did.
func show_circuit_schematic_if_open() -> bool:
	var schematic: CircuitSchematic = return_circuit_schematic()
	if schematic == null:
		return false
	current_tab = get_tab_idx_from_control(schematic)
	return true

## If BM of given region exists, brings it to the top. Otherwise, instantiates it and brings it to the top.
## Returns that brain monitor. A newly created one has not run [method UI_BrainMonitor_3DScene.setup] yet.
func show_BM_of_region(region: BrainRegion) -> UI_BrainMonitor_3DScene:
	if does_contain_BM_of_region(region):
		bring_existing_region_BM_to_top(region)
		return return_BM_of_region(region)
	spawn_BM_of_region(region)
	return get_tab_control(current_tab) as UI_BrainMonitor_3DScene

## SPECIFICALLY creates a BM of a region, and then adds it to this UITabContainer
func spawn_BM_of_region(region: BrainRegion) -> void:
	if GenomeClassifier.region_hides_interior(region):
		return
	if does_contain_BM_of_region(region):
		push_error("UI UITabContainer: This tab container already contains BM for region ID %s!" % region.region_ID)
		return
	
	
	var new_bm: UI_BrainMonitor_3DScene = UI_BrainMonitor_3DScene.create_uninitialized_brain_monitor()
	_add_control_view_as_tab_with_region_info(new_bm, region)
	new_bm.call_deferred("setup", region) # nothing can be added to a display-only set
	
	# CRITICAL: Connect neuron firing signal to FEAGI handler (same as main brain monitor)
	new_bm.repeated_firing.requesting_to_fire_selected_neurons.connect(BV.UI.manual_firing.send_activations_to_FEAGI)
	new_bm.requesting_to_clear_all_selected_neurons.connect(BV.UI.voxel_capture.handle_voxel_selection_cleared)
	
	# CRITICAL: Connect voxel selection signals for QuickConnect functionality (same as main brain monitor)
	new_bm.cortical_area_selected_neurons_changed.connect(BV.UI.voxel_capture.handle_voxel_selection_changed)
	new_bm.cortical_area_selected_neurons_changed_delta.connect(BV.UI.voxel_capture.handle_voxel_selection_changed_delta)
	
	# Set tab title after setup is complete
	new_bm.call_deferred("_update_tab_title_after_setup")
	
	# Double check tab visibility after a brief delay
	var timer = get_tree().create_timer(0.1)
	timer.timeout.connect(_check_tab_visibility.bind(region, new_bm))

## Brings an existing CB of given region in this tab container to the top
func bring_existing_region_CB_to_top(region: BrainRegion) -> void:
	var cb: CircuitBuilder = return_CB_of_region(region)
	if cb == null:
		push_warning("UI: Unable to find CB for region %s to bring to the top!" % region.region_ID)
		return
	var tab_idx: int = get_tab_idx_from_control(cb)
	current_tab = tab_idx

## Brings an existing BM of given region in this tab container to the top
func bring_existing_region_BM_to_top(region: BrainRegion) -> void:
	var bm: UI_BrainMonitor_3DScene = return_BM_of_region(region)
	if bm == null:
		push_warning("UI: Unable to find BM for region %s to bring to the top!" % region.region_ID)
		return
	var tab_idx: int = get_tab_idx_from_control(bm)
	current_tab = tab_idx

## Closes CB/BM tabs whose region is absent from the current genome cache.
## Same-session genome loads keep the UI mounted, so leftover tabs from the previous genome must be removed here.
func close_views_absent_from_genome() -> int:
	var available: Dictionary = {}
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.brain_regions != null:
		available = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	return close_views_absent_from_region_ids(available)


## Closes CB/BM tabs whose representing region ID is not in [param available_regions].
func close_views_absent_from_region_ids(available_regions: Dictionary) -> int:
	var to_close: Array[Control] = []
	for child in get_children():
		var region: BrainRegion = _tab_child_region(child)
		if region == null:
			continue
		if FEAGIUtils.region_tab_matches_loaded_genome(region.region_ID, available_regions):
			continue
		to_close.append(child as Control)
	for view in to_close:
		_remove_control_view_as_tab(view)
	return to_close.size()


## A brain loaded again has the same region IDs but new objects. Opens every 2D view anew that still shows an old one.
func renew_outdated_CBs(available_regions: Dictionary) -> void:
	var shown: Control = get_tab_control(current_tab) if current_tab >= 0 else null
	for child in get_children():
		if not child is CircuitBuilder or (child as CircuitBuilder).representing_region == null:
			continue
		var region: BrainRegion = available_regions.get((child as CircuitBuilder).representing_region.region_ID)
		if region == null or region == (child as CircuitBuilder).representing_region:
			continue
		var new_cb: CircuitBuilder = PREFAB_CIRCUITBUILDER.instantiate()
		_add_control_view_as_tab(new_cb)
		new_cb.setup(region)
		new_cb.request_initial_fit()
		if shown == child:
			shown = new_cb
		_remove_control_view_as_tab(child) # last, so that the pane is never empty and stays open
	if shown != null:
		current_tab = get_tab_idx_from_control(shown)


func _tab_child_region(child: Node) -> BrainRegion:
	if child is CircuitBuilder:
		return (child as CircuitBuilder).representing_region
	if child is UI_BrainMonitor_3DScene:
		return (child as UI_BrainMonitor_3DScene).representing_region
	return null


## Closes all nonroot CB and BM views. If this results in all tabs being removed, it will emit all_tabs_removed
func close_all_nonroot_views() -> void:
	for child in get_children():
		if child is CircuitBuilder:
			var cb_region: BrainRegion = (child as CircuitBuilder).representing_region
			if cb_region == null or not cb_region.is_root_region():
				child.queue_free()
			continue
		elif child is UI_BrainMonitor_3DScene:
			var bm_region: BrainRegion = (child as UI_BrainMonitor_3DScene).representing_region
			if bm_region == null or not bm_region.is_root_region():
				child.queue_free()
			continue
	
	if len(get_children()) == 0:
		all_tabs_removed.emit()

#region Queries

## Returns true if the open tab is representing the Main circuit
func is_current_top_view_root_region() -> bool:
	var top_control = get_current_tab_control()
	if top_control == null:
		return false
	
	if top_control is CircuitBuilder:
		var cb = top_control as CircuitBuilder
		if cb.representing_region == null:
			return false
		return cb.representing_region.is_root_region()
	elif top_control is CircuitSchematic:
		return false
	elif top_control is UI_BrainMonitor_3DScene:
		var bm = top_control as UI_BrainMonitor_3DScene
		if bm.representing_region == null:
			return false
		return bm.representing_region.is_root_region()
	
	push_error("UI: Unknown top control!")
	return false

## Returns true if we have a CB of the specified region
func does_contain_CB_of_region(searching_region: BrainRegion) -> bool:
	for child in get_children():
		if child is CircuitBuilder:
			if (child as CircuitBuilder).representing_region.region_ID == searching_region.region_ID:
				return true
	return false

## Returns the CB of the given region. Returns null if it doesn't exist
func return_CB_of_region(searching_region: BrainRegion) -> CircuitBuilder:
	for child in get_children():
		if child is CircuitBuilder:
			if (child as CircuitBuilder).representing_region.region_ID == searching_region.region_ID:
				return (child as CircuitBuilder)
	return null

## Returns the [CircuitSchematic] tab, or null if this container doesn't hold it
func return_circuit_schematic() -> CircuitSchematic:
	for child in get_children():
		if child is CircuitSchematic:
			return child as CircuitSchematic
	return null

## Returns true if we have a BM of the specified region
func does_contain_BM_of_region(searching_region: BrainRegion) -> bool:
	for child in get_children():
		if child is UI_BrainMonitor_3DScene:
			var monitor := child as UI_BrainMonitor_3DScene
			if monitor.representing_region != null and monitor.representing_region.region_ID == searching_region.region_ID:
				return true
	return false

## Returns the BM of the given region. Returns null if it doesn't exist
func return_BM_of_region(searching_region: BrainRegion) -> UI_BrainMonitor_3DScene:
	for child in get_children():
		if child is UI_BrainMonitor_3DScene:
			var monitor := child as UI_BrainMonitor_3DScene
			if monitor.representing_region != null and monitor.representing_region.region_ID == searching_region.region_ID:
				return monitor
	return null

## Tab page for [param idx]. Uses [method TabContainer.get_tab_control], not [method Node.get_child]:
## this node also has non-tab children (tooltip manager, timer) so child index != tab index.
func get_tab_IDX_as_control(idx: int) -> Control:
	if idx < 0 or idx >= get_tab_count():
		return null
	return get_tab_control(idx)


## Debug string for tab close logging (region id / type).
func _tab_close_target_description(control: Control) -> String:
	if control == null:
		return "null"
	if control is CircuitBuilder:
		var c := control as CircuitBuilder
		if c.representing_region != null:
			return "CircuitBuilder region_id=%s name=%s" % [c.representing_region.region_ID, c.representing_region.friendly_name]
		return "CircuitBuilder (no region)"
	if control is UI_BrainMonitor_3DScene:
		var b := control as UI_BrainMonitor_3DScene
		if b.representing_region != null:
			return "BrainMonitor3D region_id=%s name=%s" % [b.representing_region.region_ID, b.representing_region.friendly_name]
		return "BrainMonitor3D (no region)"
	if control is CircuitSchematic:
		return "CircuitSchematic"
	return control.get_class()


#endregion
func _on_user_close_tab(tab_idx: int) -> void:
	var tab_count: int = get_tab_count()
	var target: Control = get_tab_IDX_as_control(tab_idx)
	print(
		"[UITabContainer] tab_close_pressed: tab_idx=%s tab_count=%s target=%s"
		% [tab_idx, tab_count, _tab_close_target_description(target)]
	)
	if target == null:
		push_error("[UITabContainer] tab_close_pressed: no control at tab_idx %s — abort" % tab_idx)
		return
	# Closing the "Main" (root) tab used to always call close_split_view() and skip tab removal.
	# With multiple circuit tabs, that collapsed the whole split and left the Main tab open — felt
	# like a broken close or an accidental split exit. Only exit split layout when this is the
	# last tab; otherwise remove the root tab like any other tab.
	if target is UI_BrainMonitor_3DScene:
		var bm := target as UI_BrainMonitor_3DScene
		if bm.representing_region != null and bm.representing_region.is_root_region():
			if get_tab_count() <= 1:
				var temp_split := BV.UI.get_node("CB_Holder") as TempSplit
				if temp_split != null:
					BV.UI.views.close_split_view() # also tells the View menu
					print(
						"[UITabContainer] tab close success: split view closed via root BrainMonitor tab (last tab), TempSplit=%s"
						% temp_split.get_path()
					)
				else:
					push_warning("[UITabContainer] tab close: root BM last tab but CB_Holder missing")
				return
	if target is CircuitBuilder:
		var cb := target as CircuitBuilder
		if cb.representing_region != null and cb.representing_region.is_root_region():
			if get_tab_count() <= 1:
				if BV.UI.root_UI_view.has_3d_tabs(): # only the 2D pane goes, the 3D tabs stay
					BV.UI.root_UI_view.show_2d_pane(false)
					return
				var temp_split_cb := BV.UI.get_node("CB_Holder") as TempSplit
				if temp_split_cb != null:
					BV.UI.views.close_split_view()
					print(
						"[UITabContainer] tab close success: split view closed via root CircuitBuilder tab (last tab), TempSplit=%s"
						% temp_split_cb.get_path()
					)
				else:
					push_warning("[UITabContainer] tab close: root CB last tab but CB_Holder missing")
				return
	_remove_control_view_as_tab(target)

func _on_top_tab_change(_tab_index: int) -> void:
	var top_control = get_tab_IDX_as_control(_tab_index)
	SelectionActions.use_view(top_control)
	if top_control is UI_BrainMonitor_3DScene:
		var bm := top_control as UI_BrainMonitor_3DScene
		if bm.representing_region != null and bm.representing_region.is_root_region():
			_tab_bar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
			return
	if top_control is CircuitBuilder:
		var cb := top_control as CircuitBuilder
		cb.request_initial_fit()
		if cb.representing_region != null and cb.representing_region.is_root_region():
			_tab_bar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
			return
	if is_current_top_view_root_region():
		_tab_bar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_NEVER
	else:
		_tab_bar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
	# HACK CB
	var cb: CircuitBuilder = get_tab_IDX_as_control(_tab_index) as CircuitBuilder
	#BV.UI.selection_system.clear_all_highlighted()

func _add_control_view_as_tab(region_view: Control) -> void:
	if region_view is CircuitBuilder:
		var cb: CircuitBuilder = region_view as CircuitBuilder
		add_child(cb)
		var tab_idx: int = get_tab_idx_from_control(cb)
		set_tab_icon(tab_idx , ICON_CB)
		_apply_tab_icon_max_width()
		current_tab = tab_idx
		cb.user_request_viewing_subregion.connect(_internal_CB_requesting_CB_view_of_region)
		return
	elif region_view is CircuitSchematic:
		add_child(region_view)
		var schematic_tab_idx: int = get_tab_idx_from_control(region_view)
		set_tab_icon(schematic_tab_idx, ICON_SCHEMATIC)
		_apply_tab_icon_max_width()
		current_tab = schematic_tab_idx
		return
	elif region_view is UI_BrainMonitor_3DScene:
		var bm: UI_BrainMonitor_3DScene = region_view as UI_BrainMonitor_3DScene
		add_child(bm) # Add to tab container
		var tab_idx: int = get_tab_idx_from_control(bm)
		set_tab_icon(tab_idx , ICON_BM)
		_apply_tab_icon_max_width()
		current_tab = tab_idx
		return
	push_error("UI: Unknown control type added to UITabContainer! Ignoring!")

func _add_control_view_as_tab_with_region_info(region_view: Control, region: BrainRegion) -> void:
	if region_view is UI_BrainMonitor_3DScene:
		var bm: UI_BrainMonitor_3DScene = region_view as UI_BrainMonitor_3DScene
		add_child(bm) # Add to tab container
		var tab_idx: int = get_tab_idx_from_control(bm)
		set_tab_icon(tab_idx , ICON_BM)
		_apply_tab_icon_max_width()
		current_tab = tab_idx
		return
	else:
		# Fallback to regular method for non-BM controls
		_add_control_view_as_tab(region_view)

func _remove_control_view_as_tab(region_view: Control) -> void:
	var desc: String = _tab_close_target_description(region_view)
	var tabs_before: int = get_tab_count()
	if region_view is CircuitBuilder:
		var cb: CircuitBuilder = region_view as CircuitBuilder
		if cb.user_request_viewing_subregion.is_connected(_internal_CB_requesting_CB_view_of_region):
			cb.user_request_viewing_subregion.disconnect(_internal_CB_requesting_CB_view_of_region)
		remove_child(cb)
		cb.queue_free()
	elif region_view is CircuitSchematic:
		remove_child(region_view)
		region_view.queue_free()
	elif region_view is UI_BrainMonitor_3DScene:
		var bm: UI_BrainMonitor_3DScene = region_view as UI_BrainMonitor_3DScene
		# Clean up any open previews before removing
		bm.preview_placement.clear_all_open_previews()
		if bm.transforms.is_transform_manipulation_active():
			bm.transforms.cancel_transform_manipulation() # else Ctrl+Z would undo the step before a move that was never finished
			BV.WM.force_close_window.call_deferred(QuickCorticalMenu.WINDOW_NAME) # it comes back after a move, over a view that is gone
		remove_child(bm)
		bm.queue_free()
	else:
		push_error("[UITabContainer] _remove_control_view_as_tab: unsupported control %s" % desc)
		return
	var tabs_after: int = get_tab_count()
	print(
		"[UITabContainer] tab close success: removed tab (%s) remaining_tab_count=%s (was %s)"
		% [desc, tabs_after, tabs_before]
	)
	if tabs_after == 0:
		all_tabs_removed.emit()
		print("[UITabContainer] tab close success: all_tabs_removed emitted")

func _internal_CB_requesting_CB_view_of_region(region: BrainRegion) -> void:
	requested_view_region_as_CB.emit(region, self)

func _check_tab_visibility(region: BrainRegion, bm: UI_BrainMonitor_3DScene) -> void:
	var tab_idx = get_tab_idx_from_control(bm)
	if tab_idx >= 0:
		current_tab = tab_idx
	else:
		push_error("UITabContainer: Could not find tab for brain monitor")

func _setup_custom_tooltip_manager() -> void:
	var tooltip_manager_script = load("res://BrainVisualizer/UI/GenericElements/CustomTooltip/CustomTopBarTooltipManager.gd")
	_tooltip_manager = Node.new()
	_tooltip_manager.set_script(tooltip_manager_script)
	_tooltip_manager.name = "TabCustomTooltipManager"
	_tooltip_manager.tooltip_canvas_layer = TAB_TOOLTIP_CANVAS_LAYER
	_tooltip_manager.reparent_tooltip_canvas_to_uIManager = true
	add_child(_tooltip_manager)
	
	_tab_tooltip_timer = Timer.new()
	_tab_tooltip_timer.name = "TabTooltipDelayTimer"
	_tab_tooltip_timer.one_shot = true
	_tab_tooltip_timer.wait_time = TAB_TOOLTIP_DELAY_SEC
	add_child(_tab_tooltip_timer)
	_tab_tooltip_timer.timeout.connect(_on_tab_tooltip_delay_timeout)
	
	if _tab_bar:
		_tab_bar.gui_input.connect(_on_tab_bar_gui_input)
		_tab_bar.mouse_exited.connect(_on_tab_bar_mouse_exited)

func _on_tab_tooltip_delay_timeout() -> void:
	var idx: int = _pending_tab_idx_for_tooltip
	if idx < 0 or idx >= get_tab_count():
		return
	if _tooltip_manager == null or not is_instance_valid(_tooltip_manager):
		return
	var control: Control = get_tab_control(idx)
	var tooltip_text: String = _get_tooltip_for_tab(control)
	if _tooltip_manager.has_method("show_tooltip_at_tab"):
		_tooltip_manager.show_tooltip_at_tab(tooltip_text, _tab_bar, idx)
	elif _tooltip_manager.has_method("show_tooltip"):
		_tooltip_manager.show_tooltip(tooltip_text, _tab_bar)

func _on_tab_bar_mouse_exited() -> void:
	_pending_tab_idx_for_tooltip = -1
	if _tab_tooltip_timer:
		_tab_tooltip_timer.stop()
	if _tooltip_manager and _tooltip_manager.has_method("hide_tooltip"):
		_tooltip_manager.hide_tooltip()

func _on_tab_bar_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mouse_event = event as InputEventMouseMotion
		var tab_idx = _get_tab_at_position(mouse_event.position)
		
		if tab_idx >= 0 and tab_idx < get_tab_count():
			if tab_idx != _pending_tab_idx_for_tooltip:
				_pending_tab_idx_for_tooltip = tab_idx
				if _tab_tooltip_timer:
					_tab_tooltip_timer.start()
		else:
			_pending_tab_idx_for_tooltip = -1
			if _tab_tooltip_timer:
				_tab_tooltip_timer.stop()
			if _tooltip_manager and _tooltip_manager.has_method("hide_tooltip"):
				_tooltip_manager.hide_tooltip()
	elif event is InputEventMouseButton:
		_tab_tooltip_timer.stop() # a tab that is being closed or dragged needs no name
		var mouse_button = event as InputEventMouseButton
		if not mouse_button.pressed:
			_tab_bar.release_focus.call_deferred() # else the arrow keys go through the tabs instead of moving the camera
			if _tooltip_manager and _tooltip_manager.has_method("hide_tooltip"):
				_tooltip_manager.hide_tooltip()

func _get_tab_at_position(position: Vector2) -> int:
	if _tab_bar == null:
		return -1
	
	var tab_count = get_tab_count()
	
	for i in range(tab_count):
		var tab_rect = _tab_bar.get_tab_rect(i)
		if position.x >= tab_rect.position.x and position.x <= tab_rect.position.x + tab_rect.size.x:
			if position.y >= tab_rect.position.y and position.y <= tab_rect.position.y + tab_rect.size.y:
				return i
	
	return -1

## Two circuits may have the same name. Then their tabs say where each one is.
func name_tabs() -> void:
	var regions: Array[BrainRegion] = []
	for index in get_tab_count():
		var view: Control = get_tab_control(index)
		regions.append(view.representing_region if view is CircuitBuilder or view is UI_BrainMonitor_3DScene else null)
	for index in regions.size():
		var region: BrainRegion = regions[index]
		if region == null:
			continue
		var title: String = region.shown_name
		var has_namesake: bool = regions.any(func(other: BrainRegion) -> bool: return other != null and other.shown_name == region.shown_name and other.current_parent_region != region.current_parent_region)
		if has_namesake and region.current_parent_region != null:
			title += " (%s)" % region.current_parent_region.shown_name
		if get_tab_title(index) != title:
			set_tab_title(index, title)


func _get_tooltip_for_tab(control: Control) -> String:
	if control is CircuitBuilder:
		var cb = control as CircuitBuilder
		if cb.representing_region:
			return "Circuit Builder: " + cb.representing_region.shown_name
		return "Circuit Builder"
	elif control is UI_BrainMonitor_3DScene:
		var bm = control as UI_BrainMonitor_3DScene
		if bm.representing_region:
			return bm.representing_region.shown_name
		return "Main View"
	return get_tab_title(get_tab_idx_from_control(control))

func get_custom_tooltip_manager() -> Node:
	return _tooltip_manager
