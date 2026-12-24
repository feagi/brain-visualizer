shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The small mark over an input or output area: two chevrons that point into the area or out of it.
// It always faces the viewer and stays between min_px and max_px, however big the area is.

uniform vec3 color : source_color = vec3(1.0);
uniform vec3 color_out : source_color = vec3(1.0); // the upper chevron of an area that is both
uniform vec2 way = vec2(-1.0); // of the lower and the upper chevron: -1 down into the area, 1 up out of it
uniform float size = 2.0; // in the units of the scene
uniform float min_px = 11.0;
uniform float max_px = 26.0;

varying vec2 p;

void vertex() {
	p = VERTEX.xy * 2.0;
	vec4 view = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / max((PROJECTION_MATRIX * view).w, 1e-4);
	float side = clamp(size * unit_px, min_px, max_px) / unit_px;
	view.xy += vec2(p.x, p.y + 1.35) * side * 0.5; // stands on its point
	POSITION = PROJECTION_MATRIX * view;
}

float chevron(vec2 at, float dir) {
	at.y *= dir;
	return abs(at.y + abs(at.x) * 0.55 - 0.18) - 0.13;
}

void fragment() {
	float lower = max(chevron(p - vec2(0.0, -0.42), way.x), abs(p.x) - 0.72);
	float upper = max(chevron(p - vec2(0.0, 0.42), way.y), abs(p.x) - 0.72);
	float px = max(fwidth(p.x), 1e-4);
	ALBEDO = p.y > 0.0 ? color_out : color;
	ALPHA = 1.0 - smoothstep(-0.5 * px, 0.7 * px, min(lower, upper));
}
