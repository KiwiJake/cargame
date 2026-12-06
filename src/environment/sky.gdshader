// Procedural sky: colour gradient, sun with glow, and drifting clouds.
// No image files, so there are no texture licences to worry about.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.16, 0.36, 0.70);
uniform vec3 horizon_color : source_color = vec3(0.66, 0.78, 0.90);
uniform vec3 ground_color : source_color = vec3(0.42, 0.47, 0.50);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.82);
uniform vec3 cloud_light : source_color = vec3(1.0, 0.99, 0.97);
uniform vec3 cloud_dark : source_color = vec3(0.62, 0.67, 0.76);
// 0 = clear sky, 1 = overcast.
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.45;
// How far the wind has carried the clouds (see atmosphere.gd).
uniform vec2 cloud_offset = vec2(0.0);
// 0 = day, 1 = night: stars come out.
uniform float night : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 5; i++) {
		total += value_noise(p) * amplitude;
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 17.3;
		amplitude *= 0.5;
	}
	return total;
}

void sky() {
	vec3 direction = normalize(EYEDIR);
	float up = clamp(direction.y, 0.0, 1.0);
	vec3 color = mix(horizon_color, zenith_color, pow(up, 0.55));

	vec3 sun_direction = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : vec3(0.0, 1.0, 0.0);
	float toward_sun = max(dot(direction, sun_direction), 0.0);
	color += sun_color * (pow(toward_sun, 8.0) * 0.12 + pow(toward_sun, 200.0) * 0.45);
	// The hard sun disc is left out of the reflection image: it is smaller than one texel of it,
	// so it flickered as a bright speck on the car's glass and paint while driving.
	if (!AT_CUBEMAP_PASS) {
		color += sun_color * smoothstep(0.9997, 0.99985, toward_sun) * 1.3;
	}

	if (AT_CUBEMAP_PASS) {
		COLOR = color;
	} else if (direction.y > 0.0) {
		// Clouds lie on a flat layer overhead, so they shrink towards the horizon.
		if (night > 0.01) {
			// Stars: a few bright points on a fine grid, dimmer near the horizon.
			vec3 cell = floor(direction * 170.0);
			vec2 key = cell.xy + vec2(cell.z * 13.7, cell.z * 7.3);
			float star = step(0.9965, hash(key)) * (0.4 + 0.6 * hash(key + 5.1));
			color += vec3(0.85, 0.9, 1.0) * star * night * smoothstep(0.0, 0.25, direction.y);
		}
		vec2 layer = direction.xz / (direction.y + 0.12);
		float horizon_fade = smoothstep(0.0, 0.16, direction.y);
		// Thin high streaks, far up, so they seem to move more slowly.
		vec2 high = layer * vec2(0.55, 2.4) + cloud_offset * vec2(0.22, 0.9);
		float streak = smoothstep(0.52, 0.92, fbm(high + fbm(high * 0.7) * 1.2));
		streak *= 0.45 * (1.0 - smoothstep(0.55, 0.9, cloud_cover));
		color = mix(color, cloud_light, streak * horizon_fade);
		// Puffy clouds. The detail drifts at a different pace, so shapes slowly change.
		layer = layer * 1.3 + cloud_offset;
		float warp = fbm(layer * 2.1 + cloud_offset * 0.8);
		float shape = fbm(layer + warp * 0.55);
		float edge = mix(0.78, 0.28, cloud_cover);
		float density = smoothstep(edge, edge + 0.16, shape);
		// Lit on the side facing the sun, darker where thick.
		vec2 sunward = sun_direction.xz / (length(sun_direction.xz) + 0.001);
		float beyond = fbm(layer + sunward * 0.14 + warp * 0.55);
		float lit = clamp((shape - beyond) * 4.5 + 0.55, 0.0, 1.0);
		float thick = smoothstep(edge + 0.10, edge + 0.45, shape);
		vec3 cloud = mix(cloud_dark, cloud_light, lit * (1.0 - thick * 0.55));
		cloud = mix(cloud, cloud_dark, smoothstep(0.75, 1.0, cloud_cover) * thick * 0.7);
		cloud += sun_color * pow(toward_sun, 12.0) * (1.0 - thick) * 0.35;
		// Under a closed sky the gaps are a flat grey sheet, not blue holes.
		color = mix(color, mix(cloud_light, cloud_dark, 0.55),
			smoothstep(0.70, 0.98, cloud_cover) * 0.85 * horizon_fade);
		COLOR = mix(color, cloud, density * horizon_fade);
	} else {
		color = mix(horizon_color, ground_color, clamp(-direction.y * 6.0, 0.0, 1.0));
		COLOR = color;
	}
}
