extends HBoxContainer
class_name TopBar

@export var starting_size_index: int = 3
@export var theme_scalar_nodes_to_not_include_or_search: Array[Node] = []

signal request_UI_mode(mode: TempSplit.STATES)

var _theme_custom_scaler: ScaleThemeApplier = ScaleThemeApplier.new()
var _refresh_rate_field: FloatInput # bburst engine
var _index_scale: int

var _neuron_count: TextInput
var _synapse_count: TextInput
const COMBO_STYLER = preload("res://BrainVisualizer/UI/GenericElements/Buttons/ComboButtonStripStyler.gd")
const FirstSectionTitles = preload("res://BrainVisualizer/UI/Top_Bar/TopBarFirstSectionTitles.gd")
const ModulatorEffect = preload("res://BrainVisualizer/UI/Windows/CreateModulator/ModulatorEffect.gd")
const PREFAB_BRAIN_OBJECTS_COMBO: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/BrainObjectsCombo/BrainObjectsCombo.tscn")
const GENOME_HISTORY_BUTTON: Script = preload("res://BrainVisualizer/UI/Top_Bar/TeamBranch/GenomeHistoryButton.gd")
var _shared_combo: BrainObjectsCombo = null

var _increase_scale_button: TextureButton
var _decrease_scale_button: TextureButton
var _activity_visualization_dropdown: ActivityVisualizationDropDown
const PREFAB_FILTERABLE_LIST_POPUP: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/DropDown/FilterableListPopup.tscn")
var _list_popup: FilterableListPopup

var _tooltip_manager: Node

# Node references cached in _ready. The right-hand panels can sit in the More popup,
# so nothing may look them up by path under the bar after that.
var _details_panel: PanelContainer
var _change_size_panel: PanelContainer
var _controls_panel: PanelContainer
var _controls_host: HBoxContainer
var _details_body: Control
var _refresh_rate_row: Control
var _refresh_rate_label_node: Label
var _neuron_row: Control
var _synapse_row: Control
var _split_toggle: ToggleImageDropDown
var _activity_toggle: ToggleImageDropDown

const MORE_BUTTON_TEXT: String = "\u2026"
const MORE_BUTTON_TOOLTIP: String = "More controls: refresh rate, UI size and other settings that don't fit in this width"
const MORE_POPUP_GAP: int = 4
const MORE_REOPEN_GUARD_MSEC: int = 150
var _more_button: Button
var _more_popup: PopupPanel
var _more_vbox: VBoxContainer
var _more_last_hide_msec: int = -1000
## Panels now inside the popup, rightmost first, with the bar index each one came from.
var _overflow_moved: Array[Control] = []
var _overflow_origin_index: Dictionary = {}
var _top_bar_overflow_count: int = 0


func _ready():
	# references
	_details_panel = $DetailsPanel
	_change_size_panel = $ChangeSize
	_controls_panel = $TopBarControlsPanel
	_controls_host = $TopBarControlsPanel/MarginContainer/HBoxContainer
	_details_body = $DetailsPanel/MarginContainer/Details/Place_child_nodes_here
	_refresh_rate_row = _details_body.get_node("HBoxContainer")
	_refresh_rate_label_node = _refresh_rate_row.get_node("RR_Label") as Label
	_refresh_rate_field = _refresh_rate_row.get_node("RR_Float") as FloatInput
	_neuron_row = _details_body.get_node("HBoxContainer2")
	_synapse_row = _details_body.get_node("HBoxContainer3")
	_split_toggle = _controls_host.get_node("SplitViewDropDown/ToggleImageDropDown") as ToggleImageDropDown
	_index_scale = starting_size_index
	
	_increase_scale_button = $ChangeSize/MarginContainer/HBoxContainer/Bigger
	_decrease_scale_button = $ChangeSize/MarginContainer/HBoxContainer/Smaller
	
	_activity_visualization_dropdown = _controls_host.get_node("ActivityVisualizationDropDown") as ActivityVisualizationDropDown
	_activity_toggle = _controls_host.get_node("ActivityVisualizationDropDown/ToggleImageDropDown") as ToggleImageDropDown
	BV.UI.brain_monitor_activity_mode = UIManager.BRAIN_MONITOR_ACTIVITY_MODE.GLOBAL_NEURAL_CONNECTIONS
	
	_neuron_count = _neuron_row.get_node("neuron") as TextInput
	_synapse_count = _synapse_row.get_node("synapse") as TextInput
	_mount_shared_combo_strip()
	_mount_genome_history_button()
	_mount_circuit_schematic_button()
	# The combo sizes its own icons, including the 20% category-icon reduction.
	# The root-bar theme scaler would otherwise set those TextureRects back to full size.
	if _shared_combo != null and not theme_scalar_nodes_to_not_include_or_search.has(_shared_combo):
		theme_scalar_nodes_to_not_include_or_search.append(_shared_combo)
	_apply_shared_combo_spacing_tokens()
	
	_build_more_overflow()
	_setup_custom_tooltips()
	_wire_connectivity_rules_list()
	_wire_modulators()
	_hide_strip_add_buttons()
	
	# FEAGI data
	# Burst rate
	_refresh_rate_field.float_confirmed.connect(_user_on_burst_delay_change)
	FeagiCore.delay_between_bursts_updated.connect(_FEAGI_on_burst_delay_change)
	_FEAGI_on_burst_delay_change(FeagiCore.delay_between_bursts)
	
	## Count Limits
	FeagiCore.feagi_local_cache.neuron_count_current_changed.connect(_update_neuron_count_current)
	FeagiCore.feagi_local_cache.synapse_count_current_changed.connect(_update_synapse_count_current)

	_theme_custom_scaler.setup(self, theme_scalar_nodes_to_not_include_or_search, BV.UI.loaded_theme)
	BV.UI.theme_changed.connect(_theme_updated)
	_theme_updated(BV.UI.loaded_theme)
	resized.connect(_sync_top_bar_fit)
	if is_inside_tree() and not get_viewport().size_changed.is_connected(_sync_top_bar_fit):
		get_viewport().size_changed.connect(_sync_top_bar_fit)
	call_deferred("_sync_top_bar_fit")
	FeagiCore.about_to_reload_genome.connect(_on_genome_about_to_reload)
	toggle_buttons_interactability(false)


## Apply shared spacing tokens to keep top bar combo strips consistent with Circuit Builder.
func _apply_shared_combo_spacing_tokens() -> void:
	var list_hbox_paths := []
	list_hbox_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/BrainRegionsList/HBoxContainer"))
	list_hbox_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/InputsList/HBoxContainer"))
	list_hbox_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/OutputsList/HBoxContainer"))
	list_hbox_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow/HBoxContainer/BrainAreasList/HBoxContainer"))
	list_hbox_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow/HBoxContainer/ModulatorsList/HBoxContainer"))
	COMBO_STYLER.apply_list_hbox_spacing(self, list_hbox_paths)
	var spacer_paths := []
	spacer_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/Spacer_AfterAddCircuits"))
	spacer_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/Spacer_AfterAddInputs"))
	spacer_paths.append(NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer/Spacer_AfterAddOutputs"))
	COMBO_STYLER.apply_spacer_width(self, spacer_paths)
	# Connectivity Rules and Modulators are the trailing combo plates. No extra spacer after either.
	var rules_tail := get_node_or_null("Buttons/MarginContainer/HBoxContainer/HBoxContainer3/Spacer_AfterAddBrainAreas") as Control
	if rules_tail != null:
		rules_tail.custom_minimum_size = Vector2.ZERO
	var rules_host := $Buttons/MarginContainer/HBoxContainer/HBoxContainer3 as HBoxContainer
	rules_host.add_theme_constant_override("separation", 0)
	var modulators_host := $Buttons/MarginContainer/HBoxContainer/ModulatorsHost as HBoxContainer
	modulators_host.add_theme_constant_override("separation", 0)
	var combo_host := $Buttons/MarginContainer/HBoxContainer as HBoxContainer
	combo_host.add_theme_constant_override("separation", COMBO_STYLER.COMBO_PLATE_GAP)
	var rules_row := $Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow as PanelContainer
	COMBO_STYLER.apply_combo_row_plate_padding(rules_row)
	var modulators_row := $Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow as PanelContainer
	COMBO_STYLER.apply_combo_row_plate_padding(modulators_row)
	_apply_root_combo_row_heights()


## History sits immediately before Settings. The count chip is drawn by the button.
func _mount_genome_history_button() -> void:
	var button: ButtonTextureRectScaling = GENOME_HISTORY_BUTTON.new()
	button.name = "GenomeHistoryButton"
	button.custom_minimum_size = Vector2(64, 64)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	button.stretch_mode = TextureRect.STRETCH_SCALE
	var icon_dir := "res://BrainVisualizer/UI/GenericResources/ButtonIcons/"
	button.texture_normal = load(icon_dir + "history_S.png")
	button.texture_hover = load(icon_dir + "history_H.png")
	button.texture_pressed = load(icon_dir + "history_C.png")
	button.texture_disabled = load(icon_dir + "history_D.png")
	button.texture = button.texture_normal
	var host := _controls_host
	var settings: Node = host.get_node("SettingsButton")
	host.add_child(button)
	host.move_child(button, settings.get_index())


## Whole-genome Circuit Schematic sits immediately before Camera Animations.
func _mount_circuit_schematic_button() -> void:
	var button: ButtonTextureRectScaling = ButtonTextureRectScaling.new()
	button.name = "CircuitSchematicButton"
	button.custom_minimum_size = Vector2(64, 64)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	button.stretch_mode = TextureRect.STRETCH_SCALE
	var icon_dir := "res://BrainVisualizer/UI/GenericResources/ButtonIcons/"
	button.texture_normal = load(icon_dir + "circuit_schematic_S.png")
	button.texture_hover = load(icon_dir + "circuit_schematic_H.png")
	button.texture_pressed = load(icon_dir + "circuit_schematic_C.png")
	button.texture_disabled = load(icon_dir + "circuit_schematic_D.png")
	button.texture = button.texture_normal
	button.pressed.connect(func() -> void: BV.UI.show_circuit_schematic())
	var host := _controls_host
	var camera: Node = host.get_node("CameraAnimations")
	host.add_child(button)
	host.move_child(button, camera.get_index())


## Mount the shared combo implementation used across Circuit Builder and Brain Monitor.
func _mount_shared_combo_strip() -> void:
	var root_row := $Buttons/MarginContainer/HBoxContainer
	var legacy_strip := $Buttons/MarginContainer/HBoxContainer/HBoxContainer
	legacy_strip.visible = false
	legacy_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _shared_combo == null:
		_shared_combo = PREFAB_BRAIN_OBJECTS_COMBO.instantiate() as BrainObjectsCombo
		_shared_combo.name = "SharedBrainObjectsCombo"
		root_row.add_child(_shared_combo)
		root_row.move_child(_shared_combo, 0)
	_shared_combo.set_global_topbar_mode()


## Toggle button interactability of top bar (ignoring those that are not relevant to FEAGI directly)
func toggle_buttons_interactability(pressable: bool) -> void:
	if _refresh_rate_field == null:
		push_error("Too early to call for toggle_buttons_interactability! Skipping!")
		return
	_refresh_rate_field.editable = pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/BrainRegionsList.disabled = !pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/TextureButton_BrainRegions.disabled = !pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/InputsList.disabled = !pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/TextureButton_Inputs.disabled = !pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/OutputsList.disabled = !pressable
	$Buttons/MarginContainer/HBoxContainer/HBoxContainer/TextureButton_Outputs.disabled = !pressable
	var modulators_list := _modulators_list()
	if modulators_list != null:
		modulators_list.disabled = !pressable
	var modulators_add := _modulators_add_button()
	if modulators_add != null:
		modulators_add.disabled = !pressable
	if _shared_combo != null:
		_shared_combo.set_force_disabled(!pressable)
	
	

func _set_scale(index_movement: int) -> void:
	_index_scale += index_movement
	_index_scale = mini(_index_scale, len(BV.UI.possible_UI_scales) - 1)
	_index_scale = maxi(_index_scale, 0)
	_update_scale_buttons()
	print("Topbar requesting scale change to " + str(BV.UI.possible_UI_scales[_index_scale]))
	BV.UI.request_user_theme_scale(BV.UI.possible_UI_scales[_index_scale], UIManager.THEME_COLORS.DARK)



## The dropdown stays valid while its panel sits in the More popup.
func get_activity_visualization_dropdown() -> ActivityVisualizationDropDown:
	return _activity_visualization_dropdown


func _update_scale_buttons() -> void:
	_increase_scale_button.disabled = _index_scale == len(BV.UI.possible_UI_scales) - 1
	_decrease_scale_button.disabled = _index_scale == 0


## The theme scale can change on its own (dock resize), so the index follows the loaded theme.
func _resync_index_scale() -> void:
	var scales: Array[float] = BV.UI.possible_UI_scales
	if scales.is_empty():
		return
	var current: float = BV.UI.loaded_theme_scale.x
	var best: int = 0
	var best_distance: float = INF
	for i in scales.size():
		var distance: float = absf(scales[i] - current)
		if distance < best_distance:
			best_distance = distance
			best = i
	_index_scale = best
	_update_scale_buttons()


func _FEAGI_on_burst_delay_change(new_delay_between_bursts_seconds: float) -> void:
	
	# Don't disable the field based on FEAGI data - let the genome state control editability
	# _refresh_rate_field.editable = new_delay_between_bursts_seconds != 0.0
	
	if new_delay_between_bursts_seconds == 0.0:
		_refresh_rate_field.current_float = 0.0
		return
	
	var frequency_hz = 1.0 / new_delay_between_bursts_seconds
	_refresh_rate_field.current_float = frequency_hz

func _user_on_burst_delay_change(new_refresh_rate_hz: float) -> void:
	
	if new_refresh_rate_hz <= 0.0:
		_refresh_rate_field.current_float = 1.0 / FeagiCore.delay_between_bursts
		return
	
	# Convert frequency (Hz) to delay (seconds) and send to FEAGI
	var delay_seconds = 1.0 / new_refresh_rate_hz
	
	# Check if FeagiCore.requests is available
	if not FeagiCore or not FeagiCore.requests:
		return
		
	FeagiCore.requests.update_burst_delay(delay_seconds)


func _view_selected(new_state: TempSplit.STATES) -> void:
	request_UI_mode.emit(new_state)


## Matches the split-view icon to a layout chosen from the keyboard.
## Does not emit [signal request_UI_mode], so the layout is not applied twice.
func show_split_view_state(state: TempSplit.STATES) -> void:
	var split_toggle: ToggleImageDropDown = _split_toggle
	if split_toggle == null:
		return
	split_toggle.set_option(int(state), false)

func _open_inputs() -> void:
	var items := _build_topbar_cortical_items(AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU)
	_open_dropdown_for_items($Buttons/MarginContainer/HBoxContainer/HBoxContainer/InputsList, items, "Filter inputs...", func(area: AbstractCorticalArea):
		_focus_cortical_from_topbar(area)
	)

func _open_create_input() -> void:
	if _shared_combo != null:
		BV.WM.spawn_create_cortical_with_type(AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, _shared_combo.get_inputs_add_button())
		return
	BV.WM.spawn_create_cortical_with_type(AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU)

func _open_brain_regions() -> void:
	var items := _build_topbar_region_items()
	_open_dropdown_for_items($Buttons/MarginContainer/HBoxContainer/HBoxContainer/BrainRegionsList, items, "Filter circuits...", func(region: BrainRegion):
		_focus_region_from_topbar(region)
	)

func _open_create_brain_region() -> void:
	# Open circuit selection window (first tile opens Create Brain Region).
	BV.WM.spawn_select_region_template(null, true)

#VisConfig.UI_manager.window_manager.spawn_create_cortical()

func _open_outputs() -> void:
	var items := _build_topbar_cortical_items(AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU)
	_open_dropdown_for_items($Buttons/MarginContainer/HBoxContainer/HBoxContainer/OutputsList, items, "Filter outputs...", func(area: AbstractCorticalArea):
		_focus_cortical_from_topbar(area)
	)

func _open_create_output() -> void:
	if _shared_combo != null:
		BV.WM.spawn_create_cortical_with_type(AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU, _shared_combo.get_outputs_add_button())
		return
	BV.WM.spawn_create_cortical_with_type(AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU)

func _modulators_list() -> BasePanelContainerButton:
	return $Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow/HBoxContainer/ModulatorsList as BasePanelContainerButton


func _modulators_add_button() -> TextureButton:
	return $Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow/HBoxContainer/TextureButton as TextureButton


## Plus buttons stay off the strip. Add new lives above each hover list filter.
func _hide_strip_add_buttons() -> void:
	var rules_plus := $Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow/HBoxContainer/TextureButton as TextureButton
	if rules_plus != null:
		rules_plus.visible = false
	var modulators_plus := _modulators_add_button()
	if modulators_plus != null:
		modulators_plus.visible = false


func _wire_modulators() -> void:
	if _shared_combo == null:
		push_error("TopBar: Modulators list needs the shared category hover list")
		return
	var title := _modulators_list()
	if title == null:
		return
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	_shared_combo.attach_category_list_hover(title, BrainObjectsCombo.ROOT_LIST_MODULATORS, _open_modulators)


func _open_modulators() -> void:
	if _shared_combo == null:
		return
	var items: Array[Dictionary] = []
	if FeagiCore.can_interact_with_feagi():
		var response: FeagiRequestOutput = await FeagiCore.requests.list_modulators()
		if response != null and not response.has_errored:
			items = _build_topbar_modulator_items(response.decode_response_as_dict())
	if not is_instance_valid(_shared_combo):
		return
	_shared_combo.open_category_list(_modulators_list(), items, "Filter modulators...", _on_modulator_chosen, _open_create_modulator, BrainObjectsCombo.ROOT_LIST_MODULATORS)


## One item per FEAGI modulator instance, sorted by id: label "id (type)", payload {"id", "definition"}.
## Reward-type modulators show Reward or Punishment from the sign of their strength.
func _build_topbar_modulator_items(modulators: Dictionary) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var ids: Array = modulators.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool:
		return String(a).to_lower() < String(b).to_lower()
	)
	for id in ids:
		var body: Variant = modulators[id]
		if not body is Dictionary:
			continue
		items.append({
			"label": "%s (%s)" % [id, ModulatorEffect.list_type_label(str(body.get("type", "")), float(body.get("magnitude_percent", 0)))],
			"payload": {"id": str(id), "definition": body},
		})
	return items


func _on_modulator_chosen(payload: Dictionary) -> void:
	BV.WM.spawn_edit_modulator(str(payload.get("id", "")), payload.get("definition", {}), _modulators_list())


func _open_create_modulator() -> void:
	BV.WM.spawn_create_modulator(_modulators_list())


func _wire_connectivity_rules_list() -> void:
	if _shared_combo == null:
		push_error("TopBar: Connectivity Rules list needs the shared category hover list")
		return
	var title := _connectivity_rules_title()
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	_shared_combo.attach_category_list_hover(title, BrainObjectsCombo.ROOT_LIST_CONNECTIVITY_RULES, _open_connectivity_rules_list)


func _open_connectivity_rules_list() -> void:
	var items := MorphologyScroll.items_from_morphology_map(FeagiCore.feagi_local_cache.morphologies.available_morphologies)
	_shared_combo.open_category_list(
		_connectivity_rules_title(),
		items,
		MorphologyScroll.FILTER_PLACEHOLDER,
		_open_selected_connectivity_rule,
		_open_create_morpology,
		BrainObjectsCombo.ROOT_LIST_CONNECTIVITY_RULES
	)


func _open_selected_connectivity_rule(morphology: BaseMorphology) -> void:
	if morphology == null:
		return
	BV.WM.spawn_manager_morphology(morphology)


func _connectivity_rules_title() -> BasePanelContainerButton:
	return $Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow/HBoxContainer/BrainAreasList as BasePanelContainerButton


func _open_neuron_morphologies() -> void:
	BV.WM.spawn_manager_morphology()

func _open_create_morpology() -> void:
	BV.WM.spawn_create_morphology()

func _open_options() -> void:
	BV.WM.spawn_options()

func _open_camera_animations() -> void:
	BV.WM.spawn_camera_animations()

func _open_guide() -> void:
	BV.WM.spawn_guide()

#func _FEAGI_retireved_latency(latency_ms: int) -> void:
#	_latency_field.current_int = latency_ms

func _smaller_scale() -> void:
	_set_scale(-1)
	
func _bigger_scale() -> void:
	_set_scale(1)

func _preview_button_pressed() -> void:
	BV.WM.spawn_view_previews()

func _on_activity_visualization_mode_changed(action: StringName, enabled: bool) -> void:
	if action == ActivityVisualizationDropDown.ACTION_GENOME_SEARCH:
		BV.WM.spawn_global_search()
		return
	if action != ActivityVisualizationDropDown.ACTION_VOXEL_INSPECTOR:
		BV.UI.clear_live_voxel_inspector()
	if action == ActivityVisualizationDropDown.ACTION_GLOBAL_NEURAL_CONNECTIONS:
		_toggle_global_neural_connections(enabled)
	elif action == ActivityVisualizationDropDown.ACTION_VOXEL_INSPECTOR:
		BV.UI.brain_monitor_activity_mode = UIManager.BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR
		BV.WM.spawn_voxel_inspector()
	elif action == ActivityVisualizationDropDown.ACTION_MEMORY_INSPECTOR:
		BV.UI.brain_monitor_activity_mode = UIManager.BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR
		BV.WM.spawn_memory_inspector()
	elif action == ActivityVisualizationDropDown.ACTION_CORTICAL_INSPECTOR:
		BV.UI.brain_monitor_activity_mode = UIManager.BRAIN_MONITOR_ACTIVITY_MODE.CORTICAL_INSPECTOR
		BV.WM.spawn_cortical_inspector()

func _toggle_global_neural_connections(enabled: bool) -> void:
	print("🔗 Toggling global neural connections: ", enabled)
	var brain_monitor := _find_brain_monitor_scene() as UI_BrainMonitor_3DScene
	if brain_monitor == null:
		print("🔗 ❌ Could not find brain monitor scene")
		return
	brain_monitor.set_connection_inspector_latched(enabled)
	if enabled:
		print("🔗 ✅ Global neural connections ENABLED")
	else:
		print("🔗 ❌ Global neural connections DISABLED")
	BV.UI.refresh_connection_inspector_stop_overlay()


## Turns off connection inspector from the bottom-right overlay; keeps top bar and monitor strip toggles in sync.
func stop_connection_inspector_from_overlay() -> void:
	_activity_visualization_dropdown.set_connection_inspector_enabled(false)
	if _shared_combo != null:
		_shared_combo.sync_connection_inspector_enabled(false)
	_toggle_global_neural_connections(false)
	# Ensure overlay hides even if the scene toggle returned early (e.g. monitor not found).
	BV.UI.set_connection_inspector_stop_overlay_visible(false)

func _find_brain_monitor_scene() -> Node:
	# Try to find the brain monitor scene in the scene tree
	# Look for UI_BrainMonitor_3DScene or similar
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return _recursive_find_node_by_class(tree.root, "UI_BrainMonitor_3DScene")

func _recursive_find_node_by_class(node: Node, target_class_name: String) -> Node:
	# Check if current node matches
	if node.get_script() and node.get_script().get_global_name() == target_class_name:
		return node
	
	# Check children recursively
	for child in node.get_children():
		var result = _recursive_find_node_by_class(child, target_class_name)
		if result:
			return result
	
	return null

func _theme_updated(new_theme: Theme) -> void:
	theme = new_theme
	# The More popup is its own Window and does not take the bar's theme change, so panels
	# parked in it would keep the old scale and be measured at the wrong width.
	if _more_popup != null:
		_more_popup.theme = new_theme
	_sync_refresh_rate_background_style()
	_apply_root_combo_row_heights()
	_resync_index_scale()
	_apply_more_button_size()
	# One deferred pass. Stage and overflow count are compared in _sync_top_bar_fit, so a theme
	# change that lands on the same layout does nothing and one that does not applies once.
	call_deferred("_sync_top_bar_fit")


var _top_bar_fit_stage: int = FirstSectionTitles.STAGE_FULL
var _syncing_top_bar_fit: bool = false
var _top_bar_fit_apply_queued: bool = false


## Right edge the bar may reach. The UI scale control sits on the right edge of the same
## layer (outside this bar), so the bar must stop before it or its last panel is covered.
func _right_edge_limit(viewport: Viewport) -> float:
	var limit: float = viewport.get_visible_rect().size.x
	var scale_control := get_parent().get_node_or_null("ScaleControl") as Control if get_parent() != null else null
	if scale_control != null and scale_control.visible:
		limit = minf(limit, scale_control.get_global_rect().position.x - float(get_theme_constant("separation")))
	return limit


## Compresses the bar in order: category titles, neuron and synapse counts, the refresh label,
## then the right-hand panels move into the More popup.
func _sync_top_bar_fit() -> void:
	if _syncing_top_bar_fit or not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var separation: float = float(get_theme_constant("separation"))
	var available: float = _right_edge_limit(viewport) - position.x
	var full_width: float = get_combined_minimum_size().x
	# Width of the bar with every panel in it and no More button, so the measure does not
	# change when panels move (a changing measure flips stages until the engine crashes).
	for panel in _overflow_moved:
		full_width += _panel_slot_width(panel, separation)
	if _more_button != null and _more_button.visible:
		full_width -= _more_slot_width(separation)
	var title_width: float = 0.0
	for label in _first_section_title_labels():
		title_width += FirstSectionTitles.control_slot_width(label)
		full_width += FirstSectionTitles.hidden_title_slot_width(label)
	var count_width: float = 0.0
	for row in _count_rows():
		count_width += FirstSectionTitles.control_slot_width(row)
		full_width += FirstSectionTitles.hidden_title_slot_width(row)
	var refresh_label := _refresh_rate_label()
	var refresh_savings: float = FirstSectionTitles.control_slot_width(refresh_label)
	full_width += FirstSectionTitles.compact_refresh_extra_width(refresh_label, _refresh_rate_field)
	var stage: int = FirstSectionTitles.compression_stage(available, full_width, title_width, count_width, refresh_savings, true)
	var overflow_count: int = 0
	if stage == FirstSectionTitles.STAGE_OVERFLOW:
		var slots: Array[float] = []
		for panel in _overflow_candidates():
			slots.append(_panel_slot_width(panel, separation))
		overflow_count = FirstSectionTitles.overflow_panel_count(
			full_width - title_width - count_width - refresh_savings, slots, _more_slot_width(separation), available
		)
	if stage == _top_bar_fit_stage and overflow_count == _top_bar_overflow_count:
		# The bar is not in a container, so it never shrinks on its own: a size left over from a
		# wider layout (before titles were hidden or panels moved) keeps the children past the edge.
		if size.x > get_combined_minimum_size().x + 0.5:
			call_deferred("reset_size")
		return
	_top_bar_fit_stage = stage
	_top_bar_overflow_count = overflow_count
	if _top_bar_fit_apply_queued:
		return
	_top_bar_fit_apply_queued = true
	call_deferred("_apply_queued_top_bar_fit")


## Layout changes emit resized. Applying them inside that handler re-enters the container and crashes.
func _apply_queued_top_bar_fit() -> void:
	_top_bar_fit_apply_queued = false
	_syncing_top_bar_fit = true
	_apply_top_bar_fit_stage(_top_bar_fit_stage)
	reset_size()
	_syncing_top_bar_fit = false
	_sync_top_bar_fit()


func _apply_top_bar_fit_stage(stage: int) -> void:
	var compact_stage: bool = stage >= FirstSectionTitles.STAGE_SHORT_HZ
	_set_first_section_titles_visible(stage == FirstSectionTitles.STAGE_FULL)
	for row in _count_rows():
		row.visible = stage < FirstSectionTitles.STAGE_NO_COUNTS
	_apply_refresh_compact(compact_stage)
	_apply_overflow(_top_bar_overflow_count if stage == FirstSectionTitles.STAGE_OVERFLOW else 0)


## Right-hand panels, rightmost first. A panel hidden in the scene (UI size) is not a candidate.
func _overflow_candidates() -> Array[Control]:
	var candidates: Array[Control] = []
	for panel: Control in [_details_panel, _controls_panel, _change_size_panel]:
		if panel != null and (panel.visible or _overflow_moved.has(panel)):
			candidates.append(panel)
	return candidates


## Width a panel takes in the bar, including the gap before it. Valid inside the popup too.
func _panel_slot_width(panel: Control, separation: float) -> float:
	return panel.get_combined_minimum_size().x + separation


func _more_slot_width(separation: float) -> float:
	if _more_button == null:
		return 0.0
	return _more_button.get_combined_minimum_size().x + separation


func _build_more_overflow() -> void:
	_more_button = Button.new()
	_more_button.name = "MoreButton"
	_more_button.text = MORE_BUTTON_TEXT
	_more_button.focus_mode = Control.FOCUS_NONE
	_more_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_more_button.visible = false
	_more_button.pressed.connect(_on_more_pressed)
	add_child(_more_button)
	_more_popup = PopupPanel.new()
	_more_popup.name = "MorePopup"
	_more_vbox = VBoxContainer.new()
	_more_popup.add_child(_more_vbox)
	_more_popup.popup_hide.connect(func() -> void: _more_last_hide_msec = Time.get_ticks_msec())
	_more_popup.theme = theme
	add_child(_more_popup)
	_apply_more_button_size()


## Same size as the other top-bar controls, from the loaded theme.
func _apply_more_button_size() -> void:
	if _more_button == null:
		return
	_more_button.custom_minimum_size = Vector2(BV.UI.get_minimum_size_from_loaded_theme(COMBO_STYLER.TOP_BAR_CONTROL_THEME))


## Moves the first [param count] candidates into the popup, or returns all of them when 0.
func _apply_overflow(count: int) -> void:
	var candidates := _overflow_candidates()
	var wanted: Array[Control] = []
	for i in mini(count, candidates.size()):
		wanted.append(candidates[i])
	if wanted == _overflow_moved:
		_more_button.visible = not wanted.is_empty()
		return
	_more_popup.hide()
	_restore_overflow_panels()
	for panel in wanted:
		_overflow_origin_index[panel] = panel.get_index()
		remove_child(panel)
		_more_vbox.add_child(panel)
		_more_vbox.move_child(panel, 0)
		_overflow_moved.append(panel)
	_more_button.visible = not wanted.is_empty()
	if _more_button.visible:
		move_child(_more_button, get_child_count() - 1)


## Leftmost first, so each panel's saved index is right when it goes back.
func _restore_overflow_panels() -> void:
	for i in range(_overflow_moved.size() - 1, -1, -1):
		var panel: Control = _overflow_moved[i]
		_more_vbox.remove_child(panel)
		add_child(panel)
		move_child(panel, int(_overflow_origin_index.get(panel, 0)))
	_overflow_moved.clear()
	_overflow_origin_index.clear()


func _on_more_pressed() -> void:
	if _more_popup.visible:
		_more_popup.hide()
		return
	# The outside click that closed the popup is this same press.
	if Time.get_ticks_msec() - _more_last_hide_msec < MORE_REOPEN_GUARD_MSEC:
		return
	_more_vbox.reset_size()
	var popup_size: Vector2i = Vector2i(_more_vbox.get_combined_minimum_size().ceil())
	popup_size += Vector2i(_more_popup.get_theme_stylebox("panel").get_minimum_size().ceil())
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var button_origin: Vector2 = _more_button.get_global_transform_with_canvas().origin
	var pos := Vector2i(
		int(button_origin.x + _more_button.size.x) - popup_size.x,
		int(button_origin.y + _more_button.size.y) + MORE_POPUP_GAP
	)
	pos.x = clampi(pos.x, 0, maxi(0, int(viewport_size.x) - popup_size.x))
	pos.y = clampi(pos.y, 0, maxi(0, int(viewport_size.y) - popup_size.y))
	_more_popup.popup_on_parent(Rect2i(pos, popup_size))


## Hides the refresh title and shows the value as 30Hz. Focus shows the number alone.
func _apply_refresh_compact(compact: bool) -> void:
	var refresh_label := _refresh_rate_label()
	if refresh_label != null:
		refresh_label.visible = not compact
		if not compact:
			refresh_label.text = FirstSectionTitles.REFRESH_LABEL_FULL
	if _refresh_rate_field == null:
		return
	var suffix := FirstSectionTitles.REFRESH_VALUE_SUFFIX if compact else ""
	if _refresh_rate_field.suffix == suffix:
		return
	_refresh_rate_field.suffix = suffix
	if _refresh_rate_field.has_focus():
		return
	_refresh_rate_field.set_value_from_text(str(_refresh_rate_field.current_float))


func _count_rows() -> Array[Control]:
	var rows: Array[Control] = []
	for row in [_neuron_row, _synapse_row]:
		if row != null:
			rows.append(row)
	return rows


func _refresh_rate_label() -> Label:
	return _refresh_rate_label_node


func _set_first_section_titles_visible(show_titles: bool) -> void:
	if _shared_combo != null:
		_shared_combo.set_root_strip_titles_visible(show_titles)
	for label in _root_bar_title_labels():
		label.visible = show_titles


func _first_section_title_labels() -> Array[Label]:
	var labels: Array[Label] = []
	if _shared_combo != null:
		labels.append_array(_shared_combo.root_strip_title_labels())
	labels.append_array(_root_bar_title_labels())
	return labels


## Connectivity Rules and Modulators live on the root bar, beside the shared combo.
func _root_bar_title_labels() -> Array[Label]:
	var labels: Array[Label] = []
	var paths: Array[NodePath] = [
		NodePath("Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow/HBoxContainer/BrainAreasList/HBoxContainer/Label"),
		NodePath("Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow/HBoxContainer/ModulatorsList/HBoxContainer/Label"),
	]
	for path in paths:
		var label := get_node_or_null(path) as Label
		if label != null:
			labels.append(label)
	return labels


## Connectivity Rules and Modulators keep the icon-button height after the + slot is hidden.
func _apply_root_combo_row_heights() -> void:
	var button_size := Vector2(BV.UI.get_minimum_size_from_loaded_theme(COMBO_STYLER.TOP_BAR_CONTROL_THEME))
	var hosts: Array[HBoxContainer] = [
		get_node_or_null("Buttons/MarginContainer/HBoxContainer/HBoxContainer3") as HBoxContainer,
		get_node_or_null("Buttons/MarginContainer/HBoxContainer/ModulatorsHost") as HBoxContainer,
	]
	for host in hosts:
		if host == null:
			continue
		host.size_flags_vertical = Control.SIZE_FILL
	var rules_row := get_node_or_null("Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow") as PanelContainer
	var modulators_row := get_node_or_null("Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow") as PanelContainer
	COMBO_STYLER.apply_combo_row_slot_height(rules_row, button_size.y)
	COMBO_STYLER.apply_combo_row_slot_height(modulators_row, button_size.y)


## Keep refresh-rate input background visually aligned with neurons/synapses fields.
func _sync_refresh_rate_background_style() -> void:
	if _refresh_rate_field == null or _neuron_count == null:
		return
	var unified_style: StyleBox = null
	if _neuron_count.has_theme_stylebox(&"read_only"):
		unified_style = _neuron_count.get_theme_stylebox(&"read_only")
	elif _neuron_count.has_theme_stylebox(&"normal"):
		unified_style = _neuron_count.get_theme_stylebox(&"normal")
	if unified_style == null:
		return
	var style_names: Array[StringName] = []
	style_names.append(&"normal")
	style_names.append(&"focus")
	style_names.append(&"read_only")
	for style_name in style_names:
		_refresh_rate_field.add_theme_stylebox_override(style_name, unified_style.duplicate())




## Create and attach the reusable list popup if needed.
func _ensure_list_popup() -> void:
	if _list_popup != null:
		return
	_list_popup = PREFAB_FILTERABLE_LIST_POPUP.instantiate()
	add_child(_list_popup)


## Open the dropdown with the provided items.
func _open_dropdown_for_items(anchor_button: Control, items: Array[Dictionary], placeholder_text: String, selection_handler: Callable, add_handler: Callable = Callable()) -> void:
	_ensure_list_popup()
	_list_popup.open_with_items(anchor_button, items, selection_handler, placeholder_text, 0, add_handler)


## Build dropdown items: all sub-circuits under the genome root (matches global top-bar Circuits combo).
func _build_topbar_region_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var scope_region: BrainRegion = null
	if FeagiCore != null and FeagiCore.feagi_local_cache != null and FeagiCore.feagi_local_cache.brain_regions != null:
		scope_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if scope_region != null:
		for region in scope_region.get_all_subregions_recursive():
			items.append({"label": region.friendly_name, "payload": region})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("label", "")).to_lower() < String(b.get("label", "")).to_lower()
	)
	return items


## Build dropdown items for cortical areas of the given type.
func _build_topbar_cortical_items(area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var areas: Array[AbstractCorticalArea] = FeagiCore.feagi_local_cache.cortical_areas.search_for_available_cortical_areas_by_type(area_type)
	areas.sort_custom(func(a: AbstractCorticalArea, b: AbstractCorticalArea) -> bool:
		return String(a.friendly_name).to_lower() < String(b.friendly_name).to_lower()
	)
	for area in areas:
		items.append({"label": area.friendly_name, "payload": area})
	return items


## Focus the selected region in the active view.
func _focus_region_from_topbar(region: BrainRegion) -> void:
	var bm := BV.UI.get_active_brain_monitor()
	if bm != null:
		if bm.has_method("focus_on_brain_region"):
			bm.focus_on_brain_region(region)
			bm.flash_indicator_for_brain_region(region)
			return
		if bm.get_pancake_camera():
			bm.get_pancake_camera().teleport_to_look_at_without_changing_angle(Vector3(region.coordinates_3D))
		return
	var cb := _get_active_cb()
	if cb != null:
		cb.focus_on_region(region)


## Moves the camera the same way a top-bar area list click does.
func focus_menu_cortical_area(area: AbstractCorticalArea) -> void:
	if _shared_combo == null or area == null:
		return
	_shared_combo.focus_menu_cortical_area(area)


## Moves the camera the same way a top-bar circuit list click does.
func focus_menu_region(region: BrainRegion) -> void:
	if _shared_combo == null or region == null:
		return
	_shared_combo.focus_menu_region(region)


## Focus the selected cortical area in the active view.
func _focus_cortical_from_topbar(area: AbstractCorticalArea) -> void:
	var bm := BV.UI.get_active_brain_monitor()
	if bm != null:
		if bm.has_method("focus_on_cortical_area"):
			bm.focus_on_cortical_area(area)
			bm.flash_indicator_for_cortical_area(area)
			return
		if bm.get_pancake_camera():
			var center_pos = Vector3(area.coordinates_3D) + (area.dimensions_3D / 2.0)
			bm.get_pancake_camera().teleport_to_look_at_without_changing_angle(center_pos)
		return
	var cb := _get_active_cb()
	if cb != null:
		cb.focus_on_cortical_area(area)


## Find the active Circuit Builder tab if one is focused.
func _get_active_cb() -> CircuitBuilder:
	return _search_for_active_cb_in_view(BV.UI.root_UI_view)


## Recursively search for the active Circuit Builder tab in a UIView.
func _search_for_active_cb_in_view(ui_view: UIView) -> CircuitBuilder:
	if ui_view == null:
		return null
	if ui_view.mode == UIView.MODE.TAB:
		var tab_container = ui_view._get_primary_child() as UITabContainer
		if tab_container != null and tab_container.get_tab_count() > 0:
			var active_control = tab_container.get_tab_control(tab_container.current_tab)
			if active_control is CircuitBuilder:
				return active_control as CircuitBuilder
	elif ui_view.mode == UIView.MODE.SPLIT:
		var primary_child = ui_view._get_primary_child()
		if primary_child is UIView:
			var result = _search_for_active_cb_in_view(primary_child as UIView)
			if result != null:
				return result
		elif primary_child is UITabContainer:
			var tab_container = primary_child as UITabContainer
			if tab_container.get_tab_count() > 0:
				var active_control = tab_container.get_tab_control(tab_container.current_tab)
				if active_control is CircuitBuilder:
					return active_control as CircuitBuilder
		var secondary_child = ui_view._get_secondary_child()
		if secondary_child is UIView:
			var result2 = _search_for_active_cb_in_view(secondary_child as UIView)
			if result2 != null:
				return result2
		elif secondary_child is UITabContainer:
			var tab_container2 = secondary_child as UITabContainer
			if tab_container2.get_tab_count() > 0:
				var active_control2 = tab_container2.get_tab_control(tab_container2.current_tab)
				if active_control2 is CircuitBuilder:
					return active_control2 as CircuitBuilder
	return null

	
func _update_neuron_count_current(val: int) -> void:
	_neuron_count.text = _format_int(val) 
	
func _update_synapse_count_current(val: int) -> void:
	_synapse_count.text = _format_int(val)

func _on_genome_about_to_reload() -> void:
	#_neuron_count.text = ""
	#_synapse_count.text = ""
	pass

#TODO remove this?
func _shorten_number(num: float) -> String:
	var a: int
	if num > 1000000:
		a = roundi(num / 1000000.0)
		return str(a) + "M"
	if num > 1000:
		a = roundi(num / 1000.0)
		return str(a) + "K"
	return str(a)

func _format_int(number: int) -> String:
	var number_str: String = str(number)
	var formatted_str: String = "" 
	var digit_count: int = 0

	for i in range(number_str.length() - 1, -1, -1):
		formatted_str = number_str[i] + formatted_str
		digit_count += 1
		if digit_count % 3 == 0 and i != 0:
			formatted_str = "," + formatted_str
	return formatted_str

func _setup_custom_tooltips() -> void:
	var tooltip_manager_script = load("res://BrainVisualizer/UI/GenericElements/CustomTooltip/CustomTopBarTooltipManager.gd")
	_tooltip_manager = Node.new()
	_tooltip_manager.set_script(tooltip_manager_script)
	_tooltip_manager.name = "CustomTooltipManager"
	add_child(_tooltip_manager)
	# Popup menu rows still had native TooltipPanel styling (wider padding than combo strip).
	CustomTopBarTooltipManager.wire_toggle_dropdown_menu_tooltips(_split_toggle, false)
	CustomTopBarTooltipManager.wire_toggle_dropdown_menu_tooltips(_activity_toggle, true)
	# Kill nested scene-file tooltips (dropdown tiles, etc.) so only styled tooltips show.
	CustomTopBarTooltipManager.strip_native_tooltips_recursive($Buttons)
	CustomTopBarTooltipManager.strip_native_tooltips_recursive(_controls_panel)
	CustomTopBarTooltipManager.strip_native_tooltips_recursive(_details_panel)
	# Visible strip is [SharedBrainObjectsCombo], not the hidden legacy [HBoxContainer] row.
	if _shared_combo != null:
		_shared_combo.apply_custom_topbar_tooltips()
	_add_tooltip_to_control($Buttons/MarginContainer/HBoxContainer/HBoxContainer3/BrainAreasRow/HBoxContainer/TextureButton, "Add connectivity rule")
	_add_tooltip_to_control($Buttons/MarginContainer/HBoxContainer/ModulatorsHost/ModulatorsRow/HBoxContainer/TextureButton, "Add modulator")
	# Hover target is the toggle control; nested TextureButtons kept native-free above.
	_add_tooltip_to_control(_split_toggle, "Split view: Circuit Builder, Brain Monitor, or split layout")
	_add_tooltip_to_control(_activity_toggle, "Inspectors")
	_add_tooltip_to_control(_controls_host.get_node("CircuitSchematicButton") as Control, "Circuit schematic: the whole genome in one view")
	_add_tooltip_to_control(_controls_host.get_node("CameraAnimations") as Control, "Camera animations")
	_add_tooltip_to_control(_controls_host.get_node("GuideButton") as Control, "User guide and tutorials")
	_add_tooltip_to_control(_controls_host.get_node("GenomeHistoryButton") as Control, "Genome change history")
	_add_tooltip_to_control(_controls_host.get_node("SettingsButton") as Control, "Brain Visualizer settings")
	_add_tooltip_to_control(_refresh_rate_field, "FEAGI refresh rate (simulation frequency)")
	_add_tooltip_to_control(_refresh_rate_label_node, "FEAGI refresh rate (simulation frequency)")
	_add_tooltip_to_control(_neuron_count, "Total neuron count in the genome")
	_add_tooltip_to_control(_synapse_count, "Total synapse count in the genome")
	_add_tooltip_to_control(_decrease_scale_button, "Decrease UI size")
	_add_tooltip_to_control(_increase_scale_button, "Increase UI size")
	_add_tooltip_to_control(_more_button, MORE_BUTTON_TOOLTIP)

func _add_tooltip_to_control(control: Control, tooltip_text: String) -> void:
	if control == null or not is_instance_valid(control):
		push_warning("TopBar: Cannot add tooltip to null or invalid control for text: " + tooltip_text)
		return
	CustomTopBarTooltipManager.strip_native_tooltips_recursive(control)
	control.tooltip_text = ""
	# Dropdown triggers must keep mouse events. PASS lets the plate behind them take the hover.
	if control is ToggleImageDropDown:
		control.mouse_filter = Control.MOUSE_FILTER_STOP
	else:
		control.mouse_filter = Control.MOUSE_FILTER_PASS
	if control.get_node_or_null("TooltipTrigger") != null:
		var existing: Node = control.get_node("TooltipTrigger")
		if existing.has_method("set_tooltip_text"):
			existing.call("set_tooltip_text", tooltip_text)
		else:
			existing.set("tooltip_text", tooltip_text)
		return
	var trigger_script = load("res://BrainVisualizer/UI/GenericElements/CustomTooltip/CustomTooltipTrigger.gd")
	var trigger = Node.new()
	trigger.set_script(trigger_script)
	trigger.name = "TooltipTrigger"
	control.add_child(trigger)
	trigger.set("tooltip_text", tooltip_text)

func get_custom_tooltip_manager() -> Node:
	return _tooltip_manager
