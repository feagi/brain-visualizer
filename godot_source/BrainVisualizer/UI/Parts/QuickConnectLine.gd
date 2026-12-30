extends Control
class_name QuickConnectLine
## The line from an area to the pointer while a connection is made. It lies on the screen, over every view and under the
## windows, so it is as thick far away as nearby, ends at the pointer, and goes from one view into another in one piece.

const WIDTH: float = 2.5
const ARROW: float = 13.0
const BEND: float = 0.2 ## how far it rises, as a part of its length
const MOST_BEND: float = 80.0
const GAP: float = 5.0 ## between the arrow and the area
const POINTS: int = 32
const COLOR: Color = Color(0.86, 0.86, 0.86) ## as finished connections
const EDGE: Color = Color(0.0, 0.0, 0.0, 0.45)
const LOOSE: float = 0.6 ## how strong the line is while it ends on nothing

var _scene: UI_BrainMonitor_3DScene = null
var _start: Dictionary = {} ## See [method _seen_source]


func _ready() -> void:
	name = "QuickConnectLine"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_priority = 900 # after the cameras have moved
	set_process(false)


func follow(scene: UI_BrainMonitor_3DScene) -> void:
	_scene = scene
	set_process(true)


func _process(_delta: float) -> void:
	if not is_instance_valid(_scene) or not _scene.quick_connect.active or _scene.quick_connect.source() == null:
		_scene = null
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(_scene) or _scene.quick_connect.source() == null: # it can end between two frames
		return
	var boxes := _boxes_under_pointer()
	if boxes != null and _draw_between_boxes(boxes):
		return
	_start = _seen_source()
	if _start.is_empty(): # the area is only in a tab that is not in front
		return
	for area: AbstractCorticalArea in _scene.quick_connect.held:
		for scene: UI_BrainMonitor_3DScene in [_start["scene"]] + BV.UI.views.get_all_visible_brain_monitors():
			var drawn: UI_BrainMonitor_CorticalArea = scene.get_cortical_area_visualization(area.cortical_ID) if is_instance_valid(area) else null
			if drawn != null:
				_connect_to(scene, drawn)
				break
	if _scene.quick_connect.follows_pointer:
		var under: UI_BrainMonitor_3DScene = _scene_under_pointer()
		if under != null and is_instance_valid(under.quick_connect.pointed_at):
			_connect_to(under, under.quick_connect.pointed_at)
		else:
			_draw_line(arc(_on_screen(_start["scene"], _start["area"]).get_center(), get_global_mouse_position()), LOOSE)


## {"scene", "area"}: the source in a view that can be seen. Empty when it is in none.
func _seen_source() -> Dictionary:
	var source: AbstractCorticalArea = _scene.quick_connect.source().cortical_area
	for scene: UI_BrainMonitor_3DScene in [_scene] + BV.UI.views.get_all_visible_brain_monitors():
		if is_instance_valid(scene) and scene.is_visible_in_tree():
			var drawn: UI_BrainMonitor_CorticalArea = scene.get_cortical_area_visualization(source.cortical_ID)
			if drawn != null:
				return {"scene": scene, "area": drawn}
	return {}


## In the Circuit Builder the line goes from box to box. False when the source has none in view there.
func _draw_between_boxes(boxes: CircuitBuilder) -> bool:
	var source: AbstractCorticalArea = _scene.quick_connect.source().cortical_area
	var from: Rect2 = boxes.box_on_screen(source)
	if not from.has_area():
		return false
	var ends: Array[AbstractCorticalArea] = _scene.quick_connect.held.duplicate()
	if _scene.quick_connect.follows_pointer:
		var under: AbstractCorticalArea = boxes.area_under_pointer()
		if under != null:
			ends.append(under)
		else:
			_draw_line(wire(out_of(from), get_global_mouse_position()), LOOSE)
	for area: AbstractCorticalArea in ends:
		var onto: Rect2 = boxes.box_on_screen(area)
		if area == source:
			_draw_line(loop(from.grow(GAP)), 1.0)
		elif onto.has_area():
			_draw_line(wire(out_of(from), Vector2(onto.position.x, onto.get_center().y)), 1.0)
	return true


func _boxes_under_pointer() -> CircuitBuilder:
	for builder: CircuitBuilder in get_tree().get_nodes_in_group(CircuitBuilder.GROUP):
		if builder.is_visible_in_tree() and builder.get_global_rect().has_point(get_global_mouse_position()):
			return builder
	return null


func _connect_to(scene: UI_BrainMonitor_3DScene, area: UI_BrainMonitor_CorticalArea) -> void:
	var from: Rect2 = _on_screen(_start["scene"], _start["area"])
	if area.cortical_area == _scene.quick_connect.source().cortical_area:
		_draw_line(loop(from.grow(GAP)), 1.0)
		return
	var onto: Rect2 = _on_screen(scene, area).grow(GAP)
	_draw_line(up_to(arc(from.get_center(), onto.get_center()), onto), 1.0)


func _draw_line(points: PackedVector2Array, strength: float) -> void:
	if points.size() < 2 or points[0].distance_to(points[-1]) < 2.0:
		return
	var by: float = BV.UI.theming.loaded_theme_scale.x
	var tip: Vector2 = points[-1]
	var shaft: PackedVector2Array = points
	while shaft.size() > 2 and shaft[-1].distance_to(tip) < ARROW * by * 0.8: # the arrow points the way its own length goes
		shaft.remove_at(shaft.size() - 1)
	var along: Vector2 = (tip - shaft[-1]).normalized()
	var back: Vector2 = tip - along * ARROW * by
	shaft.append(back)
	var side: Vector2 = along.orthogonal() * ARROW * by * 0.42
	var color := Color(COLOR, strength)
	var edge := Color(EDGE, EDGE.a * strength)
	draw_polyline(shaft, edge, (WIDTH + 2.0) * by, true)
	draw_polyline(shaft, color, WIDTH * by, true)
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), color)
	draw_polyline(PackedVector2Array([back + side, tip, back - side, back + side]), edge, 1.0, true)
	draw_circle(points[0], WIDTH * 1.4 * by, color, true, -1.0, true)


static func arc(from: Vector2, to: Vector2) -> PackedVector2Array:
	var top: Vector2 = (from + to) * 0.5 - Vector2(0.0, minf(from.distance_to(to) * BEND, MOST_BEND) * 2.0)
	return _curve(from, top, top, to)


## Where the wires of a box in the Circuit Builder leave it.
static func out_of(box: Rect2) -> Vector2:
	return Vector2(box.end.x, box.get_center().y)


## Leaves to the right and comes in from the left, as wires in the Circuit Builder do.
static func wire(from: Vector2, to: Vector2) -> PackedVector2Array:
	var reach := Vector2(clampf(absf(to.x - from.x) * 0.5, 24.0, 120.0), 0.0)
	return _curve(from, from + reach, to - reach, to)


## Out of the top of [param area] and back into its side, for an area that is connected to itself.
static func loop(area: Rect2) -> PackedVector2Array:
	var reach: float = clampf(maxf(area.size.x, area.size.y), 36.0, 120.0)
	var from := Vector2(area.get_center().x, area.position.y)
	var to := Vector2(area.end.x, area.get_center().y)
	return _curve(from, from - Vector2(0.0, reach), to + Vector2(reach, 0.0), to)


## The part of [param points] before it enters [param area].
static func up_to(points: PackedVector2Array, area: Rect2) -> PackedVector2Array:
	for i in range(points.size() - 1, 0, -1):
		if not area.has_point(points[i - 1]):
			var outside: Vector2 = points[i - 1]
			var inside: Vector2 = points[i]
			for _step in 8:
				var middle: Vector2 = (outside + inside) * 0.5
				if area.has_point(middle):
					inside = middle
				else:
					outside = middle
			var out: PackedVector2Array = points.slice(0, i)
			out.append(outside)
			return out
	return points # it starts in there already


static func _curve(from: Vector2, a: Vector2, b: Vector2, to: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in POINTS + 1:
		out.append(from.bezier_interpolate(from.lerp(a, 0.667) if a == b else a, to.lerp(b, 0.667) if a == b else b, to, float(i) / POINTS))
	return out


func _scene_under_pointer() -> UI_BrainMonitor_3DScene:
	for scene: UI_BrainMonitor_3DScene in BV.UI.views.get_all_visible_brain_monitors() + [_scene]:
		if is_instance_valid(scene) and scene.scene_pointer.is_pointer_over_view():
			return scene
	return null


## Where [param area] is on the screen, kept inside its view.
func _on_screen(scene: UI_BrainMonitor_3DScene, area: UI_BrainMonitor_CorticalArea) -> Rect2:
	var camera: Camera3D = scene._pancake_cam
	var view: Rect2 = scene.get_global_rect()
	var pixels := Vector2((scene.get_node("SubViewport") as SubViewport).size).max(Vector2.ONE)
	var box: AABB = area.drawn_world_aabb()
	if camera.is_position_behind(box.get_center()):
		return Rect2(view.position + Vector2(view.size.x * 0.5, view.size.y), Vector2.ZERO)
	var out := Rect2(camera.unproject_position(box.get_center()), Vector2.ZERO)
	for corner in 8:
		if not camera.is_position_behind(box.get_endpoint(corner)):
			out = out.expand(camera.unproject_position(box.get_endpoint(corner)))
	out = Rect2(view.position + out.position / pixels * view.size, out.size / pixels * view.size)
	var center: Vector2 = out.get_center().clamp(view.position, view.end)
	return out.intersection(view) if out.intersects(view) else Rect2(center, Vector2.ZERO)
