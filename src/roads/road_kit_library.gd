extends RefCounted
## Loads the manhole cover, kerb drain grate and cat's eye models once. They are in
## assets/roads/nz_road_kit.glb (made by tools/assets/make_road_kit.py, or smoothed in
## Blender by tools/blender/run_blender_assets.bat roadkit). Without the file the game keeps
## its flat painted grates and has no manholes or cat's eyes.

const MODEL_FILE := "res://assets/roads/nz_road_kit.glb"
const NAMES := ["road_manhole", "road_grate", "road_cat_eye"]


## { model name: Mesh }. Empty if the file is missing or incomplete.
static func load_meshes() -> Dictionary:
	var meshes: Dictionary = {}
	if not ResourceLoader.exists(MODEL_FILE):
		return meshes
	var scene := load(MODEL_FILE) as PackedScene
	if scene == null:
		push_warning("Road kit is off: %s could not be loaded. Open the project in the Godot editor once so that it imports the file." % MODEL_FILE)
		return meshes
	var root: Node = scene.instantiate()
	_collect(root, meshes)
	root.free()
	for name_needed in NAMES:
		if not meshes.has(name_needed):
			push_warning("Road kit is off: %s has no '%s'." % [MODEL_FILE, name_needed])
			return {}
	return meshes


static func _collect(node: Node, meshes: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		meshes[str(node.name)] = (node as MeshInstance3D).mesh
	for child in node.get_children():
		_collect(child, meshes)
