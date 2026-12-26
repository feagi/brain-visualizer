shader_type spatial;
// The part of UI_BrainMonitor_MappingEnd that something stands in front of. See UI_BrainMonitor_MappingCurveHidden.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, skip_vertex_transform, depth_test_inverted;
stencil_mode read, compare_equal, 2; // only behind areas, not behind walls and plates

#define HIDDEN
#include "UI_BrainMonitor_MappingEndBody.gdshaderinc"
