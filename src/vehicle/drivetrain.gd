extends RefCounted
## Engine, clutch and gearbox. The car passes in the pedals and how fast the driven wheels are
## turning; this works out how hard the engine pushes the wheels.
##
## The engine is a spinning body with its own revs. With the clutch shut (and not slipping) it
## turns exactly as fast as the wheels demand, so engine braking and the weight of the engine
## spinning up are felt. A slipping clutch (pulling away, or a clutch kick) lets the revs differ
## from the wheels. The gearbox shifts by itself and holds its gear while the car is sliding, so
## a drift is not interrupted by an upshift.
##
## Units: newton metres, radians per second, kilograms, seconds.

const SHAPE_X: Array[float] = [0.0, 0.2, 0.4, 0.6, 0.8, 0.9, 1.0]
## Torque at each of those revs (as a share of the revs limit), as a share of the peak torque.
const SHAPE_Y: Array[float] = [0.55, 0.72, 0.9, 1.0, 0.95, 0.85, 0.70]
## Efficiency of the gears and driveshafts.
const EFFICIENCY := 0.9
## How long the clutch is cut during a gear change.
const SHIFT_TIME := 0.22
## How long after a clutch kick the clutch is allowed to grab hard.
const KICK_TIME := 0.7

var gears: Array = [3.3, 2.0, 1.4, 1.0, 0.8]
var reverse_ratio := 3.4
var final_drive := 4.1
var idle := 900.0
var limit := 7200.0
var shift_up_rpm := 6400.0
var shift_down_rpm := 2800.0
var launch_rpm := 3200.0
## Moment of inertia of the engine and flywheel.
var engine_inertia := 0.22
var peak_torque := 250.0
## The most torque the clutch can pass on.
var clutch_capacity := 350.0

var gear := 1
var reverse := false
var rpm := 900.0
## True while engine and wheels turn together.
var locked := true
## True while the revs limiter is cutting fuel.
var limiter := false

var _omega := 94.0
var _shift_wait := 0.0
var _kick := 0.0
var _clutch_was_down := false
var _slipping := false


## "power" is the peak engine power in watts. "values" is the "engine" entry of car_data.json
## (it may be empty, then the defaults above are used).
func setup(power: float, values: Dictionary = {}) -> void:
	if values.has("gears"):
		gears = values["gears"]
	if values.has("reverse"):
		reverse_ratio = absf(float(values["reverse"]))
	if values.has("final"):
		final_drive = float(values["final"])
	if values.has("idle"):
		idle = float(values["idle"])
	if values.has("limit"):
		limit = float(values["limit"])
	if values.has("shift"):
		shift_up_rpm = float(values["shift"])
	shift_up_rpm = minf(shift_up_rpm, limit - 300.0)
	# curve() scales by peak_torque, so measure the shape alone first.
	peak_torque = 1.0
	var best := 0.0
	for i in 41:
		var x := float(i) / 40.0
		best = maxf(best, curve(x * limit) * x * limit * TAU / 60.0)
	peak_torque = power / maxf(best, 1.0)
	clutch_capacity = peak_torque * 1.4
	rpm = idle
	_omega = idle * TAU / 60.0


## Engine torque at full throttle for these revs, in newton metres.
func curve(at_rpm: float) -> float:
	var x := clampf(at_rpm / limit, 0.0, 1.0)
	for i in range(1, SHAPE_X.size()):
		if x <= SHAPE_X[i]:
			var t := (x - SHAPE_X[i - 1]) / (SHAPE_X[i] - SHAPE_X[i - 1])
			return lerpf(SHAPE_Y[i - 1], SHAPE_Y[i], t) * peak_torque
	return SHAPE_Y[SHAPE_Y.size() - 1] * peak_torque


## Gear ratio including the final drive, for the gear in use.
func total_ratio() -> float:
	var base: float = reverse_ratio if reverse else float(gears[gear - 1])
	return base * final_drive


## Revs the wheels would put the engine at in a given gear.
func rpm_in_gear(wheel_omega: float, in_gear: int) -> float:
	return absf(wheel_omega) * float(gears[in_gear - 1]) * final_drive * 60.0 / TAU


## Moves the engine on one step and returns { "torque": newton metres at the wheels, positive
## in the direction the gear drives (forward in a forward gear, backward in reverse), and
## "inertia": the engine inertia the wheels must also turn, seen from the wheels }.
## "wheel_omega" is how fast the driven wheels turn in the direction the gear drives (positive
## means with the gear). "sliding" is true while the car is in a drift. "ground_omega" is how
## fast the wheels would turn if they were gripping the road (the car's speed divided by the
## wheel radius): the gearbox shifts by that, not by spinning wheels, so a burnout does not make
## it shift up into a gear the car's speed cannot pull. Leave it out to use the wheels' speed.
func step(throttle: float, wheel_omega: float, wants_reverse: bool, clutch_pedal: float,
		sliding: bool, delta: float, ground_omega := -1.0) -> Dictionary:
	if wants_reverse != reverse:
		reverse = wants_reverse
		gear = 1
	_shift_wait = maxf(_shift_wait - delta, 0.0)
	_kick = maxf(_kick - delta, 0.0)
	var pedal_down := clutch_pedal > 0.5 or _shift_wait > 0.0
	if _clutch_was_down and not pedal_down and clutch_pedal <= 0.5:
		# Letting the pedal up with the engine revving is a clutch kick.
		if _omega * 60.0 / TAU > launch_rpm:
			_kick = KICK_TIME
	_clutch_was_down = clutch_pedal > 0.5
	if not reverse:
		_auto_shift(wheel_omega if ground_omega < 0.0 else ground_omega, throttle, sliding)
	var ratio := total_ratio()
	var wheel_side := wheel_omega * ratio
	var idle_omega := idle * TAU / 60.0
	var limit_omega := limit * TAU / 60.0
	var inertia := 0.0
	var drive := 0.0
	limiter = false

	if pedal_down:
		locked = false
		_slipping = true
		var free := _engine_torque(throttle, _omega, limit_omega)
		_omega = clampf(_omega + free * delta / engine_inertia, idle_omega, limit_omega)
	else:
		if not _slipping and wheel_side >= idle_omega * 0.9:
			# Locked: the engine turns exactly as fast as the wheels demand.
			locked = true
			_omega = clampf(wheel_side, idle_omega, limit_omega * 1.05)
			var locked_torque := _engine_torque(throttle, _omega, limit_omega)
			drive = locked_torque
			inertia = engine_inertia * ratio * ratio
			if absf(drive) > clutch_capacity:
				_slipping = true
				locked = false
				drive = signf(drive) * clutch_capacity
				inertia = 0.0
		else:
			locked = false
			_slipping = true
			var target := maxf(wheel_side, lerpf(idle_omega, launch_rpm * TAU / 60.0, throttle))
			var torque := _engine_torque(throttle, _omega, limit_omega)
			if _kick > 0.0 and _omega > wheel_side + 20.0:
				# A kick: the spinning engine dumps its revs through the clutch in a burst.
				drive = clutch_capacity
				_omega = clampf(_omega + (torque - drive) * delta / engine_inertia,
					maxf(wheel_side, idle_omega), limit_omega)
			else:
				drive = clampf(maxf(torque, 0.0), 0.0, clutch_capacity)
				_omega = lerpf(_omega, target, minf(delta * 10.0, 1.0))
			if absf(_omega - wheel_side) < 25.0 and _kick <= 0.0 and wheel_side >= idle_omega * 0.9:
				_slipping = false
	rpm = _omega * 60.0 / TAU
	limiter = rpm >= limit - 30.0 and throttle > 0.5
	if pedal_down:
		return {"torque": 0.0, "inertia": 0.0}
	return {"torque": drive * ratio * EFFICIENCY, "inertia": inertia * EFFICIENCY}


## What the gear indicator shows.
func gear_text() -> String:
	return "R" if reverse else str(gear)


func _engine_torque(throttle: float, omega: float, limit_omega: float) -> float:
	var at_rpm := omega * 60.0 / TAU
	if at_rpm >= limit - 30.0:
		return -peak_torque * 0.12
	# Engine braking grows with revs and fades as the throttle opens.
	var braking := peak_torque * 0.18 * clampf(omega / limit_omega, 0.0, 1.0)
	return curve(at_rpm) * throttle - braking * (1.0 - throttle)


func _auto_shift(wheel_omega: float, throttle: float, sliding: bool) -> void:
	if _shift_wait > 0.0:
		return
	var now := rpm_in_gear(wheel_omega, gear)
	if now > shift_up_rpm and gear < gears.size() and not (sliding and throttle > 0.3):
		_change(gear + 1)
	elif gear > 1 and now < shift_down_rpm:
		_change(gear - 1)
	elif gear > 1 and throttle > 0.9 and rpm_in_gear(wheel_omega, gear - 1) < shift_up_rpm * 0.93 \
			and now < limit * 0.55:
		# Flat to the floor in too high a gear: drop one for power.
		_change(gear - 1)


func _change(to: int) -> void:
	gear = to
	_shift_wait = SHIFT_TIME
