extends RefCounted
## Decides where the street signs of one map cell stand. It runs on a worker
## thread, so nothing here may touch the scene tree. Positions are Vector2(x, z)
## in metres from the cell's corner, the same as road_graph.gd. New Zealand drives
## on the left, so a roadside sign stands on the left of the traffic that reads it.
##
## Signs shown:
## - Stop and Give Way where OpenStreetMap maps them (highway=stop / give_way).
## - Pedestrian crossing warnings at mapped zebra and marked crossings.
## - A speed limit sign where a road with a mapped "maxspeed" starts, if the road
##   it continues from has a different (or no) limit.
## - Street name blades on a corner pole at junctions of differently named streets.
## Nothing is guessed: a junction without a mapped stop or give way node has no sign.

const Rules = preload("res://src/signs/sign_rules.gd")
const RoadRules = preload("res://src/roads/road_rules.gd")

## Gap between the road edge and a sign pole, metres.
const SIDE_GAP := 0.9
## A stop or give way sign stands this far before the road it gives way to.
const STOP_LINE_GAP := 1.2
## A crossing warning stands this far before the crossing.
const CROSSING_BACK := 3.5
## A speed sign stands this far beyond the junction where its road starts.
const SPEED_AFTER_JUNCTION := 6.0
## Heights of the middle of the street name blades, one under the other.
const BLADE_HEIGHTS := [2.95, 2.70]
## Corners narrower or wider than this (radians: 55 and 170 degrees) get no name pole.
const MIN_CORNER := 0.96
const MAX_CORNER := 2.97
const MAX_CORNER_REACH := 25.0
const POLE_HEIGHT := 2.4
const POLE_HALF := 0.05

## Each: { "kind": String, "pos": Vector3, "yaw": float, "text": String,
##   "length": float }. "kind" names a model in assets/signs/nz_signs.glb without
## its "sign_" start: stop, give_way, pedestrian, speed_50, blade, blade_pole.
## "pos" is on the ground, except blades, whose middle is in the air.
var items: Array[Dictionary] = []
## Collision triangles for the poles.
var solid := PackedVector3Array()

var _ways: Array = []
var _index: Dictionary = {}  # node id -> Array of [way number, position in the way]
var _seen: Dictionary = {}


## "data" is MapData, "graph" the cell's road graph, "terrain" a HeightGrid and
## "inside" the cell's own square: signs outside it belong to a neighbouring cell.
func plan(data, graph, terrain, inside: Rect2) -> void:
	items.clear()
	solid = PackedVector3Array()
	_seen.clear()
	_ways = graph.ways
	_index.clear()
	for w in _ways.size():
		var way: Dictionary = _ways[w]
		if _is_structure(way):
			continue
		var ids: PackedInt64Array = way["ids"]
		for i in ids.size():
			var id: int = ids[i]
			if not _index.has(id):
				_index[id] = []
			_index[id].append([w, i])
	for node in data.signs:
		_mapped_sign(node, graph, terrain, inside)
	for w in _ways.size():
		_speed_signs(w, graph, terrain, inside)
	for id in graph.nodes:
		_street_names(int(id), graph, terrain, inside)


# ----------------------------------------------------------- stop, give way, crossings
func _mapped_sign(node: Dictionary, graph, terrain, inside: Rect2) -> void:
	var kind := str(node["kind"])
	var tags: Dictionary = node["tags"]
	if kind == "traffic_signals":
		return
	if kind == "crossing" and not Rules.crossing_has_sign(tags):
		return
	var id: int = node["id"]
	if not _index.has(id) or not graph.nodes.has(id):
		return
	var degree: int = graph.degree(id)
	var junction := degree >= 3
	var middle: Vector2 = graph.nodes[id]["pos"]
	var model := "pedestrian" if kind == "crossing" else kind
	for entry in _index[id]:
		var way: Dictionary = _ways[entry[0]]
		var at: int = entry[1]
		var half := float(way["width"]) * 0.5
		for approach in _approaches(way, at, kind, tags, junction):
			var travel: Vector2 = approach["dir"]
			var back := CROSSING_BACK
			if kind != "crossing":
				back = (float(graph.max_half_width(id)) + STOP_LINE_GAP) if junction else 0.0
			var left := Vector2(travel.y, -travel.x)
			var place := middle - travel * back + left * (half + SIDE_GAP)
			_add_pole_sign(model, place, travel, terrain, inside)


## The directions in which traffic approaches the node along this way.
## [{ "dir": Vector2 (the way the traffic is going), "ends": bool }]
func _approaches(way: Dictionary, at: int, kind: String, tags: Dictionary,
		junction: bool) -> Array:
	var points: PackedVector2Array = way["points"]
	var count := points.size()
	var way_tags: Dictionary = way["tags"]
	var one_way := RoadRules.is_one_way(str(way["kind"]), way_tags)
	var reversed := str(way_tags.get("oneway", "")) == "-1"
	var forward_ok := not one_way or not reversed
	var backward_ok := not one_way or reversed
	var wanted := "" if kind == "crossing" else Rules.direction_of(kind, tags)
	var found: Array = []
	if at > 0 and forward_ok and wanted != "backward":
		found.append({"dir": _unit(points[at] - points[at - 1]), "ends": at == count - 1})
	if at < count - 1 and backward_ok and wanted != "forward":
		found.append({"dir": _unit(points[at] - points[at + 1]), "ends": at == 0})
	var kept: Array = []
	for approach in found:
		var direction: Vector2 = approach["dir"]
		if direction == Vector2.ZERO:
			continue
		# At a junction only a road that ends there gives way. The road that
		# carries on through it keeps its priority.
		if junction and kind != "crossing" and not bool(approach["ends"]):
			continue
		kept.append(approach)
	return kept


# ----------------------------------------------------------------------- speed limits
func _speed_signs(w: int, graph, terrain, inside: Rect2) -> void:
	var way: Dictionary = _ways[w]
	var tags: Dictionary = way["tags"]
	var speed := Rules.speed_of(tags)
	if speed == 0 or _is_structure(way):
		return
	var points: PackedVector2Array = way["points"]
	var count := points.size()
	if count < 2 or _length(points) < 25.0:
		return
	var one_way := RoadRules.is_one_way(str(way["kind"]), tags)
	var reversed := str(tags.get("oneway", "")) == "-1"
	if not one_way or not reversed:
		_speed_entry(w, speed, 0, 1, graph, terrain, inside)
	if not one_way or reversed:
		_speed_entry(w, speed, count - 1, count - 2, graph, terrain, inside)


## A sign for traffic entering way "w" at its point "start", heading to "following".
func _speed_entry(w: int, speed: int, start: int, following: int, graph, terrain,
		inside: Rect2) -> void:
	var way: Dictionary = _ways[w]
	var points: PackedVector2Array = way["points"]
	var ids: PackedInt64Array = way["ids"]
	var id: int = ids[start]
	# A dead end has nobody coming in.
	if int(graph.degree(id)) < 2:
		return
	# The limit carries on from another road with the same limit: nothing changes.
	for entry in _index.get(id, []):
		if int(entry[0]) != w and Rules.speed_of(_ways[entry[0]]["tags"]) == speed:
			return
	var travel := _unit(points[following] - points[start])
	var run := points[start].distance_to(points[following])
	if travel == Vector2.ZERO:
		return
	var along := minf(float(graph.max_half_width(id)) + SPEED_AFTER_JUNCTION, run * 0.6)
	var half := float(way["width"]) * 0.5
	var left := Vector2(travel.y, -travel.x)
	_add_pole_sign("speed_%d" % speed, points[start] + travel * along + left * (half + SIDE_GAP),
		travel, terrain, inside)


# ------------------------------------------------------------------------ street names
## One pole on a corner of a junction, with a blade for each of two streets.
func _street_names(id: int, graph, terrain, inside: Rect2) -> void:
	if int(graph.degree(id)) < 3 or not _index.has(id):
		return
	var here: Vector2 = graph.nodes[id]["pos"]
	var arms: Array = []
	for entry in _index[id]:
		var way: Dictionary = _ways[entry[0]]
		var label := str(way["name"])
		if label == "":
			continue
		var points: PackedVector2Array = way["points"]
		var at: int = entry[1]
		var half := float(way["width"]) * 0.5
		var neighbours: Array = []
		if at > 0:
			neighbours.append(points[at - 1])
		if at < points.size() - 1:
			neighbours.append(points[at + 1])
		for other in neighbours:
			var direction := _unit(other - here)
			if direction != Vector2.ZERO:
				arms.append({"dir": direction, "name": label, "half": half,
					"angle": atan2(direction.y, direction.x)})
	if arms.size() < 2:
		return
	arms.sort_custom(func(p, q): return float(p["angle"]) < float(q["angle"]))
	var best := -1
	var best_score := INF
	for k in arms.size():
		var first: Dictionary = arms[k]
		var second: Dictionary = arms[(k + 1) % arms.size()]
		if str(first["name"]) == str(second["name"]):
			continue
		var gap := float(second["angle"]) - float(first["angle"])
		if k == arms.size() - 1:
			gap += TAU
		if gap < MIN_CORNER or gap > MAX_CORNER:
			continue
		var score := absf(gap - PI * 0.5)
		if score < best_score:
			best_score = score
			best = k
	if best < 0:
		return
	var a: Dictionary = arms[best]
	var b: Dictionary = arms[(best + 1) % arms.size()]
	var da: Vector2 = a["dir"]
	var db: Vector2 = b["dir"]
	# Where the road edges, each pushed out by the gap, cross. Arm "a" turns
	# anticlockwise into arm "b", so the corner is on the left of "a"'s direction
	# (turned a quarter turn) and the right of "b"'s.
	var edge_a := here + Vector2(-da.y, da.x) * (float(a["half"]) + SIDE_GAP)
	var edge_b := here + Vector2(db.y, -db.x) * (float(b["half"]) + SIDE_GAP)
	var hit = Geometry2D.line_intersects_line(edge_a, da, edge_b, db)
	if hit == null:
		return
	var corner: Vector2 = hit
	if corner.distance_to(here) > MAX_CORNER_REACH or not inside.has_point(corner):
		return
	var key := "names %d %d" % [roundi(corner.x * 2.0), roundi(corner.y * 2.0)]
	if _seen.has(key):
		return
	_seen[key] = true
	var ground: float = terrain.road_height(corner)
	var base := Vector3(corner.x, ground, corner.y)
	items.append({"kind": "blade_pole", "pos": base, "yaw": 0.0, "text": "", "length": 1.0})
	_add_pole_collision(base, 3.2)
	var shown := [a, b]
	for k in 2:
		var arm: Dictionary = shown[k]
		var direction: Vector2 = arm["dir"]
		var text := str(arm["name"])
		items.append({"kind": "blade",
			"pos": Vector3(corner.x, ground + float(BLADE_HEIGHTS[k]), corner.y),
			# The blade lies along its street; the model's length runs along x.
			"yaw": atan2(-direction.y, direction.x), "text": text,
			"length": Rules.blade_length(text)})


# ---------------------------------------------------------------------------- helpers
func _add_pole_sign(model: String, at: Vector2, travel: Vector2, terrain,
		inside: Rect2) -> void:
	if not inside.has_point(at):
		return
	var key := "%s %d %d" % [model, roundi(at.x * 2.0), roundi(at.y * 2.0)]
	if _seen.has(key):
		return
	_seen[key] = true
	var facing := -travel  # The face looks back at the traffic coming towards it.
	var base := Vector3(at.x, terrain.road_height(at), at.y)
	items.append({"kind": model, "pos": base, "yaw": atan2(facing.x, facing.y),
		"text": "", "length": 1.0})
	_add_pole_collision(base, POLE_HEIGHT)


func _add_pole_collision(base: Vector3, height: float) -> void:
	var low := Vector3(base.x - POLE_HALF, base.y, base.z - POLE_HALF)
	var high := Vector3(base.x + POLE_HALF, base.y + height, base.z + POLE_HALF)
	var c: Array = [
		Vector3(low.x, low.y, low.z), Vector3(high.x, low.y, low.z),
		Vector3(high.x, low.y, high.z), Vector3(low.x, low.y, high.z),
		Vector3(low.x, high.y, low.z), Vector3(high.x, high.y, low.z),
		Vector3(high.x, high.y, high.z), Vector3(low.x, high.y, high.z)]
	for face in [[0, 1, 2, 3], [4, 7, 6, 5], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3],
			[3, 7, 4, 0]]:
		for corner in [face[0], face[1], face[2], face[0], face[2], face[3]]:
			solid.append(c[corner])


static func _is_structure(way: Dictionary) -> bool:
	var tags: Dictionary = way["tags"]
	return str(tags.get("bridge", "no")) != "no" or str(tags.get("tunnel", "no")) != "no"


static func _unit(v: Vector2) -> Vector2:
	if v.length_squared() < 0.0001:
		return Vector2.ZERO
	return v.normalized()


static func _length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total
