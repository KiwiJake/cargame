// Street lamp poles and heads. Vertex colour alpha 1 marks the glowing heads.
shader_type spatial;
render_mode cull_back;

uniform float night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 colour = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	ALBEDO = colour;
	EMISSION = vec3(1.0, 0.82, 0.55) * COLOR.a * 5.0 * night;
	ROUGHNESS = mix(0.6, 0.3, COLOR.a);
	SPECULAR = 0.3;
}
