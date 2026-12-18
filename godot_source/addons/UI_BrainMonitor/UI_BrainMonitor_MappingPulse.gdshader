shader_type spatial;
// Travelling pulses for mapping curves. One MultiMesh instance per curve; the mesh holds three spheres
// (UV.x = pulse index). Position is computed from TIME on the same Bezier (or loop) as the tube.
// Instance transform columns as in UI_BrainMonitor_MappingCurve.gdshader.
// INSTANCE_CUSTOM = (travel seconds, phase seed, kind 0 curve / 1 loop, 0). COLOR = pulse colour.
// Size follows camera distance with the same constants as the old per-node pulses.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float dist_ref = 50.0;
uniform float min_scale = 0.7;
uniform float max_scale = 5.0;

varying vec4 v_col;

vec3 bez(vec3 a, vec3 b, vec3 c, float t) {
	float u = 1.0 - t;
	return u * u * a + 2.0 * u * t * b + t * t * c;
}

void vertex() {
	vec3 p0 = MODEL_MATRIX[0].xyz;
	vec3 p1 = MODEL_MATRIX[1].xyz;
	vec3 p2 = MODEL_MATRIX[2].xyz;
	float travel = max(INSTANCE_CUSTOM.x, 0.01);
	float seed = INSTANCE_CUSTOM.y;
	bool is_loop = INSTANCE_CUSTOM.z > 0.5;
	float idx = UV.x;
	float step_delay = is_loop ? 1.0 : 0.5;
	float pause = is_loop ? 0.2 : 0.3;
	float radius = is_loop ? 0.25 : 0.3;
	float cycle = travel + pause;
	float shown = (is_loop && idx > 1.5) ? 0.0 : 1.0;
	float age = mod(TIME + seed - idx * step_delay + cycle * 4.0, cycle);
	float prog = clamp(age / travel, 0.0, 1.0);
	vec3 c;
	if (is_loop) {
		float ang = prog * TAU;
		c = p0 + vec3(cos(ang) * p1.x, p1.y, sin(ang) * p1.x);
	} else {
		c = bez(p0, p1, p2, prog);
	}
	float s = clamp(distance(CAMERA_POSITION_WORLD, c) / dist_ref, min_scale, max_scale) * radius * shown;
	vec3 w = c + VERTEX * s;
	v_col = COLOR;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	ALBEDO = v_col.rgb * (1.4 + 0.4 * sin(TIME * 10.0));
	ALPHA = v_col.a;
}
