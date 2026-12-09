// Trees: lit by the sun with shadows, each a slightly different green, swaying a little.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);
// How much of each season shows.
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
// How hard the wind blows (0 calm, 1 storm) and where it blows towards.
uniform float wind : hint_range(0.0, 1.0) = 0.25;
uniform vec2 wind_direction = vec2(0.94, 0.33);
uniform float spring : hint_range(0.0, 1.0) = 0.0;

varying float tint;
varying vec3 crown;
// 0 to 1 for each tree, from where it stands: decides which ones lose their leaves.
varying float breed;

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
	float height = max(VERTEX.y - 2.0, 0.0);
	// Gusts roll over the trees in the direction of the wind; in a calm they barely stir.
	float gust = 0.5 + 0.5 * sin(dot(root.xz, wind_direction) * 0.05 - TIME * (0.8 + 1.6 * wind));
	float bend = height * 0.022 * (0.6 + 2.4 * wind);
	VERTEX.x += sin(TIME * 1.4 + phase) * bend;
	VERTEX.z += cos(TIME * 1.1 + phase) * bend * 0.6;
	// The steady lean away from the wind (in world metres, turned into the tree's own frame).
	vec3 lean = vec3(wind_direction.x, 0.0, wind_direction.y) * height * 0.03 * wind * (0.4 + gust);
	float scale2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);
	VERTEX += transpose(mat3(MODEL_MATRIX)) * lean / scale2;
	tint = fract(float(INSTANCE_ID) * 0.6180339 + root.x * 0.001);
	// Repeats every 100 m, so moving the world back to zero changes nothing.
	vec2 place = floor(mod(root.xz, vec2(100.0)));
	breed = fract(place.x * 0.1731 + place.y * 0.3917);
}

void fragment() {
	vec3 color = COLOR.rgb;
	bool leaf = color.g > color.r;
	if (leaf) {
		color *= mix(vec3(0.82, 0.88, 0.80), vec3(1.25, 1.15, 0.95), tint);
		// A bit over half the trees are the kind that change with the seasons.
		if (breed > 0.45) {
			vec3 turned = mix(vec3(0.82, 0.56, 0.10), vec3(0.68, 0.22, 0.08),
				fract(breed * 7.31)) * (0.55 + color.g);
			color = mix(color, turned, autumn);
			color = mix(color, vec3(0.34, 0.27, 0.21), winter);
			color *= mix(vec3(1.0), vec3(1.15, 1.28, 0.80), spring);
			if (breed > 0.90 && value_noise(crown * 3.7) > 0.52) {
				color = mix(color, vec3(0.96, 0.76, 0.82), spring);
			}
			// Winter: most of the leaves are gone.
			if (value_noise(crown * 6.0) < winter * 0.62) {
				discard;
			}
		} else {
			color *= 1.0 - 0.15 * winter;
		}
	}
	if (leaf) {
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
