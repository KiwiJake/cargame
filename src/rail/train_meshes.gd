extends RefCounted
## Simple vehicle shapes for trains, made from boxes with vertex colours. These are
## placeholders (there are no real train models in the project); config/rail/trains.json says
## which car uses which shape, size and colours. The front of every car is towards -Z and its
## origin is at rail-top level in the middle of the car, which is what the Godot "looks at"
## convention needs.
##
## Kinds: "loco" (hood and cab), "wagon" (flat deck with an optional box body or containers),
## "emu" (a car with a cab at both ends, for commuter units), "carriage" (a passenger car).
## Also "steam_loco", "steam_tender" and "vintage_coach" (the Flying Scotsman, in steam_meshes.gd).

const WINDOWS := Color(0.07, 0.09, 0.13)
const UNDERFRAME := Color(0.1, 0.1, 0.11)
const BOGIE := Color(0.14, 0.14, 0.15)
const CONTAINER_COLOURS: Array[Color] = [Color(0.15, 0.3, 0.55), Color(0.7, 0.18, 0.12),
	Color(0.2, 0.45, 0.3), Color(0.75, 0.6, 0.15), Color(0.5, 0.5, 0.52)]

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()


## Returns an ArrayMesh for a car spec (see config/rail/trains.json).
static func build(spec: Dictionary) -> ArrayMesh:
	var maker = new()
	var kind := str(spec.get("kind", ""))
	if kind.begins_with("steam_") or kind == "vintage_coach":
		# Steam engine, tender and old-fashioned coach: see steam_meshes.gd.
		maker = load("res://src/rail/steam_meshes.gd").new()
	maker._make(spec)
	return maker._to_mesh()


## The moving parts of a steam engine, as meshes: "wheel_-1", "wheel_1", "wheel_long_1",
## "coupling_-1", "rod_1", "cross_1" and so on. Empty for every other kind of car.
static func parts(spec: Dictionary) -> Dictionary:
	var result := {}
	if str(spec.get("kind", "")) != "steam_loco":
		return result
	var script = load("res://src/rail/steam_meshes.gd")
	for side: float in [-1.0, 1.0]:
		for part: String in ["wheel", "wheel_long", "coupling", "rod", "cross"]:
			var maker = script.new()
			maker._make_part(part, side, float(spec.get("length", 12.4)))
			result["%s_%d" % [part, int(side)]] = maker._to_mesh()
	return result


## Where the moving parts of a steam engine sit: see steam_meshes.gd.
static func rig(spec: Dictionary) -> Dictionary:
	if str(spec.get("kind", "")) != "steam_loco":
		return {}
	return load("res://src/rail/steam_meshes.gd").layout(float(spec.get("length", 12.4)))


func _to_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make(spec: Dictionary) -> void:
	var length := float(spec.get("length", 20.0))
	var width := float(spec.get("width", 2.7))
	var height := float(spec.get("height", 3.6))
	var body := Color.html(str(spec.get("body", "#888888")))
	var stripe := Color.html(str(spec.get("stripe", "#444444")))
	var roof := Color.html(str(spec.get("roof", "#aaaaaa")))
	var half := width * 0.5
	var back := length * 0.5
	var front := -length * 0.5
	var kind := str(spec.get("kind", "wagon"))

	# Underframe and two bogies.
	_box(Vector3(-half * 0.85, 0.75, front + 0.2), Vector3(half * 0.85, 1.1, back - 0.2), UNDERFRAME)
	for z in [front + length * 0.2, back - length * 0.2]:
		_box(Vector3(-half * 0.8, 0.05, z - 1.3), Vector3(half * 0.8, 0.9, z + 1.3), BOGIE)

	match kind:
		"loco":
			var cab_start := back - length * 0.38
			# Long hood in front, taller cab behind.
			_box(Vector3(-half * 0.92, 1.1, front), Vector3(half * 0.92, height - 0.75, cab_start), body)
			_box(Vector3(-half, 1.1, cab_start), Vector3(half, height, back), body)
			_box(Vector3(-half * 0.93, 2.0, front + 0.01), Vector3(half * 0.93, 2.35, cab_start), stripe)
			_box(Vector3(-half * 0.3, height - 0.75, front + length * 0.12),
				Vector3(half * 0.3, height - 0.45, cab_start - 1.0), roof)
			_window_band(half, 2.35, height - 0.45, cab_start + 0.6, back - 0.6)
			_end_window(cab_start, half, height - 0.7, height - 0.25, true)
		"wagon":
			_box(Vector3(-half, 1.1, front), Vector3(half, 1.25, back), UNDERFRAME * 1.4)
			match str(spec.get("load", "box")):
				"container":
					var boxes := 2 if length > 16.0 else 1
					var span := (length - 0.8) / float(boxes)
					for part in boxes:
						var colour := CONTAINER_COLOURS[(int(spec.get("seed", 0)) + part) % CONTAINER_COLOURS.size()]
						_box(Vector3(-half * 0.95, 1.25, front + 0.4 + span * part + 0.1),
							Vector3(half * 0.95, 3.8, front + 0.4 + span * (part + 1) - 0.1), colour)
				"flat":
					pass
				_:
					_box(Vector3(-half * 0.95, 1.25, front + 0.3), Vector3(half * 0.95, 3.4, back - 0.3), body)
					_box(Vector3(-half * 0.95, 3.4, front + 0.3), Vector3(half * 0.95, 3.55, back - 0.3), roof)
		_:
			# Passenger cars: "emu" has a cab at both ends, "carriage" is plain.
			_box(Vector3(-half, 0.95, front), Vector3(half, height - 0.25, back), body)
			_box(Vector3(-half * 0.96, height - 0.25, front + 0.3), Vector3(half * 0.96, height, back - 0.3), roof)
			_box(Vector3(-half * 1.001, 0.95, front), Vector3(half * 1.001, 1.45, back), stripe)
			var from_end := 2.6 if kind == "emu" else 1.0
			_window_band(half, 1.9, 3.0, front + from_end, back - from_end)
			if kind == "emu":
				_end_window(front, half, 1.9, 3.1, true)
				_end_window(back, half, 1.9, 3.1, false)


## Dark windows along both sides, between two heights and two positions along the car.
func _window_band(half: float, low: float, high: float, z0: float, z1: float) -> void:
	var span := z1 - z0
	if span < 1.0:
		return
	var count := maxi(1, int(span / 2.2))
	var each := span / float(count)
	for i in count:
		var a := z0 + each * i + 0.15
		var b := z0 + each * (i + 1) - 0.15
		_quad(Vector3(half + 0.01, low, a), Vector3(half + 0.01, high, a), Vector3(half + 0.01, high, b),
			Vector3(half + 0.01, low, b), Vector3.RIGHT, WINDOWS)
		_quad(Vector3(-half - 0.01, low, b), Vector3(-half - 0.01, high, b), Vector3(-half - 0.01, high, a),
			Vector3(-half - 0.01, low, a), Vector3.LEFT, WINDOWS)


## A windscreen on the plane at z, facing the front (-Z) or the back (+Z) of the car.
func _end_window(z: float, half: float, low: float, high: float, facing_front: bool) -> void:
	var out := Vector3.FORWARD if facing_front else Vector3.BACK
	var inset := -0.01 if facing_front else 0.01
	_quad(Vector3(-half * 0.75, low, z + inset), Vector3(-half * 0.75, high, z + inset),
		Vector3(half * 0.75, high, z + inset), Vector3(half * 0.75, low, z + inset), out, WINDOWS)


func _box(low: Vector3, high: Vector3, paint: Color) -> void:
	var a := Vector3(low.x, low.y, low.z)
	var b := Vector3(high.x, low.y, low.z)
	var c := Vector3(high.x, high.y, low.z)
	var d := Vector3(low.x, high.y, low.z)
	var e := Vector3(low.x, low.y, high.z)
	var f := Vector3(high.x, low.y, high.z)
	var g := Vector3(high.x, high.y, high.z)
	var h := Vector3(low.x, high.y, high.z)
	_quad(a, d, c, b, Vector3.FORWARD, paint * 0.8)
	_quad(f, g, h, e, Vector3.BACK, paint * 0.8)
	_quad(a, e, h, d, Vector3.LEFT, paint * 0.9)
	_quad(b, c, g, f, Vector3.RIGHT, paint * 0.9)
	_quad(d, h, g, c, Vector3.UP, paint)
	_quad(a, b, f, e, Vector3.DOWN, paint * 0.6)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, paint: Color) -> void:
	# Godot draws the clockwise side as the front: every face here is given anticlockwise as
	# seen from outside, so it is written out the other way round.
	for point in [a, c, b, a, d, c]:
		_vertices.append(point)
		_normals.append(normal)
		_colors.append(paint)
