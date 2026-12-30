// The body of UI_BrainMonitor_MappingEnd and UI_BrainMonitor_MappingEndHidden.
#include "UI_BrainMonitor_MappingShared.gdshaderinc"

#ifdef HIDDEN
uniform float hidden_opacity = 0.35;
#endif

uniform float mark_px = 11.0;

varying flat vec3 v_col;

void vertex() {
	bool loop = INSTANCE_CUSTOM.y > 0.5;
	float bundle = floor(INSTANCE_CUSTOM.w * 0.5 + 0.25);
	bool bar = INSTANCE_CUSTOM.w - bundle * 2.0 > 0.5;
	Line l = make_line(MODEL_MATRIX, loop, bundle);
	float t_end = curve_end(l);
	vec3 tip = curve_at(l, t_end);
	vec3 along = curve_slope(l, t_end);
	along = length(along) > 1e-4 ? normalize(along) : vec3(0.0, 1.0, 0.0);
	vec3 right;
	vec3 up;
	side_axes(along, right, up);
	float px = px_per_unit(tip, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
	float size = mark_length(l, px, mark_px * INSTANCE_CUSTOM.x);
	float shown = (UV.x > 0.5) == bar ? 1.0 : 0.0;
	vec3 w = tip + ((right * VERTEX.x + up * VERTEX.y) + along * VERTEX.z) * size * shown;
	v_col = COLOR.rgb;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
#ifdef VEILED
	POSITION.z += 0.00002 * POSITION.w; // the same place as before, but not lost to rounding
#endif
}

void fragment() {
	ALBEDO = v_col;
#ifdef HIDDEN
	ALPHA = hidden_opacity;
#endif
#ifdef IN_ORDER
	ALPHA = 1.0;
#endif
}
