shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 1; // where it is painted over a mapping line, the line is drawn again: UI_BrainMonitor_MappingCurveVeiled

#include "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/AreaBox.gdshaderinc"
