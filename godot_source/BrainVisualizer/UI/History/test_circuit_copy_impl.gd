extends RefCounted
## Copies of circuits and areas, the ports their connections need, and what FEAGI deletes along with an area.

var failures: int = 0
var cache := CorticalAreasCache.new()


func run() -> int:
	var root := _circuit(&"root", null)
	var outer := _circuit(&"outer", root)
	var inner := _circuit(&"inner", outer)
	var copy := _circuit(&"copy", root)
	var copy_inner := _circuit(&"inner", copy, &"copy_inner")
	var eye := _area(&"eye", root)
	var wheel := _area(&"wheel", root)
	var a := _area(&"a", outer)
	var b := _area(&"b", inner)
	var copy_a := _area(&"a", copy, &"copy_a")
	var copy_b := _area(&"b", copy_inner, &"copy_b")
	for pair in [[eye, b], [a, b], [b, wheel], [b, b], [copy_a, copy_b]]:
		_connect(pair[0], pair[1])

	# Ports: inner circuits first, and nothing for circuits that hold both ends
	var needed := FEAGIRequests.ports_needed(eye, b)
	_check(needed.map(func(port: Dictionary) -> StringName: return port["region"].region_ID) == [&"inner", &"outer"], "an input opens every circuit it enters, the inner one first")
	_check(needed.all(func(port: Dictionary) -> bool: return port["inputs"] == [&"b"] and port["outputs"].is_empty()), "those are inputs")
	needed = FEAGIRequests.ports_needed(a, b)
	_check(needed.size() == 1 and needed[0]["region"] == inner, "a connection within the outer circuit leaves it closed")
	inner.FEAGI_set_designated_io([], [&"b"])
	needed = FEAGIRequests.ports_needed(b, wheel)
	_check(needed.size() == 1 and needed[0]["region"] == outer and needed[0]["outputs"] == [&"b"], "an open port is not asked for again")

	# A copied circuit
	var pairs := CircuitCopy.counterparts(outer, copy)
	_check(pairs == {a: copy_a, b: copy_b}, "counterparts are found in the circuits inside too")
	var missing := CircuitCopy.outside_connections(pairs).map(func(one: Array) -> Array: return [one[0], one[1]])
	_check(missing.size() == 3 and [eye, copy_b] in missing and [copy_b, wheel] in missing and [copy_b, copy_b] in missing, "what crosses the edge is missing, and the loop")
	_connect(copy_b, wheel)
	_check(CircuitCopy.outside_connections(pairs).size() == 2, "a connection that is there is not made twice")

	var parts: Array[Dictionary] = [{"kind": &"x", "before": 1, "after": null}, {"kind": &"y", "before": 2, "after": null}]
	var made := CircuitCopy.as_creation(GenomeChangeEdit.new("deletion", parts), "adding")
	_check(made.parts.map(func(part: Dictionary) -> Array: return [part["kind"], part["before"], part["after"]]) == [[&"y", null, 2], [&"x", null, 1]], "a creation is a deletion turned round")

	# Names and places of copies
	_check(WindowCloneCorticalArea.free_name("a", ["a"]) == "a_copy", "the first copy")
	_check(WindowCloneCorticalArea.free_name("a", ["a", "a_copy", "a_copy2"]) == "a_copy3", "a name that is not taken")
	_check(WindowCloneCorticalArea.free_name("abcdefgh", [], 8) == "abc_copy", "a name that is not too long")
	var row := _circuit(&"row", root)
	var first := _area(&"first", row)
	_check(WindowCloneCorticalArea.free_place(first, row) == Vector3i(11, 0, 0), "a copy goes to the right")
	_area(&"second", row).FEAGI_change_coordinates_3D(Vector3i(11, 0, 0))
	_check(WindowCloneCorticalArea.free_place(first, row) == Vector3i(22, 0, 0), "a copy covers no other area")

	# Twins go with their memory area and with the area they repeat
	cache.FEAGI_add_memory_cortical_area(&"memory", &"memory", Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, root)
	var memory: AbstractCorticalArea = cache.available_cortical_areas[&"memory"]
	_connect(eye, memory)
	_connect(memory, _area(&"twin", root))
	_check(&"twin" in FEAGILocalCache.FEAGI_may_delete_with([memory]), "the twin goes with the memory area")
	_check(&"twin" in FEAGILocalCache.FEAGI_may_delete_with([eye]), "the twin goes with the area it repeats")
	_check(FEAGILocalCache.FEAGI_may_delete_with([a]) == [&"a"], "nothing else goes")

	_check(FEAGILocalCache.device_names({"1": {"agent_name": "brain-visualizer"}, "2": {"agent_name": "rover"}, "3": {}}) == ["rover"], "Brain Visualizers are no devices")
	if failures == 0:
		print("Circuit copy tests: PASS")
	return failures


func _circuit(called: StringName, parent: BrainRegion, id: StringName = &"") -> BrainRegion:
	var region := BrainRegion.new(id if id != &"" else called, called, Vector2i.ZERO, Vector3i.ZERO)
	if parent != null:
		region.FEAGI_init_parent_relation(parent)
	return region


func _area(called: StringName, circuit: BrainRegion, id: StringName = &"") -> AbstractCorticalArea:
	id = id if id != &"" else called
	cache.FEAGI_add_custom_cortical_area(id, called, Vector3i.ZERO, Vector3i.ONE, false, Vector2i.ZERO, circuit, {}, true)
	return cache.available_cortical_areas[id]


func _connect(from: AbstractCorticalArea, to: AbstractCorticalArea) -> void:
	var rules: Array[SingleMappingDefinition] = []
	InterCorticalMappingSet.new(from, to, rules)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
