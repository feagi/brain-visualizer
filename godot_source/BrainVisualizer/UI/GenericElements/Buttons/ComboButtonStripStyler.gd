extends RefCounted
class_name ComboButtonStripStyler

## Shared spacing tokens for combo button strips.
const INNER_CONTENT_SEPARATION: int = 8
## One gap for every strip: root bar, Circuit Builder, and Brain Monitor.
const COMBO_PLATE_GAP: int = 2
## Side inset only. Vertical inset would make combo plates taller than the icon buttons.
const ROW_PAD_X: int = 12
## Theme type whose size_x/size_y is the shared top-bar control height.
const TOP_BAR_CONTROL_THEME: StringName = &"TextureButton_TopBar"
## Category icons are smaller than TextureButton_TopBar. The button size itself stays in the theme.
const CATEGORY_ICON_SCALE: float = 0.8
## Combo + icons use the same reduction as category icons.
const PLUS_ICON_SCALE: float = 0.8
## interconnected.png has no transparent margin, so the shared category box still looks full size.
const FULL_BLEED_ICON_SCALE: float = 0.64
## The 2D circuit view and the quick menu are drawn this many interface sizes smaller than the rest.
const SMALL_STRIP_STEPS: int = 2


## The interface size [param steps] below [param current_scale]. Stays on the smallest one when already there.
static func scale_steps_below(scales: Array, current_scale: float, steps: int = SMALL_STRIP_STEPS) -> float:
	for i in range(scales.size()):
		if absf(float(scales[i]) - current_scale) < 0.0001:
			return float(scales[maxi(0, i - steps)])
	push_error("UI scale %s is not in the theme scale list" % current_scale)
	return current_scale


## Size of a category icon. [param theme_button_size] is TextureButton_TopBar from the loaded theme.
static func category_icon_size(theme_button_size: Vector2, full_bleed: bool = false) -> Vector2:
	var factor: float = FULL_BLEED_ICON_SCALE if full_bleed else CATEGORY_ICON_SCALE
	return theme_button_size * factor


## Draw a + at 80 percent. The control keeps the shared top-bar slot so the row height stays put.
static func apply_plus_icon_scale(button: TextureButton) -> void:
	if button == null:
		return
	button.ignore_texture_size = true
	_center_plus_pivot(button)
	if bool(button.get_meta("plus_scale_wired", false)):
		return
	button.set_meta("plus_scale_wired", true)
	button.resized.connect(_center_plus_pivot.bind(button))


static func _center_plus_pivot(button: TextureButton) -> void:
	if button == null or not is_instance_valid(button):
		return
	button.scale = Vector2.ONE
	button.pivot_offset = button.size * 0.5
	button.scale = Vector2(PLUS_ICON_SCALE, PLUS_ICON_SCALE)

