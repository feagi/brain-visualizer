extends RefCounted
## An area that grows takes its connections along.


static func run() -> int:
	var area := CustomCorticalArea.new(&"a", &"A", Vector3i(4, 4, 1), null)
	area._incoming_synapse_count = 384
	area._outgoing_synapse_count = 136
	var failed := 0
	failed += _check("ten times as deep, ten times the synapses", FEAGIRequests.synapses_added([area], {"cortical_dimensions": [4, 4, 10]}) == 520 * 9)
	failed += _check("two neurons per voxel, twice the synapses", FEAGIRequests.synapses_added([area], {"cortical_neuron_per_vox_count": 2}) == 520)
	failed += _check("smaller is always possible", FEAGIRequests.synapses_added([area], {"cortical_dimensions": [1, 1, 1]}) < 0)
	failed += _check("another setting adds none", FEAGIRequests.synapses_added([area], {"neuron_fire_threshold": 5}) == 0)
	failed += _check("each of several counts", FEAGIRequests.synapses_added([area, area], {"cortical_dimensions": [4, 4, 2]}) == 1040)
	return 1 if failed > 0 else 0


static func _check(what: String, ok: bool) -> int:
	print("%s: %s" % ["ok" if ok else "FAIL", what])
	return 0 if ok else 1
