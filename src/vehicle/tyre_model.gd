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
