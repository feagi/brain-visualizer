extends RefCounted
## What is on screen follows changes: the same order after each load, the selection, and circuits' inputs and outputs.

var _failures: int = 0


func run() -> int:
	_test_plate_order()
	_test_selection()
	_test_ports()
	return _failures


func _check(ok: bool, what: String) -> void:
	print("ok " if ok else "FAIL ", what)
	if not ok:
		_failures += 1


func _area(id: StringName, x: int, circuit: BrainRegion) -> AbstractCorticalArea:
	var area := CustomCorticalArea.new(id, id, Vector3i.ONE, circuit)
	area.FEAGI_change_coordinates_3D(Vector3i(x, 0, 0))
	return area


func _test_plate_order() -> void:
	var circuit := BrainRegion.new(&"c1", &"One", Vector2i.ZERO, Vector3i.ZERO)
	var a := _area(&"a", 5, circuit)
	var b := _area(&"b", 5, circuit)
	var c := _area(&"c", 1, circuit)
	var orders: Array = [[a, b, c], [b, c, a], [c, a, b]].map(func(given: Array) -> Array:
		var areas: Array[AbstractCorticalArea] = []
		areas.assign(given)
		return UI_BrainMonitor_CircuitInside.in_plate_order(areas))
	_check(orders.all(func(order: Array) -> bool: return order == [c, a, b]), "plates keep one order, however FEAGI lists the areas")


func _test_selection() -> void:
	var mine := BrainRegion.new(&"c1", &"One", Vector2i.ZERO, Vector3i.ZERO)
	var other := BrainRegion.new(&"c2", &"Two", Vector2i.ZERO, Vector3i.ZERO)
	var area := _area(&"a", 0, mine)
	var selection := SelectionSystem.new()
	selection.add_to_highlighted(area)
	selection.add_to_highlighted(mine)
	selection.drop_removed([other])
	_check(selection.is_highlighted(area) and selection.is_highlighted(mine), "a circuit that goes leaves other selections alone")
	selection.drop_removed([mine])
	_check(not selection.is_highlighted(mine), "a circuit that goes does not stay selected")


func _test_ports() -> void:
	var known: Dictionary = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	var circuit := BrainRegion.new(&"c1", &"One", Vector2i.ZERO, Vector3i.ZERO)
	for id: StringName in [&"a", &"b"]:
		known[id] = _area(id, 0, circuit)
	circuit.partial_mappings.append(PartialMappingSet.new(true, [], known[&"a"], circuit, &"a"))
	var ports := FeagiCore.requests.ports
	_check(not ports._ports_differ(circuit, {"inputs": ["a"], "outputs": []}), "the same inputs need no redraw")
	_check(not ports._ports_differ(circuit, {"inputs": ["a", "gone"]}), "nor does one that BV does not know")
	_check(ports._ports_differ(circuit, {"inputs": ["a", "b"]}), "an input that FEAGI added is noticed")
	_check(ports._ports_differ(circuit, {"inputs": [], "outputs": []}), "and one that it dropped")
	known.erase(&"a")
	known.erase(&"b")
