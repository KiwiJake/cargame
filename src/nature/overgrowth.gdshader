// Long grass and fallen leaves. Vertex colour is the paint, and its alpha is how far
// the wind moves that corner.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

// 0 dry, 1 raining.
uniform float wet : hint_range(0.0, 1.0) = 0.0;
// How much of autumn and winter shows, and morning frost.
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float frost : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.7 + world.x * 0.6 + world.z * 0.8)
		+ 0.5 * sin(TIME * 3.9 + world.x * 1.9);
	VERTEX.x += sway * 0.022 * COLOR.a;
	VERTEX.z += sway * 0.012 * COLOR.a;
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
	paint = mix(paint, vec3(0.80, 0.85, 0.90), frost * 0.5);
	ALBEDO = pow(max(paint * mix(1.0, 0.75, wet), vec3(0.0)), vec3(2.2));
	ROUGHNESS = 1.0;
}
