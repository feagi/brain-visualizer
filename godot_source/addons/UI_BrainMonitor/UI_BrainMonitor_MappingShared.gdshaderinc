// Shared by the mapping line, its end mark and its firing streak: one quadratic curve (or ring) per instance.
// Instance transform columns (read back from MODEL_MATRIX, so the node above must be an identity transform):
//   [0] = start   [1] = control   [2] = end   [3] = half size of the area at the end, where the line stops
//   A recursive loop uses [0] = ring centre and [1] = (ring radius, ring height, 0).

//
// Lines of a bundle share the middle of their way. Their curve is the bundle's own curve, plus what this line's ends
// are away from the bundle's ends, which fades quickly toward the middle. A line that has to go over something goes up
// steeply, stays up and comes down steeply. Such a line may be a bundle of its own.

uniform sampler2D bundles : filter_nearest, repeat_disable; // two texels each: the bundle's start and end. The first one's w is how much it is lifted.

struct Line {
	vec3 a; // start, control and end of the quadratic curve
	vec3 b;
	vec3 c;
	vec3 half_size;
	vec3 from_a; // the line's own ends, measured from the bundle's
	vec3 from_c;
	float lift;
	bool loop;
};

const float GATHER = 5.0; // how quickly lines join their bundle

Line make_line(mat4 m, bool loop, float bundle) {
	Line l;
	l.a = m[0].xyz;
	l.b = m[1].xyz;
	l.c = m[2].xyz;
	l.half_size = m[3].xyz;
	l.from_a = vec3(0.0);
	l.from_c = vec3(0.0);
	l.lift = 0.0;
	l.loop = loop;
	int index = int(bundle + 0.5);
	if (index > 0 && !loop) {
		int width = textureSize(bundles, 0).x;
		int at = (index - 1) * 2;
		vec4 first = texelFetch(bundles, ivec2(at % width, at / width), 0);
		vec3 start = first.xyz;
		l.lift = first.w;
		vec3 end = texelFetch(bundles, ivec2((at + 1) % width, (at + 1) / width), 0).xyz;
		l.from_a = l.a - start;
		l.from_c = l.c - end;
		l.a = start;
		l.c = end;
	}
	return l;
}

vec3 curve_at(Line l, float t) {
	if (l.loop) {
		float ang = t * TAU;
		return l.a + vec3(cos(ang) * l.b.x, l.b.y, sin(ang) * l.b.x);
	}
	float u = 1.0 - t;
	float s = (2.0 * t - 1.0) * (2.0 * t - 1.0);
	return vec3(0.0, l.lift * (1.0 - s * s * s), 0.0) + u * u * l.a + 2.0 * u * t * l.b + t * t * l.c + pow(u, GATHER) * l.from_a + pow(t, GATHER) * l.from_c;
}

vec3 curve_slope(Line l, float t) {
	if (l.loop) {
		float ang = t * TAU;
		return vec3(-sin(ang), 0.0, cos(ang)) * l.b.x * TAU;
	}
	float u = 1.0 - t;
	float s = 2.0 * t - 1.0;
	return vec3(0.0, -12.0 * l.lift * s * s * s * s * s, 0.0) + 2.0 * u * (l.b - l.a) + 2.0 * t * (l.c - l.b)
			- GATHER * pow(u, GATHER - 1.0) * l.from_a + GATHER * pow(t, GATHER - 1.0) * l.from_c;
}

// Where the curve enters the box of the area it ends in.
float curve_end(Line l) {
	if (l.loop || dot(l.half_size, l.half_size) < 1e-6) {
		return l.loop ? 0.97 : 1.0;
	}
	vec3 target = l.c + l.from_c;
	float outside = 0.3;
	float inside = 1.0;
	for (int i = 0; i < 9; i++) {
		float mid = (outside + inside) * 0.5;
		vec3 d = abs(curve_at(l, mid) - target) - l.half_size;
		if (max(max(d.x, d.y), d.z) < 0.0) {
			inside = mid;
		} else {
			outside = mid;
		}
	}
	return outside;
}

// Pixels per unit of length at a place in the world.
float px_per_unit(vec3 at, mat4 view, mat4 projection, vec2 viewport) {
	float depth = projection[3][3] > 0.5 ? 1.0 : max(-(view * vec4(at, 1.0)).z, 1e-3);
	return viewport.y * 0.5 * abs(projection[1][1]) / depth;
}

// Length of the end mark in units: a fixed size on screen, but never more than a part of its own line.
float mark_length(Line l, float px, float mark_px) {
	float whole = l.loop ? l.b.x * TAU : distance(l.a + l.from_a, l.c + l.from_c) + l.lift;
	return min(mark_px / px, whole * 0.22);
}

void side_axes(vec3 along, out vec3 right, out vec3 up) {
	vec3 upref = abs(along.y) > 0.9 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	right = normalize(cross(upref, along));
	up = cross(along, right);
}
