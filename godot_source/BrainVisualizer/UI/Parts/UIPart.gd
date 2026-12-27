@abstract
extends Node
class_name UIPart
## One part of [UIManager], which makes it and holds it as a child.

var ui: UIManager


func _init(manager: UIManager) -> void:
	ui = manager


## Puts [param panel] in the lower right corner of the view, [param above] pixels up, at the size of the rest of the interface.
## Returns how high up it reaches.
func place_in_corner(panel: PanelContainer, above: float) -> float:
	var zoom: float = ui.theming.loaded_theme_scale.x
	var room: Vector2 = (panel.get_parent() as Control).size
	(panel.get_parent() as Control).theme = ui.theming.loaded_theme
	for control: Control in panel.find_children("*", "Control", true, false):
		if control.has_theme_font_size_override(&"font_size"):
			control.add_theme_font_size_override(&"font_size", roundi(18.0 * zoom))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.size = Vector2.ZERO
	panel.offset_right = -12.0
	panel.offset_left = -minf(CORNER_PANEL_WIDTH * zoom, room.x - 24.0) - 12.0
	panel.offset_bottom = -above
	panel.offset_top = -above - panel.get_combined_minimum_size().y
	return above + panel.get_combined_minimum_size().y + 8.0


const CORNER_PANEL_WIDTH: float = 542.0


func make_bar_button(name: String, text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.name = name
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(78.0, 36.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override(&"font_size", 18)
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = UIColors.BUTTON
	style_normal.border_color = UIColors.TEXT_DIM
	style_normal.set_border_width_all(1)
	style_normal.set_corner_radius_all(9)
	style_normal.content_margin_left = 10.0
	style_normal.content_margin_right = 10.0
	style_normal.content_margin_top = 10.0
	style_normal.content_margin_bottom = 10.0
	var style_hover: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = UIColors.BUTTON_HOVER
	style_hover.border_color = UIColors.TEXT_DIM
	var style_pressed: StyleBoxFlat = style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = UIColors.BUTTON_PRESSED
	button.add_theme_stylebox_override(&"normal", style_normal)
	button.add_theme_stylebox_override(&"hover", style_hover)
	button.add_theme_stylebox_override(&"pressed", style_pressed)
	button.add_theme_color_override(&"font_color", UIColors.TEXT)
	button.add_theme_color_override(&"font_hover_color", UIColors.TEXT_STRONG)
	button.add_theme_color_override(&"font_pressed_color", UIColors.TEXT_ON_LIGHT)
	return button
