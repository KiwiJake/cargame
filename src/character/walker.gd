extends CharacterBody3D
## The person on foot: walks, runs and jumps, with a third-person camera behind (or first
## person, with V). Main adds it to the world when the driver gets out and removes it when
## the driver gets back in.

const Humanoid = preload("res://src/character/humanoid.gd")
const Pad = preload("res://src/input/gamepad.gd")

const WALK_SPEED := 1.7
const RUN_SPEED := 5.0
const JUMP_SPEED := 4.2
const GRAVITY := 9.81
const EYE_HEIGHT := 1.62
const LOOK_SPEED := 0.0025
const LAYER_WALKER := 16
## Road, ground and buildings (and trees, signs), and the car.
const WALK_MASK := 1 | 2 | 4 | 8
const SCENERY_MASK := 1 | 2 | 4
const CAMERA_DISTANCE := 3.4

var camera: Camera3D
var first_person := false
var _model
var _yaw := 0.0  # Where the camera looks.
var _pitch := -0.15
var _face := 0.0  # Where the body faces.
var _speed_now := 0.0
var _distance := CAMERA_DISTANCE
var _camera_floor := -INF  # The camera may not go below this height.
## Eye height above the feet. Changes while climbing into or out of the car.
var eye_height := EYE_HEIGHT


func _ready() -> void:
	collision_layer = LAYER_WALKER
	collision_mask = WALK_MASK
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.75
	var body := CollisionShape3D.new()
	body.shape = shape
	body.position = Vector3(0.0, 0.875, 0.0)
	add_child(body)
	_model = Humanoid.new()
	add_child(_model)
	camera = Camera3D.new()
	camera.top_level = true
	camera.near = 0.05
	camera.far = 200000.0
	camera.fov = 75.0
	# Placed every drawn frame from the walker's smoothed position, like the car camera.
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)


## Stands the person at "at" (feet), facing along "heading" (a yaw in radians).
func place(at: Vector3, heading: float) -> void:
	position = at
	velocity = Vector3.ZERO
	_yaw = heading
	_face = heading
	_pitch = -0.15
	_distance = CAMERA_DISTANCE
	if is_inside_tree():
		force_update_transform()
		reset_physics_interpolation()


func current_yaw() -> float:
	return _yaw


func current_pitch() -> float:
	return _pitch


## Climbing into or out of the car (see car_entry.gd): the walking and looking controls stop and
## the person is moved by hand.
func begin_scripted() -> void:
	set_physics_process(false)
	set_process_unhandled_input(false)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	velocity = Vector3.ZERO


func end_scripted() -> void:
	eye_height = EYE_HEIGHT
	_model.scale = Vector3.ONE
	_model.rotation.x = 0.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	set_physics_process(true)
	set_process_unhandled_input(true)
	velocity = Vector3.ZERO
	if is_inside_tree():
		force_update_transform()
		reset_physics_interpolation()


## One step of the climb: stands the person at "feet", looking along "yaw" and "pitch", the body
## facing "body", with the eyes "head" metres up (they come down as the person sits).
func animate(delta: float, feet: Vector3, yaw: float, body: float, pitch: float, head: float,
		speed: float) -> void:
	global_position = feet
	_yaw = yaw
	_pitch = pitch
	_face = body
	eye_height = head
	_model.rotation.y = body
	# Ducking and sitting squash the figure, so a third-person view shows the movement too.
	_model.scale = Vector3(1.0, clampf(head / EYE_HEIGHT, 0.6, 1.0), 1.0)
	_model.visible = not first_person
	_model.pose_walk(speed, delta, false)


## Reaches a hand out for "point" in the world, "amount" from 0 (arms as walking) to 1 (touching
## it). Call it after animate().
func reach_hand(point: Vector3, amount: float) -> void:
	_model.reach_for(point, amount)


func toggle_view() -> void:
	first_person = not first_person


func look_around(relative: Vector2) -> void:
	_yaw -= relative.x * LOOK_SPEED
	_pitch = clampf(_pitch - relative.y * LOOK_SPEED, -1.25, 1.25)


func facing_vector() -> Vector3:
	return Basis(Vector3.UP, _yaw) * Vector3.FORWARD


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_around(event.relative)


func _physics_process(delta: float) -> void:
	var move := Vector2.ZERO  # x to the right, y forwards.
	if Input.is_physical_key_pressed(KEY_W):
		move.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		move.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		move.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		move.x -= 1.0
	# The controller: left stick walks, right stick looks, L3 (press the left stick) runs.
	var pad_move: Vector2 = Pad.left_stick()
	if pad_move != Vector2.ZERO:
		move = Vector2(pad_move.x, -pad_move.y)
	var pad_look: Vector2 = Pad.right_stick()
	if pad_look != Vector2.ZERO:
		look_around(pad_look * 1000.0 * delta)
	var running := Input.is_physical_key_pressed(KEY_SHIFT) or Pad.is_down(JOY_BUTTON_LEFT_STICK)
	var top_speed := RUN_SPEED if running else WALK_SPEED
	var wanted := Vector3.ZERO
	if move != Vector2.ZERO:
		var amount := minf(move.length(), 1.0)  # A light push of the stick walks slowly.
		move = move.normalized()
		wanted = Basis(Vector3.UP, _yaw) * Vector3(move.x, 0.0, -move.y) * top_speed * amount
	var grip := 14.0 if is_on_floor() else 3.0
	velocity.x = move_toward(velocity.x, wanted.x, grip * delta)
	velocity.z = move_toward(velocity.z, wanted.z, grip * delta)
	if is_on_floor():
		velocity.y = JUMP_SPEED if Input.is_physical_key_pressed(KEY_SPACE) or Pad.is_down(JOY_BUTTON_A) else -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()

	var flat := Vector2(velocity.x, velocity.z)
	if first_person:
		_face = lerp_angle(_face, _yaw, minf(1.0, delta * 12.0))
	elif flat.length() > 0.3:
		_face = lerp_angle(_face, atan2(-velocity.x, -velocity.z), minf(1.0, delta * 10.0))
	_speed_now = lerpf(_speed_now, flat.length(), minf(1.0, delta * 10.0))
	_model.rotation.y = _face
	_model.visible = not first_person
	_model.pose_walk(_speed_now, delta, not is_on_floor())
	_keep_camera_clear()


## Pulls the third-person camera in when something is in the way.
func _keep_camera_clear() -> void:
	var pivot := global_position + Vector3(0.0, 1.55, 0.0)
	var back := Basis.from_euler(Vector3(_pitch, _yaw, 0.0)) * Vector3(0.0, 0.0, 1.0)
	var wanted := CAMERA_DISTANCE
	if not first_person:
		var query := PhysicsRayQueryParameters3D.create(pivot, pivot + back * (CAMERA_DISTANCE + 0.3),
			SCENERY_MASK)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			wanted = maxf(0.4, pivot.distance_to(hit["position"]) - 0.3)
	_distance = minf(wanted, move_toward(_distance, wanted, 12.0 * get_physics_process_delta_time()))
	# And not under the road or ground when looking up from behind.
	var spot := pivot + back * _distance
	var below := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 1.2, spot + Vector3.DOWN * 0.4,
			SCENERY_MASK))
	_camera_floor = below["position"].y + 0.35 if not below.is_empty() else -INF


func _process(_delta: float) -> void:
	var base := get_global_transform_interpolated().origin
	var rotation_basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	if first_person:
		camera.global_transform = Transform3D(rotation_basis,
			base + Vector3(0.0, eye_height, 0.0))
	else:
		var pivot := base + Vector3(0.0, eye_height - 0.07, 0.0)
		var spot := pivot + rotation_basis * Vector3(0.0, 0.0, _distance)
		spot.y = maxf(spot.y, _camera_floor)
		camera.global_transform = Transform3D(rotation_basis, spot)
