extends Node3D
## Sky, haze, sunlight, the time of day, the seasons and the weather.
##
## The sun crosses the sky from east to west (the midday sun is in the north), the sky
## turns orange at sunrise and sunset and dark at night with stars and a moon. Seasons
## pass as the days go by, and the weather changes by itself (see climate.gd). Everything that depends on it is announced
## with sky_changed, so the world and the car can follow.

const SKY_SHADER = preload("res://src/environment/sky.gdshader")
const Rain = preload("res://src/environment/rain.gd")
const Climate = preload("res://src/environment/climate.gd")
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
## Real seconds that one spell of weather lasts.
const SPELL_SHORTEST := 100.0
const SPELL_LONGEST := 300.0

## The state of the sky changed. Keys: daylight (1 by day, 0 at night), night, wet (0 to 1),
## rain (0 to 1), wind (0 calm to 1 storm), wind_direction (on the ground, the way the clouds move), light_direction, headlights (0 to 1), summer, autumn, winter, spring
## (how much each season shows) and frost (0 to 1).
signal sky_changed(state: Dictionary)

var environment: Environment
var sun: DirectionalLight3D
## Hour of the day, 0 to 24. The game starts in the afternoon.
var hour := 14.0
## The weather now (climate.gd: 0 clear ... 5 fog).
var weather := Climate.CLEAR
## True when the weather changes by itself; G picks one kind and holds it.
var automatic := true
## Time of year, in days from 1 December. Starts at the PC's date.
var year_day := 0.0
var speed_index := 0

var _sky_material: ShaderMaterial
var _rain: Node
var _cover := 0.0  # How much cloud dims the light, easing towards its target.
var _clouds: float = Climate.CLOUDS[Climate.CLEAR]  # How much of the sky is cloud.
var _fog := 0.0
var _wind: float = Climate.WIND[Climate.CLEAR]
var _cloud_offset := Vector2.ZERO
var _spell_left := 150.0  # Seconds until the weather changes.
var _random := RandomNumberGenerator.new()
var _frost := 0.0
var _rain_now := 0.0
var _wet := 0.0
var _light_direction := SUN_DIRECTION.normalized()
var _daylight := 1.0
var _timer := 0.0
var _changed := true


func _init() -> void:
	var today := Time.get_date_dict_from_system()
	year_day = Climate.year_day_of(int(today["month"]), int(today["day"]))
	_random.randomize()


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
	# No glow: it turned single stray pixels (which anti-aliasing produces now and then)
	# into big white balls that flashed all over the view.
	environment.glow_enabled = false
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
	var passed: float = SPEEDS[speed_index] * delta / 60.0
	if passed > 0.0:
		hour = fposmod(hour + passed, 24.0)
		year_day = fposmod(year_day + passed / 24.0 * Climate.DAYS_PER_GAME_DAY, Climate.YEAR)
		_changed = true
	if automatic:
		_spell_left -= delta
		if _spell_left <= 0.0:
			_spell_left = _random.randf_range(SPELL_SHORTEST, SPELL_LONGEST)
			weather = Climate.next_weather(Climate.season_index(year_day), hour, weather,
				_random.randf())
		# The sun burns fog off by late morning.
		if weather == Climate.FOG and hour > 10.5 and hour < 20.0:
			weather = Climate.PARTLY
	# The wind carries the clouds across the sky, faster on a windy day.
	_cloud_offset += Vector2(1.0, 0.35) * (0.012 + 0.055 * _wind) * delta
	_sky_material.set_shader_parameter("cloud_offset", _cloud_offset)
	# Clouds and rain build up and clear slowly; roads dry slowly after rain.
	var cover_target: float = Climate.DIMMING[weather]
	var rain_target: float = Climate.RAINFALL[weather]
	var cover_before := _cover
	var clouds_before := _clouds
	var fog_before := _fog
	var rain_before := _rain_now
	var wet_before := _wet
	var wind_before := _wind
	_cover = move_toward(_cover, cover_target, delta / 20.0)
	_clouds = move_toward(_clouds, Climate.CLOUDS[weather], delta / 25.0)
	_fog = move_toward(_fog, Climate.FOGGINESS[weather], delta / 25.0)
	_wind = move_toward(_wind, Climate.WIND[weather], delta / 15.0)
	_rain_now = move_toward(_rain_now, rain_target, delta / 6.0)
	_wet = move_toward(_wet, 1.0 if _rain_now > 0.3 else 0.0,
		delta / (20.0 if _rain_now > 0.3 else 150.0))
	if _cover != cover_before or _rain_now != rain_before or _wet != wet_before \
			or _clouds != clouds_before or _fog != fog_before or _wind != wind_before:
		_changed = true
	_timer -= delta
	if _changed and _timer <= 0.0:
		_timer = 0.3  # Changing the sky every frame would keep its reflections busy.
		_changed = false
		_apply()


## The state that other parts of the game follow.
func state() -> Dictionary:
	var share := Climate.weights(year_day)
	return {"summer": share[0], "autumn": share[1], "winter": share[2], "spring": share[3],
		"frost": _frost, "daylight": _daylight, "night": 1.0 - _daylight, "wet": _wet, "rain": _rain_now,
		"light_direction": _light_direction, "wind": _wind,
		"wind_direction": Vector2(1.0, 0.35).normalized(),
		"headlights": clampf((0.55 - _daylight) * 2.5 + 0.25 * _cover + 0.2 * _rain_now, 0.0, 1.0)}


## "14:30", for the screen.
func clock() -> String:
	var whole := floori(hour)
	return "%02d:%02d" % [whole, floori((hour - whole) * 60.0)]


func describe() -> String:
	return "%s, %s, %s" % [clock(), season_name(), Climate.NAMES[weather]]


func season_name() -> String:
	return Climate.SEASONS[Climate.season_index(year_day)]


## Jumps to the middle of the next season. Returns a line for the screen.
func skip_season() -> String:
	var season := (Climate.season_index(year_day) + 1) % 4
	year_day = Climate.middle_of(season)
	_changed = true
	_timer = 0.0
	return describe()


## Brings back the time of year and the weather from a saved game, with no slow fade.
func restore(saved_day: float, saved_weather: int, saved_automatic: bool) -> void:
	if saved_day >= 0.0:
		year_day = fposmod(saved_day, Climate.YEAR)
	weather = clampi(saved_weather, 0, Climate.NAMES.size() - 1)
	automatic = saved_automatic
	_cover = Climate.DIMMING[weather]
	_clouds = Climate.CLOUDS[weather]
	_fog = Climate.FOGGINESS[weather]
	_wind = Climate.WIND[weather]
	_rain_now = Climate.RAINFALL[weather]
	_wet = 1.0 if _rain_now > 0.3 else 0.0
	_changed = true
	_timer = 0.0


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


## Cycles automatic, then each kind of weather held. Returns a line for the screen.
func cycle_weather() -> String:
	if automatic:
		automatic = false
		weather = Climate.CLEAR
	elif weather < Climate.NAMES.size() - 1:
		weather += 1
	else:
		automatic = true
		weather = Climate.PARTLY
		_spell_left = _random.randf_range(SPELL_SHORTEST, SPELL_LONGEST)
	_changed = true
	if automatic:
		return "Weather: automatic, %s" % clock()
	return "Weather held: %s, %s" % [Climate.NAMES[weather], clock()]


func _apply() -> void:
	# Sunrise and sunset move with the season: the angle runs 0 to PI over the daylight.
	var rise := Climate.seasonal(Climate.SUNRISE, year_day)
	var sunset := Climate.seasonal(Climate.SUNSET, year_day)
	var angle: float
	if hour >= rise and hour <= sunset:
		angle = (hour - rise) / (sunset - rise) * PI
	else:
		angle = PI + fposmod(hour - sunset, 24.0) / (24.0 - sunset + rise) * PI
	var climb := Climate.seasonal(Climate.SUN_HEIGHT, year_day)
	var sun_direction := Vector3(cos(angle), sin(angle) * climb, -0.45 * sin(angle)).normalized()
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
	_sky_material.set_shader_parameter("cloud_cover", _clouds)
	var cloud_tint := Color(1.0, 0.85, 0.75).lerp(Color.WHITE, 1.0 - warm * 0.6)
	# Heavy cloud is darker, rain clouds darker still.
	var gloom := 1.0 - 0.22 * _cover - 0.12 * _rain_now
	_sky_material.set_shader_parameter("cloud_light",
		Color(1.0, 0.99, 0.97) * cloud_tint * dim * gloom)
	_sky_material.set_shader_parameter("cloud_dark", Color(0.62, 0.67, 0.76) * dim * gloom)
	_sky_material.set_shader_parameter("night", (1.0 - _daylight) * (1.0 - _cover))

	# Fog closes the view in to a couple of hundred metres and covers the sky.
	environment.fog_light_color = horizon.lerp(Color(0.70, 0.72, 0.75) * dim, _fog * 0.8)
	environment.fog_depth_begin = lerpf(
		HAZE_BEGIN * (1.0 - 0.8 * _rain_now) * (1.0 - 0.3 * _cover), 8.0, _fog)
	environment.fog_depth_end = lerpf(HAZE_END * (1.0 - 0.8 * _rain_now), 280.0, _fog)
	environment.fog_depth_curve = lerpf(0.42, 0.9, _fog)
	environment.fog_sky_affect = 0.85 * _fog
	# Frost on clear-ish winter mornings, gone by mid-morning.
	_frost = Climate.weights(year_day)[2] * (1.0 - smoothstep(8.5, 10.5, hour)) \
		* (1.0 - 0.8 * _cover)
	var ambient := Color(0.16, 0.20, 0.34).lerp(Color(0.75, 0.80, 0.88), _daylight)
	ambient = ambient.lerp(Color(0.90, 0.72, 0.62), warm * 0.25 * _daylight)
	ambient = ambient.lerp(Color(0.72, 0.74, 0.78) * lerpf(0.3, 1.0, _daylight), _cover * 0.5)
	environment.ambient_light_color = ambient
	environment.ambient_light_energy = lerpf(0.38, 0.55, _daylight) + 0.12 * _cover * _daylight
	environment.tonemap_exposure = lerpf(1.6, 1.1, _daylight)

	_rain.set_amount_of_rain(_rain_now)
	_rain.set_daylight(_daylight)
	_rain.set_wind(_wind)
	sky_changed.emit(state())
