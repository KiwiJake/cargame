extends RefCounted
## Turns OpenStreetMap building outlines into walls and roofs. Safe to call from
## a worker thread. Heights come from the map tags when present; otherwise they
## are estimated from the building type and size.
## Landmarks gain their detail from "Simple 3D Buildings" tags: separate parts,
## roof shapes (spires, domes), colours and materials.

const HOUSE_TYPES := ["house", "detached", "semidetached_house", "residential",
	"bungalow", "cabin", "terrace", "farm"]
const SHED_TYPES := ["garage", "garages", "shed", "carport", "hut", "greenhouse", "roof"]
## A building tagged only "yes" is treated as a house below this ground area (m2).
const HOUSE_AREA := 300.0
const STOREY := 2.8
const WINDOW_SPACING := 3.0
const EAVE := 0.35
const ROAD_BUCKET := 50.0
const TOWER_HEIGHTS := {"tower": 20.0, "chimney": 30.0, "mast": 30.0,
	"water_tower": 20.0, "lighthouse": 15.0}
## Roofs that rise to the middle: [fraction of the width, fraction of the height].
const PROFILES := {
	"pyramidal": [[1.0, 0.0], [0.0, 1.0]],
	"dome": [[1.0, 0.0], [0.92, 0.38], [0.71, 0.71], [0.38, 0.92], [0.0, 1.0]],
	"onion": [[1.0, 0.0], [1.15, 0.25], [0.9, 0.55], [0.4, 0.8], [0.0, 1.0]],
}
const MATERIALS := {"brick": Color(0.60, 0.32, 0.24), "stone": Color(0.64, 0.61, 0.54),
	"limestone": Color(0.78, 0.74, 0.62), "sandstone": Color(0.75, 0.62, 0.45),
	"glass": Color(0.40, 0.52, 0.62), "wood": Color(0.52, 0.38, 0.24),
	"timber_framing": Color(0.52, 0.38, 0.24), "concrete": Color(0.66, 0.66, 0.64),
	"metal": Color(0.55, 0.58, 0.60), "plaster": Color(0.84, 0.81, 0.73),
	"copper": Color(0.36, 0.62, 0.52), "slate": Color(0.24, 0.27, 0.31),
	"tile": Color(0.50, 0.24, 0.17), "roof_tiles": Color(0.50, 0.24, 0.17)}

const HOUSE_WALLS := [Color(0.84, 0.82, 0.76), Color(0.82, 0.74, 0.57),
	Color(0.56, 0.63, 0.70), Color(0.62, 0.67, 0.56), Color(0.62, 0.33, 0.25),
	Color(0.70, 0.54, 0.40), Color(0.66, 0.66, 0.63), Color(0.88, 0.87, 0.84)]
const LARGE_WALLS := [Color(0.70, 0.69, 0.66), Color(0.55, 0.58, 0.62),
	Color(0.76, 0.70, 0.60), Color(0.60, 0.38, 0.30), Color(0.80, 0.80, 0.78),
	Color(0.45, 0.50, 0.55)]
const ROOFS := [Color(0.19, 0.20, 0.22), Color(0.48, 0.19, 0.14),
	Color(0.21, 0.33, 0.27), Color(0.43, 0.45, 0.47), Color(0.33, 0.23, 0.17),
	Color(0.22, 0.25, 0.30)]
const FLAT_ROOFS := [Color(0.36, 0.37, 0.38), Color(0.48, 0.47, 0.45),
	Color(0.28, 0.29, 0.31)]

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
## Wall triangles the car can crash into.
var solid := PackedVector3Array()
var count := 0
var _road_buckets: Dictionary = {}


## Call before add(): roads that pass through a building leave an opening.
## Driveways ("service") only do so when tagged as passing through.
func set_roads(ways: Array) -> void:
	for way in ways:
		var tags: Dictionary = way["tags"]
		if way["kind"] == "service" and str(tags.get("tunnel", "")) != "building_passage" \
				and str(tags.get("covered", "")) != "yes":
			continue
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var low := points[i - 1].min(points[i]) / ROAD_BUCKET
			var high := points[i - 1].max(points[i]) / ROAD_BUCKET
			for x in range(floori(low.x), floori(high.x) + 1):
				for y in range(floori(low.y), floori(high.y) + 1):
					var key := Vector2i(x, y)
					if not _road_buckets.has(key):
						_road_buckets[key] = []
					_road_buckets[key].append([points[i - 1], points[i]])


## Adds one building. "outline" is its footprint on the ground plane and
## "ground" returns the ground height under a point.
func add(outline: PackedVector2Array, tags: Dictionary, id: int, ground: Callable) -> void:
	var points := _clean(outline)
	if points.size() < 3:
		return
	var signed_area := _signed_area(points)
	if absf(signed_area) < 4.0:
		return
	if signed_area < 0.0:
		points.reverse()
	var area := absf(signed_area)
	var kind := str(tags.get("building", tags.get("building:part", "yes")))
	var tower := str(tags.get("man_made", ""))
	var part := tags.has("building:part")
	var shed := SHED_TYPES.has(kind) or (kind == "yes" and area < 30.0 and not part)
	var house := not shed and not part \
		and (HOUSE_TYPES.has(kind) or (kind == "yes" and area < HOUSE_AREA))
	var pick := absi(hash(id))

	var box := _smallest_box(points)
	var shape := str(tags.get("roof:shape", ""))
	if shape == "":
		var simple: bool = (house or shed and area > 20.0) \
			and area / maxf(box["area"], 1.0) > 0.6
		shape = ("hipped" if pick % 2 == 0 else "gabled") if simple else "flat"
	var rise := _number(tags.get("roof:height", ""))
	if rise <= 0.0:
		rise = _number(tags.get("roof:levels", "")) * STOREY
	if rise <= 0.0:
		if shape in ["dome", "onion"]:
			rise = box["half_short"]
		elif shape == "pyramidal":
			rise = box["half_short"] * 1.4
		else:
			rise = minf(box["half_short"] * 0.55, 2.6 if house or shed else 6.0)
	if shape == "flat":
		rise = 0.0

	# Where the walls start above the ground (arches, upper parts of towers).
	var start := _number(tags.get("min_height", ""))
	if start <= 0.0:
		start = _number(tags.get("building:min_level", "")) * 3.3
	var wall := wall_height(tags, kind, area, house, shed, pick, rise)
	if tower != "" and _number(tags.get("height", "")) <= 0.0:
		wall = TOWER_HEIGHTS.get(tower, wall)
	if _number(tags.get("height", "")) > 0.0:
		var total := _number(tags.get("height", ""))
		rise = minf(rise, maxf(total - start, 0.5))
		wall = maxf(total - rise, start)
	else:
		wall = maxf(wall, start + (0.0 if part else 2.0))

	var low := INF
	var high := -INF
	for point in points:
		var y: float = ground.call(point)
		low = minf(low, y)
		high = maxf(high, y)
	var base := high + start if start > 0.0 else low - 0.3
	var top := high + wall

	var palette: Array = HOUSE_WALLS if house or shed else LARGE_WALLS
	var wall_color: Color = palette[pick % palette.size()]
	wall_color = _colour(tags, "building:colour", "building:material", wall_color)
	# Alpha tells the shader to draw windows.
	wall_color.a = 0.0 if shed or tower != "" \
		or kind in ["church", "cathedral", "roof", "stadium"] else 1.0
	if top - base > 0.05:
		for i in points.size():
			_add_wall(points[i], points[(i + 1) % points.size()], base, high, top,
				wall_color, start < 4.0)

	@warning_ignore("integer_division")
	var roof_pick := pick / 11
	var palette_roof: Array = ROOFS if rise > 0.0 else FLAT_ROOFS
	var roof_color: Color = palette_roof[roof_pick % palette_roof.size()]
	roof_color = _colour(tags, "roof:colour", "roof:material", roof_color)
	if PROFILES.has(shape):
		_add_profile_roof(points, box["centre"], top, rise, PROFILES[shape], roof_color)
	elif shape == "skillion":
		_add_skillion_roof(points, box, top, rise, roof_color, wall_color)
	elif rise > 0.0:
		_add_pitched_roof(points, box, top, rise, shape == "hipped", roof_color, wall_color)
	else:
		_add_flat_roof(points, top, roof_color)
	count += 1


## A colour from the map tags ("#aa8866" or a name), else from the material.
static func _colour(tags: Dictionary, colour_tag: String, material_tag: String,
		otherwise: Color) -> Color:
	var text := str(tags.get(colour_tag, ""))
	if text != "":
		return Color.from_string(text.replace(" ", "").replace("_", ""), otherwise)
	return MATERIALS.get(str(tags.get(material_tag, "")), otherwise)


## Height of the walls in metres.
static func wall_height(tags: Dictionary, kind: String, area: float, house: bool,
		shed: bool, pick: int, rise: float) -> float:
	var total := _number(tags.get("height", ""))
	if total > 0.0:
		return clampf(total - rise, 2.0, 200.0)
	var levels := _number(tags.get("building:levels", ""))
	if levels > 0.0:
		return clampf(levels * (STOREY if house else 3.3), 2.3, 200.0)
	if shed:
		return 2.3
	if house:
		return STOREY
	if kind in ["church", "cathedral", "stadium"]:
		return 10.0
	if kind == "apartments":
		return 3.0 * STOREY
	if kind in ["industrial", "warehouse", "supermarket"]:
		return 6.0
	if area < HOUSE_AREA:
		return STOREY * 2.0
	return STOREY * (2.0 + float(pick % 3))


static func _number(value) -> float:
	var text := str(value).strip_edges().trim_suffix("m").strip_edges()
	return text.to_float() if text.is_valid_float() else 0.0


## Drops repeated points, including the closing one.
static func _clean(outline: PackedVector2Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in outline:
		if points.is_empty() or points[points.size() - 1].distance_squared_to(point) > 0.01:
			points.append(point)
	if points.size() > 1 and points[0].distance_squared_to(points[points.size() - 1]) <= 0.01:
		points.remove_at(points.size() - 1)
	return points


static func _signed_area(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in points.size():
		var a := points[i] - points[0]
		var b := points[(i + 1) % points.size()] - points[0]
		total += a.cross(b)
	return total * 0.5


## The smallest rectangle around the outline, lined up with one of its edges.
static func _smallest_box(points: PackedVector2Array) -> Dictionary:
	var best: Dictionary = {}
	for i in points.size():
		var along := (points[(i + 1) % points.size()] - points[i]).normalized()
		var across := along.orthogonal()
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for point in points:
			var local := Vector2(point.dot(along), point.dot(across))
			low = low.min(local)
			high = high.max(local)
		var size := high - low
		if best.is_empty() or size.x * size.y < best["area"]:
			var middle := (low + high) * 0.5
			var longer := size.x >= size.y
			best = {"area": size.x * size.y,
				"centre": along * middle.x + across * middle.y,
				"axis": along if longer else across,
				"half_long": maxf(size.x, size.y) * 0.5,
				"half_short": minf(size.x, size.y) * 0.5}
	return best


func _blocked_by_road(a: Vector2, b: Vector2) -> bool:
	var low := a.min(b) / ROAD_BUCKET
	var high := a.max(b) / ROAD_BUCKET
	for x in range(floori(low.x), floori(high.x) + 1):
		for y in range(floori(low.y), floori(high.y) + 1):
			for road in _road_buckets.get(Vector2i(x, y), []):
				if Geometry2D.segment_intersects_segment(a, b, road[0], road[1]) != null:
					return true
	return false


func _add_wall(a: Vector2, b: Vector2, base: float, floor_y: float, top: float,
		color: Color, can_hit: bool) -> void:
	if can_hit and _blocked_by_road(a, b):
		return
	var length := a.distance_to(b)
	var along := (b - a) / length
	var normal := Vector3(along.y, 0.0, -along.x)
	# Whole windows only, centred along the wall.
	var usable := floorf(length / WINDOW_SPACING) * WINDOW_SPACING
	var margin := (length - usable) * 0.5
	var size := Vector2(usable, top - floor_y)
	var corners := [Vector3(a.x, base, a.y), Vector3(b.x, base, b.y),
		Vector3(b.x, top, b.y), Vector3(a.x, top, a.y)]
	var coords := [Vector2(-margin, base - floor_y), Vector2(length - margin, base - floor_y),
		Vector2(length - margin, top - floor_y), Vector2(-margin, top - floor_y)]
	for index in [0, 1, 2, 0, 2, 3]:
		_vertex(corners[index], normal, color, coords[index], size)
		if can_hit:
			solid.append(corners[index])


## A hip or gable roof: each edge of the eaves rises to a central ridge.
func _add_pitched_roof(points: PackedVector2Array, box: Dictionary, top: float, rise: float,
		hip: bool, color: Color, wall_color: Color) -> void:
	var eaves := points
	var grown := Geometry2D.offset_polygon(points, EAVE, Geometry2D.JOIN_MITER)
	if grown.size() == 1 and grown[0].size() >= 3:
		eaves = grown[0]
	var reach: float = box["half_long"] - (box["half_short"] if hip else -EAVE)
	var ridge: Vector2 = box["axis"] * maxf(reach, 0.0)
	var from: Vector2 = box["centre"] - ridge
	var to: Vector2 = box["centre"] + ridge
	for i in eaves.size():
		var a := eaves[i]
		var b := eaves[(i + 1) % eaves.size()]
		var ridge_a := from
		var ridge_b := from
		if from.distance_squared_to(to) > 0.01:
			ridge_a = Geometry2D.get_closest_point_to_segment(a, from, to)
			ridge_b = Geometry2D.get_closest_point_to_segment(b, from, to)
		var low_a := Vector3(a.x, top, a.y)
		var low_b := Vector3(b.x, top, b.y)
		var high_a := Vector3(ridge_a.x, top + rise, ridge_a.y)
		var high_b := Vector3(ridge_b.x, top + rise, ridge_b.y)
		_roof_triangle(low_a, low_b, high_b, color, wall_color)
		_roof_triangle(low_a, high_b, high_a, color, wall_color)


func _add_flat_roof(points: PackedVector2Array, top: float, color: Color) -> void:
	for index in Geometry2D.triangulate_polygon(points):
		_vertex(Vector3(points[index].x, top, points[index].y), Vector3.UP,
			Color(color, 0.0), Vector2.ZERO, Vector2.ZERO)


## Spires, pyramids and domes: the outline shrinks towards the centre as it rises.
func _add_profile_roof(points: PackedVector2Array, centre: Vector2, top: float, rise: float,
		profile: Array, color: Color) -> void:
	for level in range(1, profile.size()):
		var below: Array = profile[level - 1]
		var above: Array = profile[level]
		for i in points.size():
			var a := points[i] - centre
			var b := points[(i + 1) % points.size()] - centre
			var corners: Array = []
			for item in [[a, below], [b, below], [b, above], [a, above]]:
				var at: Vector2 = centre + item[0] * item[1][0]
				corners.append(Vector3(at.x, top + rise * item[1][1], at.y))
			_roof_triangle(corners[0], corners[1], corners[2], color, color)
			_roof_triangle(corners[0], corners[2], corners[3], color, color)


## A single sloping roof, falling across the short side.
func _add_skillion_roof(points: PackedVector2Array, box: Dictionary, top: float, rise: float,
		color: Color, wall_color: Color) -> void:
	var across: Vector2 = box["axis"].orthogonal()
	var heights := PackedFloat32Array()
	for point in points:
		var t: float = (point - box["centre"]).dot(across) / maxf(box["half_short"] * 2.0, 0.1)
		heights.append(top + rise * clampf(t + 0.5, 0.0, 1.0))
	for i in points.size():
		var j := (i + 1) % points.size()
		var a := Vector3(points[i].x, heights[i], points[i].y)
		var b := Vector3(points[j].x, heights[j], points[j].y)
		var low_a := Vector3(a.x, top, a.z)
		var low_b := Vector3(b.x, top, b.z)
		_roof_triangle(low_a, low_b, b, color, wall_color)
		_roof_triangle(low_a, b, a, color, wall_color)
	for index in Geometry2D.triangulate_polygon(points):
		_vertex(Vector3(points[index].x, heights[index], points[index].y), Vector3.UP,
			Color(color, 0.0), Vector2.ZERO, Vector2.ZERO)


## Upright triangles (the ends of a gable roof) are painted like the walls.
func _roof_triangle(a: Vector3, b: Vector3, c: Vector3, color: Color,
		wall_color: Color) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0001:
		return
	normal = normal.normalized()
	if normal.y < 0.0:
		normal = -normal
	var paint := Color(color, 0.0)
	if normal.y < 0.15:
		paint = Color(wall_color, 0.0)
	for corner in [a, b, c]:
		_vertex(corner, normal, paint, Vector2.ZERO, Vector2.ZERO)


func _vertex(at: Vector3, normal: Vector3, color: Color, uv: Vector2, uv2: Vector2) -> void:
	vertices.append(at)
	normals.append(normal)
	colors.append(color)
	uvs.append(uv)
	uv2s.append(uv2)


## Arrays for ArrayMesh.add_surface_from_arrays, or [] if there are no buildings.
func mesh_arrays() -> Array:
	if vertices.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	return arrays
