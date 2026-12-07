extends RefCounted
## The ground of one map cell: heights on a 10 m grid, levelled across roads so
## that they do not tilt or disappear into hillsides. Roads and water are then
## cut to lie exactly on the same triangles. Positions are metres from the
## cell's corner, and every cell computes the same height for a shared point.

const STEP := 10.0
const SIDE := 100  # Grid squares along each edge of a 1 km cell.
const SIZE := STEP * SIDE
## Ground this far beyond the road edge is level with the road (more than the
## diagonal of a grid square), then blends back over BLEND metres.
const FLAT := 14.5
const BLEND := 15.0
const BUCKET := 50.0
## Roads are laid on the hills averaged along their length, so that a crest or a dip in the
## elevation data becomes a gentle curve instead of a sharp ridge across the lanes. The
## heights are taken at these distances either side of the point, with these weights.
const SMOOTH_AT: Array[float] = [-40.0, -20.0, 0.0, 20.0, 40.0]
const SMOOTH_WEIGHT: Array[float] = [1.0, 3.0, 4.0, 3.0, 1.0]
const SKIRT := 60.0
## River beds are cut this deep, with water this far below the banks.
const CHANNEL_DEPTH := 2.8
const CHANNEL_HALF := 12.0
const WATER_DROP := 1.3
## How far from a mapped coastline land and sea are worked out directly.
const COAST_REACH := 100.0
const BEACH_WIDTH := 25.0
## Sea this close to the coastline is shallow and has surf.
const SURF_WIDTH := 14.0
## The sea starts at least this far from a road, which stays on firm ground.
const SEA_MARGIN := 8.0

## True when there is no elevation data here: the ground is flat at height 0.
var flat := true
## True for a downloaded cell with nothing on land: very low ground is sea.
var open_water := false
var _coast_sea: Dictionary = {}  # Vector2i -> true if seaward of the coastline
var _coast_gap: Dictionary = {}  # Vector2i -> distance to the coastline
var _sampler
var _corners: Array = []  # [lat, lon] of the four corners of the cell.
var _nodes: Dictionary = {}  # Vector2i -> height levelled across roads
var _carved: Dictionary = {}  # Vector2i -> height with river beds
var _sea: Dictionary = {}  # Vector2i -> true if the node is under the sea
var _road_buckets: Dictionary = {}  # Vector2i -> [[a, b, half width], ...]
var _channel_buckets: Dictionary = {}  # Vector2i -> [[a, b], ...]


## "geo_of" returns [lat, lon] for a position in the cell.
func setup(sampler, geo_of: Callable) -> void:
	_sampler = sampler
	if sampler == null:
		return
	for z in [0.0, SIZE]:
		for x in [0.0, SIZE]:
			_corners.append(geo_of.call(Vector2(x, z)))
	for point in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0.5)]:
		if not is_nan(_raw(point * SIZE)):
			flat = false


func add_roads(ways: Array) -> void:
	if flat:
		return
	for way in ways:
		var half: float = float(way["width"]) * 0.5
		var reach := Vector2.ONE * (half + FLAT + BLEND)
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var low := (points[i - 1].min(points[i]) - reach) / BUCKET
			var high := (points[i - 1].max(points[i]) + reach) / BUCKET
			# Only the part of the map near this cell matters.
			for x in range(maxi(floori(low.x), -12), mini(floori(high.x), 32) + 1):
				for y in range(maxi(floori(low.y), -12), mini(floori(high.y), 32) + 1):
					var key := Vector2i(x, y)
					if not _road_buckets.has(key):
						_road_buckets[key] = []
					_road_buckets[key].append([points[i - 1], points[i], half])


## Cuts river beds along these centre lines. Call before reading heights.
func add_channels(lines: Array) -> void:
	if flat:
		return
	var reach := Vector2.ONE * CHANNEL_HALF
	for points in lines:
		for i in range(1, points.size()):
			var low: Vector2 = (points[i - 1].min(points[i]) - reach) / BUCKET
			var high: Vector2 = (points[i - 1].max(points[i]) + reach) / BUCKET
			for x in range(maxi(floori(low.x), -12), mini(floori(high.x), 32) + 1):
				for y in range(maxi(floori(low.y), -12), mini(floori(high.y), 32) + 1):
					var key := Vector2i(x, y)
					if not _channel_buckets.has(key):
						_channel_buckets[key] = []
					_channel_buckets[key].append([points[i - 1], points[i]])


## Tells sea from land using mapped coastlines. OpenStreetMap draws them with
## the sea on the right-hand side. Call before reading heights.
func add_coast(lines: Array) -> void:
	if flat:
		return
	var facings: Dictionary = {}
	var reach := Vector2.ONE * COAST_REACH
	for points in lines:
		for i in range(1, points.size()):
			var a: Vector2 = points[i - 1]
			var b: Vector2 = points[i]
			if a.distance_squared_to(b) < 0.0001:
				continue
			var along := (b - a).normalized()
			var right := Vector2(-along.y, along.x)
			var low := (a.min(b) - reach) / STEP
			var high := (a.max(b) + reach) / STEP
			for x in range(maxi(ceili(low.x), -2), mini(floori(high.x), SIDE + 2) + 1):
				for y in range(maxi(ceili(low.y), -2), mini(floori(high.y), SIDE + 2) + 1):
					var key := Vector2i(x, y)
					var point := Vector2(x, y) * STEP
					var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
					var gap := point.distance_to(closest)
					if gap > COAST_REACH:
						continue
					var side := (point - closest).dot(right)
					# At a corner two pieces are equally near: trust the one that
					# faces the point most directly.
					var facing := absf(side) / maxf(gap, 0.001)
					var best: float = _coast_gap.get(key, INF)
					if gap < best - 0.01 or (gap < best + 0.01 and facing > facings[key]):
						_coast_gap[key] = minf(gap, best)
						facings[key] = facing
						_coast_sea[key] = side > 0.0
	# Points farther out take the answer of their neighbours.
	var queue: Array = _coast_sea.keys()
	var next := 0
	while next < queue.size():
		var key: Vector2i = queue[next]
		next += 1
		for move in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var other: Vector2i = key + move
			if mini(other.x, other.y) < -2 or maxi(other.x, other.y) > SIDE + 2 \
					or _coast_sea.has(other):
				continue
			_coast_sea[other] = _coast_sea[key]
			queue.append(other)


## True if a point is out in the water, not merely on the shore.
func is_sea(point: Vector2) -> bool:
	if flat:
		return false
	var i := floori(point.x / STEP)
	var j := floori(point.y / STEP)
	for corner in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1),
			Vector2i(i + 1, j + 1)]:
		node_height(corner.x, corner.y)
		if not _sea.get(corner, false):
			return false
	return true


## From the coastline if one is near, else from the elevation (below sea level).
func _seaward(key: Vector2i, point: Vector2) -> bool:
	if _coast_sea.has(key):
		return _coast_sea[key]
	var raw := _raw(point)
	if is_nan(raw):
		return false
	return raw < -0.5 or (open_water and raw <= 0.1)


## Height of the water surface in a channel.
func water_level(point: Vector2) -> float:
	return natural(point) - WATER_DROP


## Elevation without road levelling or river beds.
func natural(point: Vector2) -> float:
	if flat:
		return 0.0
	var raw := _raw(point)
	return 0.0 if is_nan(raw) else maxf(raw, 0.0)


## Ground height at any point, including river beds.
func height(point: Vector2) -> float:
	return _between(point, true)


## Height for roads: levelled ground before river beds are cut, so that the road
## up to a bridge does not dip into the river.
func road_height(point: Vector2) -> float:
	return _between(point, false)


func _between(point: Vector2, carved: bool) -> float:
	if flat:
		return 0.0
	var x := point.x / STEP
	var z := point.y / STEP
	var i := floori(x)
	var j := floori(z)
	var fx := x - i
	var fz := z - j
	if fx + fz <= 1.0:
		var base := _node(i, j, carved)
		return base + (_node(i + 1, j, carved) - base) * fx \
			+ (_node(i, j + 1, carved) - base) * fz
	var far := _node(i + 1, j + 1, carved)
	return far + (_node(i, j + 1, carved) - far) * (1.0 - fx) \
		+ (_node(i + 1, j, carved) - far) * (1.0 - fz)


func _node(i: int, j: int, carved: bool) -> float:
	return node_height(i, j) if carved else _level(i, j)


## Height of one grid point of the ground.
func node_height(i: int, j: int) -> float:
	var key := Vector2i(i, j)
	if _carved.has(key):
		return _carved[key]
	var result := _level(i, j)
	var point := Vector2(i, j) * STEP
	var near: Array = _channel_buckets.get(
		Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), [])
	if _seaward(key, point) and _road_gap(point) > SEA_MARGIN:
		result = 0.0
		_sea[key] = true
	# A river bed, except right under or beside an ordinary road.
	elif not near.is_empty() and _road_gap(point) > 3.0:
		for channel in near:
			if point.distance_to(Geometry2D.get_closest_point_to_segment(
					point, channel[0], channel[1])) < CHANNEL_HALF:
				result = minf(result, natural(point) - CHANNEL_DEPTH)
				break
	_carved[key] = result
	return result


## Distance to the edge of the nearest ordinary road close by.
func _road_gap(point: Vector2) -> float:
	var best := FLAT + BLEND
	for road in _road_buckets.get(Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, road[0], road[1])
		best = minf(best, point.distance_to(closest) - road[2])
	return best


## A grid point levelled across roads.
func _level(i: int, j: int) -> float:
	var key := Vector2i(i, j)
	if _nodes.has(key):
		return _nodes[key]
	var point := Vector2(i, j) * STEP
	var raw := _raw(point)
	var result := 0.0 if is_nan(raw) else maxf(raw, 0.0)
	var best := FLAT + BLEND
	var nearest := Vector2.ZERO
	var along := Vector2.DOWN
	for road in _road_buckets.get(Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, road[0], road[1])
		var gap: float = point.distance_to(closest) - road[2]
		if gap < best:
			best = gap
			nearest = closest
			along = (road[1] - road[0]).normalized()
	if best < FLAT + BLEND:
		var level := _smoothed(nearest, along)
		if not is_nan(level):
			result = lerpf(maxf(level, 0.0), result, smoothstep(FLAT, FLAT + BLEND, best))
	_nodes[key] = result
	return result


## Elevation averaged along the road's direction (see SMOOTH_AT), or NAN if there is no data.
func _smoothed(point: Vector2, along: Vector2) -> float:
	var middle := _raw(point)
	if is_nan(middle):
		return NAN
	var total := 0.0
	var weights := 0.0
	for i in SMOOTH_AT.size():
		var value := middle if SMOOTH_AT[i] == 0.0 else _raw(point + along * SMOOTH_AT[i])
		if not is_nan(value):
			total += value * SMOOTH_WEIGHT[i]
			weights += SMOOTH_WEIGHT[i]
	return total / weights


## Raw elevation under a point (interpolated between the cell's corners).
func _raw(point: Vector2) -> float:
	var u := point.x / SIZE
	var v := point.y / SIZE
	var lat := lerpf(lerpf(_corners[0][0], _corners[1][0], u),
		lerpf(_corners[2][0], _corners[3][0], u), v)
	var lon := lerpf(lerpf(_corners[0][1], _corners[1][1], u),
		lerpf(_corners[2][1], _corners[3][1], u), v)
	return _sampler.height(lat, lon)


## Lays flat triangles onto the ground, cutting them where the ground bends.
## Each vertex keeps its own y value as its height above the ground. Roads lie at
## road height; with "onto_ground" the triangles follow river beds too.
func drape(vertices: PackedVector3Array, onto_ground := false) -> PackedVector3Array:
	if flat:
		return vertices
	var result := PackedVector3Array()
	for t in range(0, vertices.size() - 2, 3):
		var lift := vertices[t].y
		var triangle := PackedVector2Array([Vector2(vertices[t].x, vertices[t].z),
			Vector2(vertices[t + 1].x, vertices[t + 1].z),
			Vector2(vertices[t + 2].x, vertices[t + 2].z)])
		var low := triangle[0].min(triangle[1]).min(triangle[2])
		var high := triangle[0].max(triangle[1]).max(triangle[2])
		# Column by column, so a long diagonal road stays quick to cut.
		for i in range(floori(low.x / STEP), floori(high.x / STEP) + 1):
			var column := _clip(triangle, Vector2(-1, 0), -i * STEP)
			column = _clip(column, Vector2(1, 0), (i + 1) * STEP)
			if column.size() < 3:
				continue
			var bottom := INF
			var top := -INF
			for point in column:
				bottom = minf(bottom, point.y)
				top = maxf(top, point.y)
			for j in range(floori(bottom / STEP), floori(top / STEP) + 1):
				var square := _clip(column, Vector2(0, -1), -j * STEP)
				square = _clip(square, Vector2(0, 1), (j + 1) * STEP)
				if square.size() < 3:
					continue
				var diagonal := (i + j + 1) * STEP
				for half in [_clip(square, Vector2(1, 1), diagonal),
						_clip(square, Vector2(-1, -1), -diagonal)]:
					result.append_array(_raised(half, lift, onto_ground))
	return result


## The part of a convex polygon where normal.dot(point) <= limit.
static func _clip(polygon: PackedVector2Array, normal: Vector2, limit: float) -> PackedVector2Array:
	var kept := PackedVector2Array()
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var da := normal.dot(a) - limit
		var db := normal.dot(b) - limit
		if da <= 0.0:
			kept.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0):
			kept.append(a.lerp(b, da / (da - db)))
	return kept


## Triangles covering a convex polygon, at "lift" above the ground.
func _raised(polygon: PackedVector2Array, lift: float,
		onto_ground: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	for k in range(1, polygon.size() - 1):
		if absf((polygon[k] - polygon[0]).cross(polygon[k + 1] - polygon[0])) < 0.0001:
			continue
		for point in [polygon[0], polygon[k], polygon[k + 1]]:
			result.append(Vector3(point.x, _between(point, onto_ground) + lift, point.y))
	return result


## Returns { "arrays": mesh arrays, "faces": collision triangles }. A flat cell
## needs only two triangles.
func build_mesh() -> Dictionary:
	var side := 1 if flat else SIDE
	var spacing := SIZE / side
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()  # x: 1 sea, 0.8 shallows, 0 land; y: height
	var beaches := PackedVector2Array()  # x: 1 for beach
	var indices := PackedInt32Array()
	for j in side + 1:
		for i in side + 1:
			var y := 0.0
			var normal := Vector3.UP
			var sea := 0.0
			var beach := 0.0
			if not flat:
				y = node_height(i, j)
				normal = Vector3(node_height(i - 1, j) - node_height(i + 1, j), 2.0 * STEP,
					node_height(i, j - 1) - node_height(i, j + 1)).normalized()
				var key := Vector2i(i, j)
				var coast: float = _coast_gap.get(key, INF)
				if _sea.get(key, false):
					sea = 0.8 if coast < SURF_WIDTH else 1.0
				elif coast < BEACH_WIDTH and y < 4.0:
					beach = 1.0
			vertices.append(Vector3(i * spacing, y, j * spacing))
			normals.append(normal)
			uvs.append(Vector2(sea, y))
			beaches.append(Vector2(beach, 0.0))
	var row := side + 1
	for j in side:
		for i in side:
			var a := j * row + i
			# Same diagonal as height(); clockwise seen from above.
			indices.append_array(PackedInt32Array([a, a + 1, a + row,
				a + 1, a + row + 1, a + row]))
	var faces := PackedVector3Array()
	for index in indices:
		faces.append(vertices[index])
	# Walls hanging below the edges hide any gap next to the distant terrain.
	var edges: Array = [] if flat else [[0, 1], [side * row, 1], [0, row], [side, row]]
	for edge in edges:
		var first := vertices.size()
		for k in row:
			var top: int = edge[0] + k * edge[1]
			vertices.append(vertices[top] - Vector3(0.0, SKIRT, 0.0))
			normals.append(normals[top])
			uvs.append(uvs[top])
			beaches.append(beaches[top])
		for k in side:
			var a: int = edge[0] + k * edge[1]
			var b: int = a + edge[1]
			indices.append_array(PackedInt32Array([a, b, first + k, b, first + k + 1, first + k]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = beaches
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"arrays": arrays, "faces": faces}
