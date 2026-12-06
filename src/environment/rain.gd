extends GPUParticles3D
## Falling rain around the camera. Streaks are drawn only near the eye, so it costs
## little, and they stay in the world while the car drives through them.

const HEIGHT := 9.0

var _paint: StandardMaterial3D
var _motion: ParticleProcessMaterial
var _hole := 0.0


func _init() -> void:
	amount = 7000
	lifetime = 0.5
	local_coords = false
	emitting = false
	visibility_aabb = AABB(Vector3(-22, -14, -22), Vector3(44, 28, 44))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var motion := ParticleProcessMaterial.new()
	# A flat ring (a disc when the hole is 0) over the camera. The hole keeps rain from being
	# made right above the camera when it sits inside the car.
	_motion = motion
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	motion.emission_ring_axis = Vector3.UP
	motion.emission_ring_height = 1.0
	motion.emission_ring_radius = 18.0
	motion.emission_ring_inner_radius = 0.0
	motion.direction = Vector3(0.12, -1.0, 0.04)
	motion.spread = 2.0
	motion.initial_velocity_min = 22.0
	motion.initial_velocity_max = 28.0
	motion.gravity = Vector3(0.0, -9.8, 0.0)
	motion.particle_flag_align_y = true
	# Streaks vanish when they touch a collider box (the car's shield, see main.gd).
	motion.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	process_material = motion
	_paint = StandardMaterial3D.new()
	var streak := QuadMesh.new()
	streak.size = Vector2(0.005, 0.32)
	var paint := _paint
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.albedo_color = Color(0.78, 0.84, 0.92, 0.16)
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.no_depth_test = false
	paint.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	paint.distance_fade_min_distance = 17.0
	paint.distance_fade_max_distance = 6.0
	streak.material = paint
	draw_pass_1 = streak


## 0 = none, 1 = heavy.
func set_amount_of_rain(amount_of_rain: float) -> void:
	emitting = amount_of_rain > 0.03
	amount_ratio = clampf(amount_of_rain, 0.05, 1.0)


## No rain is made within this many metres (sideways) of the camera. Used inside the car.
func set_clear_zone(radius: float) -> void:
	if is_equal_approx(radius, _hole):
		return
	_hole = radius
	_motion.emission_ring_inner_radius = minf(radius, 15.0)


## Wind slants the rain. 0 = still, 1 = strong.
func set_wind(wind: float) -> void:
	_motion.direction = Vector3(0.04 + 0.28 * wind, -1.0, 0.02 + 0.08 * wind)


## Streaks are drawn without lighting, so they would glow white at night. 1 = day, 0 = night.
func set_daylight(daylight: float) -> void:
	var shade := lerpf(0.22, 1.0, daylight)
	_paint.albedo_color = Color(0.78 * shade, 0.84 * shade, 0.92 * shade, lerpf(0.10, 0.16, daylight))


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		global_position = camera.global_position + Vector3(0.0, HEIGHT, 0.0)
