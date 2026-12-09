extends RefCounted
## The few seconds of climbing into or out of the car. The person walks to the door, ducks under
## the roof, steps over the sill and drops into the seat (or the reverse when getting out). It
## moves the walker and its camera along a path; main.gd starts it, calls update() every frame
## and finishes the job when update() says it is over.
##
## Nothing here knows about driving: which seat is which is decided by main.gd. The car is
## frozen while this runs, so the path is worked out once, in the world.

const DURATION_IN := 3.0
const DURATION_OUT := 2.0
const HEAD_STANDING := 1.62
## Eye height above the feet when seated.
const HEAD_SEATED := 1.18
## How far the head ducks under the door frame.
const DUCK := 0.24
## Share of the time spent on each part of the path.
## Getting in: walk up to the handle, pull the door open stepping back, step over the sill, sit.
const SHARES_IN: Array[float] = [0.26, 0.19, 0.25, 0.30]
const SHARES_OUT: Array[float] = [0.42, 0.58]
## The door opens in the first part of the time (as a share), stays open while the person gets
## through, and swings shut at the end.
const DOOR_OPENS_IN := [0.27, 0.45]
const DOOR_SHUTS_IN := [0.82, 1.0]
## How far from the car's side the person stands to take hold of the handle, and how far back
## they step while pulling the door open.
const HANDLE_REACH := 0.32
const STEP_BACK := 1.5
const DOOR_OPENS_OUT := [0.0, 0.22]
const DOOR_SHUTS_OUT := [0.78, 1.0]

var active := false
## "in" or "out".
var kind := ""

var _walker
var _time := 0.0
var _length := 1.0
var _points: Array[Vector3] = []
var _shares: Array[float] = []
var _from_yaw := 0.0
var _from_pitch := 0.0
var _to_yaw := 0.0
var _last := Vector3.ZERO
var _doors
var _side := 1.0
var _door_ground := Vector3.ZERO


## "entering" is true for getting in. "side" is +1 for the car's right-hand door and -1 for the
## left. "seat_x" is where the eyes are across the car, "door" a spot on the ground outside the
## door, and "eye" the car's eye position (the driver's, in the car's own space).
func start(entering: bool, car: Node3D, walker, side: float, seat_x: float, door: Vector3,
		eye: Vector3, doors = null) -> void:
	_walker = walker
	_doors = doors
	_side = side
	kind = "in" if entering else "out"
	var sill := car.to_global(Vector3(side * 0.8, eye.y - 0.8, eye.z))
	var seat := car.to_global(Vector3(seat_x, eye.y - HEAD_SEATED, eye.z))
	_points = []
	_door_ground = door
	if entering:
		_points.append(walker.global_position)
		if doors != null:
			# Stand close to the handle, then step back as the door swings open.
			var rest: Vector3 = doors.handle_rest(side)
			var ground_y: float = car.to_local(door).y
			_points.append(car.to_global(Vector3(rest.x + side * HANDLE_REACH, ground_y, rest.z)))
			_points.append(car.to_global(Vector3(side * STEP_BACK, ground_y, rest.z)))
		else:
			_points.append(door)
			_points.append(door)
		_points.append(sill)
		_points.append(seat)
		_shares = SHARES_IN
		_length = DURATION_IN
	else:
		_points.append(seat)
		_points.append(sill)
		_points.append(door)
		_shares = SHARES_OUT
		_length = DURATION_OUT
	var forward := -car.global_basis.z
	_to_yaw = atan2(-forward.x, -forward.z)
	_from_yaw = walker.current_yaw()
	_from_pitch = walker.current_pitch()
	_time = 0.0
	_last = _points[0]
	active = true


## Moves the person on by "delta" seconds. Returns false once they have arrived.
func update(delta: float) -> bool:
	if not active:
		return false
	_time += delta
	var u := clampf(_time / _length, 0.0, 1.0)
	var feet := _position_at(u)
	var head := _head_at(u)
	var step := feet - _last
	_last = feet
	var speed := Vector2(step.x, step.z).length() / maxf(delta, 0.001)
	var yaw := lerp_angle(_from_yaw, _to_yaw, smoothstep(0.0, 1.0, u)) if kind == "in" else _to_yaw
	var pitch := lerpf(_from_pitch, -0.06, smoothstep(0.0, 1.0, u)) if kind == "in" else -0.06
	# The body faces where it is going, then forward once seated or outside.
	var body := yaw
	if speed > 0.3 and u < 0.7:
		body = lerp_angle(atan2(-step.x, -step.z), yaw, smoothstep(0.4, 0.7, u))
	var handle := Vector3.ZERO
	var reach := 0.0
	if kind == "in" and _doors != null and is_instance_valid(_doors):
		handle = _doors.handle_position(_side)
		reach = reach_amount(u)
		# Looking and facing the handle while taking hold of it and pulling the door.
		var towards := handle - feet
		var face := atan2(-towards.x, -towards.z)
		var look := smoothstep(0.08, 0.2, u) * (1.0 - smoothstep(0.45, 0.78, u))
		yaw = lerp_angle(yaw, face, look)
		body = lerp_angle(body, face, smoothstep(0.1, 0.2, u) * (1.0 - smoothstep(0.5, 0.65, u)))
		pitch = lerpf(pitch, -0.45, look)
	_walker.animate(delta, feet, yaw, body, pitch, head, minf(speed, 2.0))
	if reach > 0.0 and _walker.has_method("reach_hand"):
		_walker.reach_hand(handle, reach)
	_move_door(u)
	if u >= 1.0:
		active = false
	return active


func cancel() -> void:
	active = false
	if _doors != null and is_instance_valid(_doors):
		_doors.close_all()


## How far open the door is a fraction "u" of the way through: opening, held, then shutting.
func door_amount(u: float) -> float:
	var opens: Array = DOOR_OPENS_IN if kind == "in" else DOOR_OPENS_OUT
	var shuts: Array = DOOR_SHUTS_IN if kind == "in" else DOOR_SHUTS_OUT
	var opened := smoothstep(opens[0], opens[1], u)
	var closed := smoothstep(shuts[0], shuts[1], u)
	return clampf(opened - closed, 0.0, 1.0)


## How far the arm is out for the handle: reaching as the person arrives, holding on while the
## door starts to open, then letting go (the door has swung out of reach by then).
func reach_amount(u: float) -> float:
	return clampf(smoothstep(0.13, 0.26, u) - smoothstep(0.36, 0.46, u), 0.0, 1.0)


func _move_door(u: float) -> void:
	if _doors != null and is_instance_valid(_doors):
		_doors.set_open(_side, door_amount(u))


## The feet's place a fraction "u" (0 to 1) of the way along. Each part is eased, and the step
## over the sill is a small hop.
func _position_at(u: float) -> Vector3:
	var begin := 0.0
	for i in _shares.size():
		var end := begin + _shares[i]
		if u <= end or i == _shares.size() - 1:
			var local := clampf((u - begin) / _shares[i], 0.0, 1.0)
			var spot := _points[i].lerp(_points[i + 1], smoothstep(0.0, 1.0, local))
			var middle := i == (2 if kind == "in" else 0)
			if middle:
				spot.y += 0.14 * sin(PI * local)
			return spot
		begin = end
	return _points[_points.size() - 1]


## Eye height above the feet: standing, ducking under the frame, then sitting (or the reverse).
func _head_at(u: float) -> float:
	if kind == "in":
		var base := lerpf(HEAD_STANDING, HEAD_SEATED, smoothstep(0.25, 1.0, u))
		return base - DUCK * sin(PI * clampf((u - 0.3) / 0.4, 0.0, 1.0))
	var base_out := lerpf(HEAD_SEATED, HEAD_STANDING, smoothstep(0.3, 1.0, u))
	return base_out - DUCK * sin(PI * clampf((u - 0.1) / 0.4, 0.0, 1.0))
