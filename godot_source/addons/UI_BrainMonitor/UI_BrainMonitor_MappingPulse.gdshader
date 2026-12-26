shader_type spatial;
// Firing on its way along a mapping line: short streaks with a near-white head, green when the mapping excites and red when it inhibits. One MultiMesh instance per curve; the
// mesh holds three streaks (UV.x = index), each a tube along z from tail (0) to head (1).
// INSTANCE_CUSTOM = (travel seconds; loop: 0 or 1; seed; twice the bundle, plus 1 for a quiet line). COLOR = streak colour (linear).
render_mode unshaded, blend_mix, cull_back, depth_draw_never, skip_vertex_transform;

#include "UI_BrainMonitor_MappingPulseBody.gdshaderinc"
