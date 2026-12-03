extends RefCounted
## Loads the traffic signal and shop lamp models once. They are in assets/signals/nz_signals.glb,
## made in Blender by tools/blender/ (run_blender_assets.bat signals). Without the file the game
## keeps its plain boxes.

const MODEL_FILE := "res://assets/signals/nz_signals.glb"
const NAMES := ["signal_pole", "signal_head", "shop_lamp"]


## { model name: Mesh }. Empty if the file is missing or incomplete.
static func load_meshes() -> Dictionary:
	var meshes: Dictionary = {}
	if not ResourceLoader.exists(MODEL_FILE):
		return meshes
	var scene := load(MODEL_FILE) as PackedScene
	if scene == null:
		push_warning("Traffic signal models are off: %s could not be loaded. Open the project in the Godot editor once so that it imports the file." % MODEL_FILE)
		return meshes
	var root: Node = scene.instantiate()
	_collect(root, meshes)
	root.free()
	for name_needed in NAMES:
		if not meshes.has(name_needed):
			push_warning("Traffic signal models are off: %s has no '%s'." % [MODEL_FILE, name_needed])
			return {}
	return meshes


static func _collect(node: Node, meshes: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		meshes[str(node.name)] = (node as MeshInstance3D).mesh
	for child in node.get_children():
		_collect(child, meshes)
