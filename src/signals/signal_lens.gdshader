// A lamp on a traffic signal or shop lamp, painted over the Blender model's lens.
// kind: 0 red, 1 amber, 2 green, 3 warm white (a shop lamp, lit at night).
// group: 0 or 1. The two groups take turns, so roads that cross never have green together.
// All lights share one 40-second cycle: green 16 s, amber 3 s, red 21 s.
shader_type spatial;
render_mode cull_back;

uniform int kind = 0;
uniform float group = 0.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;

const float CYCLE = 40.0;

void fragment() {
	vec3 hue = vec3(1.0, 0.08, 0.05);
	if (kind == 1) { hue = vec3(1.0, 0.55, 0.05); }
	if (kind == 2) { hue = vec3(0.1, 1.0, 0.35); }
	if (kind == 3) { hue = vec3(1.0, 0.78, 0.45); }
	float t = mod(TIME + group * 20.0, CYCLE);
	float on = step(19.0, t);
	if (kind == 1) { on = step(16.0, t) * (1.0 - step(19.0, t)); }
	if (kind == 2) { on = 1.0 - step(16.0, t); }
	if (kind == 3) { on = smoothstep(0.35, 0.7, night); }
	ALBEDO = pow(max(hue, vec3(0.0)), vec3(2.2)) * mix(0.10, 0.45, on);
	EMISSION = hue * on * mix(2.5, 7.0, night);
	ROUGHNESS = 0.12;
	SPECULAR = 0.9;
}
