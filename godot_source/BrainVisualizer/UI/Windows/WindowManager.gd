extends Node
class_name WindowManager
## Coordinates all the visible windows

const _PREFAB_CREATE_MORPHOLOGY: PackedScene = preload("res://BrainVisualizer/UI/Windows/CreateMorphology/WindowCreateMorphology.tscn")
const _PREFAB_CREATE_MODULATOR: PackedScene = preload("res://BrainVisualizer/UI/Windows/CreateModulator/WindowCreateModulator.tscn")
const _PREFAB_MAPPING_EDITOR: PackedScene = preload("res://BrainVisualizer/UI/Windows/MappingEditor/WindowMappingEditor.tscn")
const _PREFAB_MORPHOLOGY_MANAGER: PackedScene = preload("res://BrainVisualizer/UI/Windows/MorphologyManager/WindowMorphologyManager.tscn")
const _PREFAB_CREATE_CORTICAL: PackedScene = preload("res://BrainVisualizer/UI/Windows/CreateCorticalArea/WindowCreateCorticalArea.tscn")
const _PREFAB_CREATE_CLASSIFIER: PackedScene = preload("res://BrainVisualizer/UI/Windows/CreateClassifier/WindowCreateClassifier.tscn")
const _PREFAB_SELECT_CORTICAL_TEMPLATE: PackedScene = preload("res://BrainVisualizer/UI/Windows/SelectCorticalTemplate/WindowSelectCorticalTemplate.tscn")
const _PREFAB_SELECT_REGION_TEMPLATE: PackedScene = preload("res://BrainVisualizer/UI/Windows/SelectRegionTemplate/WindowSelectRegionTemplate.tscn")
const _PREFAB_QUICK_CONNECT: PackedScene = preload("res://BrainVisualizer/UI/Windows/QuickConnect/WindowQuickConnect.tscn")
const _PREFAB_QUICK_CONNECT_NEURON: PackedScene = preload("res://BrainVisualizer/UI/Windows/QuickConnectNeuron/WindowQuickConnectNeuron.tscn")
const _PREFAB_CORTICAL_VIEW: PackedScene = preload("res://BrainVisualizer/UI/Windows/View_Cortical_Areas/WindowViewCorticalArea.tscn")
const _PREFAB_BRAIN_REGIONS_VIEW: PackedScene = preload("res://BrainVisualizer/UI/Windows/View_Brain_Regions/WindowViewBrainRegions.tscn")
const _PREFAB_QUICK_MENU: PackedScene = preload("res://BrainVisualizer/UI/Windows/QuickMenu/WindowQuickMenu.tscn")
const _PREFAB_CLONE_CORTICAL: PackedScene = preload("res://BrainVisualizer/UI/Windows/CloneCorticalArea/WindowCloneCorticalArea.tscn")
const _PREFAB_IMPORT_AMALGAMATION: PackedScene = preload("res://BrainVisualizer/UI/Windows/AmalgamationRequest/WindowAmalgamationRequest.tscn")
const _PREFAB_CONFIGURABLE_POPUP: PackedScene = preload("res://BrainVisualizer/UI/Windows/ConfigurablePopup/WindowConfigurablePopup.tscn")
const _PREFAB_DOWNLOAD_BRAIN: PackedScene = preload("res://BrainVisualizer/UI/Windows/DownloadBrain/WindowDownloadBrain.tscn")
const _PREFAB_RAW_CONNECTIVITY_EDIT: PackedScene = preload("res://BrainVisualizer/UI/Windows/RawConnectivityEdit/WindowRawConnectivityEdit.tscn")
const _PREFAB_VISUAL_VECTOR_EDIT: PackedScene = preload("res://BrainVisualizer/UI/Windows/VisualVectorEdit/WindowVisualVectorEdit.tscn")
const _PREFAB_PATTERN_VISUAL_EDIT: PackedScene = preload("res://BrainVisualizer/UI/Windows/PatternVisualEdit/WindowPatternVisualEdit.tscn")
const _PREFAB_DEVELOPER_OPTIONS: PackedScene = preload("res://BrainVisualizer/UI/Windows/Developer_Options/WindowDeveloperOptions.tscn")
const _PREFAB_SELECT_GENOME_OBJECT: PackedScene = preload("res://BrainVisualizer/UI/Windows/SelectGenomeObject/WindowSelectGenomeObject.tscn")
const _PREFAB_CREATE_REGION: PackedScene = preload("res://BrainVisualizer/UI/Windows/CreateRegion/WindowCreateRegion.tscn")
const _PREFAB_EDIT_REGION: PackedScene = preload("res://BrainVisualizer/UI/Windows/EditRegion/WindowEditRegion.tscn")
const _PREFAB_EDIT_CLASSIFIER: PackedScene = preload("res://BrainVisualizer/UI/Windows/EditClassifier/WindowEditClassifier.tscn")
const _PREFAB_MOVE_TO_REGION: PackedScene = preload("res://BrainVisualizer/UI/Windows/AddToRegion/WindowAddToRegion.tscn")
const _PREFAB_CONFIRM_DELETION: PackedScene = preload("res://BrainVisualizer/UI/Windows/ConfirmDeletion/WindowConfirmDeletion.tscn")
const _PREFAB_ADV_CORTICAL_PROPERTIES: PackedScene = preload("res://BrainVisualizer/UI/Windows/AdvancedCorticalProperties/AdvancedCorticalProperties.tscn")
const _PREFAB_OPTIONS: PackedScene = preload("res://BrainVisualizer/UI/Windows/OptionsMenu/WindowOptionsMenu.tscn")
const _PREFAB_VIEW_PREVIEWS: PackedScene = preload("res://BrainVisualizer/UI/Windows/ViewPreviews/WindowViewPreviews.tscn")
const _PREFAB_CAMERA_ANIMATIONS: PackedScene = preload("res://BrainVisualizer/UI/Windows/Developer_Options/WindowCameraAnimations.tscn")
const _PREFAB_GUIDE: PackedScene = preload("res://BrainVisualizer/UI/Windows/GuideWindow/WindowGuide.tscn")
const _PREFAB_GENOME_CHANGE_HISTORY: PackedScene = preload("res://BrainVisualizer/UI/Windows/GenomeChangeHistory/WindowGenomeChangeHistory.tscn")
const _PREFAB_KEYBINDS: PackedScene = preload("res://BrainVisualizer/UI/Windows/Keybinds/WindowKeybinds.tscn")
const _GENOME_CHANGE_HISTORY_SCRIPT: Script = preload("res://BrainVisualizer/UI/Windows/GenomeChangeHistory/WindowGenomeChangeHistory.gd")
const _PREFAB_IPU_OPU_CONFIG: PackedScene = preload("res://BrainVisualizer/UI/Windows/WindowIPUOPUConfig.tscn")
const _PREFAB_VOXEL_INSPECTOR: PackedScene = preload("res://BrainVisualizer/UI/Windows/VoxelInspector/WindowVoxelInspector.tscn")
const _PREFAB_MEMORY_INSPECTOR: PackedScene = preload("res://BrainVisualizer/UI/Windows/MemoryInspector/WindowMemoryInspector.tscn")
const _PREFAB_CORTICAL_INSPECTOR: PackedScene = preload("res://BrainVisualizer/UI/Windows/CorticalInspector/WindowCorticalInspector.tscn")
const _PREFAB_ISOLATED_CORTICAL_INSPECT: PackedScene = preload("res://BrainVisualizer/UI/Windows/IsolatedCorticalArea/WindowIsolatedCorticalArea.tscn")


var loaded_windows: Dictionary

var _window_memory_states: Dictionary = {
}
var _suppress_auto_open_3d_tabs: bool = false
var _suppress_auto_open_reset_token: int = 0
## Parent circuit for the next packaged-circuit placement window.
## Set when Add Circuit uploads a genome from inside a brain circuit tab.
var _amalgamation_placement_region: BrainRegion = null
## Pending import held until the root circuit exists. A genome reload closes the window without cancelling FEAGI.
var _deferred_amalgamation_id: StringName = &""
var _deferred_amalgamation_title: StringName = &""
var _deferred_amalgamation_size: Vector3i = Vector3i.ZERO
const _ADD_FLOW_WINDOW_NAMES: Array[StringName] = [
	"create_region",
	"select_region_template",
	"create_cortical",
	"select_cortical_template",
	"create_modulator",
]

func set_suppress_auto_open_3d_tabs(enabled: bool, auto_reset_ms: int = 0) -> void:
	_suppress_auto_open_3d_tabs = enabled
	_suppress_auto_open_reset_token += 1
	if enabled and auto_reset_ms > 0:
		var token: int = _suppress_auto_open_reset_token
		get_tree().create_timer(float(auto_reset_ms) / 1000.0).timeout.connect(func():
			if token == _suppress_auto_open_reset_token:
				_suppress_auto_open_3d_tabs = false
		, CONNECT_ONE_SHOT)

## Keep exactly one "add flow" window open at a time.
func _close_other_add_flow_windows(except_window_name: StringName) -> void:
	for window_name in _ADD_FLOW_WINDOW_NAMES:
		if window_name == except_window_name:
			continue
		if window_name in loaded_windows:
			force_close_window(window_name)

## Opens the keyboard shortcuts table. K toggles it.
func spawn_keybinds() -> void:
	if WindowKeybinds.WINDOW_NAME in loaded_windows:
		var existing: WindowKeybinds = loaded_windows[WindowKeybinds.WINDOW_NAME] as WindowKeybinds
		bring_window_to_top(existing)
		return
	var keybinds_window: WindowKeybinds = _default_spawn_window(_PREFAB_KEYBINDS, WindowKeybinds.WINDOW_NAME) as WindowKeybinds
	keybinds_window.setup()
	bring_window_to_top(keybinds_window)


func spawn_options() -> void:
	var options_window: WindowOptionsMenu = _default_spawn_window(_PREFAB_OPTIONS, WindowOptionsMenu.WINDOW_NAME) as WindowOptionsMenu
	options_window.setup()

func spawn_camera_animations(host_brain_monitor: UI_BrainMonitor_3DScene = null) -> void:
	var cam_window: WindowCameraAnimations = _default_spawn_window(_PREFAB_CAMERA_ANIMATIONS, WindowCameraAnimations.WINDOW_NAME) as WindowCameraAnimations
	cam_window.setup(host_brain_monitor)

## Opens the floating 3D inspect view for one cortical area, replacing any inspect view already open.
## [param click_in_root] is the click in root-viewport space. The panel's top-left sits on that point.
func spawn_isolated_cortical_inspect(area: AbstractCorticalArea, _anchor: Control, click_in_root: Vector2) -> WindowIsolatedCorticalArea:
	if area == null:
		push_error("WindowManager: isolated cortical inspect requires a cortical area")
		return null
	var inspect_window: WindowIsolatedCorticalArea = _default_spawn_window(
		_PREFAB_ISOLATED_CORTICAL_INSPECT,
		WindowIsolatedCorticalArea.WINDOW_NAME,
		true,
		null,
		Rect2(click_in_root, Vector2.ONE),
		true,
	) as WindowIsolatedCorticalArea
	inspect_window.set_click_point(click_in_root)
	inspect_window.setup(area)
	return inspect_window


func spawn_guide() -> void:
	var guide_window: WindowGuide = _default_spawn_window(_PREFAB_GUIDE, WindowGuide.WINDOW_NAME) as WindowGuide
	guide_window.setup()


func spawn_genome_change_history() -> void:
	var window_name: StringName = _GENOME_CHANGE_HISTORY_SCRIPT.WINDOW_NAME
	if window_name in loaded_windows:
		bring_window_to_top(loaded_windows[window_name])
		return
	var history_window: BaseDraggableWindow = _default_spawn_window(_PREFAB_GENOME_CHANGE_HISTORY, window_name)
	history_window.call("setup")

## Open the user guide to a page. `heading` scrolls that page to a markdown heading.
func spawn_guide_page(guide_filename: String, heading: String = "") -> void:
	if WindowGuide.WINDOW_NAME in loaded_windows:
		var existing: WindowGuide = loaded_windows[WindowGuide.WINDOW_NAME] as WindowGuide
		if existing != null:
			bring_window_to_top(existing)
			existing.open_guide_file(guide_filename, heading)
			return
	var guide_window: WindowGuide = _default_spawn_window(_PREFAB_GUIDE, WindowGuide.WINDOW_NAME) as WindowGuide
	guide_window.setup()
	guide_window.open_guide_file(guide_filename, heading)

func spawn_adv_cortical_properties(cortical_areas: Array[AbstractCorticalArea]) -> void:
	var open_properties := loaded_windows.get(AdvancedCorticalProperties.WINDOW_NAME, null) as AdvancedCorticalProperties
	if open_properties != null and open_properties.shows_areas(cortical_areas) and (open_properties.edits.has_edits_on_the_way() or open_properties.has_unsaved_changes()):
		bring_window_to_top(open_properties)
		return
	if _hold_for_unsaved_changes(AdvancedCorticalProperties.WINDOW_NAME, spawn_adv_cortical_properties.bind(cortical_areas)):
		return
	var cortical_window: AdvancedCorticalProperties = _default_spawn_window(_PREFAB_ADV_CORTICAL_PROPERTIES, AdvancedCorticalProperties.WINDOW_NAME) as AdvancedCorticalProperties
	cortical_window.setup(cortical_areas)

## Open the IPU/OPU configuration window with optional focus.
func spawn_ipu_opu_config(focus_device_key: StringName = "", focus_section: StringName = WindowIPUOPUConfig.SECTION_OUTPUT) -> void:
	if _hold_for_unsaved_changes(WindowIPUOPUConfig.WINDOW_NAME, spawn_ipu_opu_config.bind(focus_device_key, focus_section)):
		return
	var config_window: WindowIPUOPUConfig = _default_spawn_window(_PREFAB_IPU_OPU_CONFIG, WindowIPUOPUConfig.WINDOW_NAME) as WindowIPUOPUConfig
	config_window.setup_with_focus(focus_device_key, focus_section)


## Opens or focuses the voxel inspector panel (JSON from `/v1/cortical_area/voxel_neurons` on hover).
func spawn_voxel_inspector() -> WindowVoxelInspector:
	if WindowVoxelInspector.WINDOW_NAME in loaded_windows:
		var existing: WindowVoxelInspector = loaded_windows[WindowVoxelInspector.WINDOW_NAME] as WindowVoxelInspector
		if existing != null:
			bring_window_to_top(existing)
			_sync_live_synapse_cortical_mapping()
			return existing
	var w: WindowVoxelInspector = _default_spawn_window(_PREFAB_VOXEL_INSPECTOR, WindowVoxelInspector.WINDOW_NAME) as WindowVoxelInspector
	w.setup()
	_sync_live_synapse_cortical_mapping()
	return w


func _sync_live_synapse_cortical_mapping() -> void:
	if BV != null and BV.UI != null:
		BV.UI.inspectors.sync_cortical_mapping_for_live_synapse_inspector()


## Opens or focuses the memory inspector panel (JSON from `/v1/cortical_area/memory` and `/v1/connectome/memory_neuron`).
func spawn_memory_inspector() -> WindowMemoryInspector:
	if WindowMemoryInspector.WINDOW_NAME in loaded_windows:
		var existing: WindowMemoryInspector = loaded_windows[WindowMemoryInspector.WINDOW_NAME] as WindowMemoryInspector
		if existing != null:
			bring_window_to_top(existing)
			return existing
	var w: WindowMemoryInspector = _default_spawn_window(_PREFAB_MEMORY_INSPECTOR, WindowMemoryInspector.WINDOW_NAME) as WindowMemoryInspector
	w.setup()
	return w


## Opens or focuses the cortical inspector. Slider ranges survive later 3D clicks.
func spawn_cortical_inspector() -> WindowCorticalInspector:
	if WindowCorticalInspector.WINDOW_NAME in loaded_windows:
		var existing: WindowCorticalInspector = loaded_windows[WindowCorticalInspector.WINDOW_NAME] as WindowCorticalInspector
		if existing != null:
			bring_window_to_top(existing)
			return existing
	var created: WindowCorticalInspector = _default_spawn_window(_PREFAB_CORTICAL_INSPECTOR, WindowCorticalInspector.WINDOW_NAME) as WindowCorticalInspector
	created.setup()
	return created


func get_open_cortical_inspector() -> WindowCorticalInspector:
	if WindowCorticalInspector.WINDOW_NAME in loaded_windows:
		return loaded_windows[WindowCorticalInspector.WINDOW_NAME] as WindowCorticalInspector
	return null


func spawn_create_modulator(placement_anchor: Control = null, allowed_types: Array[String] = [], default_type: String = "", preset_magnitude: float = NAN) -> WindowCreateModulator:
	_close_other_add_flow_windows(WindowCreateModulator.WINDOW_NAME)
	var window: WindowCreateModulator = _default_spawn_window(_PREFAB_CREATE_MODULATOR, WindowCreateModulator.WINDOW_NAME, true, placement_anchor) as WindowCreateModulator
	window.setup(allowed_types, default_type, preset_magnitude)
	bring_window_to_top(window)
	return window


func ask_to_delete_modulator(id: String, driver_id: String) -> void:
	var usage: FeagiRequestOutput = await FeagiCore.requests.modulators.get_modulator_usage(id)
	var used: Dictionary = usage.decode_response_as_dict() if usage != null and usage.success else {}
	var count: int = used.get("areas", []).size() + used.get("mappings", []).size()
	var text := "Are you sure you wish to delete modulator %s and its trigger area?" % id
	if count > 0:
		text += "\nIt is in use in %d place%s and will be removed there." % [count, "" if count == 1 else "s"]
	var buttons: Array[ConfigurablePopupButtonDefinition] = [
		ConfigurablePopupDefinition.create_action_button(func() -> void: pass, "Cancel"),
		ConfigurablePopupDefinition.create_action_button(func() -> void: FeagiCore.requests.modulators.delete_modulator(id, driver_id), "Delete")]
	var question := spawn_popup(ConfigurablePopupDefinition.new("Delete Modulator", text, buttons))
	question.set_enter_confirms_button("Delete")
	question.focus_button_with_text.call_deferred("Delete")


func spawn_edit_modulator(instance_id: String, definition: Dictionary, placement_anchor: Control = null) -> WindowCreateModulator:
	_close_other_add_flow_windows(WindowCreateModulator.WINDOW_NAME)
	var window: WindowCreateModulator = _default_spawn_window(_PREFAB_CREATE_MODULATOR, WindowCreateModulator.WINDOW_NAME, true, placement_anchor) as WindowCreateModulator
	window.setup_edit(instance_id, definition)
	bring_window_to_top(window)
	return window


func spawn_create_morphology() -> void:
	if _hold_for_unsaved_changes(WindowCreateMorphology.WINDOW_NAME, spawn_create_morphology):
		return
	var create_morphology: WindowCreateMorphology = _default_spawn_window(_PREFAB_CREATE_MORPHOLOGY, WindowCreateMorphology.WINDOW_NAME) as WindowCreateMorphology
	create_morphology.setup()
	_stand_in(create_morphology, loaded_windows.get(WindowMorphologyManager.WINDOW_NAME) as Control)

func spawn_manager_morphology(morphology_to_preload: BaseMorphology = null) -> void:
	if _hold_for_unsaved_changes(WindowMorphologyManager.WINDOW_NAME, spawn_manager_morphology.bind(morphology_to_preload)):
		return
	var morphology_manager: WindowMorphologyManager = _default_spawn_window(_PREFAB_MORPHOLOGY_MANAGER, WindowMorphologyManager.WINDOW_NAME) as WindowMorphologyManager
	morphology_manager.setup(morphology_to_preload)

func spawn_developer_options() -> void:
	var developer_window: WindowDeveloperOptions = _default_spawn_window(_PREFAB_DEVELOPER_OPTIONS, WindowDeveloperOptions.WINDOW_NAME)
	developer_window.setup()

## Returns null when an open editor holds edits: the user is asked first and the editor opens on their answer.
func spawn_mapping_editor(source: GenomeObject, destination: GenomeObject, partial_mapping: PartialMappingSet = null) -> WindowMappingEditor:
	if _hold_for_unsaved_changes(WindowMappingEditor.WINDOW_NAME, spawn_mapping_editor.bind(source, destination, partial_mapping)):
		return null
	if source == null or destination == null: # the other one is still to be clicked, in the view or in the Explorer
		_close_other_connect_windows(WindowMappingEditor.WINDOW_NAME)
	var mapping_editor: WindowMappingEditor = _default_spawn_window(_PREFAB_MAPPING_EDITOR, WindowMappingEditor.WINDOW_NAME) as WindowMappingEditor
	mapping_editor.setup(source, destination, partial_mapping)
	return mapping_editor

func spawn_create_cortical() -> void:
	_close_other_add_flow_windows(WindowCreateCorticalArea.WINDOW_NAME)
	var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME) as WindowCreateCorticalArea
	create_cortical.setup()

func spawn_create_cortical_with_type(cortical_type: int, placement_anchor: Control = null) -> void:
	_close_other_add_flow_windows(WindowSelectCorticalTemplate.WINDOW_NAME if (cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU or cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU) else WindowCreateCorticalArea.WINDOW_NAME)
	# For IPU/OPU, open the template selector; for CUSTOM/MEMORY (and others), open the direct create window
	if cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU or cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		var selector: WindowSelectCorticalTemplate = _default_spawn_window(_PREFAB_SELECT_CORTICAL_TEMPLATE, WindowSelectCorticalTemplate.WINDOW_NAME, true, placement_anchor) as WindowSelectCorticalTemplate
		selector.template_chosen.connect(func(template: CorticalTemplate):
			var anchor_rect := get_anchor_rect_for_placement(selector)
			var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME, true, null, anchor_rect, true) as WindowCreateCorticalArea
			create_cortical.setup_with_type(cortical_type)
			create_cortical._IOPU_definition.apply_preselected_template(template)
		)
		selector.setup_for_type(cortical_type)
		return
	var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME, true, placement_anchor) as WindowCreateCorticalArea
	create_cortical.setup_with_type(cortical_type)
	bring_window_to_top(create_cortical)

## The Create window with the kind of input or output already picked.
func spawn_create_input_or_output(template: CorticalTemplate, cortical_type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	_close_other_add_flow_windows(WindowCreateCorticalArea.WINDOW_NAME)
	var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME) as WindowCreateCorticalArea
	create_cortical.setup_with_type(cortical_type)
	create_cortical._IOPU_definition.apply_preselected_template(template)
	bring_window_to_top(create_cortical)

func spawn_create_cortical_for_region(context_region: BrainRegion) -> void:
	_close_other_add_flow_windows(WindowCreateCorticalArea.WINDOW_NAME)
	var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME) as WindowCreateCorticalArea
	create_cortical.setup_for_region(context_region)
	bring_window_to_top(create_cortical)

func spawn_create_cortical_with_type_for_region(context_region: BrainRegion, cortical_type: int, placement_anchor: Control = null) -> void:
	_close_other_add_flow_windows(WindowSelectCorticalTemplate.WINDOW_NAME if (cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU or cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU) else WindowCreateCorticalArea.WINDOW_NAME)
	# For IPU/OPU, open the template selector; for CUSTOM/MEMORY (and others), open the direct create window
	if cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU or cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		var selector: WindowSelectCorticalTemplate = _default_spawn_window(_PREFAB_SELECT_CORTICAL_TEMPLATE, WindowSelectCorticalTemplate.WINDOW_NAME, true, placement_anchor) as WindowSelectCorticalTemplate
		selector.template_chosen.connect(func(template: CorticalTemplate):
			var anchor_rect := get_anchor_rect_for_placement(selector)
			var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME, true, null, anchor_rect, true) as WindowCreateCorticalArea
			create_cortical.setup_with_type_for_region(context_region, cortical_type)
			create_cortical._IOPU_definition.apply_preselected_template(template)
		)
		selector.setup_for_type(cortical_type, context_region)
		return
	var create_cortical: WindowCreateCorticalArea = _default_spawn_window(_PREFAB_CREATE_CORTICAL, WindowCreateCorticalArea.WINDOW_NAME, true, placement_anchor) as WindowCreateCorticalArea
	create_cortical.setup_with_type_for_region(context_region, cortical_type)
	bring_window_to_top(create_cortical)

func spawn_create_classifier_for_region(context_region: BrainRegion, placement_anchor: Control = null) -> void:
	_close_other_add_flow_windows(WindowCreateClassifier.WINDOW_NAME)
	var create_classifier: WindowCreateClassifier = _default_spawn_window(_PREFAB_CREATE_CLASSIFIER, WindowCreateClassifier.WINDOW_NAME, true, placement_anchor) as WindowCreateClassifier
	create_classifier.setup_for_region(context_region)
	bring_window_to_top(create_classifier)

## Returns false when deletion was blocked (e.g. required IO from a connected agent); caller should not close UI.
func spawn_confirm_deletion(objects_to_delete: Array[GenomeObject], is_deleting_single_region_internals_instead_of_raising: bool = false) -> bool:
	if FeagiCore != null and FeagiCore.requests != null:
		await FeagiCore.requests.agents.ensure_agent_capabilities_cached_for_delete_guard(objects_to_delete)
	if AbstractCorticalArea.notify_and_abort_if_any_cortical_area_cannot_be_deleted(objects_to_delete):
		return false
	var confirm_deletion: WindowConfirmDeletion = _default_spawn_window(_PREFAB_CONFIRM_DELETION, WindowConfirmDeletion.WINDOW_NAME) as WindowConfirmDeletion
	confirm_deletion.setup(objects_to_delete, is_deleting_single_region_internals_instead_of_raising)
	return true

func spawn_clone_cortical(cloning_from: AbstractCorticalArea) -> void:
	if cloning_from.current_parent_region != null and cloning_from.current_parent_region.is_root_region() \
			and cloning_from.cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM, AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY]:
		BV.NOTIF.add_notification("%s is in no circuit. Add it to a circuit first, then duplicate it there." % cloning_from.friendly_name) # FEAGI makes none in the root
		return
	var clone_cortical: WindowCloneCorticalArea = _default_spawn_window(_PREFAB_CLONE_CORTICAL, WindowCloneCorticalArea.WINDOW_NAME) as WindowCloneCorticalArea
	clone_cortical.setup(cloning_from)

func spawn_clone_region(source_region: BrainRegion) -> void:
	var import_amalgamation: WindowAmalgamationRequest = _default_spawn_window(_PREFAB_IMPORT_AMALGAMATION, WindowAmalgamationRequest.WINDOW_NAME) as WindowAmalgamationRequest
	
	# Calculate default position: same Y and Z as source, X = rightmost edge + 10 unit gap
	var default_position = _calculate_clone_default_position(source_region)
	
	import_amalgamation.setup_for_clone(source_region, WindowCloneCorticalArea.free_name(source_region.friendly_name, FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.values().map(func(region: BrainRegion) -> String: return region.friendly_name)), default_position)

func spawn_quick_connect(initial_source_area: AbstractCorticalArea = null) -> WindowQuickConnect:
	_close_other_connect_windows(WindowQuickConnect.WINDOW_NAME)
	var quick_connect: WindowQuickConnect = _default_spawn_window(_PREFAB_QUICK_CONNECT, WindowQuickConnect.WINDOW_NAME) as WindowQuickConnect
	quick_connect.setup(initial_source_area)
	return quick_connect


## Two windows that wait for an area would both take the next click. Called before the new one opens: a window that closes
## selects its area again.
func _close_other_connect_windows(opening: StringName) -> void:
	for window_name: StringName in loaded_windows.keys():
		var window: Variant = loaded_windows.get(window_name)
		if window_name != opening and is_instance_valid(window) and window is BaseDraggableWindow and (window as BaseDraggableWindow).asks_for_areas():
			(window as BaseDraggableWindow).close_window()


## The areas to click are in the middle of the view in use, so [param window] goes to its corner.
## [param always] also when it is over something else than the view, such as the Explorer.
func _keep_out_of_view_middle(window: BaseDraggableWindow, always: bool = false) -> void:
	var view: UI_BrainMonitor_3DScene = BV.UI.views.get_active_brain_monitor()
	if view == null or not is_instance_valid(window):
		return
	var room: Rect2 = view.get_global_rect()
	var middle := Rect2(room.position + room.size * 0.25, room.size * 0.5)
	if always or middle.intersects(Rect2(window.global_position, window.size * window.scale)):
		window.global_position = room.position + Vector2(12.0, 48.0) * BV.UI.theming.loaded_theme_scale.x

func spawn_quick_connect_neuron(mode: WindowQuickConnectNeuron.MODE, initial_source_area: AbstractCorticalArea = null) -> void:
	_close_other_connect_windows(WindowQuickConnectNeuron.WINDOW_NAME)
	var quick_connect_neuron: WindowQuickConnectNeuron = _default_spawn_window(_PREFAB_QUICK_CONNECT_NEURON, WindowQuickConnectNeuron.WINDOW_NAME) as WindowQuickConnectNeuron
	quick_connect_neuron.setup(mode, initial_source_area)

func spawn_cortical_view() -> void:
	var view_cortical: WindowViewCorticalArea = _default_spawn_window(_PREFAB_CORTICAL_VIEW, WindowViewCorticalArea.WINDOW_NAME) as WindowViewCorticalArea
	view_cortical.setup()

func spawn_brain_regions_view() -> void:
	var view_regions: WindowViewBrainRegions = _default_spawn_window(_PREFAB_BRAIN_REGIONS_VIEW, WindowViewBrainRegions.WINDOW_NAME) as WindowViewBrainRegions
	view_regions.setup()

func spawn_brain_regions_view_with_context(context_region: BrainRegion, on_focus: Callable) -> void:
	var view_regions: WindowViewBrainRegions = _default_spawn_window(_PREFAB_BRAIN_REGIONS_VIEW, WindowViewBrainRegions.WINDOW_NAME) as WindowViewBrainRegions
	view_regions.setup_with_context(context_region, on_focus)

func spawn_cortical_view_with_context(context_region: BrainRegion, on_focus: Callable) -> void:
	var view_cortical: WindowViewCorticalArea = _default_spawn_window(_PREFAB_CORTICAL_VIEW, WindowViewCorticalArea.WINDOW_NAME) as WindowViewCorticalArea
	view_cortical.setup_with_context(context_region, on_focus)

func spawn_cortical_view_filtered(type_filter: int) -> void:
	var view_cortical: WindowViewCorticalArea = _default_spawn_window(_PREFAB_CORTICAL_VIEW, WindowViewCorticalArea.WINDOW_NAME) as WindowViewCorticalArea
	view_cortical.setup_filtered(type_filter)

func spawn_cortical_view_with_context_filtered(context_region: BrainRegion, on_focus: Callable, type_filter: int) -> void:
	var view_cortical: WindowViewCorticalArea = _default_spawn_window(_PREFAB_CORTICAL_VIEW, WindowViewCorticalArea.WINDOW_NAME) as WindowViewCorticalArea
	view_cortical.setup_with_context_filtered(context_region, on_focus, type_filter)

func spawn_select_genome_object(view_config: SelectGenomeObjectSettings) -> WindowSelectGenomeObject:
	var select_genome_object: WindowSelectGenomeObject = _default_spawn_window(_PREFAB_SELECT_GENOME_OBJECT, WindowSelectGenomeObject.WINDOW_NAME) as WindowSelectGenomeObject
	select_genome_object.setup(view_config)
	return select_genome_object

## A question waits for its answer.
func has_open_popup() -> bool:
	return loaded_windows.values().any(func(window: Variant) -> bool: return is_instance_valid(window) and (window is WindowConfigurablePopup or (window is WindowConfirmDeletion and not (window as WindowConfirmDeletion).is_deleting())))

## Keys then belong to that window, and none of them may act on the brain behind it.
func has_window_that_takes_keys() -> bool:
	return has_open_popup() or WindowCloneCorticalArea.WINDOW_NAME in loaded_windows


func spawn_popup(popup_definition: ConfigurablePopupDefinition) -> WindowConfigurablePopup:
	for open: Variant in loaded_windows.values(): # pressed twice, asked once
		if open is WindowConfigurablePopup and (open as WindowConfigurablePopup).asks == popup_definition.title + "\n" + popup_definition.message:
			(open as WindowConfigurablePopup).close_window()
			break
	var configurable_popup: WindowConfigurablePopup = _default_spawn_window(_PREFAB_CONFIGURABLE_POPUP, popup_definition.window_name) as WindowConfigurablePopup
	configurable_popup.setup(popup_definition)
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and not configurable_popup.is_ancestor_of(focused): # Enter would still act on a list behind the question
		focused.release_focus()
	return configurable_popup

func spawn_download_brain(preset: String) -> WindowDownloadBrain:
	var window: WindowDownloadBrain = _default_spawn_window(_PREFAB_DOWNLOAD_BRAIN, WindowDownloadBrain.WINDOW_NAME) as WindowDownloadBrain
	window.setup_download(preset)
	return window

func spawn_raw_connectivity_edit(mode: WindowRawConnectivityEdit.MODE, initial_json: String, on_save: Callable, opened_in: Control = null) -> WindowRawConnectivityEdit:
	if _hold_for_unsaved_changes(WindowRawConnectivityEdit.WINDOW_NAME, spawn_raw_connectivity_edit.bind(mode, initial_json, on_save, opened_in)):
		return null
	var edit_window: WindowRawConnectivityEdit = _default_spawn_window(_PREFAB_RAW_CONNECTIVITY_EDIT, WindowRawConnectivityEdit.WINDOW_NAME) as WindowRawConnectivityEdit
	edit_window.setup(mode, initial_json, on_save)
	_stand_in(edit_window, opened_in)
	return edit_window

func spawn_visual_vector_edit(initial_vectors: Array[Vector3i], on_save: Callable, opened_in: Control = null) -> WindowVisualVectorEdit:
	if _hold_for_unsaved_changes(WindowVisualVectorEdit.WINDOW_NAME, spawn_visual_vector_edit.bind(initial_vectors, on_save, opened_in)):
		return null
	var edit_window: WindowVisualVectorEdit = _default_spawn_window(_PREFAB_VISUAL_VECTOR_EDIT, WindowVisualVectorEdit.WINDOW_NAME) as WindowVisualVectorEdit
	edit_window.setup(initial_vectors, on_save)
	_stand_in(edit_window, opened_in)
	return edit_window

func spawn_pattern_visual_edit(initial_pair: PatternVector3Pairs, on_save: Callable, opened_in: Control = null) -> WindowPatternVisualEdit:
	if _hold_for_unsaved_changes(WindowPatternVisualEdit.WINDOW_NAME, spawn_pattern_visual_edit.bind(initial_pair, on_save, opened_in)):
		return null
	var edit_window: WindowPatternVisualEdit = _default_spawn_window(_PREFAB_PATTERN_VISUAL_EDIT, WindowPatternVisualEdit.WINDOW_NAME) as WindowPatternVisualEdit
	edit_window.setup(initial_pair, on_save)
	_stand_in(edit_window, opened_in)
	return edit_window


## An editor takes the place of the window that [param opened_in] is part of, until it closes. Side by side they rarely fit,
## and another rule could be picked behind the editor's back.
func _stand_in(editor: BaseDraggableWindow, opened_in: Control) -> void:
	var node: Node = opened_in
	while node != null and not node is BaseDraggableWindow:
		node = node.get_parent()
	if node == null or (node as BaseDraggableWindow).docked:
		return
	editor.stands_in_for = node
	editor.stands_in_for.visible = false


func _editor_standing_in_for(window: BaseDraggableWindow) -> BaseDraggableWindow:
	for open: Variant in loaded_windows.values():
		if is_instance_valid(open) and open is BaseDraggableWindow and (open as BaseDraggableWindow).stands_in_for == window:
			return open
	return null


func _show_again(window: BaseDraggableWindow) -> void:
	if not is_instance_valid(window) or window.is_queued_for_deletion():
		return
	window.visible = true
	window.fit_into(room_for(window))
	bring_window_to_top(window)
	if not window.moved_by_user:
		_find_place(window)

func spawn_create_region(
	parent_region: BrainRegion,
	selected_objects: Array[GenomeObject],
	force_main_scene_context: bool = false,
	placement_anchor: Control = null,
	placement_anchor_rect: Rect2 = Rect2(),
	placement_anchor_rect_exact_top_left: bool = false
) -> void:
	_close_other_add_flow_windows(WindowCreateRegion.WINDOW_NAME)
	var create_region: WindowCreateRegion = _default_spawn_window(
		_PREFAB_CREATE_REGION,
		WindowCreateRegion.WINDOW_NAME,
		true,
		placement_anchor,
		placement_anchor_rect,
		placement_anchor_rect_exact_top_left
	) as WindowCreateRegion
	create_region.setup(parent_region, selected_objects, force_main_scene_context)

## Open the circuit selection window (first tile opens Create Brain Region).
func spawn_select_region_template(
	parent_region: BrainRegion = null,
	force_main_scene_context: bool = false,
	placement_anchor: Control = null,
	placement_anchor_rect: Rect2 = Rect2(),
	placement_anchor_rect_exact_top_left: bool = false
) -> void:
	_close_other_add_flow_windows(WindowSelectRegionTemplate.WINDOW_NAME)
	var selector: WindowSelectRegionTemplate = _default_spawn_window(
		_PREFAB_SELECT_REGION_TEMPLATE,
		WindowSelectRegionTemplate.WINDOW_NAME,
		true,
		placement_anchor,
		placement_anchor_rect,
		placement_anchor_rect_exact_top_left
	) as WindowSelectRegionTemplate
	selector.setup(parent_region, force_main_scene_context)

func spawn_edit_region(editing_region: BrainRegion) -> void:
	for classifier in GenomeClassifier.classifiers_hosted_by_region(editing_region):
		if classifier.own_circuit() == editing_region: # the two are one thing to the user
			spawn_edit_classifier(classifier)
			return
	if _hold_for_unsaved_changes(WindowEditRegion.WINDOW_NAME, spawn_edit_region.bind(editing_region)):
		return
	var edit_region: WindowEditRegion = _default_spawn_window(_PREFAB_EDIT_REGION, WindowEditRegion.WINDOW_NAME) as WindowEditRegion
	edit_region.setup(editing_region)

func spawn_edit_classifier(editing_classifier: GenomeClassifier) -> void:
	if _hold_for_unsaved_changes(WindowEditClassifier.WINDOW_NAME, spawn_edit_classifier.bind(editing_classifier)):
		return
	var edit_classifier: WindowEditClassifier = _default_spawn_window(_PREFAB_EDIT_CLASSIFIER, WindowEditClassifier.WINDOW_NAME) as WindowEditClassifier
	edit_classifier.setup(editing_classifier)

## Clicking a classifier while its editor is open reloads that editor.
## The same classifier refreshes live memory counts. A different classifier replaces the form.
func refresh_open_classifier_editor(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	var existing: WindowEditClassifier = loaded_windows.get(WindowEditClassifier.WINDOW_NAME, null) as WindowEditClassifier
	if existing == null:
		spawn_edit_classifier(classifier)
		return
	existing.apply_selection(classifier)

func spawn_3d_brain_monitor_tab(region: BrainRegion, force: bool = false) -> void:
	if region == null:
		push_error("WindowManager: spawn_3d_brain_monitor_tab called with NULL region!")
		return
	if GenomeClassifier.region_hides_interior(region):
		if BV.NOTIF != null:
			BV.NOTIF.add_notification(GenomeClassifier.INTEGRATED_CIRCUIT_INTERNALS_TOOLTIP)
		return
	if _suppress_auto_open_3d_tabs and not force:
		return
	
	BV.UI.views.open_circuit_in_3d(region)

func spawn_move_to_region(objects: Array[GenomeObject], starting_region: BrainRegion) -> void:
	var move_to_region: WindowAddToRegion = _default_spawn_window(_PREFAB_MOVE_TO_REGION, WindowAddToRegion.WINDOW_NAME) as WindowAddToRegion
	move_to_region.setup(objects, starting_region)

func spawn_quick_cortical_menu(selected_objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT = SelectionSystem.SOURCE_CONTEXT.UNKNOWN) -> void:
	if QuickCorticalMenu.WINDOW_NAME in loaded_windows:
		var existing_menu: QuickCorticalMenu = loaded_windows[QuickCorticalMenu.WINDOW_NAME] as QuickCorticalMenu
		if existing_menu != null and existing_menu.try_refresh_without_respawn(selected_objects, context):
			bring_window_to_top(existing_menu)
			return
		# Important: do not call `close_window()` here because QuickMenu.close_window()
		# may clear current selection (default behavior). During single->multi mode
		# transitions this would immediately wipe highlights.
		force_close_window(QuickCorticalMenu.WINDOW_NAME)
	if not QuickCorticalMenu.has_buttons_for(selected_objects, context):
		return
	var quick_cortical_menu: QuickCorticalMenu = _default_spawn_window(_PREFAB_QUICK_MENU, QuickCorticalMenu.WINDOW_NAME, false) as QuickCorticalMenu
	quick_cortical_menu.setup(selected_objects, context)

## After a move: only when [param selected_objects] are what is still selected.
func reopen_toolbar(selected_objects: Array[GenomeObject], context: SelectionSystem.SOURCE_CONTEXT) -> void:
	var still: Array = BV.UI.selection_system.get_highlighted()
	if QuickCorticalMenu.WINDOW_NAME in loaded_windows or still.size() != selected_objects.size() or not selected_objects.all(func(object: GenomeObject) -> bool: return object in still):
		return
	spawn_quick_cortical_menu(selected_objects, context)

## Quick menu for a root-scene agent IO plate (Forget agent). See [method QuickCorticalMenu.setup_io_plate].
func spawn_io_plate_menu(spec: Dictionary, on_unlock: Callable, on_move: Callable = Callable(), on_open: Callable = Callable()) -> void:
	if QuickCorticalMenu.WINDOW_NAME in loaded_windows:
		force_close_window(QuickCorticalMenu.WINDOW_NAME)
	var menu: QuickCorticalMenu = _default_spawn_window(_PREFAB_QUICK_MENU, QuickCorticalMenu.WINDOW_NAME, false) as QuickCorticalMenu
	menu.setup_io_plate(spec, on_unlock, on_move, on_open)

func spawn_view_previews() -> void:
	var view_previews: WindowViewPreviews = _default_spawn_window(_PREFAB_VIEW_PREVIEWS, WindowViewPreviews.WINDOW_NAME) as WindowViewPreviews
	view_previews.setup()

## Remember the brain circuit that started a packaged-circuit upload (Logic AND, Logic OR, and the other genomes).
## The placement window is opened later, when FEAGI reports the pending amalgamation.
func note_amalgamation_placement_region(region: BrainRegion) -> void:
	_amalgamation_placement_region = region

func clear_amalgamation_placement_region() -> void:
	_amalgamation_placement_region = null

func spawn_amalgamation_window(amalgamation_ID: StringName, genome_title: StringName, circuit_size: Vector3i) -> void:
	_deferred_amalgamation_id = amalgamation_ID
	_deferred_amalgamation_title = genome_title
	_deferred_amalgamation_size = circuit_size
	if "import_amalgamation" in loaded_windows:
		return # no need to keep opening this window
	# The first health check can report a pending import before any circuit is cached.
	if not _is_root_region_ready_for_amalgamation():
		return
	var placement_region: BrainRegion = _amalgamation_placement_region
	_amalgamation_placement_region = null
	var import_amalgamation: WindowAmalgamationRequest = _default_spawn_window(_PREFAB_IMPORT_AMALGAMATION, WindowAmalgamationRequest.WINDOW_NAME) as WindowAmalgamationRequest
	import_amalgamation.setup(amalgamation_ID, genome_title, circuit_size, placement_region)

## Opens an import that arrived before the root circuit was loaded.
func open_deferred_amalgamation_window() -> void:
	if _deferred_amalgamation_id == &"":
		return
	spawn_amalgamation_window(_deferred_amalgamation_id, _deferred_amalgamation_title, _deferred_amalgamation_size)

## FEAGI has placed or dropped this import, for example a copy that was still under way when BV lost touch with FEAGI. Nothing is left to ask.
func import_is_over(amalgamation_ID: StringName) -> void:
	if amalgamation_ID == _deferred_amalgamation_id:
		forget_deferred_amalgamation_window()
	var window := loaded_windows.get("import_amalgamation") as WindowAmalgamationRequest
	if window != null:
		window.import_is_over(amalgamation_ID)

## Drops a held import after the user closes the placement window. Genome reload does not call this.
func forget_deferred_amalgamation_window() -> void:
	_deferred_amalgamation_id = &""
	_deferred_amalgamation_title = &""
	_deferred_amalgamation_size = Vector3i.ZERO

func _is_root_region_ready_for_amalgamation() -> bool:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null or FeagiCore.feagi_local_cache.brain_regions == null:
		return false
	return FeagiCore.feagi_local_cache.brain_regions.is_root_available()

func has_open_edits_on_the_way() -> bool:
	return find_children("*", "AdvancedCorticalProperties", true, false).any(func(window: Node) -> bool: return window.edits.has_edits_on_the_way())


## What was entered in the area properties is with FEAGI when this returns.
func apply_open_edits() -> void:
	for window in find_children("*", "AdvancedCorticalProperties", true, false): # also one that is closed and still sending
		if is_instance_valid(window) and window.edits.has_edits_on_the_way():
			await window.edits.apply_now()


## True when [param window_name] is open with edits. The user is asked, and [param retry] runs if they discard them.
func _hold_for_unsaved_changes(window_name: StringName, retry: Callable) -> bool:
	var window := loaded_windows.get(window_name, null) as BaseDraggableWindow
	if window == null:
		return false
	var editor := _editor_standing_in_for(window)
	if editor != null and editor.has_unsaved_changes():
		window = editor
	if not window.has_unsaved_changes():
		return false
	window.ask_to_discard_changes(func() -> void:
		force_close_discarded(window._window_name)
		retry.call()
	)
	return true

## Resetting an area that holds memories deletes them, so that is asked first. Other areas only lose their
## momentary state and reset right away.
func confirm_memory_reset(areas: Array[AbstractCorticalArea], action: Callable) -> void:
	var memory_names: PackedStringArray = []
	for area in areas:
		if area is MemoryCorticalArea:
			memory_names.append(String(area.friendly_name))
	if memory_names.is_empty():
		action.call()
		return
	spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Reset Memory?",
		"This deletes everything learned in %s. It can't be undone." % ", ".join(memory_names),
		action,
		"Reset Memory",
		"Cancel"
	)).focus_button_with_text("Cancel")

func reopen_classifier_editor(classifier: GenomeClassifier) -> void:
	force_close_discarded(WindowEditClassifier.WINDOW_NAME)
	spawn_edit_classifier(classifier)

## Closes through the window itself, so it also releases previews and selection modes.
func force_close_discarded(window_name: StringName) -> void:
	var window := loaded_windows.get(window_name, null) as BaseDraggableWindow
	if window != null:
		window.close_window()

func force_close_window(window_name: StringName) -> void:
	if window_name in loaded_windows.keys():
		_remember_window(window_name, loaded_windows[window_name].export_window_details())
		var window: BaseDraggableWindow = loaded_windows[window_name]
		var editor := _editor_standing_in_for(window)
		if editor != null:
			editor.stands_in_for = null
			force_close_window(editor._window_name)
		window.close_window_requesed_no_arg.emit() # previews in the 3D view wait for this
		loaded_windows.erase(window_name)
		window.leave()
		_make_view_room()
		if window.stands_in_for != null:
			_show_again(window.stands_in_for)
		if _needs_arranging():
			_arrange_windows()

## Where windows keep the areas and circuits they are about.
const _SUBJECTS: Array[StringName] = [&"cortical_area_refs", &"_loaded_source", &"_loaded_destination", &"_cloning_cortical_area", &"_selection",
	&"_source", &"_destination", &"_destinations", &"_destination_areas", &"_editing_region", &"_area"]


func close_windows_about(gone: Array) -> void:
	for window: Control in loaded_windows.values():
		if not is_instance_valid(window) or not window is BaseDraggableWindow:
			continue
		for subject in _SUBJECTS:
			var value: Variant = window.get(subject)
			var is_gone: bool = value.any(func(object: Variant) -> bool: return object in gone) if value is Array else value is GenomeObject and value in gone
			if is_gone:
				window.close_window()
				break


func bring_window_to_top(window: Control) -> void:
		# Docked properties stay behind every floating window.
		move_child(window, 0 if window is BaseDraggableWindow and (window as BaseDraggableWindow).docked else -1)
		for open: Variant in loaded_windows.values():
			if is_instance_valid(open) and open is WindowConfigurablePopup:
				(open as WindowConfigurablePopup).stay_in_front()

## Gap between anchor and window when placing dialogs to the right of toolbar buttons.
const ANCHOR_PLACEMENT_MARGIN_PX: int = 8

## Screen-space rect of [param anchor] in root viewport coordinates (handles SubViewport brain monitor).
func get_anchor_rect_for_placement(anchor: Control) -> Rect2:
	return _get_anchor_rect_in_root_viewport(anchor)

## Root-viewport rects for all open floating windows (for occlusion tests against 3D SubViewport sampling).
func get_open_floating_window_occlusion_rects_in_root_viewport() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for w in loaded_windows.values():
		if w is Control:
			var c: Control = w as Control
			if not c.is_visible_in_tree():
				continue
			var r: Rect2 = _get_anchor_rect_in_root_viewport(c)
			if r.has_area():
				out.append(r)
	return out

func _get_anchor_rect_in_root_viewport(anchor: Control) -> Rect2:
	if anchor == null or not is_instance_valid(anchor):
		return Rect2()
	var global_rect := anchor.get_global_rect()
	var anchor_pos := global_rect.position
	var anchor_viewport := anchor.get_viewport()
	if anchor_viewport is SubViewport:
		var container := anchor_viewport.get_parent()
		if container is SubViewportContainer:
			anchor_pos += (container as SubViewportContainer).get_global_position()
	return Rect2(anchor_pos, global_rect.size)

## Bottom edge Y of the main [TopBar] in root viewport space (0 if unavailable). Keeps dialogs below the bar.
func _get_top_bar_bottom_y_in_root_viewport() -> int:
	if BV.UI == null or BV.UI.top_bar == null:
		return 0
	var r := _get_anchor_rect_in_root_viewport(BV.UI.top_bar)
	if not r.has_area():
		return 0
	return int(r.position.y + r.size.y)

## Top-left position for [param window] with size [param window_size], placed to the right of [param anchor].
func position_window_to_right_of_anchor(window: Control, anchor: Control, window_size: Vector2i) -> Vector2i:
	if anchor == null or not is_instance_valid(anchor):
		return Vector2i.ZERO
	return position_window_to_right_of_anchor_rect(window, _get_anchor_rect_in_root_viewport(anchor), window_size)

## Top-left of [param window] is just below [param anchor] (left edges aligned), e.g. + Inputs / + Outputs on the top bar.
func position_window_below_anchor(window: Control, anchor: Control, window_size: Vector2i) -> Vector2i:
	if anchor == null or not is_instance_valid(anchor):
		return Vector2i.ZERO
	return position_window_below_anchor_rect(window, _get_anchor_rect_in_root_viewport(anchor), window_size)


func position_window_below_anchor_rect(window: Control, anchor_rect: Rect2, window_size: Vector2i) -> Vector2i:
	if not anchor_rect.has_area():
		return Vector2i.ZERO
	var popup_pos := Vector2i(
		int(anchor_rect.position.x),
		int(anchor_rect.position.y + anchor_rect.size.y + ANCHOR_PLACEMENT_MARGIN_PX)
	)
	return _clamp_to_view(window, popup_pos, window_size)

## Same as [method position_window_to_right_of_anchor] but using a precomputed anchor rect (e.g. template window).
func position_window_to_right_of_anchor_rect(window: Control, anchor_rect: Rect2, window_size: Vector2i) -> Vector2i:
	if not anchor_rect.has_area():
		return Vector2i.ZERO
	var popup_pos := Vector2i(
		int(anchor_rect.position.x + anchor_rect.size.x + ANCHOR_PLACEMENT_MARGIN_PX),
		int(anchor_rect.position.y)
	)
	return _clamp_to_view(window, popup_pos, window_size)


## Top-left of [param window] matches the top-left of [param rect] (e.g. replacing the template picker window).
func position_window_at_top_left_of_rect(window: Control, rect: Rect2, window_size: Vector2i) -> Vector2i:
	if not rect.has_area():
		return Vector2i.ZERO
	var popup_pos := Vector2i(int(rect.position.x), int(rect.position.y))
	return _clamp_to_view(window, popup_pos, window_size)


func _clamp_to_view(_window: Control, popup_pos: Vector2i, window_size: Vector2i) -> Vector2i:
	var room := opening_room()
	return Vector2i(Vector2(popup_pos).clamp(room.position, (room.end - Vector2(window_size)).max(room.position)))

func force_close_all_windows() -> void:
	for window in loaded_windows.keys():
		force_close_window(window)

func _default_spawn_window(prefab: PackedScene, window_name: StringName, force_close_if_open: bool = true, placement_anchor: Control = null, placement_anchor_rect: Rect2 = Rect2(), placement_anchor_rect_exact_top_left: bool = false) -> BaseDraggableWindow:
	if (window_name in loaded_windows.keys()) && force_close_if_open:
		loaded_windows[window_name].close_window()
	var new_window: BaseDraggableWindow = prefab.instantiate()
	if placement_anchor != null and new_window.has_method("set_placement_anchor"):
		new_window.call("set_placement_anchor", placement_anchor)
	if placement_anchor_rect.has_area() and new_window.has_method("set_placement_anchor_rect"):
		new_window.call("set_placement_anchor_rect", placement_anchor_rect, placement_anchor_rect_exact_top_left)
	var use_placement: bool = (placement_anchor != null and new_window.has_method("set_placement_anchor")) or placement_anchor_rect.has_area()
	if use_placement:
		new_window.visible = false
	add_child(new_window)
	loaded_windows[window_name] = new_window
	new_window.close_window_requested.connect(force_close_window)
	# if we have no memopry of the window, load the defaults from the window itself
	if window_name not in _window_memory_states:
		var defaults := new_window.export_default_window_details()
		_window_memory_states[window_name] = _recall_window(window_name, defaults)
	if not use_placement:
		new_window.import_window_details(_window_memory_states[window_name])
		if not new_window is AdvancedCorticalProperties: # it has placed itself
			new_window.position = _window_memory_states[window_name]["position"]
		_keep_on_screen(new_window)
		new_window.resized.connect(_pull_on_screen.bind(new_window), CONNECT_DEFERRED)
		new_window.minimum_size_changed.connect(_on_width_needed.bind(new_window), CONNECT_DEFERRED)
	else:
		# Anchored placement: start hidden at origin; window sets final position before showing.
		new_window.position = Vector2i.ZERO
		_fit_when_shown(new_window)
	bring_window_to_top(new_window)
	new_window.bring_window_to_top_request.connect(_bring_window_to_top_str)
	return new_window

## Keeps where a window was for this run and the next. Saved without the interface scale, which can differ next time.
func _remember_window(window_name: StringName, details: Dictionary) -> void:
	_window_memory_states[window_name] = details
	var saved := details.duplicate()
	saved["position"] = Vector2(details["position"]) / BV.UI.theming.loaded_theme_scale
	UserLayout.write("windows", window_name, saved)


func _recall_window(window_name: StringName, defaults: Dictionary) -> Dictionary:
	var details: Dictionary = (UserLayout.read("windows", window_name, defaults) as Dictionary).duplicate()
	details["position"] = Vector2i(Vector2(details.get("position", Vector2.ZERO)) * BV.UI.theming.loaded_theme_scale)
	return details


## Every window opens at the pointer, or in the middle of the view when it was not asked for from there. A window that the user has
## dragged comes back where it was. All of them open over the view, never over a side panel, and beside the windows already open.
func _keep_on_screen(window: BaseDraggableWindow) -> void:
	var pointer: Vector2 = window.get_global_mouse_position() # where it was when the question came up
	var places_itself: bool = window is QuickCorticalMenu or window is AdvancedCorticalProperties
	if not places_itself:
		window.modulate.a = 0.0 # it would jump there otherwise
	await get_tree().process_frame
	await get_tree().process_frame # its size is known only after the layout
	if is_instance_valid(window):
		_make_view_room(window)
		window.fit_into(opening_room())
		if window.is_question():
			_place_at_pointer(window, pointer)
			window.modulate.a = 1.0
			return
		if not places_itself and not window.docked and not window.in_users_place:
			if window.stands_in_for != null:
				window.position = window.stands_in_for.position
			else:
				window.position = WindowPlacement.near_pointer(window.size * window.scale, opening_room(), pointer, TITLE_MIDDLE * BV.UI.theming.loaded_theme_scale.x)
		_find_place(window)
		if window.asks_for_areas():
			_keep_off_areas(window)
		if not places_itself:
			window.modulate.a = 1.0


## A question comes to the pointer, so that the answer is one short move away. It stays over the view, and beside other windows
## where there is room for that.
func _place_at_pointer(window: BaseDraggableWindow, pointer: Vector2) -> void:
	var room := opening_room()
	var drawn: Vector2 = window.size * window.scale
	var answer := window.answer_button()
	var button := Rect2(drawn, Vector2.ZERO)
	if answer != null:
		button = Rect2(answer.global_position - window.global_position, answer.size * window.scale)
	var gap: float = QUESTION_GAP * BV.UI.theming.loaded_theme_scale.x
	var wanted := WindowPlacement.at_pointer(drawn, button, room, pointer, gap)
	if BV.UI.last_user_action_msec < 0 or Time.get_ticks_msec() - BV.UI.last_user_action_msec > UNASKED_MSEC: # it came up by itself
		wanted = room.get_center() - drawn * 0.5
	var taken := rects_of_other_windows(window)
	var at := WindowPlacement.free_place(drawn, room, taken, wanted, WINDOW_GAP * BV.UI.theming.loaded_theme_scale.x)
	window.position = at if WindowPlacement.covered(Rect2(at, drawn), taken) <= 1.0 else wanted


## [param window] asks for clicks on areas, so it goes where it covers the fewest of them and the least of the line to them, and
## never the selected ones if there is another way.
func _keep_off_areas(window: BaseDraggableWindow) -> void:
	if window.moved_by_user or window.in_users_place:
		return
	var room := opening_room()
	var drawn: Vector2 = window.size * window.scale
	var known: Array = BV.UI.selection_system.get_highlighted_cortical_areas()
	if window.area_to_connect() != null and window.area_to_connect() not in known:
		known = [window.area_to_connect()] + known
	var chosen: Array[Rect2] = []
	var shown: Array[Rect2] = []
	for view: UI_BrainMonitor_3DScene in BV.UI.views.get_all_visible_brain_monitors():
		shown.append_array(view.scene_bounds.screen_rects())
		for area: AbstractCorticalArea in known:
			var at: Rect2 = view.scene_bounds.screen_rect_of(view.scene_bounds.get_area_world_aabb(area))
			if at.has_area():
				chosen.append(at)
	for builder: CircuitBuilder in get_tree().get_nodes_in_group(CircuitBuilder.GROUP):
		if builder.is_visible_in_tree():
			shown.append_array(builder.boxes_on_screen())
			for area: AbstractCorticalArea in known:
				var box: Rect2 = builder.box_on_screen(area)
				if box.has_area():
					chosen.append(box)
	window.position = WindowPlacement.clearest_place(drawn, room, rects_of_other_windows(window), chosen, shown, window.position,
		WindowPlacement.ways_between(chosen, shown))


## A window that opens beside a menu or another window finds its place first and then shows.
func _fit_when_shown(window: BaseDraggableWindow) -> void:
	while is_instance_valid(window) and window.is_inside_tree() and not window.visible:
		await get_tree().process_frame
	if not is_instance_valid(window) or not window.is_inside_tree():
		return
	_make_view_room(window)
	window.fit_into(opening_room())
	_find_place(window)
	window.resized.connect(_pull_on_screen.bind(window), CONNECT_DEFERRED)


const TITLE_MIDDLE: float = 18.0 ## From the top of a window to the middle of its title
const WINDOW_GAP: float = 8.0
const UNASKED_MSEC: int = 5000 ## A question this long after the last click or key is not an answer to it
const QUESTION_GAP: float = 14.0 ## Between the pointer and the answer of a question

## Asks the side panels to give way while a window is open that would otherwise be drawn too small to read.
func _make_view_room(opened: BaseDraggableWindow = null) -> void:
	if opened is QuickCorticalMenu or opened is AdvancedCorticalProperties or (opened != null and opened.docked):
		return
	if opened != null:
		opened.needed_width = opened.wanted_view_width()
	var needed := 0.0
	for window: Variant in loaded_windows.values():
		if is_instance_valid(window) and window is BaseDraggableWindow and not (window as BaseDraggableWindow).is_queued_for_deletion():
			needed = maxf(needed, (window as BaseDraggableWindow).needed_width)
	BV.UI.workspace.need_view(needed)


func _find_place(window: BaseDraggableWindow) -> void:
	if window is QuickCorticalMenu or window.docked:
		return
	if not _place_beside(window, rects_of_other_windows(window)):
		_arrange_windows() # there is no room beside them as they are


## Puts [param window] where it covers none of [param taken], smaller than it wants to be when that is the only way.
func _place_beside(window: BaseDraggableWindow, taken: Array[Rect2]) -> bool:
	var room := opening_room()
	var gap: float = WINDOW_GAP * BV.UI.theming.loaded_theme_scale.x
	var wanted := window.position
	var sizes: Array[Vector2] = [window.size * window.scale]
	if window.is_resizable():
		sizes = WindowPlacement.smaller_sizes(window.chosen_size().min(room.size), window.least_size())
	for drawn in sizes:
		var at := WindowPlacement.free_place(drawn, room, taken, wanted, gap)
		if WindowPlacement.covered(Rect2(at, drawn), taken) <= 1.0:
			if window.is_resizable():
				window.squeeze(Vector2.ZERO if drawn.is_equal_approx(window.chosen_size()) else drawn)
			window.position = at
			return true
	window.position = WindowPlacement.free_place(window.size * window.scale, room, taken, wanted, gap)
	return false


## Finds a place for every open window that the user has not moved, the ones that can shrink as large as there is room for.
func _arrange_windows() -> void:
	var fixed: Array[BaseDraggableWindow] = []
	var flexible: Array[BaseDraggableWindow] = []
	var kept: Array[Rect2] = BV.UI.connection_inspector.corner_rects()
	for window in _floating_windows():
		if window.is_question(): # it stays at the pointer
			continue
		if window.moved_by_user:
			kept.append(Rect2(window.position, window.size * window.scale))
		elif window.is_resizable():
			flexible.append(window)
		else:
			fixed.append(window)
	var room := opening_room()
	var gap: float = WINDOW_GAP * BV.UI.theming.loaded_theme_scale.x
	var in_turn: Array[BaseDraggableWindow] = fixed + flexible
	var orders: Array[Array] = [in_turn]
	for measure: Callable in [func(size: Vector2) -> float: return size.x * size.y, func(size: Vector2) -> float: return size.y, func(size: Vector2) -> float: return size.x]:
		var order := in_turn.duplicate()
		order.sort_custom(func(a: BaseDraggableWindow, b: BaseDraggableWindow) -> bool: return measure.call(_size_at(a, 0.0, room)) > measure.call(_size_at(b, 0.0, room)))
		orders.append(order)
	var places: Dictionary = {}
	var least := INF
	for step in WindowPlacement.STEPS + 1:
		for order in orders: # which one goes first decides whether the last one still fits
			var here: Dictionary = {}
			var taken: Array[Rect2] = kept.duplicate()
			var over := 0.0
			for window: BaseDraggableWindow in order:
				var drawn := _size_at(window, float(step) / WindowPlacement.STEPS, room)
				# from the corner on, so that no gap is left that is too small for the next one
				here[window] = Rect2(WindowPlacement.free_place(drawn, room, taken, room.position, gap), drawn)
				over += WindowPlacement.covered(here[window], taken)
				taken.append(here[window])
			if over < least - 1.0:
				least = over
				places = here
			if least <= 1.0:
				break
		if least <= 1.0:
			break
	for window: BaseDraggableWindow in places:
		var drawn: Vector2 = places[window].size
		if window.is_resizable():
			window.squeeze(Vector2.ZERO if drawn.is_equal_approx(window.chosen_size()) else drawn)
		elif drawn.y < window.full_height() * window.scale.y - 1.0:
			window.shorten(drawn.y / window.scale.y, room.size.y / window.scale.y)
		elif window.squeezed_size != Vector2.ZERO:
			window.shorten(0.0, room.size.y / window.scale.y)
		window.position = places[window].position


const LEAST_HEIGHT: float = 260.0 ## Of a window that scrolls to make room for others

## How large [param window] is drawn when it gives way: 0 not at all, 1 as far as it can.
func _size_at(window: BaseDraggableWindow, gives_way: float, room: Rect2) -> Vector2:
	if window.is_resizable():
		return window.chosen_size().lerp(window.least_size(), gives_way).min(room.size)
	var full := Vector2(window.size.x, minf(window.full_height() * window.scale.y, room.size.y))
	return Vector2(full.x * window.scale.x, lerpf(full.y, minf(full.y, LEAST_HEIGHT * BV.UI.theming.loaded_theme_scale.x), gives_way))


## Whether a window lies on another without the user having put it there, or is smaller than it could be.
func _needs_arranging() -> bool:
	var open := _floating_windows()
	for window in open:
		if window.is_question():
			continue
		if window.squeezed_size != Vector2.ZERO:
			return true
		if not window.moved_by_user and WindowPlacement.covered(Rect2(window.position, window.size * window.scale), rects_of_other_windows(window)) > 4.0:
			return true
	return false


## The open windows that stand over the view. Not the docked properties, which are a side panel, nor the quick menu.
func _floating_windows() -> Array[BaseDraggableWindow]:
	var open: Array[BaseDraggableWindow] = []
	for window: Variant in loaded_windows.values():
		if not is_instance_valid(window) or not window is BaseDraggableWindow or window is QuickCorticalMenu:
			continue
		if (window as BaseDraggableWindow).docked:
			continue
		if (window as BaseDraggableWindow).visible and not (window as BaseDraggableWindow).is_queued_for_deletion():
			open.append(window)
	return open


## Where the open windows are. Not the docked properties, which are a side panel, nor the quick menu, which goes by itself.
func rects_of_other_windows(window: Control) -> Array[Rect2]:
	var rects: Array[Rect2] = BV.UI.connection_inspector.corner_rects()
	for open in _floating_windows():
		if open != window:
			rects.append(Rect2(open.position, open.size * open.scale))
	return rects


## The main window changed its size: what is open must still fit, with its X in reach.
func fit_windows() -> void:
	for window: Variant in loaded_windows.values():
		if is_instance_valid(window) and window is BaseDraggableWindow and (window as BaseDraggableWindow).visible and not (window as BaseDraggableWindow).is_queued_for_deletion():
			(window as BaseDraggableWindow).fit_into(room_for(window as BaseDraggableWindow))
	if _needs_arranging():
		_arrange_windows()


## What a window shows got wider or narrower: the side panels give way as they do when it opens, or come back.
func _on_width_needed(window: BaseDraggableWindow) -> void:
	if not is_instance_valid(window) or window.docked or window.needed_width == 0.0 or window.is_fitting() \
			or absf(window.wanted_view_width() - window.needed_width) < 2.0:
		return
	_make_view_room(window)
	window.fit_into(room_for(window))


## Quick Connect and others grow while they are in use.
func _pull_on_screen(window: BaseDraggableWindow) -> void:
	if not is_instance_valid(window) or window.docked:
		return
	var room := room_for(window)
	var drawn: Vector2 = window.size * window.scale
	if (drawn.y > room.size.y + 1.0 or drawn.x > room.size.x + 1.0) and not window.is_fitting():
		window.fit_into(room)
	window.position = window.position.clamp(room.position, (room.end - window.size * window.scale).max(room.position))


## Where floating windows may stand: below the menus.
func window_room() -> Rect2:
	var top: float = _get_top_bar_bottom_y_in_root_viewport()
	return Rect2(0.0, top, BV.UI.theming.screen_size.x, BV.UI.theming.screen_size.y - top - BV.UI.workspace.bottom_height())


## Where windows open: over the view, between the side panels.
func opening_room() -> Rect2:
	var view: Rect2 = BV.UI.workspace.area
	return view if view.has_area() else window_room()


## A window that the user moved may be anywhere.
func room_for(window: BaseDraggableWindow) -> Rect2:
	return window_room() if window.moved_by_user else opening_room()


func _bring_window_to_top_str(window_name: StringName) -> void:
	if !(window_name in loaded_windows):
		push_error("WindowManager: Unknown window %s!" % window_name)
		return
	bring_window_to_top(loaded_windows[window_name])

## Calculate default position for cloned region: same Y/Z as source, X = rightmost edge + 10 unit gap
func _calculate_clone_default_position(source_region: BrainRegion) -> Vector3i:
	var source_coords = source_region.coordinates_3D
	var view: UI_BrainMonitor_3DScene = BV.UI.views.get_brain_monitor_for_region(source_region.current_parent_region) if source_region.current_parent_region != null else null
	var drawn: AABB = view.scene_bounds.genome_box_of_circuit(source_region) if view != null else AABB()
	if drawn.size.x > 0.0:
		var copy := AABB(Vector3(ceilf(drawn.end.x) + 10.0, drawn.position.y, drawn.position.z), drawn.size)
		var free: Vector3i = WindowCloneCorticalArea.free_from(copy, source_region.current_parent_region)
		return Vector3i(free.x, source_coords.y, source_coords.z)
	
	# Calculate the rightmost X coordinate of the source region
	var rightmost_x = _calculate_region_rightmost_x(source_region)
	
	
	# Default position: same Y and Z, X = rightmost + 10 unit gap
	return Vector3i(rightmost_x + 10, source_coords.y, source_coords.z)

## The same once the view it stands in is open and has drawn it, which says how wide it really is.
func place_beside(circuit: BrainRegion) -> Vector3i:
	return _calculate_clone_default_position(circuit)


## Calculate the rightmost X coordinate of a brain region (including all its plates)
func _calculate_region_rightmost_x(region: BrainRegion) -> int:
	var region_x = region.coordinates_3D.x
	
	# We need to calculate the total width of the region's plates
	# This mimics the logic from UI_BrainMonitor_BrainRegion3D.generate_io_coordinates_for_brain_region
	
	# Get I/O areas for this region (we need to access the partial mappings)
	var input_areas: Array[AbstractCorticalArea] = []
	var output_areas: Array[AbstractCorticalArea] = []
	
	# Get areas from the region's partial mappings
	for partial_mapping in region.partial_mappings:
		var target_area = partial_mapping.internal_target_cortical_area
		if target_area != null:
			if partial_mapping.is_region_input:
				# This is an input to the region (external -> internal)
				if target_area not in input_areas:
					input_areas.append(target_area)
			else:
				# This is an output from the region (internal -> external)
				if target_area not in output_areas:
					output_areas.append(target_area)
	
	# Calculate plate sizes using the same constants as UI_BrainMonitor_BrainRegion3D
	const PLATE_SIDE_MARGIN = 1.0
	const AREA_BUFFER_DISTANCE = 1.0
	const PLATE_FRONT_BACK_MARGIN = 1.0
	const PLATE_GAP = 2.0
	const PLACEHOLDER_PLATE_SIZE = Vector3(5.0, 1.0, 5.0)
	
	
	var input_plate_size = _calculate_plate_size_for_areas_helper(input_areas)
	var output_plate_size = _calculate_plate_size_for_areas_helper(output_areas)
	
	
	# Calculate the rightmost edge by finding the end of the last plate
	# This matches the exact logic in UI_BrainMonitor_BrainRegion3D:
	
	var rightmost_edge: float
	
	var output_plate_x = input_plate_size.x + PLATE_GAP
	rightmost_edge = output_plate_x + output_plate_size.x
	
	# Rightmost X = region's starting X + rightmost edge position
	var final_rightmost = int(region_x + rightmost_edge)
	return final_rightmost

## Helper function to calculate plate size for areas (mimics UI_BrainMonitor_BrainRegion3D logic)
func _calculate_plate_size_for_areas_helper(areas: Array[AbstractCorticalArea]) -> Vector3:
	const PLATE_SIDE_MARGIN = 1.0
	const AREA_BUFFER_DISTANCE = 1.0
	const PLATE_FRONT_BACK_MARGIN = 1.0
	const PLACEHOLDER_PLATE_SIZE = Vector3(5.0, 1.0, 5.0)
	
	# If no areas, use placeholder size
	if areas.size() == 0:
		return PLACEHOLDER_PLATE_SIZE
	
	# Calculate width: sum of all area widths + buffers + margins
	var total_width = 0.0
	var max_depth = 0.0
	
	for area in areas:
		total_width += area.dimensions_3D.x  # Sum all widths
		max_depth = max(max_depth, area.dimensions_3D.z)  # Find max depth
	
	# Width calculation: sum_of_widths + (count-1)*BUFFER + SIDE_MARGINS
	var plate_width = total_width + (areas.size() - 1) * AREA_BUFFER_DISTANCE + (PLATE_SIDE_MARGIN * 2.0)
	
	# Depth calculation: max_depth + FRONT_BACK_MARGINS  
	var plate_depth = max_depth + (PLATE_FRONT_BACK_MARGIN * 2.0)
	
	# Height is always 1.0 for plates
	return Vector3(plate_width, 1.0, plate_depth)
