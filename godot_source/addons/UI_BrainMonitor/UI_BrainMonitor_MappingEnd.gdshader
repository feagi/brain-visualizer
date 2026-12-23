shader_type spatial;
// The mark where a mapping line reaches its area: an arrow, or a flat bar when the mapping inhibits.
// One MultiMesh instance per line; the mesh holds both marks (UV.x: 0 arrow, 1 bar).
// INSTANCE_CUSTOM = (size, 1 for full; loop: 0 or 1; seed; twice the bundle, plus 1 for the bar). COLOR = line colour (linear).
render_mode unshaded, cull_disabled, blend_mix, depth_draw_always, skip_vertex_transform;

#define IN_ORDER

#include "UI_BrainMonitor_MappingEndBody.gdshaderinc"
