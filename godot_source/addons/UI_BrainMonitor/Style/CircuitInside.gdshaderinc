// All the areas inside one circuit, drawn in one call. Each instance is an area's box; INSTANCE_CUSTOM holds its neuron
// counts (xyz) and whether it is firing (1) and selected (2) in w.

#include "res://addons/UI_BrainMonitor/Style/AreaLook.gdshaderinc"

uniform vec3 area_color : source_color = vec3(0.56);
uniform vec4 edge_color : source_color = vec4(0.8, 0.8, 0.8, 0.6);
uniform vec4 firing_edge_color : source_color = vec4(1.0, 0.47, 0.34, 0.95);
uniform float min_size_px = 2.5; // an area never gets thinner than this on screen

varying vec3 local;
varying vec3 local_normal;
varying float near_face; // 0 on the far walls of a see-through box, see SceneStyle.area_box
varying flat vec3 counts;
varying flat float firing;
varying flat float selected;

void vertex() {
	local = VERTEX;
	local_normal = NORMAL;
#ifdef AREA_SOLID
	near_face = 1.0;
#else
	near_face = UV.x;
#endif
	counts = INSTANCE_CUSTOM.xyz;
	selected = step(1.5, INSTANCE_CUSTOM.w);
	firing = INSTANCE_CUSTOM.w - 2.0 * selected;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	float depth = max((PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).w, 1e-4);
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / depth;
	VERTEX *= max(vec3(1.0), vec3(min_size_px) / max(size * unit_px, vec3(1e-5)));
	POSITION = smaller_in_front(PROJECTION_MATRIX, MODELVIEW_MATRIX * vec4(VERTEX, 1.0), counts.x * counts.y * counts.z);
}

void fragment() {
	vec4 edge = mix(mix(edge_color, firing_edge_color, firing), vec4(1.0), selected);
	vec4 look = area_look(area_color, counts, local, local_normal, near_face > 0.5, 0.35,
			edge, mix(1.25, 2.0, max(firing, selected)), mix(0.25, 0.5, selected));
	ALBEDO = look.rgb;
#ifndef AREA_SOLID
	ALPHA = look.a;
#endif
}
