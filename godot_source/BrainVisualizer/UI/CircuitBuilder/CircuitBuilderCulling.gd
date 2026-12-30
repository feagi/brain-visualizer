extends RefCounted
class_name CircuitBuilderCulling
## Draws only what can be seen in a [CircuitBuilder]. Only drawing is switched, in the rendering server: every box and line
## keeps its place, its size and its input, so nothing else has to know.

## Below this zoom the rows of a box and the numbers on lines are too small to read.
const READABLE_ZOOM: float = 0.35
## Lines are wider than the curve through their middle.
const LINE_MARGIN_PX: float = 20.0

var drawn_count: int = 0 ## Boxes and lines drawn since the last change

var _graph: CircuitBuilder
var _dirty: bool = true
var _seen_as: Array = []
var _hidden: Dictionary[RID, bool] = {} ## What this has switched off


func _init(graph: CircuitBuilder) -> void:
	_graph = graph


func request() -> void:
	_dirty = true


## Godot switches every item back on when the builder is shown again.
func forget() -> void:
	_hidden.clear()
	_dirty = true


func update() -> void:
	var seen_as: Array = [_graph.scroll_offset, _graph.zoom, _graph.size]
	if not _dirty and seen_as == _seen_as:
		return
	_dirty = false
	_seen_as = seen_as
	var pane := Rect2(Vector2.ZERO, _graph.size)
	var shown := Rect2(_graph.scroll_offset / _graph.zoom, _graph.size / _graph.zoom).grow(LINE_MARGIN_PX)
	var readable: bool = _graph.zoom >= READABLE_ZOOM
	var still_hidden: Dictionary[RID, bool] = {}
	var piles: Dictionary[Vector2, Array] = {}
	drawn_count = 0
	for line: CBLine in _graph.lines.get_children():
		var seen: bool = shown.intersects(line.curve_rect())
		drawn_count += int(seen)
		_draw(line, seen, still_hidden)
		if seen and line is CBLineInterTerminal:
			_draw((line as CBLineInterTerminal).number, readable, still_hidden)
	for child in _graph.get_children():
		var box := child as GraphElement
		if box == null or box == _graph._line_layer:
			continue
		if not pane.intersects(Rect2(box.position, box.size * _graph.zoom)):
			_draw(box, false, still_hidden)
		elif box is GraphNode:
			if not piles.has(box.position_offset):
				piles[box.position_offset] = []
			piles[box.position_offset].append(box)
		else:
			drawn_count += 1
			_draw(box, true, still_hidden)
	for pile: Array in piles.values():
		_draw_pile(pile, readable, still_hidden)
	_hidden = still_hidden


## Boxes that share a corner: one that is no larger than a box above it is covered completely. [param pile] is back to front.
func _draw_pile(pile: Array, readable: bool, still_hidden: Dictionary[RID, bool]) -> void:
	var above: Array[Vector2] = []
	for index in range(pile.size() - 1, -1, -1):
		var box: GraphNode = pile[index]
		var covered: bool = not box.selected and above.any(func(size: Vector2) -> bool: return size.x >= box.size.x and size.y >= box.size.y)
		_draw(box, not covered, still_hidden)
		if covered:
			continue
		drawn_count += 1
		above.append(box.size)
		for row in box.get_children():
			if row is CBNodeTerminal:
				_draw(row, readable, still_hidden)


func _draw(item: CanvasItem, on: bool, still_hidden: Dictionary[RID, bool]) -> void:
	if item == null:
		return
	var rid: RID = item.get_canvas_item()
	if not on:
		still_hidden[rid] = true
		RenderingServer.canvas_item_set_visible(rid, false)
	elif _hidden.has(rid):
		RenderingServer.canvas_item_set_visible(rid, item.visible)
