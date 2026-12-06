// Footpath beside a street: smooth grey concrete with fine grit, light wear and wet darkening.
// Worked out from the world position, so overlapping pieces look identical. All repeat
// sizes divide 100 m, so moving the world back to zero is invisible.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wet : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world_position.xz;
	float away = length(CAMERA_POSITION_WORLD - world_position);
	float near = 1.0 - smoothstep(8.0, 50.0, away);
	float grit = texture(noise, at / 0.4).r;
	float fine = texture(noise, at / 2.0).r;
	float wear = texture(noise, at / 20.0).r;
	vec3 color = mix(vec3(0.50, 0.50, 0.49), vec3(0.60, 0.60, 0.58), clamp(wear * 0.7 + fine * 0.3, 0.0, 1.0));
	color *= 0.93 + 0.14 * mix(0.5, grit, near);
	float stain = smoothstep(0.58, 0.70, texture(noise, at / 10.0 + vec2(0.31, 0.77)).r);
	color *= 1.0 - 0.12 * stain;
	color *= 1.0 - 0.30 * wet;
	ALBEDO = pow(max(color, vec3(0.0)), vec3(2.2));
	ROUGHNESS = mix(0.92, 0.35, wet);
	SPECULAR = mix(0.2, 0.55, wet);
}
