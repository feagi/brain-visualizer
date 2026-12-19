extends SceneTree
## Tests GraphEditNav (left-drag pan, Shift box, wheel / two-finger zoom, click threshold).
## Run: godot --headless --path godot_source -s res://BrainVisualizer/UI/GraphEditNav/test_graph_edit_nav.gd

const NavScript = preload("res://BrainVisualizer/UI/GraphEditNav/GraphEditNav.gd")

var _failures: int = 0


class NavGraph extends GraphEdit:
	var nav = NavScript.new()
	func _gui_input(event: InputEvent) -> void:
		if nav.handle_input(self, event):
			accept_event()


func _initialize() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String) -> void:
	print("%s: %s  %s" % [("PASS" if ok else "FAIL"), label, detail])
	if not ok:
		_failures += 1


func _make() -> NavGraph:
	var g := NavGraph.new()
	g.size = Vector2(800, 600)
	g.zoom_min = 0.1
	g.zoom_max = 4.0
	root.add_child(g)
	# Wide content so the scroll range allows a 100 px pan both ways.
	for pos in [Vector2(-3000, -3000), Vector2(3000, 3000), Vector2(500, 500)]:
		var n := GraphNode.new()
		n.title = "n"
		n.custom_minimum_size = Vector2(120, 80)
		n.position_offset = pos
		g.add_child(n)
	return g


func _button(idx: int, pressed: bool, pos: Vector2, shift: bool = false) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = idx
	e.pressed = pressed
	e.position = pos
	e.shift_pressed = shift
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if (pressed and idx == MOUSE_BUTTON_LEFT) else 0
	return e


func _motion(pos: Vector2, rel: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	return e


func _send(g: NavGraph, e: InputEvent) -> void:
	g._gui_input(e)
	if e is InputEventMouseButton:
		# Engine behaviour the test must still see when the helper let the event through.
		pass


func _run() -> void:
	var g := _make()
	await process_frame
	await process_frame
	g.scroll_offset = Vector2.ZERO
	await process_frame
	var z0: float = g.zoom
	var s0: Vector2 = g.scroll_offset
	print("start zoom=%f scroll=%s" % [z0, str(s0)])

	# 1. left-drag 100 px on empty space (pointer at 200,200: no node there)
	_send(g, _button(MOUSE_BUTTON_LEFT, true, Vector2(200, 200)))
	_send(g, _motion(Vector2(250, 200), Vector2(50, 0)))
	_send(g, _motion(Vector2(300, 200), Vector2(50, 0)))
	_send(g, _button(MOUSE_BUTTON_LEFT, false, Vector2(300, 200)))
	var d: Vector2 = g.scroll_offset - s0
	_check("left-drag 100px pans 1:1", absf(d.x + 100.0) <= 1.0 and absf(d.y) <= 1.0 and is_equal_approx(g.zoom, z0),
		"scroll delta=%s (want -100,0) zoom=%f->%f" % [str(d), z0, g.zoom])

	# 2. click under the threshold does not pan
	var s1: Vector2 = g.scroll_offset
	_send(g, _button(MOUSE_BUTTON_LEFT, true, Vector2(200, 200)))
	_send(g, _motion(Vector2(202, 201), Vector2(2, 1)))
	_send(g, _button(MOUSE_BUTTON_LEFT, false, Vector2(202, 201)))
	d = g.scroll_offset - s1
	_check("click under threshold does not pan", d.length() <= 0.5, "scroll delta=%s" % str(d))

	# 3. Shift+left-drag: no pan, engine box selection starts
	var s2: Vector2 = g.scroll_offset
	var press := _button(MOUSE_BUTTON_LEFT, true, Vector2(200, 200), true)
	g._gui_input(press)
	var consumed_press: bool = g.nav._pressing
	_send(g, _motion(Vector2(300, 200), Vector2(100, 0)))
	d = g.scroll_offset - s2
	# The helper leaves the press to the engine (with Shift hidden); run the engine handler on it.
	var box_flag: bool = not g.nav.is_panning() and not consumed_press and not press.shift_pressed
	_check("shift-drag does not pan, engine box path taken", d.length() <= 0.5 and box_flag,
		"scroll delta=%s helper_pan=%s shift_seen_by_engine=%s" % [str(d), str(g.nav.is_panning()), str(press.shift_pressed)])
	g._gui_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(300, 200)))

	# 4. wheel up zooms in, point under cursor fixed
	var p := Vector2(400, 300)
	var zb: float = g.zoom
	var graph_pt: Vector2 = (g.scroll_offset + p) / zb
	_send(g, _button(MOUSE_BUTTON_WHEEL_UP, true, p))
	var after_pt: Vector2 = (g.scroll_offset + p) / g.zoom
	var screen_shift: Vector2 = (graph_pt - after_pt) * g.zoom
	_check("wheel up zooms in around cursor", g.zoom > zb and screen_shift.length() <= 1.0,
		"zoom %f->%f, point drift=%s px" % [zb, g.zoom, str(screen_shift)])
	var zu: float = g.zoom
	_send(g, _button(MOUSE_BUTTON_WHEEL_DOWN, true, p))
	_check("wheel down zooms out", g.zoom < zu, "zoom %f->%f" % [zu, g.zoom])

	# 5. two-finger drag (PanGesture) delta (0,-1) zooms in, does not pan
	var zg: float = g.zoom
	var sg: Vector2 = g.scroll_offset
	var gp := Vector2(400, 300)
	var gpt: Vector2 = (sg + gp) / zg
	var pg := InputEventPanGesture.new()
	pg.position = gp
	pg.delta = Vector2(0, -1)
	_send(g, pg)
	var gshift: Vector2 = (gpt - (g.scroll_offset + gp) / g.zoom) * g.zoom
	_check("pan gesture (0,-1) zooms in, fixed point", g.zoom > zg and gshift.length() <= 1.0,
		"zoom %f->%f, point drift=%s px, scroll delta=%s" % [zg, g.zoom, str(gshift), str(g.scroll_offset - sg)])
	var zh: float = g.zoom
	var sh: Vector2 = g.scroll_offset
	pg = InputEventPanGesture.new()
	pg.position = gp
	pg.delta = Vector2(5, 0)
	_send(g, pg)
	_check("horizontal pan gesture ignored", is_equal_approx(g.zoom, zh) and (g.scroll_offset - sh).length() <= 0.01,
		"zoom %f->%f scroll delta=%s" % [zh, g.zoom, str(g.scroll_offset - sh)])

	await _engine_box_test()
	if _failures == 0:
		print("GraphEditNav tests: PASS")
		quit(0)
	else:
		push_error("GraphEditNav tests: FAIL (%d)" % _failures)
		quit(1)


## Full engine dispatch (Viewport.push_input): Shift+left-drag starts the engine box and it REPLACES
## the selection (same as the 3D view); plain drag pans and selects nothing.
func _engine_box_test() -> void:
	var g := _make()
	await process_frame
	await process_frame
	g.scroll_offset = Vector2.ZERO
	await process_frame
	var nodes: Array = []
	for c in g.get_children():
		if c is GraphNode:
			nodes.append(c)
	var target: GraphNode = nodes[2] # at (500,500)
	var other: GraphNode = nodes[0]
	# Click on a node selects it (helper must not eat it) - first, on a fresh view.
	var first_np: Vector2 = target.position + Vector2(30, 40)
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, first_np), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, first_np), false)
	await process_frame
	_check("click on a node selects it", target.selected, "target.selected=%s at %s" % [str(target.selected), str(first_np)])
	other.selected = true
	var s0: Vector2 = g.scroll_offset
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(450, 450), true), false)
	root.push_input(_motion(Vector2(600, 560), Vector2(150, 110)), false)
	root.push_input(_motion(Vector2(700, 600), Vector2(100, 40)), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(700, 600)), false)
	await process_frame
	_check("shift-drag draws engine box, replaces selection",
		target.selected and not other.selected and (g.scroll_offset - s0).length() <= 0.5,
		"target.selected=%s other.selected=%s scroll delta=%s" % [str(target.selected), str(other.selected), str(g.scroll_offset - s0)])
	# Plain drag over the same area pans instead and selects nothing; click on empty clears.
	target.selected = true
	var s1: Vector2 = g.scroll_offset
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(100, 100)), false)
	root.push_input(_motion(Vector2(150, 100), Vector2(50, 0)), false)
	root.push_input(_motion(Vector2(200, 100), Vector2(50, 0)), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(200, 100)), false)
	await process_frame
	_check("plain left-drag via engine dispatch pans 100px, keeps selection",
		absf((g.scroll_offset - s1).x + 100.0) <= 1.0 and target.selected,
		"scroll delta=%s target.selected=%s" % [str(g.scroll_offset - s1), str(target.selected)])
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(100, 100)), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(100, 100)), false)
	await process_frame
	_check("click on empty space clears selection", not target.selected, "target.selected=%s" % str(target.selected))
	# After a consumed empty-space click and a pan, a later node click must still select (fresh view,
	# scroll back at 0; the engine itself does not hit-test nodes at a negative scroll in headless).
	g.scroll_offset = Vector2.ZERO
	await process_frame
	await process_frame
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(100, 100)), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(100, 100)), false)
	await create_timer(0.6).timeout
	var np2: Vector2 = target.position + Vector2(30, 40)
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, np2), false)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, np2), false)
	await process_frame
	_check("node click after empty click + pan selects it", target.selected, "target.selected=%s at %s scroll=%s" % [str(target.selected), str(np2), str(g.scroll_offset)])
