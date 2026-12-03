extends RefCounted
## Loads the sign models once. The models are in assets/signs/nz_signs.glb, made by
## tools/assets/make_sign_models.py or, with rounded edges, by tools/blender/.

const MODEL_FILE := "res://assets/signs/nz_signs.glb"


## { model name (for example "sign_stop"): Mesh }. Empty, with a warning, if the
## file is missing: the game then simply has no street signs.
static func load_meshes() -> Dictionary:
	var meshes: Dictionary = {}
	var scene := load(MODEL_FILE) as PackedScene
	if scene == null:
		push_warning("Street signs are off: %s could not be loaded. Open the project in the Godot editor once so that it imports the file." % MODEL_FILE)
		return meshes
	var root: Node = scene.instantiate()
	_collect(root, meshes)
	root.free()
	if not meshes.has("sign_stop"):
		push_warning("Street signs are off: %s has no 'sign_stop' model." % MODEL_FILE)
		return {}
	return meshes


static func _collect(node: Node, meshes: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		meshes[str(node.name)] = (node as MeshInstance3D).mesh
	for child in node.get_children():
		_collect(child, meshes)
