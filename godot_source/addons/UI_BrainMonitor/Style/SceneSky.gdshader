shader_type sky;
// Neutral studio backdrop: mid gray, a little darker toward the top, so quiet areas and red firing both stand out.

uniform vec3 horizon_color : source_color = vec3(0.30);
uniform vec3 zenith_color : source_color = vec3(0.235);

void sky() {
	vec3 color = mix(horizon_color, zenith_color, smoothstep(0.0, 0.55, EYEDIR.y));
	// A trace of noise hides the banding of a slow gray gradient.
	float noise = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453);
	COLOR = color + (noise - 0.5) / 400.0;
}
