extends Node3D
## The 3D world: road meshes and collision, flat ground and water.
## Collision bodies carry metadata "surface" so wheels can tell road from grass.

const Graph = preload("res://src/roads/road_graph.gd")
const Builder = preload("res://src/roads/road_mesh_builder.gd")
const Rules = preload("res://src/roads/road_rules.gd")

const LAYER_ROAD := 1
const LAYER_GROUND := 2
## The car body collides with this layer; its wheels do not rest on it.
const LAYER_BUILDING := 4
const WATER_Y := 0.008
const GROUND_MARGIN := 500.0
const ASPHALT_SHADER = preload("res://src/roads/asphalt.gdshader")
const PAINT_SHADER = preload("res://src/roads/paint.gdshader")
const PATH_SHADER = preload("res://src/roads/path.gdshader")

var graph = Graph.new()
var stats: Dictionary = {}
## Shared materials, see make_materials(). Created by build() if empty.
var materials: Dictionary = {}


func build(data, frame) -> void:
	var started := Time.get_ticks_msec()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	graph.build(data.roads, frame)
	var builder = Builder.new()
	builder.build(graph)

	if materials.is_empty():
		materials = make_materials()
	var triangles := 0
	for key in builder.tiles:
		var tile: Dictionary = builder.tiles[key]
		triangles += _add_tile(PackedVector3Array(tile["road"]), PackedVector3Array(tile["marks"]))

	_add_ground(data, frame)
	_add_water(water_vertices(data, frame))
	stats = graph.stats()
	stats["triangles"] = triangles
	stats["tiles"] = builder.tiles.size()
	stats["milliseconds"] = Time.get_ticks_msec() - started


## A good place to stand: the nearest public road, on the left (New Zealand
## drives on the left). Returns {} if there are no roads.
func nearest_road_spot(near_to: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_score := INF
	for way in graph.ways:
		# Prefer streets over driveways and car park lanes.
		var penalty: float = 200.0 if way["kind"] == "service" else 0.0
		# Never start on a bridge or inside a tunnel.
		if str(way["tags"].get("bridge", "no")) != "no" \
				or str(way["tags"].get("tunnel", "no")) == "yes":
			continue
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var closest := Geometry2D.get_closest_point_to_segment(near_to, points[i - 1], points[i])
			var score := near_to.distance_to(closest) + penalty
			if score >= best_score or points[i - 1].distance_to(points[i]) < 0.01:
				continue
			var direction := (points[i] - points[i - 1]).normalized()
			if str(way["tags"].get("oneway", "")) == "-1":
				direction = -direction
			var spot := closest
			if not Rules.is_one_way(way["kind"], way["tags"]):
				var driver_right := Vector2(-direction.y, direction.x)
				spot -= driver_right * float(way["width"]) * 0.25
			best_score = score
			best = {"position": spot, "direction": direction, "name": way["name"],
				"score": score}
	return best


static func make_materials() -> Dictionary:
	return {
		"asphalt": _road_material(ASPHALT_SHADER, "res://assets/roads/asphalt_detail.png"),
		"ground": _textured(Color(0.18, 0.27, 0.14), Color(0.27, 0.37, 0.19), 0.06),
		"paint": _road_material(PAINT_SHADER, "res://assets/roads/paint_detail.png"),
		"path": _road_material(PATH_SHADER),
		"water": _flat(Color(0.18, 0.36, 0.52)),
	}


## Water triangles. With "bounds", only pieces centred inside it are returned.
## Safe to call from a worker thread.
static func water_vertices(data, frame, bounds := Rect2()) -> PackedVector3Array:
	var vertices := PackedVector3Array()
	for feature in data.water:
		var half: float = 9.0 if feature["kind"] == "river" else 2.0
		var coords: PackedFloat64Array = feature["coords"]
		for i in range(2, coords.size() - 1, 2):
			var a: Vector3 = frame.to_world(coords[i - 2], coords[i - 1], WATER_Y)
			var b: Vector3 = frame.to_world(coords[i], coords[i + 1], WATER_Y)
			if a.distance_squared_to(b) < 0.0001:
				continue
			var middle := (a + b) * 0.5
			if bounds.size != Vector2.ZERO and not bounds.has_point(Vector2(middle.x, middle.z)):
				continue
			var side := (b - a).normalized().cross(Vector3.UP) * half
			for vertex in [a - side, a + side, b + side, a - side, b + side, b - side]:
				vertices.append(vertex)
	return vertices


## Adds one tile of road with its collision. Returns the road triangle count.
func _add_tile(road: PackedVector3Array, marks: PackedVector3Array,
		paths := PackedVector3Array()) -> int:
	var mesh := ArrayMesh.new()
	_add_surface(mesh, road, materials["asphalt"])
	_add_surface(mesh, marks, materials["paint"])
	if materials.has("path"):
		_add_surface(mesh, paths, materials["path"])
	if mesh.get_surface_count() > 0:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		add_child(instance)
	if not road.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(road)
		shape.backface_collision = true
		_add_body(shape, Vector3.ZERO, LAYER_ROAD, "road")
	return floori(road.size() / 3.0)


func _add_surface(mesh: ArrayMesh, vertices: PackedVector3Array, material: Material) -> void:
	if vertices.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _add_body(shape: Shape3D, position_in_world: Vector3, layer: int, surface: String) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.set_meta("surface", surface)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = position_in_world
	add_child(body)


## Flat ground under all roads and water, top surface at height 0.
func _add_ground(data, frame) -> void:
	var points := PackedVector2Array()
	for id in graph.nodes:
		points.append(graph.nodes[id]["pos"])
	for feature in data.water:
		var coords: PackedFloat64Array = feature["coords"]
		for i in range(0, coords.size() - 1, 2):
			var world: Vector3 = frame.to_world(coords[i], coords[i + 1])
			points.append(Vector2(world.x, world.z))
	var area := Rect2()
	if not points.is_empty():
		area = Rect2(points[0], Vector2.ZERO)
	for point in points:
		area = area.expand(point)
	area = area.grow(GROUND_MARGIN)
	var centre := area.get_center()
	var plane := PlaneMesh.new()
	plane.size = area.size
	var instance := MeshInstance3D.new()
	instance.mesh = plane
	instance.material_override = materials["ground"]
	instance.position = Vector3(centre.x, 0.0, centre.y)
	add_child(instance)
	var box := BoxShape3D.new()
	box.size = Vector3(area.size.x, 2.0, area.size.y)
	_add_body(box, Vector3(centre.x, -1.0, centre.y), LAYER_GROUND, "ground")


## Visual only: water has no collision or depth until terrain exists.
func _add_water(vertices: PackedVector3Array) -> void:
	if vertices.is_empty():
		return
	var mesh := ArrayMesh.new()
	_add_surface(mesh, vertices, materials["water"])
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)


## A road shader with its own noise texture (generated in code, no image files).
static func _road_material(shader: Shader, detail_file := "") -> ShaderMaterial:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	noise.fractal_octaves = 4
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.seamless = true
	texture.width = 256
	texture.height = 256
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("noise", texture)
	# The Blender-made detail picture is optional: no file, no change.
	if detail_file != "" and ResourceLoader.exists(detail_file):
		var picture := load(detail_file) as Texture2D
		if picture != null:
			material.set_shader_parameter("detail", picture)
			material.set_shader_parameter("detail_strength", 1.0)
	return material


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material


## Speckled texture generated in code (no image files or licences needed).
static func _textured(dark: Color, light: Color, repeats_per_metre: float) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.12
	var ramp := Gradient.new()
	ramp.set_color(0, dark)
	ramp.set_color(1, light)
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.color_ramp = ramp
	texture.seamless = true
	texture.width = 256
	texture.height = 256
	var material := _flat(Color.WHITE)
	material.albedo_texture = texture
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * repeats_per_metre
	return material
