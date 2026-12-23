shader_type spatial;
// The part of UI_BrainMonitor_MappingPulse that a see-through area is painted over. Such areas leave no depth, only a mark in the stencil.
// The lines have left theirs, so only the front line is drawn again. Third pass of the same mesh.
render_mode unshaded, cull_back, blend_mix, depth_draw_never, skip_vertex_transform;
stencil_mode read, compare_equal, 1;

#define HIDDEN
#define VEILED
#include "UI_BrainMonitor_MappingPulseBody.gdshaderinc"
