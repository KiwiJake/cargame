extends Camera3D
## Map viewing camera: WASD/arrows or left-drag to move, wheel to zoom,
## Q/E to rotate, R to reset. (Driving controls arrive in Phase 3.)

var focus := Vector3.ZERO
var distance := 2500.0
var yaw := 0.0
var _dragging := false


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	far = 40000.0
	near = 1.0
	_apply()


func _process(delta: float) -> void:
	var move := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if Input.is_physical_key_pressed(KEY_Q):
		yaw += delta
	if Input.is_physical_key_pressed(KEY_E):
		yaw -= delta
	focus += Vector3(move.x, 0.0, move.y).rotated(Vector3.UP, yaw) * distance * 0.6 * delta
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(60.0, distance / 1.15)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(12000.0, distance * 1.15)
	elif event is InputEventMouseMotion and _dragging:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_dragging = false
			return
		var view_height := get_viewport().get_visible_rect().size.y
		var metres_per_pixel := distance * 2.0 * tan(deg_to_rad(fov * 0.5)) / view_height
		focus -= Vector3(event.relative.x, 0.0, event.relative.y).rotated(Vector3.UP, yaw) * metres_per_pixel
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		focus = Vector3.ZERO
		distance = 2500.0
		yaw = 0.0


func set_active(active: bool) -> void:
	set_process(active)
	set_process_unhandled_input(active)
	_dragging = false
	if active:
		make_current()
		_apply()


## Where the mouse points on flat ground (y = 0), or null if it misses.
func ground_point(screen_position: Vector2):
	return Plane(Vector3.UP, 0.0).intersects_ray(
		project_ray_origin(screen_position), project_ray_normal(screen_position))


func _apply() -> void:
	var offset := Vector3(0.0, 0.94, 0.342).rotated(Vector3.UP, yaw) * distance
	position = focus + offset
	look_at(focus, Vector3.UP)
