extends Camera3D
## Street-level inspection camera (not the car, which arrives in Phase 3).
## WASD move, Shift faster, hold right mouse to look, wheel changes height,
## R returns to eye height.

const EYE_HEIGHT := 1.6
const LOOK_SPEED := 0.003

var yaw := 0.0
var pitch := 0.0
var height := EYE_HEIGHT


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	fov = 70.0
	near = 0.1
	far = 6000.0
	set_active(false)


func set_active(active: bool) -> void:
	set_process(active)
	set_process_unhandled_input(active)
	if active:
		make_current()


## Positions are Vector2(world x, world z).
func place(at: Vector2, direction: Vector2) -> void:
	height = EYE_HEIGHT
	pitch = 0.0
	yaw = atan2(-direction.x, -direction.y)
	position = Vector3(at.x, height, at.y)
	rotation = Vector3(pitch, yaw, 0.0)


func ground_point(screen_position: Vector2):
	return Plane(Vector3.UP, 0.0).intersects_ray(
		project_ray_origin(screen_position), project_ray_normal(screen_position))


func _process(delta: float) -> void:
	var move := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		move.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		move.z += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		move.x += 1.0
	var speed := 8.0 * maxf(1.0, height / 8.0)
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed *= 5.0
	position += move.normalized().rotated(Vector3.UP, yaw) * speed * delta
	position.y = height
	rotation = Vector3(pitch, yaw, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			height = minf(400.0, height * 1.25)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			height = maxf(EYE_HEIGHT, height / 1.25)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= event.relative.x * LOOK_SPEED
		pitch = clampf(pitch - event.relative.y * LOOK_SPEED, -1.5, 1.5)
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		height = EYE_HEIGHT
		pitch = 0.0
