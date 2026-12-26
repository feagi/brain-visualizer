shader_type spatial;
// The colored lip along the front of a floor for inputs or outputs, and the small chevrons behind it.
// The lip never gets thinner than a few pixels, so inputs and outputs can be told apart from far away.
// UV.x: 1 for points that move back when the lip widens. UV.y: 1 for points that rise.
render_mode unshaded, cull_disabled;
stencil_mode write, compare_always, 0; // takes back the mark of an area behind it

uniform vec3 color : source_color = vec3(1.0);
uniform float min_px = 3.5;
uniform float max_depth = 1.0;

varying flat float v_light;

void vertex() {
	float depth = PROJECTION_MATRIX[3][3] > 0.5 ? 1.0 : max(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z, 1e-3);
	float unit = depth / (VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]));
	VERTEX.z -= UV.x * min(min_px * unit, max_depth);
	VERTEX.y += UV.y * min(min_px * 0.7 * unit, max_depth * 0.6);
	v_light = COLOR.r;
}

void fragment() {
	ALBEDO = color * v_light;
}
