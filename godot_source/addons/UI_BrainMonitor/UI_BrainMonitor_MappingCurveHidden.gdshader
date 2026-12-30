shader_type spatial;
// The part of a mapping line that a solid area stands in front of: the same line, fainter, so that it can be followed
// from end to end. The second pass of UI_BrainMonitor_MappingCurve and UI_BrainMonitor_MappingCurveQuiet.
render_mode unshaded, cull_back, blend_mix, depth_draw_never, skip_vertex_transform, depth_test_inverted;
stencil_mode read, compare_equal, 2; // only behind areas, not behind walls and plates

#define QUIET
#include "UI_BrainMonitor_MappingCurveBody.gdshaderinc"
