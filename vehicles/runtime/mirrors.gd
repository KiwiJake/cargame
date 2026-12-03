extends Node3D
## Working mirrors. Each mirror is a small camera looking back along the car,
## shown left-to-right reversed on the mirror's face. To keep the cost low, only
## one mirror that is on screen is redrawn each frame, at low resolution and
## short range. Press M to switch the mirrors off and on.

const TOGGLE_KEY := KEY_M
## Visual layer 20 holds the mirror pictures, which mirror cameras do not see.
const SCREEN_LAYER := 1 << 19
const ALL_LAYERS := (1 << 20) - 1
## Metres. Anything farther away is left out of the mirrors.
const RANGE := 800.0

## Kept when the car is reset.
static var enabled := true

var _mirrors: Array[Dictionary] = []
var _next := 0


## "settings" is the "mirrors" list of car_data.json, in the car's own axes.
func build(settings: Array) -> void:
	for setting in settings:
		var place := Vector3(float(setting["position"][0]), float(setting["position"][1]),
			float(setting["position"][2]))
		var face := Vector2(float(setting["size"][0]), float(setting["size"][1]))

		var view := SubViewport.new()
		view.size = Vector2i(int(setting["pixels"][0]), int(setting["pixels"][1]))
		view.mesh_lod_threshold = 4.0  # Simpler shapes are fine in a small picture.
		view.positional_shadow_atlas_size = 0
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(view)
		var camera := Camera3D.new()
		camera.fov = float(setting["fov"])
		camera.near = float(setting.get("near", 0.05))
		camera.far = RANGE
		camera.cull_mask = ALL_LAYERS & ~SCREEN_LAYER
		camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		view.add_child(camera)
		camera.current = true

		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_texture = view.get_texture()
		material.uv1_scale = Vector3(-1.0, 1.0, 1.0)  # Reversed, like a real mirror.
		material.uv1_offset = Vector3(1.0, 0.0, 0.0)
		material.texture_repeat = false
		var screen := MeshInstance3D.new()
		if setting.has("squareness"):
			screen.mesh = _rounded(face, float(setting["squareness"]))
		else:
			var quad := QuadMesh.new()
			quad.size = face
			screen.mesh = quad
		screen.material_override = material
		screen.position = place
		screen.layers = SCREEN_LAYER
		screen.visible = enabled
		add_child(screen)

		# Looking backwards, turned a little outwards and down.
		var turn := Basis.from_euler(Vector3(deg_to_rad(float(setting["pitch_deg"])),
			PI + deg_to_rad(float(setting["yaw_deg"])), 0.0))
		_mirrors.append({"view": view, "camera": camera, "screen": screen,
			"from_car": Transform3D(turn, place), "place": place, "half": face * 0.5})


## A flat face with rounded corners, with the same picture coordinates as a QuadMesh.
## The outline matches the glass made by tools/assets/mirror_parts.py.
func _rounded(size: Vector2, squareness: float) -> ArrayMesh:
	const STEPS := 40
	var vertices := PackedVector3Array([Vector3.ZERO])
	var uvs := PackedVector2Array([Vector2(0.5, 0.5)])
	var indices := PackedInt32Array()
	var power := 2.0 / squareness
	for i in STEPS:
		var angle := TAU * i / STEPS
		var c := cos(angle)
		var s := sin(angle)
		var x := signf(c) * pow(absf(c), power) * 0.5
		var y := signf(s) * pow(absf(s), power) * 0.5
		vertices.append(Vector3(x * size.x, y * size.y, 0.0))
		uvs.append(Vector2(0.5 + x, 0.5 - y))
		# Clockwise seen from the front (+z), which is Godot's front face.
		indices.append_array([0, 1 + (i + 1) % STEPS, 1 + i])
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.BACK)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _process(_delta: float) -> void:
	if not enabled or _mirrors.is_empty():
		return
	var viewer := get_viewport().get_camera_3d()
	if viewer == null:
		return
	var car := get_global_transform_interpolated()
	for step in _mirrors.size():
		var index: int = (_next + step) % _mirrors.size()
		var mirror: Dictionary = _mirrors[index]
		if not _on_screen(viewer, car, mirror):
			continue
		var camera: Camera3D = mirror["camera"]
		var from_car: Transform3D = mirror["from_car"]
		camera.global_transform = car * from_car
		var view: SubViewport = mirror["view"]
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		_next = index + 1
		return


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode != TOGGLE_KEY:
		return
	enabled = not enabled
	for mirror in _mirrors:
		var screen: MeshInstance3D = mirror["screen"]
		screen.visible = enabled


## True if the middle or a corner of the mirror is in view.
func _on_screen(viewer: Camera3D, car: Transform3D, mirror: Dictionary) -> bool:
	var half: Vector2 = mirror["half"]
	var place: Vector3 = mirror["place"]
	for corner in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var offset := Vector3(corner.x * half.x, corner.y * half.y, 0.0)
		if viewer.is_position_in_frustum(car * (place + offset)):
			return true
	return false
