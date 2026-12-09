// Long grass and fallen leaves. Vertex colour is the paint, and its alpha is how far
// the wind moves that corner (0 at the root, 1 at the tip).
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

// 0 dry, 1 raining.
uniform float wet : hint_range(0.0, 1.0) = 0.0;
// How much of autumn and winter shows, and morning frost.
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float frost : hint_range(0.0, 1.0) = 0.0;

// How hard the wind blows (0 calm, 1 storm) and where it blows towards, on the ground plane.
uniform float wind : hint_range(0.0, 1.0) = 0.25;
uniform vec2 wind_direction = vec2(0.94, 0.33);

varying float silver;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	// 0 at the root of a blade, 1 at its tip. Blades bend more the further up they are.
	float top = COLOR.a;
	float weight = top * top;
	vec2 across = vec2(-wind_direction.y, wind_direction.x);
	float along = dot(root.xz, wind_direction);
	// Gusts roll over the ground in the direction of the wind, in long waves that break up.
	float gust = 0.5 + 0.5 * sin(along * 0.11 - TIME * (0.9 + 2.2 * wind));
	gust *= 0.6 + 0.4 * sin(along * 0.37 + dot(root.xz, across) * 0.21 - TIME * 1.7);
	// A calm day only breathes; a gale lays the grass over.
	float push = 0.025 + wind * (0.08 + 0.32 * gust);
	// Each blade also shivers across the wind, faster the stronger it is.
	float flutter = sin(TIME * (3.0 + 6.0 * wind) + root.x * 2.3 + root.z * 1.7
		+ VERTEX.x * 40.0) * (0.008 + 0.05 * wind);
	vec3 moved = vec3(wind_direction.x, 0.0, wind_direction.y) * push
		+ vec3(across.x, 0.0, across.y) * flutter;
	moved *= weight;
	moved.y -= push * push * weight * 0.8;  // A bent blade is lower than a straight one.
	// The tuft is turned and scaled when planted; the push is in world metres.
	float scale2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);
	VERTEX += transpose(mat3(MODEL_MATRIX)) * moved / scale2;
	// Every patch of grass is a slightly different green, and a gust turns the blades to show
	// their paler side.
	float patch_tone = fract(sin(dot(floor(root.xz * 0.8), vec2(12.9898, 78.233))) * 43758.5453);
	COLOR.rgb *= 0.86 + 0.28 * patch_tone;
	silver = gust * wind * top;
}

void fragment() {
	// Blades seen from behind are lit the same as from the front.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 paint = COLOR.rgb;
	if (paint.g > paint.r) {
		// Green growth yellows in autumn and turns to straw in winter.
		paint = mix(paint, vec3(paint.g * 1.15, paint.g * 0.88, paint.b * 0.7), autumn * 0.7);
		paint = mix(paint, vec3(0.50, 0.44, 0.28), winter * 0.65);
	}
	if (paint.g > paint.r) {
		paint *= 1.0 + 0.45 * silver;
	}
	paint = mix(paint, vec3(0.80, 0.85, 0.90), frost * 0.5);
	ALBEDO = pow(max(paint * mix(1.0, 0.75, wet), vec3(0.0)), vec3(2.2));
	ROUGHNESS = 1.0;
}
