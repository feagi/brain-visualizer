@abstract
extends BoxContainer
class_name StyledTooltip
## A tooltip in BV's own style: a text on a dark panel and a small triangle that points at what it is about.
## The two kinds differ in the side they stand on.

const FADE_DURATION: float = 0.15
const PADDING: Vector2i = Vector2i(12, 8)
const SCREEN_MARGIN: float = 10.0
const MAX_VISIBLE_TEXT_LINES: int = 2
const BODY_BG_COLOR: Color = UIColors.TOOLTIP
const BODY_EDGE_COLOR: Color = UIColors.BORDER_FAINT
const TOOLTIP_THEME_TYPE: StringName = &"TooltipLabel"

var _caret: Control
var _body: PanelContainer
var _label: Label
var _tween: Tween
var _current_anchor: Control = null
var _about: Control = null ## What must stay in sight and under the pointer. Mostly the anchor itself.
var _shown: int = 0 ## Counts the calls, so that a late one does not bring back what was hidden meanwhile
var _line_limit: int = MAX_VISIBLE_TEXT_LINES ## -1 shows every line
var _wrap_width: float ## Unscaled, like the widths below

signal tooltip_hidden()


@abstract func _default_wrap_width() -> float
@abstract func _least_width() -> float
@abstract func _text_alignment() -> HorizontalAlignment
## The room the triangle takes. Zero along the side of the panel.
@abstract func _caret_size() -> Vector2
@abstract func _draw_caret() -> void
## Corners of the panel: flat where the triangle is.
@abstract func _round_corners(style: StyleBoxFlat) -> void
## Top left of the tooltip beside [param anchor], in the root window.
@abstract func _place_beside(anchor: Rect2, own_size: Vector2, screen: Rect2) -> Vector2


func _ready() -> void:
	hide()
	modulate = UIColors.MODULATE_HIDDEN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 1000
	_wrap_width = _default_wrap_width()
	add_theme_constant_override("separation", 0)

	_caret = Control.new()
	_caret.name = "TooltipCaret"
	_caret.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caret.size_flags_horizontal = Control.SIZE_EXPAND_FILL if vertical else Control.SIZE_FILL
	_caret.size_flags_vertical = Control.SIZE_FILL if vertical else Control.SIZE_EXPAND_FILL
	_caret.resized.connect(_caret.queue_redraw)
	_caret.draw.connect(_draw_caret)
	add_child(_caret)

	_body = PanelContainer.new()
	_body.name = "TooltipBody"
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_FILL if vertical else Control.SIZE_EXPAND_FILL
	_body.add_theme_stylebox_override("panel", _panel_style())
	add_child(_body)

	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, PADDING.x)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PADDING.y)
	_body.add_child(margin)

	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_label.horizontal_alignment = _text_alignment()
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", UIColors.TEXT_STRONG)
	margin.add_child(_label)
	_fit_to_text("")
	if is_instance_valid(BV) and BV.UI != null:
		BV.UI.theming.theme_changed.connect(func(_theme: Theme) -> void: _fit_to_text(_label.text))


## [param max_lines] below zero keeps the shared cap of two lines, and zero shows every line.
## [param about] is the control in view when [param anchor_control] is only a stand-in for a place in it.
func show_tooltip(text: String, anchor_control: Control, max_lines: int = -1, wrap_width: float = -1.0, about: Control = null) -> void:
	if text.is_empty():
		hide_tooltip()
		return
	if anchor_control == null or not is_instance_valid(anchor_control):
		push_warning("StyledTooltip: Anchor control is null or invalid")
		hide_tooltip()
		return
	_current_anchor = anchor_control
	_about = about if about != null else anchor_control
	if not _is_still_about_something():
		hide_tooltip()
		return
	_shown += 1
	var call_number := _shown
	_wrap_width = wrap_width if wrap_width > 0.0 else _default_wrap_width()
	_line_limit = MAX_VISIBLE_TEXT_LINES if max_lines < 0 else (max_lines if max_lines > 0 else -1)
	_fit_to_text(text)
	# Visible but see-through while it is laid out: a hidden control has no size yet.
	show()
	await get_tree().process_frame
	await get_tree().process_frame
	if call_number != _shown:
		return
	reset_size()
	update_position()
	_fade(UIColors.MODULATE_NONE)
	update_position.call_deferred()


func hide_tooltip() -> void:
	_shown += 1
	_fade(UIColors.MODULATE_HIDDEN)
	_tween.tween_callback(hide)
	_tween.tween_callback(func() -> void: tooltip_hidden.emit())
	_current_anchor = null
	_about = null


## What a tooltip is about can go without the pointer leaving it: a closed tab, a menu that shut, a row that was rebuilt.
func _process(_delta: float) -> void:
	if visible and _current_anchor != null and not _is_still_about_something():
		hide_tooltip()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT and visible and _current_anchor != null:
		hide_tooltip()


func _is_still_about_something() -> bool:
	if not is_instance_valid(_about) or _about.is_queued_for_deletion() or not _about.is_visible_in_tree():
		return false
	if CustomTopBarTooltipManager._find_ancestor_popup(_about) != null:
		return true # a window of its own, with its own pointer
	return CustomTopBarTooltipManager.anchor_control_global_rect_window(_about).grow(2.0).has_point(get_global_mouse_position())


func update_position() -> void:
	if not is_instance_valid(_current_anchor) or not _current_anchor.is_inside_tree():
		return
	var own_size: Vector2 = size if size.x >= 1.0 and size.y >= 1.0 else get_combined_minimum_size()
	var top_left: Vector2 = _place_beside(CustomTopBarTooltipManager.anchor_control_global_rect_window(_current_anchor), own_size, get_tree().root.get_visible_rect())
	var parent := get_parent() as Control # may be drawn at another scale
	if parent != null:
		position = parent.get_global_transform().affine_inverse() * top_left
	else:
		global_position = top_left


## [param at] moved so that [param length] fits between the edges of the screen, or starts at its beginning.
static func _kept_inside(at: float, length: float, from: float, screen_length: float) -> float:
	return maxf(minf(at, from + screen_length - length - SCREEN_MARGIN), from + SCREEN_MARGIN)


func _ui_scale() -> float:
	return BV.UI.theming.loaded_theme_scale.x if is_instance_valid(BV) and BV.UI != null else 1.0


func _fade(to: Color) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate", to, FADE_DURATION)


## Makes the panel as wide and high as the text, up to the widest line and the most lines it may have.
func _fit_to_text(text: String) -> void:
	_caret.custom_minimum_size = _caret_size() * _ui_scale()
	_caret.queue_redraw()
	if is_instance_valid(BV) and BV.UI != null and BV.UI.theming.loaded_theme != null:
		_label.theme = BV.UI.theming.loaded_theme
	_label.theme_type_variation = TOOLTIP_THEME_TYPE
	_label.max_lines_visible = _line_limit
	_label.clip_text = _line_limit > 0
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if _line_limit > 0 else TextServer.OVERRUN_NO_TRIMMING
	var font: Font = _label.get_theme_font("font")
	var font_size: int = _label.get_theme_font_size("font_size")
	var widest: float = _wrap_width * _ui_scale()
	var block: Vector2 = font.get_multiline_string_size(text if not text.is_empty() else " ", _text_alignment(), widest, font_size, _line_limit)
	_label.add_theme_constant_override("line_spacing", maxi(2, roundi(font_size * 0.18)))
	_label.custom_minimum_size = Vector2(
		clampf(block.x + 4.0 * _ui_scale(), _least_width() * _ui_scale(), widest),
		maxf(block.y + 2.0 * _ui_scale(), maxf(font_size + 2, ceilf(font_size * 1.28))))
	_label.text = text


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = BODY_BG_COLOR
	style.set_border_width_all(1)
	style.border_color = BODY_EDGE_COLOR
	style.set_corner_radius_all(8)
	_round_corners(style)
	style.shadow_color = UIColors.SHADOW
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 4)
	return style
