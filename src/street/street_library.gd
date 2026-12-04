extends RefCounted
## Loads the parked cars, cafe furniture and bus stop pieces once, from
## assets/street/nz_street.glb (made by tools/assets/make_street_models.py).
## Without the file the game simply has none of them.

const MODEL_FILE := "res://assets/street/nz_street.glb"
const NAMES := ["car_hatch", "car_sedan", "car_suv", "car_wagon", "car_ute", "car_van",
	"cafe_table", "cafe_chair", "umbrella", "bus_pole", "bus_shelter",
	"car_door", "trolley", "litter"]
## These materials take the colour of each copy.
const TINTED := ["paint", "canvas"]


## { model name: Mesh }. Empty if the file is missing or incomplete.
static func load_meshes() -> Dictionary:
	var meshes: Dictionary = {}
	if not ResourceLoader.exists(MODEL_FILE):
		return meshes
	var scene := load(MODEL_FILE) as PackedScene
	if scene == null:
		push_warning("Street models are off: %s could not be loaded. Open the project in the Godot editor once so that it imports the file." % MODEL_FILE)
		return meshes
	var root: Node = scene.instantiate()
	_collect(root, meshes)
	root.free()
	for name_needed in NAMES:
		if not meshes.has(name_needed):
			push_warning("Street models are off: %s has no '%s'." % [MODEL_FILE, name_needed])
			return {}
	for name_needed in NAMES:
		_tint(meshes[name_needed])
	return meshes


static func _collect(node: Node, meshes: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		meshes[str(node.name)] = (node as MeshInstance3D).mesh
	for child in node.get_children():
		_collect(child, meshes)


static func _tint(mesh: Mesh) -> void:
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if material != null and TINTED.has(material.resource_name):
			var copy := material.duplicate() as BaseMaterial3D
			copy.vertex_color_use_as_albedo = true
			copy.vertex_color_is_srgb = true
			mesh.surface_set_material(surface, copy)
