extends RefCounted
## Builds the theme for one interface scale: sizes come from source_themes/source_dark.tres, colors from UIColors.gd.

const SOURCE := "res://BrainVisualizer/UI/Themes/source_themes/source_dark.tres"
const FOLDER := "res://BrainVisualizer/UI/Themes/"
const SCALES: Array[float] = [0.5, 0.625, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
const SCALED_CONSTANTS: PackedStringArray = ["size_x", "size_y", "separation", "margin_left", "margin_top", "margin_right", "margin_bottom"]
## The handle images of split views have a fixed size, so the space for them has too.
const FIXED_TYPES: PackedStringArray = ["SplitContainer", "HSplitContainer", "VSplitContainer"]
const CORNER := 3
const LIST_FONT_SIZE := 16 ## Godot's own size, which does not follow the scale by itself


static func path_for(scale: float) -> String:
	return FOLDER + ("%d" % int(scale) if is_equal_approx(scale, roundf(scale)) else str(scale)) + "-DARK.tres"


static func build(scale: float) -> Theme:
	var theme: Theme = (load(SOURCE) as Theme).duplicate(true)
	for type in theme.get_type_list():
		for constant in theme.get_constant_list(type):
			if constant in SCALED_CONSTANTS and type not in FIXED_TYPES:
				theme.set_constant(constant, type, int(theme.get_constant(constant, type) * scale))
		for font_size in theme.get_font_size_list(type):
			theme.set_font_size(font_size, type, int(theme.get_font_size(font_size, type) * scale))
	_color_text(theme)
	_color_buttons(theme, scale)
	_color_fields(theme, scale)
	_color_panels(theme, scale)
	_color_lists(theme, scale)
	return theme


static func _color_text(theme: Theme) -> void:
	theme.set_color("font_color", "Label", UIColors.TEXT)
	theme.set_color("font_color", "TooltipLabel", UIColors.TEXT)
	theme.set_color("default_color", "RichTextLabel", UIColors.TEXT)


static func _color_buttons(theme: Theme, scale: float) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var color: Color = {"normal": UIColors.BUTTON, "hover": UIColors.BUTTON_HOVER, "disabled": UIColors.BUTTON_DISABLED}.get(state, UIColors.BUTTON_PRESSED)
		theme.set_stylebox(state, "Button", _flat(color, scale, 8, 2))
		for type: String in ["CheckButton", "CheckBox"]:
			theme.set_stylebox(state, type, _flat(UIColors.CLEAR, scale, 4, 2))
	for type: String in ["Button", "CheckButton", "CheckBox"]:
		var on: Color = UIColors.TEXT_ON_LIGHT if type == "Button" else UIColors.TEXT_STRONG
		for part: String in ["font", "icon"]:
			theme.set_color(part + "_color" if part == "font" else "icon_normal_color", type, UIColors.TEXT)
			theme.set_color(part + "_hover_color", type, UIColors.TEXT_STRONG)
			theme.set_color(part + "_focus_color", type, UIColors.TEXT)
			theme.set_color(part + "_pressed_color", type, on)
			theme.set_color(part + "_hover_pressed_color", type, on)
			theme.set_color(part + "_disabled_color", type, UIColors.TEXT_DISABLED)
		theme.set_stylebox("focus", type, _outline(UIColors.BORDER_STRONG))
	theme.set_type_variation("FlatButton", "Button")
	theme.set_type_variation("MenuTitle", "MenuButton")
	for state: String in ["normal", "disabled", "focus"]:
		theme.set_stylebox(state, "MenuTitle", _flat(UIColors.CLEAR, scale, 8, 2))
	for state: String in ["hover", "pressed", "hover_pressed"]:
		theme.set_stylebox(state, "MenuTitle", _flat(UIColors.BUTTON, scale, 8, 2))
		theme.set_color("font_%s_color" % state, "MenuTitle", UIColors.TEXT_STRONG)
	theme.set_color("font_color", "MenuTitle", UIColors.TEXT)
	theme.set_stylebox("normal", "FlatButton", _flat(UIColors.CLEAR, scale, 8, 2))
	theme.set_stylebox("disabled", "FlatButton", _flat(UIColors.CLEAR, scale, 8, 2))
	for type: String in ["BasePanelContainerButton", "PanelContainerButton"]:
		theme.set_stylebox("panel", type, _flat(UIColors.RAISED, scale))
		theme.set_stylebox("panel_disabled", type, _flat(UIColors.PANEL, scale))
		theme.set_stylebox("panel_hover", type, _flat(UIColors.BUTTON, scale))
		theme.set_stylebox("panel_pressed", type, _flat(UIColors.BUTTON_HOVER, scale))


static func _color_fields(theme: Theme, scale: float) -> void:
	for type: String in ["LineEdit", "TextEdit"]:
		theme.set_stylebox("normal", type, _bordered(_flat(UIColors.FIELD, scale, 6, 2), UIColors.BORDER))
		theme.set_stylebox("read_only", type, _flat(UIColors.PANEL, scale, 6, 2))
		theme.set_stylebox("focus", type, _outline(UIColors.BORDER_STRONG))
		theme.set_color("font_color", type, UIColors.TEXT)
		theme.set_color("font_placeholder_color", type, UIColors.TEXT_FAINT)
		theme.set_color("selection_color", type, UIColors.SELECTED_WASH)
		theme.set_color("caret_color", type, UIColors.TEXT_STRONG)
	theme.set_constant("minimum_character_width", "LineEdit", 3) # with the side margins as wide as 4 without
	theme.set_color("font_uneditable_color", "LineEdit", UIColors.TEXT_FAINT)
	theme.set_color("font_readonly_color", "TextEdit", UIColors.TEXT_FAINT)


static func _color_panels(theme: Theme, scale: float) -> void:
	theme.set_stylebox("panel", "Panel", _flat(UIColors.CANVAS, scale, 0, 0, 0))
	var window := _bordered(_flat(UIColors.PANEL, scale), UIColors.BORDER)
	window.shadow_size = 8
	window.shadow_offset = Vector2(0, 2)
	window.shadow_color = UIColors.SHADOW
	theme.set_stylebox("panel", "PanelContainer", window)
	for docked: String in ["WorkspacePanel", "WorkspaceBar"]:
		theme.set_type_variation(docked, "PanelContainer")
		theme.set_stylebox("panel", docked, _flat(UIColors.PANEL, scale, 6 if docked == "WorkspaceBar" else 0, 2 if docked == "WorkspaceBar" else 0, 0))
	theme.set_stylebox("panel", "TitleBarContainer", _flat(UIColors.RAISED, scale))
	theme.set_stylebox("panel", "TooltipPanel", _bordered(_flat(UIColors.TOOLTIP, scale, 8, 4), UIColors.BORDER_FAINT))
	theme.set_stylebox("panel", "NotificationSystemNotification", _bordered(_flat(UIColors.FLOATING, scale), UIColors.BORDER))
	theme.set_stylebox("panel", "NotificationSystemNotification_Error", _marked(_flat(UIColors.FLOATING, scale), UIColors.ERROR))
	theme.set_stylebox("panel", "NotificationSystemNotification_Warning", _marked(_flat(UIColors.FLOATING, scale), UIColors.WARNING))
	theme.set_stylebox("panel", "PanelContainer_QC_Complete", _marked(_step(UIColors.RAISED, scale), UIColors.GOOD))
	theme.set_stylebox("panel", "PanelContainer_QC_waiting", _marked(_step(UIColors.BUTTON, scale), UIColors.TEXT_STRONG))
	theme.set_stylebox("panel", "PanelContainer_QC_incomplete", _marked(_step(UIColors.RAISED, scale), UIColors.BORDER))
	theme.set_color("touch_dragger_color", "SplitContainer", UIColors.TEXT_DIM)
	theme.set_color("touch_dragger_hover_color", "SplitContainer", UIColors.TEXT)
	theme.set_color("touch_dragger_pressed_color", "SplitContainer", UIColors.TEXT_STRONG)


static func _color_lists(theme: Theme, scale: float) -> void:
	for state: String in ["panel", "panel_selected"]: # a box of the 2D view, with the margins it has
		var box := theme.get_stylebox(state, "GraphNode").duplicate() as StyleBoxFlat
		box.bg_color = Color(UIColors.RAISED, 0.6) # lines behind it stay in sight
		theme.set_stylebox(state, "GraphNode", box)
	theme.set_stylebox("panel", "PopupMenu", _bordered(_flat(UIColors.CANVAS, scale, 4, 4), UIColors.BORDER))
	theme.set_stylebox("panel", "PopupPanel", _bordered(_flat(UIColors.CANVAS, scale, 4, 4), UIColors.BORDER))
	theme.set_stylebox("hover", "PopupMenu", _flat(UIColors.BUTTON_HOVER, scale))
	theme.set_color("font_color", "PopupMenu", UIColors.TEXT)
	theme.set_color("font_hover_color", "PopupMenu", UIColors.TEXT_STRONG)
	theme.set_color("font_separator_color", "PopupMenu", UIColors.TEXT_FAINT)
	theme.set_color("font_accelerator_color", "PopupMenu", UIColors.TEXT_FAINT)
	theme.set_color("font_disabled_color", "PopupMenu", UIColors.TEXT_DISABLED)
	for type: String in ["Tree", "ItemList"]:
		if not theme.has_font_size("font_size", type):
			theme.set_font_size("font_size", type, roundi(LIST_FONT_SIZE * scale))
		theme.set_stylebox("panel", type, _flat(UIColors.CANVAS, scale, 4, 4))
		theme.set_stylebox("focus", type, _outline(UIColors.BORDER))
		for state: String in ["selected", "selected_focus"]:
			theme.set_stylebox(state, type, _flat(UIColors.SELECTED_WASH, scale))
		for state: String in ["hovered", "hover"]:
			theme.set_stylebox(state, type, _flat(UIColors.HOVER_WASH, scale))
		theme.set_color("font_color", type, UIColors.TEXT)
		theme.set_color("font_selected_color", type, UIColors.TEXT_STRONG)
	theme.set_constant("draw_guides", "Tree", 0)
	theme.set_constant("v_separation", "Tree", roundi(1 * scale))
	for state: String in ["cursor", "cursor_unfocused"]:
		theme.set_stylebox(state, "Tree", StyleBoxEmpty.new())
	for type: String in ["TabBar", "TabContainer"]:
		theme.set_stylebox("tab_selected", type, _flat(UIColors.BUTTON, scale, 12, 4))
		theme.set_stylebox("tab_hovered", type, _flat(UIColors.RAISED, scale, 12, 4))
		theme.set_stylebox("tab_unselected", type, _flat(UIColors.CANVAS, scale, 12, 4))
		theme.set_stylebox("tab_disabled", type, _flat(UIColors.CANVAS, scale, 12, 4))
		theme.set_stylebox("tab_focus", type, _outline(UIColors.BORDER))
		theme.set_color("font_selected_color", type, UIColors.TEXT_STRONG)
		theme.set_color("font_hovered_color", type, UIColors.TEXT)
		theme.set_color("font_unselected_color", type, UIColors.TEXT_DIM)
	for type: String in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", type, _flat(UIColors.CANVAS, scale, 5, 5))
		theme.set_stylebox("grabber", type, _flat(UIColors.BUTTON_HOVER, scale))
		theme.set_stylebox("grabber_highlight", type, _flat(UIColors.BORDER_STRONG, scale))
		theme.set_stylebox("grabber_pressed", type, _flat(UIColors.TEXT_DIM, scale))


static func _flat(color: Color, scale: float, margin_x: float = 0, margin_y: float = 0, corner: int = CORNER) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	box.content_margin_left = margin_x * scale
	box.content_margin_right = margin_x * scale
	box.content_margin_top = margin_y * scale
	box.content_margin_bottom = margin_y * scale
	return box


## A step of a Quick Connect window. Its text keeps clear of the mark on the left.
static func _step(color: Color, scale: float) -> StyleBoxFlat:
	var box := _flat(color, scale)
	box.content_margin_left = 10 * scale
	box.content_margin_top = 4 * scale
	return box


static func _bordered(box: StyleBoxFlat, color: Color) -> StyleBoxFlat:
	box.set_border_width_all(1)
	box.border_color = color
	return box


## A colored bar down the left side.
static func _marked(box: StyleBoxFlat, color: Color) -> StyleBoxFlat:
	box.border_width_left = 4
	box.border_color = color
	return box


static func _outline(color: Color) -> StyleBoxFlat:
	var box := _bordered(StyleBoxFlat.new(), color)
	box.draw_center = false
	box.set_corner_radius_all(CORNER)
	return box
