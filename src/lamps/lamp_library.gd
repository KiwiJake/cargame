extends RefCounted
## Loads the rounded street lamp made in Blender (run_blender_assets.bat lamps). Its parts are
## merged into one surface coloured the way lamp.gdshader expects: vertex colour alpha 1 marks
## the part that glows at night. Without the file the game keeps its plain box lamps.

const MODEL_FILE := "res://assets/lamps/nz_lamps.glb"
const POST := Color(0.44, 0.455, 0.47, 0.0)
const GLOW := Color(0.97, 0.9, 0.7, 1.0)


## The lamp mesh, or null if the file is missing or not as expected.
static func load_mesh() -> ArrayMesh:
	if not ResourceLoader.exists(MODEL_FILE):
		return null
	var scene := load(MODEL_FILE) as PackedScene
	if scene == null:
		push_warning("Rounded street lamps are off: %s could not be loaded." % MODEL_FILE)
		return null
	var root: Node = scene.instantiate()
	var source: Mesh = _find(root)
	root.free()
	if source == null:
		push_warning("Rounded street lamps are off: %s has no 'street_lamp'." % MODEL_FILE)
		return null

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var material := source.surface_get_material(surface)
		var colour := GLOW if material != null and material.resource_name.begins_with("lamp_glow") else POST
		var first := vertices.size()
		vertices.append_array(points)
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		for i in points.size():
			colors.append(colour)
		for index in arrays[Mesh.ARRAY_INDEX]:
			indices.append(first + index)

	var merged := []
	merged.resize(Mesh.ARRAY_MAX)
	merged[Mesh.ARRAY_VERTEX] = vertices
	merged[Mesh.ARRAY_NORMAL] = normals
	merged[Mesh.ARRAY_COLOR] = colors
	merged[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged)
	return mesh


static func _find(node: Node) -> Mesh:
	if node is MeshInstance3D and str(node.name) == "street_lamp":
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var found := _find(child)
		if found != null:
			return found
	return null
