extends RefCounted
## Decides where the shop boards of one map cell go. Runs on a worker thread, so
## nothing here may touch the scene tree. Positions are Vector2(x, z), or Vector3 with
## y up, in metres from the cell's corner, the same as the road code.
##
## Every named shop, cafe, pub, fuel station and so on that OpenStreetMap maps gets:
## - a board on the wall of its building that faces the nearest road, above the
##   shopfront, saying the name written in OpenStreetMap; and
## - for food places and fuel stations, a tall pole board beside the road as well,
##   so they can be spotted from a distance.
## A place with no mapped building and no pole board gets nothing. Boards use one plain
## colour for each kind of place and carry no company logos or lettering styles.

const Rules = preload("res://src/shops/shop_rules.gd")

const BOARD_DEPTH := 0.14
const WALL_BOARD_HEIGHT := 0.95
## Wall text is this tall, in metres. Width of one letter is about 0.62 of that.
const WALL_TEXT := 0.5
const POLE_TEXT := 0.65
const POLE_HEIGHT := 6.5
const POLE_SIZE := 0.22
const NEAREST_ROAD := 45.0
const BUILDING_REACH := 8.0
const DUPLICATE_RANGE := 25.0

## Mesh pieces for every board and pole, ready for ArrayMesh.add_surface_from_arrays.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
## Lettering made near the car: { pos, yaw, text, front, pixel, both, near }.
var labels: Array[Dictionary] = []
## Collision triangles for the poles.
var solid := PackedVector3Array()
## Where the Blender gooseneck lamps go over wall boards: [{ pos: Vector3, yaw: float }].
var lamp_spots: Array = []

var _ways: Array = []
var _used: Dictionary = {}  # "building number edge number" -> Array of [from, to] along it


func is_empty() -> bool:
	return indices.is_empty()


## "data" is MapData, "ways" the road graph's ways, "terrain" a HeightGrid, "inside" the
## cell's own square, "local" something with to_world(lat, lon), and "outlines" the
## cell's buildings as [outline, middle, feature] lists.
func plan(data, ways: Array, terrain, inside: Rect2, local, outlines: Array) -> void:
	vertices = PackedVector3Array()
	normals = PackedVector3Array()
	colors = PackedColorArray()
	indices = PackedInt32Array()
	labels.clear()
	solid = PackedVector3Array()
	_ways = ways
	_used.clear()
	var seen: Array = []  # [text, Vector2]
	var places: Array = data.shops.duplicate()
	places.sort_custom(func(first: Dictionary, second: Dictionary) -> bool:
		return int(first["id"]) < int(second["id"]))
	for place in places:
		var world: Vector3 = local.to_world(float(place["lat"]), float(place["lon"]))
		var point := Vector2(world.x, world.z)
		if not inside.has_point(point):
			continue  # It belongs to the neighbouring cell.
		var text := str(place["text"])
		if _is_duplicate(seen, text, point):
			continue
		seen.append([text, point])
		var kind := str(place["kind"])
		var road := _nearest_road(point)
		if road.is_empty():
			continue
		var found := _building_at(point, outlines)
		if found >= 0:
			_wall_board(found, outlines[found], text, kind, point, road, terrain)
		if Rules.wants_pole(kind) and float(road["distance"]) < NEAREST_ROAD:
			_pole_board(text, kind, point, road, terrain)


func _is_duplicate(seen: Array, text: String, point: Vector2) -> bool:
	for item in seen:
		if item[0] == text and (item[1] as Vector2).distance_to(point) < DUPLICATE_RANGE:
			return true
	return false


## { "point": Vector2 on the road's centre line, "distance": float, "half": float }
## for the nearest road, or an empty dictionary if there is none close by.
func _nearest_road(point: Vector2) -> Dictionary:
	var best := {}
	var best_distance := NEAREST_ROAD * 2.0
	for way in _ways:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var closest := Geometry2D.get_closest_point_to_segment(point, points[i - 1], points[i])
			var distance := point.distance_to(closest)
			if distance < best_distance:
				best_distance = distance
				best = {"point": closest, "distance": distance, "half": float(way["width"]) * 0.5}
	return best


## Number of the building whose outline holds the point, or else the nearest one within
## reach of it. -1 if there is none.
func _building_at(point: Vector2, outlines: Array) -> int:
	var best := -1
	var best_distance := BUILDING_REACH
	for n in outlines.size():
		var outline: PackedVector2Array = outlines[n][0]
		if outline.size() < 3:
			continue
		var box := Rect2(outline[0], Vector2.ZERO)
		for corner in outline:
			box = box.expand(corner)
		if not box.grow(BUILDING_REACH).has_point(point):
			continue
		if Geometry2D.is_point_in_polygon(point, outline):
			return n
		for i in outline.size():
			var edge_end := outline[(i + 1) % outline.size()]
			var distance := point.distance_to(
				Geometry2D.get_closest_point_to_segment(point, outline[i], edge_end))
			if distance < best_distance:
				best_distance = distance
				best = n
	return best


func _wall_board(number: int, item: Array, text: String, kind: String, point: Vector2,
		road: Dictionary, terrain) -> void:
	var outline: PackedVector2Array = item[0]
	var tags: Dictionary = item[2]["tags"]
	var area := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		area += a.x * b.y - b.x * a.y
	if absf(area) < 20.0:
		return  # A sliver or a shed too small to carry a board.
	var width_wanted := clampf(text.length() * WALL_TEXT * 0.62 + 0.8, 2.4, 9.0)
	# Edges that are long enough, nearest first, those facing the road before the rest.
	var edges: Array = []
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var along := b - a
		var length := along.length()
		if length < 3.0:
			continue
		var direction := along / length
		var out := Vector2(direction.y, -direction.x)
		if area < 0.0:
			out = -out
		var middle := (a + b) * 0.5
		var score := middle.distance_to(road["point"])
		if out.dot((road["point"] as Vector2) - middle) <= 0.0:
			score += 40.0
		edges.append([score, i, a, direction, length, out])
	edges.sort_custom(func(first: Array, second: Array) -> bool: return first[0] < second[0])
	for edge in edges:
		var length: float = edge[4]
		var width := minf(width_wanted, length - 0.5)
		if width < 1.8:
			continue
		var direction: Vector2 = edge[3]
		var start: Vector2 = edge[2]
		var preferred := clampf((point - start).dot(direction), width * 0.5 + 0.25,
			length - width * 0.5 - 0.25)
		var centre := _free_place("%d %d" % [number, edge[1]], preferred, width, length)
		if centre < 0.0:
			continue
		var out: Vector2 = edge[5]
		var spot := start + direction * centre
		var ground: float = terrain.height(spot)
		var top := _building_height(tags)
		var middle_height := 3.3 if top >= 4.2 else maxf(top - 0.8, 2.3)
		var depth := BOARD_DEPTH
		var yaw := atan2(out.x, out.y)
		var base := Vector3(spot.x + out.x * depth * 0.5, ground + middle_height,
			spot.y + out.y * depth * 0.5)
		_add_box(base, Basis(Vector3.UP, yaw), Vector3(width, WALL_BOARD_HEIGHT, depth),
			Rules.COLOURS[kind], Color8(70, 70, 74), false)
		_add_label(base, yaw, text, depth * 0.5 + 0.012, width, WALL_TEXT, false, 120.0)
		_add_frame(base, yaw, width, WALL_BOARD_HEIGHT, depth)
		return


## A free stretch along an edge for a board "width" wide, as close to "preferred" as
## possible. Returns its middle, or -1 if there is none. The stretch is then reserved.
func _free_place(key: String, preferred: float, width: float, length: float) -> float:
	var taken: Array = _used.get(key, [])
	var shift := 0.0
	for step in 12:
		for sign_of in ([1.0, -1.0] if step > 0 else [1.0]):
			var middle: float = preferred + shift * sign_of
			if middle - width * 0.5 < 0.2 or middle + width * 0.5 > length - 0.2:
				continue
			var clear := true
			for span in taken:
				if middle - width * 0.5 < span[1] + 0.3 and middle + width * 0.5 > span[0] - 0.3:
					clear = false
			if clear:
				taken.append([middle - width * 0.5, middle + width * 0.5])
				_used[key] = taken
				return middle
		shift += width * 0.6
	return -1.0


## Metres from a "height" tag, or from "building:levels", else a guess of two storeys.
static func _building_height(tags: Dictionary) -> float:
	var height := str(tags.get("height", "")).to_float()
	if height > 0.0:
		return height
	var levels := str(tags.get("building:levels", "")).to_float()
	if levels > 0.0:
		return levels * 3.2
	return 6.0


func _pole_board(text: String, kind: String, point: Vector2, road: Dictionary, terrain) -> void:
	var road_point: Vector2 = road["point"]
	var toward := road_point - point
	var distance := toward.length()
	if distance < 0.5:
		toward = Vector2(0.0, 1.0)
		distance = 0.5
	var face := toward / distance
	var spot := point
	# Never on the road itself: step back to just beyond its edge.
	var edge := float(road["half"]) + 2.0
	if distance < edge:
		spot = road_point - face * edge
	var ground: float = terrain.height(spot)
	var width := clampf(text.length() * POLE_TEXT * 0.62 + 0.9, 3.0, 7.0)
	var yaw := atan2(face.x, face.y)
	var pole_basis := Basis(Vector3.UP, yaw)
	var grey := Color8(70, 70, 74)
	_add_box(Vector3(spot.x, ground + POLE_HEIGHT * 0.5, spot.y), pole_basis,
		Vector3(POLE_SIZE, POLE_HEIGHT, POLE_SIZE), grey, grey, true)
	var board_height := 1.7
	var board := Vector3(spot.x + face.x * 0.2, ground + POLE_HEIGHT - 0.2, spot.y + face.y * 0.2)
	_add_box(board, pole_basis, Vector3(width, board_height, BOARD_DEPTH),
		Rules.COLOURS[kind], Rules.COLOURS[kind], false)
	_add_label(board, yaw, text, BOARD_DEPTH * 0.5 + 0.012, width, POLE_TEXT, true, 160.0)


## A dark frame round a board, and two lamps over it that light it at night.
func _add_frame(base: Vector3, yaw: float, width: float, board_height: float, depth: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	var dark := Color8(44, 46, 50)
	var thick := 0.07
	var deep := depth + 0.06
	var forward := turn * Vector3(0.0, 0.0, 0.015)
	for y in [board_height * 0.5 + thick * 0.5, -board_height * 0.5 - thick * 0.5]:
		_add_box(base + forward + turn * Vector3(0.0, y, 0.0), turn,
			Vector3(width + thick * 2.0, thick, deep), dark, dark, false)
	for x in [width * 0.5 + thick * 0.5, -width * 0.5 - thick * 0.5]:
		_add_box(base + forward + turn * Vector3(x, 0.0, 0.0), turn,
			Vector3(thick, board_height, deep), dark, dark, false)
	if width >= 3.0:
		for x in [width * 0.27, -width * 0.27]:
			lamp_spots.append({"pos": base + turn * Vector3(x, board_height * 0.5 + thick, depth * 0.5 + 0.03),
				"yaw": yaw})


func _add_label(centre: Vector3, yaw: float, text: String, front: float, width: float,
		text_height: float, both: bool, near: float) -> void:
	# Label3D draws a capital letter about 0.7 of font_size * pixel_size tall, and a
	# letter is about 0.62 of that wide. Shrink the text if the name is too long.
	var wanted := text_height / (96.0 * 0.7)
	var fit := (width - 0.5) / maxf(float(text.length()) * 0.62 * 96.0 * 0.7, 1.0)
	labels.append({"pos": centre, "yaw": yaw, "text": text, "front": front,
		"pixel": minf(wanted, fit), "both": both, "near": near})


## Adds a box. "front" colours the +z face, "back" the -z face, grey the other four.
func _add_box(centre: Vector3, basis: Basis, size: Vector3, front: Color, back: Color,
		solid_too: bool) -> void:
	var half := size * 0.5
	var grey := Color8(60, 60, 64)
	# Each face: normal, then the two axes (u cross v = normal), then its colour.
	var faces := [
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP, front],
		[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT, back],
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK, grey],
		[Vector3.LEFT, Vector3.BACK, Vector3.UP, grey],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT, grey],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK, grey],
	]
	for face in faces:
		var normal: Vector3 = face[0]
		var u: Vector3 = face[1]
		var v: Vector3 = face[2]
		# Corner positions in the box's own space, in clockwise order seen from outside.
		var reach_n := Vector3(normal.x * half.x, normal.y * half.y, normal.z * half.z)
		var reach_u := Vector3(u.x * half.x, u.y * half.y, u.z * half.z)
		var reach_v := Vector3(v.x * half.x, v.y * half.y, v.z * half.z)
		var corners := [reach_n - reach_u - reach_v , reach_n - reach_u + reach_v,
			reach_n + reach_u + reach_v, reach_n + reach_u - reach_v]
		var first := vertices.size()
		for corner in corners:
			vertices.append(centre + basis * corner)
			normals.append(basis * normal)
			colors.append(face[3])
		for k in [0, 1, 2, 0, 2, 3]:
			indices.append(first + k)
		if solid_too:
			for k in [0, 1, 2, 0, 2, 3]:
				solid.append(vertices[first + k])
