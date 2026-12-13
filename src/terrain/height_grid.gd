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
## Roads are laid on the hills averaged along their own length (following the bends), so that
## a crest or a dip in the elevation data becomes a gentle curve instead of a sharp ridge across
## the lanes. Heights are taken every SMOOTH_STEP metres up to SMOOTH_REACH either side, weighted
## by a bell curve of width SMOOTH_SIGMA. Past the end of a road the slope is carried on
## (the profile is mirrored), so a side road still meets the main road at the right height.
const SMOOTH_STEP := 5.0
const SMOOTH_REACH := 90.0
const SMOOTH_SIGMA := 40.0
## No road is steeper than this (rise over run); the hill is cut or filled beside it. The
## elevation data is rougher than real roads, and nothing in Christchurch climbs like a wall.
const MAX_GRADE := 0.16
## A roundabout is level. Roads reaching one ease to its height over this distance.
const RING_BLEND := 45.0
const RING_MAX_RADIUS := 60.0
## Roads that meet agree on one height at the meeting point (the average of what each would
## have), and the agreement fades out along each road over this distance.
const JUNCTION_BLEND := 70.0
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
var _road_buckets: Dictionary = {}  # Vector2i -> [[a, b, half width, way, segment], ...]
var _lines: Array = []  # [{points, lengths (metres from the start), ring (index or -1), fix}, ...]
var _rings: Array = []  # [{centre, radius, level}, ...] one per roundabout
var _pins: Dictionary = {}  # Vector2i (tenths of a metre) -> height, see pin()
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


## Roads that reach this point (a tunnel mouth) are brought to this height there, whatever the
## ground is like. Call before add_roads.
func pin(point: Vector2, height: float) -> void:
	_pins[Vector2i(roundi(point.x * 10.0), roundi(point.y * 10.0))] = height


func add_roads(ways: Array) -> void:
	if flat:
		return
	var first_new := _lines.size()
	for way in ways:
		var half: float = float(way["width"]) * 0.5
		var reach := Vector2.ONE * (half + FLAT + BLEND)
		var points: PackedVector2Array = way["points"]
		var lengths := PackedFloat32Array([0.0])
		for i in range(1, points.size()):
			lengths.append(lengths[i - 1] + points[i - 1].distance_to(points[i]))
		var ring := _ring_of(way.get("tags", {}), points)
		var line := {"points": points, "lengths": lengths, "ring": ring}
		line["profile"] = _make_profile(line) if ring < 0 else PackedFloat32Array()
		_lines.append(line)
		var line_number := _lines.size() - 1
		for i in range(1, points.size()):
			var low := (points[i - 1].min(points[i]) - reach) / BUCKET
			var high := (points[i - 1].max(points[i]) + reach) / BUCKET
			# Only the part of the map near this cell matters.
			for x in range(maxi(floori(low.x), -12), mini(floori(high.x), 32) + 1):
				for y in range(maxi(floori(low.y), -12), mini(floori(high.y), 32) + 1):
					var key := Vector2i(x, y)
					if not _road_buckets.has(key):
						_road_buckets[key] = []
					_road_buckets[key].append([points[i - 1], points[i], half, line_number, i - 1])
	_join_roads(first_new)


## Index into _rings if this road is a roundabout (tagged, or a small closed loop), else -1.
## Its level is the average ground height round the ring.
func _ring_of(tags: Dictionary, points: PackedVector2Array) -> int:
	if points.size() < 4:
		return -1
	var tagged := str(tags.get("junction", "")) in ["roundabout", "circular"]
	var closed := points[0].distance_to(points[points.size() - 1]) < 0.5
	if not tagged and not closed:
		return -1
	var centre := Vector2.ZERO
	for point in points:
		centre += point / float(points.size())
	var radius := 0.0
	for point in points:
		radius = maxf(radius, point.distance_to(centre))
	if radius > RING_MAX_RADIUS or radius < 2.0:
		return -1
	for i in _rings.size():
		if _rings[i]["centre"].distance_to(centre) < 3.0:
			return i
	var total := 0.0
	var count := 0
	for point in points:
		var raw := _raw(point)
		if not is_nan(raw):
			total += raw
			count += 1
	if count == 0:
		return -1
	_rings.append({"centre": centre, "radius": radius, "level": maxf(total / count, 0.0)})
	return _rings.size() - 1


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
	# Every road within reach pulls the ground towards its own height, the closer the harder, so
	# the ground between two roads on a hillside slopes smoothly from one to the other instead of
	# dropping like a cliff at the halfway line (where a road crossing it would become a wall).
	var near_roads: Dictionary = {}  # road number -> [gap, closest point, segment]
	for road in _road_buckets.get(Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, road[0], road[1])
		var gap: float = point.distance_to(closest) - road[2]
		if gap >= FLAT + BLEND:
			continue
		var number := int(road[3])
		if not near_roads.has(number) or gap < float(near_roads[number][0]):
			near_roads[number] = [gap, closest, road]
	var total := 0.0
	var weights := 0.0
	for number in near_roads:
		var entry: Array = near_roads[number]
		var level := _smoothed(entry[1], entry[2])
		if is_nan(level):
			continue
		var gap: float = entry[0]
		var weight := 1.0 / pow(maxf(gap, 0.5), 2.0)
		total += maxf(level, 0.0) * weight
		weights += weight
		best = minf(best, gap)
	if weights > 0.0:
		result = lerpf(total / weights, result, smoothstep(FLAT, FLAT + BLEND, best))
	_nodes[key] = result
	return result


## Gives roads that share a corner one height there. Each road's own smoothed height at the
## corner is worked out, the roundabout's level wins if there is one, otherwise the average,
## and each road keeps the difference as a correction that fades along it.
func _join_roads(first: int) -> void:
	var corners: Dictionary = {}  # Vector2i -> [[line, distance along it], ...]
	for number in range(first, _lines.size()):
		var points: PackedVector2Array = _lines[number]["points"]
		var lengths: PackedFloat32Array = _lines[number]["lengths"]
		_lines[number]["fix"] = []
		for i in points.size():
			var key := Vector2i(roundi(points[i].x * 10.0), roundi(points[i].y * 10.0))
			if not corners.has(key):
				corners[key] = []
			var known: Array = corners[key]
			var again := false
			for entry in known:
				if int(entry[0]) == number:
					again = true
			if not again:
				known.append([number, lengths[i]])
	for key in corners:
		var meeting: Array = corners[key]
		var pinned: float = float(_pins.get(key, NAN))
		if meeting.size() < 2 and is_nan(pinned):
			continue
		var own: Array = []
		var total := 0.0
		var count := 0
		var ring_level := NAN
		for entry in meeting:
			var line: Dictionary = _lines[int(entry[0])]
			var level := _base_level(line, float(entry[1]))
			own.append(level)
			if int(line["ring"]) >= 0:
				ring_level = float(_rings[int(line["ring"])]["level"])
			if not is_nan(level):
				total += level
				count += 1
		if count == 0:
			continue
		var agreed := ring_level if not is_nan(ring_level) else total / count
		if not is_nan(pinned):
			agreed = pinned
		for k in meeting.size():
			if is_nan(own[k]):
				continue
			var line: Dictionary = _lines[int(meeting[k][0])]
			if int(line["ring"]) < 0:
				line["fix"].append([float(meeting[k][1]), agreed - float(own[k])])


## A road's height at "distance" metres along it, before roundabout and junction corrections,
## or NAN if there is no elevation data (see _make_profile).
func _base_level(line: Dictionary, distance: float) -> float:
	if int(line["ring"]) >= 0:
		return float(_rings[int(line["ring"])]["level"])
	var profile: PackedFloat32Array = line["profile"]
	if profile.size() < 2:
		return NAN
	var lengths: PackedFloat32Array = line["lengths"]
	var spot := clampf(distance / maxf(lengths[lengths.size() - 1], 0.001), 0.0, 1.0) \
		* float(profile.size() - 1)
	var i := mini(floori(spot), profile.size() - 2)
	return lerpf(profile[i], profile[i + 1], spot - float(i))


## The height of a road at even steps along it: the elevation under it averaged along its own
## length (bell curve, SMOOTH_REACH either side, mirrored past the ends so a steady slope stays
## steady), then limited to MAX_GRADE. Empty if the elevation is missing anywhere along it.
func _make_profile(line: Dictionary) -> PackedFloat32Array:
	var points: PackedVector2Array = line["points"]
	var lengths: PackedFloat32Array = line["lengths"]
	var total := lengths[lengths.size() - 1]
	var count := maxi(ceili(total / SMOOTH_STEP), 1) + 1
	var step := total / float(count - 1)
	var raw := PackedFloat32Array()
	raw.resize(count)
	var segment := 1
	for i in count:
		var distance := step * float(i)
		while segment < points.size() - 1 and lengths[segment] < distance:
			segment += 1
		var span := maxf(lengths[segment] - lengths[segment - 1], 0.0001)
		var at := points[segment - 1].lerp(points[segment],
			clampf((distance - lengths[segment - 1]) / span, 0.0, 1.0))
		var value := _raw(at)
		if is_nan(value):
			return PackedFloat32Array()
		raw[i] = maxf(value, 0.0)
	var reach := maxi(roundi(SMOOTH_REACH / maxf(step, 0.1)), 1)
	var weights := PackedFloat32Array()
	for k in range(0, reach + 1):
		var d := float(k) * step
		weights.append(exp(-d * d / (2.0 * SMOOTH_SIGMA * SMOOTH_SIGMA)))
	var level := PackedFloat32Array()
	level.resize(count)
	for i in count:
		var sum := raw[i] * weights[0]
		var share := weights[0]
		for k in range(1, reach + 1):
			for direction in [-1, 1]:
				var j: int = i + direction * k
				var value: float
				if j < 0:
					value = 2.0 * raw[0] - raw[mini(-j, count - 1)]
				elif j > count - 1:
					value = 2.0 * raw[count - 1] - raw[maxi(2 * (count - 1) - j, 0)]
				else:
					value = raw[j]
				sum += value * weights[k]
				share += weights[k]
		level[i] = maxf(sum / share, 0.0)
	# Limit the slope: follow the profile from each end in turn, never climbing faster than
	# allowed, and take the average. (Each run is limited, so the average is too.)
	var allowed := MAX_GRADE * step
	var forward := level.duplicate()
	for i in range(1, count):
		forward[i] = clampf(level[i], forward[i - 1] - allowed, forward[i - 1] + allowed)
	var backward := level.duplicate()
	for i in range(count - 2, -1, -1):
		backward[i] = clampf(level[i], backward[i + 1] - allowed, backward[i + 1] + allowed)
	for i in count:
		level[i] = (forward[i] + backward[i]) * 0.5
	return level


## Height of the road under "point", which lies on segment road[4] of road number road[3].
## NAN if there is no elevation data.
func _smoothed(point: Vector2, road: Array) -> float:
	if is_nan(_raw(point)):
		return NAN
	var line: Dictionary = _lines[int(road[3])]
	var lengths: PackedFloat32Array = line["lengths"]
	var here := lengths[int(road[4])] + (road[0] as Vector2).distance_to(point)
	var level := _base_level(line, here)
	if is_nan(level):
		return NAN
	for fix in line.get("fix", []):
		level += float(fix[1]) * (1.0 - smoothstep(0.0, JUNCTION_BLEND, absf(here - float(fix[0]))))
	# Roads that reach a roundabout ease to its level.
	for ring in _rings:
		var gap: float = point.distance_to(ring["centre"]) - float(ring["radius"])
		if gap < RING_BLEND:
			var share := 1.0 - smoothstep(0.0, RING_BLEND, maxf(gap, 0.0))
			level = lerpf(level, float(ring["level"]), share)
	return level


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
