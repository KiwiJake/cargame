extends RefCounted
## Builds the distant landscape, out to about 150 km: a grid that is fine near
## the centre and coarser farther away. run() is called on a worker thread.

const Sampler = preload("res://src/terrain/elevation_sampler.gd")

const REACH := 150000.0
const NEAR_STEP := 100.0
const NEAR_REACH := 3000.0
const GROWTH := 1.08
## The distant ground sits slightly low close by, beneath the detailed squares.
const LOWER := 8.0
## Earth's curvature, allowing a little for the bending of light.
const CURVE := 0.87 / (2.0 * 6371000.0)

## Grid coordinates of the centre.
var centre_x := 0.0
var centre_y := 0.0
var frame
var tiles
## Filled by run(): mesh arrays.
var arrays: Array = []


## Distances from the centre along one axis.
static func offsets() -> PackedFloat64Array:
	var positive := PackedFloat64Array()
	var at := NEAR_STEP
	var step := NEAR_STEP
	while at < REACH:
		positive.append(at)
		if at >= NEAR_REACH:
			step *= GROWTH
		at += step
	positive.append(REACH)
	var all := PackedFloat64Array()
	for i in range(positive.size() - 1, -1, -1):
		all.append(-positive[i])
	all.append(0.0)
	all.append_array(positive)
	return all


func run() -> void:
	var sampler := Sampler.new(tiles)
	var axis := offsets()
	var row := axis.size()
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()  # x: 1 for sea, y: height
	vertices.resize(row * row)
	uvs.resize(row * row)
	for j in row:
		for i in row:
			var x := axis[i]
			var z := axis[j]
			var distance := sqrt(x * x + z * z)
			var geo: PackedFloat64Array = frame.from_grid(centre_x + x, centre_y + z)
			var zooms := [14, 11, 8]
			if distance > 22000.0:
				zooms = [8, 11]
			elif distance > 5000.0:
				zooms = [11, 8]
			var raw: float = sampler.height(geo[0], geo[1], zooms)
			var sea := 1.0 if raw <= 0.0 else 0.0  # False when there is no data.
			var ground := 0.0 if is_nan(raw) else maxf(raw, 0.0)
			# The sea is not lowered, so it joins the sea in the detailed squares.
			var low := LOWER * (1.0 - smoothstep(3000.0, 6000.0, distance)) * (1.0 - sea)
			vertices[j * row + i] = Vector3(x, ground - low - distance * distance * CURVE, z)
			uvs[j * row + i] = Vector2(sea, ground)
	var normals := PackedVector3Array()
	normals.resize(row * row)
	for j in row:
		for i in row:
			var west := vertices[j * row + maxi(i - 1, 0)]
			var east := vertices[j * row + mini(i + 1, row - 1)]
			var north := vertices[maxi(j - 1, 0) * row + i]
			var south := vertices[mini(j + 1, row - 1) * row + i]
			normals[j * row + i] = (south - north).cross(east - west).normalized()
	var indices := PackedInt32Array()
	for j in row - 1:
		for i in row - 1:
			var a := j * row + i
			indices.append_array(PackedInt32Array([a, a + 1, a + row,
				a + 1, a + row + 1, a + row]))
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
