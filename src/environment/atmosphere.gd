extends Node3D
## Sky, haze, sunlight, the time of day and the weather.
##
## The sun crosses the sky from east to west (the midday sun is in the north), the sky
## turns orange at sunrise and sunset and dark at night with stars and a moon, and the
## weather can be clear, overcast or rainy. Everything that depends on it is announced
## with sky_changed, so the world and the car can follow.

const SKY_SHADER = preload("res://src/environment/sky.gdshader")
const Rain = preload("res://src/environment/rain.gd")
## Matches the sky colour at the horizon, so distant hills fade into the sky.
const HAZE_COLOR := Color(0.66, 0.78, 0.90)
## Haze starts here and thickens up to HAZE_END metres.
const HAZE_BEGIN := 600.0
const HAZE_END := 140000.0
## Direction from the ground towards the sun at the start (north is -Z).
const SUN_DIRECTION := Vector3(0.45, 0.68, -0.58)

## Game hours that pass in one real minute, for each speed: stopped, normal, fast.
const SPEEDS := [0.0, 1.0, 12.0]
const SPEED_NAMES := ["time stopped", "time passes slowly", "time passes quickly"]
const WEATHER_NAMES := ["Clear", "Overcast", "Rain"]

## The state of the sky changed. Keys: daylight (1 by day, 0 at night), night, wet (0 to 1),
## rain (0 to 1), light_direction, headlights (0 to 1).
signal sky_changed(state: Dictionary)

var environment: Environment
var sun: DirectionalLight3D
## Hour of the day, 0 to 24. The game starts in the afternoon.
var hour := 14.0
## 0 clear, 1 overcast, 2 rain.
var weather := 0
var speed_index := 0

var _sky_material: ShaderMaterial
var _rain: Node
var _cover := 0.0  # Cloud cover now, easing towards its target.
var _rain_now := 0.0
var _wet := 0.0
var _light_direction := SUN_DIRECTION.normalized()
var _daylight := 1.0
var _timer := 0.0
var _changed := true


func _ready() -> void:
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = _sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256  # Gives the car's paint and glass something to reflect.
	sky.process_mode = Sky.PROCESS_MODE_REALTIME  # Whole reflection image each frame: no part-updated flicker.
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = HAZE_COLOR
	environment.fog_density = 0.92
	environment.fog_depth_begin = HAZE_BEGIN
	environment.fog_depth_end = HAZE_END
	environment.fog_depth_curve = 0.42
	environment.fog_sky_affect = 0.0
	# Light affects the car, trees, buildings, roads and ground.
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.8, 0.88)
	environment.ambient_light_energy = 0.55
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Film-like colours: bright areas roll off softly instead of clipping to flat white.
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.1
	# Soft shading in corners and under things, which makes the world feel solid.
	environment.ssao_enabled = true
	environment.ssao_radius = 1.4
	environment.ssao_intensity = 1.6
	environment.ssao_power = 1.5
	# Reflections of the scene in wet roads and the car's glass, and a touch of film-like colour.
	environment.ssr_enabled = true
	environment.ssr_max_steps = 48
	environment.ssr_fade_in = 0.15
	environment.ssr_fade_out = 2.0
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.08
	# A faint glow round the brightest things: sun on water, shop boards, headlights.
	environment.glow_enabled = true
	environment.glow_intensity = 0.5
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 2.2  # Only really bright things bloom, not small glints.
	var node := WorldEnvironment.new()
	node.environment = environment
	add_child(node)
	sun = DirectionalLight3D.new()
	sun.basis = Basis.looking_at(-SUN_DIRECTION.normalized(), Vector3.UP)
	sun.light_energy = 0.95
	sun.light_color = Color(1.0, 0.96, 0.88)
	# Shadows are drawn near the car only, which keeps them cheap.
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 140.0
	sun.shadow_blur = 1.5
	add_child(sun)
	_rain = Rain.new()
	add_child(_rain)
	_apply()


func _process(delta: float) -> void:
	var previous_hour := hour
	hour = fposmod(hour + SPEEDS[speed_index] * delta / 60.0, 24.0)
	if hour != previous_hour:
		_changed = true
	# Clouds and rain build up and clear slowly; roads dry slowly after rain.
	var cover_target := 0.0 if weather == 0 else (0.7 if weather == 1 else 1.0)
	var rain_target := 1.0 if weather == 2 else 0.0
	var cover_before := _cover
	var rain_before := _rain_now
	var wet_before := _wet
	_cover = move_toward(_cover, cover_target, delta / 12.0)
	_rain_now = move_toward(_rain_now, rain_target, delta / 6.0)
	_wet = move_toward(_wet, 1.0 if _rain_now > 0.3 else 0.0,
		delta / (20.0 if _rain_now > 0.3 else 150.0))
	if _cover != cover_before or _rain_now != rain_before or _wet != wet_before:
		_changed = true
	_timer -= delta
	if _changed and _timer <= 0.0:
		_timer = 0.3  # Changing the sky every frame would keep its reflections busy.
		_changed = false
		_apply()


## The state that other parts of the game follow.
func state() -> Dictionary:
	return {"daylight": _daylight, "night": 1.0 - _daylight, "wet": _wet, "rain": _rain_now,
		"light_direction": _light_direction,
		"headlights": clampf((0.55 - _daylight) * 2.5 + 0.25 * _cover + 0.2 * _rain_now, 0.0, 1.0)}


## "14:30", for the screen.
func clock() -> String:
	var whole := floori(hour)
	return "%02d:%02d" % [whole, floori((hour - whole) * 60.0)]


func describe() -> String:
	return "%s, %s" % [clock(), WEATHER_NAMES[weather]]


## Keeps rain from being made over a camera that sits inside the car (0 = no clear zone).
func set_rain_clear_zone(radius: float) -> void:
	_rain.set_clear_zone(radius)


## Cycles stopped, slow, fast. Returns a line for the screen.
func cycle_speed() -> String:
	speed_index = (speed_index + 1) % SPEEDS.size()
	return "%s (%s)" % [SPEED_NAMES[speed_index].capitalize(), clock()]


func skip_hours(hours: float) -> String:
	hour = fposmod(hour + hours, 24.0)
	_changed = true
	_timer = 0.0
	return clock()


## Cycles clear, overcast, rain. Returns a line for the screen.
func cycle_weather() -> String:
	weather = (weather + 1) % WEATHER_NAMES.size()
	_changed = true
	return "%s, %s" % [WEATHER_NAMES[weather], clock()]


func _apply() -> void:
	var angle := (hour - 6.0) / 12.0 * PI
	var sun_direction := Vector3(cos(angle), sin(angle) * 0.78, -0.45 * sin(angle)).normalized()
	var elevation := sun_direction.y
	_daylight = smoothstep(-0.10, 0.22, elevation)
	# Strongest orange when the sun is on the horizon.
	var warm := clampf(1.0 - absf(elevation) / 0.30, 0.0, 1.0)
	var dim := lerpf(0.06, 1.0, _daylight) * (1.0 - 0.3 * _rain_now)

	var horizon := Color(0.66, 0.78, 0.90).lerp(Color(0.95, 0.58, 0.38), warm * 0.75)
	horizon = Color(0.04, 0.055, 0.10).lerp(horizon, _daylight)
	var zenith := Color(0.16, 0.36, 0.70).lerp(Color(0.25, 0.32, 0.58), warm * 0.5)
	zenith = Color(0.008, 0.015, 0.05).lerp(zenith, _daylight)
	horizon = horizon.lerp(Color(0.60, 0.62, 0.66) * dim, _cover * 0.85)
	zenith = zenith.lerp(Color(0.42, 0.46, 0.52) * dim, _cover * 0.85)
	horizon.a = 1.0
	zenith.a = 1.0

	# The sun by day, the moon by night.
	var energy: float
	var colour: Color
	if elevation > -0.04:
		_light_direction = sun_direction
		energy = 0.95 * smoothstep(-0.02, 0.25, elevation)
		colour = Color(1.0, 0.58, 0.30).lerp(Color(1.0, 0.96, 0.88), smoothstep(0.0, 0.35, elevation))
		energy *= 1.0 - 0.65 * _cover
	else:
		_light_direction = -sun_direction
		energy = 0.2 * (1.0 - smoothstep(-0.15, -0.04, elevation)) \
			* (1.0 - 0.6 * _cover)
		colour = Color(0.55, 0.65, 1.0)
	sun.light_energy = energy
	sun.light_color = colour
	sun.basis = Basis.looking_at(-_light_direction, Vector3.UP)
	sun.visible = energy > 0.005

	_sky_material.set_shader_parameter("horizon_color", horizon)
	_sky_material.set_shader_parameter("zenith_color", zenith)
	_sky_material.set_shader_parameter("ground_color", horizon * 0.65)
	_sky_material.set_shader_parameter("sun_color",
		Color(1.0, 0.95, 0.82).lerp(Color(0.62, 0.68, 0.8), 1.0 - _daylight) if elevation > -0.04 \
		else Color(0.62, 0.68, 0.8))
	_sky_material.set_shader_parameter("cloud_cover", lerpf(0.45, 1.0, _cover))
	var cloud_tint := Color(1.0, 0.85, 0.75).lerp(Color.WHITE, 1.0 - warm * 0.6)
	_sky_material.set_shader_parameter("cloud_light", Color(1.0, 0.99, 0.97) * cloud_tint * dim)
	_sky_material.set_shader_parameter("cloud_dark", Color(0.62, 0.67, 0.76) * dim)
	_sky_material.set_shader_parameter("night", (1.0 - _daylight) * (1.0 - _cover))

	environment.fog_light_color = horizon
	environment.fog_depth_begin = HAZE_BEGIN * (1.0 - 0.8 * _rain_now) * (1.0 - 0.3 * _cover)
	environment.fog_depth_end = HAZE_END * (1.0 - 0.8 * _rain_now)
	var ambient := Color(0.16, 0.20, 0.34).lerp(Color(0.75, 0.80, 0.88), _daylight)
	ambient = ambient.lerp(Color(0.90, 0.72, 0.62), warm * 0.25 * _daylight)
	ambient = ambient.lerp(Color(0.72, 0.74, 0.78) * lerpf(0.3, 1.0, _daylight), _cover * 0.5)
	environment.ambient_light_color = ambient
	environment.ambient_light_energy = lerpf(0.38, 0.55, _daylight) + 0.12 * _cover * _daylight
	environment.tonemap_exposure = lerpf(1.6, 1.1, _daylight)

	_rain.set_amount_of_rain(_rain_now)
	_rain.set_daylight(_daylight)
	sky_changed.emit(state())
