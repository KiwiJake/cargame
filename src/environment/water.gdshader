// Rivers, canals and lakes: dark clear water with moving ripples. It is lit like
// everything else, so it mirrors the sky and the sun, goes dark at night and shows
// the car's headlights. All repeat sizes divide 100 m, so moving the world back to
// zero is invisible.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 shallow_color : source_color = vec3(0.10, 0.25, 0.26);
uniform vec3 deep_color : source_color = vec3(0.03, 0.11, 0.14);

varying vec3 world_position;

// Slope of ripples from two samples of the noise, either side.
vec2 ripple(vec2 at, float size, vec2 drift, float time) {
	vec2 uv = at / size + drift * time;
	float step_size = 0.012;
	float here = texture(noise, uv).r;
	return vec2(texture(noise, uv + vec2(step_size, 0.0)).r - here,
		texture(noise, uv + vec2(0.0, step_size)).r - here);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world_position.xz;
	float away = length(CAMERA_POSITION_WORLD - world_position);
	// Detail fades with distance, so that far water does not sparkle.
	float close = 1.0 - smoothstep(40.0, 400.0, away);
	float middle = 1.0 - smoothstep(150.0, 1500.0, away);
	vec2 slope = ripple(at, 20.0, vec2(0.012, 0.007), TIME) * 3.0 * middle;
	slope += ripple(at, 5.0, vec2(-0.030, 0.040), TIME) * 4.0 * close;
	slope += ripple(at, 2.0, vec2(0.050, -0.035), TIME) * 3.0 * close;
	vec3 wave = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wave, 0.0)).xyz);
	// Slightly lighter in patches, as if the bed shows through.
	float patches = texture(noise, at / 25.0).r;
	ALBEDO = mix(deep_color, shallow_color, patches * 0.7);
	ROUGHNESS = 0.04;
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
