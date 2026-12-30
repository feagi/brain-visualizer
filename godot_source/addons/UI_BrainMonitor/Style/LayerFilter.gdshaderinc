// Shows only one layer of an area: the user picked it in the properties. See UI_BrainMonitor_FiringField.isolate.
uniform bool isolating = false;
uniform vec3 area_from;
uniform vec3 area_to;
uniform vec3 layer_from;
uniform vec3 layer_to;

bool within(vec3 at, vec3 from, vec3 to) {
	return all(greaterThanEqual(at, from)) && all(lessThanEqual(at, to));
}

bool in_other_layer(vec3 at) {
	return isolating && within(at, area_from, area_to) && !within(at, layer_from, layer_to);
}

bool in_picked_layer(vec3 at) {
	return isolating && within(at, layer_from, layer_to);
}
