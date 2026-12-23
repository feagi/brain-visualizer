shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden

#define AREA_SOLID
#include "res://addons/UI_BrainMonitor/Style/CircuitInside.gdshaderinc"
