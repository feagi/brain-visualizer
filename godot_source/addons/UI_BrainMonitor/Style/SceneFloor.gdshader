shader_type spatial;
render_mode unshaded, depth_draw_never, cull_back, shadows_disabled;
// Floor grid under the brain. Lines get finer as the camera comes closer, and the floor fades out into the backdrop.

uniform vec3 floor_color : source_color = vec3(0.37);
uniform vec3 line_color : source_color = vec3(0.62);
uniform float line_strength : hint_range(0.0, 1.0) = 0.16;
uniform vec2 center_xz = vec2(0.0);
uniform float fade_radius = 1000.0;

varying vec2 world_xz;

float grid(float spacing) {
	vec2 cell = world_xz / spacing;
	vec2 pixel = fwidth(cell);
	vec2 dist = abs(fract(cell - 0.5) - 0.5) / max(pixel, vec2(1e-6));
	float line = 1.0 - min(min(dist.x, dist.y), 1.0);
	return line * (1.0 - smoothstep(0.08, 0.4, max(pixel.x, pixel.y)));
}

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float r = length(world_xz - center_xz) / fade_radius;
	float lines = max(max(grid(1000.0), grid(100.0)), grid(10.0) * 0.6);
	ALBEDO = mix(floor_color, line_color, lines * line_strength * 2.0);
	ALPHA = exp(-r * r * 1.4);
}
