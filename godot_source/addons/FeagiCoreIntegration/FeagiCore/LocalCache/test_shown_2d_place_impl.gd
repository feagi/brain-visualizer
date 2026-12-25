extends RefCounted


static func run() -> int:
	var failed := 0
	var area := CustomCorticalArea.new(&"a", &"A", Vector3i.ONE, null)
	area.FEAGI_change_coordinates_2D(Vector2i(5, 5))
	area.show_in_2D_place(Vector2i(100, 0))
	area.FEAGI_change_coordinates_2D(Vector2i(5, 5))
	failed += _check("the old place read again changes nothing", area.coordinates_2D == Vector2i(100, 0))
	area.show_in_2D_place(Vector2i(200, 0))
	area.FEAGI_change_coordinates_2D(Vector2i(5, 5))
	failed += _check("nor after it was shown elsewhere twice", area.coordinates_2D == Vector2i(200, 0))
	area.FEAGI_change_coordinates_2D(Vector2i(7, 7))
	failed += _check("a new place counts", area.coordinates_2D == Vector2i(7, 7))
	area.show_in_2D_place(Vector2i(100, 0))
	area.FEAGI_change_coordinates_2D(Vector2i(100, 0)) # FEAGI took it over
	area.FEAGI_change_coordinates_2D(Vector2i(7, 7))
	failed += _check("once FEAGI has it, the old place is a new one", area.coordinates_2D == Vector2i(7, 7))
	return 1 if failed > 0 else 0


static func _check(what: String, ok: bool) -> int:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	return 0 if ok else 1
