extends RefCounted
## One soft, ragged puff of smoke or steam, drawn as a flat picture that always faces the
## camera (a billboard). Many of them, turned at random and growing, overlap into a billowing
## cloud. The picture is made here in code the first time it is needed (no image file).
##
## Used by the car's tyre smoke (tyre_smoke.gd) and the train chimneys (rail_system.gd).

const SIZE := 128

static var _mesh: QuadMesh


## A one-metre square with the puff picture on it. Particles scale it as they grow.
static func mesh() -> QuadMesh:
	if _mesh != null:
		return _mesh
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.frequency = 0.035
	noise.seed = 11
	for y in SIZE:
		for x in SIZE:
			var dx := (float(x) + 0.5) / float(SIZE) * 2.0 - 1.0
			var dy := (float(y) + 0.5) / float(SIZE) * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			# A soft disc whose edge is eaten into by the noise, so no two edges look alike.
			var body := 1.0 - smoothstep(0.3, 1.0, r)
			var alpha := smoothstep(0.0, 0.55, body + (n - 0.5) * 0.8) * smoothstep(0.0, 0.25, body)
			# Lit from above: lighter at the top, darker low down and in the thick parts.
			var shade := clampf(0.8 + 0.25 * n - 0.2 * (dy * 0.5 + 0.5) - 0.12 * body, 0.0, 1.0)
			image.set_pixel(x, y, Color(shade, shade, shade, clampf(alpha, 0.0, 1.0)))
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.disable_receive_shadows = true
	# A puff right in front of the camera fades out instead of blocking the view.
	material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	material.distance_fade_min_distance = 1.8
	material.distance_fade_max_distance = 4.5
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = material
	_mesh = quad
	return _mesh


## Puffs closer to the camera than 1.8 m are invisible and they fade in fully by 4.5 m, so no
## smoke ever shows inside the cabin around the driver.
## Sets up a particle emitter to make puffs: "life" seconds, "amount" at a time, growing from
## "start" to "grow" metres across, rising at "rise_min" to "rise_max" m/s and fading after it
## reaches "alpha". The puffs stay where they were made, so a moving source leaves a trail.
static func setup(puffs: CPUParticles3D, amount: int, life: float, start: float, grow: float,
		rise_min: float, rise_max: float, alpha: float, tint: Color) -> void:
	puffs.mesh = mesh()
	puffs.amount = amount
	puffs.lifetime = life
	puffs.local_coords = false
	puffs.draw_order = CPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	puffs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puffs.direction = Vector3.UP
	puffs.spread = 22.0
	puffs.initial_velocity_min = rise_min
	puffs.initial_velocity_max = rise_max
	puffs.gravity = Vector3(0.35, 0.25, 0.0)
	puffs.damping_min = 0.6
	puffs.damping_max = 1.4
	puffs.angle_min = 0.0
	puffs.angle_max = 360.0
	puffs.angular_velocity_min = -30.0
	puffs.angular_velocity_max = 30.0
	puffs.scale_amount_min = 0.8
	puffs.scale_amount_max = 1.25
	puffs.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puffs.emission_sphere_radius = maxf(start * 0.4, 0.1)
	var size := Curve.new()
	size.add_point(Vector2(0.0, start))
	size.add_point(Vector2(0.35, start + (grow - start) * 0.7))
	size.add_point(Vector2(1.0, grow))
	puffs.scale_amount_curve = size
	var fade := Gradient.new()
	fade.set_color(0, Color(tint, 0.0))
	fade.set_color(1, Color(tint, 0.0))
	fade.add_point(0.07, Color(tint, alpha))
	fade.add_point(0.5, Color(tint, alpha * 0.7))
	fade.add_point(0.8, Color(tint, alpha * 0.3))
	puffs.color_ramp = fade
