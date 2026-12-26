shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden
// A firing neuron: a flat red voxel, as large as the neuron. The deeper its layer, the darker, so the colour layers of a
// camera tell apart. Nothing around it turns red, so the red in an area
// is the share of it that fires. Only a neuron firing (nearly) alone is kept at a few pixels, so it can be seen from far
// away. The more fire in the same area, the less each is enlarged.

uniform vec3 hot_color : source_color = vec3(1.0, 0.16, 0.10);
#include "res://addons/UI_BrainMonitor/Style/LayerFilter.gdshaderinc"
#include "res://addons/UI_BrainMonitor/Style/FiringShade.gdshaderinc"
uniform float min_size_px = 3.0;
varying flat float shade;
// Voxels sit just inside their area. Their depth is pulled this many units toward the camera so the area's own face never hides them,
// and more from far away, as the faces are pulled too (smaller_in_front in AreaLook).
// Enough for the third layer of a camera, which would look brown behind the grey face.
uniform float depth_pull = 5.0;

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / max((PROJECTION_MATRIX * vec4(center, 1.0)).w, 1e-4);
	vec3 size_px = 2.0 * abs(VERTEX) * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)) * unit_px;
	float least_px = min_size_px * pow(max(INSTANCE_CUSTOM.x, 1.0), -0.4); // x: how many fire in this area
	// From far away the thin gaps between neurons beat against the pixels and look like stripes, so there each fills its cell.
	vec3 filled = mix(vec3(CELL_PER_VOXEL), vec3(1.0), smoothstep(vec3(15.0), vec3(22.0), size_px));
	// Along the view they are flat instead: at a few pixels, the sides of the neurons would add red that does not fire.
	vec3 along = abs(normalize(center) * mat3(normalize(MODELVIEW_MATRIX[0].xyz), normalize(MODELVIEW_MATRIX[1].xyz), normalize(MODELVIEW_MATRIX[2].xyz)));
	filled = mix(filled, mix(vec3(0.1), vec3(1.0), smoothstep(vec3(15.0), vec3(22.0), size_px)), smoothstep(vec3(0.6), vec3(0.85), along));
	VERTEX *= max(filled, vec3(least_px) / max(size_px, vec3(1e-5)));
	shade = layer_shade(INSTANCE_CUSTOM.y);
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec4 pulled = PROJECTION_MATRIX * vec4(view.xyz - normalize(view.xyz) * min(max(depth_pull, length(view.xyz) * 0.002), length(view.xyz) * 0.5), 1.0);
	clip.z = pulled.z / max(pulled.w, 1e-5) * clip.w;
	POSITION = in_other_layer(MODEL_MATRIX[3].xyz) ? vec4(2.0, 2.0, 2.0, 1.0) : clip;
}

void fragment() {
	ALBEDO = hot_color * shade;
}
