shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
// Soft contact shadow around a circuit's base, on the floor.

uniform vec2 half_size = vec2(10.0); // of the base
uniform float reach = 40.0; // how far the shadow runs past it
uniform float strength : hint_range(0.0, 1.0) = 0.5;

varying vec2 place;

void vertex() {
	place = VERTEX.xz;
}

void fragment() {
	float away = length(max(abs(place) - half_size, vec2(0.0))) / reach;
	float fade = max(1.0 - away, 0.0);
	ALBEDO = vec3(0.0);
	ALPHA = strength * fade * fade;
}
