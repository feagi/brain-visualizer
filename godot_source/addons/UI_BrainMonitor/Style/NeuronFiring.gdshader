shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
stencil_mode write, compare_always, 2; // an area: what it hides of a mapping line is drawn faintly over it, see UI_BrainMonitor_MappingCurveHidden
// A firing neuron: a bright red voxel with a near-white middle, the brightest thing in the scene.
// It never shrinks below a few pixels, so one firing neuron in a large brain can still be seen.

uniform vec3 hot_color : source_color = vec3(1.0, 0.2, 0.08);
uniform vec3 core_color : source_color = vec3(1.0, 0.9, 0.78);
uniform float min_size_px = 4.5;
// Voxels sit just inside their area. Their depth is pulled this many units toward the camera so the area's own face never hides them.
uniform float depth_pull = 0.6;

varying vec3 cube;
varying vec3 face;
varying float shade; // voxels further back in a deep area are a little darker

void vertex() {
	cube = sign(VERTEX);
	face = abs(NORMAL);
	shade = mix(1.0, 0.6, INSTANCE_CUSTOM.y);
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / max((PROJECTION_MATRIX * vec4(center, 1.0)).w, 1e-4);
	vec3 size_px = 2.0 * abs(VERTEX) * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)) * unit_px;
	VERTEX *= max(vec3(1.0), vec3(min_size_px) / max(size_px, vec3(1e-5)));
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec4 pulled = PROJECTION_MATRIX * vec4(view.xyz - normalize(view.xyz) * min(depth_pull, length(view.xyz) * 0.5), 1.0);
	clip.z = pulled.z / max(pulled.w, 1e-5) * clip.w;
	POSITION = clip;
}

void fragment() {
	vec3 in_plane = abs(cube) * (vec3(1.0) - step(vec3(0.5), face));
	float edge = max(max(in_plane.x, in_plane.y), in_plane.z);
	float side = face.y > 0.5 ? 1.0 : face.z > 0.5 ? 0.97 : 0.8;
	// The pale middle needs room. On a voxel only a few pixels wide it would just wash the red out to pink.
	float size_px = 2.0 / max(max(fwidth(cube.x), fwidth(cube.y)), 1e-4);
	float core = (1.0 - smoothstep(0.1, 0.95, edge)) * 0.92 * smoothstep(4.0, 14.0, size_px);
	ALBEDO = mix(hot_color * side, core_color, core) * shade;
}
