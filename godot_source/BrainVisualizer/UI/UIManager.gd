extends Node
class_name UIManager
## Manages UI aspects of BV as a whole

const PREFAB_CB: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CircuitBuilder.tscn")
const EscapeSelectionDismissLib = preload("res://addons/UI_BrainMonitor/EscapeSelectionDismiss.gd")

# TODO dev menu - build_settings_object


## public var references and init for this object

## Its parts
var theming: InterfaceTheming = InterfaceTheming.new(self) ## The theme, and how large the interface is drawn.
var views: OpenViews = OpenViews.new(self) ## The 2D and 3D views that are open: finding the right one, opening circuits in them, and what the pointer is over.
var connection_inspector: ConnectionInspectorSwitch = ConnectionInspectorSwitch.new(self) ## Turns the connection inspector on and off in the 3D views, and shows the button that stops it.
var inspectors: NeuronInspectors = NeuronInspectors.new(self) ## What the voxel and memory inspectors show: asks FEAGI about a neuron, and follows the pointer in live mode.
var camera_bar: CameraBar = CameraBar.new(self) ## The bar with the buttons for camera animations.
var voxel_capture: VoxelCapture = VoxelCapture.new(self) ## Copying and pasting selected neurons, and the panel that lists them.
var firing_recorder: FiringRecorderBar = FiringRecorderBar.new(self) ## The bar that records which neurons of the selected areas fire.
var undo: UndoSteps = UndoSteps.new(self) ## Ctrl+Z and Ctrl+Y: what may be undone, one step at a time, and what to say when FEAGI refuses.
var news: AreaNews = AreaNews.new(self) ## Messages about areas and connection rules that came, changed or went.
var loading: LoadingScreen = LoadingScreen.new(self) ## The screen shown while a brain loads and while BV quits.
var manual_firing: ManualFiring = ManualFiring.new(self) ## Firing the selected neurons with Space.

var window_manager:
	get: return _window_manager
var notification_system: NotificationSystem:
	get: return _notification_system
var top_bar: TopBar:
	get: return _top_bar
var root_UI_view: UIView:
	get: return _root_UI_view
var selection_system: SelectionSystem:
	get: return _selection_system
var genome_history: GenomeHistory = GenomeHistory.new()
var genome_saver: GenomeSaver = GenomeSaver.new()
var explorer: Explorer = Explorer.new()
var workspace: Workspace = Workspace.new()

# Main brain monitor instance - public access
var temp_root_bm: UI_BrainMonitor_3DScene = null
var qc_guide_source_bm: UI_BrainMonitor_3DScene = null

## Where the last area was made in this session, and its size. The next one is suggested beside it.
var last_created_cortical_location: Vector3i = Vector3i.ZERO
var last_created_cortical_size: Vector3i = Vector3i.ZERO
var _top_bar: TopBar
var _window_manager
var _root_UI_view: UIView
var _notification_system: NotificationSystem
var _version_label: Label
var _selection_system: SelectionSystem
var _temp_bm_holder: UI_Capsules_Capsule
var _temp_bm_camera_pos: Vector3 = Vector3(0,0,0)
var _temp_bm_camera_rot: Vector3
var _fps_label: Label
var _genome_confirm_retry_in_flight: bool = false


func _enter_tree():
	for part: UIPart in [theming, views, connection_inspector, inspectors, camera_bar, voxel_capture, firing_recorder, undo, news, loading, manual_firing]:
		add_child(part)
	theming.start()


func _process(_delta: float):
	if _fps_label:
		var fps = Engine.get_frames_per_second()
		_fps_label.text = "%d FPS" % fps


func _ready():
	_notification_system = $MessageLayer/NotificationSystem
	_top_bar = $TopBar
	_window_manager = $FloatingWindowsLayer/WindowManager
	_version_label = $VersionLabel
	_root_UI_view = $CB_Holder/UIView
	_selection_system = SelectionSystem.new()
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(_selection_system.drop_removed_area)
	_selection_system.highlighted_objects_changed.connect(firing_recorder.on_selection_highlighted_objects_changed)
	_selection_system.highlighted_objects_changed.connect(_drop_toolbar_without_selection.unbind(1), CONNECT_DEFERRED)
	loading.loading_status_label = $LoadingScreenOverlayLayer/TempLoadingScreen/LoadingOverlay/VBoxContainer/StatusLabel
	
	_version_label.text = Time.get_datetime_string_from_unix_time(BVVersion.brain_visualizer_timestamp)
	_top_bar.resized.connect(_top_bar_resized)
	_setup_workspace()
	get_viewport().gui_focus_changed.connect(func(control: Control) -> void:
		if control is LineEdit and Input.is_key_pressed(KEY_TAB): # tabbed into: typing replaces what is there
			(control as LineEdit).select_all.call_deferred())
	
	connection_inspector.setup_connection_inspector_stop_overlay()
	camera_bar.setup_camera_presentation_overlay()
	voxel_capture.setup_voxel_capture_overlay()
	firing_recorder.setup_area_firing_recorder_overlay()
	for layer: CanvasLayer in [connection_inspector.connection_inspector_stop_layer, camera_bar.camera_presentation_layer, voxel_capture.voxel_capture_layer, firing_recorder.area_firing_recorder_layer]:
		workspace.add_view(layer.get_child(0) as Control)
	
	# Connect cortical area cache signals
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_added.connect(news.proxy_notification_cortical_area_added)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(news.proxy_notification_cortical_area_removed)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_about_to_be_removed.connect(news.on_genome_object_removed)
	FeagiCore.feagi_local_cache.brain_regions.region_about_to_be_removed.connect(news.on_genome_object_removed)
	FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mass_updated.connect(news.proxy_notification_cortical_area_updated)
	#FeagiCore.feagi_local_cache.cortical_areas.cortical_area_mappings_changed.connect(_proxy_notification_mappings_updated)
	FeagiCore.feagi_local_cache.morphologies.morphology_added.connect(news.proxy_notification_morphology_added)
	FeagiCore.feagi_local_cache.morphologies.morphology_about_to_be_removed.connect(news.proxy_notification_morphology_removed)
	#FeagiCore.feagi_local_cache.morphologies.morphology_updated.connect(_proxy_notification_morphology_updated)
	FeagiCore.feagi_local_cache.brain_readiness_changed.connect(loading.on_brain_readiness_changed)
	FeagiCore.feagi_local_cache.genome_loading_changed.connect(loading.on_genome_loading_changed)
	FeagiCore.feagi_local_cache.genome_availability_changed.connect(loading.on_genome_availability_changed)
	FeagiCore.feagi_local_cache.genome_cache_replaced.connect(_on_genome_cache_replaced)
	FeagiCore.network.connection_state_changed.connect(loading.on_connection_state_changed)
	FeagiCore.network.visualization_link_health_changed.connect(loading.on_websocket_health_changed)
	FeagiCore.genome_load_state_changed.connect(_on_genome_load_state_changed)
	add_child(genome_saver)
	FeagiCore.feagi_local_cache.brain_differs.connect(genome_saver._on_brain_differs)
	device_messages = DeviceMessages.new()
	add_child(device_messages)
	FeagiCore.feagi_local_cache.devices_read.connect(device_messages.on_devices_read)
	FeagiCore.burst_rate_changed_elsewhere.connect(device_messages.on_rate_changed_elsewhere)
	undo.sync_position_history_acceptance(FeagiCore.genome_load_state)
	BV.UI.selection_system.objects_selection_event_called.connect(_selection_processing)

	_setup_visible_caret_style_globally()




## Applies [VisibleCaretStyle] to controls already under this manager and subscribes to new nodes (spawned windows, reparented popups).
func _setup_visible_caret_style_globally() -> void:
	if not get_tree().node_added.is_connected(_on_node_added_apply_visible_caret):
		get_tree().node_added.connect(_on_node_added_apply_visible_caret)
	call_deferred("_apply_visible_caret_to_existing_ui_nodes")


func _apply_visible_caret_to_existing_ui_nodes() -> void:
	VisibleCaretStyle.apply_to_subtree(self)


func _on_node_added_apply_visible_caret(node: Node) -> void:
	if node is LineEdit:
		VisibleCaretStyle.apply_to_line_edit(node as LineEdit)
	elif node is TextEdit:
		VisibleCaretStyle.apply_to_text_edit(node as TextEdit)
	elif node is SpinBox:
		var le: LineEdit = (node as SpinBox).get_line_edit()
		if le != null:
			VisibleCaretStyle.apply_to_line_edit(le)
	elif node is Slider:
		_leave_wheel_to_page(node)


## The wheel scrolls the page a slider is on. It must not change the values that pass under the pointer.
static func _leave_wheel_to_page(slider: Slider) -> void:
	var parent := slider.get_parent()
	while parent is Control:
		if parent is ScrollContainer:
			slider.scrollable = false
			return
		parent = parent.get_parent()


## The small toolbar acts on what is selected, so it goes when BV itself clears the selection.
func _drop_toolbar_without_selection() -> void:
	var toolbar := _window_manager.loaded_windows.get(QuickCorticalMenu.WINDOW_NAME) as QuickCorticalMenu
	if toolbar != null and is_instance_valid(toolbar) and not toolbar.is_queued_for_deletion() and toolbar.is_about_selection() and not _selection_system.has_highlighted_objects():
		_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)


## Interactions with FEAGICORE
## Called from above when we are about to reset genome, may want to clear some things...
func FEAGI_about_to_reset_genome() -> void:
	if camera_bar.camera_shot != null:
		camera_bar.camera_shot.on_brain_replaced()
	_notification_system.add_notification("Reloading Genome...")
	_window_manager.force_close_all_windows()
	if _selection_system:
		_selection_system.clear_all_highlighted()
	firing_recorder.reset_area_firing_recorder_state()
	_root_UI_view.reset()
	#_root_UI_view.close_all_non_root_brain_region_views()
	#toggle_loading_screen(true)
	if _temp_bm_holder:
		(_temp_bm_holder.get_holding_UI() as UI_BrainMonitor_3DScene).preview_placement.clear_all_open_previews()
		_temp_bm_camera_pos = temp_root_bm.get_node("SubViewport/Center/PancakeCam").position
		_temp_bm_camera_rot = temp_root_bm.get_node("SubViewport/Center/PancakeCam").rotation
		_temp_bm_holder.queue_free()
	


## Called from above when we have no genome, disable UI elements that connect to it
func FEAGI_no_genome() -> void:
	window_manager.force_close_all_windows()
	top_bar.toggle_buttons_interactability(false)
	
	# CRITICAL: Mark 3D scene as not instantiated when genome is lost
	loading.scene_is_ready = false
	
	# Force loading screen check to show loading screen again
	loading.update_loading_screen_visibility()


## Handle completed genome cache replacement events
func _on_genome_cache_replaced() -> void:
	genome_history.clear()
	loading.update_loading_status("Updating brain visualizer cache...")
	# Same-session genome loads keep the UI mounted (trainer / in-process upload).
	# Full reloads rebuild tabs in FEAGI_confirmed_genome. Only the READY path
	# can leave previous-genome region tabs visible.
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	_on_brain_replaced.call_deferred()
	if _root_UI_view != null:
		var root: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
		var tabs := _root_UI_view._get_primary_child() as UITabContainer
		# Another brain has a root with another ID. Its 2D view opens before the old one closes, so the pane stays.
		if root != null and tabs != null and _root_UI_view.return_UITabContainer_holding_CB_of_given_region(root) == null:
			tabs.spawn_CB_of_region(root)
		_root_UI_view.close_views_absent_from_genome()
		for container in _root_UI_view.get_recursive_UITabContainer_children():
			container.renew_outdated_CBs(FeagiCore.feagi_local_cache.brain_regions.available_brain_regions)
		views.collapse_split_if_region_tabs_empty()


## A brain was opened over the one that ran, or another program loaded one. BV stays up, so the load state does not change.
func _on_brain_replaced() -> void:
	genome_saver.forget() # Ctrl+S must not write this brain over the file of the last one
	voxel_capture.handle_voxel_selection_cleared() # else Ctrl+C copies neurons of the last brain
	_selection_system.clear_all_highlighted() # and the panel would describe what is gone
	UI_BrainMonitor_CorePlates.forget()
	genome_saver.brain_is_ready()
	if (get_node_or_null("CB_Holder") as TempSplit) != null and (get_node("CB_Holder") as TempSplit).current_state == TempSplit.STATES.CB_FULL:
		top_bar._set_split(TempSplit.STATES.CB_CLOSED) # a brain is first seen in 3D
	_open_empty_project()


## Handle genome load state changes to show/hide loading screen
func _on_genome_load_state_changed(current_state: FeagiCore.GENOME_LOAD_STATE, _prev_state: FeagiCore.GENOME_LOAD_STATE) -> void:
	undo.sync_position_history_acceptance(current_state)
	loading.update_loading_screen_visibility()


func start_project() -> void:
	_close_empty_split() # not only after the question below is answered
	if await genome_saver.offer_lost_project():
		return
	if not await genome_saver.replace_untouched_starter(): # when it is replaced, _on_brain_replaced opens the new one
		_open_empty_project()


var device_messages: DeviceMessages
var _brains_opened: int = 0


## A new project has one circuit with nothing in it. That is where the work starts, so it opens by itself.
func _open_empty_project() -> void:
	_brains_opened += 1
	FeagiCore.requests.areas.learn_memory_twins()
	if _brains_opened > 1:
		device_messages.opened_at = Time.get_ticks_msec()
		get_node("/root/DesktopTeamEvents").start_over()
	for attempt in 40: # the main view comes a little after the genome
		if temp_root_bm != null and temp_root_bm.framing.has_auto_framed_once:
			break
		await get_tree().create_timer(0.25).timeout
	if genome_saver.brings_own_views:
		_root_UI_view.close_all_non_root_brain_region_views()
		await get_tree().process_frame
		await get_tree().process_frame
	_close_empty_split()
	var cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var circuits: Array = cache.brain_regions.available_brain_regions.values().filter(func(region: BrainRegion) -> bool: return not region.is_root_region())
	var only_core: bool = cache.cortical_areas.available_cortical_areas.values().all(func(area: AbstractCorticalArea) -> bool:
		return AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID))
	if circuits.size() == 1 and only_core and temp_root_bm != null and not views.is_split_view_open():
		views.open_circuit_in_3d(circuits[0])
		await get_tree().create_timer(0.5).timeout # the main view has become narrower
		if temp_root_bm != null:
			temp_root_bm.framing.refit_opening_view()
	elif await SavedViews.restore(genome_saver.path):
		pass
	elif _brains_opened > 1 and temp_root_bm != null: # the camera still stands where the last brain was
		temp_root_bm.framing.frame_all()


## After a restart of FEAGI the circuits that stood there are gone.
func _close_empty_split() -> void:
	if views.is_split_view_open() and not _root_UI_view.is_2d_pane_shown() and not _root_UI_view.has_3d_tabs():
		views.close_split_view()


## Called from above when we confirmed genome to feagi, enable UI elements that connect to it
func FEAGI_confirmed_genome() -> void:
	top_bar.toggle_buttons_interactability(true)
	
	if !FeagiCore.feagi_local_cache.brain_regions.is_root_available():
		loading.update_loading_status("Waiting for Main circuit data...")
		if not _genome_confirm_retry_in_flight:
			_genome_confirm_retry_in_flight = true
			var retry_delay_seconds: float = 0.0
			if FeagiCore.feagi_settings != null:
				retry_delay_seconds = FeagiCore.feagi_settings.seconds_between_healthcheck_pings
			if retry_delay_seconds > 0.0:
				get_tree().create_timer(retry_delay_seconds).timeout.connect(_retry_confirmed_genome_init)
			else:
				call_deferred("_retry_confirmed_genome_init")
		return
	_genome_confirm_retry_in_flight = false
	
	var root_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	
	var initial_tabs: Array[Control]
	#TODO need a better function to add CB in general
	var cb: CircuitBuilder = PREFAB_CB.instantiate()
	initial_tabs = [cb]
	_root_UI_view.reset()
	_root_UI_view.set_this_as_root_view()
	# CircuitBuilder must be in the scene tree before setup(): GraphEdit only wires item_rect_changed to
	# _connection_layer when that layer is in-tree at GraphElement add_child_notify time.
	_root_UI_view.setup_as_single_tab(initial_tabs)
	cb.setup(root_region)
	
	# temp BM
	_temp_bm_holder = UI_Capsules_Capsule.spawn_uninitialized_UI_in_capsule(UI_Capsules_Capsule.HELD_TYPE.BRAIN_MONITOR)
	if _temp_bm_holder == null:
		print("UIMANAGER: [3D_SCENE_DEBUG] ❌ CRITICAL: Failed to create brain monitor capsule!")
		return
	
	$test.add_child(_temp_bm_holder)
	
	var brain_monitor: UI_BrainMonitor_3DScene = _temp_bm_holder.get_holding_UI() as UI_BrainMonitor_3DScene
	if brain_monitor == null:
		print("UIMANAGER: [3D_SCENE_DEBUG] ❌ CRITICAL: Failed to get brain monitor UI component!")
		return
	
	workspace.add_view(brain_monitor)
	brain_monitor.setup(root_region)
	brain_monitor.repeated_firing.requesting_to_fire_selected_neurons.connect(manual_firing.send_activations_to_FEAGI)
	brain_monitor.requesting_to_clear_all_selected_neurons.connect(voxel_capture.handle_voxel_selection_cleared)
	# NOTE: Main brain monitor does NOT connect to central handlers to avoid infinite recursion
	# Only brain region tab monitors connect to central handlers, which then forward to main monitor
	voxel_capture.disconnect_voxel_capture_signals_from_root_bm()
	temp_root_bm = brain_monitor
	voxel_capture.connect_voxel_capture_signals_to_root_bm()
	voxel_capture.voxel_capture_selected_by_area.clear()
	voxel_capture.refresh_voxel_capture_overlay()

	# If we restored a previous camera position (e.g., genome reload), disable the startup intro this time
	if _temp_bm_camera_pos.length() > 0.01:
		brain_monitor.framing.enable_startup_camera_intro = false
	
	# CRITICAL: Mark 3D scene as fully instantiated BEFORE checking loading screen
	# This ensures loading screen is only hidden when 3D scene is actually visible
	loading.scene_is_ready = true
	
	# CRITICAL: Force loading screen visibility check NOW that 3D scene is actually ready
	# This is the ONLY safe time to hide the loading screen - after all 3D elements exist
	loading.update_loading_screen_visibility()
	
	# CRITICAL: Create visualizations for any missing child regions (e.g., after cloning)
	# This ensures cloned regions appear immediately after genome reload
	# NOTE: Root region is explicitly excluded - only child regions get plate visualizations
	brain_monitor.upkeep.create_missing_brain_region_visualizations()
	
	# ADDITIONAL: Also schedule a deferred update to catch any regions that might be added after this
	brain_monitor.upkeep.create_missing_brain_region_visualizations.call_deferred()
	if _window_manager != null and _window_manager.has_method("open_deferred_amalgamation_window"):
		_window_manager.open_deferred_amalgamation_window()
	
	if _temp_bm_camera_pos.length() > 0.01:
		temp_root_bm.get_node("SubViewport/Center/PancakeCam").position = _temp_bm_camera_pos
		temp_root_bm.get_node("SubViewport/Center/PancakeCam").rotation = _temp_bm_camera_rot
		# Clear saved camera markers so next fresh init can play intro again if desired
		_temp_bm_camera_pos = Vector3(0,0,0)
		_temp_bm_camera_rot = Vector3(0,0,0)
	
	
	# This is utter cancer
	set_advanced_mode(UserLayout.read("interface", "advanced_mode", FeagiCore._in_use_endpoint_details.is_advanced_mode))
	var option_string: String = FeagiCore._in_use_endpoint_details.theme_string
	if option_string == "":
		return
	if theming.room_factor < 1.0 or theming.user_scale_factor > 0.0:
		return
	theming.startup_scale_locked_by_endpoint = true
	var split_strings: PackedStringArray = option_string.split(" ")
	var color_setting: InterfaceTheming.THEME_COLORS
	if split_strings[0] == "Dark":
		color_setting = InterfaceTheming.THEME_COLORS.DARK
	var zoom_value: float = split_strings[1].to_float()
	theming.request_switch_to_theme(zoom_value, color_setting)
	


func _retry_confirmed_genome_init() -> void:
	_genome_confirm_retry_in_flight = false
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	FEAGI_confirmed_genome()




signal advanced_mode_setting_changed(is_in_advanced_mode: bool)
var is_in_advanced_mode: bool:
	get: return _is_in_advanced_mode


## Escape clears voxels and cortical-area highlights. Open windows also call this,
## because they receive the key before this node and mark it handled.
func dismiss_scene_selection_on_escape() -> bool:
	var monitors: Array[UI_BrainMonitor_3DScene] = views.find_all_brain_monitors_in_scene_tree()
	var manipulation_active := false
	var box_select_active := false
	var has_voxel_selection := false
	for brain_monitor in monitors:
		if brain_monitor.transforms.is_transform_manipulation_active():
			manipulation_active = true
		if brain_monitor.box_session.is_box_select_active():
			box_select_active = true
		if brain_monitor.has_selected_neurons():
			has_voxel_selection = true
	var has_genome_object_selection := _selection_system != null and _selection_system.has_highlighted_objects()
	var action: int = EscapeSelectionDismissLib.resolve(
		KEY_ESCAPE,
		KEY_NONE,
		true,
		false,
		manipulation_active,
		box_select_active,
		has_genome_object_selection,
		has_voxel_selection,
	)
	return _apply_escape_selection_action(action, monitors)


## Escape during a move, a resize or a box select is about that and nothing else. Placing something new belongs to the window
## that adds it, which may be behind the one that got the key. A question or the quick menu on top goes first.
func cancel_drag_on_escape() -> bool:
	if _window_manager.has_open_popup():
		return false
	for brain_monitor in views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_placing_new():
			continue
		if brain_monitor.transforms.is_transform_manipulation_active() or brain_monitor.box_session.is_box_select_active():
			if QuickCorticalMenu.WINDOW_NAME in _window_manager.loaded_windows:
				_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)
				return true
			return dismiss_scene_selection_on_escape()
	return false


## Enter applies the move or resize in progress, unless it belongs to a text field or to an open question.
func _confirm_manipulation_on_enter() -> bool:
	if _keybinds_shortcut_blocked_by_text() or _window_manager.has_open_popup():
		return false
	var confirmed := false
	for brain_monitor in views.find_all_brain_monitors_in_scene_tree():
		if brain_monitor.transforms.is_transform_manipulation_active():
			brain_monitor.transforms.confirm_transform_manipulation()
			confirmed = true
	return confirmed


## Space fires the selected neurons. Without this it would also press the button or list entry that was clicked last.
func _give_space_to_neurons() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if not (focused is BaseButton or focused is Tree or focused is ItemList) or _window_manager.has_open_popup():
		return
	for brain_monitor in views.find_all_brain_monitors_in_scene_tree():
		if not brain_monitor.repeated_firing._collect_selected_neuron_coordinates_by_area().is_empty():
			focused.release_focus()
			return


func _apply_escape_selection_action(action: int, monitors: Array[UI_BrainMonitor_3DScene]) -> bool:
	if action == EscapeSelectionDismissLib.ACTION.CANCEL_MANIPULATION:
		for brain_monitor in monitors:
			if brain_monitor.transforms.is_transform_manipulation_active():
				brain_monitor.transforms.cancel_transform_manipulation()
		return true
	if action == EscapeSelectionDismissLib.ACTION.CANCEL_BOX_SELECT:
		for brain_monitor in monitors:
			if brain_monitor.box_session.is_box_select_active():
				brain_monitor.box_session.cancel_box_select()
		return true
	if action != EscapeSelectionDismissLib.ACTION.CLEAR_SELECTION:
		return false
	if _selection_system != null:
		_selection_system.clear_all_highlighted()
	for brain_monitor in monitors:
		brain_monitor.repeated_firing.stop_continuous_selected_neuron_firing()
		brain_monitor.clear_all_selected_cortical_area_neurons()
	if _window_manager != null:
		_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)
	return true


const QUESTION_KEYS: Array[Key] = [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_TAB, KEY_SHIFT, KEY_CTRL, KEY_META, KEY_ALT, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
var last_user_action_msec: int = -1 ## Last click, scroll or key


## A button or switch clicked with the mouse would keep the keyboard: Enter and Space press it again, and F2, Delete and
## the like no longer reach the selection. Buttons reached with Tab keep it.
func _leave_clicked_button() -> void:
	var clicked := get_viewport().gui_get_focus_owner() as BaseButton
	if clicked != null and clicked.get_global_rect().has_point(clicked.get_global_mouse_position()):
		clicked.release_focus()


func _input(event):
	if (event is InputEventMouseButton or event is InputEventKey) and event.is_pressed():
		last_user_action_msec = Time.get_ticks_msec()
		if event is InputEventMouseButton:
			SelectionActions.use_view(get_viewport().gui_get_hovered_control())
	if event is InputEventMouseButton and not event.is_pressed():
		_leave_clicked_button.call_deferred()
	ModifierKeys.update_from_event(event) # source of truth for modifier state; never consumes the event
	if FeagiCore.feagi_settings == null:
		return
	
	if event is InputEventKey:
		var keyboard_event: InputEventKey = event as InputEventKey
		if keyboard_event.pressed and _window_manager.has_window_that_takes_keys() and keyboard_event.keycode not in QUESTION_KEYS:
			if not (get_viewport().gui_get_focus_owner() is LineEdit):
				get_viewport().set_input_as_handled()
				if keyboard_event.keycode == KEY_DELETE and not keyboard_event.echo and not _window_manager.has_open_popup():
					_notification_system.add_notification("Finish or close Duplicate Area first.")
			return
		if keyboard_event.pressed and SelectionActions.line_up_key(keyboard_event):
			get_viewport().set_input_as_handled()
			return
		if keyboard_event.pressed and not keyboard_event.echo:
			if keyboard_event.keycode == KEY_ESCAPE or keyboard_event.physical_keycode == KEY_ESCAPE:
				if cancel_drag_on_escape() or (not _window_manager.has_open_popup() and connection_inspector.stop_visible_inspector_on_escape(keyboard_event)): # a question comes first
					get_viewport().set_input_as_handled()
					return
				var field := get_viewport().gui_get_focus_owner() as AbstractLineInput
				if field != null: # it only leaves the field
					field.cancel_typing()
					field.release_focus()
					get_viewport().set_input_as_handled()
					return
				if (explorer.search.has_focus() and explorer.clear_search()) or dismiss_scene_selection_on_escape() \
						or (not _window_manager.has_open_popup() and explorer.clear_search()):
					get_viewport().set_input_as_handled()
					return
				if firing_recorder.area_firing_recorder_wanted and not firing_recorder.area_firing_recorder.is_recording() and not _window_manager.has_open_popup():
					firing_recorder.show_area_firing_recorder(false)
					get_viewport().set_input_as_handled()
					return
				if voxel_capture.voxel_capture_wanted and not _window_manager.has_open_popup():
					voxel_capture.show_voxel_capture(false)
					get_viewport().set_input_as_handled()
					return
			if keyboard_event.keycode == KEY_ENTER or keyboard_event.keycode == KEY_KP_ENTER:
				if _confirm_manipulation_on_enter():
					get_viewport().set_input_as_handled()
					return
			if keyboard_event.keycode == KEY_SPACE:
				_give_space_to_neurons()
			if keyboard_event.keycode == KEY_C and (keyboard_event.ctrl_pressed or keyboard_event.meta_pressed):
				if voxel_capture.can_copy_voxels_from_selection() and voxel_capture.copy_selected_voxels_to_clipboard():
					get_viewport().set_input_as_handled()
					return
				if not keyboard_event.echo and selection_system.has_highlighted_objects() and not KeybindCatalog.focus_blocks_keybinds(get_viewport().gui_get_focus_owner()):
					_notification_system.add_notification("Ctrl+C copies selected neurons. Ctrl+D duplicates an area or circuit.")
			if keyboard_event.keycode == KEY_V and (keyboard_event.ctrl_pressed or keyboard_event.meta_pressed):
				if voxel_capture.try_paste_clipboard_voxels_to_hovered_area():
					get_viewport().set_input_as_handled()
					return
			var save_shortcut := GenomeSaver.file_shortcut(keyboard_event.keycode, keyboard_event.ctrl_pressed or keyboard_event.meta_pressed, keyboard_event.shift_pressed, keyboard_event.alt_pressed)
			if save_shortcut != &"":
				get_viewport().set_input_as_handled()
				genome_saver.run(save_shortcut)
				return
			var selection_action := SelectionActions.shortcut(keyboard_event.keycode, keyboard_event.ctrl_pressed or keyboard_event.meta_pressed, keyboard_event.shift_pressed, keyboard_event.alt_pressed)
			if selection_action != &"" and SelectionActions.run(selection_action):
				get_viewport().set_input_as_handled()
				return
			if GlobalSearchCatalog.is_search_shortcut(
				keyboard_event.keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				get_viewport().set_input_as_handled()
				open_search()
				return
			if KeybindCatalog.is_keybinds_shortcut(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				_toggle_keybinds()
				return
			var panel := Workspace.panel_for_key(keyboard_event)
			if panel != Workspace.SIDE_NONE and not _keybinds_shortcut_blocked_by_text():
				get_viewport().set_input_as_handled()
				workspace.toggle(panel as Workspace.SIDE)
				return
			if KeybindCatalog.is_connection_inspector_shortcut(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			):
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				connection_inspector.toggle_connection_inspector()
				return
			var split_digit: int = KeybindCatalog.split_layout_digit(
				keyboard_event.keycode,
				keyboard_event.physical_keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			)
			if split_digit != 0:
				if _keybinds_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				views.apply_split_layout_digit(split_digit)
				return
			var history_shortcut: StringName = GenomeHistory.history_shortcut(
				keyboard_event.keycode,
				keyboard_event.ctrl_pressed or keyboard_event.meta_pressed,
				keyboard_event.shift_pressed,
				keyboard_event.alt_pressed,
				true,
				false
			)
			if history_shortcut != &"":
				if _position_history_shortcut_blocked_by_text():
					return
				get_viewport().set_input_as_handled()
				undo.undo_or_redo(history_shortcut == &"redo")
		if keyboard_event.keycode == FeagiCore.feagi_settings.developer_menu_hotkey:
			if !keyboard_event.pressed:
				return
			if !FeagiCore.feagi_settings.allow_developer_menu:
				return
			show_developer_menu()


var _is_in_advanced_mode: bool = false


## K opens the shortcuts table. The same key closes it when it is already open.
func _toggle_keybinds() -> void:
	if _window_manager == null:
		return
	if WindowKeybinds.WINDOW_NAME in _window_manager.loaded_windows:
		_window_manager.force_close_window(WindowKeybinds.WINDOW_NAME)
		return
	_window_manager.spawn_keybinds()


func _keybinds_shortcut_blocked_by_text() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	return KeybindCatalog.focus_blocks_keybinds(viewport.gui_get_focus_owner())


## Ctrl/Cmd+F: the search field above the explorer, with its text selected.
func open_search() -> void:
	workspace.set_shown(Workspace.SIDE.LEFT, true)
	explorer.focus_search()


func _position_history_shortcut_blocked_by_text() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	return GenomeHistory.focus_blocks_history_shortcut(viewport.gui_get_focus_owner())


func set_advanced_mode(is_advanced_mode: bool) -> void:
	if is_advanced_mode == _is_in_advanced_mode:
		return
	_is_in_advanced_mode = is_advanced_mode
	advanced_mode_setting_changed.emit(_is_in_advanced_mode)


## Open the developer menu
func show_developer_menu():
	_window_manager.spawn_developer_options()


func _selection_processing(objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT, override_usecases: Array[SelectionSystem.OVERRIDE_USECASE]) -> void:
	var quick_connect_active: bool = SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT in override_usecases
	var quick_connect_neuron_active: bool = SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON in override_usecases
	if !quick_connect_active and !quick_connect_neuron_active:
		if objects.is_empty():
			_window_manager.force_close_window(QuickCorticalMenu.WINDOW_NAME)
			return
		var editor: Variant = _window_manager.loaded_windows.get(WindowMappingEditor.WINDOW_NAME)
		if not (is_instance_valid(editor) and (editor as WindowMappingEditor).misses_one_end()): # the click picked that end
			_window_manager.spawn_quick_cortical_menu(objects, context)
	if SelectionSystem.OVERRIDE_USECASE.CORTICAL_PROPERTIES in override_usecases:
		var cortical_areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(objects)
		if len(cortical_areas) != 0:
			_window_manager.spawn_adv_cortical_properties(cortical_areas)
	if SelectionSystem.OVERRIDE_USECASE.CORTICAL_INSPECTOR in override_usecases:
		var inspector_areas: Array[AbstractCorticalArea] = GenomeObject.filter_cortical_areas(objects)
		var cortical_inspector: WindowCorticalInspector = _window_manager.get_open_cortical_inspector()
		if cortical_inspector != null and not inspector_areas.is_empty():
			cortical_inspector.focus_from_selection(inspector_areas)
	if SelectionSystem.OVERRIDE_USECASE.CLASSIFIER_PROPERTIES in override_usecases:
		var classifiers: Array[GenomeClassifier] = GenomeObject.filter_classifiers(objects)
		if not classifiers.is_empty():
			_window_manager.refresh_open_classifier_editor(classifiers[0])


## Used to reposition notifications so they dont intersect with top bar
func _top_bar_resized() -> void:
	workspace.refresh()


## The panels around the 3D view, and what floats over the view.
func _setup_workspace() -> void:
	workspace.name = "Workspace"
	add_child(workspace)
	var status_bar := StatusBar.new()
	workspace.setup(explorer, PropertiesPanel.new(), status_bar)
	_fps_label = status_bar.fps_label
	views.mouse_context_label = status_bar.context_label
	workspace.area_changed.connect(func(area: Rect2) -> void:
		($CB_Holder as TempSplit).fit(area)
		_notification_system.place_in(area, theming.screen_size)
		connection_inspector.place_corner.call_deferred() # the views get their size after this
		if _window_manager != null:
			_window_manager.fit_windows.call_deferred())
	($CB_Holder.get_child(0) as Control).item_rect_changed.connect(workspace.refresh_main_view)
	$CB_Holder.visibility_changed.connect(workspace.refresh_main_view)
