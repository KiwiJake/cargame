extends RefCounted
## Decides where the street lamps of one map cell go. Runs on a worker thread, so nothing
## here may touch the scene tree. Positions are Vector2(x, z), or Vector3 with y up, in
## metres from the cell's corner, the same as the road code.
##
## Lamps stand beside the wider roads, on alternate sides, every few dozen metres, never
## in a junction. By day they are plain grey poles. At night the heads glow and a soft
## pool of warm light lies on the road below (a picture, not a real light, so hundreds
## of lamps cost almost nothing).

const MIN_WIDTH := 5.5
const SPACING := 40.0
const SPACING_WIDE := 32.0
const POLE_HEIGHT := 8.0
const ARM_LENGTH := 1.7
const POLE_SIZE := 0.16
const POOL_SIZE := 15.0
const JUNCTION_CLEAR := 6.0

## The poles and lamp heads. Colour alpha 1 marks the parts that glow at night.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
## Flat squares of light on the road, with UV 0 to 1 across each.
var pool_vertices := PackedVector3Array()
var pool_uvs := PackedVector2Array()
var pool_indices := PackedInt32Array()
## Collision triangles for the poles.
var solid := PackedVector3Array()
var count := 0
## Where each lamp stands, for the rounded Blender model (the arm is along local +z).
var pole_spots: Array[Transform3D] = []


func is_empty() -> bool:
	return indices.is_empty()


## "ways" are the road graph's ways, "terrain" a HeightGrid, "inside" the cell's own square.
func plan(ways: Array, terrain, inside: Rect2) -> void:
	vertices = PackedVector3Array()
	normals = PackedVector3Array()
	colors = PackedColorArray()
	indices = PackedInt32Array()
	pool_vertices = PackedVector3Array()
	pool_uvs = PackedVector2Array()
	pool_indices = PackedInt32Array()
	solid = PackedVector3Array()
	count = 0
	pole_spots = []
	for number in ways.size():
		var way: Dictionary = ways[number]
		var width := float(way["width"])
		if width < MIN_WIDTH:
			continue
		var points: PackedVector2Array = way["points"]
		var spacing := SPACING_WIDE if width >= 9.0 else SPACING
		var side := 1.0 if number % 2 == 0 else -1.0
		var carried := spacing * 0.5
		for i in range(1, points.size()):
			var start_point := points[i - 1]
			var end_point := points[i]
			var length := start_point.distance_to(end_point)
			if length < 0.5:
				continue
			var along := (end_point - start_point) / length
			var across := Vector2(-along.y, along.x)
			var at := spacing - carried
			while at < length:
				var middle := start_point + along * at
				var spot := middle + across * side * (width * 0.5 + 1.3)
				if inside.has_point(spot) and not _near_other_road(ways, number, middle):
					_add_lamp(spot, -across * side, terrain)
					side = -side
				at += spacing
			carried = length - (at - spacing)
			carried = fposmod(carried, spacing)


func _near_other_road(ways: Array, number: int, point: Vector2) -> bool:
	for other in ways.size():
		if other == number:
			continue
		var points: PackedVector2Array = ways[other]["points"]
		var reach: float = float(ways[other]["width"]) * 0.5 + JUNCTION_CLEAR
		for i in range(1, points.size()):
			var box_a := points[i - 1]
			var box_b := points[i]
			if point.x < minf(box_a.x, box_b.x) - reach or point.x > maxf(box_a.x, box_b.x) + reach \
					or point.y < minf(box_a.y, box_b.y) - reach \
					or point.y > maxf(box_a.y, box_b.y) + reach:
				continue
			var closest := Geometry2D.get_closest_point_to_segment(point, box_a, box_b)
			if point.distance_to(closest) < reach:
				return true
	return false


## "toward" points from the pole to the road.
func _add_lamp(spot: Vector2, toward: Vector2, terrain) -> void:
	var ground: float = terrain.height(spot)
	var yaw := atan2(toward.x, toward.y)
	var turn := Basis(Vector3.UP, yaw)  # Local +z points to the road.
	pole_spots.append(Transform3D(turn, Vector3(spot.x, ground, spot.y)))
	var grey := Color8(78, 80, 84)
	var glow := Color(0.97, 0.9, 0.7, 1.0)
	_add_box(Vector3(spot.x, ground + POLE_HEIGHT * 0.5, spot.y), turn,
		Vector3(POLE_SIZE, POLE_HEIGHT, POLE_SIZE), grey, true)
	var top := Vector3(spot.x, ground + POLE_HEIGHT, spot.y)
	var toward3 := Vector3(toward.x, 0.0, toward.y)
	_add_box(top + toward3 * (ARM_LENGTH * 0.5) - Vector3(0, 0.06, 0), turn,
		Vector3(0.1, 0.1, ARM_LENGTH), grey, false)
	var head := top + toward3 * (ARM_LENGTH - 0.1) - Vector3(0, 0.16, 0)
	_add_box(head, turn, Vector3(0.38, 0.1, 0.8), glow, false)
	# The pool of light on the ground under the head.
	var pool_centre := Vector2(head.x, head.z)
	var floor_height: float = terrain.height(pool_centre) + 0.1
	var half := POOL_SIZE * 0.5
	var first := pool_vertices.size()
	for corner in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
		pool_vertices.append(Vector3(pool_centre.x + corner.x * half, floor_height,
			pool_centre.y + corner.y * half))
		pool_uvs.append(Vector2(corner.x * 0.5 + 0.5, corner.y * 0.5 + 0.5))
	for k in [0, 1, 2, 0, 2, 3]:
		pool_indices.append(first + k)
	count += 1


## Adds a box of one colour. "solid_too" also records its triangles for collision.
func _add_box(centre: Vector3, basis: Basis, size: Vector3, colour: Color,
		solid_too: bool) -> void:
	var half := size * 0.5
	# Each face: normal, then the two axes (u cross v = normal). Clockwise seen from outside,
	# the same as the shop boards.
	var faces := [
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
		[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK],
		[Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
	]
	for face in faces:
		var normal: Vector3 = face[0]
		var u: Vector3 = face[1]
		var v: Vector3 = face[2]
		var reach_n := Vector3(normal.x * half.x, normal.y * half.y, normal.z * half.z)
		var reach_u := Vector3(u.x * half.x, u.y * half.y, u.z * half.z)
		var reach_v := Vector3(v.x * half.x, v.y * half.y, v.z * half.z)
		var corners := [reach_n - reach_u - reach_v, reach_n - reach_u + reach_v,
			reach_n + reach_u + reach_v, reach_n + reach_u - reach_v]
		var first := vertices.size()
		for corner in corners:
			vertices.append(centre + basis * corner)
			normals.append(basis * normal)
			colors.append(colour)
		for k in [0, 1, 2, 0, 2, 3]:
			indices.append(first + k)
		if solid_too:
			for k in [0, 1, 2, 0, 2, 3]:
				solid.append(vertices[first + k])
