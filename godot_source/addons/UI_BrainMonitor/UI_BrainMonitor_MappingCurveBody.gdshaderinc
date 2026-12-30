// The mapping line itself, for UI_BrainMonitor_MappingCurve and UI_BrainMonitor_MappingCurveQuiet.
#include "UI_BrainMonitor_MappingShared.gdshaderinc"

#ifdef QUIET
uniform float opacity = 0.3;
#endif
uniform float width_px = 2.4;
uniform float mark_px = 11.0;

varying float v_px;
varying float v_t;
varying flat vec4 v_col;
varying flat float v_pattern;

void vertex() {
	bool loop = INSTANCE_CUSTOM.y > 0.5;
	Line l = make_line(MODEL_MATRIX, loop, INSTANCE_CUSTOM.w);
	float t_end = curve_end(l);
	vec3 tip = curve_at(l, t_end);
	float tip_px = px_per_unit(tip, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
	float mark = mark_length(l, tip_px, mark_px);
	float t_stop = t_end - 0.8 * mark / max(length(curve_slope(l, t_end)), 1e-4);
	float t = mix(loop ? 0.03 : 0.0, max(t_stop, 0.05), clamp(VERTEX.z, 0.0, 1.0));

	vec3 c = curve_at(l, t);
	vec3 along = curve_slope(l, t);
	along = length(along) > 1e-4 ? normalize(along) : vec3(0.0, 1.0, 0.0);
	vec3 right;
	vec3 up;
	side_axes(along, right, up);
	float px = px_per_unit(c, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
	vec3 w = c + (right * VERTEX.x + up * VERTEX.y) * width_px * 0.5 / px;

	// Distance along the line in screen pixels, measured at the middle of the curve so the pattern is even.
	float middle_px = px_per_unit(curve_at(l, 0.5), VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
	float whole = loop ? l.b.x * TAU : (2.0 * distance(l.a, l.c) + distance(l.a, l.b) + distance(l.b, l.c)) / 3.0 + 2.0 * l.lift;
	v_px = t * whole * middle_px;
	v_t = t;
	v_col = COLOR;
	v_pattern = INSTANCE_CUSTOM.x;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
#ifdef VEILED
	POSITION.z += 0.00002 * POSITION.w; // the same place as before, but not lost to rounding
#endif
}

void fragment() {
	float s = v_px - TIME * 14.0 * step(0.5, v_col.a);
	if (v_pattern > 2.5) {
		if (mod(s, 8.0) > 3.5) { discard; }
	} else if (v_pattern > 1.5) {
		float at = mod(s, 30.0);
		if ((at > 15.0 && at < 20.0) || at > 24.0) { discard; }
	} else if (v_pattern > 0.5) {
		if (mod(s, 19.0) > 12.0) { discard; }
	}
	ALBEDO = v_col.rgb * mix(0.45, 1.0, smoothstep(0.0, 0.9, v_t));
#ifdef QUIET
	ALPHA = opacity;
#endif
#ifdef IN_ORDER
	ALPHA = 1.0;
#endif
}
