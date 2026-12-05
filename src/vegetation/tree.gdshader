// Trees: lit by the sun with shadows, each a slightly different green, swaying a little.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);

varying float tint;
varying vec3 crown;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// Smooth random value from a point in space, between 0 and 1.
float value_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	crown = VERTEX;
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = float(INSTANCE_ID) * 1.7;
	float bend = max(VERTEX.y - 2.0, 0.0) * 0.022;
	VERTEX.x += sin(TIME * 1.4 + phase) * bend;
	VERTEX.z += cos(TIME * 1.1 + phase) * bend * 0.6;
	tint = fract(float(INSTANCE_ID) * 0.6180339 + root.x * 0.001);
}

void fragment() {
	vec3 color = COLOR.rgb;
	if (color.g > color.r) {
		color *= mix(vec3(0.82, 0.88, 0.80), vec3(1.25, 1.15, 0.95), tint);
	}
	if (color.g > color.r) {
		// Clumps of leaves: light and dark patches, and a rough surface for the sun.
		// Faded out with distance so that far trees do not shimmer.
		float near = 1.0 - smoothstep(40.0, 160.0, length(VERTEX));
		float clump = value_noise(crown * 1.7) * 0.6 + value_noise(crown * 5.0) * 0.4;
		color *= mix(1.0, 0.62 + 0.76 * clump, near);
		vec3 rough = vec3(value_noise(crown * 3.1 + 1.0), value_noise(crown * 3.1 + 7.0),
			value_noise(crown * 3.1 + 13.0)) - 0.5;
		NORMAL = normalize(NORMAL + rough * 1.1 * near);
	}
	vec3 albedo = pow(max(color, vec3(0.0)), vec3(2.2));
	ALBEDO = albedo;
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
	// Sunlight shining through the leaves from behind.
	BACKLIGHT = albedo * 0.35;
}
