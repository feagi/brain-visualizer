extends BaseDraggableWindow
class_name WindowSelectRegionTemplate

const WINDOW_NAME: StringName = "select_region_template"
const CREATE_REGION_LABEL: StringName = "Create New Circuit"
const CIRCUIT_ICON: Texture2D = preload("res://BrainVisualizer/UI/GenericResources/ButtonIcons/architecture.png")
const CLASSIFIER_TITLE: StringName = "Classifier"
const INTEGRATED_CIRCUIT_MARK: String = "IC"
const INTEGRATED_CIRCUIT_TOOLTIP: String = "Integrated Circuit. A custom circuit you configure. The others are genomes or connectomes."
const IC_CHIP_PAD_PX: int = 4
const IC_CHIP_OVERHANG_PX: int = 12
const IC_CHIP_BACKGROUND: Color = UIColors.SHARED
const IC_CHIP_TEXT: Color = UIColors.TEXT_ON_LIGHT
const CLASSIFIER_ICON: Texture2D = preload("res://BrainVisualizer/UI/GenericResources/ButtonIcons/carbon.png")
const CIRCUITS_DIR_NAME: StringName = "circuits"
const MANIFEST_FILENAME: StringName = "manifest.json"
const GENOME_FILENAME: StringName = "genome.genome"
const HUB_URL: String = "https://hub.brainsforrobots.com"

var _cancel_button: Button
var _icon_grid: GridContainer
var _parent_region: BrainRegion = null
var _force_main_scene_context: bool = false
var _footer_link: LinkButton
var _placement_anchor: Control = null
var _placement_anchor_rect: Rect2 = Rect2()
var _placement_anchor_rect_exact_top_left: bool = false


func _ready() -> void:
	super()
	_cancel_button = _window_internals.get_node("Buttons/Cancel")
	_icon_grid = _window_internals.get_node("Scroll/ContentMargin/IconGrid")
	_footer_link = _window_internals.get_node("FooterNote/HubLink")
	_cancel_button.pressed.connect(_on_cancel)
	_footer_link.pressed.connect(_on_hub_link_pressed)
	_apply_footer_font_bump()
	call_deferred("_apply_anchored_placement_if_needed")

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


## Prepare and display the circuit selection window.
func setup(parent_region: BrainRegion = null, force_main_scene_context: bool = false) -> void:
	_setup_base_window(WINDOW_NAME)
	_parent_region = parent_region
	_force_main_scene_context = force_main_scene_context
	var title_bar = get_node("TitleBar")
	if title_bar != null:
		title_bar.set("title", "Add Circuit")
	_populate_grid()


## Close the window without action.
func _on_cancel() -> void:
	close_window()


## Populate the selection grid with fixed options.
func _populate_grid() -> void:
	for child in _icon_grid.get_children():
		child.queue_free()
	_icon_grid.add_theme_constant_override("v_separation", 40)
	_add_locked_create_region_tile()
	_add_manifest_tiles()
	_add_classifier_tile()
	_fit_height.call_deferred() # the tiles of the last time are gone by then


## As high as its rows, and never higher than BV's window: then the list scrolls and Cancel stays in view.
func _fit_height() -> void:
	var rows: float = _icon_grid.get_combined_minimum_size().y + 8.0
	var room: float = get_viewport_rect().size.y / maxf(get_global_transform().get_scale().y, 0.01) - 260.0
	(_window_internals.get_node("Scroll") as ScrollContainer).custom_minimum_size.y = clampf(rows, 120.0, maxf(room, 120.0))
	reset_size()


## Add the first tile that opens the Create Brain Region window.
func _add_locked_create_region_tile() -> void:
	var tile := VBoxContainer.new()
	tile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.custom_minimum_size.x = 128
	tile.alignment = BoxContainer.ALIGNMENT_BEGIN
	tile.set_meta("locked", true)
	
	var button := TextureButton.new()
	button.custom_minimum_size = Vector2(128, 128)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.texture_normal = CIRCUIT_ICON
	button.texture_hover = button.texture_normal
	button.texture_pressed = button.texture_normal
	button.pressed.connect(_open_create_region)
	
	var name_label := Label.new()
	name_label.text = CREATE_REGION_LABEL
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	name_label.custom_minimum_size.x = 128
	name_label.custom_minimum_size.y = 40
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	name_label.max_lines_visible = 2
	
	tile.add_child(button)
	tile.add_child(name_label)
	_icon_grid.add_child(tile)


## Open the existing Create Brain Region window.
func _open_create_region() -> void:
	var parent_region: BrainRegion = _parent_region
	if parent_region == null:
		parent_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	var empty_selection: Array[GenomeObject] = []
	var anchor_rect: Rect2 = Rect2()
	if BV != null and BV.WM != null:
		anchor_rect = BV.WM.get_anchor_rect_for_placement(self)
	BV.WM.spawn_create_region(parent_region, empty_selection, _force_main_scene_context, null, anchor_rect, true)
	close_window()

## Open the published-circuit catalog in the system browser.
func _on_hub_link_pressed() -> void:
	var error := OS.shell_open(HUB_URL)
	if error != OK:
		push_error("Add Circuit: Unable to open %s. Error: %d" % [HUB_URL, error])


## Keep the hub link on the same font and size as the words in front of it.
func _apply_footer_font_bump() -> void:
	var prefix: Label = _window_internals.get_node_or_null("FooterNote/Prefix")
	if prefix == null or _footer_link == null:
		return
	var base_size := prefix.get_theme_font_size("font_size")
	if base_size <= 0:
		return
	var size := base_size + 2
	prefix.add_theme_font_size_override("font_size", size)
	_footer_link.add_theme_font_size_override("font_size", size)
	var font := prefix.get_theme_font("font")
	if font != null:
		_footer_link.add_theme_font_override("font", font)

## Load circuits from the manifest and add tiles.
func _add_manifest_tiles() -> void:
	var manifest := _load_manifest()
	if manifest.is_empty():
		return
	var circuits: Dictionary = manifest.get("circuits", {})
	if circuits.is_empty():
		return
	
	var sorted_keys: Array = circuits.keys()
	sorted_keys.sort_custom(func(a, b):
		var a_title: String = String(circuits.get(a, {}).get("title", a))
		var b_title: String = String(circuits.get(b, {}).get("title", b))
		return a_title.to_lower() < b_title.to_lower()
	)
	
	for circuit_key in sorted_keys:
		var circuit_data: Dictionary = circuits.get(circuit_key, {})
		_add_circuit_tile(String(circuit_key), circuit_data)


## Add a circuit tile from manifest data.
func _add_circuit_tile(circuit_folder: String, metadata: Dictionary) -> void:
	var title: String = String(metadata.get("title", circuit_folder))
	var icon_rel_path: String = String(metadata.get("icon_path", ""))
	if icon_rel_path == "":
		BV.NOTIF.add_notification("Circuit '%s' missing icon_path in manifest" % title, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	
	var icon_path := _resolve_circuits_path(icon_rel_path)
	if not FileAccess.file_exists(icon_path):
		BV.NOTIF.add_notification("Circuit icon not found: %s" % icon_rel_path, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	
	var image := Image.new()
	var image_err := image.load(icon_path)
	if image_err != OK:
		BV.NOTIF.add_notification("Failed to load circuit icon: %s" % icon_rel_path, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	var texture := ImageTexture.create_from_image(image)
	
	var genome_path := _resolve_circuits_path(circuit_folder.path_join(GENOME_FILENAME))
	if not FileAccess.file_exists(genome_path):
		BV.NOTIF.add_notification("Circuit genome not found: %s" % genome_path.get_file(), NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	
	var tile := VBoxContainer.new()
	tile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.custom_minimum_size.x = 128
	tile.alignment = BoxContainer.ALIGNMENT_BEGIN
	
	var button := TextureButton.new()
	button.custom_minimum_size = Vector2(128, 128)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.texture_normal = texture
	button.texture_hover = texture
	button.texture_pressed = texture
	button.pressed.connect(func(): await _upload_circuit(button, title, genome_path))
	
	var name_label := Label.new()
	name_label.text = title
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	name_label.custom_minimum_size.x = 128
	name_label.custom_minimum_size.y = 40
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	name_label.max_lines_visible = 2
	
	tile.add_child(button)
	tile.add_child(name_label)
	_icon_grid.add_child(tile)


## Classifier is created in the current region. It is not a packaged genome like the logic gates.
func _add_classifier_tile() -> void:
	var tile := VBoxContainer.new()
	tile.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.custom_minimum_size.x = 128
	tile.alignment = BoxContainer.ALIGNMENT_BEGIN

	var button := TextureButton.new()
	button.custom_minimum_size = Vector2(128, 128)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.texture_normal = CLASSIFIER_ICON
	button.texture_hover = CLASSIFIER_ICON
	button.texture_pressed = CLASSIFIER_ICON
	button.pressed.connect(_open_create_classifier)

	var name_label := Label.new()
	name_label.text = CLASSIFIER_TITLE
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	name_label.custom_minimum_size.x = 128
	name_label.custom_minimum_size.y = 40
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	name_label.max_lines_visible = 2

	# Same draw order as the other tiles. A raised z_index is added to the window and paints over every other window.
	tile.clip_contents = false
	tile.add_child(_make_classifier_icon_with_chip(button))
	tile.add_child(name_label)
	_icon_grid.add_child(tile)
	_reserve_room_for_ic_chip_overhang()


## Image with the IC chip pinned to the top-right corner.
func _make_classifier_icon_with_chip(button: TextureButton) -> Control:
	var host := Control.new()
	host.custom_minimum_size = button.custom_minimum_size
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.clip_contents = false
	button.set_anchors_preset(Control.PRESET_FULL_RECT)
	button.offset_left = 0
	button.offset_top = 0
	button.offset_right = 0
	button.offset_bottom = 0
	host.add_child(button)
	var chip := _make_integrated_circuit_badge()
	host.add_child(chip)
	host.resized.connect(_place_ic_chip_on_icon.bind(host, chip))
	chip.resized.connect(_place_ic_chip_on_icon.bind(host, chip))
	return host


## Hang the chip off the image corner so part of it sits outside the picture.
func _place_ic_chip_on_icon(host: Control, chip: Control) -> void:
	var chip_size := chip.get_combined_minimum_size()
	var overhang := float(IC_CHIP_OVERHANG_PX)
	var next_position := Vector2(host.size.x - chip_size.x + overhang, -overhang)
	if chip.size != chip_size:
		chip.size = chip_size
	if chip.position != next_position:
		chip.position = next_position


## The scroll pane clips anything above the grid. Leave room for the chip that hangs off the image.
func _reserve_room_for_ic_chip_overhang() -> void:
	var margin := _icon_grid.get_parent() as MarginContainer
	if margin == null:
		push_error("Add Circuit grid has no margin to clear the IC chip")
		return
	var top := int(margin.get_theme_constant("margin_top"))
	if top < IC_CHIP_OVERHANG_PX:
		margin.add_theme_constant_override("margin_top", IC_CHIP_OVERHANG_PX)


## High-contrast IC mark on the circuit image. The tooltip carries the full name.
func _make_integrated_circuit_badge() -> PanelContainer:
	var badge := PanelContainer.new()
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	badge.mouse_filter = Control.MOUSE_FILTER_STOP
	badge.tooltip_text = INTEGRATED_CIRCUIT_TOOLTIP
	var plate := StyleBoxFlat.new()
	plate.bg_color = IC_CHIP_BACKGROUND
	plate.content_margin_left = IC_CHIP_PAD_PX
	plate.content_margin_right = IC_CHIP_PAD_PX
	plate.content_margin_top = 0
	plate.content_margin_bottom = 0
	plate.set_corner_radius_all(3)
	plate.border_width_left = 1
	plate.border_width_top = 1
	plate.border_width_right = 1
	plate.border_width_bottom = 1
	plate.border_color = IC_CHIP_TEXT
	badge.add_theme_stylebox_override("panel", plate)
	var label := Label.new()
	label.text = INTEGRATED_CIRCUIT_MARK
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", IC_CHIP_TEXT)
	badge.add_child(label)
	badge.gui_input.connect(_on_ic_chip_gui_input)
	return badge


func _on_ic_chip_gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT or not mouse_event.pressed:
		return
	_open_create_classifier()


## Open the classifier editor for the same region this Add Circuit window was opened on.
func _open_create_classifier() -> void:
	var parent_region: BrainRegion = _parent_region
	if parent_region == null and FeagiCore != null and FeagiCore.feagi_local_cache != null:
		parent_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	if parent_region == null:
		BV.NOTIF.add_notification(
			"Open a circuit before adding a classifier",
			NotificationSystemNotification.NOTIFICATION_TYPE.ERROR
		)
		return
	BV.WM.spawn_create_classifier_for_region(parent_region, null)
	close_window()


## Upload the selected circuit genome to FEAGI.
func _upload_circuit(button: TextureButton, title: String, genome_path: String) -> void:
	button.disabled = true
	_remember_packaged_circuit_placement_region()
	var result: FeagiRequestOutput = await FeagiCore.requests.request_amalgamation_by_upload(genome_path)
	button.disabled = false
	
	if result.has_timed_out or result.has_errored or result.failed_requirement:
		_forget_packaged_circuit_placement_region()
		BV.NOTIF.add_notification("Failed to load circuit '%s'" % title, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return
	
	BV.NOTIF.add_notification("Circuit '%s' uploaded. Waiting for placement..." % title, NotificationSystemNotification.NOTIFICATION_TYPE.INFO)
	close_window()


## The placement window opens later from the health check, so the initiating circuit has to be stored first.
## Top-bar Add Circuit forces the root scene and does not store a circuit.
func _remember_packaged_circuit_placement_region() -> void:
	if _force_main_scene_context or _parent_region == null:
		return
	if BV == null or BV.WM == null:
		return
	BV.WM.note_amalgamation_placement_region(_parent_region)


func _forget_packaged_circuit_placement_region() -> void:
	if BV == null or BV.WM == null:
		return
	BV.WM.clear_amalgamation_placement_region()


## Read circuits manifest from disk.
func _load_manifest() -> Dictionary:
	var manifest_path := _resolve_circuits_path(MANIFEST_FILENAME)
	if not FileAccess.file_exists(manifest_path):
		return {} # this BV came without ready-made circuits
	var file := FileAccess.open(manifest_path, FileAccess.READ)
	if file == null:
		BV.NOTIF.add_notification("Unable to read circuits manifest", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
		return {}
	var content := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if parsed is Dictionary:
		return parsed
	BV.NOTIF.add_notification("Invalid circuits manifest format", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return {}


## Resolve a path relative to the circuits folder.
func _resolve_circuits_path(relative_path: String) -> String:
	var res_root := ProjectSettings.globalize_path("res://")
	var project_root := res_root.path_join("..")
	var circuits_root := project_root.path_join(CIRCUITS_DIR_NAME)
	return circuits_root.path_join(relative_path)
