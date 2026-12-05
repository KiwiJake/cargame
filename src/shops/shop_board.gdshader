// Shop boards: a flat colour that glows a little, so names can be read on shaded walls
// and at dusk.
shader_type spatial;
render_mode cull_back;

uniform float night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 colour = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	ALBEDO = colour;
	EMISSION = colour * (0.35 + 1.1 * night);
	ROUGHNESS = 0.7;
	SPECULAR = 0.2;
}
