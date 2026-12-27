extends BaseDraggableWindow
class_name WindowIsolatedCorticalArea
## Floating 3D inspect view of one cortical area. Opens with its top-left on the click.
## Drag the bottom-right corner, right edge, or bottom edge to resize. An outside click closes it.

const WINDOW_NAME: StringName = &"isolated_cortical_inspect"
const IsolatedAreaInspectLib = preload("res://addons/UI_BrainMonitor/IsolatedAreaInspect.gd")

## Size when the view first opens.
@export var view_size: Vector2 = Vector2(480, 360)
## Smallest size the user can drag to.
const MIN_VIEW_SIZE: Vector2 = Vector2(280, 200)
const BORDER_COLOR: Color = UIColors.BORDER_STRONG
const BORDER_WIDTH: int = 2

var _click_point: Vector2 = Vector2.ZERO
var _has_click_point: bool = false
var _area: AbstractCorticalArea = null
var _monitor: UI_BrainMonitor_3DScene = null


func _ready() -> void:
	super._ready()
	apply_condensed_chrome()
	_apply_visible_border()
	custom_minimum_size = view_size
	ResizeEdges.add_to(self, _window_panel).dragged.connect(_on_edge_dragged)


## Click position in root-viewport space. Set before [method setup].
func set_click_point(click_in_root: Vector2) -> void:
	_click_point = click_in_root
	_has_click_point = true


func setup(area: AbstractCorticalArea) -> void:
	if area == null:
		push_error("Isolated cortical inspect was opened without a cortical area")
		close_window()
		return
	_setup_base_window(WINDOW_NAME)
	_area = area
	_titlebar.title = area.friendly_name
	_monitor = UI_BrainMonitor_3DScene.create_uninitialized_brain_monitor()
	_monitor.custom_minimum_size = MIN_VIEW_SIZE
	_monitor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_monitor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_monitor.mouse_filter = Control.MOUSE_FILTER_STOP
	_window_internals.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_window_internals.add_child(_monitor)
	_monitor.framing.enable_startup_camera_intro = false
	_monitor.setup_isolated_cortical_area(area)
	_monitor.repeated_firing.requesting_to_fire_selected_neurons.connect(BV.UI.manual_firing.send_activations_to_FEAGI)
	_monitor.requesting_to_clear_all_selected_neurons.connect(BV.UI.voxel_capture.handle_voxel_selection_cleared)
	_monitor.cortical_area_selected_neurons_changed.connect(BV.UI.voxel_capture.handle_voxel_selection_changed)
	_monitor.cortical_area_selected_neurons_changed_delta.connect(BV.UI.voxel_capture.handle_voxel_selection_changed_delta)
	if not area.about_to_be_deleted.is_connected(_on_area_deleted):
		area.about_to_be_deleted.connect(_on_area_deleted)
	size = view_size
	_place_when_laid_out()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and _monitor != null and is_instance_valid(_monitor) and _monitor.scene_pointer.is_pointer_over_view():
		_monitor.forward_key_to_camera(event)
	super._input(event)


func _place_when_laid_out() -> void:
	await get_tree().process_frame
	if _monitor != null and is_instance_valid(_monitor):
		_monitor._update_subviewport_size()
	var window_size: Vector2i = size
	if window_size.x < 2 or window_size.y < 2:
		window_size = Vector2i(view_size)
	if _has_click_point:
		var min_top := 0.0
		if BV != null and BV.WM != null:
			var bar_bottom: int = BV.WM._get_top_bar_bottom_y_in_root_viewport()
			if bar_bottom > 0:
				min_top = float(bar_bottom + WindowManager.ANCHOR_PLACEMENT_MARGIN_PX)
		var pos: Vector2 = IsolatedAreaInspectLib.top_left_for_click(
			_click_point,
			Vector2(window_size),
			_room_above_status_bar(),
			min_top,
		)
		position = Vector2i(roundi(pos.x), roundi(pos.y))
	visible = true


## The app window without the status bar, which has to stay readable.
func _room_above_status_bar() -> Rect2:
	var room := get_viewport().get_visible_rect()
	if BV.UI._fps_label != null:
		room.size.y = BV.UI._fps_label.get_global_rect().position.y - WindowManager.ANCHOR_PLACEMENT_MARGIN_PX - room.position.y
	return room


func _on_area_deleted() -> void:
	close_window()


func _apply_visible_border() -> void:
	if _window_panel == null:
		return
	var border := StyleBoxFlat.new()
	border.bg_color = UIColors.CLEAR
	border.border_color = BORDER_COLOR
	border.set_border_width_all(BORDER_WIDTH)
	_window_panel.add_theme_stylebox_override(&"panel", border)


func _on_edge_dragged(start: Vector2, delta: Vector2, edge: String) -> void:
	var room: Vector2 = _room_above_status_bar().end - position
	var new_size: Vector2 = ResizeEdges.size_after(start, delta, edge, MIN_VIEW_SIZE, room.max(MIN_VIEW_SIZE))
	custom_minimum_size = new_size
	size = new_size
	if _monitor != null and is_instance_valid(_monitor):
		_monitor._update_subviewport_size()
