extends Node3D
## The moving parts of one level crossing: red lights that flash in turn and barrier arms
## that swing down while a train is coming. The posts, signs and light housings are part of
## the track mesh (RailPlanner); this node only has the lamps and the arms.
##
## RailSystem tells it, a few times a second, whether a train is close (set_active).

const RailAudio = preload("res://src/rail/rail_audio.gd")

const LAMP_PERIOD := 1.0  # Seconds for both lamps to flash once.
const ARMS_DELAY := 3.0  # Seconds of flashing before the arms start to come down.
const ARM_LENGTH := 4.4
const ARM_UP := 1.45  # Radians (about 83 degrees): arm raised.
const ARM_DOWN_TIME := 4.0
const ARM_UP_TIME := 3.0

static var _lamp_on: StandardMaterial3D
static var _lamp_off: StandardMaterial3D
static var _arm_material: StandardMaterial3D
static var _arm_mesh: ArrayMesh

## Which crossing of the railway data this is (RailNetwork.crossings).
var index := -1
var active := false

var _lamps: Array[MeshInstance3D] = []
var _pivots: Array[Node3D] = []
var _bases: Array[Basis] = []
var _angle := ARM_UP
var _since := 0.0
var _bell: AudioStreamPlayer3D
## Where the lights stand, in this node's own space (where the bell is heard from).
var place := Vector3.ZERO


func _ready() -> void:
	add_to_group("rail_crossings")


## "data" is one entry of RailPlanner.crossings.
func setup(data: Dictionary) -> void:
	index = int(data["index"])
	_make_materials()
	var near_lamps: PackedVector3Array = data["lamps_a"]
	if not near_lamps.is_empty():
		place = near_lamps[0]
	elif not data["arms"].is_empty():
		place = data["arms"][0]["pivot"]
	for key in ["lamps_a", "lamps_b"]:
		var triangles: PackedVector3Array = data[key]
		if triangles.is_empty():
			continue
		var instance := MeshInstance3D.new()
		instance.mesh = _flat_mesh(triangles)
		instance.material_override = _lamp_off
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visibility_range_end = 700.0
		add_child(instance)
		_lamps.append(instance)
	for arm: Dictionary in data["arms"]:
		var direction: Vector3 = arm["direction"]
		var pivot := Node3D.new()
		var base := Basis(direction, Vector3.UP, direction.cross(Vector3.UP))
		pivot.position = arm["pivot"]
		pivot.basis = base * Basis(Vector3(0, 0, 1), ARM_UP)
		var instance := MeshInstance3D.new()
		instance.mesh = _arm_mesh
		instance.material_override = _arm_material
		instance.scale = Vector3(float(arm.get("length", ARM_LENGTH)) / ARM_LENGTH, 1.0, 1.0)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visibility_range_end = 400.0
		pivot.add_child(instance)
		add_child(pivot)
		_pivots.append(pivot)
		_bases.append(base)
	set_process(false)


## True while a train is near: lights flash and the arms come down.
func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	_since = 0.0
	set_process(true)
	_ring_bell(on)


## The warning bell rings while the lights flash, and stops when the arms are about to rise.
func _ring_bell(on: bool) -> void:
	if on:
		if _bell == null:
			_bell = RailAudio.player("crossing_bell", true, -3.0, 9.0, 350.0)
			if _bell == null:
				return
			_bell.position = place
			add_child(_bell)
		if not _bell.playing:
			_bell.play()
	elif _bell != null and _bell.playing:
		_bell.stop()


func _process(delta: float) -> void:
	if active:
		_since += delta
		var first_on := fmod(_since, LAMP_PERIOD) < LAMP_PERIOD * 0.5
		_show(first_on, not first_on)
	else:
		_show(false, false)
	var target := ARM_UP
	var speed := ARM_UP / ARM_UP_TIME
	if active:
		speed = ARM_UP / ARM_DOWN_TIME
		target = 0.0 if _since >= ARMS_DELAY else ARM_UP
	_angle = move_toward(_angle, target, speed * delta)
	for i in _pivots.size():
		_pivots[i].basis = _bases[i] * Basis(Vector3(0, 0, 1), _angle)
	if not active and is_equal_approx(_angle, ARM_UP):
		set_process(false)


func _show(first: bool, second: bool) -> void:
	if _lamps.size() > 0:
		_lamps[0].material_override = _lamp_on if first else _lamp_off
	if _lamps.size() > 1:
		_lamps[1].material_override = _lamp_on if second else _lamp_off


# ---------------------------------------------------------------- shapes

static func _make_materials() -> void:
	if _lamp_on != null:
		return
	_lamp_on = StandardMaterial3D.new()
	_lamp_on.albedo_color = Color(1.0, 0.08, 0.04)
	_lamp_on.emission_enabled = true
	_lamp_on.emission = Color(1.0, 0.1, 0.05)
	_lamp_on.emission_energy_multiplier = 5.0
	_lamp_on.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lamp_off = StandardMaterial3D.new()
	_lamp_off.albedo_color = Color(0.22, 0.03, 0.03)
	_lamp_off.roughness = 0.5
	_lamp_off.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arm_material = StandardMaterial3D.new()
	_arm_material.vertex_color_use_as_albedo = true
	_arm_material.vertex_color_is_srgb = true
	_arm_material.roughness = 0.7
	_arm_mesh = _build_arm()


## Triangles with a flat normal each.
static func _flat_mesh(triangles: PackedVector3Array) -> ArrayMesh:
	var normals := PackedVector3Array()
	for i in range(0, triangles.size() - 2, 3):
		var normal := (triangles[i + 1] - triangles[i]).cross(triangles[i + 2] - triangles[i]).normalized()
		normals.append_array(PackedVector3Array([normal, normal, normal]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = triangles
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## A red and white striped arm lying along +X from the hinge at the origin.
static func _build_arm() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var segments := 8
	for segment in segments:
		var x0 := ARM_LENGTH * float(segment) / float(segments)
		var x1 := ARM_LENGTH * float(segment + 1) / float(segments)
		var paint := Color(0.85, 0.05, 0.05) if segment % 2 == 0 else Color(0.95, 0.95, 0.95)
		_add_box(vertices, normals, colors, x0, x1, 0.06, 0.04, paint)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _add_box(vertices: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, x0: float, x1: float, half_height: float, half_depth: float,
		paint: Color) -> void:
	var c := [Vector3(x0, -half_height, -half_depth), Vector3(x1, -half_height, -half_depth),
		Vector3(x1, half_height, -half_depth), Vector3(x0, half_height, -half_depth),
		Vector3(x0, -half_height, half_depth), Vector3(x1, -half_height, half_depth),
		Vector3(x1, half_height, half_depth), Vector3(x0, half_height, half_depth)]
	var faces := [[0, 1, 2, 3, Vector3(0, 0, -1)], [5, 4, 7, 6, Vector3(0, 0, 1)],
		[3, 2, 6, 7, Vector3(0, 1, 0)], [4, 5, 1, 0, Vector3(0, -1, 0)],
		[1, 5, 6, 2, Vector3(1, 0, 0)], [4, 0, 3, 7, Vector3(-1, 0, 0)]]
	for face: Array in faces:
		var normal: Vector3 = face[4]
		for corner: int in [face[0], face[1], face[2], face[0], face[2], face[3]]:
			vertices.append(c[corner])
			normals.append(normal)
			colors.append(paint)
