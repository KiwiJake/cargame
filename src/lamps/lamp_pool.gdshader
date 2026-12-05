// A soft warm pool of light on the road under a street lamp. Only added to what is behind
// it, so it brightens the road without hiding it, and it vanishes by day.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled;

uniform float night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float away = clamp(length(UV - vec2(0.5)) * 2.0, 0.0, 1.0);
	float soft = pow(max(1.0 - away, 0.0), 2.2);
	ALBEDO = vec3(1.0, 0.78, 0.45) * soft * 0.55 * night;
	ALPHA = 1.0;
}
