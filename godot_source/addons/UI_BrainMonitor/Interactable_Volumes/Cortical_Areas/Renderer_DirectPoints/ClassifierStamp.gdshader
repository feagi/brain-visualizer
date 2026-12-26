shader_type spatial;
// A classifier: a gray block like any other area, narrower at one end, with one band per step of its temporal depth.
render_mode unshaded, cull_back;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden

#define AREA_SOLID
#include "res://addons/UI_BrainMonitor/Style/AreaLook.gdshaderinc"

uniform vec3 area_color : source_color = vec3(0.56);
uniform vec4 edge_color : source_color = vec4(0.70, 0.70, 0.70, 0.6);
uniform vec4 firing_edge_color : source_color = vec4(1.0, 0.47, 0.34, 0.95);
uniform vec3 firing_color : source_color = vec3(1.0, 0.13, 0.08);
uniform float class_count = 1.0;
uniform float chamfer = 0.16;
uniform float activity : hint_range(0.0, 1.0) = 0.0;
uniform float edge_px = 1.25;

varying vec3 v_p;
varying vec3 v_n;

void vertex() {
	v_p = VERTEX;
	v_n = NORMAL;
	VERTEX.xy *= 1.0 - chamfer * (0.5 - VERTEX.z);
}

void fragment() {
	float bands = max(class_count, 1.0);
	float at = clamp(v_p.z + 0.5, 0.0, 0.99999) * bands;
	vec3 base = area_color * (mod(floor(at), 2.0) < 0.5 ? 1.0 : 0.72);
	base = mix(base, firing_color, activity * (0.25 + 0.55 * exp(-pow((fract(TIME * 1.1) * 1.4 - 0.2 - at / bands) * 4.0, 2.0))));
	vec4 edge = mix(edge_color, firing_edge_color, activity);
	ALBEDO = area_look(base, vec3(1.0), v_p, v_n, true, 1.0, edge, edge_px, 0.25).rgb;
}
