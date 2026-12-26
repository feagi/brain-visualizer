shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 0; // takes back the mark of an area behind it
// The back wall of a circuit's space. Seen from the front only: from behind, it does not hide the areas.

uniform vec3 wall_color : source_color = vec3(0.33);
uniform vec3 edge_color : source_color = vec3(0.55);

void fragment() {
	vec2 to_edge = vec2(0.5) - abs(UV - vec2(0.5));
	vec2 near = vec2(1.0) - smoothstep(vec2(0.5), vec2(1.5), to_edge / max(fwidth(UV), vec2(1e-6)));
	vec3 color = wall_color * mix(1.12, 0.82, UV.y); // lighter toward the top
	ALBEDO = mix(color, edge_color, max(near.x, near.y));
}
