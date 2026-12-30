shader_type spatial;
// Mapping line: one MultiMesh instance per curve, bent in the vertex stage. The same width on screen at any distance, and
// brighter toward the area it ends in.
// INSTANCE_CUSTOM = (pattern: 0 solid, 1 dashed, 2 dash and dot, 3 dotted; loop: 0 or 1; seed; bundle: 0 for none).
// COLOR = line colour (linear). COLOR.a: 1 when the pattern moves along the line (plastic).
// See-through only by name: its hidden part has to be drawn before it, against the areas alone. See _add_hidden_passes in UI_BrainMonitor_MappingCurveRenderer.gd.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_always, skip_vertex_transform;

#define IN_ORDER

#include "UI_BrainMonitor_MappingCurveBody.gdshaderinc"
