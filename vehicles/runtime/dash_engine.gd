extends RefCounted
## Engine revs and current gear for a car's dashboard. The game's physics have no
## engine or gear ratios (only drive and reverse), so these are worked out from
## the car's speed, the throttle and its own gear ratios, changing gear
## automatically. They change nothing about how the car drives.

const SHIFT_PAUSE := 0.4  # Seconds before another gear change.

var gears: Array = [3.3, 2.0, 1.4, 1.0, 0.8]
var reverse_ratio := 3.4
var final_drive := 4.1
var idle := 900.0
var launch := 3200.0  # Revs reached while pulling away, before the speed catches up.
var shift_up := 6400.0
var shift_down := 2800.0
var limit := 7200.0

## Current forward gear, counting from 1.
var gear := 1
var reverse := false
var rpm := 900.0
var _wait := 0.0


## Takes the "engine" entry of car_data.json.
func setup(values: Dictionary) -> void:
	gears = values["gears"]
	reverse_ratio = absf(float(values["reverse"]))
	final_drive = float(values["final"])
	idle = float(values["idle"])
	shift_up = float(values["shift"])
	limit = float(values["limit"])
	rpm = idle


## "speed" is the forward speed in m/s (either sign), "throttle" is 0 to 1.
func update(speed: float, wheel_radius: float, throttle: float, in_reverse: bool, delta: float) -> void:
	reverse = in_reverse
	_wait = maxf(_wait - delta, 0.0)
	# Revs for a gear ratio of 1.
	var turning: float = absf(speed) / (TAU * wheel_radius) * 60.0 * final_drive
	if reverse:
		gear = 1
	elif _wait == 0.0:
		var now: float = turning * float(gears[gear - 1])
		if now > shift_up and gear < gears.size():
			gear += 1
			_wait = SHIFT_PAUSE
		elif now < shift_down and gear > 1:
			gear -= 1
			_wait = SHIFT_PAUSE
	var ratio: float = reverse_ratio if reverse else float(gears[gear - 1])
	var target: float = turning * ratio
	# The clutch slips in the lowest gear, so the engine can rev above the wheels.
	if reverse or gear == 1:
		target = maxf(target, lerpf(idle, launch, throttle))
	target = clampf(target, idle, limit)
	rpm = lerpf(rpm, target, minf(1.0, delta * 12.0))


## What the gear indicator shows.
func gear_text() -> String:
	return "R" if reverse else str(gear)
