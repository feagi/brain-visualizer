extends Control
class_name NeuronLayerGrid
## One layer of a cortical area as a flat grid of neurons. Click, Shift+click or drag to select, scroll to zoom.
## The strip below it makes it taller or shorter for every area; the width is that of the panel.
## Every neuron has a cell of its own. A layer too big for cells that can be read and clicked gets scroll bars.
## Knows cells only. [NeuronPicker] turns them into neuron coordinates.

signal picked(cells: Rect2i, add: bool) ## [param add] with Shift or Ctrl held
signal select_all_asked ## Ctrl/Cmd+A with the pointer over the grid, see [method SelectionActions.run]
signal hovered(cell: Vector2i) ## (-1, -1) when the pointer leaves

const NOWHERE := Vector2i(-1, -1)
const MAX_CELL: float = 40.0
## The layer fills the width of the panel, unless it gets taller than this share of the panel. The settings below it stay in view
const HEIGHT_SHARE: float = 0.55
const SMALLEST_MAX_HEIGHT: float = 260.0
const LARGEST_MAX_HEIGHT: float = 700.0
const WHOLE_FROM_CELL: float = 2.5 ## The whole layer is shown when its cells are at least this big: 128 across fit. Scroll zooms in
const SCROLL_CELL: float = 10.0 ## Else they are this big, and the layer scrolls
const LEAST_THICKNESS: float = 20.0
const LINES_FROM_CELL: float = 5.0 ## With smaller cells the lines would blur into grey, so there are none
const MAX_ZOOM_CELL: float = 40.0
const SCROLL_RESTS_MSEC: int = 400
const LEAST_HEIGHT: float = 80.0
const MOST_HEIGHT: float = 2000.0

static var _wanted_height: float = 0.0 ## Unscaled. 0 is automatic

var cells: Vector2i = Vector2i.ONE

var firing := NeuronGridFiring.new()

var _own_scroll_until: int = 0
var _panel: Control = null ## What the grid scrolls in

var _selected: ImageTexture
var _zoom: float = 1.0
var _offset: Vector2 = Vector2.ZERO # top left corner of the layer
var _hover: Vector2i = NOWHERE
var _drag_from: Vector2i = NOWHERE
var _panning: bool = false
var _bars: Array[ScrollBar] = [HScrollBar.new(), VScrollBar.new()]


const LARGEST_IMAGE: int = 8192


func _init() -> void:
	name = "Grid"
	clip_contents = true
	focus_mode = Control.FOCUS_NONE # Space fires the selected neurons
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(firing)
	for axis in 2:
		_bars[axis].name = ["ScrollX", "ScrollY"][axis]
		_bars[axis].focus_mode = Control.FOCUS_NONE
		_bars[axis].visible = false
		_bars[axis].value_changed.connect(func(value: float) -> void:
			_offset[axis] = -value
			queue_redraw())
		add_child(_bars[axis])
	resized.connect(_fit)
	mouse_exited.connect(func() -> void: _set_hover(NOWHERE))


func _enter_tree() -> void:
	var above := get_parent()
	while above != null and not above is ScrollContainer:
		above = above.get_parent()
	_panel = above as Control
	if _panel != null and not _panel.resized.is_connected(_fit):
		_panel.resized.connect(_fit)


func _exit_tree() -> void:
	if _panel != null and _panel.resized.is_connected(_fit):
		_panel.resized.disconnect(_fit)
	_panel = null


func show_layer(size_in_cells: Vector2i, selected: Array[Vector2i]) -> void:
	if size_in_cells != cells:
		cells = size_in_cells
		_zoom = 1.0
		_offset = Vector2(0.0, -INF) # starts at the lowest coordinates, which are at the bottom left
		_fit()
	var drawable: bool = maxi(cells.x, cells.y) <= LARGEST_IMAGE # beyond it no graphics card has a texture for the marks
	var image := Image.create_empty(cells.x if drawable else 1, cells.y if drawable else 1, false, Image.FORMAT_LA8)
	for cell in selected:
		if drawable and Rect2i(Vector2i.ZERO, cells).has_point(cell):
			image.set_pixelv(cell, UIColors.BUTTON_PRESSED)
	_selected = ImageTexture.create_from_image(image)
	queue_redraw()


static func wanted_height() -> float:
	return _wanted_height


## Another area starts at the height that suits it.
static func forget_height() -> void:
	_wanted_height = 0.0


## 0 goes back to a height that suits the layer.
func set_wanted_height(unscaled: float) -> void:
	_wanted_height = 0.0 if unscaled <= 0.0 else clampf(unscaled, LEAST_HEIGHT, MOST_HEIGHT)
	_fit()


func selected_texture() -> Texture2D:
	return _selected


func cell_size() -> float:
	return _fitted_cell() * _zoom


func cell_at(point: Vector2) -> Vector2i:
	var cell := Vector2i(((point - _offset) / cell_size()).floor())
	return cell if Rect2i(Vector2i.ZERO, cells).has_point(cell) else NOWHERE


func cell_center(cell: Vector2i) -> Vector2:
	return _offset + (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size()


func _ui_scale() -> float:
	return BV.UI.theming.loaded_theme_scale.x


## The cell with which the whole layer is in view.
func _whole_cell(height: float = _height()) -> float:
	return minf(MAX_CELL * _ui_scale(), minf(maxf(size.x, 1.0) / cells.x, height / cells.y))


func _height() -> float:
	if wanted_height() > 0.0:
		return wanted_height() * _ui_scale()
	var share := _panel.size.y * HEIGHT_SHARE if _panel != null else 0.0
	return clampf(share, SMALLEST_MAX_HEIGHT * _ui_scale(), LARGEST_MAX_HEIGHT * _ui_scale())


func _fitted_cell() -> float:
	return fitted_cell(_whole_cell(), _ui_scale(), mini(cells.x, cells.y))


## A layer only a few cells thick would be a hairline when shown whole.
static func fitted_cell(whole: float, ui_scale: float, thickness: int = 1000) -> float:
	var least := WHOLE_FROM_CELL if thickness * whole >= LEAST_THICKNESS * ui_scale else SCROLL_CELL
	return whole if whole >= least * ui_scale else SCROLL_CELL * ui_scale


func _fit() -> void:
	var height := _fitted_cell() * cells.y
	if _fitted_cell() * cells.x > size.x + 0.5:
		height += _bars[0].get_combined_minimum_size().y
	custom_minimum_size.y = _height() if wanted_height() > 0.0 else clampf(ceilf(height), 24.0 * _ui_scale(), _height())
	_place(_offset)
	queue_redraw()


## Keeps the layer over the control: centered while it fits, else without empty margins and with scroll bars.
func _place(offset: Vector2) -> void:
	var drawn := Vector2(cells) * cell_size()
	var room := _room()
	for axis in 2:
		if drawn[axis] <= room[axis] + 0.5:
			offset[axis] = floorf((room[axis] - drawn[axis]) / 2.0)
		else:
			offset[axis] = clampf(offset[axis], room[axis] - drawn[axis], 0.0)
		var bar := _bars[axis]
		bar.visible = drawn[axis] > room[axis] + 0.5
		bar.set_block_signals(true)
		bar.max_value = drawn[axis]
		bar.page = room[axis]
		bar.value = -offset[axis]
		bar.set_block_signals(false)
		bar.queue_redraw()
	_bars[0].position = Vector2(0.0, room.y)
	_bars[0].size = Vector2(room.x, size.y - room.y)
	_bars[1].position = Vector2(room.x, 0.0)
	_bars[1].size = Vector2(size.x - room.x, room.y)
	_offset = offset


## What the scroll bars leave of the control.
func _room() -> Vector2:
	var drawn := Vector2(cells) * cell_size()
	var room := size
	for i in 2: # the bar of one side can make the other side too small
		if drawn.x > room.x + 0.5:
			room.y = size.y - _bars[0].get_combined_minimum_size().y
		if drawn.y > room.y + 0.5:
			room.x = size.x - _bars[1].get_combined_minimum_size().x
	return room


## Scrolls to a cell that is out of view.
func reveal(cell: Vector2i) -> void:
	var room := _room()
	if not Rect2(Vector2.ZERO, room).has_point(cell_center(cell)):
		_place(_offset + room / 2.0 - cell_center(cell))
		queue_redraw()


func _set_hover(cell: Vector2i) -> void:
	if cell != _hover:
		_hover = cell
		hovered.emit(cell)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _panning:
			_place(_offset + event.relative)
			queue_redraw()
		_set_hover(cell_at(event.position))
		if _drag_from != NOWHERE:
			var inside: Vector2 = event.position.clamp(Vector2.ZERO, _room())
			if inside != event.position: # past the edge the layer comes along
				_place(_offset + inside - event.position)
				queue_redraw()
			_set_hover(_clamped_cell(inside))
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_drag_from = cell_at(event.position)
				elif _drag_from != NOWHERE:
					var area := _span(_drag_from, _clamped_cell(event.position.clamp(Vector2.ZERO, _room())))
					_drag_from = NOWHERE
					picked.emit(area, event.shift_pressed or event.ctrl_pressed)
				queue_redraw()
				accept_event()
			MOUSE_BUTTON_MIDDLE:
				_panning = event.pressed
				accept_event()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if not event.pressed or _scrolled(_zoom_at(event.position, pow(1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8, UI_BrainMonitor_PancakeCamera.notches(event)))):
					accept_event()
	elif event is InputEventPanGesture:
		if _scrolled(_zoom_at(event.position, pow(1.04, -event.delta.y * UI_BrainMonitor_PancakeCamera.scroll_speed()))):
			accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
		accept_event()


## True while a scroll belongs to the grid. One that zoomed the grid stays with it until the wheel rests, so that the
## panel does not run off under the pointer. A new scroll with the whole layer in view scrolls the panel.
func _scrolled(zoomed: bool) -> bool:
	var now := Time.get_ticks_msec()
	if zoomed or now < _own_scroll_until:
		_own_scroll_until = now + SCROLL_RESTS_MSEC
		return true
	return false


## Returns false when it is as far out or in as it goes.
func _zoom_at(point: Vector2, factor: float) -> bool:
	var before := cell_size()
	_zoom = clampf(_zoom * factor, minf(1.0, _whole_cell() / _fitted_cell()), maxf(1.0, MAX_ZOOM_CELL * _ui_scale() / _fitted_cell()))
	_place(point - (point - _offset) * (cell_size() / before))
	queue_redraw()
	return not is_equal_approx(before, cell_size())


func _clamped_cell(point: Vector2) -> Vector2i:
	return Vector2i(((point - _offset) / cell_size()).floor()).clamp(Vector2i.ZERO, cells - Vector2i.ONE)


static func _span(a: Vector2i, b: Vector2i) -> Rect2i:
	var from := a.min(b)
	return Rect2i(from, a.max(b) - from + Vector2i.ONE)


func _draw() -> void:
	var cell := cell_size()
	firing.follow(_room(), _offset, cell)
	var layer := Rect2(_offset, Vector2(cells) * cell)
	draw_rect(layer, UIColors.FIELD)
	if _selected != null:
		draw_texture_rect(_selected, layer, false)
	if cell >= LINES_FROM_CELL:
		for x in range(maxi(1, ceili(-_offset.x / cell)), mini(cells.x, floori((size.x - _offset.x) / cell) + 1)): # only what is in view: an area can be a million wide
			draw_line(Vector2(_offset.x + x * cell, layer.position.y), Vector2(_offset.x + x * cell, layer.end.y), UIColors.BORDER)
		for y in range(maxi(1, ceili(-_offset.y / cell)), mini(cells.y, floori((size.y - _offset.y) / cell) + 1)):
			draw_line(Vector2(layer.position.x, _offset.y + y * cell), Vector2(layer.end.x, _offset.y + y * cell), UIColors.BORDER)
	draw_rect(layer.grow(-1.0), UIColors.BORDER, false)
	if _hover != NOWHERE:
		var span := _span(_hover if _drag_from == NOWHERE else _drag_from, _hover)
		var box := Rect2(_offset + Vector2(span.position) * cell, Vector2(span.size) * cell)
		draw_rect(box, UIColors.SELECTED_WASH)
		draw_rect(box, UIColors.TEXT_STRONG, false)
