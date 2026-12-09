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
// Choices made once for a whole wall. They must not be worked out for each pixel: there
// the wall's size wavers by a hair, which flips the choice and speckles the windows.
varying flat float building_style;
varying flat float door_chance;
varying flat float storeys;
varying flat float bays;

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
	building_style = hash21(vec2(floor(UV2.y * 10.0 + 0.5),
		floor((COLOR.r * 7.0 + COLOR.g * 3.0 + COLOR.b) * 50.0 + 0.5)));
	door_chance = hash21(vec2(floor(UV2.x + 0.5), building_style * 91.0));
	storeys = floor((UV2.y + 0.2) / 2.8);
	bays = floor(UV2.x / 3.0 + 0.5);
}

void fragment() {
	vec3 color = COLOR.rgb;
	vec3 emit = vec3(0.0);
	float glass = 0.0;
	float floors = storeys;
	// One look for each building, from its paint and height.
	float style = building_style;
	// 1 on plain wall, 0 on glass, frames and doors, which do not weather like paint.
	float bare = 1.0;
	if (COLOR.a > 0.9 && UV.x > 0.0 && UV.x < UV2.x && UV.y > 0.0 && UV.y < floors * 2.8) {
		vec2 bay = vec2(fract(UV.x / 3.0), fract(UV.y / 2.8));
		// Each window is a little different: glass tone, curtains and blinds.
		vec2 which = vec2(floor(UV.x / 3.0), floor(UV.y / 2.8));
		float luck = fract(sin(dot(which, vec2(12.9898, 78.233))) * 43758.5453);
		bool low = floors < 3.0;
		vec3 patterned = color;
		vec3 lamp = vec3(0.0);
		float solid_part = 0.0;  // How much of this point is not plain wall.
		// Low buildings: a front door on some walls.
		float columns = bays;
		float chance = door_chance;
		bool door_bay = low && which.y < 0.5 && columns >= 2.0 && chance < 0.6
			&& which.x == floor(fract(chance * 7.3) * columns);
		if (UV.y < 2.8 && floors >= 3.0) {
			// Ground floor of a tall building: a shopfront with a recessed doorway.
			float shop = floor(UV.x / 6.0);
			vec3 sign_paint = 0.25 + 0.35 * vec3(hash21(vec2(shop, 1.0)),
				hash21(vec2(shop, 2.0)), hash21(vec2(shop, 3.0)));
			float along = fract(UV.x / 6.0) * 6.0;
			if (along < 0.22 || along > 5.78) {
				patterned = color * 0.92;  // Pier between two shops.
			} else if (UV.y >= 2.38) {
				patterned = UV.y < 2.46 ? vec3(0.10) : sign_paint;  // Fascia board.
				solid_part = 1.0;
			} else if (UV.y < 0.42) {
				patterned = vec3(0.20, 0.20, 0.21);  // Stall board.
				solid_part = 1.0;
			} else {
				solid_part = 1.0;
				bool doorway = along > 2.45 && along < 3.55;
				float post = abs(fract(along / 1.4) - 0.5);
				if (post > 0.47 || abs(along - 2.45) < 0.05 || abs(along - 3.55) < 0.05) {
					patterned = vec3(0.14, 0.15, 0.16);  // Frame.
				} else {
					float up = (UV.y - 0.42) / 1.96;
					patterned = mix(vec3(0.08, 0.10, 0.13), vec3(0.34, 0.45, 0.56), up * up);
					// Shelves and goods seen dimly inside.
					float shelf = step(fract(UV.y / 0.55), 0.55) * step(UV.y, 1.7);
					vec3 goods = vec3(hash21(floor(vec2(UV.x / 0.28, UV.y / 0.55))),
						hash21(floor(vec2(UV.x / 0.28, UV.y / 0.55)) + 5.0), 0.4);
					patterned = mix(patterned, goods * 0.4, shelf * 0.45 * (doorway ? 0.0 : 1.0));
					if (doorway) {
						patterned *= 0.55;
					}
					glass = 0.8;
					if (hash21(vec2(shop, 4.0)) > 0.75) {
						// Lights left on: brightest near the ceiling, with the goods dark
						// against it, so that the inside can still be made out.
						float strip = step(0.72, fract(along / 1.1)) * step(2.05, UV.y);
						lamp = vec3(1.0, 0.86, 0.60) * (0.07 + 0.15 * smoothstep(0.9, 2.3, UV.y)
							+ 0.35 * strip) * (1.0 - 0.65 * shelf);
					}
				}
			}
		} else if (door_bay) {
			float x = bay.x * 3.0 - 1.5;  // Metres from the middle of the door.
			float pick = fract(chance * 23.0);
			vec3 paint = pick < 0.25 ? vec3(0.45, 0.12, 0.10) : pick < 0.5 ? vec3(0.12, 0.20, 0.34)
				: pick < 0.75 ? vec3(0.34, 0.22, 0.13) : vec3(0.15, 0.27, 0.20);
			if (abs(x) < 0.46 && UV.y < 2.15) {
				patterned = paint;
				solid_part = 1.0;
				bool panel = abs(abs(x) - 0.2) < 0.13 && (abs(UV.y - 0.62) < 0.34 || abs(UV.y - 1.35) < 0.26);
				if (panel) {
					patterned *= 0.78;
				}
				if (abs(x) < 0.3 && abs(UV.y - 1.86) < 0.14) {
					patterned = vec3(0.30, 0.40, 0.50);  // Window light in the door.
					glass = 1.0;
				}
				if (length(vec2(x - 0.34, UV.y - 1.02)) < 0.045) {
					patterned = vec3(0.85, 0.72, 0.35);  // Handle.
				}
			} else if (abs(x) < 0.56 && UV.y < 2.25) {
				patterned = vec3(0.90);  // Door frame.
				solid_part = 1.0;
			} else if (abs(x) < 0.85 && UV.y >= 2.42 && UV.y < 2.58) {
				patterned = vec3(0.86);  // Small hood over the door.
				solid_part = 1.0;
			} else if (abs(x) < 0.85 && UV.y >= 2.12 && UV.y < 2.42) {
				patterned = color * 0.68;  // Its shadow.
			}
		} else {
			// The window opening, as shares of the bay: left, right, bottom, top.
			vec4 hole = vec4(0.20, 0.80, 0.30, 0.80);
			vec3 frame = vec3(0.91, 0.91, 0.89);
			bool ribbon = false;
			if (!low) {
				if (style < 0.36) {
					hole = vec4(0.24, 0.76, 0.24, 0.86);
				} else if (style < 0.68) {
					hole = vec4(0.015, 0.985, 0.34, 0.82);  // Long office windows.
					frame = vec3(0.20, 0.22, 0.24);
					ribbon = true;
				} else {
					hole = vec4(0.15, 0.85, 0.20, 0.85);
					frame = vec3(0.34, 0.27, 0.22);
				}
			}
			// Metres from the window's lower left corner, and its size.
			vec2 at = vec2((bay.x - hole.x) * 3.0, (bay.y - hole.z) * 2.8);
			vec2 size = vec2((hole.y - hole.x) * 3.0, (hole.w - hole.z) * 2.8);
			if (at.x > 0.0 && at.x < size.x && at.y > 0.0 && at.y < size.y) {
				solid_part = 1.0;
				float edge = min(min(at.x, size.x - at.x), min(at.y, size.y - at.y));
				bool bar = abs(at.x - size.x * 0.5) < 0.028 || (low && abs(at.y - size.y * 0.72) < 0.025);
				if (ribbon) {
					bar = abs(fract(at.x / 0.98) - 0.5) > 0.472;
				}
				if (edge < 0.065 || bar) {
					patterned = frame;
				} else {
					// Glass reflects more sky towards the top, with the odd cloud in it.
					float up = at.y / size.y;
					patterned = mix(vec3(0.07, 0.10, 0.14), vec3(0.40, 0.53, 0.68), up * up);
					patterned += (luck - 0.5) * 0.06
						+ 0.13 * smoothstep(0.55, 0.85, value_noise(UV * vec2(0.45, 0.8) + 3.0));
					glass = 1.0;
					if (luck > 0.55 && luck <= 0.72) {
						lamp = mix(vec3(1.0, 0.82, 0.52), vec3(0.85, 0.92, 1.0), fract(luck * 31.0)) * 0.45;
					}
					float side = min(at.x, size.x - at.x) / size.x;
					if (low && luck < 0.45 && side < 0.17 + 0.07 * (1.0 - up)) {
						// Curtains drawn back to the sides.
						patterned = mix(vec3(0.74, 0.68, 0.56), vec3(0.52, 0.30, 0.28), step(0.22, luck))
							* (0.82 + 0.18 * step(0.5, fract(at.x / 0.09)));
						glass = 0.3;
					} else if (luck > 0.74 && up > 1.0 - 0.6 * fract(luck * 9.0)) {
						patterned = vec3(0.80, 0.76, 0.66) * (0.9 + 0.1 * step(0.5, fract(at.y / 0.06)));
						glass = 0.3;
					}
				}
				// The window sits back in the wall: shade under the top and one side.
				if (size.y - at.y < 0.13 || at.x < 0.07) {
					patterned *= 0.62;
					lamp *= 0.6;
				}
			} else {
				bool across = at.x > -0.09 && at.x < size.x + 0.09;
				if (across && at.y <= 0.0 && at.y > -0.09) {
					patterned = min(color * 1.18 + 0.10, vec3(1.0));  // Sill catching the light.
					solid_part = 1.0;
				} else if (across && at.y <= -0.09 && at.y > -0.22) {
					patterned = color * 0.74;  // Shadow under the sill.
				} else if (low && across && at.y > -0.01 && at.y < size.y + 0.09) {
					patterned = vec3(0.88, 0.88, 0.85);  // Timber trim around the window.
					solid_part = 1.0;
				} else if (!ribbon && across && at.y >= size.y && at.y < size.y + 0.17) {
					patterned = min(color * 1.12 + 0.05, vec3(1.0));  // Lintel.
				} else if (!low && style < 0.36 && (bay.x < 0.07 || bay.x > 0.93)) {
					patterned = min(color * 1.12 + 0.04, vec3(1.0));  // Columns up the face.
				} else if (!low && (bay.y > 0.955 || bay.y < 0.025)) {
					patterned = color * (ribbon ? 1.18 : 0.88);  // Line of each floor.
				}
			}
		}
		// Far away, blend to an average so the windows do not flicker.
		float detail = 1.0 - smoothstep(0.12, 0.45, fwidth(UV.x / 3.0));
		color = mix(mix(color, vec3(0.30, 0.37, 0.46), 0.25), patterned, detail);
		emit = lamp * night * detail;
		glass *= detail;
		bare = 1.0 - solid_part * detail;
	}
	vec3 n = normalize(world_normal);
	bool is_wall = abs(n.y) < 0.3;
	// Modern houses (see modern_house.gd): alpha 0.75 brick, 0.25 glass, 0.15 plain.
	bool modern_brick = COLOR.a > 0.6 && COLOR.a < 0.9;
	if (COLOR.a > 0.2 && COLOR.a < 0.3) {
		color = mix(color, vec3(0.36, 0.45, 0.55),
			0.5 * smoothstep(0.35, 0.8, value_noise(local_position.xy * 0.9 + local_position.z)));
		glass = 1.0;
	} else if (COLOR.a > 0.3 && COLOR.a < 0.36) {
		// Inside a house (see house_interior.gd): lit from within, so rooms are never dark.
		emit += pow(max(color, vec3(0.0)), vec3(2.2)) * 0.6;
	} else if (COLOR.a >= 0.36 && COLOR.a < 0.4) {
		// Daylight in a window seen from inside; dark at night.
		emit += pow(max(color, vec3(0.0)), vec3(2.2)) * mix(1.0, 0.04, night);
		color = mix(color, vec3(0.04, 0.05, 0.08), night);
	} else if (COLOR.a > 0.1 && COLOR.a < 0.2) {
		float grain = value_noise(local_position.xz * 7.0 + local_position.y * 5.0);
		color *= 0.88 + 0.24 * grain;
	} else if (modern_brick && is_wall && UV.y > 0.0) {
		// Long pale bricks with light mortar, kept fresh-looking.
		float fade = 1.0 - smoothstep(0.1, 0.35, fwidth(UV.y) * 9.0);
		float course = floor(UV.y / 0.09);
		float across = UV.x / 0.28 + 0.5 * mod(course, 2.0);
		float row = fract(UV.y / 0.09);
		float mortar = smoothstep(0.0, 0.14, row) * (1.0 - smoothstep(0.86, 1.0, row))
			* smoothstep(0.0, 0.05, fract(across)) * (1.0 - smoothstep(0.95, 1.0, fract(across)));
		vec3 brick = color * (0.90 + 0.20 * hash21(vec2(floor(across), course)));
		color = mix(color, mix(vec3(0.80, 0.77, 0.70), brick, mortar), fade);
	} else if (is_wall && UV.y > 0.0) {
		// Wall surface: brick courses on red walls, weatherboards on the rest.
		float fade = 1.0 - smoothstep(0.08, 0.3, fwidth(UV.y) * 8.0);
		vec3 finished = color;  // Glass, frames and doors are put back after.
		bool brick = COLOR.r > COLOR.g * 1.25 && COLOR.r > COLOR.b * 1.4;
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
		color *= 1.0 - 0.11 * smoothstep(0.55, 0.95, streak) * (0.35 + 0.65 * from_top) * soften;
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
		color = mix(finished, color, bare);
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
		if (COLOR.a > 0.9 && UV.x > 0.0 && UV.x < UV2.x && lucky > 0.45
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
	} else if (n.y > 0.2 && n.y < 0.95 && COLOR.a < 0.08) {
		// Pitched roof: corrugated iron ribs or tile courses.
		float ribs = fract((local_position.x * 0.8 + local_position.z * 0.6) / 0.18);
		float fade = 1.0 - smoothstep(0.1, 0.35, fwidth(local_position.x * 0.8 + local_position.z * 0.6) / 0.18 * 2.0);
		color *= mix(1.0, 0.88 + 0.12 * smoothstep(0.0, 0.5, ribs) * (1.0 - smoothstep(0.5, 1.0, ribs)) * 2.0, fade);
		// Sheets weather unevenly, with rust and moss patches.
		float patch_tone = value_noise(local_position.xz * 0.35);
		color *= 0.88 + 0.24 * patch_tone;
		color = mix(color, color * vec3(0.78, 0.88, 0.62), smoothstep(0.65, 0.9, value_noise(local_position.xz * 0.8 + 7.0)) * 0.5);
	} else if (n.y >= 0.95 && COLOR.a < 0.08) {
		// Flat roof: membrane or gravel, stained in places, with a fine grain.
		float stain = value_noise(local_position.xz * 0.3);
		float grain = hash21(floor(local_position.xz * 6.0));
		color *= 0.86 + 0.22 * stain + 0.06 * (grain - 0.5);
	}
	if (photo_amount > 0.0 && COLOR.a < 0.08 && n.y > 0.35) {
		vec3 at_photo = vec3(local_position.x, local_position.z, 1.0);
		vec4 picture = texture(photo, vec2(dot(photo_u, at_photo), dot(photo_v, at_photo)));
		color = mix(color, picture.rgb, picture.a * photo_amount);
	}
	// Rain darkens the surface.
	color *= mix(1.0, 0.80, wet * (1.0 - glass));
	ALBEDO = pow(max(color, vec3(0.0)), vec3(2.2));
	// Glass is smooth and reflects the sky; walls and roofs are rough, less so when wet.
	ROUGHNESS = mix(mix(0.9, 0.5, wet), 0.07, glass);
	SPECULAR = mix(mix(0.2, 0.45, wet), 0.9, glass);
	METALLIC = 0.3 * glass;
	EMISSION = emit;
}
