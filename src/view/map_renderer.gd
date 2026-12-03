extends Node3D
## Flat coloured map, now kept hidden and used only for street-name lookup. These
## are NOT the drivable road meshes and have no collision or elevation.

const ROAD_STYLES := {
	"motorway": [14.0, Color(0.95, 0.45, 0.25)],
	"trunk": [13.0, Color(0.95, 0.55, 0.25)],
	"primary": [12.0, Color(0.98, 0.75, 0.30)],
	"secondary": [10.0, Color(0.95, 0.88, 0.45)],
	"tertiary": [9.0, Color(0.90, 0.90, 0.70)],
	"unclassified": [7.0, Color(0.85, 0.85, 0.85)],
	"residential": [7.0, Color(0.85, 0.85, 0.85)],
	"living_street": [6.0, Color(0.75, 0.75, 0.80)],
	"service": [3.5, Color(0.55, 0.55, 0.60)],
}
const WATER_COLOR := Color(0.25, 0.55, 0.90)
const LOOKUP_RANGE := 15.0
const LOOKUP_CELL := 64.0

var road_length_km := 0.0
## Road segments for hover lookup: [start: Vector2, end: Vector2, name: String]
var _segments: Array = []
## Grid cell -> segments near it, so lookups stay fast while driving.
var _grid: Dictionary = {}


func show_map(data, frame) -> void:
	for child in get_children():
		child.queue_free()
	_segments.clear()
	_grid.clear()
	road_length_km = 0.0
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	for feature in data.water:
		var width: float = 18.0 if feature["kind"] == "river" else 4.0
		var points := _project(feature["coords"], frame, 0.0)
		for i in points.size() - 1:
			_add_strip(surface, points[i], points[i + 1], width, WATER_COLOR)

	for feature in data.roads:
		var key: String = str(feature["kind"]).trim_suffix("_link")
		var style: Array = ROAD_STYLES.get(key, ROAD_STYLES["unclassified"])
		# Small height offset keeps roads drawn above water and ground.
		var height: float = 0.5 + float(style[0]) * 0.02
		var points := _project(feature["coords"], frame, height)
		for i in points.size() - 1:
			var a: Vector3 = points[i]
			var b: Vector3 = points[i + 1]
			_add_strip(surface, a, b, style[0], style[1])
			road_length_km += a.distance_to(b) / 1000.0
			var segment := [Vector2(a.x, a.z), Vector2(b.x, b.z), feature["name"]]
			_segments.append(segment)
			_index(segment)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance := MeshInstance3D.new()
	instance.mesh = surface.commit()
	instance.material_override = material
	add_child(instance)


## Name of the road nearest to a ground position, or "" if none is close.
func road_name_near(position_xz: Vector2) -> String:
	var best := LOOKUP_RANGE
	var found := ""
	for segment in _grid.get(_cell(position_xz), []):
		var closest := Geometry2D.get_closest_point_to_segment(position_xz, segment[0], segment[1])
		var distance := position_xz.distance_to(closest)
		if distance < best:
			best = distance
			found = segment[2] if segment[2] != "" else "(unnamed road)"
	return found


func _cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / LOOKUP_CELL), floori(point.y / LOOKUP_CELL))


func _index(segment: Array) -> void:
	var start: Vector2 = segment[0]
	var end: Vector2 = segment[1]
	var reach := Vector2.ONE * LOOKUP_RANGE
	var low := _cell(start.min(end) - reach)
	var high := _cell(start.max(end) + reach)
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var key := Vector2i(x, y)
			if not _grid.has(key):
				_grid[key] = []
			_grid[key].append(segment)


func _project(coords: PackedFloat64Array, frame, height: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in range(0, coords.size() - 1, 2):
		points.append(frame.to_world(coords[i], coords[i + 1], height))
	return points


func _add_strip(surface: SurfaceTool, a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var direction := b - a
	if direction.length_squared() < 0.0001:
		return
	var side := direction.normalized().cross(Vector3.UP) * width * 0.5
	for vertex in [a - side, a + side, b + side, a - side, b + side, b - side]:
		surface.set_color(color)
		surface.add_vertex(vertex)
