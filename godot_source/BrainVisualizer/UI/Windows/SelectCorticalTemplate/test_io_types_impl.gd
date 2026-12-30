extends RefCounted


static func run() -> bool:
	var vision := {"id": "iimg", "name": "Simple Vision", "is_input": true, "metadata": {}}
	var motor := {"id": "omot", "name": "Rotary Motor", "is_input": false, "metadata": {}}
	var text := {"id": "iten", "name": "Text Input (English)", "is_input": true, "metadata": {}}
	var ok: bool = IOTypes.finds("webcam", vision) and IOTypes.finds("VIS", vision) and IOTypes.finds("vision simple", vision)
	ok = ok and IOTypes.finds("", vision) and not IOTypes.finds("vision", motor) and not IOTypes.finds("ision", vision)
	ok = ok and IOTypes.finds("wheel", motor) and IOTypes.finds("output motor", motor) and not IOTypes.finds("input motor", motor)
	ok = ok and IOTypes.finds("eng", text) and not IOTypes.finds("webcam motor", vision)
	var eye := {"id": "isvi", "name": "Segmented Vision", "is_input": true, "metadata": {}}
	var kinds: Array[Dictionary] = [motor, eye, vision]
	ok = ok and IOTypes.best_first("cam", kinds) == ([vision, eye] as Array[Dictionary]) and IOTypes.best_first("seg", kinds) == ([eye] as Array[Dictionary])
	return ok
