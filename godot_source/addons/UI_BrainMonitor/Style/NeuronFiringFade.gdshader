shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_back, shadows_disabled;
// Neurons that stopped firing together, on their way out. A large area that goes from red to its light grey at once is a
// flash, and flashes can cause seizures. See UI_BrainMonitor_FiringField. They sit behind the neurons that still fire.

uniform float strength : hint_range(0.0, 1.0) = 1.0;
#define PULL_SHARE 0.9
#define PICKED_LAYER_IN_FRONT
#include "res://addons/UI_BrainMonitor/Style/NeuronFiring.gdshaderinc"

void fragment() {
	ALBEDO = hot_color * shade;
	ALPHA = strength;
}
