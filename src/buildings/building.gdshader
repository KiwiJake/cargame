// Walls and roofs. Windows are drawn by the shader, so no textures are needed.
// UV = metres along and up the wall, UV2 = size of the area that has windows,
// vertex colour = paint, with alpha 1 where windows belong.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 sun_direction = vec3(0.45, 0.68, -0.58);
// 0 by day, 1 at night: some windows are lit from inside.
uniform float night : hint_range(0.0, 1.0) = 0.0;
// 0 dry, 1 raining: darker, shinier walls and roofs.
uniform float wet : hint_range(0.0, 1.0) = 0.0;

// Aerial photo of this 1 km square, shown on roofs.
uniform sampler2D photo : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 photo_u;
uniform vec3 photo_v;
uniform float photo_amount = 0.0;

varying vec3 world_normal;
varying vec3 local_position;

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

void vertex() {
	local_position = VERTEX;
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 color = COLOR.rgb;
	vec3 emit = vec3(0.0);
	float glass = 0.0;
	float floors = floor((UV2.y + 0.2) / 2.8);
	if (COLOR.a > 0.5 && UV.x > 0.0 && UV.x < UV2.x && UV.y > 0.0 && UV.y < floors * 2.8) {
		vec2 bay = vec2(fract(UV.x / 3.0), fract(UV.y / 2.8));
		// Each window is a little different: glass tone, and some have blinds drawn.
		vec2 which = vec2(floor(UV.x / 3.0), floor(UV.y / 2.8));
		float luck = fract(sin(dot(which, vec2(12.9898, 78.233))) * 43758.5453);
		vec3 patterned = color;
		vec3 lamp = vec3(0.0);
		if (UV.y < 2.8 && floors >= 3.0) {
			// Ground floor of a tall building: a shopfront with big glass and thin posts.
			if (bay.x > 0.03 && bay.x < 0.97 && UV.y > 0.45 && UV.y < 2.55) {
				float post = abs(fract(UV.x / 1.5) - 0.5);
				if (post > 0.46) {
					patterned = vec3(0.16, 0.17, 0.18);  // Frame.
				} else {
					float up = (UV.y - 0.45) / 2.1;
					patterned = mix(vec3(0.10, 0.14, 0.18), vec3(0.36, 0.48, 0.60), up * up);
					glass = 1.0;
					patterned += (luck - 0.5) * 0.05;
					if (luck > 0.35) {
						lamp = vec3(1.0, 0.86, 0.60) * 0.55;  // Shop lights.
					}
				}
			} else if (UV.y >= 2.55) {
				patterned = color * 0.78;  // Shadow under the sign band above.
			}
		} else if (bay.x > 0.22 && bay.x < 0.78 && bay.y > 0.30 && bay.y < 0.82) {
			patterned = vec3(0.90);  // Window frame.
			if (bay.x > 0.245 && bay.x < 0.755 && bay.y > 0.33 && bay.y < 0.79
					&& abs(bay.x - 0.5) > 0.012) {
				// Glass reflects more sky towards the top.
				patterned = mix(vec3(0.12, 0.17, 0.23), vec3(0.42, 0.55, 0.68), bay.y * bay.y);
				glass = 1.0;
				patterned += (luck - 0.5) * 0.07;
				if (luck > 0.55 && luck <= 0.74) {
					lamp = mix(vec3(1.0, 0.82, 0.52), vec3(0.85, 0.92, 1.0), fract(luck * 31.0)) * 0.45;
				}
				// A blind drawn part of the way down in about one window in four.
				if (luck > 0.74 && bay.y > 0.79 - 0.46 * fract(luck * 9.0)) {
					patterned = vec3(0.80, 0.76, 0.66);
				}
			}
		} else if (bay.x > 0.20 && bay.x < 0.80 && bay.y > 0.27 && bay.y <= 0.30) {
			patterned = min(color * 1.2 + 0.08, vec3(1.0));  // Sill catching the light.
		} else if (bay.x > 0.20 && bay.x < 0.80 && bay.y > 0.21 && bay.y <= 0.27) {
			patterned = color * 0.80;  // Shadow under the sill.
		} else if (bay.x > 0.21 && bay.x < 0.79 && bay.y >= 0.82 && bay.y < 0.87) {
			patterned = color * 0.84;  // Shadow under the lintel.
		}
		// Far away, blend to an average so the windows do not flicker.
		float detail = 1.0 - smoothstep(0.12, 0.45, fwidth(UV.x / 3.0));
		color = mix(mix(color, vec3(0.30, 0.37, 0.46), 0.25), patterned, detail);
		emit = lamp * night * detail;
		glass *= detail;
	}
	vec3 n = normalize(world_normal);
	bool is_wall = abs(n.y) < 0.3;
	if (is_wall && UV.y > 0.0) {
		// Wall surface: brick courses on red walls, weatherboards on the rest.
		float fade = 1.0 - smoothstep(0.08, 0.3, fwidth(UV.y) * 8.0);
		bool brick = color.r > color.g * 1.25 && color.r > color.b * 1.4;
		float course = brick ? 0.075 : 0.18;
		float row = fract(UV.y / course);
		float line = smoothstep(0.0, 0.12, row) * (1.0 - smoothstep(0.88, 1.0, row));
		float joint = 1.0;
		if (brick) {
			float across = fract(UV.x / 0.23 + 0.5 * mod(floor(UV.y / course), 2.0));
			joint = smoothstep(0.0, 0.05, across) * (1.0 - smoothstep(0.95, 1.0, across));
		}
		float surface = mix(1.0, mix(0.82, 1.0, line * joint), brick ? 1.0 : 0.7);
		color *= mix(1.0, surface, fade);
		// Mottled paint and bricks, never quite one flat colour.
		float soften = 1.0 - smoothstep(0.15, 0.6, fwidth(UV.x));
		float mottle = value_noise(UV * vec2(0.4, 0.55)) * 0.65 + value_noise(UV * vec2(2.6, 3.1)) * 0.35 * soften;
		color *= 0.86 + 0.28 * mottle;
		// Rain streaks running down from the roof edge and below the sills.
		float streak = value_noise(vec2(UV.x * 3.5, UV.y * 0.13));
		float from_top = 1.0 - smoothstep(0.0, 7.0, UV2.y - UV.y);
		color *= 1.0 - 0.20 * smoothstep(0.55, 0.95, streak) * (0.35 + 0.65 * from_top) * soften;
		// Dirt along the foot of the wall, and sun-fade high up.
		color *= mix(0.78, 1.0, smoothstep(0.0, 1.2, UV.y));
		// A concrete plinth at the foot of the wall.
		if (UV.y < 0.4) {
			color = mix(color, vec3(0.50, 0.49, 0.47), 0.55) * 0.85;
		}
		// The shadow under the eaves of a low building.
		if (UV2.y > 1.5 && UV2.y <= 5.0 && UV2.y - UV.y < 0.4) {
			color *= mix(0.62, 1.0, clamp((UV2.y - UV.y) / 0.4, 0.0, 1.0));
		}
		// Cornice at the top of a tall wall: a pale band with a shadow under it.
		float below_top = UV2.y - UV.y;
		if (UV2.y > 5.0 && below_top > 0.0) {
			if (below_top < 0.32) {
				color = min(color * 1.14 + 0.04, vec3(1.0));
			} else if (below_top < 0.5) {
				color *= 0.80;
			}
		}
	} else if (is_wall && UV.y < -0.001) {
		// Below floor level, where the ground falls away: a concrete block foundation.
		float below = -UV.y;
		float fade = 1.0 - smoothstep(0.1, 0.35, fwidth(UV.y) * 5.0);
		float soften = 1.0 - smoothstep(0.15, 0.6, fwidth(UV.x));
		vec3 stone = mix(vec3(0.44, 0.43, 0.41), color, 0.18);
		// Blocks 400 by 200 mm, laid half over each other.
		float row = fract(below / 0.2);
		float across = fract(UV.x / 0.4 + 0.5 * mod(floor(below / 0.2), 2.0));
		float mortar = smoothstep(0.0, 0.07, row) * (1.0 - smoothstep(0.93, 1.0, row))
			* smoothstep(0.0, 0.035, across) * (1.0 - smoothstep(0.965, 1.0, across));
		stone *= mix(1.0, mix(0.74, 1.0, mortar), fade);
		stone *= 0.84 + 0.32 * value_noise(UV * vec2(0.7, 0.9));
		// A post every three metres breaks up a long wall.
		float post = fract(UV.x / 3.0);
		if (post < 0.09) {
			stone *= mix(1.0, 1.12, soften);
		} else if (post < 0.13) {
			stone *= mix(1.0, 0.70, soften);
		}
		// Slotted vents under the floor.
		if (post > 0.46 && post < 0.66 && below > 0.28 && below < 0.50) {
			float slot = step(0.5, fract(UV.x / 0.07));
			stone = mix(stone, vec3(0.07) + 0.10 * slot, fade);
		}
		// Where the drop is deep, some bays have a small basement window.
		float lucky = hash21(vec2(floor(UV.x / 3.0), 7.0));
		if (COLOR.a > 0.5 && UV.x > 0.0 && UV.x < UV2.x && lucky > 0.45
				&& post > 0.30 && post < 0.82 && below > 0.85 && below < 1.65) {
			if (post > 0.325 && post < 0.795 && below > 0.91 && below < 1.59
					&& abs(post - 0.56) > 0.012) {
				stone = mix(stone, vec3(0.13, 0.18, 0.24), fade);
				glass = fade;
				if (lucky > 0.85) {
					emit = vec3(1.0, 0.82, 0.52) * 0.35 * night * fade;
				}
			} else {
				stone = mix(stone, vec3(0.80), fade);
			}
		}
		// A ledge where the house sits on the foundation, with its shadow.
		if (below < 0.10) {
			stone = min(color * 1.10 + 0.04, vec3(1.0));
			glass = 0.0;
		} else if (below < 0.24) {
			stone *= 0.68;
		}
		color = stone;
	} else if (n.y > 0.2 && n.y < 0.95 && COLOR.a < 0.5) {
		// Pitched roof: corrugated iron ribs or tile courses.
		float ribs = fract((local_position.x * 0.8 + local_position.z * 0.6) / 0.18);
		float fade = 1.0 - smoothstep(0.1, 0.35, fwidth(local_position.x * 0.8 + local_position.z * 0.6) / 0.18 * 2.0);
		color *= mix(1.0, 0.88 + 0.12 * smoothstep(0.0, 0.5, ribs) * (1.0 - smoothstep(0.5, 1.0, ribs)) * 2.0, fade);
		// Sheets weather unevenly, with rust and moss patches.
		float patch_tone = value_noise(local_position.xz * 0.35);
		color *= 0.88 + 0.24 * patch_tone;
		color = mix(color, color * vec3(0.78, 0.88, 0.62), smoothstep(0.65, 0.9, value_noise(local_position.xz * 0.8 + 7.0)) * 0.5);
	} else if (n.y >= 0.95 && COLOR.a < 0.5) {
		// Flat roof: membrane or gravel, stained in places, with a fine grain.
		float stain = value_noise(local_position.xz * 0.3);
		float grain = hash21(floor(local_position.xz * 6.0));
		color *= 0.86 + 0.22 * stain + 0.06 * (grain - 0.5);
	}
	if (photo_amount > 0.0 && COLOR.a < 0.5 && n.y > 0.35) {
		vec3 at_photo = vec3(local_position.x, local_position.z, 1.0);
		vec4 picture = texture(photo, vec2(dot(photo_u, at_photo), dot(photo_v, at_photo)));
		color = mix(color, picture.rgb, picture.a * photo_amount);
	}
	// Rain darkens the surface.
	color *= mix(1.0, 0.80, wet * (1.0 - glass));
	ALBEDO = pow(color, vec3(2.2));
	// Glass is smooth and reflects the sky; walls and roofs are rough, less so when wet.
	ROUGHNESS = mix(mix(0.9, 0.5, wet), 0.07, glass);
	SPECULAR = mix(mix(0.2, 0.45, wet), 0.9, glass);
	METALLIC = 0.3 * glass;
	EMISSION = emit;
}
