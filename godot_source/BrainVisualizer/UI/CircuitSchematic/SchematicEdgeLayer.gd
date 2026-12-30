extends GraphElement
class_name SchematicEdgeLayer
## Draws every merged schematic line in one _draw(), one draw_multiline per colour.
## Covers the whole canvas and ignores input. The schematic keeps it above open region frames and
## below everything else, so lines show inside frames but never over boxes.

const SEGMENTS_PER_CURVE: int = 16
## The wave is in canvas units, so it scales with the boxes. Dashes are screen pixels
## ([method MappingLineStyle.dash_canvas_lengths]) so the gaps stay visible when zoomed out.
const WAVE_AMPLITUDE_CANVAS: float = 6.0
const WAVE_LENGTH_CANVAS: float = 32.0
const LABEL_MIN_SCREEN_LENGTH_PX: float = 90.0
const LABEL_FONT_SIZE_PX: float = 13.0
const HEAD := Vector2(11.0, 5.0) ## Arrow head, in canvas units. Lines always come in from the left
const MIXED_COLOR: Color = UIColors.WIRE_MIXED
## Alpha of a line (and its count label) that is not related to the hovered area.
const DIM_ALPHA: float = 0.2

var _batches: Array[PackedVector2Array] = [] ## lit lines: index kind * 2 + dashed, segment pairs
var _dim_batches: Array[PackedVector2Array] = [] ## the same for lines drawn dim
var _colors: Array[Color] = []
var _line_points: Array[PackedVector2Array] = [] ## per line: its segment pairs, kept so highlighting never re-bezier
var _dash_curves: Array[PackedVector2Array] = [] ## undashed curve for dashed lines; empty for solid
var _line_ends: PackedVector2Array = PackedVector2Array()
var _line_slots: Array[int] = []
var _line_labels: Array = [] ## per line: [position, text, length], or null
var _lit_lines: Variant = null ## null = every line lit, else a PackedByteArray with one 0/1 per line
var _blink_lines: PackedByteArray = PackedByteArray()
var _blink_dim: bool = false
var _last_zoom: float = -1.0
var _has_dashes: bool = false
var _drawn_phase: float = -1.0


func _init() -> void:
	name = "SchematicLines"
	selectable = false
	draggable = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colors = [CBLineInterTerminal.LINE_COLOR_PSPP, CBLineInterTerminal.LINE_COLOR_PSPN, CBLineInterTerminal.LINE_COLOR_EPISODIC, MIXED_COLOR]


## [param lines] from [method SchematicModel.group_lines]. Resets any highlight.
func set_lines(model: SchematicModel, lines: Array) -> void:
	position_offset = model.canvas_rect.position
	custom_minimum_size = model.canvas_rect.size
	size = model.canvas_rect.size
	_line_points.clear()
	_dash_curves.clear()
	_line_slots.clear()
	_line_ends.clear()
	_line_labels.clear()
	_lit_lines = null
	_blink_lines = PackedByteArray()
	_blink_dim = false
	_has_dashes = false
	var phase: float = _dash_phase_now()
	_drawn_phase = phase
	for line in lines:
		var from_rect: Rect2 = model.global_rect(line[0])
		var to_rect: Rect2 = model.global_rect(line[1])
		var start: Vector2 = Vector2(from_rect.end.x, from_rect.get_center().y) - position_offset
		var finish: Vector2 = Vector2(to_rect.position.x, to_rect.get_center().y) - position_offset
		var associative: bool = bool(line[5])
		var dashed: bool = bool(line[4]) or associative
		var segments: int = SEGMENTS_PER_CURVE
		var points: PackedVector2Array = _bezier(start, finish, segments)
		var label_at: Vector2 = points[segments / 2]
		if associative:
			points = MappingLineStyle.wave_points(points, WAVE_AMPLITUDE_CANVAS, WAVE_LENGTH_CANVAS)
		var pairs: PackedVector2Array = PackedVector2Array()
		if dashed:
			_has_dashes = true
			_dash_curves.append(points)
			var lengths: Vector2 = MappingLineStyle.dash_canvas_lengths(_zoom())
			pairs = MappingLineStyle.dash_segments(points, lengths.x, lengths.y, phase)
		else:
			_dash_curves.append(PackedVector2Array())
			for i in segments:
				pairs.append(points[i])
				pairs.append(points[i + 1])
		_line_ends.append(finish)
		_line_points.append(_with_head(pairs, finish))
		_line_slots.append(int(line[3]) * 2 + (1 if dashed else 0))
		_line_labels.append([label_at, str(line[2]), start.distance_to(finish)] if int(line[2]) > 1 else null)
	_rebuild_batches()


## Dims every line whose entry in [param lit_lines] is 0; null lights them all. [param lit_lines] has
## one 0/1 per line passed to [method set_lines], in the same order. Only regroups and redraws.
func set_highlight(lit_lines: Variant) -> void:
	_lit_lines = lit_lines
	_rebuild_batches()


func _is_lit(line: int) -> bool:
	return _lit_lines == null or (_lit_lines as PackedByteArray)[line] == 1


## Highlight and the creation blink. A blinking line is dim on the off half-second.
func _line_is_bright(line: int) -> bool:
	if _blink_dim and line < _blink_lines.size() and _blink_lines[line] == 1:
		return false
	return _is_lit(line)


## [param lines] has one 0/1 per line. [param dimmed] is the off half of the 1 Hz blink.
func set_blink(lines: PackedByteArray, dimmed: bool) -> void:
	_blink_lines = lines
	_blink_dim = dimmed
	_rebuild_batches()


func _rebuild_batches() -> void:
	_batches.clear()
	_dim_batches.clear()
	for c in _colors:
		for slot in 2: # solid, dashed
			_batches.append(PackedVector2Array())
			_dim_batches.append(PackedVector2Array())
	for line in _line_points.size():
		var target: Array[PackedVector2Array] = _batches if _line_is_bright(line) else _dim_batches
		var slot: int = _line_slots[line]
		var batch: PackedVector2Array = target[slot]
		batch.append_array(_line_points[line])
		target[slot] = batch
	queue_redraw()


func _process(_delta: float) -> void:
	# GraphEdit forces every GraphElement to receive the mouse. This layer covers the whole
	# canvas, so that would sit on the boxes and they would never see a hover.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var host := get_parent() as CircuitSchematic
	if host != null:
		host.keep_boxes_above_lines()
		host.tick_creation_blink()
	var zoom: float = _zoom()
	var zoom_changed: bool = not is_equal_approx(zoom, _last_zoom)
	if zoom_changed:
		_last_zoom = zoom
	# Width stays constant on screen, so a zoom change needs a redraw even with no dashes.
	if not _has_dashes:
		if zoom_changed:
			queue_redraw()
		return
	if not is_visible_in_tree():
		return
	var phase: float = _dash_phase_now()
	# Zoom changes the canvas length of a screen-sized dash, so rebuild even when the phase is held.
	if not zoom_changed and is_equal_approx(phase, _drawn_phase):
		return
	_drawn_phase = phase
	_apply_dash_phase(phase)


## Export and reduced motion hold the pattern at the phase [method set_lines] already drew.
func _dash_motion_on() -> bool:
	var host := get_parent() as CircuitSchematic
	if host != null and host.export_mode:
		return false
	return MappingLineStyle.dash_motion_enabled()


func _zoom() -> float:
	var graph: GraphEdit = get_parent() as GraphEdit
	return graph.zoom if graph != null else 1.0


func _dash_phase_now() -> float:
	if not _dash_motion_on():
		return 0.0
	return MappingLineStyle.dash_phase()


## Slides only the dashed batches. Solid batches stay as [method set_lines] built them.
func _apply_dash_phase(phase: float) -> void:
	for i in _dash_curves.size():
		if _dash_curves[i].is_empty():
			continue
		var lengths: Vector2 = MappingLineStyle.dash_canvas_lengths(_zoom())
		_line_points[i] = _with_head(MappingLineStyle.dash_segments(_dash_curves[i], lengths.x, lengths.y, phase), _line_ends[i])
	for slot in range(1, _batches.size(), 2):
		_batches[slot] = PackedVector2Array()
		_dim_batches[slot] = PackedVector2Array()
	for line in _line_points.size():
		if _line_slots[line] % 2 == 0:
			continue
		var target: Array[PackedVector2Array] = _batches if _line_is_bright(line) else _dim_batches
		var slot: int = _line_slots[line]
		var batch: PackedVector2Array = target[slot]
		batch.append_array(_line_points[line])
		target[slot] = batch
	queue_redraw()


func _draw() -> void:
	var graph: GraphEdit = get_parent() as GraphEdit
	var zoom: float = maxf(graph.zoom if graph != null else 1.0, 0.0001)
	# Dim under lit, solid under dashed, so the thicker plastic dashes sit on top.
	for dim: bool in [true, false]:
		var batches: Array[PackedVector2Array] = _dim_batches if dim else _batches
		for dashed in 2:
			var width: float = (MappingLineStyle.DASHED_WIDTH_PX if dashed == 1 else MappingLineStyle.SOLID_WIDTH_PX) / zoom
			for i in range(dashed, batches.size(), 2):
				if batches[i].is_empty():
					continue
				var color: Color = _colors[i / 2]
				if dim:
					color.a = DIM_ALPHA
				draw_multiline(batches[i], color, width)
	var font: Font = get_theme_default_font()
	var font_size: int = maxi(1, int(LABEL_FONT_SIZE_PX / zoom))
	for line in _line_labels.size():
		var label: Variant = _line_labels[line]
		if label == null or label[2] * zoom < LABEL_MIN_SCREEN_LENGTH_PX:
			continue
		var alpha: float = 1.0 if _line_is_bright(line) else DIM_ALPHA
		draw_string_outline(font, label[0], label[1], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, maxi(1, int(4.0 / zoom)), Color(UIColors.TEXT_OUTLINE, 0.85 * alpha))
		draw_string(font, label[0], label[1], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(UIColors.TEXT_STRONG, alpha))


static func _with_head(pairs: PackedVector2Array, finish: Vector2) -> PackedVector2Array:
	for side: float in [-1.0, 1.0]:
		pairs.append(finish)
		pairs.append(finish + Vector2(-HEAD.x, HEAD.y * side))
	return pairs


func _bezier(start: Vector2, finish: Vector2, segments: int = SEGMENTS_PER_CURVE) -> PackedVector2Array:
	var reach: float = maxf(80.0, absf(finish.x - start.x) * 0.5)
	var control_out: Vector2 = start + Vector2(reach, 0)
	var control_in: Vector2 = finish - Vector2(reach, 0)
	var points: PackedVector2Array = []
	for i in segments + 1:
		points.append(start.bezier_interpolate(control_out, control_in, finish, float(i) / segments))
	return points
