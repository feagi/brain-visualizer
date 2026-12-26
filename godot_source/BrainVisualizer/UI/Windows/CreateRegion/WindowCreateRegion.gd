extends BaseDraggableWindow
class_name WindowCreateRegion

const WINDOW_NAME: StringName = "create_region"
const BUTTON_PREFAB: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Scroll/ScrollIItemPrefab.tscn")


var _region_drop_down: RegionDropDown
var _name_box: TextInput
var _vector: Vector3iSpinboxField
var _add_button: ButtonTextureRectScaling
var _scroll_section: ScrollSectionGeneric
var _validation_message_row: MarginContainer
var _validation_message_label: Label
const _VALIDATION_ERROR_COLOR: Color = UIColors.ERROR
var _preview: UI_BrainMonitor_BrainRegionPreview
var _preview_host_bm: UI_BrainMonitor_3DScene = null
var _parent_region: BrainRegion = null
var _force_main_scene_context: bool = false
var _placement_anchor: Control = null
var _placement_anchor_rect: Rect2 = Rect2()
var _placement_anchor_rect_exact_top_left: bool = false

func _ready():
	super()
	_region_drop_down = _window_internals.get_node("HBoxContainer3/RegionDropDown")
	_name_box = _window_internals.get_node("HBoxContainer/TextInput")
	_vector = _window_internals.get_node("HBoxContainer2/Vector3fField")
	_add_button = _window_internals.get_node("ScrollSectionGenericTemplate/HBoxContainer/Add")
	_scroll_section = _window_internals.get_node("ScrollSectionGenericTemplate/PanelContainer/ScrollSectionGeneric")
	_validation_message_row = _window_internals.get_node("ValidationMessageRow")
	_validation_message_label = _window_internals.get_node("ValidationMessageRow/ValidationMessageLabel")
	# BaseDraggableWindow's ScaleThemeApplier sets all TextureRects to the theme "TextureRect" min size (large).
	# This "+" must stay compact next to "Define Internals".
	var theme_cb := Callable(self, "_on_ui_theme_changed_reapply_add_button")
	if not BV.UI.theming.theme_changed.is_connected(theme_cb):
		BV.UI.theming.theme_changed.connect(theme_cb)
	if _validation_message_row != null:
		_validation_message_row.visible = false
	_clear_validation_message()
	if _name_box != null:
		if not _name_box.text_changed.is_connected(_on_name_text_changed):
			_name_box.text_changed.connect(_on_name_text_changed)
	_name_box.text_submitted.connect(func(_text: String) -> void: _create_region_button_pressed())
	call_deferred("_apply_anchored_placement_if_needed")
	call_deferred("_apply_define_internals_add_button_size")

## Called by WindowManager before add_child when opening near a toolbar button.
func set_placement_anchor(anchor: Control) -> void:
	_placement_anchor = anchor

## Root-viewport rect fallback for anchor placement.
func set_placement_anchor_rect(anchor_rect: Rect2, exact_top_left: bool = false) -> void:
	_placement_anchor_rect = anchor_rect
	_placement_anchor_rect_exact_top_left = exact_top_left

func _apply_anchored_placement_if_needed() -> void:
	if not _placement_anchor_rect.has_area() and (_placement_anchor == null or not is_instance_valid(_placement_anchor)):
		return
	await get_tree().process_frame
	var window_size: Vector2i = size
	if window_size.x < 2 or window_size.y < 2:
		window_size = get_combined_minimum_size()
	if window_size.x < 2 or window_size.y < 2:
		visible = true
		return
	var pos: Vector2i = Vector2i.ZERO
	if _placement_anchor_rect.has_area():
		if _placement_anchor_rect_exact_top_left:
			pos = BV.WM.position_window_at_top_left_of_rect(self, _placement_anchor_rect, window_size)
		else:
			pos = BV.WM.position_window_below_anchor_rect(self, _placement_anchor_rect, window_size)
	elif _placement_anchor != null and is_instance_valid(_placement_anchor):
		pos = BV.WM.position_window_below_anchor(self, _placement_anchor, window_size)
	if pos != Vector2i.ZERO:
		position = pos
	visible = true


func _on_ui_theme_changed_reapply_add_button(_new_theme: Theme) -> void:
	call_deferred("_apply_define_internals_add_button_size")


func _apply_define_internals_add_button_size() -> void:
	if _add_button == null:
		return
	var dim: int = 24
	var label: Label = _add_button.get_parent().get_node_or_null("Label") as Label
	if label != null:
		var line_h: float = label.get_line_height()
		if line_h > 0.0:
			dim = int(round(line_h))
		else:
			dim = int(round(float(label.get_theme_font_size("font_size"))))
	dim = maxi(dim, 16)
	_add_button.custom_minimum_size = Vector2(dim, dim)
	_add_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func setup(parent_region: BrainRegion, selected_items: Array[GenomeObject] = [], force_main_scene_context: bool = false) -> void:
	_setup_base_window(WINDOW_NAME)
	_parent_region = parent_region
	_force_main_scene_context = force_main_scene_context
	_name_box.call_deferred("grab_focus")
	_region_drop_down.set_selected_region(parent_region)
	for selected in selected_items:
		_scroll_section.add_text_button_with_delete(selected, selected.friendly_name, Callable())
	
	# Prefer embedded/split Brain Monitor — temp_root_bm draws behind CB_Holder and appears under split view.
	var default_3d: Vector3i
	var brain_monitor: UI_BrainMonitor_3DScene = null
	if _force_main_scene_context and BV.UI != null and BV.UI.temp_root_bm != null:
		brain_monitor = BV.UI.temp_root_bm
	else:
		brain_monitor = BV.UI.views.get_brain_monitor_for_new_circuit_preview()
	if brain_monitor == null and BV.UI != null:
		# Hard guard: never proceed with a null BM if any monitor exists in scene.
		var visible_bms: Array[UI_BrainMonitor_3DScene] = BV.UI.views.get_all_visible_brain_monitors()
		if visible_bms.size() > 0:
			brain_monitor = visible_bms[0]
		elif BV.UI.temp_root_bm != null:
			brain_monitor = BV.UI.temp_root_bm
	if brain_monitor != null and brain_monitor.has_method("suggest_feagi_position_for_new_circuit_visible_open_space"):
		default_3d = brain_monitor.suggest_feagi_position_for_new_circuit_visible_open_space()
	else:
		var rand: RandomNumberGenerator = RandomNumberGenerator.new()
		default_3d = Vector3i(
			rand.randi_range(-50, 50),
			rand.randi_range(5, 25),
			rand.randi_range(-50, 50)
		)
	_vector.current_vector = default_3d

	# Clear any existing brain-region previews to avoid duplicates
	_clear_existing_region_previews()
	# Create a lightweight transient region for preview positioning (no mutation of FEAGI cache)
	var temp_region: BrainRegion = BrainRegion.new("__preview__", "(preview)", Vector2i.ZERO, default_3d)
	# Use brain monitor's factory to create the preview (handles parenting/lifecycle).
	# Do not auto-frame: reframing after adding the preview zooms the camera and can push existing circuit / region plates out of view or past the far plane.
	if brain_monitor != null:
		_preview_host_bm = brain_monitor
		_preview = brain_monitor.create_brain_region_preview(temp_region, default_3d, false, false, true)
		# Enable relocate gizmo for the transient preview so user can place before creation.
		if _preview_host_bm.transforms.has_method("start_brain_region_preview_relocation"):
			_preview_host_bm.transforms.start_brain_region_preview_relocation(
				_preview,
				default_3d,
				Callable(self, "_on_preview_moved_via_gizmo"),
				_create_region_button_pressed,
				_user_requesting_exit
			)

	# React to coordinate spinbox changes to move preview
	_vector.user_updated_vector.connect(_on_preview_coords_changed)
	# Also remove preview once FEAGI confirms the region was added
	FeagiCore.feagi_local_cache.brain_regions.region_added.connect(_on_region_added)
		

func _footer() -> Control:
	return _window_internals.get_node_or_null("Buttons") as Control


func _add_button_pressed() -> void:
	var selected: Array[GenomeObject] = []
	selected.assign(_scroll_section.get_key_array())
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_multiple_objects_moving_to_subregion(
		FeagiCore.feagi_local_cache.brain_regions.get_root_region(),
		selected)
	var genome_window:WindowSelectGenomeObject = BV.WM.spawn_select_genome_object(config)
	genome_window.final_selection.connect(_selection_complete)

func _selection_complete(array: Array[GenomeObject]) -> void:
	_scroll_section.remove_all_items()
	for object in array:
		_scroll_section.add_text_button_with_delete(object, object.friendly_name, Callable())
	

func _create_region_button_pressed() -> void:
	var region: BrainRegion = _region_drop_down.get_selected_region()
	var selected: Array[GenomeObject] = []
	selected.assign(_scroll_section.get_key_array())
	var region_name: StringName = _name_box.text
	
	var coords_3D: Vector3i = _vector.current_vector
	# Genome 2D layout matches horizontal FEAGI placement (same as 3D x / z).
	var coords_2D: Vector2i = Vector2i(coords_3D.x, coords_3D.z)
	
	if region_name == "":
		_show_inline_validation_error("Please define a name for your neural circuit")
		return
	if BV != null and BV.WM != null and BV.WM.has_method("set_suppress_auto_open_3d_tabs"):
		# Keep suppression active beyond this window's lifetime; auto-reset if no region-add event occurs.
		BV.WM.set_suppress_auto_open_3d_tabs(true, 8000)
	SelectionActions.say_if_name_is_taken(region_name, SelectionActions.all_circuits())
	FeagiCore.requests.circuits.create_region(region, selected, region_name, coords_2D, coords_3D)
	_cleanup_region_preview_session()
	close_window()

func _back_pressed() -> void:
	_cleanup_region_preview_session()
	close_window()
	BV.WM.spawn_select_region_template(_parent_region)

func _user_requesting_exit() -> void:
	_cleanup_region_preview_session()
	close_window()

func _on_preview_coords_changed(new_coords: Vector3i) -> void:
	if _preview:
		_preview.update_position_with_new_FEAGI_coordinate(new_coords)

func _on_name_text_changed(_new_text: String) -> void:
	_clear_validation_message()

func _clear_validation_message() -> void:
	if _validation_message_label == null:
		return
	_validation_message_label.text = ""
	_validation_message_label.remove_theme_color_override("font_color")
	if _validation_message_row != null:
		_validation_message_row.visible = false

func _show_inline_validation_error(message: String) -> void:
	if _validation_message_label == null:
		return
	_validation_message_label.text = message
	_validation_message_label.add_theme_color_override("font_color", _VALIDATION_ERROR_COLOR)
	if _validation_message_row != null:
		_validation_message_row.visible = true

func _on_preview_moved_via_gizmo(new_coords: Vector3i) -> void:
	# Keep the Create Region 3D position field synchronized with gizmo drag updates.
	_vector.current_vector = new_coords

func _cleanup_region_preview_session() -> void:
	if _preview:
		if _preview_host_bm != null and _preview_host_bm.transforms.has_method("stop_brain_region_preview_relocation"):
			_preview_host_bm.transforms.stop_brain_region_preview_relocation(_preview)
		_preview.cleanup()
		_preview = null
	_preview_host_bm = null

func _clear_existing_region_previews() -> void:
	var bms: Array[UI_BrainMonitor_3DScene] = []
	bms.append_array(BV.UI.views.get_all_visible_brain_monitors())
	if BV.UI.temp_root_bm != null:
		var tr: UI_BrainMonitor_3DScene = BV.UI.temp_root_bm
		var have_tr: bool = false
		for b in bms:
			if b == tr:
				have_tr = true
				break
		if not have_tr:
			bms.append(tr)
	for bm in bms:
		if bm == null:
			continue
		for child in bm._node_3D_root.get_children():
			if child is UI_BrainMonitor_BrainRegionPreview:
				(child as UI_BrainMonitor_BrainRegionPreview).cleanup()

func _on_region_added(_new_region: BrainRegion) -> void:
	# FEAGI confirmed creation; ensure preview is removed
	_cleanup_region_preview_session()
	if FeagiCore.feagi_local_cache.brain_regions.region_added.is_connected(_on_region_added):
		FeagiCore.feagi_local_cache.brain_regions.region_added.disconnect(_on_region_added)

func _exit_tree() -> void:
	# Safety cleanup if window closed via other path
	_cleanup_region_preview_session()
	if FeagiCore.feagi_local_cache.brain_regions and FeagiCore.feagi_local_cache.brain_regions.region_added.is_connected(_on_region_added):
		FeagiCore.feagi_local_cache.brain_regions.region_added.disconnect(_on_region_added)
