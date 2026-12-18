extends SceneTree
## Mapping curve renderer: one drawn line per directed mapping, parity with the old per-area drawing,
## no nodes or tweens added when the connection inspector latches, one rebuild per frame.
## Run: godot --headless --path godot_source -s res://addons/UI_BrainMonitor/test_mapping_curve_renderer.gd

const Hold = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingHoverHold.gd")

const AREA_COUNT: int = 600
const MAPPING_COUNT: int = 5000

## Loaded at run time: the renderer names genome types that need the FeagiCore autoload to exist first.
var Renderer: GDScript
var _failures: int = 0
var _checks: int = 0
var _renderer: Node3D
var _root3d: Node3D
var _frame: int = 0
var _rebuilds_before: int = 0
var _expected_keys: Dictionary = {}
var _mappings: Array = []


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("FAIL: " + message)


func _count_nodes(node: Node) -> int:
	var total: int = 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


func _area_id(i: int) -> StringName:
	return StringName("area%03d" % i)


func _initialize() -> void:
	Renderer = load("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var positions: Array[Vector3] = []
	for i in range(AREA_COUNT):
		positions.append(Vector3(rng.randf_range(-300, 300), rng.randf_range(-40, 40), rng.randf_range(-300, 300)))
	# Directed mappings: standard, plastic, associative, reciprocal pairs, mixed polarity, recursive, reward/pain, classifier aliases.
	var used: Dictionary = {}
	while _mappings.size() < MAPPING_COUNT:
		var a: int = rng.randi_range(0, AREA_COUNT - 1)
		var b: int = rng.randi_range(0, AREA_COUNT - 1)
		var kind: float = rng.randf()
		var style: Dictionary = {}
		var recursive: bool = false
		if kind < 0.03:
			b = a
			recursive = true
			style = {"recursive": true, "polarities": _polarities(rng.randi_range(1, 3)), "plastic": rng.randf() < 0.4}
		elif a == b:
			continue
		elif kind < 0.50:
			style = {"polarities": _polarities(1)}
		elif kind < 0.60:
			style = {"polarities": _polarities(1), "plastic": true}
		elif kind < 0.68:
			style = {"polarities": _polarities(1), "plastic": true, "arc": true, "assoc": true}
		elif kind < 0.78:
			style = {"polarities": _polarities(rng.randi_range(2, 3))}
		elif kind < 0.86:
			style = {"polarities": _polarities(1), "reward": rng.randf() < 0.6, "pain": rng.randf() < 0.5, "count": 3}
		elif kind < 0.95:
			style = {"polarities": _polarities(1), "plastic": true, "arc": true, "reciprocal": true}
		else:
			style = {}  # classifier alias: no mapping set, default green line
		var key: String = "%s>%s" % [_area_id(a), _area_id(b)]
		if used.has(key):
			continue
		used[key] = true
		_mappings.append({"key": key, "a": a, "b": b, "style": style, "recursive": recursive})
		# A reciprocal plastic pair has the reverse mapping too, with the same flags.
		if style.get("reciprocal", false):
			var rkey: String = "%s>%s" % [_area_id(b), _area_id(a)]
			if not used.has(rkey) and _mappings.size() < MAPPING_COUNT:
				used[rkey] = true
				_mappings.append({"key": rkey, "a": b, "b": a, "style": style.duplicate(), "recursive": false})
	# Old behaviour: every area drew its efferent, afferent and recursive mappings, so each mapping was built twice
	# (once from each end) and the scene de-duplicated count buttons by key. Feed the renderer that doubled list.
	var doubled: Array = []
	for m in _mappings:
		var entry: Dictionary = _entry_for(m, positions)
		doubled.append(entry)
		if not m["recursive"]:
			doubled.append(entry.duplicate())
	# Reference result of the old logic: the union of the keys and anchors the per-area passes would have produced.
	var old_anchors: Dictionary = {}
	for area in range(AREA_COUNT):
		for m in _mappings:
			if m["a"] != area and m["b"] != area:
				continue
			old_anchors[m["key"]] = _old_anchor(m, positions)
	_expected_keys = old_anchors

	_root3d = Node3D.new()
	root.add_child(_root3d)
	_renderer = Renderer.new()
	_root3d.add_child(_renderer)
	_renderer.set_entries(doubled)

	var nodes_before: int = _count_nodes(_root3d)
	var tweens_before: int = get_processed_tweens().size()
	_renderer.show_all = true
	_renderer.rebuild_now()
	var nodes_added: int = _count_nodes(_root3d) - nodes_before
	var tweens_added: int = get_processed_tweens().size() - tweens_before
	_expect(nodes_added < 50, "latch must add under 50 nodes, added %d" % nodes_added)
	_expect(tweens_added == 0, "latch must create 0 tweens, created %d" % tweens_added)
	print("latch added %d nodes, %d tweens, build %.1f ms" % [nodes_added, tweens_added, _renderer.last_build_msec()])

	var keys: Array = _renderer.visible_keys()
	var unique: Dictionary = {}
	for k in keys:
		unique[k] = true
	_expect(keys.size() == unique.size(), "each directed mapping appears exactly once (%d keys, %d unique)" % [keys.size(), unique.size()])
	_expect(unique.size() == _mappings.size(), "drawn %d mappings, expected %d" % [unique.size(), _mappings.size()])
	_expect(unique.size() == old_anchors.size(), "key set size equals old per-area union (%d vs %d)" % [unique.size(), old_anchors.size()])
	var key_mismatch: int = 0
	var anchor_mismatch: int = 0
	for k in old_anchors.keys():
		if not unique.has(k):
			key_mismatch += 1
			continue
		if not _renderer.anchor_for(k).is_equal_approx(old_anchors[k]):
			anchor_mismatch += 1
	_expect(key_mismatch == 0, "%d keys missing against the old logic" % key_mismatch)
	_expect(anchor_mismatch == 0, "%d anchors differ from the old logic" % anchor_mismatch)

	var expected_tubes: int = 0
	var expected_arcs: int = 0
	var expected_pulses: int = 0
	var expected_taps: int = 0
	for m in _mappings:
		var st: Dictionary = m["style"]
		var pols: int = maxi(1, (st.get("polarities", []) as Array).size())
		if m["recursive"]:
			expected_tubes += pols
			expected_pulses += pols
		elif st.get("arc", false):
			expected_arcs += pols
			if st.get("assoc", false):
				expected_pulses += pols
		else:
			expected_tubes += pols
			expected_pulses += pols
		if not m["recursive"]:
			expected_taps += int(st.get("reward", false)) + int(st.get("pain", false))
	var counts: Dictionary = _renderer.instance_count_summary()
	_expect(counts["tubes"] == expected_tubes, "tube instances %d, expected %d" % [counts["tubes"], expected_tubes])
	_expect(counts["arcs"] == expected_arcs, "arc instances %d, expected %d" % [counts["arcs"], expected_arcs])
	_expect(counts["pulses"] == expected_pulses, "pulse instances %d, expected %d" % [counts["pulses"], expected_pulses])
	_expect(counts["taps"] == expected_taps, "tap instances %d, expected %d" % [counts["taps"], expected_taps])
	print("instances: %s for %d mappings" % [str(counts), unique.size()])

	# Hover on one area draws only the lines that touch it, each once.
	_renderer.show_all = false
	var hover := Object.new()
	_renderer.request_area(hover, _area_id(7))
	var hovered_keys: Array = _renderer.visible_keys()
	var expect_hover: int = 0
	for m in _mappings:
		if m["a"] == 7 or m["b"] == 7:
			expect_hover += 1
	_expect(hovered_keys.size() == expect_hover, "hover draws %d lines, expected %d" % [hovered_keys.size(), expect_hover])
	var hover2 := Object.new()
	_renderer.request_area(hover2, _area_id(7))
	_expect(_renderer.visible_keys().size() == expect_hover, "two requests for one area draw its lines once")
	_renderer.release_area(hover)
	_expect(_renderer.visible_keys().size() == expect_hover, "lines stay while one request is left")
	_renderer.release_area(hover2)
	_expect(_renderer.visible_keys().is_empty(), "no request, no lines")
	hover.free()
	hover2.free()
	_renderer.suppressed = true
	_renderer.show_all = true
	_expect(_renderer.visible_keys().is_empty(), "suppressed draws nothing")
	_renderer.suppressed = false
	_renderer.flush()

	# Rebuilds coalesce: many refresh requests in one frame run one rebuild on the next frame.
	_renderer.flush()
	_rebuilds_before = _renderer.rebuild_count()
	for i in range(1000):
		_renderer.request_refresh()
		_renderer.set_entries(doubled) if i == 0 else null
	_expect(_renderer.rebuild_count() == _rebuilds_before, "no rebuild before the frame ends")


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 3:
		var rebuilt: int = _renderer.rebuild_count() - _rebuilds_before
		_expect(rebuilt == 1, "1000 refresh requests rebuilt %d times, expected 1" % rebuilt)
		print("Mapping curve renderer tests: %d checks, %d failed" % [_checks, _failures])
		quit(1 if _failures > 0 else 0)
		return true
	return false


func _polarities(count: int) -> Array:
	var pols: Array = []
	if count == 1:
		pols.append({"inhibitory": false, "episodic": false, "arc_height": 0.4})
		return pols
	pols.append({"inhibitory": false, "episodic": false, "arc_height": 0.46})
	if count == 3:
		pols.append({"inhibitory": false, "episodic": true, "arc_height": 0.40})
	pols.append({"inhibitory": true, "episodic": false, "arc_height": 0.34})
	return pols


func _entry_for(m: Dictionary, positions: Array[Vector3]) -> Dictionary:
	var start: Vector3 = positions[m["a"]]
	var end: Vector3 = positions[m["b"]]
	return Renderer.make_entry(m["key"], _area_id(m["a"]), _area_id(m["b"]), _area_id(m["b"]), start, end, m["style"])


## The old drawing: sideways offset for reciprocal pairs, then the Bezier midpoint of the first line.
func _old_anchor(m: Dictionary, positions: Array[Vector3]) -> Vector3:
	var st: Dictionary = m["style"]
	var pols: Array = st.get("polarities", [])
	var sp: Vector3 = positions[m["a"]]
	var ep: Vector3 = positions[m["b"]]
	if m["recursive"]:
		var offset: float = 0.0
		if pols.size() > 1:
			offset = Renderer.recursive_loop_height_offsets(pols.size())[0]
		return Hold.loop_anchor(sp, 2.0 + offset)
	if st.get("reciprocal", false):
		var chord: Vector3 = ep - sp
		var perp: Vector3 = chord.cross(Vector3.UP).normalized()
		var off: Vector3 = perp * clampf(0.12 * chord.length(), 0.2, 4.0)
		sp += off
		ep += off
	var height: float = 0.4
	if pols.size() > 1:
		height = pols[0]["arc_height"]
	return Hold.curve_midpoint(sp, ep, height)
