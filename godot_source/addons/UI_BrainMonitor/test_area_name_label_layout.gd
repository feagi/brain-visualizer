extends SceneTree
## Tests for the map-style area name label layout (pure geometry).
## Run: godot --headless --path godot_source --script res://addons/UI_BrainMonitor/test_area_name_label_layout.gd

const Layout = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelLayout.gd")
const Visibility = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_AreaNameLabelVisibility.gd")
const VIEWPORT := Rect2(0, 0, 1920, 1080)
## Wide enough for a row of 20 names spaced up to 240 px.
const WIDE := Rect2(0, 0, 6000, 1080)


func _initialize() -> void:
	var failures: int = 0
	failures += _test_row_of_twenty_reveal_all()
	failures += _test_normal_hover_and_held()
	failures += _test_hysteresis_threshold()
	failures += _test_jitter_does_not_move_labels()
	failures += _test_speed_500_labels()
	failures += _test_worst_case_names()
	failures += _test_normal_hides_when_nothing_fits()
	failures += _test_always_names_never_hidden()
	failures += _test_group_texts_and_kinds()
	failures += _test_groups_row_of_twenty()
	failures += _test_groups_mixed_kinds()
	failures += _test_inspector_equals_ctrl()
	failures += _test_groups_zoom_sweep()
	failures += _test_groups_speed_500()
	failures += _test_groups_worst_case_names()
	failures += _test_group_hysteresis()
	failures += _test_groups_random_no_overlap()
	failures += _test_resolve_container()
	failures += _test_cluster_free_entries()
	failures += _test_group_never_outside_x_range()
	failures += _test_group_below_two_row()
	failures += _test_group_never_takes_non_overlapping_column()
	if failures == 0:
		print("AreaNameLabelLayout tests: PASS")
		quit(0)
	else:
		push_error("AreaNameLabelLayout tests: FAIL (%d)" % failures)
		quit(1)


func _entry(key: String, anchor_center: Vector2, label_size: Vector2, priority: int = Layout.PRIORITY_OTHER, prev_slot: int = -1) -> Dictionary:
	var anchor := Rect2(anchor_center - Vector2(12, 8), Vector2(24, 16))
	return {
		"key": key,
		"anchor_rect_px": anchor,
		"default_center_px": Vector2(anchor_center.x, anchor.end.y + Layout.GAP_PX + label_size.y * 0.5),
		"label_size_px": label_size,
		"priority": priority,
		"depth": 10.0,
		"prev_slot": prev_slot,
	}


## Count of visible label pairs (and label/obstacle pairs) that overlap.
func _overlaps(result: Dictionary, obstacles: Array) -> int:
	var rects: Array[Rect2] = []
	for key in result:
		var r: Dictionary = result[key]
		if r["visible"]:
			rects.append(r["rect_px"])
	var count := 0
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				count += 1
		for ob in obstacles:
			if rects[i].intersects(ob):
				count += 1
	return count


func _visible_count(result: Dictionary) -> int:
	var n := 0
	for key in result:
		if result[key]["visible"]:
			n += 1
	return n


func _row(spacing: float, prev: Dictionary = {}, jitter: bool = false) -> Array:
	var entries: Array = []
	for i in range(20):
		var c := Vector2(500 + i * spacing, 400)
		if jitter:
			c += Vector2(2.0 if i % 2 == 0 else -2.0, 2.0)
		var key := "a%d" % i
		var prev_slot: int = int(prev[key]["slot"]) if prev.has(key) else -1
		entries.append(_entry(key, c, Vector2(200, 40), Layout.PRIORITY_OTHER, prev_slot))
	return entries


## Number of visible names whose slot is neither default-below nor above.
func _bad_slots(result: Dictionary) -> int:
	var n := 0
	for key in result:
		var r: Dictionary = result[key]
		if r["visible"] and r["slot"] != Layout.SLOT_BELOW and r["slot"] != Layout.SLOT_ABOVE:
			n += 1
	return n


func _changes(a: Dictionary, b: Dictionary) -> int:
	var n := 0
	for key in a:
		if a[key]["visible"] != b[key]["visible"]:
			n += 1
	return n


func _test_row_of_twenty_reveal_all() -> int:
	# Acceptance (a): the title sits where the slots above the first names would go.
	var title := Rect2(480, 340, 300, 30)
	var last := -1
	var failures := 0
	for spacing in [30.0, 60.0, 120.0, 240.0]:
		var result := Layout.layout(_row(spacing), [title], WIDE)
		var visible := _visible_count(result)
		var overlaps := _overlaps(result, [title])
		var bad := _bad_slots(result)
		print("row of 20, reveal-all, spacing %d: visible=%d overlaps=%d bad_slots=%d" % [int(spacing), visible, overlaps, bad])
		if visible < last or overlaps != 0 or bad != 0:
			push_error("row of 20 at %d px: visible %d (prev %d), overlaps %d, bad slots %d" % [int(spacing), visible, last, overlaps, bad])
			failures += 1
		if spacing == 240.0 and visible != 20:
			push_error("row of 20 at 240 px: expected 20 visible, got %d" % visible)
			failures += 1
		last = visible
	return failures


func _test_normal_hover_and_held() -> int:
	# Acceptance (b): one hovered, 8 held in a tight row (30 px apart, 160x24 labels).
	var entries: Array = []
	for i in range(9):
		var priority := Layout.PRIORITY_ALWAYS if i == 4 else Layout.PRIORITY_HELD
		entries.append(_entry("a%d" % i, Vector2(600 + i * 30, 400), Vector2(160, 24), priority))
	var result := Layout.layout(entries, [], VIEWPORT)
	var hovered: Dictionary = result["a4"]
	var held := _visible_count(result) - 1
	var overlaps := _overlaps(result, [])
	print("normal, 1 hovered + 8 held at 30 px: held visible=%d overlaps=%d" % [held, overlaps])
	if not hovered["visible"] or hovered["slot"] != Layout.SLOT_BELOW or hovered["offset_px"] != Vector2.ZERO:
		push_error("hovered label must be visible in the default slot")
		return 1
	if held >= 9 or overlaps != 0:
		push_error("held names must be hideable and never overlap: held=%d overlaps=%d" % [held, overlaps])
		return 1
	return 0


func _test_hysteresis_threshold() -> int:
	# Acceptance (c): a name keeps its spot while free at 0 px; a new one needs 4 px.
	# Row spacing s: neighbours two apart are 2s apart, so a name needs 2s >= 200 to be kept and 2s >= 208 to appear.
	var changes := 0
	var prev := Layout.layout(_row(106.0), [], WIDE)
	if _visible_count(prev) != 20:
		push_error("hysteresis setup: expected 20 visible at 106 px, got %d" % _visible_count(prev))
		return 1
	var first_visible := _visible_count(prev)
	for step in range(20):
		var s := 105.0 if step % 2 == 0 else 103.0 # +-1 px around the 104 px appear threshold
		var r := Layout.layout(_row(s, prev), [], WIDE)
		changes += _changes(prev, r)
		prev = r
	# And the other direction: hidden names stay hidden while spacing jitters just under the appear threshold.
	var low := Layout.layout(_row(102.0), [], WIDE)
	var prev_low := low
	var low_changes := 0
	for step in range(20):
		var s2 := 101.0 if step % 2 == 0 else 103.0
		var r2 := Layout.layout(_row(s2, prev_low), [], WIDE)
		low_changes += _changes(prev_low, r2)
		prev_low = r2
	print("hysteresis: first=%d visible; 105/103 px x20 changes=%d; 101/103 px x20 changes=%d" % [first_visible, changes, low_changes])
	if changes != 0 or low_changes != 0:
		push_error("hysteresis: visibility flickered (%d / %d changes)" % [changes, low_changes])
		return 1
	return 0


func _test_jitter_does_not_move_labels() -> int:
	var r1 := Layout.layout(_row(106.0), [], WIDE)
	var r2 := Layout.layout(_row(106.0, r1, true), [], WIDE)
	var changes := _changes(r1, r2)
	for i in range(20):
		if r1["a%d" % i]["slot"] != r2["a%d" % i]["slot"]:
			changes += 1
	print("2 px jitter: visibility/slot changes=%d" % changes)
	if changes != 0:
		push_error("2 px jitter must not change any visibility or slot, got %d" % changes)
		return 1
	return 0


func _test_speed_500_labels() -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var entries: Array = []
	for i in range(500):
		var c := Vector2(rng.randf_range(40, 1880), rng.randf_range(40, 1000))
		entries.append(_entry("a%d" % i, c, Vector2(rng.randf_range(60, 150), 22)))
	var best := 1.0e9
	Layout.layout(entries, [], VIEWPORT) # warm up
	for rep in range(5):
		var t0 := Time.get_ticks_usec()
		Layout.layout(entries, [], VIEWPORT)
		best = minf(best, float(Time.get_ticks_usec() - t0) / 1000.0)
	print("500 labels: %.2f ms (best of 5)" % best)
	if best >= 2.0 * _slack():
		push_error("500 labels took %.2f ms, budget %.0f ms" % [best, 2.0 * _slack()])
		return 1
	return 0


func _test_worst_case_names() -> int:
	# Sizes come from the longest realistic names at about 20 px type: one long unbroken word,
	# a three-line wrap, and an emoji / non-Latin name.
	var sizes: Array[Vector2] = [
		Vector2(430, 26),  # "Supercalifragilisticexpialidocious_Association_Cortex"
		Vector2(120, 78),  # three lines
		Vector2(150, 30),  # emoji / non-Latin
		Vector2(30, 26),   # one-letter name
	]
	var entries: Array = []
	for i in range(24):
		entries.append(_entry("w%d" % i, Vector2(300 + (i % 8) * 60, 300 + (i / 8) * 40), sizes[i % sizes.size()]))
	var title := Rect2(280, 240, 400, 30)
	var r_all := Layout.layout(entries, [title], VIEWPORT)
	var o_all := _overlaps(r_all, [title])
	print("worst-case names: visible=%d overlaps=%d" % [_visible_count(r_all), o_all])
	if o_all != 0 or _bad_slots(r_all) != 0:
		push_error("worst-case names overlap (%d)" % o_all)
		return 1
	return 0


func _test_normal_hides_when_nothing_fits() -> int:
	var entries: Array = []
	for i in range(4):
		entries.append(_entry("a%d" % i, Vector2(500 + i * 5, 400), Vector2(200, 40)))
	var result := Layout.layout(entries, [], VIEWPORT)
	var hidden := 0
	for key in result:
		if not result[key]["visible"]:
			hidden += 1
	if hidden != 2 or _overlaps(result, []) != 0 or _bad_slots(result) != 0:
		push_error("normal mode: expected 2 hidden labels and 0 overlaps, got %d hidden" % hidden)
		return 1
	return 0


func _test_always_names_never_hidden() -> int:
	var entries: Array = []
	for i in range(12):
		entries.append(_entry("f%d" % i, Vector2(500 + i * 30, 400), Vector2(200, 40), Layout.PRIORITY_ALWAYS))
	entries.append(_entry("other", Vector2(560, 400), Vector2(200, 40)))
	var result := Layout.layout(entries, [], VIEWPORT)
	var always_vis := 0
	for i in range(12):
		if result["f%d" % i]["visible"]:
			always_vis += 1
	print("12 ALWAYS in NORMAL: %d visible; other visible=%s" % [always_vis, result["other"]["visible"]])
	if always_vis != 12 or result["other"]["visible"]:
		push_error("ALWAYS names must all show (12), and a lower priority name must give way")
		return 1
	return 0


# ---- Group labels ----

## Group label size: about 8.5 px per character, 18 px tall.
func _gsize(text: String) -> Vector2:
	return Vector2(8.5 * text.length(), 18.0)


func _gentry(key: String, anchor_center: Vector2, label_size: Vector2, kind: int, container: String, priority: int = Layout.PRIORITY_OTHER, prev_slot: int = -1) -> Dictionary:
	var e := _entry(key, anchor_center, label_size, priority, prev_slot)
	e["kind"] = kind
	e["container"] = container
	return e


func _glayout(entries: Array, obstacles: Array, vp: Rect2, prev_groups: Dictionary = {}) -> Dictionary:
	return Layout.layout_with_groups(entries, obstacles, vp, Callable(self, "_gsize"), prev_groups)


func _group_slots(res: Dictionary) -> Dictionary:
	var d: Dictionary = {}
	for k in res["groups"]:
		if res["groups"][k]["visible"]:
			d[k] = res["groups"][k]["slot"]
	return d


func _visible_groups(res: Dictionary) -> int:
	var n := 0
	for k in res["groups"]:
		if res["groups"][k]["visible"]:
			n += 1
	return n


func _counted(res: Dictionary) -> int:
	var n := 0
	for k in res["groups"]:
		if res["groups"][k]["visible"]:
			n += int(res["groups"][k]["count"])
	return n


func _hidden_names(res: Dictionary) -> int:
	return res["names"].size() - _visible_count(res["names"])


## Overlaps among visible names, visible group labels and the obstacles.
func _all_overlaps(res: Dictionary, obstacles: Array) -> int:
	var rects: Array[Rect2] = []
	for key in res["names"]:
		if res["names"][key]["visible"]:
			rects.append(res["names"][key]["rect_px"])
	for key in res["groups"]:
		if res["groups"][key]["visible"]:
			rects.append(res["groups"][key]["rect_px"])
	var count := 0
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				count += 1
		for ob in obstacles:
			if rects[i].intersects(ob):
				count += 1
	return count


func _test_group_texts_and_kinds() -> int:
	var failures := 0
	var want := {
		[Layout.KIND_INPUT, 1]: "1 input area", [Layout.KIND_INPUT, 12]: "12 input areas",
		[Layout.KIND_OUTPUT, 1]: "1 output area", [Layout.KIND_OUTPUT, 3]: "3 output areas",
		[Layout.KIND_AREA, 1]: "1 area", [Layout.KIND_AREA, 7]: "7 areas",
	}
	for k in want:
		if Layout.group_text(k[0], k[1]) != want[k]:
			push_error("group text %s: got '%s', want '%s'" % [k, Layout.group_text(k[0], k[1]), want[k]])
			failures += 1
	# Kind: input = IPU, output = OPU, else area; an output twin counts as output.
	if Layout.kind_of(true, false, false) != Layout.KIND_INPUT or Layout.kind_of(false, true, false) != Layout.KIND_OUTPUT \
			or Layout.kind_of(false, false, false) != Layout.KIND_AREA or Layout.kind_of(true, false, true) != Layout.KIND_OUTPUT:
		push_error("kind_of mapping wrong")
		failures += 1
	# A group of one is still counted. One name whose two slots are blocked; the shorter group label still fits below it.
	var entries: Array = [_gentry("b", Vector2(520, 400), Vector2(200, 40), Layout.KIND_INPUT, "p")]
	var res := _glayout(entries, [Rect2(420, 440, 200, 30), Rect2(420, 345, 200, 15)], VIEWPORT)
	var texts: Array = []
	for k in res["groups"]:
		if res["groups"][k]["visible"]:
			texts.append(res["groups"][k]["text"])
	print("group of one: %s" % [texts])
	if texts != ["1 input area"]:
		push_error("expected '1 input area', got %s" % [texts])
		failures += 1
	return failures


func _test_groups_row_of_twenty() -> int:
	# Acceptance (a): 20 input areas on one plate, 200x40 labels, a title above the first names.
	var title := Rect2(480, 340, 300, 30)
	var failures := 0
	var not_fit := 0
	for spacing in [30.0, 60.0, 120.0, 240.0]:
		var entries: Array = []
		for i in range(20):
			entries.append(_gentry("a%d" % i, Vector2(500 + i * spacing, 400), Vector2(200, 40), Layout.KIND_INPUT, "plate"))
		var res := _glayout(entries, [title], WIDE)
		var hidden := _hidden_names(res)
		var counted := _counted(res)
		var vg := _visible_groups(res)
		var overlaps := _all_overlaps(res, [title])
		var texts: Array = []
		for k in res["groups"]:
			if res["groups"][k]["visible"]:
				texts.append(res["groups"][k]["text"])
		print("groups row of 20 at %d px: named=%d hidden=%d counted=%d groups=%d overlaps=%d %s" % [int(spacing), 20 - hidden, hidden, counted, vg, overlaps, texts])
		if overlaps != 0:
			push_error("groups row at %d: %d overlaps" % [int(spacing), overlaps])
			failures += 1
		if spacing < 240.0 and (vg < 1 or counted != hidden):
			push_error("groups row at %d: hidden %d counted %d groups %d" % [int(spacing), hidden, counted, vg])
			failures += 1
		if spacing == 240.0 and (vg != 0 or hidden != 0):
			push_error("groups row at 240: expected 0 groups, got %d (hidden %d)" % [vg, hidden])
			failures += 1
		for k in res["groups"]:
			if not res["groups"][k]["visible"]:
				not_fit += 1
	print("groups that did not fit across the four spacings: %d" % not_fit)
	return failures


func _test_groups_mixed_kinds() -> int:
	# Acceptance (b): 10 inputs and 10 outputs interleaved; kinds never share a group. A twin counts as output.
	var failures := 0
	for spacing in [30.0, 60.0]:
		var entries: Array = []
		for i in range(20):
			var kind: int = Layout.KIND_INPUT if i % 2 == 0 else Layout.KIND_OUTPUT
			entries.append(_gentry("k%d_%d" % [kind, i], Vector2(500 + i * spacing, 400), Vector2(200, 40), kind, "plate"))
		var res := _glayout(entries, [], WIDE)
		var groups: Dictionary = res["groups"]
		var bad := 0
		var shapes: Array = []
		for k in groups:
			var g: Dictionary = groups[k]
			shapes.append("%s(%s)" % [g["text"], "vis" if g["visible"] else "hid"])
			for m in g["members"]:
				if not String(m).begins_with("k%d_" % int(g["kind"])):
					bad += 1
		var overlaps := _all_overlaps(res, [])
		print("mixed kinds at %d px: %s mixed members=%d overlaps=%d counted=%d hidden=%d" % [int(spacing), shapes, bad, overlaps, _counted(res), _hidden_names(res)])
		if bad != 0 or overlaps != 0 or _visible_groups(res) < 2:
			push_error("mixed kinds at %d: bad=%d overlaps=%d groups=%d" % [int(spacing), bad, overlaps, _visible_groups(res)])
			failures += 1
	# Output twin: an IPU-typed both-way area on the Outputs plate is an output.
	var twin_kind := Layout.kind_of(true, false, true)
	var entries2: Array = []
	for i in range(6):
		entries2.append(_gentry("t%d" % i, Vector2(500 + i * 10, 400), Vector2(200, 40), twin_kind, "plate"))
	var res2 := _glayout(entries2, [], VIEWPORT)
	var out_groups := 0
	for k in res2["groups"]:
		if int(res2["groups"][k]["kind"]) == Layout.KIND_OUTPUT and res2["groups"][k]["visible"]:
			out_groups += 1
	if out_groups != 1:
		push_error("output twin fixture: expected one output group, got %d" % out_groups)
		failures += 1
	# Same kind on two containers: two groups.
	var entries3: Array = []
	for i in range(8):
		entries3.append(_gentry("c%d" % i, Vector2(500 + i * 10, 400 + (i % 2) * 300), Vector2(200, 40), Layout.KIND_INPUT, "p%d" % (i % 2)))
	var res3 := _glayout(entries3, [], VIEWPORT)
	if res3["groups"].size() != 2:
		push_error("one kind on two plates must make two groups, got %d" % res3["groups"].size())
		failures += 1
	return failures


func _test_inspector_equals_ctrl() -> int:
	# Acceptance (c): the latched Connection Inspector and a held Ctrl give the same names and groups.
	var failures := 0
	if not Visibility.should_show():
		push_error("every area must be a candidate with no hover, no Ctrl and no latch")
		failures += 1
	# A latched hover (the latch sets the hover flag on every area) must not be ALWAYS.
	if Visibility.name_is_always(false, false, false) or not Visibility.name_is_always(true, false, false) \
			or not Visibility.name_is_always(false, true, false) or not Visibility.name_is_always(false, false, true):
		push_error("name_is_always rule wrong")
		failures += 1
	var make := func(hover_only_is_always: bool) -> Array:
		var entries: Array = []
		for i in range(20):
			var pr: int = Layout.PRIORITY_OTHER
			if i == 7 and hover_only_is_always:
				pr = Layout.PRIORITY_ALWAYS
			entries.append(_gentry("a%d" % i, Vector2(500 + i * 30, 400), Vector2(200, 40), Layout.KIND_INPUT, "plate", pr))
		return entries
	var latched_pr := Layout.PRIORITY_ALWAYS if Visibility.name_is_always(false, false, false) else Layout.PRIORITY_OTHER
	var r_latched := _glayout(make.call(latched_pr == Layout.PRIORITY_ALWAYS), [], WIDE)
	var r_ctrl := _glayout(make.call(false), [], WIDE)
	var diff := 0
	for k in r_ctrl["names"]:
		if r_ctrl["names"][k]["visible"] != r_latched["names"][k]["visible"] or r_ctrl["names"][k]["slot"] != r_latched["names"][k]["slot"]:
			diff += 1
	var gd := 0
	for k in r_ctrl["groups"]:
		if not r_latched["groups"].has(k) or r_latched["groups"][k]["text"] != r_ctrl["groups"][k]["text"] or r_latched["groups"][k]["visible"] != r_ctrl["groups"][k]["visible"]:
			gd += 1
	print("inspector vs ctrl: name diffs=%d group diffs=%d (groups %d)" % [diff, gd, r_ctrl["groups"].size()])
	if diff != 0 or gd != 0 or r_ctrl["groups"].is_empty():
		push_error("latched and Ctrl layouts differ (names %d, groups %d)" % [diff, gd])
		failures += 1
	# Control: if the hover-only area WERE always, a12 would claim its default slot and the layouts would differ.
	var r_wrong := _glayout(make.call(true), [], WIDE)
	var wrong_diff := 0
	for k in r_ctrl["names"]:
		if r_ctrl["names"][k]["visible"] != r_wrong["names"][k]["visible"]:
			wrong_diff += 1
	print("control (hover-only wrongly ALWAYS) differs in %d names" % wrong_diff)
	return failures


func _test_groups_zoom_sweep() -> int:
	# Acceptance (d): zoom in 30 -> 240 px in 40 steps and back out.
	var failures := 0
	for with_title in [false, true]:
		var obstacles: Array = [Rect2(480, 340, 300, 30)] if with_title else []
		for direction in [1, -1]:
			var prev_names: Dictionary = {}
			var prev_groups: Dictionary = {}
			var named: Array = []
			var gcount: Array = []
			var counted_hidden_ok := true
			for step in range(41):
				var t: float = float(step if direction == 1 else 40 - step) / 40.0
				var spacing: float = 30.0 + t * 210.0
				var entries: Array = []
				for i in range(20):
					var key := "a%d" % i
					var ps: int = int(prev_names[key]["slot"]) if prev_names.has(key) else -1
					entries.append(_gentry(key, Vector2(500 + i * spacing, 400), Vector2(200, 40), Layout.KIND_INPUT, "plate", Layout.PRIORITY_OTHER, ps))
				var res := _glayout(entries, obstacles, WIDE, prev_groups)
				prev_names = res["names"]
				prev_groups = _group_slots(res)
				named.append(_visible_count(res["names"]))
				gcount.append(_visible_groups(res))
				# named + sum(group counts) == candidates, and no group hidden.
				if _counted(res) != _hidden_names(res) or _visible_groups(res) != res["groups"].size():
					counted_hidden_ok = false
			var mono := true
			for i in range(1, named.size()):
				if direction == 1 and named[i] < named[i - 1]:
					mono = false
				if direction == -1 and named[i] > named[i - 1]:
					mono = false
			var osc := false
			for i in range(gcount.size()):
				for j in range(i + 1, gcount.size()):
					for k in range(j + 1, gcount.size()):
						if gcount[i] == gcount[k] and gcount[j] != gcount[i]:
							osc = true
			print("zoom sweep %s title=%s: named %s ... %s monotone=%s group count %s oscillates=%s counted_ok=%s" % [
				"in" if direction == 1 else "out", with_title, named[0], named[named.size() - 1], mono, _runs(gcount), osc, counted_hidden_ok])
			if not mono or osc or not counted_hidden_ok:
				push_error("zoom sweep failed: monotone=%s oscillates=%s counted_ok=%s named=%s groups=%s" % [mono, osc, counted_hidden_ok, named, gcount])
				failures += 1
	return failures


## Run-length summary of an int sequence, for printing.
func _runs(a: Array) -> String:
	var out := ""
	var i := 0
	while i < a.size():
		var j := i
		while j < a.size() and a[j] == a[i]:
			j += 1
		out += "%dx%d " % [a[i], j - i]
		i = j
	return out.strip_edges()


func _test_groups_speed_500() -> int:
	# Acceptance (e): 500 labels, mixed kinds, both passes.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var entries: Array = []
	for i in range(500):
		var c := Vector2(rng.randf_range(40, 1880), rng.randf_range(40, 1000))
		entries.append(_gentry("a%d" % i, c, Vector2(rng.randf_range(60, 150), 22), i % 3, "c%d" % (i % 2)))
	var best := 1.0e9
	var res: Dictionary
	_glayout(entries, [], VIEWPORT) # warm up
	for rep in range(7):
		var t0 := Time.get_ticks_usec()
		res = _glayout(entries, [], VIEWPORT)
		best = minf(best, float(Time.get_ticks_usec() - t0) / 1000.0)
	var overlaps := _all_overlaps(res, [])
	print("500 labels with groups (both passes): %.2f ms best of 7; groups=%d visible=%d overlaps=%d named=%d" % [best, res["groups"].size(), _visible_groups(res), overlaps, _visible_count(res["names"])])
	if best >= 3.0 * _slack() or overlaps != 0:
		push_error("500 labels with groups: %.2f ms (budget %.0f), overlaps %d" % [best, 3.0 * _slack(), overlaps])
		return 1
	return 0


func _test_groups_worst_case_names() -> int:
	# Acceptance (f): the worst-case name sizes, with groups.
	var sizes: Array[Vector2] = [Vector2(430, 26), Vector2(120, 78), Vector2(150, 30), Vector2(30, 26)]
	var entries: Array = []
	for i in range(24):
		entries.append(_gentry("w%d" % i, Vector2(300 + (i % 8) * 60, 300 + (i / 8) * 40), sizes[i % sizes.size()], Layout.KIND_INPUT if i % 3 else Layout.KIND_OUTPUT, "plate"))
	var title := Rect2(280, 240, 400, 30)
	var failures := 0
	var res := Layout.layout_with_groups(entries, [title], VIEWPORT, Callable(self, "_gsize"), {})
	var o := _all_overlaps(res, [title])
	print("worst-case names with groups: named=%d hidden=%d groups=%d counted=%d overlaps=%d" % [_visible_count(res["names"]), _hidden_names(res), _visible_groups(res), _counted(res), o])
	if o != 0 or _bad_slots(res["names"]) != 0:
		push_error("worst-case names with groups overlap: %d" % o)
		failures += 1
	return failures


func _test_group_hysteresis() -> int:
	# A group keeps its slot while still free (prev slot honoured) when the row jitters.
	var entries: Array = []
	for i in range(20):
		entries.append(_gentry("a%d" % i, Vector2(500 + i * 60, 400), Vector2(200, 40), Layout.KIND_INPUT, "plate"))
	var r1 := _glayout(entries, [], WIDE)
	var slots := _group_slots(r1)
	var entries2: Array = []
	for i in range(20):
		var ps: int = int(r1["names"]["a%d" % i]["slot"])
		entries2.append(_gentry("a%d" % i, Vector2(500 + i * 60 + (2 if i % 2 == 0 else -2), 401), Vector2(200, 40), Layout.KIND_INPUT, "plate", Layout.PRIORITY_OTHER, ps))
	var r2 := _glayout(entries2, [], WIDE, slots)
	var changed := 0
	for k in slots:
		if not r2["groups"].has(k) or not r2["groups"][k]["visible"] or r2["groups"][k]["slot"] != slots[k]:
			changed += 1
	print("group hysteresis under 2 px jitter: groups=%d slot changes=%d" % [slots.size(), changed])
	if changed != 0 or slots.is_empty():
		push_error("group slot changed under jitter")
		return 1
	return 0


func _test_groups_random_no_overlap() -> int:
	# Pass 2 reuses pass-1 decisions for names it does not touch. A stale decision would show up as an overlap.
	var failures := 0
	var bad_overlap := 0
	var bad_count := 0
	var total_groups := 0
	var hidden_groups := 0
	var obstacle_overlaps := 0
	Layout.forced_overlap_count = 0
	for seed_value in range(40):
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + seed_value
		var n: int = 30 + rng.randi() % 200
		var entries: Array = []
		for i in range(n):
			var c := Vector2(rng.randf_range(60, 900), rng.randf_range(60, 500))
			var pr: int = Layout.PRIORITY_OTHER
			var roll := rng.randf()
			if roll < 0.04:
				pr = Layout.PRIORITY_ALWAYS
			elif roll < 0.12:
				pr = Layout.PRIORITY_HELD
			elif roll < 0.25:
				pr = Layout.PRIORITY_FIRING
			entries.append(_gentry("r%d" % i, c, Vector2(rng.randf_range(40, 180), rng.randf_range(16, 40)), rng.randi() % 3, "c%d" % (rng.randi() % 3), pr))
		var res := _glayout(entries, [Rect2(300, 200, 200, 30)], Rect2(0, 0, 1000, 600))
		# ALWAYS names are forced into view and may overlap; leave them out of the check by counting only non-ALWAYS pairs.
		var rects: Array = []
		for e in entries:
			var r: Dictionary = res["names"][e["key"]]
			if r["visible"] and int(e["priority"]) != Layout.PRIORITY_ALWAYS:
				rects.append(r["rect_px"])
		for k in res["groups"]:
			var g: Dictionary = res["groups"][k]
			total_groups += 1
			if g["visible"]:
				rects.append(g["rect_px"])
			else:
				hidden_groups += 1
		for i in range(rects.size()):
			for j in range(i + 1, rects.size()):
				if rects[i].intersects(rects[j]):
					bad_overlap += 1
			if rects[i].intersects(Rect2(300, 200, 200, 30)):
				obstacle_overlaps += 1
		var counted := 0
		var hidden := 0
		for e in entries:
			if not res["names"][e["key"]]["visible"]:
				hidden += 1
		for k in res["groups"]:
			if res["groups"][k]["visible"]:
				counted += int(res["groups"][k]["count"])
		if counted != hidden:
			bad_count += 1
	print("random fixtures: overlaps=%d title-overlaps=%d count-mismatch=%d groups=%d hidden groups=%d forced-overlap fallbacks=%d" % [bad_overlap, obstacle_overlaps, bad_count, total_groups, hidden_groups, Layout.forced_overlap_count])
	if bad_overlap != 0 or bad_count != 0 or hidden_groups != 0:
		push_error("random group fixtures: overlaps %d, over-counted %d" % [bad_overlap, bad_count])
		failures += 1
	return failures


func _test_resolve_container() -> int:
	var failures: int = 0
	# Region or I/O pair wins, then a plate, else the shared free container.
	if Layout.resolve_container(7, 9) != 7 or Layout.resolve_container(7, 0) != 7:
		push_error("resolve_container: region ancestor must win")
		failures += 1
	if Layout.resolve_container(0, 9) != 9:
		push_error("resolve_container: plate id expected")
		failures += 1
	if Layout.resolve_container(0, 0) != Layout.FREE_CONTAINER:
		push_error("resolve_container: free container expected")
		failures += 1
	return failures


func _free_entry(key: int, cx: float, kind: int = Layout.KIND_AREA, container: Variant = Layout.FREE_CONTAINER) -> Dictionary:
	var e := _entry(str(key), Vector2(cx, 300), Vector2(80, 20))
	e["key"] = key
	e["kind"] = kind
	e["container"] = container
	return e


func _test_cluster_free_entries() -> int:
	var failures: int = 0
	# Two clusters far apart (single link: 24 px wide rects at 60 px pitch are 36 px apart, inside the 48 px gap).
	var entries: Array = []
	for k in range(5):
		entries.append(_free_entry(10 + k, 100.0 + 60.0 * k))
	for k in range(4):
		entries.append(_free_entry(50 + k, 1000.0 + 60.0 * k))
	entries.append(_free_entry(30, 500.0, Layout.KIND_INPUT)) # lone, other kind
	entries.append(_free_entry(31, 130.0, Layout.KIND_INPUT)) # input near cluster A: other kind, never joins it
	entries.append(_free_entry(99, 150.0, Layout.KIND_AREA, 777)) # on a plate: untouched
	Layout.cluster_free_entries(entries)
	for k in range(5):
		if entries[k]["container"] != "free:10":
			push_error("cluster A member %d got %s" % [k, entries[k]["container"]])
			failures += 1
	for k in range(5, 9):
		if entries[k]["container"] != "free:50":
			push_error("cluster B member got %s" % entries[k]["container"])
			failures += 1
	if entries[9]["container"] != "free:30" or entries[10]["container"] != "free:31":
		push_error("input entries must cluster apart from area entries: %s %s" % [entries[9]["container"], entries[10]["container"]])
		failures += 1
	if entries[11]["container"] != 777:
		push_error("an entry on a plate must keep its container")
		failures += 1
	# Gap: 24 px rects 72 px apart edge-to-edge are not linked at 48, but are at 80.
	var pair: Array = [_free_entry(1, 100.0), _free_entry(2, 196.0)]
	Layout.cluster_free_entries(pair, 48.0)
	if pair[0]["container"] == pair[1]["container"]:
		push_error("rects 72 px apart joined at a 48 px gap")
		failures += 1
	pair = [_free_entry(1, 100.0), _free_entry(2, 196.0)]
	Layout.cluster_free_entries(pair, 80.0)
	if pair[0]["container"] != pair[1]["container"]:
		push_error("rects 72 px apart did not join at an 80 px gap")
		failures += 1
	# Stable key: the same cluster seen again (order shuffled, the last member removed) keeps its container.
	var again: Array = []
	for k in [3, 2, 0, 1]:
		again.append(_free_entry(10 + k, 100.0 + 60.0 * k))
	Layout.cluster_free_entries(again)
	for e in again:
		if e["container"] != "free:10":
			push_error("cluster container not stable when a member leaves: %s" % e["container"])
			failures += 1
	# A chain links end to end (single link), 8 rects 40 px apart.
	var chain: Array = []
	for k in range(8):
		chain.append(_free_entry(200 + k, 100.0 + 40.0 * k))
	Layout.cluster_free_entries(chain)
	for e in chain:
		if e["container"] != "free:200":
			push_error("chain not one cluster: %s" % e["container"])
			failures += 1
			break
	return failures


## Every slot near the group is blocked by ALWAYS names and a title: the group still stays within its members'
## x-span widened by one label width (overlapping and evicting instead of stepping further out).
func _test_group_never_outside_x_range() -> int:
	var failures: int = 0
	var entries: Array = []
	var members: Dictionary = {}
	for k in range(8):
		var e := _entry("m%d" % k, Vector2(600.0 + 30.0 * k, 400), Vector2(120, 20))
		e["kind"] = Layout.KIND_INPUT
		e["container"] = "c"
		entries.append(e)
		members[e["key"]] = e["anchor_rect_px"]
	# ALWAYS names tiling the rows below and above the members, far past 3 group widths on both sides.
	for k in range(40):
		for dy in [-40.0, 0.0, 30.0, 60.0]:
			var a := _entry("a%d_%d" % [k, int(dy)], Vector2(100.0 + 40.0 * k, 400.0 + dy), Vector2(36, 20), Layout.PRIORITY_ALWAYS)
			a["kind"] = Layout.KIND_AREA
			a["container"] = "other"
			entries.append(a)
	var title := Rect2(500, 330, 400, 30)
	Layout.fallback_count = 0
	var res := Layout.layout_with_groups(entries, [title], VIEWPORT, Callable(self, "_gsize"), {})
	if Layout.fallback_count == 0:
		push_error("blocked-slot test never reached the group fallback branch")
		failures += 1
	var seen: int = 0
	for gk in res["groups"]:
		var g: Dictionary = res["groups"][gk]
		if not g["visible"] or g["kind"] != Layout.KIND_INPUT:
			continue
		seen += 1
		var r: Rect2 = g["rect_px"]
		var bbox := Rect2()
		var first := true
		for m in g["members"]:
			bbox = members[m] if first else bbox.merge(members[m])
			first = false
		var ov: float = minf(r.end.x, bbox.end.x) - maxf(r.position.x, bbox.position.x)
		if ov < minf(r.size.x, bbox.size.x) * 0.25 - 0.5:
			push_error("group x-overlap %.1f with its members is under a quarter of min(label, span) with every allowed slot blocked" % ov)
			failures += 1
	if seen == 0:
		push_error("blocked-slot test produced no visible input group")
		failures += 1
	return failures


## Below and above slots are blocked by obstacles (which also hide every name): the group takes the "below 2" row
## (side 2, centre x = slot 2), touches nothing, and stays free of the padded obstacles.
func _test_group_below_two_row() -> int:
	var failures: int = 0
	var entries: Array = []
	for k in range(3):
		var e := _entry("m%d" % k, Vector2(600.0 + 26.0 * k, 400), Vector2(120, 20))
		e["kind"] = Layout.KIND_INPUT
		e["container"] = "c"
		entries.append(e)
	var below_band := Rect2(0, 409, 1920, 20)
	var above_band := Rect2(0, 360, 1920, 34)
	Layout.fallback_count = 0
	var res := Layout.layout_with_groups(entries, [below_band, above_band], VIEWPORT, Callable(self, "_gsize"), {})
	var found: int = 0
	for gk in res["groups"]:
		var g: Dictionary = res["groups"][gk]
		if not g["visible"]:
			continue
		found += 1
		var r: Rect2 = g["rect_px"]
		if g["slot"] != 2:
			push_error("group should take the below-2 slot (2), got %s" % g["slot"])
			failures += 1
		if r.intersects(below_band) or r.intersects(above_band):
			push_error("below-2 group touches an obstacle: %s" % r)
			failures += 1
		if r.position.y < below_band.end.y + Layout.NEW_PAD_PX - 0.01:
			push_error("below-2 group closer than NEW_PAD_PX to the band: %s" % r)
			failures += 1
	if found != 1 or Layout.fallback_count != 0:
		push_error("below-2 test: groups=%d fallback=%d" % [found, Layout.fallback_count])
		failures += 1
	return failures


## The +w column is free but does not overlap the members (a narrow span); the centre column is blocked below and above.
## The group must take centre below-2 (slot 2), never +w or -w.
func _test_group_never_takes_non_overlapping_column() -> int:
	var failures: int = 0
	var entries: Array = []
	for k in range(2):
		var e := _entry("m%d" % k, Vector2(600.0 + 14.0 * k, 400), Vector2(120, 20))
		e["kind"] = Layout.KIND_INPUT
		e["container"] = "c"
		entries.append(e)
	# Bands cover only the centre column's x range (about 545..670), leaving +w and -w free below and above.
	var below_band := Rect2(540, 409, 140, 20)
	var above_band := Rect2(540, 360, 140, 34)
	var res := Layout.layout_with_groups(entries, [below_band, above_band], VIEWPORT, Callable(self, "_gsize"), {})
	var found: int = 0
	for gk in res["groups"]:
		var g: Dictionary = res["groups"][gk]
		if not g["visible"]:
			continue
		found += 1
		if g["slot"] != 2:
			push_error("with the centre column blocked the group must take centre below-2 (2), got %s" % g["slot"])
			failures += 1
	if found != 1:
		push_error("non-overlap test: groups=%d" % found)
		failures += 1
	return failures


## The time limits are for a normal PC. The shared machines of the CI are several times slower.
func _slack() -> float:
	return 4.0 if OS.has_environment("CI") else 1.0
