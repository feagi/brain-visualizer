// How a cortical area's box is shaded: soft studio light, a neuron grid up close and an outline of constant pixel width.
// Shared by single areas (AreaBox.gdshaderinc) and by all the areas inside a circuit (CircuitInside.gdshaderinc).
// AREA_SOLID: the box is opaque, for areas one neuron deep.

// Where a corner of an area goes on screen. Areas can stand in one another with their fronts in one plane, and would
// flicker through each other there. The depth of a smaller area is pulled a little more toward the camera, so it wins.
vec4 smaller_in_front(mat4 projection, vec4 view, float neurons) {
	float far = length(view.xyz);
	float pull = max(0.05, far * 0.0005) * (1.0 - clamp(log2(max(neurons, 1.0)) / 24.0, 0.0, 1.0));
	vec4 clip = projection * view;
	vec4 pulled = projection * vec4(view.xyz * (1.0 - min(pull / max(far, 1e-4), 0.5)), 1.0);
	clip.z = pulled.z / max(pulled.w, 1e-5) * clip.w;
	return clip;
}

// p: place in the unit cube, -0.5 to 0.5. n: the face's own axis. counts: neurons along each axis.
vec4 area_look(vec3 base, vec3 counts, vec3 p, vec3 n, bool front, float front_opacity, vec4 edge_rgba, float edge_px, float edge_max) {
	vec3 own_axis = step(vec3(0.5), abs(n));

	// The top is lightest, then the front, then the sides. Walls lighten slightly toward the top.
	float light = n.y > 0.5 ? 1.3 : n.y < -0.5 ? 0.6 : abs(n.z) > 0.5 ? 1.0 : 0.74;
	if (own_axis.y < 0.5) {
		light *= mix(0.88, 1.08, p.y + 0.5);
	}
	float alpha = 1.0;
#ifndef AREA_SOLID
	if (front) {
		alpha = front_opacity;
	} else {
		light = 1.0; // the inside is one even tone without lines, so a deep area reads as a solid body
	}
#endif
	vec3 color = base * light * light; // squared: colors here are linear, the factors are as seen

	// Neuron grid, once a neuron is several pixels wide.
	vec3 cells = (p + vec3(0.5)) * counts;
	vec3 cell_px = fwidth(cells);
	vec3 cell_dist = abs(fract(cells - 0.5) - 0.5) / max(cell_px, vec3(1e-5)) + own_axis * 1e3;
	float grid = 1.0 - min(min(min(cell_dist.x, cell_dist.y), cell_dist.z), 1.0);
	vec3 in_plane_px = cell_px * (vec3(1.0) - own_axis);
	grid *= 1.0 - smoothstep(0.1, 0.3, max(max(in_plane_px.x, in_plane_px.y), in_plane_px.z));
	grid *= front ? 1.0 : 0.0;
	color *= 1.0 - grid * 0.4;
	alpha = max(alpha, grid * 0.4);

	// Outline: per axis, the distance to the nearest face against the size of a pixel. Capped to a fraction of the axis'
	// own extent, so a tiny area on screen never becomes all outline. The face's own axis is skipped.
	vec3 to_face = vec3(0.5) - abs(p);
	vec3 px = fwidth(p);
	vec3 half_width = min(vec3(edge_px) * px, vec3(edge_max * 0.5));
	vec3 aa = max(px * 0.5, vec3(1e-6));
	vec3 near = (vec3(1.0) - smoothstep(half_width - aa, half_width + aa, to_face)) * (vec3(1.0) - own_axis);
	float edge = max(max(near.x, near.y), near.z) * edge_rgba.a;
	if (!front) {
		edge = 0.0;
	}
	return vec4(mix(color, edge_rgba.rgb, edge), max(alpha, edge));
}
