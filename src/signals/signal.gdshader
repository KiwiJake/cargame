// Traffic lights. Vertex colour alpha: 0 is housing or pole, otherwise which lens it is
// (about 0.25 red, 0.6 amber, 1.0 green). Vertex colour red is the group, 0 or 1: the two
// groups take turns, so roads that cross never have green together.
shader_type spatial;
render_mode cull_back;

uniform float night : hint_range(0.0, 1.0) = 0.0;

const float CYCLE = 40.0;

void fragment() {
	float kind = COLOR.a;
	if (kind < 0.1) {
		ALBEDO = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
		ROUGHNESS = 0.55;
		SPECULAR = 0.3;
	} else {
		float t = mod(TIME + COLOR.r * 20.0, CYCLE);
		float red_on = step(19.0, t);
		float amber_on = step(16.0, t) * (1.0 - step(19.0, t));
		float green_on = 1.0 - step(16.0, t);
		vec3 hue = vec3(1.0, 0.08, 0.05);
		float on = red_on;
		if (kind > 0.45) { hue = vec3(1.0, 0.55, 0.05); on = amber_on; }
		if (kind > 0.8) { hue = vec3(0.1, 1.0, 0.35); on = green_on; }
		ALBEDO = pow(max(hue, vec3(0.0)), vec3(2.2)) * mix(0.12, 0.5, on);
		EMISSION = hue * on * mix(2.5, 7.0, night);
		ROUGHNESS = 0.3;
	}
}
