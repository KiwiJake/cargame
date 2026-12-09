extends RefCounted
## Nature taking over the streets: long grass at the edges, weeds coming up through the
## footpaths and leaves lying in the gutters. Runs on a worker thread, so nothing here may
## touch the scene tree. All of it is invented, the same every time, and none of it is
## solid. The driving lanes are left clear.

## 1 is normal, 0.5 half as much, 0 none at all.
const AMOUNT := 1.0
## Metres between the places along a street where something may grow.
const STEP := 1.3
## Copies are grouped in squares this wide, so that distant ones can be hidden.
const GROUP := 64.0
const BUCKET := 40.0

## [kind ("tuft" or "leaves"), group square] -> Array of Transform3D
var groups: Dictionary = {}
var count := 0
## Tended corner gardens, where nothing wild grows: [middle, radius] (see street_edges.gd).
var gardens: Array = []
var _roads: Dictionary = {}  # Vector2i -> [[a, b, half width, way], ...]
var _terrain
var _inside := Rect2()


func is_empty() -> bool:
	return count == 0


## "ways" are the road graph's ways, "terrain" a HeightGrid, "inside" the cell's square.
func plan(ways: Array, terrain, inside: Rect2) -> void:
	groups = {}
	count = 0
	_roads = {}
	_terrain = terrain
	_inside = inside
	for number in ways.size():
		var points: PackedVector2Array = ways[number]["points"]
		var half: float = float(ways[number]["width"]) * 0.5
		for i in range(1, points.size()):
			_file(points[i - 1], points[i], half + 3.0, [points[i - 1], points[i], half, number])
	if AMOUNT <= 0.0:
		return
	var random := RandomNumberGenerator.new()
	for number in ways.size():
		var way: Dictionary = ways[number]
		if str(way["kind"]) in ["motorway", "motorway_link", "service"]:
			continue
		var points: PackedVector2Array = way["points"]
		var ids: PackedInt64Array = way["ids"]
		var half: float = float(way["width"]) * 0.5
		random.seed = hash([ids[0], ids[ids.size() - 1], "overgrowth"])
		for i in range(1, points.size()):
			var a := points[i - 1]
			var length := a.distance_to(points[i])
			if length < STEP:
				continue
			var along := (points[i] - a) / length
			var across := Vector2(-along.y, along.x)
			var at := STEP * 0.5
			while at < length:
				var middle := a + along * at
				for side in [1.0, -1.0]:
					var out: Vector2 = across * side
					# The crack where the road meets the footpath.
					if random.randf() < 0.2 * AMOUNT:
						_add("tuft", middle + out * (half + random.randf_range(0.0, 0.2)),
							number, random.randf_range(0.3, 0.6), random)
					# Weeds coming through the footpath.
					if random.randf() < 0.08 * AMOUNT:
						_add("tuft", middle + out * (half + random.randf_range(0.4, 1.7))
							+ along * random.randf_range(-0.6, 0.6), number,
							random.randf_range(0.2, 0.5), random)
					# Uncut grass behind the footpath.
					if random.randf() < 0.7 * AMOUNT:
						_add("tuft", middle + out * (half + random.randf_range(1.95, 2.25)),
							number, random.randf_range(0.8, 1.5), random)
					# A second, ragged row further back, so the verge looks deep and not a line.
					if random.randf() < 0.3 * AMOUNT:
						_add("tuft", middle + out * (half + random.randf_range(2.4, 3.6))
							+ along * random.randf_range(-0.6, 0.6), number,
							random.randf_range(0.7, 1.4), random)
					# Leaves blown into the gutter.
					if random.randf() < 0.22 * AMOUNT:
						_add("leaves", middle + out * (half - random.randf_range(0.2, 0.6)),
							number, random.randf_range(0.6, 1.2), random)
				at += STEP


func _add(kind: String, spot: Vector2, own: int, size: float,
		random: RandomNumberGenerator) -> void:
	# The turn is drawn first, so that every cell draws the same numbers for a street.
	var turn := random.randf() * TAU
	if not _inside.has_point(spot) or _on_other_road(spot, own) or _terrain.is_sea(spot):
		return
	for garden in gardens:
		if spot.distance_to(garden[0]) < float(garden[1]):
			return
	# Leaves lie on the road surface; grass grows from the ground or the footpath.
	var lift := 0.035 if kind == "leaves" else 0.02
	var height: float = _terrain.road_height(spot) if kind == "leaves" else _terrain.height(spot)
	var basis := Basis(Vector3.UP, turn) * Basis.from_scale(Vector3(size, size, size))
	var key := [kind, Vector2i(floori(spot.x / GROUP), floori(spot.y / GROUP))]
	if not groups.has(key):
		groups[key] = []
	groups[key].append(Transform3D(basis, Vector3(spot.x, height + lift, spot.y)))
	count += 1


## True on another road or driveway, where nothing should be.
func _on_other_road(point: Vector2, own: int) -> bool:
	for entry in _roads.get(Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), []):
		if entry[3] == own:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, entry[0], entry[1])
		if point.distance_to(closest) < float(entry[2]) - 0.1:
			return true
	return false


func _file(a: Vector2, b: Vector2, reach: float, entry: Array) -> void:
	var low := (a.min(b) - Vector2.ONE * reach) / BUCKET
	var high := (a.max(b) + Vector2.ONE * reach) / BUCKET
	# Only the part of the map near this cell matters.
	for x in range(maxi(floori(low.x), -8), mini(floori(high.x), 32) + 1):
		for y in range(maxi(floori(low.y), -8), mini(floori(high.y), 32) + 1):
			var key := Vector2i(x, y)
			if not _roads.has(key):
				_roads[key] = []
			_roads[key].append(entry)
