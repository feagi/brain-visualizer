// One cortical area as a shaded box. Included by two shaders:
//   WebGLRayMarch.gdshader       see-through front and solid back, for areas more than one neuron deep, so firing behind
//                                the first layer stays visible.
//   WebGLRayMarchSolid.gdshader  opaque (AREA_SOLID), for areas one neuron deep.
// Firing neurons are drawn by the DirectPoints renderer, not here.

#include "res://addons/UI_BrainMonitor/Style/AreaLook.gdshaderinc"
#include "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/SVO.gdshaderinc"
#include "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/ByteFunctions.gdshaderinc"
#include "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DDA/DDA.gdshaderinc"

uniform int voxel_count_x : hint_range(1, 2500) = 3;
uniform int voxel_count_y : hint_range(1, 2500) = 3;
uniform int voxel_count_z : hint_range(1, 2500) = 3;
uniform vec3 voxel_color : source_color = vec3(0.56);
uniform float front_opacity : hint_range(0.0, 1.0) = 0.35; // See-through boxes only: how much the front faces cover
uniform float min_size_px = 2.5; // An area never gets thinner than this on screen
uniform int shared_SVO_depth: hint_range(1, SVO_MAX_DEPTH); // All SVOs use the same depth factor. This is the depth of the SVO tree (root included)
uniform bool has_activation = false; // Set while the matching tree holds any neuron. The ray march is skipped otherwise.
uniform bool has_highlight = false;
uniform bool has_selection = false;
uniform sampler2D activation_SVO : hint_default_black;
uniform sampler2D highlight_SVO: hint_default_black;
uniform sampler2D selection_SVO: hint_default_black;

// Edges: constant pixel width on screen, independent of the area's size or shape.
uniform float edge_width_px : hint_range(0.0, 10.0) = 1.25; // Line width in screen pixels
uniform vec4 edge_color : source_color = vec4(0.8, 0.8, 0.8, 0.6); // rgb = line color, a = line opacity
uniform float edge_max_fraction : hint_range(0.0, 1.0) = 0.25; // Cap: a line never covers more than this fraction of an axis' own extent (per side)

varying vec3 local_vert_space_m05_05; // Goes from -0.5 -> 0.5  across the actual mesh surface of the cube
varying float near_face; // 0 on the far walls of a see-through box, see SceneStyle.area_box
varying vec3 local_normal; // Object-space face normal (axis aligned for a box); tells which axis is the face's own

void vertex() {
	local_vert_space_m05_05 = VERTEX;
	local_normal = NORMAL;
#ifdef AREA_SOLID
	near_face = 1.0;
#else
	near_face = UV.x;
#endif
	vec3 mesh_scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	float depth = max((PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).w, 1e-4);
	float unit_px = VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / depth;
	VERTEX *= max(vec3(1.0), vec3(min_size_px) / max(mesh_scale * unit_px, vec3(1e-5)));
	POSITION = smaller_in_front(PROJECTION_MATRIX, MODELVIEW_MATRIX * vec4(VERTEX, 1.0), float(voxel_count_x) * float(voxel_count_y) * float(voxel_count_z));
}

bool marks_hit(sampler2D tree, vec3 start_svon, vec3 direction_svon, out float hit_distance) {
	vec3 hit_normal;
	vec3 hit_offset;
	vec3 hit_coordinate;
	SVOInternalNode root = read_SVO_node(tree, 0u, 0u);
	bool hit = get_01_model_distance_to_voxel_DDA(tree, root, start_svon, direction_svon, hit_offset, hit_normal, hit_coordinate);
	hit_distance = hit ? length(hit_offset) : 1e6;
	return hit;
}

void fragment()
{
	vec3 voxel_counts = vec3(float(voxel_count_x), float(voxel_count_y), float(voxel_count_z));

	vec4 look = area_look(voxel_color, voxel_counts, local_vert_space_m05_05, local_normal, near_face > 0.5, front_opacity,
			edge_color, edge_width_px, edge_max_fraction);
	vec3 color = look.rgb;
	float alpha = look.a;

	// Hovered and selected neurons: the nearest marked voxel along the view ray, inside the area.
	if (near_face > 0.5 && (has_highlight || has_selection || has_activation)) {
		vec3 ray_origin_m = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1)).xyz;
		vec3 ray_direction_mn = normalize(local_vert_space_m05_05 - ray_origin_m);
		vec3 direction_svon = normalize(local_vert_0_1_space_to_SVO_space(ray_direction_mn, voxel_counts, shared_SVO_depth));
		vec3 start_svon = local_vert_0_1_space_to_SVO_space(local_vert_space_m05_05 + vec3(0.5), voxel_counts, shared_SVO_depth);
		float nearest = 1e5;
		float dist;
		if (has_highlight && marks_hit(highlight_SVO, start_svon, direction_svon, dist) && dist < nearest) {
			nearest = dist;
			color = vec3(0.72);
			alpha = max(alpha, 0.9);
		}
		if (has_selection && marks_hit(selection_SVO, start_svon, direction_svon, dist) && dist < nearest) {
			nearest = dist;
			color = vec3(1.0);
			alpha = max(alpha, 0.95);
		}
		if (has_activation && marks_hit(activation_SVO, start_svon, direction_svon, dist) && dist < nearest) {
			color = vec3(1.0, 0.033, 0.007);
			alpha = max(alpha, 0.95);
		}
	}

	ALBEDO = color;
#ifndef AREA_SOLID
	ALPHA = alpha;
#endif
}
