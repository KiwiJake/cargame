// Tunnel lining: dim concrete with a row of lamps along the roof.
// UV.x is metres along the tunnel; UV.y is height (above 6 means the roof).
shader_type spatial;
render_mode unshaded, cull_disabled;

void fragment() {
	bool roof = UV.y > 5.7;
	float panel = step(0.03, fract(UV.x / 4.0));
	vec3 color = vec3(0.34, 0.33, 0.30) * mix(0.75, 1.0, panel);
	float spacing = abs(fract(UV.x / 8.0) - 0.5) * 2.0;  // 0 midway between joins.
	if (roof) {
		color *= 0.7;
		if (spacing < 0.22 && abs(UV.y - 6.7) < 0.07) {
			color = vec3(1.0, 0.82, 0.50);
		}
	} else {
		color *= mix(0.7, 1.25, (1.0 - spacing * spacing) * smoothstep(0.0, 4.5, UV.y));
		if (UV.y < 1.1) {
			color = mix(color, vec3(0.62, 0.63, 0.60), 0.45);
		}
	}
	ALBEDO = pow(max(color, vec3(0.0)), vec3(2.2));
}
