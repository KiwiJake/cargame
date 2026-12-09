extends RefCounted
## Forces at one tyre's contact patch. "mass_share" is the mass this wheel is
## carrying; forces are capped so they can stop sliding but never reverse it.

const SLIP_FLOOR_SPEED := 3.0
const LOCKED_GRIP := 0.75


## Rolling tyre. Returns Vector2(forward force, sideways force).
static func rolling(load_force: float, speed_forward: float, speed_side: float,
		drive: float, resist: float, grip: float, peak_slip: float,
		mass_share: float, delta: float) -> Vector2:
	var forward := drive
	forward -= signf(speed_forward) * minf(resist, absf(speed_forward) * mass_share / delta)
	var slip := atan2(speed_side, maxf(absf(speed_forward), SLIP_FLOOR_SPEED))
	var side := -clampf(slip / peak_slip, -1.0, 1.0) * grip * load_force
	var most := absf(speed_side) * mass_share / delta
	side = clampf(side, -most, most)
	# Braking, driving and cornering share the same limited grip.
	return Vector2(forward, side).limit_length(grip * load_force)


## Locked (handbraked) tyre: friction simply opposes the sliding direction.
static func locked(velocity: Vector3, load_force: float, grip: float,
		mass_share: float, delta: float) -> Vector3:
	var speed := velocity.length()
	if speed < 0.000001:
		return Vector3.ZERO
	var strength := minf(grip * LOCKED_GRIP * load_force, speed * mass_share / delta)
	return -velocity / speed * strength


## How much of the grip is used (0 to 1 and a little over) for a given "slip" (1 = the most grip
## the tyre can give). Past 1 the tyre starts to slide and the grip falls to "slide" of its peak,
## so a tyre pushed far past its limit gives less than at the limit, like a real one.
static func grip_curve(slip: float, slide: float) -> float:
	if slip <= 1.0:
		return 2.0 * slip - slip * slip
	return lerpf(1.0, slide, smoothstep(1.0, 3.0, slip))


## A tyre with wheel spin. "slip_ratio" is how much faster (+) or slower (-) the tyre surface
## moves than the road; "slip_angle" is the angle between where the wheel points and where it
## goes (radians, positive when the road moves toward the wheel's right side). Driving, braking
## and cornering share the same grip, so a spinning tyre has less sideways grip and a sliding
## one has less to drive with. Returns Vector2(forward force, sideways force) before capping.
static func combined(load_force: float, slip_ratio: float, slip_angle: float, grip: float,
		peak_ratio: float, peak_angle: float, slide: float) -> Vector2:
	var normal := Vector2(slip_ratio / peak_ratio, slip_angle / peak_angle)
	var amount := normal.length()
	if amount < 0.000001:
		return Vector2.ZERO
	var strength := grip_curve(amount, slide) * grip * load_force
	var direction := normal / amount
	# Forward force follows the slip ratio, sideways force opposes the slip angle.
	return Vector2(direction.x * strength, -direction.y * strength)
