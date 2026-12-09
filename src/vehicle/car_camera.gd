extends Camera3D
## Cockpit view. Hold the right mouse button to
## look around; the view returns to straight ahead when released.
## (The outside chase view is kept but nothing in the game switches to it.)

const Pad = preload("res://src/input/gamepad.gd")

const LOOK_SPEED := 0.003
## Road, ground and buildings: the outside view may not go through these.
const SCENERY_MASK := 1 | 2 | 4

var chase := false
## True when sitting in the passenger seat: the eyes are on the other side of the car.
var passenger := false
var _car  # The car node being followed.
var _look := Vector2.ZERO  # yaw, pitch


func _ready() -> void:
	near = 0.05
	far = 200000.0  # Far enough to see distant mountains.
	fov = 75.0
	# This camera is placed every drawn frame from the car's smoothed position.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_active(false)


func set_active(active: bool) -> void:
	set_process(active)
	set_process_unhandled_input(active)
	if active:
		make_current()


func follow(car) -> void:
	_car = car
	_look = Vector2.ZERO
	if car != null:
		_apply(car.global_transform)


func toggle() -> void:
	chase = not chase
	_look = Vector2.ZERO


func _process(delta: float) -> void:
	if not is_instance_valid(_car):
		return
	var stick: Vector2 = Pad.right_stick()
	if stick != Vector2.ZERO:
		# The right stick looks around like the mouse; letting go returns the view to the front.
		_look.x = clampf(_look.x - stick.x * 1000.0 * LOOK_SPEED * delta, -2.6, 2.6)
		_look.y = clampf(_look.y - stick.y * 1000.0 * LOOK_SPEED * delta, -0.9, 0.9)
	elif not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_look = _look.lerp(Vector2.ZERO, minf(1.0, delta * 6.0))
	_apply(_car.get_global_transform_interpolated())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_look.x = clampf(_look.x - event.relative.x * LOOK_SPEED, -2.6, 2.6)
		_look.y = clampf(_look.y - event.relative.y * LOOK_SPEED, -0.9, 0.9)


## Pulls the outside view in when scenery is between it and the car, and lifts it if it would sit
## under the road or ground.
func _above_ground(target: Vector3, wanted: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var spot := wanted
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(target, wanted, SCENERY_MASK))
	if not hit.is_empty():
		spot = hit["position"] + (target - wanted).normalized() * 0.3
	var below := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		spot + Vector3.UP * 1.2, spot + Vector3.DOWN * 0.4, SCENERY_MASK))
	if not below.is_empty() and spot.y < below["position"].y + 0.4:
		spot.y = below["position"].y + 0.4
	return spot


func _apply(car_transform: Transform3D) -> void:
	if chase:
		var forward := -car_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized().rotated(Vector3.UP, _look.x)
		var target := car_transform.origin + Vector3.UP * 0.6
		global_position = _above_ground(target, target - forward * 6.5 + Vector3.UP * (1.8 - _look.y * 4.0))
		look_at(target, Vector3.UP)
	else:
		var eyes: Vector3 = _car.spec.eye_position
		if passenger:
			eyes.x = -eyes.x
		var head := Basis.from_euler(Vector3(_look.y - 0.04, _look.x, 0.0))
		global_transform = car_transform * Transform3D(head, eyes)
