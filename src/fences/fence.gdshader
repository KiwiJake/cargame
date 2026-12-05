// Fences, painted without textures.
// UV = metres along the street and up from the ground; vertex colour = paint, and
// alpha gives the kind: 0 palings, 1/4 pickets, 1/2 brick or block wall, 3/4 hedge,
// 1 tall boundary palings.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

// 0 dry, 1 raining.
uniform float wet : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec3 color = COLOR.rgb;
	int kind = int(floor(COLOR.a * 4.0 + 0.5));
	// Fine detail fades out far away, so that it does not flicker.
	float detail = 1.0 - smoothstep(0.03, 0.09, fwidth(UV.x));
	if (kind == 0) {
		// Palings, each a slightly different tone, with a capping board and posts.
		float board = UV.x / 0.15;
		float edge = smoothstep(0.0, 0.08, fract(board)) * (1.0 - smoothstep(0.92, 1.0, fract(board)));
		float tone = 0.82 + 0.36 * hash21(vec2(floor(board), 3.0));
		color *= mix(1.0, tone * mix(0.55, 1.0, edge), detail);
		color *= 0.88 + 0.24 * value_noise(vec2(UV.x * 20.0, UV.y * 3.0));
		if (UV.y > 1.02) {
			color = COLOR.rgb * 1.12;
		}
	} else if (kind == 1) {
		// Pickets with pointed tops, two rails, and a post every 2.4 m.
		float across = fract(UV.x / 0.14);
		bool post = fract(UV.x / 2.4) < 0.04;
		bool rail = (UV.y > 0.18 && UV.y < 0.27) || (UV.y > 0.64 && UV.y < 0.73);
		float tip = 0.95 - abs(across - 0.3) * 0.25;
		bool picket = across < 0.6 && UV.y < tip && UV.y > 0.05;
		if (!(post || rail || picket)) {
			discard;
		}
		if (rail && !picket) {
			color *= 0.82;
		}
	} else if (kind == 2) {
		// Courses of brick or block under a pale capping.
		float row = UV.y / 0.1;
		float across = UV.x / 0.25 + 0.5 * mod(floor(row), 2.0);
		float mortar = smoothstep(0.0, 0.1, fract(row)) * (1.0 - smoothstep(0.9, 1.0, fract(row)))
			* smoothstep(0.0, 0.05, fract(across)) * (1.0 - smoothstep(0.95, 1.0, fract(across)));
		color = mix(color, mix(vec3(0.70, 0.68, 0.64), color, mortar), detail);
		color *= 0.84 + 0.32 * hash21(floor(vec2(across, row))) * detail + 0.16 * (1.0 - detail);
		if (UV.y > 0.70) {
			color = mix(COLOR.rgb, vec3(0.72, 0.70, 0.66), 0.7);
		}
	} else if (kind == 4) {
		// Tall boundary fence: upright boards with shadowed gaps and a capping board.
		float board = UV.x / 0.15;
		float edge = smoothstep(0.0, 0.12, fract(board)) * (1.0 - smoothstep(0.88, 1.0, fract(board)));
		float tone = 0.84 + 0.32 * hash21(vec2(floor(board), 7.0));
		color *= mix(1.0, tone * mix(0.5, 1.0, edge), detail);
		color *= 0.88 + 0.24 * value_noise(vec2(UV.x * 20.0, UV.y * 2.0));
		if (UV.y > 1.72) {
			color = COLOR.rgb * 1.15;
		}
	} else {
		// Leaves: clumps of light and shade.
		float leaves = value_noise(vec2(UV.x + UV.y * 0.3, UV.y) * 11.0);
		float clumps = value_noise(vec2(UV.x, UV.y) * 2.6 + 9.0);
		color *= 0.55 + 0.55 * mix(0.5, leaves, detail) + 0.40 * clumps;
	}
	// Darker where it meets the ground.
	color *= mix(0.72, 1.0, smoothstep(0.0, 0.35, UV.y));
	color *= mix(1.0, 0.80, wet);
	ALBEDO = pow(max(color, vec3(0.0)), vec3(2.2));
	ROUGHNESS = mix(0.92, 0.55, wet);
	SPECULAR = 0.15;
}
