extends Node3D
## Shows an imported model and moves its wheels and steering wheel to match the
## physics. Offers the same build() and refresh() as the game's car_visuals.gd.

const DashEngine = preload("res://vehicles/runtime/dash_engine.gd")
const Mirrors = preload("res://vehicles/runtime/mirrors.gd")
const CORNERS: Array[String] = ["LF", "RF", "LR", "RR"]  # Order of spec.wheel_mounts().

## Contents of car_data.json plus "model_path". Set before build().
var data: Dictionary = {}
## Parts named in car_data.json that could not be set up.
var problems: PackedStringArray = []
var hubs: Array[Node3D] = []
var _spinners: Array[Node3D] = []
var _rest: Array[Vector3] = []
var _steering: Node3D
var _steering_rest := Basis.IDENTITY
var _steering_axis := Vector3.BACK
var _speed: Label3D
## Dashboard needles, for cars whose car_data.json has a "dash" entry.
var _needles: Array[Dictionary] = []
## Revs and gear shown on the dashboard.
var engine := DashEngine.new()
var _gear: Label3D


func build(_spec) -> void:
	var scene := load(data["model_path"]) as PackedScene
	if scene == null:
		_problem("The model could not be loaded: " + str(data["model_path"]))
		return
	var holder := Node3D.new()
	holder.position = _vector(data["offset"])
	add_child(holder)
	var model: Node = scene.instantiate()
	holder.add_child(model)

	# Every part is looked up first, because some may sit inside others.
	var found: Array[Dictionary] = []
	for corner in CORNERS:
		found.append({
			"wheel": _find(model, str(data["wheels"][corner]["node"])),
			"disc": _find(model, str(data["discs"].get(corner, ""))),
			"susp": _find(model, str(data["suspension"].get(corner, ""))),
		})
	for i in CORNERS.size():
		var rest: Vector3 = holder.position + _vector(data["wheels"][CORNERS[i]]["centre"])
		var hub := Node3D.new()
		hub.position = rest
		add_child(hub)
		var spinner := Node3D.new()
		hub.add_child(spinner)
		var pivot := Transform3D(Basis.IDENTITY, rest)
		# Wheel and brake disc turn and steer; calipers only steer and move.
		_move(found[i]["wheel"], spinner, pivot)
		_move(found[i]["disc"], spinner, pivot)
		_move(found[i]["susp"], hub, pivot)
		hubs.append(hub)
		_spinners.append(spinner)
		_rest.append(rest)

	if data.has("steering"):
		_steering = model.find_child(str(data["steering"]["node"]), true, false) as Node3D
		if _steering == null:
			_problem("Steering wheel not found in the model")
		else:
			_steering_rest = _steering.transform.basis
			_steering_axis = _vector(data["steering"]["axis"]).normalized()

	if data.has("mirrors"):
		var mirrors := Mirrors.new()
		add_child(mirrors)
		mirrors.build(data["mirrors"])

	if _build_needles(model):
		_build_gear_indicator()
		return  # The car has working dials, so no floating speed text.
	_speed = Label3D.new()
	_speed.position = _vector(data["dash_label"])
	_speed.pixel_size = 0.0004
	_speed.font_size = 64
	_speed.outline_size = 8
	_speed.modulate = Color(0.55, 0.95, 1.0)
	_speed.text = "0 km/h"
	add_child(_speed)


## Moves the wheels and steering wheel to match the physics.
func refresh(car) -> void:
	for i in hubs.size():
		var wheel: Dictionary = car.wheels[i]
		var mount: Vector3 = wheel["mount"]
		var drop: float = wheel["length"] - car.spec.wheel_radius
		hubs[i].position = Vector3(_rest[i].x, mount.y - drop, _rest[i].z)
		hubs[i].rotation.y = car.steer_angle if wheel["front"] else 0.0
		_spinners[i].rotation.x = wheel["spin"]
	if _steering != null:
		var turn: float = car.wheel_turn(car.spec.steering_wheel_ratio)
		_steering.transform.basis = _steering_rest * Basis(_steering_axis, turn)
	if not _needles.is_empty():
		_update_dash(car)
	if _speed != null:
		_speed.text = "%d km/h  %s" % [roundi(car.speed_kmh()), "R" if car.gearbox.reverse else "D"]


## True if the car shows speed and gear on its own dials.
func has_dash() -> bool:
	return not _needles.is_empty()


## Looks up the dashboard needles. False if the car has none, or if any is missing.
func _build_needles(model: Node) -> bool:
	if not data.has("dash"):
		return false
	var found: Array[Dictionary] = []
	for setting in data["dash"]["needles"]:
		var part := _find(model, str(setting["node"]))
		if part == null:
			return false
		found.append({
			"part": part, "rest": part.transform.basis, "reads": str(setting["reads"]),
			"max": float(setting["max"]), "start": float(setting["start_deg"]),
			"sweep": float(setting["sweep_deg"]), "axis": _vector(setting["axis"]).normalized(),
			"shown": 0.0,
		})
	_needles = found
	for needle in _needles:
		_turn_needle(needle)
	return not _needles.is_empty()


## The gear number (or R) in the little window between the dials.
func _build_gear_indicator() -> void:
	engine.setup(data["dash"]["engine"])
	_gear = Label3D.new()
	_gear.position = _vector(data["dash"]["gear"])
	_gear.pixel_size = 0.0004
	_gear.font_size = 64
	_gear.outline_size = 0
	_gear.modulate = Color(1.0, 0.8, 0.1)
	_gear.text = engine.gear_text()
	add_child(_gear)


func _update_dash(car) -> void:
	var reversing: bool = car.gearbox.reverse
	var go: bool = car.input_back if reversing else car.input_forward
	var stop: bool = car.input_forward if reversing else car.input_back
	var throttle: float = 1.0 if go and not stop else 0.0
	engine.update(car.forward_speed(), car.spec.wheel_radius, throttle, reversing,
		get_physics_process_delta_time())
	_gear.text = engine.gear_text()
	for needle in _needles:
		var value: float = engine.rpm
		if needle["reads"] == "speed":
			value = car.speed_kmh()
		needle["shown"] = value
		_turn_needle(needle)


func _turn_needle(needle: Dictionary) -> void:
	var share: float = clampf(needle["shown"] / needle["max"], 0.0, 1.0)
	var angle := deg_to_rad(needle["start"] + needle["sweep"] * share)
	var part: Node3D = needle["part"]
	part.transform.basis = needle["rest"] * Basis(needle["axis"], angle)


## A named part of the model, or null. An empty name means the car has no such part.
func _find(model: Node, part_name: String) -> Node3D:
	if part_name == "":
		return null
	var part := model.find_child(part_name, true, false) as Node3D
	if part == null:
		_problem("Part not found in the model: " + part_name)
	return part


## Moves a model part under a new parent without changing where it appears.
func _move(part: Node3D, parent: Node3D, parent_in_car: Transform3D) -> void:
	if part == null or parent.is_ancestor_of(part):
		return
	var in_car := part.transform
	var above := part.get_parent()
	while above != self:
		if above is Node3D:
			in_car = (above as Node3D).transform * in_car
		above = above.get_parent()
	part.owner = null
	part.get_parent().remove_child(part)
	parent.add_child(part)
	part.transform = parent_in_car.affine_inverse() * in_car


func _problem(text: String) -> void:
	problems.append(text)
	push_error(text)


func _vector(list: Array) -> Vector3:
	return Vector3(float(list[0]), float(list[1]), float(list[2]))
