// Road surface: asphalt with fine stones, wear, patched repairs and cracks.
// Everything is worked out from the world position, so overlapping road
// pieces look identical. All repeat sizes divide 100 m, so moving the world
// back to zero is invisible.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);
// Optional picture made in Blender (assets/roads/asphalt_detail.png, covers 5 m, average
// grey 0.5). It adds stones, stains and tar-filled cracks. Without it nothing changes.
uniform sampler2D detail : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float detail_strength = 0.0;
// Roads mirror the sky a little when seen at a low angle.
uniform vec3 sky_horizon = vec3(0.66, 0.78, 0.90);
// 0 = dry, 1 = soaked: darker, shiny, with puddles.
uniform float wet : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world_position.xz;
	float away = length(CAMERA_POSITION_WORLD - world_position);
	float near = 1.0 - smoothstep(10.0, 70.0, away);

	float stones = texture(noise, at / 0.4).r;
	float fine = texture(noise, at / 2.0).r;
	float wear = texture(noise, at / 20.0).r;
	float large = texture(noise, at / 100.0).r;

	// Old asphalt is pale and grey, new asphalt is dark.
	vec3 dark = vec3(0.13, 0.13, 0.14);
	vec3 pale = vec3(0.31, 0.31, 0.32);
	vec3 color = mix(dark, pale, clamp(large * 0.55 + wear * 0.45 + 0.05, 0.0, 1.0));
	color *= 0.82 + 0.36 * stones;
	color *= 0.93 + 0.14 * fine;

	// Darker patches where the road has been repaired.
	float patch = smoothstep(0.56, 0.60, texture(noise, at / 25.0 + vec2(0.37, 0.61)).r);
	color = mix(color, vec3(0.085, 0.085, 0.095) * (0.9 + 0.2 * stones), patch * 0.35);

	// Cracks follow the contour lines of the noise, in the worn areas only.
	float line = abs(texture(noise, at / 5.0 + vec2(0.13, 0.29)).r - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.010, line)) * smoothstep(0.45, 0.60, wear);
	color *= 1.0 - 0.6 * crack * (1.0 - smoothstep(15.0, 50.0, away));

	color *= mix(1.0, texture(detail, at / 5.0).r * 2.0, detail_strength);

	float puddle = smoothstep(0.55, 0.70, texture(noise, at / 12.0 + vec2(0.21, 0.47)).r) * wet;
	color *= 1.0 - 0.34 * wet - 0.07 * puddle;
	vec3 lit = pow(max(color, vec3(0.0)), vec3(2.2));
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_position);
	// Standing water shows the sky even when looked at fairly steeply.
	float sheen = pow(1.0 - clamp(view.y, 0.0, 1.0), 4.0) * 0.22 + puddle * 0.10;
	ALBEDO = mix(lit, pow(max(sky_horizon, vec3(0.0)), vec3(2.2)), sheen);
	ROUGHNESS = mix(0.88, 0.16, wet * 0.8 + puddle * 0.2) * (1.0 - 0.85 * puddle);
	SPECULAR = mix(0.25, 0.75, wet);
}
