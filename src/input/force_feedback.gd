extends RefCounted
## Road feel through the controller's two vibration motors, set up like the force feedback
## settings of a racing sim. Godot cannot drive the force motor of a steering wheel, so a pad
## is the only device this can use.
##
## The light, fast motor carries the fine detail: tyre scrub when sliding, the texture of the
## road, rough ground and the buzz of a rumble strip. The heavy, slow motor carries the hits:
## kerbs, bumps, a wheel locking under braking (felt as a pulsing, like ABS working), the rev
## limiter and a hum while the car slides sideways.

const Pad = preload("res://src/input/gamepad.gd")
const FILE := "user://force_feedback.cfg"

## The settings, each 0 to 1 unless noted. Same names as the sliders in the pause menu.
const DEFAULTS := {
	"gain": 1.0,          # Everything, as a share of full strength.
	"road": 0.5,          # The texture of the road and rough ground.
	"kerb": 0.6,          # Hitting a kerb or one wheel dropping off the road.
	"slip": 0.6,          # Tyres scrubbing when they slide.
	"abs": 0.5,           # The pulsing when a wheel locks while braking.
	"min_force": 0.1,     # The weakest vibration used, so small effects are still felt.
	"filter": 0.0,        # Smooths the vibration; more is softer and slower.
	"low_speed_kmh": 5.0, # Below this speed the effects are reduced (not 0 to 1: km/h).
	"low_speed": 0.2,     # How much of the effect is left at a standstill.
}

## The sliders for the pause menu, in order.
const SLIDERS := [
	{"key": "gain", "label": "Gain", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "road", "label": "Road effect", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "kerb", "label": "Kerb effect", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "slip", "label": "Slip effect", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "abs", "label": "ABS / lock-up effect", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "min_force", "label": "Minimum force", "max": 0.5, "step": 0.01, "unit": "%"},
	{"key": "filter", "label": "Filter", "max": 1.0, "step": 0.05, "unit": "%"},
	{"key": "low_speed_kmh", "label": "Low speed threshold", "max": 30.0, "step": 1.0, "unit": "km/h"},
	{"key": "low_speed", "label": "Low speed strength", "max": 1.0, "step": 0.05, "unit": "%"},
]

static var settings: Dictionary = DEFAULTS.duplicate()
static var _loaded := false

var _clock := 0.0
var _was_on := false
var _thump := 0.0
var _light := 0.0
var _heavy := 0.0


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return
	for key: String in DEFAULTS:
		settings[key] = float(file.get_value("vibration", key, DEFAULTS[key]))


static func set_value(key: String, value: float) -> void:
	settings[key] = value


static func save() -> void:
	var file := ConfigFile.new()
	for key: String in settings:
		file.set_value("vibration", key, settings[key])
	file.save(FILE)


## The two motor strengths (light, heavy) for what the car is doing. Pure maths so it can be
## tested without a controller. "car_feedback" is Car.feedback; "thump" is the fading size of
## the last big bump.
static func motors(car_feedback: Dictionary, speed: float, rough_ground: bool, clock: float,
		thump: float, config: Dictionary = DEFAULTS) -> Vector2:
	var moving := clampf(absf(speed) / 8.0, 0.0, 1.0)
	var fast := clampf(absf(speed) / 30.0, 0.0, 1.0)
	var slip := maxf(float(car_feedback.get("front_slip", 0.0)), float(car_feedback.get("rear_slip", 0.0)))
	# Tyre scrub.
	var scrub := smoothstep(1.0, 2.5, slip) * moving * float(config["slip"])
	# Road texture: a faint hum that grows with speed and flutters, plus what the suspension feels.
	var flutter := 0.65 + 0.35 * sin(clock * TAU * (5.0 + 9.0 * fast))
	var surface := float(car_feedback.get("road", 0.0))
	if rough_ground:
		surface += 0.35 + 0.25 * fast
	var texture := clampf((0.12 * fast + surface) * flutter * moving, 0.0, 1.0) * float(config["road"])
	# Kerbs and rumble strips: sharp hits that arrive in both motors.
	var kerb := float(car_feedback.get("kerb", 0.0)) * float(config["kerb"])
	var light := scrub * 0.85 + texture + kerb * 0.7
	# Heavy motor: big bumps scale with the road setting, kerbs with theirs.
	var heavy := thump * float(config["road"]) * 1.4 + kerb
	# Braking at the limit: a pulse, like ABS working.
	var braking := float(car_feedback.get("abs", 0.0)) * float(config["abs"]) * moving
	heavy += braking * (0.35 + 0.35 * sin(clock * TAU * 14.0))
	heavy += float(car_feedback.get("lockup", 0.0)) * 0.3 * moving * float(config["abs"])
	if car_feedback.get("limiter", false):
		heavy += 0.25 * (0.5 + 0.5 * sin(clock * 90.0))
	heavy += 0.18 * smoothstep(0.2, 0.6, absf(float(car_feedback.get("drift_angle", 0.0)))) * float(config["slip"])
	# Less at very low speeds, so a parked car does not shake.
	var threshold := maxf(float(config["low_speed_kmh"]), 0.1)
	var gentle := lerpf(float(config["low_speed"]), 1.0, clampf(absf(speed) * 3.6 / threshold, 0.0, 1.0))
	light = clampf(light * gentle, 0.0, 1.0)
	heavy = clampf(heavy * gentle, 0.0, 1.0)
	# A motor does not turn at all below a certain strength, so lift small effects to it.
	var least := float(config["min_force"])
	if light > 0.01:
		light = maxf(light, least)
	if heavy > 0.01:
		heavy = maxf(heavy, least)
	var gain := float(config["gain"])
	return Vector2(clampf(light * gain, 0.0, 1.0), clampf(heavy * gain, 0.0, 1.0))


## Call once a frame. "driving" is false on foot or in a menu, which stops the vibration.
func update(car, driving: bool, delta: float) -> void:
	load_settings()
	var id := Pad.device()
	if id < 0:
		return
	if not driving or float(settings["gain"]) <= 0.0 or car == null:
		if _was_on:
			Input.stop_joy_vibration(id)
			_was_on = false
		return
	_clock += delta
	var info: Dictionary = car.feedback
	# A big hit on the suspension gives a thump that fades quickly.
	var hit := clampf((float(info.get("bump", 0.0)) - 1.2) / 3.0, 0.0, 1.0)
	_thump = maxf(_thump - delta * 5.0, hit)
	var rough := false
	for wheel in car.wheels:
		if wheel["grounded"] and wheel["surface"] != "road":
			rough = true
	var power := motors(info, car.forward_speed(), rough, _clock, _thump, settings)
	# The filter smooths the change from one frame to the next.
	var follow := 1.0 - 0.9 * clampf(float(settings["filter"]), 0.0, 1.0)
	_light = lerpf(_light, power.x, follow)
	_heavy = lerpf(_heavy, power.y, follow)
	Input.start_joy_vibration(id, _light, _heavy, 0.12)
	_was_on = true
