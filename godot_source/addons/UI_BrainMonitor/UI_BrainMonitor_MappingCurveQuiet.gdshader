shader_type spatial;
// The mapping line for connections nobody asks about while many are drawn: thin and see-through, so that a bundle
// shows how many lines run in it. See UI_BrainMonitor_MappingCurve.
render_mode unshaded, cull_back, blend_mix, depth_draw_never, skip_vertex_transform;

#define QUIET
#include "UI_BrainMonitor_MappingCurveBody.gdshaderinc"
