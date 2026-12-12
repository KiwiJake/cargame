extends RigidBody3D
## A car on four ray-cast wheels. Each physics step every wheel looks for the
## surface below it, pushes with its spring and damper, then applies tyre grip.
## (Godot's VehicleBody3D is not used: its documentation reports known issues.)

const Spec = preload("res://src/vehicle/vehicle_spec.gd")
const Gearbox = preload("res://src/vehicle/gearbox.gd")
const Pad = preload("res://src/input/gamepad.gd")
const Tyre = preload("res://src/vehicle/tyre_model.gd")
const Drivetrain = preload("res://src/vehicle/drivetrain.gd")
const Visuals = preload("res://src/vehicle/car_visuals.gd")
const TyreSmoke = preload("res://src/vehicle/tyre_smoke.gd")

const LAYER_VEHICLE := 8
const WHEEL_RAY_MASK := 3  # Road and ground.
## Distance between the two ground heights given to place().
const PLACE_SPAN := 3.0
const GRAVITY := 9.81
const FORCE_HEIGHT := 0.18  # Tyre forces act a little above the road to limit roll.
const ROAD_HEIGHT := 0.02
## Surface name -> [grip, rolling resistance].
const SURFACES := {"road": [1.0, 0.015], "ground": [0.6, 0.06]}

var spec = Spec.new()
var gearbox = Gearbox.new()
## Engine, clutch and gears (set up in _ready from the spec).
var drivetrain = Drivetrain.new()
## Clutch kick: hold it, rev the engine, let go to shock the rear tyres into spinning.
var input_clutch := false
## True while the steering comes from a controller stick (smooth) rather than the keys.
var input_stick := false
var _throttle := 0.0
var _brake := 0.0
## When false, set the input_ values from code (used by the tests).
var keyboard := true
var input_forward := false
## How far each pedal is pressed (0 to 1) when a controller drives; -1 means "use the keys".
var pedal_forward := -1.0
var pedal_back := -1.0
var input_back := false
var input_steer := 0.0  # +1 left, -1 right.
var input_handbrake := false
var steer_angle := 0.0  # Radians, positive turns left.
## The steering wheel on screen follows steer_angle a little behind, so it eases in and out.
var steer_display := 0.0
## The most the steering wheel you see turns each way (radians, about 70 degrees), so the
## driver can keep both hands on it. WHEEL_SOFT sets how quickly it gets there: smaller is
## livelier. Only the look changes; the car steers the same.
const WHEEL_LIMIT := 1.2
const WHEEL_SOFT := 2.0


## How far to turn the steering wheel model, for a wheel-to-road-wheel "ratio".
func wheel_turn(ratio: float) -> float:
	return WHEEL_LIMIT * tanh(steer_display * ratio / WHEEL_SOFT)
## One Dictionary per wheel, in the order given by spec.wheel_mounts().
var wheels: Array[Dictionary] = []
var wheels_on_ground := 0
## What the car feels like, for controller vibration and the dashboard. Updated every step.
## front_slip and rear_slip: 0 gripping, 1 at the limit, above 1 sliding. steer_torque: -1 to 1,
## the way and how hard the tyres pull the steering wheel (negative pulls right). bump: how hard
## the suspension was hit. drift_angle: radians between where the car points and where it goes.
var feedback := {"front_slip": 0.0, "rear_slip": 0.0, "steer_torque": 0.0, "bump": 0.0,
	"drift_angle": 0.0, "limiter": false, "lockup": 0.0, "kerb": 0.0, "road": 0.0, "abs": 0.0}
## kerb: 0 to 1, one wheel hit something the others did not (a kerb, a rumble strip, a pothole).
## road: 0 to 1, how much the suspension is jittering (rough surface). abs: 0 to 1, braking
## right at the limit of the tyres. Smoothed over time in _update_feedback.
var _kerb := 0.0
var _road := 0.0
var _visuals
var _smoke


func _ready() -> void:
	mass = spec.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	inertia = spec.inertia
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.0
	can_sleep = false
	continuous_cd = true
	collision_layer = LAYER_VEHICLE
	collision_mask = WHEEL_RAY_MASK | 4
	_add_box(Vector3(1.62, 0.5, 4.2), Vector3.ZERO)
	_add_box(Vector3(1.4, 0.7, 1.55), Vector3(0.0, 0.62, 0.42))
	var mounts: Array[Vector3] = spec.wheel_mounts()
	for i in mounts.size():
		wheels.append({
			"mount": mounts[i], "front": i < 2, "grounded": false, "surface": "",
			"length": spec.suspension_rest + spec.wheel_radius, "spin": 0.0, "omega": 0.0,
			"contact": Vector3.ZERO, "normal": Vector3.UP, "usage": 0.0, "slip_angle": 0.0,
			"rising": 0.0, "load": 0.0, "side_force": 0.0,
		})
	drivetrain.setup(spec.power, spec.engine)
	_visuals = Visuals.new()
	add_child(_visuals)
	_visuals.build(spec)
	_smoke = TyreSmoke.new()
	add_child(_smoke)


## Positions the car on a road before it is added to the scene.
## "at" and "direction" are Vector2(world x, world z). "front" and "rear" are
## the ground heights under the two ends, so the car starts level with a slope.
func place(at: Vector2, direction: Vector2, front := 0.0, rear := 0.0) -> void:
	var height: float = (front + rear) * 0.5 + ROAD_HEIGHT + spec.ride_height() + 0.02
	var heading := Basis(Vector3.UP, atan2(-direction.x, -direction.y))
	var slope := Basis(Vector3.RIGHT, atan2(front - rear, PLACE_SPAN))
	transform = Transform3D(heading * slope, Vector3(at.x, height, at.y))


func forward_speed() -> float:
	return linear_velocity.dot(-global_basis.z)


## Speed over the ground, as shown on the speedometer.
func speed_kmh() -> float:
	return Vector2(linear_velocity.x, linear_velocity.z).length() * 3.6


## "road" only if every wheel touching the ground is on road.
func surface_name() -> String:
	if wheels_on_ground == 0:
		return "air"
	for wheel in wheels:
		if wheel["grounded"] and wheel["surface"] != "road":
			return "grass"
	return "road"


func _physics_process(delta: float) -> void:
	if keyboard:
		_read_keyboard()
	var speed := forward_speed()
	var pedals: Dictionary = gearbox.update(input_forward, input_back, speed, delta,
		pedal_forward, pedal_back)
	var throttle: float = pedals["throttle"]
	var brake: float = pedals["brake"]
	if pedal_forward < 0.0:
		# A key is all or nothing, so the pedals ease in and out the way a foot does.
		_throttle = move_toward(_throttle, throttle, (4.0 if throttle > _throttle else 8.0) * delta)
		_brake = move_toward(_brake, brake, (6.0 if brake > _brake else 10.0) * delta)
		throttle = _throttle
		brake = _brake
	else:
		_throttle = throttle
		_brake = brake
	_steer(speed, delta)
	apply_central_force(-linear_velocity * linear_velocity.length() * spec.drag)

	var up := global_basis.y.normalized()
	_find_surfaces(up)

	# Engine and gearbox: how hard the driven wheels are pushed.
	var direction := -1.0 if gearbox.reverse else 1.0
	var sliding: bool = absf(float(feedback["drift_angle"])) > 0.2 and speed > 4.0
	var engine: Dictionary = drivetrain.step(throttle, _driven_omega() * direction, gearbox.reverse,
		1.0 if input_clutch else 0.0, sliding, delta,
		linear_velocity.length() / spec.wheel_radius)
	var drive_torque: float = float(engine["torque"]) * direction
	if gearbox.reverse:
		# Reverse is limited in speed and a little gentler.
		drive_torque *= 0.7 * clampf((spec.reverse_speed - absf(speed)) / 2.0, 0.0, 1.0)
	var reflected: float = float(engine["inertia"])
	var torques := _split_torque(drive_torque)

	# All wheels are measured first because the anti-roll bar compares pairs.
	for i in wheels.size():
		_apply_wheel(i, up, torques[i], reflected, brake, delta)
	for wheel in wheels:
		wheel["spin"] = fmod(wheel["spin"] - wheel["omega"] * delta, TAU)
	_update_feedback(speed)
	_visuals.refresh(self)


## How fast the driven wheels turn (rad/s, forward positive), weighted by how much of the
## engine's power each one gets.
func _driven_omega() -> float:
	var total := 0.0
	var weight := 0.0
	for wheel in wheels:
		var share: float = _drive_weight(wheel)
		total += wheel["omega"] * share
		weight += share
	return total / maxf(weight, 0.0001)


func _drive_weight(wheel: Dictionary) -> float:
	return (spec.front_drive_share if wheel["front"] else 1.0 - spec.front_drive_share) * 0.5


## The drive torque for each wheel: split front to rear, then across each axle by a limited-slip
## differential that locks the two wheels together as the power goes up.
func _split_torque(total: float) -> Array[float]:
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for axle in 2:
		var share: float = spec.front_drive_share if axle == 0 else 1.0 - spec.front_drive_share
		var torque := total * share
		if absf(torque) < 0.001:
			continue
		var left: int = axle * 2
		var spread: float = float(wheels[left]["omega"]) - float(wheels[left + 1]["omega"])
		var most: float = spec.diff_power * absf(torque) * 0.5 + spec.diff_preload
		var shift := clampf(spread * 30.0, -most, most)
		result[left] = torque * 0.5 - shift
		result[left + 1] = torque * 0.5 + shift
	return result


func _read_keyboard() -> void:
	input_forward = Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
	input_back = Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
	input_steer = 0.0
	input_stick = false
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input_steer += 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input_steer -= 1.0
	input_handbrake = Input.is_physical_key_pressed(KEY_SPACE)
	input_clutch = Input.is_physical_key_pressed(KEY_SHIFT)
	# A controller adds to the keyboard: triggers for the pedals, the left stick to steer.
	pedal_forward = -1.0
	pedal_back = -1.0
	if Pad.connected():
		pedal_forward = maxf(Pad.accelerate(), 1.0 if input_forward else 0.0)
		pedal_back = maxf(Pad.brake(), 1.0 if input_back else 0.0)
		input_forward = pedal_forward > 0.0
		input_back = pedal_back > 0.0
		var wheel := Pad.steer()
		if absf(wheel) > 0.0:
			input_steer = -wheel
			input_stick = true
		input_handbrake = input_handbrake or Pad.handbrake()
		input_clutch = input_clutch or Pad.is_down(JOY_BUTTON_LEFT_STICK)


func _steer(speed: float, delta: float) -> void:
	var wheelbase: float = spec.rear_axle_z - spec.front_axle_z
	var limit: float = minf(spec.max_steer,
		atan(wheelbase * spec.steer_grip_accel / maxf(speed * speed, 1.0)) + spec.steer_allowance)
	# Where the front wheels would have to point to follow the way the front of the car is going.
	var front := global_basis.inverse() * _velocity_at(to_global(Vector3(0.0, 0.0, spec.front_axle_z)))
	var aligned := 0.0
	if speed > 2.0 and front.z < 0.0:
		aligned = clampf(-atan2(front.x, -front.z), -spec.max_steer, spec.max_steer)
	# A stick moves smoothly, so it may use more of the lock at speed than keys can.
	if input_stick:
		limit = maxf(limit, spec.max_steer * 0.25)
	# Steering into a slide (opposite lock) is allowed as far as the slide needs, however fast the
	# car is going; otherwise a pad or keys could not catch a drift.
	if input_steer * aligned > 0.0:
		limit = minf(spec.max_steer, maxf(limit, absf(aligned) + 0.04))
	var target := input_steer * limit
	if input_steer == 0.0:
		# Hands off: the tyres pull the wheels toward the way the car is sliding.
		target = aligned * spec.self_align
	var rate: float = spec.steer_out_rate if absf(target) < absf(steer_angle) else spec.steer_in_rate
	steer_angle = move_toward(steer_angle, target, rate * delta)
	steer_display = lerpf(steer_display, steer_angle, 1.0 - exp(-delta * 5.0))


func _find_surfaces(up: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var reach: float = spec.suspension_rest + spec.wheel_radius
	wheels_on_ground = 0
	for wheel in wheels:
		var from := to_global(wheel["mount"])
		var query := PhysicsRayQueryParameters3D.create(from, from - up * reach, WHEEL_RAY_MASK)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		wheel["grounded"] = not hit.is_empty()
		wheel["length"] = reach
		wheel["surface"] = ""
		if hit.is_empty():
			continue
		wheels_on_ground += 1
		var normal: Vector3 = hit["normal"]
		wheel["normal"] = normal if normal.dot(up) >= 0.0 else -normal
		wheel["contact"] = hit["position"]
		wheel["length"] = from.distance_to(hit["position"])
		wheel["surface"] = str(hit["collider"].get_meta("surface", "ground"))


func _apply_wheel(index: int, up: Vector3, drive_torque: float, reflected: float,
		brake: float, delta: float) -> void:
	var wheel: Dictionary = wheels[index]
	var radius: float = spec.wheel_radius
	var front: bool = wheel["front"]
	# Wheels that are driven also turn their share of the engine (seen through the gearbox).
	var spin_inertia: float = spec.wheel_inertia + reflected * _drive_weight(wheel)
	var omega: float = wheel["omega"]
	wheel["usage"] = 0.0
	wheel["load"] = 0.0
	wheel["side_force"] = 0.0
	var tyre_force := 0.0  # Forward force the road puts on the car through this tyre.
	if wheel["grounded"]:
		var mount := to_global(wheel["mount"])
		var normal: Vector3 = wheel["normal"]
		var contact: Vector3 = wheel["contact"]
		var reach: float = spec.suspension_rest + radius

		# Suspension. Wheels 0-1 and 2-3 are axle pairs.
		var compression: float = reach - wheel["length"]
		var partner: float = reach - wheels[index ^ 1]["length"]
		var rising := _velocity_at(mount).dot(up)
		wheel["rising"] = rising
		var damping: float = spec.damper_compress if rising < 0.0 else spec.damper_extend
		var load_force: float = spec.spring * compression - damping * rising \
			+ spec.anti_roll * (compression - partner)
		var bump_start: float = spec.suspension_rest * 0.75
		if compression > bump_start:
			load_force += spec.bump_stop * (compression - bump_start)
		load_force = clampf(load_force, 0.0, spec.mass * GRAVITY * 1.5)
		apply_force(normal * load_force, mount - global_position)
		wheel["load"] = load_force
		if load_force > 0.0:
			var surface: Array = SURFACES.get(wheel["surface"], SURFACES["ground"])
			var grip: float = surface[0] * (spec.grip_front if front else spec.grip_rear)
			var slide: float = spec.slide_front if front else spec.slide_rear
			var heading := (-global_basis.z).rotated(up, steer_angle if front else 0.0)
			heading = (heading - normal * heading.dot(normal)).normalized()
			var right := heading.cross(normal)
			var velocity := _velocity_at(contact)
			var v_long := velocity.dot(heading)
			var v_side := velocity.dot(right)
			var mass_share := load_force / GRAVITY
			# The reduced mass of this tyre: how much it takes to change the slip in one step.
			var spin_mass := spin_inertia / (radius * radius)
			var reduced := 1.0 / (1.0 / mass_share + 1.0 / spin_mass)
			var floor_speed: float = Tyre.SLIP_FLOOR_SPEED
			var slip_ratio := (omega * radius - v_long) / maxf(absf(v_long), floor_speed * 0.5)
			var slip_angle := atan2(v_side, maxf(absf(v_long), floor_speed))
			var force := Tyre.combined(load_force, slip_ratio, slip_angle, grip,
				spec.peak_slip_ratio, spec.peak_slip, slide)
			# Forces may stop sliding but never reverse it within one step.
			var most_long := absf(omega * radius - v_long) * reduced / delta
			var most_side := absf(v_side) * mass_share / delta
			force.x = clampf(force.x, -most_long, most_long)
			force.y = clampf(force.y, -most_side, most_side)
			# Rolling resistance (more on grass).
			var rolling := minf(surface[1] * load_force, absf(v_long) * mass_share / delta)
			force.x -= signf(v_long) * rolling
			apply_force(heading * force.x + right * force.y,
				contact + up * FORCE_HEIGHT - global_position)
			tyre_force = force.x
			wheel["side_force"] = force.y
			var amount := Vector2(slip_ratio / spec.peak_slip_ratio, slip_angle / spec.peak_slip).length()
			wheel["usage"] = amount
			wheel["slip_angle"] = slip_angle
	else:
		wheel["rising"] = 0.0
	# The wheel itself: drive torque turns it, the road's push back slows it, the brake stops it.
	omega += (drive_torque - tyre_force * radius) / spin_inertia * delta
	var brake_torque := 0.0
	if input_handbrake and not front:
		brake_torque = spec.handbrake_torque
	else:
		var brake_share: float = spec.front_brake_share if front else 1.0 - spec.front_brake_share
		brake_torque = spec.brake_force * brake * brake_share * 0.5 * radius
	if brake_torque > 0.0:
		omega -= signf(omega) * minf(brake_torque / spin_inertia * delta, absf(omega))
	wheel["omega"] = omega


## Works out the numbers the controller vibration and dashboard use.
func _update_feedback(speed: float) -> void:
	var front_use := 0.0
	var rear_use := 0.0
	var side := 0.0
	var bump := 0.0
	var lockup := 0.0
	var rear_angle := 0.0
	for wheel in wheels:
		if wheel["front"]:
			front_use = maxf(front_use, wheel["usage"])
			# Tyres pull the steering straight, less and less as they begin to slide.
			var pull := 1.0 - 0.85 * smoothstep(0.5, 1.8, wheel["usage"])
			side += float(wheel["side_force"]) * pull
		else:
			rear_use = maxf(rear_use, wheel["usage"])
			if absf(wheel["slip_angle"]) > absf(rear_angle):
				rear_angle = wheel["slip_angle"]
		bump = maxf(bump, absf(float(wheel["rising"])))
		if wheel["grounded"] and absf(float(wheel["omega"])) * spec.wheel_radius < absf(speed) * 0.2 \
				and absf(speed) > 3.0:
			lockup = 1.0
	feedback["front_slip"] = front_use
	feedback["rear_slip"] = rear_use
	feedback["steer_torque"] = clampf(side / (spec.mass * GRAVITY * 0.35), -1.0, 1.0)
	feedback["bump"] = bump
	feedback["lockup"] = lockup
	# Kerb: one wheel of an axle moving up or down much faster than its partner.
	var dt := get_physics_process_delta_time()
	var odd := 0.0
	var jitter := 0.0
	for axle in 2:
		var a: float = absf(float(wheels[axle * 2]["rising"]))
		var b: float = absf(float(wheels[axle * 2 + 1]["rising"]))
		odd = maxf(odd, absf(a - b))
		jitter += (a + b) * 0.5
	var hit := smoothstep(0.35, 1.4, odd) if absf(speed) > 2.0 else 0.0
	_kerb = maxf(_kerb - dt * 8.0, hit)
	# Road: the steady small movement of the suspension, smoothed so it reads as texture.
	var texture := smoothstep(0.03, 0.4, jitter * 0.5) if absf(speed) > 2.0 else 0.0
	_road = lerpf(_road, texture, clampf(dt * 10.0, 0.0, 1.0))
	feedback["kerb"] = _kerb
	feedback["road"] = _road
	# ABS: braking while the tyres are at or past their limit (this car has no ABS to stop it).
	var at_limit := smoothstep(0.9, 1.5, maxf(front_use, rear_use))
	feedback["abs"] = at_limit if (_brake > 0.3 and absf(speed) > 3.0) else 0.0
	feedback["limiter"] = drivetrain.limiter
	feedback["drift_angle"] = rear_angle if absf(speed) > 4.0 else 0.0
	_smoke.update(wheels, speed)


func _velocity_at(point: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(point - global_position)


func _add_box(size: Vector3, offset: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = offset
	add_child(collision)
