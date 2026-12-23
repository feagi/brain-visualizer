// The body of UI_BrainMonitor_MappingPulse and UI_BrainMonitor_MappingPulseHidden.
#include "UI_BrainMonitor_MappingShared.gdshaderinc"

#ifdef HIDDEN
uniform float hidden_opacity = 0.35;
#endif

uniform float head_px = 5.2;
uniform float streak_px = 46.0;

varying float v_along;
varying flat vec4 v_col;

void vertex() {
	bool loop = INSTANCE_CUSTOM.y > 0.5;
	float bundle = floor(INSTANCE_CUSTOM.w * 0.5 + 0.25);
	bool quiet = INSTANCE_CUSTOM.w - bundle * 2.0 > 0.5; // one small streak instead of three
	Line l = make_line(MODEL_MATRIX, loop, bundle);
	float travel = max(INSTANCE_CUSTOM.x, 0.01);
	float cycle = travel * 1.15;
	float age = mod(TIME + INSTANCE_CUSTOM.z - UV.x * cycle / 3.0 + cycle * 4.0, cycle);
	float t_end = curve_end(l);
	float head = clamp(age / travel, 0.0, 1.0) * t_end;
	vec3 at_head = curve_at(l, head);
	float px = px_per_unit(at_head, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
	float reach = min(streak_px / px / max(length(curve_slope(l, head)), 1e-4), 0.22);
	float t = max(head - reach * (1.0 - VERTEX.z), 0.0);

	vec3 c = curve_at(l, t);
	vec3 along = curve_slope(l, t);
	along = length(along) > 1e-4 ? normalize(along) : vec3(0.0, 1.0, 0.0);
	vec3 right;
	vec3 up;
	side_axes(along, right, up);
	float width = head_px * 0.5 / px * mix(0.55, 1.0, VERTEX.z) * step(age, travel) * (quiet ? 0.62 * step(UV.x, 0.5) : 1.0);
	vec3 w = c + (right * VERTEX.x + up * VERTEX.y) * width;
	v_along = VERTEX.z;
	v_col = COLOR;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
#ifdef VEILED
	POSITION.z += 0.00002 * POSITION.w; // the same place as before, but not lost to rounding
#endif
}

void fragment() {
	ALBEDO = mix(v_col.rgb, mix(v_col.rgb, vec3(1.0), 0.82), smoothstep(0.72, 0.95, v_along));
	ALPHA = v_col.a * smoothstep(0.0, 0.55, v_along);
#ifdef HIDDEN
	ALPHA *= hidden_opacity;
#endif
}
