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
	for blade in 16:
		var angle := random.randf() * TAU
		var foot := Vector3(cos(angle), 0.0, sin(angle)) * random.randf_range(0.0, 0.14)
		var lean := Vector3(cos(angle), 0.0, sin(angle)) * random.randf_range(0.03, 0.16)
		var side := Vector3(-sin(angle), 0.0, cos(angle)) * 0.013
		var tip := foot + lean + Vector3(0.0, random.randf_range(0.14, 0.38), 0.0)
		# Some blades have gone dry. Alpha is how far the wind moves a corner.
		var dry := random.randf() < 0.22
		var low := Color(0.13, 0.20, 0.07, 0.0)
		var high := Color(0.55, 0.48, 0.24, 1.0) if dry else Color(0.33, 0.47, 0.16, 1.0)
		vertices.append(foot - side)
		vertices.append(foot + side)
		vertices.append(tip)
		colors.append(low)
		colors.append(low)
		colors.append(high)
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
	return {"tuft": tuft, "leaves": leaves}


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
