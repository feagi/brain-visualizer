extends VBoxContainer
class_name WindowOptionsMenu_General

const AUTOMATIC: float = 0.0

var _version: LineEdit
var _interface_dropdown: OptionButton
var _advanced_mode: ToggleButton


func _ready() -> void:
	_version = $VBoxContainer/Version
	_interface_dropdown = $VBoxContainer2/OptionButton
	_advanced_mode = $VBoxContainer3/ToggleButton
	
	_advanced_mode.set_toggle_no_signal(BV.UI.is_in_advanced_mode)
	# Keep the UI magnification dropdown in sync with the global UI scale controls (top-right +/-).
	if not BV.UI.theming.theme_changed.is_connected(_on_theme_changed):
		BV.UI.theming.theme_changed.connect(_on_theme_changed)
	_fill_scales()
	# Show the actual Brain Visualizer version (not build timestamp).
	_version.text = str(BVVersion.manual_version)

func _on_theme_changed(_new_theme: Theme) -> void:
	if _interface_dropdown == null:
		return
	_fill_scales()

## Attempts to set BV settings as described in UI
func apply_settings() -> void:
	var picked: float = _interface_dropdown.get_selected_metadata()
	if picked != _shown_scale():
		if picked == AUTOMATIC:
			BV.UI.theming.use_automatic_scale()
		else:
			BV.UI.theming.request_user_theme_scale(picked, InterfaceTheming.THEME_COLORS.DARK)
	BV.UI.set_advanced_mode(_advanced_mode.button_pressed)
	UserLayout.write("interface", "advanced_mode", _advanced_mode.button_pressed)


func _fill_scales() -> void:
	_interface_dropdown.clear()
	_add_scale("Automatic (%d%%)" % roundi(BV.UI.theming.get_automatic_scale() * 100), AUTOMATIC)
	for scale in BV.UI.theming.possible_UI_scales:
		_add_scale("%d%%" % roundi(scale * 100), scale)


func _add_scale(label: String, scale: float) -> void:
	_interface_dropdown.add_item(label)
	var index := _interface_dropdown.item_count - 1
	_interface_dropdown.set_item_metadata(index, scale)
	if scale == _shown_scale():
		_interface_dropdown.select(index)


func _shown_scale() -> float:
	return AUTOMATIC if BV.UI.theming.is_scale_automatic() else BV.UI.theming.loaded_theme_scale.x
