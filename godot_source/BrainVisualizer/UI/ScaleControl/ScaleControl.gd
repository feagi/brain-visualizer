extends Control
class_name ScaleControl
## Independent UI scale control positioned at top-right corner

const BUTTON_SIZE: float = 32.0
const WIDTH: float = 40.0
const HEIGHT: float = 76.0

# Index into BV.UI.possible_UI_scales (ascending). Set from the loaded theme.
var _index_scale: int = 3
var _increase_button: TextureButton
var _decrease_button: TextureButton

func _ready():
	# Get button references
	_increase_button = $Panel/VBoxContainer/IncreaseButton
	_decrease_button = $Panel/VBoxContainer/DecreaseButton
	
	_sync_index_with_loaded_theme()
	_scale_buttons()
	BV.UI.theme_changed.connect(_on_theme_changed)
	
	# Initialize button states
	_update_button_states()

func _increase_scale() -> void:
	_index_scale += 1
	_index_scale = mini(_index_scale, len(BV.UI.possible_UI_scales) - 1)
	_update_button_states()
	print("ScaleControl: Requesting scale change to " + str(BV.UI.possible_UI_scales[_index_scale]))
	BV.UI.request_user_theme_scale(BV.UI.possible_UI_scales[_index_scale], UIManager.THEME_COLORS.DARK)

func _decrease_scale() -> void:
	_index_scale -= 1
	_index_scale = maxi(_index_scale, 0)
	_update_button_states()
	print("ScaleControl: Requesting scale change to " + str(BV.UI.possible_UI_scales[_index_scale]))
	BV.UI.request_user_theme_scale(BV.UI.possible_UI_scales[_index_scale], UIManager.THEME_COLORS.DARK)

func _update_button_states() -> void:
	_increase_button.disabled = _index_scale == len(BV.UI.possible_UI_scales) - 1
	_decrease_button.disabled = _index_scale == 0

## Aligns button state with the startup theme selected by UIManager.
func _sync_index_with_loaded_theme() -> void:
	if BV.UI.possible_UI_scales.is_empty():
		return
	var current_scale: float = BV.UI.loaded_theme_scale.x
	for i in range(BV.UI.possible_UI_scales.size()):
		if abs(BV.UI.possible_UI_scales[i] - current_scale) < 0.0001:
			_index_scale = i
			return




func _on_theme_changed(_theme: Theme) -> void:
	_sync_index_with_loaded_theme()
	_scale_buttons()
	_update_button_states()


func _scale_buttons() -> void:
	var scale_now: float = BV.UI.loaded_theme_scale.x
	for button: TextureButton in [_increase_button, _decrease_button]:
		button.custom_minimum_size = Vector2.ONE * roundf(BUTTON_SIZE * scale_now)
	offset_left = offset_right - roundf(WIDTH * scale_now)
	offset_bottom = offset_top + roundf(HEIGHT * scale_now)
