shader_type spatial;
// Mapping tube: one MultiMesh instance per curve, bent into a quadratic Bezier (or a circle for a
// recursive loop) in the vertex stage. Opaque and unshaded at every mapping count. Dashes use discard.
//
// Instance transform columns (read back from MODEL_MATRIX, so the node above must be an identity transform):
//   [0] = P0 start   [1] = P1 control   [2] = P2 end   [3] = (length, radius, 0)
//   A recursive loop uses [0] = ring centre and [1] = (ring radius, ring height, 0).
// INSTANCE_CUSTOM = (style, seed, anim frequency scale, 0). COLOR = line colour.
// style: 0 solid, 1 plastic dashes, 2 electric arc, 3 loop, 4 plastic loop.
render_mode unshaded, cull_disabled, skip_vertex_transform;

varying vec3 v_col;
varying float v_t;
varying flat float v_style;
varying flat float v_dashes;
varying float v_flick;

vec3 bez(vec3 a, vec3 b, vec3 c, float t) {
	float u = 1.0 - t;
	return u * u * a + 2.0 * u * t * b + t * t * c;
}

vec3 bez_tan(vec3 a, vec3 b, vec3 c, float t) {
	return 2.0 * (1.0 - t) * (b - a) + 2.0 * t * (c - b);
}

void vertex() {
	vec3 p0 = MODEL_MATRIX[0].xyz;
	vec3 p1 = MODEL_MATRIX[1].xyz;
	vec3 p2 = MODEL_MATRIX[2].xyz;
	vec3 ex = MODEL_MATRIX[3].xyz;
	float style = INSTANCE_CUSTOM.x;
	float seed = INSTANCE_CUSTOM.y;
	float fscale = INSTANCE_CUSTOM.z;
	float t = clamp(VERTEX.z, 0.0, 1.0);
	vec2 ring = VERTEX.xy;

	vec3 c;
	vec3 tn;
	if (style > 2.5) {
		float ang = t * TAU;
		c = p0 + vec3(cos(ang) * p1.x, p1.y, sin(ang) * p1.x);
		tn = vec3(-sin(ang), 0.0, cos(ang));
	} else {
		c = bez(p0, p1, p2, t);
		tn = bez_tan(p0, p1, p2, t);
	}
	float tl = length(tn);
	tn = tl > 0.0001 ? tn / tl : vec3(0.0, 1.0, 0.0);
	vec3 upref = abs(tn.y) > 0.9 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(upref, tn));
	vec3 up = cross(tn, right);

	v_flick = 1.0;
	if (style > 1.5 && style < 2.5) {
		float jit = max(0.35, ex.x * 0.03) * smoothstep(0.0, 0.06, t) * smoothstep(1.0, 0.94, t);
		float phase = seed + TIME * 3.5 * fscale + t * TAU;
		float nx = sin(phase * 2.7 + t * 11.3);
		float ny = cos(phase * 3.9 + t * 8.1);
		float nz = sin(phase * 4.3 + t * 6.7);
		c += (right * nx + up * ny) * jit + tn * nz * jit * 0.15;
		v_flick = 0.7 + 0.3 * sin(TIME * 9.0 * fscale + t * 40.0 + seed);
	}

	vec3 w = c + (right * ring.x + up * ring.y) * ex.y;
	v_t = t;
	v_style = style;
	v_col = COLOR.rgb;
	v_dashes = style > 3.5 ? max(6.0, floor(ex.x / 2.0)) : max(4.0, floor(ex.x / 2.5));
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec3 col = v_col;
	if ((v_style > 0.5 && v_style < 1.5) || v_style > 3.5) {
		if (fract(v_t * v_dashes) > 0.5) {
			discard;
		}
		float wc = fract(TIME * 0.35);
		float d = abs(v_t - wc);
		d = min(d, 1.0 - d);
		float inten = max(0.0, cos(clamp(d * 3.0, 0.0, 1.5708)));
		col *= 0.7 + 0.5 * inten;
	}
	col *= v_flick;
	ALBEDO = col;
}
