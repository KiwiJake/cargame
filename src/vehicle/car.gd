extends RigidBody3D
## A car on four ray-cast wheels. Each physics step every wheel looks for the
## surface below it, pushes with its spring and damper, then applies tyre grip.
## (Godot's VehicleBody3D is not used: its documentation reports known issues.)

const Spec = preload("res://src/vehicle/vehicle_spec.gd")
const Gearbox = preload("res://src/vehicle/gearbox.gd")
const Pad = preload("res://src/input/gamepad.gd")
const Tyre = preload("res://src/vehicle/tyre_model.gd")
const Visuals = preload("res://src/vehicle/car_visuals.gd")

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
var _visuals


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
			"length": spec.suspension_rest + spec.wheel_radius, "spin": 0.0,
			"contact": Vector3.ZERO, "normal": Vector3.UP,
		})
	_visuals = Visuals.new()
	add_child(_visuals)
	_visuals.build(spec)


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
	var drive := 0.0
	if gearbox.reverse:
		var fade := clampf((spec.reverse_speed - absf(speed)) / 2.0, 0.0, 1.0)
		drive = -spec.reverse_force * throttle * fade
	else:
		drive = minf(spec.max_drive_force, spec.power / maxf(absf(speed), 1.0)) * throttle
	_steer(speed, delta)
	apply_central_force(-linear_velocity * linear_velocity.length() * spec.drag)

	var up := global_basis.y.normalized()
	_find_surfaces(up)
	# All wheels are measured first because the anti-roll bar compares pairs.
	for i in wheels.size():
		if wheels[i]["grounded"]:
			_apply_wheel(i, up, drive, brake, delta)
	for wheel in wheels:
		var radius: float = spec.wheel_radius
		if not (input_handbrake and not wheel["front"]):
			wheel["spin"] = fmod(wheel["spin"] - speed / radius * delta, TAU)
	_visuals.refresh(self)


func _read_keyboard() -> void:
	input_forward = Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
	input_back = Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
	input_steer = 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input_steer += 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input_steer -= 1.0
	input_handbrake = Input.is_physical_key_pressed(KEY_SPACE)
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
		input_handbrake = input_handbrake or Pad.handbrake()


func _steer(speed: float, delta: float) -> void:
	var wheelbase: float = spec.rear_axle_z - spec.front_axle_z
	var limit: float = minf(spec.max_steer,
		atan(wheelbase * spec.steer_grip_accel / maxf(speed * speed, 1.0)) + spec.steer_allowance)
	var target := input_steer * limit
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


func _apply_wheel(index: int, up: Vector3, drive: float, brake: float, delta: float) -> void:
	var wheel: Dictionary = wheels[index]
	var mount := to_global(wheel["mount"])
	var normal: Vector3 = wheel["normal"]
	var contact: Vector3 = wheel["contact"]
	var reach: float = spec.suspension_rest + spec.wheel_radius

	# Suspension. Wheels 0-1 and 2-3 are axle pairs.
	var compression: float = reach - wheel["length"]
	var partner: float = reach - wheels[index ^ 1]["length"]
	var rising := _velocity_at(mount).dot(up)
	var damping: float = spec.damper_compress if rising < 0.0 else spec.damper_extend
	var load_force: float = spec.spring * compression - damping * rising \
		+ spec.anti_roll * (compression - partner)
	var bump_start: float = spec.suspension_rest * 0.75
	if compression > bump_start:
		load_force += spec.bump_stop * (compression - bump_start)
	load_force = clampf(load_force, 0.0, spec.mass * GRAVITY * 1.5)
	apply_force(normal * load_force, mount - global_position)
	if load_force <= 0.0:
		return

	# Tyre.
	var front: bool = wheel["front"]
	var surface: Array = SURFACES.get(wheel["surface"], SURFACES["ground"])
	var grip: float = surface[0]
	var heading := (-global_basis.z).rotated(up, steer_angle if front else 0.0)
	heading = (heading - normal * heading.dot(normal)).normalized()
	var right := heading.cross(normal)
	var velocity := _velocity_at(contact)
	var mass_share := load_force / GRAVITY
	var force := Vector3.ZERO
	if input_handbrake and not front:
		var sliding := velocity - normal * velocity.dot(normal)
		force = Tyre.locked(sliding, load_force, grip, mass_share, delta)
	else:
		var drive_share: float = spec.front_drive_share if front else 1.0 - spec.front_drive_share
		var brake_share: float = spec.front_brake_share if front else 1.0 - spec.front_brake_share
		var resist: float = spec.brake_force * brake * brake_share * 0.5 + surface[1] * load_force
		var tyre: Vector2 = Tyre.rolling(load_force, velocity.dot(heading), velocity.dot(right),
			drive * drive_share * 0.5, resist, grip, spec.peak_slip, mass_share, delta)
		force = heading * tyre.x + right * tyre.y
	apply_force(force, contact + up * FORCE_HEIGHT - global_position)


func _velocity_at(point: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(point - global_position)


func _add_box(size: Vector3, offset: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = offset
	add_child(collision)
