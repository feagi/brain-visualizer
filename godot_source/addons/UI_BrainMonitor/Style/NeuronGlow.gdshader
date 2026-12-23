shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The small red spill around a firing voxel. Drawn as the second pass of NeuronFiring: one face of the cube becomes a
// camera-facing disc and the other five collapse. Blended, not added: overlapping discs stay red instead of burning to yellow.

uniform vec3 glow_color : source_color = vec3(1.0, 0.16, 0.06);
uniform float strength : hint_range(0.0, 1.0) = 0.55; // for a neuron firing alone
uniform float spread = 1.7;
uniform float min_size_px = 9.0;

varying vec2 disc;
varying float alone; // 1 for a neuron firing alone, less as more of its area fires, so many do not add up to a red fog

void vertex() {
	disc = sign(VERTEX.xy);
	alone = inversesqrt(1.0 + INSTANCE_CUSTOM.x / 40.0);
	vec3 half_size = abs(VERTEX) * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / max((PROJECTION_MATRIX * vec4(center, 1.0)).w, 1e-4);
	vec2 radius = max(half_size.xy + vec2(min(half_size.x, half_size.y)) * (spread - 1.0) * 2.0, vec2(min_size_px * 0.5 / max(unit_px, 1e-6)));
	center -= normalize(center) * min(0.3, length(center) * 0.5); // behind the voxels (NeuronFiring pulls those 0.6)
	POSITION = NORMAL.z > 0.5 ? PROJECTION_MATRIX * vec4(center + vec3(disc * radius, 0.0), 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	float falloff = pow(max(1.0 - length(disc), 0.0), 2.2);
	ALBEDO = glow_color;
	ALPHA = falloff * strength * alone;
}
