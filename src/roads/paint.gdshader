// Road paint: white, slightly worn, with small chips missing.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);
// Optional picture made in Blender (assets/roads/paint_detail.png, covers 2 m, dark where
// the paint is scuffed away). Without it nothing changes.
uniform sampler2D detail : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float detail_strength = 0.0;

uniform float wet : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world_position.xz;
	float away = length(CAMERA_POSITION_WORLD - world_position);
	float close = 1.0 - smoothstep(20.0, 80.0, away);
	float chips = texture(noise, at / 0.5).r;
	float wear = texture(noise, at / 10.0).r;
	// Chips only close to the eye: far away they would shimmer.
	if (chips < (wear - 0.35) * 0.55 * close) {
		discard;
	}
	if (texture(detail, at / 2.0).r < 0.35 * detail_strength) {
		discard;
	}
	vec3 color = mix(vec3(0.70, 0.70, 0.68), vec3(0.90, 0.90, 0.87), chips * 0.5 + (1.0 - wear) * 0.5);
	ALBEDO = pow(max(color, vec3(0.0)), vec3(2.2));
	ROUGHNESS = mix(0.8, 0.3, wet);
	SPECULAR = mix(0.3, 0.6, wet);
}
