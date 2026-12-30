shader_type spatial;
// A core or memory area (power, death, fatigue, ...): a gray block like any other area, with a symbol on its sides and top.
// The symbol and the outline light up while the area fires. The numbers of the symbols are in UI_BrainMonitor_SpecialArea.
render_mode unshaded, cull_back;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden

#define AREA_SOLID
#include "res://addons/UI_BrainMonitor/Style/AreaLook.gdshaderinc"

uniform vec3 area_color : source_color = vec3(0.56);
uniform vec4 edge_color : source_color = vec4(0.70, 0.70, 0.70, 0.6);
uniform vec4 firing_edge_color : source_color = vec4(1.0, 0.47, 0.34, 0.95);
uniform vec3 firing_color : source_color = vec3(1.0, 0.16, 0.10);
uniform vec3 symbol_color : source_color = vec3(0.17);
uniform int symbol = 0;
uniform float activity : hint_range(0.0, 1.0) = 0.0;
uniform float edge_px = 1.25;

varying vec3 v_p;
varying vec3 v_n;

void vertex() {
	v_p = VERTEX;
	v_n = NORMAL;
}

float box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float line(vec2 p, vec2 a, vec2 b, float w) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - w;
}

// Distance to the symbol. p runs from -1 to 1 across the face, y up.
float symbol_at(vec2 p) {
	const float w = 0.075;
	vec2 m = vec2(abs(p.x), p.y);
	if (symbol == 1) { // power: an open ring with a stroke in the gap
		float ring = abs(length(p + vec2(0.0, 0.05)) - 0.46) - w;
		ring = max(ring, -box(p - vec2(0.0, 0.5), vec2(0.21, 0.3)));
		return min(ring, line(p, vec2(0.0, 0.60), vec2(0.0, 0.08), w));
	}
	if (symbol == 2) { // death: skull
		float head = min(length(p - vec2(0.0, 0.12)) - 0.48, box(p - vec2(0.0, -0.36), vec2(0.24, 0.20)) - 0.04);
		float holes = min(length(m - vec2(0.20, 0.08)) - 0.135, line(m, vec2(0.0, -0.13), vec2(0.03, -0.20), 0.035));
		holes = min(holes, box(m - vec2(0.09, -0.52), vec2(0.022, 0.11)));
		return max(head, -holes);
	}
	if (symbol == 3) { // fatigue: battery running low
		float shell = abs(box(p + vec2(0.06, 0.0), vec2(0.50, 0.27)) - 0.02) - 0.055;
		float knob = box(p - vec2(0.61, 0.0), vec2(0.05, 0.11));
		return min(min(shell, knob), box(p + vec2(0.38, 0.0), vec2(0.07, 0.15)));
	}
	if (symbol == 4 || symbol == 5) { // pain: a frowning face, pleasure: a smiling one
		float ring = abs(length(p) - 0.56) - 0.06;
		float eyes = length(m - vec2(0.21, 0.17)) - 0.085;
		vec2 q = symbol == 4 ? vec2(p.x, -(p.y + 0.40)) : vec2(p.x, p.y - 0.02);
		float mouth = max(abs(length(q) - (symbol == 4 ? 0.25 : 0.31)) - 0.055, q.y + (symbol == 4 ? 0.06 : 0.10));
		return min(min(ring, eyes), mouth);
	}
	if (symbol == 6) { // fear: exclamation mark
		return min(line(p, vec2(0.0, 0.50), vec2(0.0, -0.12), 0.10), length(p - vec2(0.0, -0.46)) - 0.12);
	}
	if (symbol == 7) { // hope: rising sun
		float sun = max(length(p + vec2(0.0, 0.30)) - 0.27, -(p.y + 0.30));
		float rays = min(line(m, vec2(0.0, 0.14), vec2(0.0, 0.42), w), line(m, vec2(0.31, 0.01), vec2(0.51, 0.21), w));
		return min(min(sun, rays), box(p + vec2(0.0, 0.42), vec2(0.58, 0.05)));
	}
	if (symbol == 8) { // modulator: dial between two marks
		float dial = abs(length(p) - 0.42) - w;
		return min(dial, line(p, vec2(0.0), vec2(0.24, 0.24), w));
	}
	if (symbol == 9) { // health: heart
		vec2 q = vec2(m.x, p.y + 0.42) / 0.86;
		float heart = q.x + q.y > 1.0 ? length(q - vec2(0.25, 0.75)) - sqrt(2.0) / 4.0
				: sqrt(min(dot(q - vec2(0.0, 1.0), q - vec2(0.0, 1.0)), dot(q - 0.5 * max(q.x + q.y, 0.0), q - 0.5 * max(q.x + q.y, 0.0)))) * sign(q.x - q.y);
		return heart * 0.86;
	}
	if (symbol == 10) { // energy: bolt
		vec2 bolt[6] = {vec2(0.14, 0.60), vec2(-0.36, -0.08), vec2(-0.05, -0.08), vec2(-0.14, -0.60), vec2(0.36, 0.08), vec2(0.05, 0.08)};
		float d = 9.0;
		float side = 1.0;
		vec2 b = bolt[5];
		for (int i = 0; i < 6; i++) {
			vec2 a = bolt[i];
			vec2 e = b - a;
			vec2 v = p - a;
			vec2 off = v - e * clamp(dot(v, e) / dot(e, e), 0.0, 1.0);
			d = min(d, dot(off, off));
			bvec3 c = bvec3(p.y >= a.y, p.y < b.y, e.x * v.y > e.y * v.x);
			if (all(c) || all(not(c))) { side = -side; }
			b = a;
		}
		return side * sqrt(d);
	}
	if (symbol == 11) { // status: pulse
		float a = min(line(p, vec2(-0.60, 0.0), vec2(-0.26, 0.0), w), line(p, vec2(-0.26, 0.0), vec2(-0.08, 0.42), w));
		float b = min(line(p, vec2(-0.08, 0.42), vec2(0.14, -0.42), w), line(p, vec2(0.14, -0.42), vec2(0.28, 0.0), w));
		return min(min(a, b), line(p, vec2(0.28, 0.0), vec2(0.60, 0.0), w));
	}
	if (symbol == 12) { // memory: a chip
		float body = abs(box(p, vec2(0.33)) - 0.02) - 0.055;
		vec2 a = abs(p);
		float pins = min(box(vec2(abs(a.x - 0.19), a.y) - vec2(0.0, 0.52), vec2(0.045, 0.10)), box(vec2(a.x, abs(a.y - 0.19)) - vec2(0.52, 0.0), vec2(0.10, 0.045)));
		return min(min(body, pins), box(p, vec2(0.13)));
	}
	return 1.0;
}

void fragment() {
	vec4 edge = mix(edge_color, firing_edge_color, activity);
	vec4 look = area_look(area_color, vec3(1.0), v_p, v_n, true, 1.0, edge, edge_px * (1.0 + activity * 0.6), 0.25);
	vec3 color = look.rgb;
	if (v_n.y > -0.5) {
		vec2 face = v_n.y > 0.5 ? vec2(v_p.x, -v_p.z) : abs(v_n.z) > 0.5 ? vec2(v_p.x * sign(v_n.z), v_p.y) : vec2(-v_p.z * sign(v_n.x), v_p.y);
		face *= 2.0;
		float d = symbol_at(face);
		float px = max(length(fwidth(face)) * 0.7, 1e-5);
		float ink = 1.0 - smoothstep(-px * 0.5, px * 0.5, d);
		color = mix(color, mix(symbol_color, firing_color, activity), ink);
	}
	ALBEDO = color;
}
