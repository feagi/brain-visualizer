shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled;
stencil_mode write, compare_always, 1; // where it is painted over a mapping line, the line is drawn again: UI_BrainMonitor_MappingCurveVeiled
// For areas more than one neuron deep, so firing behind the first layer stays visible.

#include "res://addons/UI_BrainMonitor/Style/CircuitInside.gdshaderinc"
