extends SplitContainer
class_name TempSplit

enum STATES {
	CB_FULL,
	CB_CLOSED,
	CB_HORIZONTAL,
	CB_VERTICAL
}

var _current_state: STATES = STATES.CB_CLOSED

## Get the current split view state
var current_state: STATES:
	get: return _current_state

## Upper bound on how many icon tabs we size for when opening side-by-side split (see UITabContainer tab metrics).
const _ESTIMATE_MAX_VISIBLE_TABS: int = 10

## Share of the first pane. Dragging the divider changes it, and it stays when the panels around the split come and go.
var _share: float = 0.45
var _share_vertical: float = 0.5

func _ready() -> void:
	dragged.connect(_on_dragged)
	# Initial value; CB_HORIZONTAL/CB_VERTICAL apply layout-aware offsets in set_view().
	split_offset = int(BV.UI.theming.screen_size.x * 0.75)


## Minimum width for the UIView (second child) so TabBar icon tabs stay visible in side-by-side split.
## Kept in sync with UITabContainer TAB_*_BASE_PX constants.
func _min_secondary_width_for_tab_bar() -> int:
	var scale: float = BV.UI.theming.loaded_theme_scale.x if BV.UI != null else 1.0
	var per_tab: float = (
		float(
			UITabContainer.TAB_ICON_MAX_WIDTH_BASE_PX
			+ UITabContainer.TAB_H_SEPARATION_BASE_PX
			+ UITabContainer.TAB_LEFT_PADDING_BASE_PX
		) + 8.0
	) * scale
	return int(round(per_tab * float(_ESTIMATE_MAX_VISIBLE_TABS) + 40.0))


## Side-by-side split: cap first-child width so the main UIView keeps enough width for the tab icon row.
func _apply_horizontal_split_offset() -> void:
	var w: int = int(size.x)
	if w <= 0:
		w = int(BV.UI.theming.screen_size.x) if BV.UI != null else 1280
	var sep: int = 20
	if theme != null:
		sep = int(get_theme_constant("separation", "SplitContainer"))
	var min_right: int = mini(_min_secondary_width_for_tab_bar(), w / 2) # with large text the tabs would take everything
	var max_first: int = maxi(0, w - sep - min_right)
	var desired: int = int(round(float(w) * _share))
	split_offset = clampi(desired, 0, max_first)


const LEAST_VIEW: float = 200.0 ## unscaled


## Side by side needs room for two. Without it the panes stand above each other until there is room again.
func _apply_side_by_side() -> void:
	var needed: float = (get_child(1) as Control).get_combined_minimum_size().x + LEAST_VIEW * (BV.UI.theming.loaded_theme_scale.x if BV.UI != null else 1.0)
	vertical = size.x > 0.0 and size.x < needed
	if vertical:
		split_offset = maxi(1, int(round(size.y * _share_vertical)))
	else:
		_apply_horizontal_split_offset()


func _apply_vertical_split_offset() -> void:
	call_deferred("_deferred_apply_vertical_split_offset")


func _deferred_apply_vertical_split_offset() -> void:
	var h: int = int(size.y)
	if h <= 0:
		h = int(maxf(1.0, BV.UI.workspace.area.size.y)) if BV.UI != null else 600
	split_offset = maxi(1, int(round(float(h) * _share_vertical)))


func set_view(state: STATES) -> void:
	_current_state = state
	# Circuit Builder was asked for, or there is no 3D tab to show instead.
	var view: UIView = BV.UI.root_UI_view if BV.UI != null else null
	if view != null and state != STATES.CB_CLOSED and (state == STATES.CB_FULL or not view.has_3d_tabs()):
		view.show_2d_pane(true)
		view.fill_empty_2d_pane()
	match state:
		STATES.CB_CLOSED:
			# Hide only. Children, including split tabs, stay so the next open restores them.
			visible = false
		STATES.CB_FULL:
			visible = true
			dragger_visibility =SplitContainer.DRAGGER_HIDDEN_COLLAPSED
			#split_offset = 0
			collapsed = true
		STATES.CB_HORIZONTAL:
			visible = true
			dragger_visibility =SplitContainer.DRAGGER_VISIBLE
			if is_dragged_shut(): # asking for two views means both
				_share = 0.45
				_share_vertical = 0.5
			_apply_side_by_side()
			collapsed = false
		STATES.CB_VERTICAL:
			visible = true
			dragger_visibility =SplitContainer.DRAGGER_VISIBLE
			if is_dragged_shut():
				_share_vertical = 0.5
			vertical = true
			_apply_vertical_split_offset()
			collapsed = false

## Whether the divider leaves next to nothing of one of the two views.
func is_dragged_shut() -> bool:
	if _current_state not in [STATES.CB_HORIZONTAL, STATES.CB_VERTICAL]:
		return false
	var stacked: bool = _current_state == STATES.CB_VERTICAL or vertical
	var whole: float = size.y if stacked else size.x
	var share: float = _share_vertical if stacked else _share
	return minf(share, 1.0 - share) * whole < LEAST_VIEW * 0.5


func is_stacked() -> bool:
	return _current_state == STATES.CB_VERTICAL or (_current_state == STATES.CB_HORIZONTAL and vertical)


## Side by side, the second view gets [param width], as far as both stay usable.
func widen_second(width: float) -> void:
	if _current_state != STATES.CB_HORIZONTAL:
		return
	var least: float = LEAST_VIEW * BV.UI.theming.loaded_theme_scale.x
	_share = clampf(size.x - width, minf(least, size.x * 0.5), size.x) / maxf(size.x, 1.0)
	_apply_side_by_side()


## Close the split view and return to single screen.
func close_split_view() -> void:
	set_view(STATES.CB_CLOSED)

func _on_dragged(offset: int) -> void:
	if vertical:
		_share_vertical = clampf(float(offset) / maxf(size.y, 1.0), 0.0, 1.0)
	else:
		_share = clampf(float(offset) / maxf(size.x, 1.0), 0.0, 1.0)


## The part of [param area] that stays free for the main view.
func free_part(area: Rect2) -> Rect2:
	if not visible or collapsed or _current_state in [STATES.CB_CLOSED, STATES.CB_FULL]:
		return area
	var first: Rect2 = (get_child(0) as Control).get_global_rect().intersection(area)
	return first if first.size.x > 1.0 and first.size.y > 1.0 else area


## Takes the place between the panels.
func fit(area: Rect2) -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = area.position
	size = area.size
	match(_current_state):
		STATES.CB_HORIZONTAL:
			_apply_side_by_side()
		STATES.CB_VERTICAL:
			split_offset = maxi(1, int(round(size.y * _share_vertical)))
