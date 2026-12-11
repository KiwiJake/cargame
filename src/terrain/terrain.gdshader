// Ground colours from height and steepness: grass, tussock, rock, snow, beach
// and ocean. UV.x is 1 in the sea (0.8 in the shallows), UV.y is the height in
// metres and UV2.x is 1 on beaches. Waves are drawn on a flat surface.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);
// 1 by day, 0 at night: the sea only glows with daylight.
uniform float daylight : hint_range(0.0, 1.0) = 1.0;
// How much of each season shows, and morning frost.
uniform float summer : hint_range(0.0, 1.0) = 0.0;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float spring : hint_range(0.0, 1.0) = 0.0;
uniform float frost : hint_range(0.0, 1.0) = 0.0;
// The sea reflects these; they match the sky.
uniform vec3 sky_horizon = vec3(0.66, 0.78, 0.90);
uniform vec3 sky_zenith = vec3(0.16, 0.36, 0.70);
// Distant terrain only: cut away the 1 km squares that are loaded in detail.
uniform vec2 holes[32];
uniform int hole_count = 0;
// Tunnel mouths: ends of each piece of tunnel floor (cut_a.w is half width).
uniform vec4 cut_a[32];
uniform vec4 cut_b[32];
uniform int cut_count = 0;
// Aerial photo of this 1 km square, if there is one. Clear where it has none.
uniform sampler2D photo : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 photo_u;
uniform vec3 photo_v;
uniform float photo_amount = 0.0;

varying vec3 world_position;
varying vec3 world_normal;
varying float sea;
varying float height;
varying float beach;
varying vec3 local_position;

// Adds the slope of one train of swell. "count" is waves per 100 m in each
// direction: whole numbers, so that moving the world back to zero is invisible.
vec2 swell(vec2 at, vec2 count, float amplitude, float speed, float time) {
	vec2 k = count * (TAU / 100.0);
	return k * cos(dot(k, at) + time * speed) * amplitude;
}

// Slope of small ripples, from two samples of the noise either side.
vec2 ripple(vec2 at, float size, vec2 drift, float time) {
	vec2 uv = at / size + drift * time;
	float step_size = 0.012;
	float here = texture(noise, uv).r;
	return vec2(texture(noise, uv + vec2(step_size, 0.0)).r - here,
		texture(noise, uv + vec2(0.0, step_size)).r - here);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	sea = UV.x;
	height = UV.y;
	beach = UV2.x;
	local_position = VERTEX;
}

void fragment() {
	for (int i = 0; i < hole_count; i++) {
		vec2 inside = world_position.xz - holes[i];
		if (inside.x > 0.0 && inside.y > 0.0 && inside.x < 1000.0 && inside.y < 1000.0) {
			discard;
		}
	}
	for (int i = 0; i < cut_count; i++) {
		vec2 line = cut_b[i].xz - cut_a[i].xz;
		vec2 offset = local_position.xz - cut_a[i].xz;
		float t = dot(offset, line) / max(dot(line, line), 0.0001);
		float above = local_position.y - mix(cut_a[i].y, cut_b[i].y, t);
		if (t >= 0.0 && t <= 1.0 && length(offset - line * t) < cut_a[i].w
				&& above > -1.0 && above < 5.2) {
			discard;
		}
	}
	// Both repeats divide 100 m, so moving the world back to zero is invisible.
	float fine = texture(noise, world_position.xz / 5.0).r;
	float patches = texture(noise, world_position.xz / 100.0).r;
	vec3 normal = normalize(world_normal);
	float steep = 1.0 - normal.y;

	vec3 color = mix(vec3(0.17, 0.26, 0.12), vec3(0.30, 0.40, 0.19), fine * 0.5 + patches * 0.5);
	// Close up, grass is a crowd of blades: light and dark flecks at two small sizes (both
	// repeats divide 100 m), fading out with distance so that far grass does not sparkle.
	float near_ground = 1.0 - smoothstep(8.0, 60.0, length(CAMERA_POSITION_WORLD - world_position));
	float blades = texture(noise, world_position.xz / 0.25).r * 0.55
		+ texture(noise, world_position.xz / 0.1).r * 0.45;
	float lush = texture(noise, world_position.xz / 1.0).r;
	color *= mix(1.0, 0.68 + blades * 0.62, near_ground * 0.9);
	color += vec3(0.03, 0.055, 0.0) * smoothstep(0.55, 0.9, blades + lush * 0.3) * near_ground;
	vec3 tussock = mix(vec3(0.38, 0.33, 0.18), vec3(0.55, 0.46, 0.26), fine * 0.4 + patches * 0.6);
	color = mix(color, tussock, smoothstep(120.0, 650.0, height + (patches - 0.5) * 220.0));
	vec3 rock = mix(vec3(0.27, 0.25, 0.23), vec3(0.44, 0.41, 0.38), fine * 0.5 + patches * 0.5);
	float rocky = max(smoothstep(0.18, 0.42, steep), smoothstep(1100.0, 1500.0, height));
	color = mix(color, rock, rocky);
	float snow = smoothstep(1500.0, 1850.0, height + (patches - 0.5) * 300.0)
		* (1.0 - smoothstep(0.42, 0.70, steep));
	color = mix(color, vec3(0.94, 0.96, 0.99), snow);
	vec3 sand = mix(vec3(0.62, 0.55, 0.40), vec3(0.74, 0.67, 0.50), fine);
	// Sand close up: fine grain, soft wind ripples, and a few shell and pebble flecks.
	float grain = texture(noise, world_position.xz / 0.08).r;
	float wind_ripple = texture(noise, world_position.xz * vec2(1.0 / 2.0, 1.0 / 0.25)).r;
	float fleck = texture(noise, world_position.xz / 0.2).r;
	sand *= mix(1.0, 0.82 + grain * 0.36 + (wind_ripple - 0.5) * 0.16, near_ground);
	sand = mix(sand, mix(vec3(0.85, 0.82, 0.74), vec3(0.34, 0.30, 0.25), step(0.5, grain)),
		step(0.955, fleck) * near_ground * 0.8);
	// Far away the coarse grid would smear the shore into wide bands of sand.
	float nearby = 1.0 - smoothstep(1500.0, 5000.0,
		length(CAMERA_POSITION_WORLD - world_position));
	float sandy = max(smoothstep(0.15, 0.75, beach), smoothstep(0.02, 0.2, sea) * nearby);
	color = mix(color, sand, sandy * (1.0 - smoothstep(0.22, 0.40, steep)));
	// Sand is darker where the water reaches it.
	color *= 1.0 - 0.3 * smoothstep(0.22, 0.45, sea) * nearby;

	vec3 ground = pow(max(color, vec3(0.0)), vec3(2.2));
	if (photo_amount > 0.0) {
		vec3 at_photo = vec3(local_position.x, local_position.z, 1.0);
		vec2 photo_uv = vec2(dot(photo_u, at_photo), dot(photo_v, at_photo));
		vec4 picture = texture(photo, photo_uv);
		// Photos already contain light and shadow, so shade them only a little.
		// Close to the eye the photo is blurry: sharpen it, and add fine grain.
		float close_up = 1.0 - smoothstep(4.0, 45.0,
			length(CAMERA_POSITION_WORLD - world_position));
		vec3 rgb = picture.rgb;
		if (close_up > 0.0) {
			float d = 0.0012;
			vec3 blur = (texture(photo, photo_uv + vec2(d, d)).rgb
				+ texture(photo, photo_uv + vec2(-d, d)).rgb
				+ texture(photo, photo_uv + vec2(d, -d)).rgb
				+ texture(photo, photo_uv + vec2(-d, -d)).rgb) * 0.25;
			rgb = clamp(rgb + clamp(rgb - blur, vec3(-0.06), vec3(0.06)) * 1.2 * close_up, 0.0, 1.0);
		}
		// Both repeats divide 100 m, so moving the world back to zero is invisible.
		float grain = (texture(noise, world_position.xz / 2.0).r - 0.5)
			+ (texture(noise, world_position.xz / 0.5).r - 0.5) * 0.6;
		vec3 seen = rgb * (1.0 + grain * 0.16 * close_up);
		vec3 shaded = pow(max(seen, vec3(0.0)), vec3(2.2)) * 0.8;
		ground = mix(ground, shaded, picture.a * photo_amount);
	}
	// Seasons change what is green: dry in summer, olive in autumn, dull in winter.
	float grass = smoothstep(0.0, 0.025, ground.g - max(ground.r, ground.b) * 0.97);
	// Pasture is never one flat green: paddock-sized patches (some lush, some dry),
	// tufts and combed streaks close up, and a few clover and daisy flecks. All repeats
	// divide 100 m, so moving the world back to zero is invisible. Fades with distance.
	{
		vec2 at_g = world_position.xz;
		float eye = length(CAMERA_POSITION_WORLD - world_position);
		float mid_view = 1.0 - smoothstep(40.0, 450.0, eye);
		float paddock = texture(noise, at_g / 25.0).r * 0.6 + texture(noise, at_g / 12.5).r * 0.4;
		float lushness = smoothstep(0.25, 0.75, paddock);
		// Lush patches are deeper green, dry patches are paler and yellower.
		vec3 lush_tint = vec3(0.86, 1.04, 0.80);
		vec3 dry_tint = vec3(1.16, 1.02, 0.80);
		ground *= mix(vec3(1.0), mix(dry_tint, lush_tint, lushness), grass * 0.85 * mid_view);
		// Tufts: soft dark clumps, with lighter blade tips around them.
		float clump = texture(noise, at_g / 0.5).r * 0.6 + texture(noise, at_g / 2.0).r * 0.4;
		float clump_dark = smoothstep(0.35, 0.75, clump);
		float tips = smoothstep(0.62, 0.85, texture(noise, at_g / 0.2).r);
		// Blades lean one way, as if combed by the wind: long thin streaks.
		float comb = texture(noise, at_g * vec2(1.0 / 0.125, 1.0 / 2.0)).r;
		float comb_fine = texture(noise, at_g * vec2(1.0 / 0.05, 1.0 / 0.5)).r;
		float streak = (comb - 0.5) * 0.30 + (comb_fine - 0.5) * 0.22;
		float tuft_shade = 1.0 - clump_dark * 0.20 + tips * 0.12 + streak;
		ground *= mix(1.0, tuft_shade, grass * near_ground);
		// A few clover, buttercup and daisy flecks, only where it is grass and close up.
		float near_flowers = 1.0 - smoothstep(3.0, 28.0, eye);
		float seed = texture(noise, at_g / 0.4).r;
		float where_flowers = smoothstep(0.35, 0.7, texture(noise, at_g / 12.5).r);
		float flower = step(0.965, seed) * where_flowers * grass * near_flowers;
		float kind = texture(noise, at_g / 0.5).r;
		vec3 petal = kind > 0.5 ? vec3(0.95, 0.80, 0.16) : vec3(0.92, 0.92, 0.88);
		ground = mix(ground, pow(petal, vec3(2.2)), flower * (1.0 - winter * 0.8));
	}
	vec3 season_tint = vec3(1.0)
		+ summer * vec3(0.30, 0.04, -0.10)
		+ autumn * vec3(0.18, -0.08, -0.15)
		+ winter * vec3(-0.12, -0.25, -0.05)
		+ spring * vec3(-0.05, 0.22, -0.05);
	ground *= mix(vec3(1.0), season_tint, grass);
	ground = mix(ground, vec3(0.45, 0.52, 0.60), frost * (0.15 + 0.40 * grass)
		* smoothstep(0.2, 0.8, patches + fine * 0.5));
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	if (sea <= 0.45) {
		ALBEDO = ground;
	} else {
		vec3 to_eye = CAMERA_POSITION_WORLD - world_position;
		float away = length(to_eye);
		vec3 view = to_eye / away;
		vec2 at = world_position.xz;
		// Detail fades with distance, so that the far sea does not sparkle.
		float close = 1.0 - smoothstep(60.0, 700.0, away);
		float middle = 1.0 - smoothstep(400.0, 4000.0, away);
		vec2 slope = swell(at, vec2(1.0, 2.0), 0.22, 0.9, TIME)
			+ swell(at, vec2(3.0, 2.0), 0.10, 1.3, TIME)
			+ swell(at, vec2(-2.0, 5.0), 0.05, 1.7, TIME);
		slope *= middle;
		slope += ripple(at, 20.0, vec2(0.021, 0.013), TIME) * 0.9 * middle;
		slope += ripple(at, 5.0, vec2(-0.045, 0.060), TIME) * 0.7 * close;
		vec3 wave = normalize(vec3(-slope.x, 1.0, -slope.y));
		vec3 mirrored = reflect(-view, wave);
		vec3 sky = mix(sky_horizon, sky_zenith, pow(clamp(mirrored.y, 0.0, 1.0), 0.55));
		// More mirror-like when seen at a low angle.
		float fresnel = 0.03 + 0.97 * pow(1.0 - clamp(dot(view, wave), 0.0, 1.0), 5.0);
		vec3 deep = mix(vec3(0.03, 0.17, 0.26), vec3(0.05, 0.23, 0.32), patches);
		vec3 body = mix(vec3(0.12, 0.40, 0.40), deep, smoothstep(0.7, 0.98, sea));
		vec3 water = mix(body, sky, clamp(fresnel, 0.0, 0.85));
		// Lines of surf rolling in near the shore.
		float shore = 1.0 - smoothstep(0.55, 0.92, sea);
		float broken = texture(noise, at / 12.5 + vec2(TIME * 0.03, 0.0)).r;
		float roll = sin(sea * 28.0 + TIME * 1.8 + broken * 7.0) * 0.5 + 0.5;
		float foam = shore * smoothstep(0.55, 0.95, roll * 0.6 + broken * 0.7)
			+ (1.0 - smoothstep(0.50, 0.58, sea)) * 0.7;
		water = mix(water, vec3(0.93, 0.95, 0.96), clamp(foam, 0.0, 1.0) * middle);
		float toward = max(dot(mirrored, normalize(sun_direction)), 0.0);
		float glint = pow(toward, 300.0) * 2.5 * close + pow(toward, 40.0) * 0.18;
		vec3 ocean = pow(max(water, vec3(0.0)), vec3(2.2)) + vec3(1.0, 0.92, 0.75) * glint;
		// The sea lights itself, so sun and shadow do not change its colour.
		float is_sea = smoothstep(0.45, 0.52, sea);
		ALBEDO = ground * (1.0 - is_sea);
		EMISSION = ocean * is_sea * mix(0.05, 1.0, daylight);
		SPECULAR = 0.0;
	}
}
