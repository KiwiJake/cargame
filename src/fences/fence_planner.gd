extends RefCounted
## Puts fences between neighbouring houses and behind them, and now and then a low
## hedge or wall along the front. Runs on a worker thread, so
## nothing here may touch the scene tree. Positions are Vector2(x, z), or Vector3 with
## y up, in metres from the cell's corner, the same as the road code.
##
## These fences are INVENTED: the downloaded map data has no fences. Choices are picked
## from map ids, so everything looks the same every time. As on a usual New Zealand
## street, most front yards are open, with tall wooden fences along the sides from the
## front of the house backwards, and across the back. No fence crosses a road, a
## driveway or a building.

const HOUSE_TYPES := ["house", "detached", "semidetached_house", "residential",
	"bungalow", "cabin", "terrace", "farm"]
const STREETS := ["residential", "living_street", "unclassified", "tertiary", "secondary"]
## Metres from the road's edge to the fence. The footpath ends 1.9 m from the edge.
const SETBACK := 2.4
## No fence comes nearer than this to the edge of any road or driveway in the map.
const CLEAR := 2.2
## Length of one piece of fence.
const PIECE_LENGTH := 2.4
## Houses farther than this from the fence line get no fence.
const REACH := 28.0
const BUCKET := 40.0
## Fences are grouped in squares this wide, so that distant ones can be hidden.
const GROUP := 200.0

## One house in this many has something along the front.
const FRONT_ONE_IN := 10
## Metres of back garden behind a house.
const BACK_YARD := 6.0
## Side fences reach no farther than this from front to back.
const DEEPEST := 30.0
## Houses farther apart than this are not treated as neighbours.
const NEIGHBOUR_GAP := 28.0
## Boundary fences: tall palings, dark stained, natural and weathered.
const BOUNDARY := [
	[4, 1.80, 0.0, Color(0.17, 0.15, 0.14)],
	[4, 1.80, 0.0, Color(0.50, 0.37, 0.25)],
	[4, 1.80, 0.0, Color(0.46, 0.43, 0.39)],
]

## Styles: [kind for the shader, height, thickness, colour].
const STYLES := [
	[0, 1.15, 0.05, Color(0.46, 0.34, 0.23)],  # Timber palings.
	[0, 1.10, 0.05, Color(0.55, 0.52, 0.47)],  # Weathered palings.
	[1, 0.95, 0.0, Color(0.90, 0.89, 0.85)],   # White pickets.
	[2, 0.80, 0.20, Color(0.55, 0.29, 0.22)],  # Low brick wall.
	[2, 0.75, 0.20, Color(0.66, 0.64, 0.60)],  # Low block wall.
	[3, 1.10, 0.50, Color(0.20, 0.32, 0.14)],  # Hedge.
	[3, 0.95, 0.45, Color(0.28, 0.38, 0.16)],  # Lighter hedge.
]

## Group square (Vector2i) -> { "vertices", "normals", "colors", "uvs" }
var groups: Dictionary = {}
## Collision triangles.
var solid := PackedVector3Array()
var count := 0
## How many of the pieces are along the front, and how many between houses.
var front_count := 0
var boundary_count := 0
## Set before plan(): driveways already built, and house ids with nothing along the front.
var given_driveways: Array = []
var open_fronts: Dictionary = {}
## Where each driveway gap is: [point on the fence line, direction away from the road].
var driveways: Array = []
## Set before plan(): no fence beside these points (bus stops).
var keep_clear: Array = []
var _inside := Rect2()
var _roads: Dictionary = {}  # Vector2i -> [[a, b, half width, way, distance to a], ...]
var _walls: Dictionary = {}  # Vector2i -> [[a, b], ...]
var _terrain
## Houses by [way, side]: {"low", "high" (along the street), "front", "back" (out from
## its middle), "left", "right" (where its back fence ends), "pick"}.
var _houses: Dictionary = {}
var _placed: Dictionary = {}  # Vector2i -> [[middle, direction], ...] of boundary pieces.


func is_empty() -> bool:
	return count == 0


## "ways" are the road graph's ways, "outlines" is the list of [outline, middle, feature]
## of the buildings, "terrain" a HeightGrid and "inside" the cell's own square.
func plan(ways: Array, outlines: Array, terrain, inside: Rect2) -> void:
	groups = {}
	solid = PackedVector3Array()
	count = 0
	front_count = 0
	boundary_count = 0
	_houses = {}
	_placed = {}
	_roads = {}
	_walls = {}
	_terrain = terrain
	_inside = inside
	driveways = given_driveways.duplicate()
	var lines: Array = []  # Per way: distance along it at each point.
	for number in ways.size():
		var way: Dictionary = ways[number]
		var points: PackedVector2Array = way["points"]
		var half: float = float(way["width"]) * 0.5
		var distances := PackedFloat32Array([0.0])
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			distances.append(distances[i - 1] + a.distance_to(b))
			# Roads are also looked up from houses, so they are filed REACH farther out.
			_file(_roads, a, b, half + REACH, [a, b, half, number, distances[i - 1]])
		lines.append(distances)

	# Each house claims pieces of fence line along its nearest street.
	var claims: Dictionary = {}  # [way, side, piece] -> [gap to the road, style or -1]
	for item in outlines:
		var outline: PackedVector2Array = item[0]
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			_file(_walls, a, b, PIECE_LENGTH, [a, b])
		_claim(outline, item[1], item[2], ways, lines, claims)

	for key in claims:
		var style: int = claims[key][1]
		if style >= 0:
			_add_piece(ways[key.x], lines[key.x], float(key.y), key.z, STYLES[style], inside)
	_add_side_fences(ways, lines)
	_add_back_fences(ways, lines)


func _claim(outline: PackedVector2Array, middle: Vector2, feature: Dictionary,
		ways: Array, lines: Array, claims: Dictionary) -> void:
	var tags: Dictionary = feature["tags"]
	var kind := str(tags.get("building", ""))
	if tags.has("shop") or tags.has("amenity") or tags.has("name") or outline.size() < 3:
		return
	if not HOUSE_TYPES.has(kind):
		if kind != "yes":
			return
		var area := _area(outline)
		if area < 50.0 or area > 300.0:
			return
	# The nearest street.
	var found := -1
	var best := INF
	var start_best := Vector2.ZERO
	var direction_best := Vector2.RIGHT
	var offset := 0.0
	for entry in _roads.get(_key(middle), []):
		var number: int = entry[3]
		if not STREETS.has(ways[number]["kind"]):
			continue
		var closest := Geometry2D.get_closest_point_to_segment(middle, entry[0], entry[1])
		var gap := middle.distance_to(closest) - float(entry[2])
		if gap < best:
			best = gap
			found = number
			start_best = entry[0]
			direction_best = (entry[1] - entry[0]).normalized()
			offset = entry[4]
	if found < 0 or best > REACH:
		return
	var across := Vector2(-direction_best.y, direction_best.x)
	var side := 1 if (middle - start_best).dot(across) > 0.0 else -1
	var half: float = float(ways[found]["width"]) * 0.5
	# The house's width along the street. It must stand behind the fence line.
	var low := INF
	var high := -INF
	var front := INF
	var back := -INF
	for point in outline:
		var out: float = (point - start_best).dot(across) * side
		if out < half + SETBACK + 1.0:
			return
		front = minf(front, out)
		back = maxf(back, out)
		var along: float = (point - start_best).dot(direction_best)
		low = minf(low, along)
		high = maxf(high, along)
	var pick := absi(hash(int(feature["id"])))
	var group := Vector2i(found, side)
	if not _houses.has(group):
		_houses[group] = []
	_houses[group].append({"low": offset + low, "high": offset + high, "front": front,
		"back": back, "left": offset + low - 3.0, "right": offset + high + 3.0, "pick": pick})
	# Most fronts are open. The others get a hedge or a low wall.
	@warning_ignore("integer_division")
	var style: int = [3, 4, 5, 6][(pick / 11) % 4] if pick % FRONT_ONE_IN == 0 \
		and not open_fronts.has(int(feature["id"])) else -1
	var from := offset + low - 3.0
	var to := offset + high + 3.0
	# A driveway gap beside the house, at one end or the other.
	@warning_ignore("integer_division")
	var gap_at_start := (pick / 37) % 2 == 0
	var gap_from := from if gap_at_start else to - 3.2
	var gap_to := gap_from + 3.2
	var length: float = lines[found][lines[found].size() - 1]
	var gate_at: float = gap_from + 1.6
	if pick % 5 != 0 and not open_fronts.has(int(feature["id"])) and gate_at > 0.0 and gate_at < length:
		var gate := _beside(ways[found]["points"], lines[found], gate_at, (half + SETBACK) * side)
		if _inside.has_point(gate) and not _near_road(gate):
			driveways.append([gate, across * float(side)])
	for piece in range(maxi(0, floori(from / PIECE_LENGTH)), ceili(to / PIECE_LENGTH)):
		var centre: float = (piece + 0.5) * PIECE_LENGTH
		if centre < from or centre > to or centre > length:
			continue
		var key := Vector3i(found, side, piece)
		var open := centre > gap_from and centre < gap_to
		var value := [best, -1 if open else style]
		# Where two houses want the same piece, the one nearer the road has it.
		if not claims.has(key) or best < float(claims[key][0]):
			claims[key] = value


func _add_piece(way: Dictionary, distances: PackedFloat32Array, side: float, piece: int,
		style: Array, inside: Rect2) -> void:
	var points: PackedVector2Array = way["points"]
	var length: float = distances[distances.size() - 1]
	var out: float = float(way["width"]) * 0.5 + SETBACK
	var from := piece * PIECE_LENGTH
	var to := minf(from + PIECE_LENGTH, length)
	if to - from < 0.5:
		return
	var a := _beside(points, distances, from, out * side)
	var b := _beside(points, distances, to, out * side)
	var middle := (a + b) * 0.5
	var run := a.distance_to(b)
	if not inside.has_point(middle) or run < 0.3 or run > PIECE_LENGTH * 1.6:
		return
	for point in [a, middle, b]:
		if _near_road(point) or _terrain.is_sea(point):
			return
	if _crosses_building(a, b):
		return
	for spot in keep_clear:
		if middle.distance_to(spot) < 2.8:
			return
	_add_geometry(a, b, from, style)
	count += 1
	front_count += 1


## Tall fences between neighbours, from the front of the houses to the back.
func _add_side_fences(ways: Array, lines: Array) -> void:
	for group in _houses:
		var houses: Array = _houses[group]
		houses.sort_custom(func(a, b): return a["low"] < b["low"])
		var way: Dictionary = ways[group.x]
		var nearest: float = float(way["width"]) * 0.5 + SETBACK + 1.5
		for i in houses.size():
			var a: Dictionary = houses[i]
			for j in range(i + 1, houses.size()):
				var b: Dictionary = houses[j]
				var gap: float = float(b["low"]) - float(a["high"])
				if gap > NEIGHBOUR_GAP:
					break
				# Skip a house at the back of a section, or one overlapping this one.
				if gap < 0.8 or absf(float(a["front"]) - float(b["front"])) > 14.0:
					continue
				var at: float = (float(a["high"]) + float(b["low"])) * 0.5
				a["right"] = at
				b["left"] = at
				var from: float = maxf(maxf(float(a["front"]), float(b["front"])), nearest)
				var to: float = minf(maxf(float(a["back"]), float(b["back"])) + BACK_YARD,
					from + DEEPEST)
				var style: Array = BOUNDARY[(int(a["pick"]) + int(b["pick"])) % BOUNDARY.size()]
				var points: PackedVector2Array = way["points"]
				var length: float = lines[group.x][lines[group.x].size() - 1]
				if at > 0.0 and at < length:
					var out := from
					while out < to - 0.5:
						var next := minf(out + PIECE_LENGTH, to)
						_add_boundary(_beside(points, lines[group.x], at, out * group.y),
							_beside(points, lines[group.x], at, next * group.y), out, style)
						out = next
				break


## A tall fence across the back of each house's section.
func _add_back_fences(ways: Array, lines: Array) -> void:
	for group in _houses:
		var way: Dictionary = ways[group.x]
		var points: PackedVector2Array = way["points"]
		var length: float = lines[group.x][lines[group.x].size() - 1]
		for house in _houses[group]:
			var out: float = (float(house["back"]) + BACK_YARD) * group.y
			var style: Array = BOUNDARY[int(house["pick"]) % BOUNDARY.size()]
			var at: float = maxf(float(house["left"]), 0.0)
			var end: float = minf(float(house["right"]), length)
			while at < end - 0.5:
				var next := minf(at + PIECE_LENGTH, end)
				_add_boundary(_beside(points, lines[group.x], at, out),
					_beside(points, lines[group.x], next, out), at, style)
				at = next


func _add_boundary(a: Vector2, b: Vector2, start: float, style: Array) -> void:
	var middle := (a + b) * 0.5
	var run := a.distance_to(b)
	if not _inside.has_point(middle) or run < 0.3 or run > PIECE_LENGTH * 1.6:
		return
	for point in [a, middle, b]:
		if _near_road(point) or _terrain.is_sea(point):
			return
	if _crosses_building(a, b):
		return
	for spot in keep_clear:
		if middle.distance_to(spot) < 2.8:
			return
	# Leave the invented driveways open, as far back as a parked car reaches.
	for drive in driveways:
		var gate: Vector2 = drive[0]
		var inward: Vector2 = drive[1]
		var closest := Geometry2D.get_closest_point_to_segment(middle, gate, gate + inward * 6.0)
		if middle.distance_to(closest) < 1.9:
			return
	# Neighbours and back-to-back sections must not build the same fence twice.
	var direction := (b - a).normalized()
	var cell := Vector2i(floori(middle.x / 8.0), floori(middle.y / 8.0))
	for x in range(cell.x - 1, cell.x + 2):
		for y in range(cell.y - 1, cell.y + 2):
			for other in _placed.get(Vector2i(x, y), []):
				if middle.distance_to(other[0]) < 1.8 \
						and absf(direction.dot(other[1])) > 0.8:
					return
	if not _placed.has(cell):
		_placed[cell] = []
	_placed[cell].append([middle, direction])
	_add_geometry(a, b, start, style)
	count += 1
	boundary_count += 1


## The point "offset" metres to the side of the road, "at" metres along it.
func _beside(points: PackedVector2Array, distances: PackedFloat32Array, at: float,
		offset: float) -> Vector2:
	var i := 1
	while i < points.size() - 1 and distances[i] < at:
		i += 1
	var direction := (points[i] - points[i - 1]).normalized()
	var spot := points[i - 1] + direction * (at - distances[i - 1])
	return spot + Vector2(-direction.y, direction.x) * offset


func _near_road(point: Vector2) -> bool:
	for entry in _roads.get(_key(point), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, entry[0], entry[1])
		if point.distance_to(closest) < float(entry[2]) + CLEAR:
			return true
	return false


func _crosses_building(a: Vector2, b: Vector2) -> bool:
	for key in [_key(a), _key(b)]:
		for entry in _walls.get(key, []):
			if Geometry2D.segment_intersects_segment(a, b, entry[0], entry[1]) != null:
				return true
	return false


## "start" is the distance along the street, so that boards line up between pieces.
func _add_geometry(a: Vector2, b: Vector2, start: float, style: Array) -> void:
	var kind: int = style[0]
	var height: float = style[1]
	var thickness: float = style[2]
	var paint: Color = style[3]
	paint.a = kind / 4.0
	var middle := (a + b) * 0.5
	var group := Vector2i(floori(middle.x / GROUP), floori(middle.y / GROUP))
	if not groups.has(group):
		groups[group] = {"vertices": PackedVector3Array(), "normals": PackedVector3Array(),
			"colors": PackedColorArray(), "uvs": PackedVector2Array()}
	var mesh: Dictionary = groups[group]
	var along := (b - a).normalized()
	var across := Vector2(-along.y, along.x)
	var normal := Vector3(across.x, 0.0, across.y)
	var run := a.distance_to(b)
	# Slightly into the ground, so there is no gap on uneven ground.
	var low_a := Vector3(a.x, _terrain.height(a) - 0.05, a.y)
	var low_b := Vector3(b.x, _terrain.height(b) - 0.05, b.y)
	var up := Vector3(0.0, height + 0.05, 0.0)
	var uv := [Vector2(start, 0.0), Vector2(start, height), Vector2(start + run, height),
		Vector2(start + run, 0.0)]
	if thickness <= 0.0:
		_quad(mesh, [low_a, low_a + up, low_b + up, low_b], normal, paint, uv)
	else:
		var side := normal * (thickness * 0.5)
		for face in [1.0, -1.0]:
			var shift: Vector3 = side * face
			_quad(mesh, [low_a + shift, low_a + up + shift, low_b + up + shift, low_b + shift],
				normal * face, paint, uv)
		var flat := [Vector2(start, height), Vector2(start, height), Vector2(start + run, height),
			Vector2(start + run, height)]
		_quad(mesh, [low_a + up - side, low_a + up + side, low_b + up + side, low_b + up - side],
			Vector3.UP, paint, flat)
		var end := Vector3(along.x, 0.0, along.y)
		for cap in [[low_a, -end, start], [low_b, end, start + run]]:
			var foot: Vector3 = cap[0]
			var u: float = cap[2]
			_quad(mesh, [foot - side, foot - side + up, foot + side + up, foot + side],
				cap[1], paint, [Vector2(u, 0.0), Vector2(u, height), Vector2(u, height),
				Vector2(u, 0.0)])
	for corner in [low_a, low_a + up, low_b + up, low_a, low_b + up, low_b]:
		solid.append(corner)


## Two triangles, wound clockwise as seen from the side the normal points to.
func _quad(mesh: Dictionary, corners: Array, normal: Vector3, colour: Color, uv: Array) -> void:
	var first: Vector3 = corners[0]
	var second: Vector3 = corners[1]
	var third: Vector3 = corners[2]
	var order := [0, 1, 2, 0, 2, 3]
	if (third - first).cross(second - first).dot(normal) < 0.0:
		order = [0, 2, 1, 0, 3, 2]
	# Packed arrays are values: take each out, add to it and put it back.
	var vertices: PackedVector3Array = mesh["vertices"]
	var normals: PackedVector3Array = mesh["normals"]
	var colors: PackedColorArray = mesh["colors"]
	var uvs: PackedVector2Array = mesh["uvs"]
	for index in order:
		vertices.append(corners[index])
		normals.append(normal)
		colors.append(colour)
		uvs.append(uv[index])
	mesh["vertices"] = vertices
	mesh["normals"] = normals
	mesh["colors"] = colors
	mesh["uvs"] = uvs


## Files an entry under every bucket its segment, widened by "wide", may touch.
func _file(buckets: Dictionary, a: Vector2, b: Vector2, wide: float, entry: Array) -> void:
	var low := (a.min(b) - Vector2.ONE * wide) / BUCKET
	var high := (a.max(b) + Vector2.ONE * wide) / BUCKET
	# Only the part of the map near this cell matters.
	for x in range(maxi(floori(low.x), -8), mini(floori(high.x), 32) + 1):
		for y in range(maxi(floori(low.y), -8), mini(floori(high.y), 32) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(entry)


static func _key(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))


static func _area(outline: PackedVector2Array) -> float:
	var total := 0.0
	for i in outline.size():
		total += outline[i].cross(outline[(i + 1) % outline.size()])
	return absf(total) * 0.5
