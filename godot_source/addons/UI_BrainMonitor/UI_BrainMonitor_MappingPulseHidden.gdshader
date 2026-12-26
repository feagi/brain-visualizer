shader_type spatial;
// The part of UI_BrainMonitor_MappingPulse that something stands in front of. See UI_BrainMonitor_MappingCurveHidden.
render_mode unshaded, blend_mix, cull_back, depth_draw_never, skip_vertex_transform, depth_test_inverted;
stencil_mode read, compare_equal, 2; // only behind areas, not behind walls and plates

#define HIDDEN
#include "UI_BrainMonitor_MappingPulseBody.gdshaderinc"
