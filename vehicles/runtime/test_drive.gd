extends Node3D
## A flat test pad for one imported car, separate from the main game.
## Open test_drive.tscn and press F6.

const ImportedCar = preload("res://vehicles/runtime/imported_car.gd")
const CarCamera = preload("res://src/vehicle/car_camera.gd")
const CARS := "res://vehicles/imported"

## Folder of the car to test. Empty: the first imported car.
@export_dir var car_dir := ""

var _car
var _camera
var _info: Label
var _markers: Array[Node3D] = []


func _ready() -> void:
	_build_world()
	_info = Label.new()
	_info.position = Vector2(16, 16)
	_info.add_theme_font_size_override("font_size", 22)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 6)
	var layer := CanvasLayer.new()
	layer.add_child(_info)
	add_child(layer)

	# The car named in the scene may have been deleted since: then use another.
	if car_dir == "" or not FileAccess.file_exists(car_dir.path_join("car_data.json")):
		car_dir = _first_car()
	if car_dir == "":
		_info.text = "No imported car found in " + CARS
		return
	var car = ImportedCar.new()
	if not car.load_car(car_dir):
		_info.text = "Could not read " + car_dir
		car.free()
		return
	_car = car
	_car.place(Vector2.ZERO, Vector2(0.0, -1.0))
	add_child(_car)
	_camera = CarCamera.new()
	add_child(_camera)
	_camera.follow(_car)
	_camera.set_active(true)
	_add_markers()


func _process(_delta: float) -> void:
	if _car == null:
		return
	var problems: PackedStringArray = _car._visuals.problems
	_info.text = "%s\n%d km/h   wheels on ground: %d\nW A S D drive, Space handbrake, hold right mouse to look\nC cockpit / outside, M wheel markers, R reset, Esc quit\n%s" % [
		_car.car_data["name"], roundi(_car.speed_kmh()), _car.wheels_on_ground, "\n".join(problems)]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_ESCAPE:
			get_tree().quit()
		KEY_C:
			if _camera != null:
				_camera.toggle()
		KEY_M:
			for marker in _markers:
				marker.visible = not marker.visible
		KEY_R:
			get_tree().reload_current_scene()


func _first_car() -> String:
	var folder := DirAccess.open(CARS)
	if folder == null:
		return ""
	var names := folder.get_directories()
	names.sort()
	for entry in names:
		var path := CARS.path_join(entry)
		if FileAccess.file_exists(path.path_join("car_data.json")):
			return path
	return ""


## Red balls at the measured wheel centres, seen through the body.
func _add_markers() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.1, 0.1)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	var ball := SphereMesh.new()
	ball.radius = 0.04
	ball.height = 0.08
	ball.material = material
	for hub in _car._visuals.hubs:
		var marker := MeshInstance3D.new()
		marker.mesh = ball
		marker.visible = false
		hub.add_child(marker)
		_markers.append(marker)


func _build_world() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = 1  # The car's wheels treat layer 1 as road.
	ground.set_meta("surface", "road")
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000.0, 1.0, 2000.0)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = -0.5
	ground.add_child(collision)
	add_child(ground)
	_box(Vector3(2000.0, 0.1, 2000.0), Vector3(0.0, -0.05, 0.0), Color(0.22, 0.23, 0.24))
	# Lines every 10 m, and a 1 m cube to judge scale.
	for i in range(-20, 21):
		_box(Vector3(400.0, 0.005, 0.08), Vector3(0.0, 0.003, i * 10.0), Color(0.6, 0.6, 0.6))
		_box(Vector3(0.08, 0.005, 400.0), Vector3(i * 10.0, 0.004, 0.0), Color(0.6, 0.6, 0.6))
	_box(Vector3.ONE, Vector3(3.0, 0.5, -3.0), Color(0.9, 0.55, 0.1))

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


func _box(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	add_child(instance)
