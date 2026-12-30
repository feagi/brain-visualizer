shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden
// A firing neuron: a flat red voxel, as large as the neuron. The deeper its layer, the darker, so the colour layers of a
// camera tell apart. Nothing around it turns red, so the red in an area
// is the share of it that fires. Only a neuron firing (nearly) alone is kept at a few pixels, so it can be seen from far
// away. The more fire in the same area, the less each is enlarged.

#define PULL_SHARE 1.0
#include "res://addons/UI_BrainMonitor/Style/NeuronFiring.gdshaderinc"

void fragment() {
	ALBEDO = hot_color * shade;
}
