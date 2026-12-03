extends Node3D
## The car's appearance, built from simple shapes: body, cockpit and wheels.

var _hubs: Array[Node3D] = []
var _spinners: Array[Node3D] = []
var _steering_wheel: Node3D
var _dash_speed: Label3D


func build(spec) -> void:
	var paint := _material(Color(0.10, 0.28, 0.55), 0.35)
	var trim := _material(Color(0.07, 0.07, 0.08), 0.8)
	var interior := _material(Color(0.14, 0.14, 0.15), 0.9)
	var rubber := _material(Color(0.04, 0.04, 0.04), 1.0)
	var metal := _material(Color(0.65, 0.66, 0.68), 0.3)

	# Body: floor, bonnet, boot, door tops.
	_box(self, Vector3(1.62, 0.42, 4.2), Vector3(0.0, -0.12, 0.0), paint)
	_box(self, Vector3(1.60, 0.10, 1.30), Vector3(0.0, 0.14, -1.45), paint)
	_box(self, Vector3(1.60, 0.20, 0.65), Vector3(0.0, 0.19, 1.77), paint)
	for side in [-1.0, 1.0]:
		_box(self, Vector3(0.08, 0.20, 2.25), Vector3(0.77 * side, 0.19, 0.38), interior)
		# Window pillars and door mirrors.
		_beam(Vector3(0.76 * side, 0.28, -0.74), Vector3(0.65 * side, 0.99, -0.34), 0.07, trim)
		_beam(Vector3(0.77 * side, 0.28, 0.55), Vector3(0.68 * side, 0.99, 0.55), 0.08, trim)
		_beam(Vector3(0.76 * side, 0.28, 1.50), Vector3(0.65 * side, 0.99, 1.18), 0.10, trim)
		_beam(Vector3(0.78 * side, 0.26, -0.70), Vector3(0.88 * side, 0.31, -0.72), 0.035, trim)
		_box(self, Vector3(0.14, 0.08, 0.06), Vector3(0.92 * side, 0.33, -0.72), trim)
		# Lights.
		_box(self, Vector3(0.32, 0.09, 0.03), Vector3(0.55 * side, 0.02, -2.11),
			_material(Color(0.95, 0.95, 0.85), 0.2))
		_box(self, Vector3(0.28, 0.10, 0.03), Vector3(0.58 * side, 0.08, 2.11),
			_material(Color(0.75, 0.04, 0.03), 0.3))
	_box(self, Vector3(1.40, 0.06, 1.55), Vector3(0.0, 1.01, 0.42), paint)

	# Cockpit. The floor panel hides the painted body underneath.
	_box(self, Vector3(1.48, 0.01, 2.30), Vector3(0.0, 0.095, 0.37), interior)
	_box(self, Vector3(1.54, 0.16, 0.34), Vector3(0.0, 0.23, -0.65), interior)
	_box(self, Vector3(0.36, 0.13, 0.04), Vector3(0.37, 0.335, -0.56), trim)
	_dash_speed = Label3D.new()
	_dash_speed.position = Vector3(spec.eye_position.x, 0.335, -0.535)
	_dash_speed.pixel_size = 0.00045
	_dash_speed.font_size = 64
	_dash_speed.outline_size = 0
	_dash_speed.modulate = Color(0.55, 0.95, 1.0)
	_dash_speed.text = "0 km/h"
	add_child(_dash_speed)

	var column := Node3D.new()
	column.position = Vector3(spec.eye_position.x, 0.28, -0.38)
	column.rotation.x = deg_to_rad(70.0)
	add_child(column)
	_steering_wheel = Node3D.new()
	column.add_child(_steering_wheel)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.15
	rim.outer_radius = 0.18
	_mesh(_steering_wheel, rim, Vector3.ZERO, trim)
	_box(_steering_wheel, Vector3(0.31, 0.015, 0.035), Vector3.ZERO, trim)
	_box(_steering_wheel, Vector3(0.035, 0.015, 0.16), Vector3(0.0, 0.0, 0.075), trim)

	for mount in spec.wheel_mounts():
		var hub := Node3D.new()
		hub.position = mount
		add_child(hub)
		var spinner := Node3D.new()
		hub.add_child(spinner)
		var tyre := CylinderMesh.new()
		tyre.top_radius = spec.wheel_radius
		tyre.bottom_radius = spec.wheel_radius
		tyre.height = 0.22
		var tyre_node := _mesh(spinner, tyre, Vector3.ZERO, rubber)
		tyre_node.rotation.z = PI / 2.0
		_box(spinner, Vector3(0.235, 0.40, 0.07), Vector3.ZERO, metal)
		_box(spinner, Vector3(0.235, 0.07, 0.40), Vector3.ZERO, metal)
		_hubs.append(hub)
		_spinners.append(spinner)


## Moves the wheels and steering wheel to match the physics.
func refresh(car) -> void:
	for i in _hubs.size():
		var wheel: Dictionary = car.wheels[i]
		var mount: Vector3 = wheel["mount"]
		var drop: float = wheel["length"] - car.spec.wheel_radius
		_hubs[i].position = mount + Vector3(0.0, -drop, 0.0)
		_hubs[i].rotation.y = car.steer_angle if wheel["front"] else 0.0
		_spinners[i].rotation.x = wheel["spin"]
	_steering_wheel.rotation.y = car.wheel_turn(5.0)
	_dash_speed.text = "%d km/h  %s" % [roundi(car.speed_kmh()), "R" if car.gearbox.reverse else "D"]


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	return _mesh(parent, box, at, material)


## A square bar between two points.
func _beam(from: Vector3, to: Vector3, thickness: float, material: Material) -> void:
	var bar := _box(self, Vector3(thickness, thickness, from.distance_to(to)),
		(from + to) * 0.5, material)
	bar.basis = Basis.looking_at(to - from, Vector3.UP)
