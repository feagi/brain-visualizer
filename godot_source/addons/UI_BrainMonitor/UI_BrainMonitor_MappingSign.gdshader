shader_type spatial;
// Reward (plus) and punishment (minus) on a mapping line: a small light disc that faces the viewer. COLOR.a: 1 for plus.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_always, skip_vertex_transform;

uniform float size_px = 17.0;
uniform vec3 disc_color : source_color = vec3(0.86);
uniform vec3 sign_color : source_color = vec3(0.16);

varying flat float v_plus;

void vertex() {
	vec4 at = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float depth = PROJECTION_MATRIX[3][3] > 0.5 ? 1.0 : max(-at.z, 1e-3);
	float px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / depth;
	at.xy += VERTEX.xy * size_px / px;
	v_plus = COLOR.a;
	VERTEX = at.xyz;
	POSITION = PROJECTION_MATRIX * at;
	POSITION.z += 0.0004 * POSITION.w; // in front of its own line
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	if (dot(p, p) > 1.0) { discard; }
	bool across = abs(p.x) < 0.58 && abs(p.y) < 0.14;
	bool upright = abs(p.y) < 0.58 && abs(p.x) < 0.14 && v_plus > 0.5;
	ALBEDO = across || upright ? sign_color : disc_color;
	ALPHA = 1.0; // drawn in the order of render_priority, like its line
}
