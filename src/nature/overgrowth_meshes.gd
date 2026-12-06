extends RefCounted
## Makes the one grass tuft and the one patch of leaves that are copied everywhere.

const SHADER_FILE := "res://src/nature/overgrowth.gdshader"


## { "tuft": Mesh, "leaves": Mesh }, or empty if the shader cannot be loaded.
static func make() -> Dictionary:
	var shader = load(SHADER_FILE)
	if shader == null:
		return {}
	var material := ShaderMaterial.new()
	material.shader = shader
	var random := RandomNumberGenerator.new()
	random.seed = 4

	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	# Slim blades that bend over, each in two pieces, dark at the root and bright at the tip.
	for blade in 26:
		var angle := random.randf() * TAU
		var foot := Vector3(cos(angle), 0.0, sin(angle)) * random.randf_range(0.0, 0.15)
		var way := random.randf() * TAU
		var height := random.randf_range(0.16, 0.42)
		var lean := Vector3(cos(way), 0.0, sin(way)) * random.randf_range(0.04, 0.20)
		var side := Vector3(-sin(way), 0.0, cos(way)) * random.randf_range(0.009, 0.016)
		var middle := foot + lean * 0.3 + Vector3(0.0, height * 0.58, 0.0)
		var tip := foot + lean + Vector3(0.0, height * 0.9, 0.0)
		# Some blades have gone dry. Alpha is how far the wind moves a corner.
		var dry := random.randf() < 0.18
		var shade := random.randf_range(-0.04, 0.05)
		var low := Color(0.10 + shade, 0.20 + shade, 0.05, 0.0)
		var mid := Color(0.40, 0.36, 0.17, 0.5) if dry else Color(0.24 + shade, 0.42 + shade, 0.11, 0.5)
		var high := Color(0.62, 0.55, 0.28, 1.0) if dry else Color(0.46 + shade, 0.64 + shade, 0.21, 1.0)
		for corner: Vector3 in [foot - side, foot + side, middle + side * 0.8,
				foot - side, middle + side * 0.8, middle - side * 0.8,
				middle - side * 0.8, middle + side * 0.8, tip]:
			vertices.append(corner)
		for paint: Color in [low, low, mid, low, mid, mid, mid, mid, high]:
			colors.append(paint)
	var tuft := _mesh(vertices, colors, material)

	vertices = PackedVector3Array()
	colors = PackedColorArray()
	var shades := [Color(0.46, 0.28, 0.08, 0.0), Color(0.58, 0.42, 0.10, 0.0),
		Color(0.34, 0.19, 0.07, 0.0), Color(0.50, 0.16, 0.07, 0.0)]
	for leaf in 28:
		var spot := Vector3(random.randf_range(-0.55, 0.55), random.randf_range(0.0, 0.012),
			random.randf_range(-0.3, 0.3))
		var turn := Basis(Vector3.UP, random.randf() * TAU)
		var long := turn * Vector3(random.randf_range(0.035, 0.065), 0.0, 0.0)
		var wide := turn * Vector3(0.0, 0.0, 0.025)
		var shade: Color = shades[leaf % shades.size()]
		for corner in [spot - long, spot - wide, spot + long, spot - long, spot + long, spot + wide]:
			vertices.append(corner)
			colors.append(shade)
	var leaves := _mesh(vertices, colors, material)
	# Clipped garden shrubs (see roads/street_edges.gd): big dark ones and small grey-green ones.
	var bush := _round_shrub(random, Color(0.20, 0.33, 0.13), 3)
	var shrub := _round_shrub(random, Color(0.36, 0.46, 0.27), 2)
	return {"tuft": tuft, "leaves": leaves, "bush": bush, "shrub": shrub}


## A rounded shrub about 1 m in radius, resting on the ground: a lumpy dome covered in
## small leaves, darker underneath.
static func _round_shrub(random: RandomNumberGenerator, green: Color, rings: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var around := rings * 4
	var up := rings * 2
	var points: Array = []
	for j in up + 1:
		var row: Array = []
		var lift := PI * j / up
		for i in around:
			var turn := TAU * i / around
			var way := Vector3(sin(lift) * cos(turn), cos(lift), sin(lift) * sin(turn))
			var bumpy := 1.0 if j == 0 or j == up else random.randf_range(0.86, 1.08)
			row.append([way * bumpy * Vector3(1.0, 0.85, 1.0) + Vector3(0.0, 0.7, 0.0), way])
		points.append(row)
	for j in up:
		for i in around:
			var next := (i + 1) % around
			var corners := [points[j][i], points[j][next], points[j + 1][next], points[j + 1][i]]
			var shade := random.randf_range(-0.08, 0.08)
			for index: int in [0, 1, 2, 0, 2, 3]:
				var point: Vector3 = corners[index][0]
				vertices.append(point)
				normals.append(corners[index][1])
				var colour := green.darkened(clampf(0.55 - point.y * 0.45, 0.0, 0.55))
				colors.append(colour.lightened(shade) if shade > 0.0 else colour.darkened(-shade))
	# Loose leaves, which break up the smooth outline.
	for leaf in rings * 60:
		var way := Vector3(random.randf_range(-1.0, 1.0), random.randf_range(-0.5, 1.0),
			random.randf_range(-1.0, 1.0)).normalized()
		var foot := way * Vector3(1.04, 0.9, 1.04) + Vector3(0.0, 0.7, 0.0)
		var side := way.cross(Vector3(0.3, 1.0, 0.2)).normalized() * 0.09
		var tip := foot + side.cross(way).normalized() * 0.14 + way * 0.05
		var colour := green.lightened(random.randf_range(0.0, 0.18))
		for corner: Vector3 in [foot - side, foot + side, tip]:
			vertices.append(corner)
			normals.append(way)
			colors.append(colour)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, material)
	return mesh


static func _mesh(vertices: PackedVector3Array, colors: PackedColorArray,
		material: Material) -> ArrayMesh:
	# Normals point up, so that blades are lit like the ground they grow from.
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh
