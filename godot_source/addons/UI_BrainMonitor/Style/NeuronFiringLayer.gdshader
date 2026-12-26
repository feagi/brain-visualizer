shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled;
// The firing neurons of the picked layer once more, over the sheet that marks the layer.

uniform vec3 hot_color : source_color = vec3(1.0, 0.16, 0.10);
#include "res://addons/UI_BrainMonitor/Style/LayerFilter.gdshaderinc"

void vertex() {
	POSITION = in_picked_layer(MODEL_MATRIX[3].xyz) ? PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	ALBEDO = hot_color;
	ALPHA = 1.0;
}
