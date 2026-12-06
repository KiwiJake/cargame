extends RefCounted
## Raised medians, zebra crossing beacons and town distance signs for one map cell.
## Safe to call from a worker thread. Positions are metres from the cell's corner.
##
## What comes from the map: marked crossings, crossings with islands, roundabouts,
## road kinds and widths, shops. What is INVENTED, because the map does not hold it:
## medians at junctions of wide or entry streets, a zebra where shops cluster, and
## where each distance sign stands. Distances are straight-line, not road distance.

const SignRules = preload("res://src/signs/sign_rules.gd")

## [name, latitude, longitude]. Approximate town centres.
const TOWNS := [
	["Christchurch", -43.5309, 172.6365], ["Rangiora", -43.3040, 172.5953],
	["Kaiapoi", -43.3800, 172.6570], ["Woodend", -43.3230, 172.6650],
	["Pegasus", -43.3080, 172.6940], ["Oxford", -43.2950, 172.1930],
	["Amberley", -43.1560, 172.7300], ["Rolleston", -43.5900, 172.3820],
	["Lincoln", -43.6440, 172.4850], ["Darfield", -43.4850, 172.1130],
	["Lyttelton", -43.6030, 172.7220], ["Akaroa", -43.8040, 172.9680],
	["Ashburton", -43.9050, 171.7450], ["Timaru", -44.3970, 171.2550],
	["Kaikoura", -42.4000, 173.6800], ["Hanmer Springs", -42.5230, 172.8280],
	["Greymouth", -42.4500, 171.2100], ["Tekapo", -44.0046, 170.4770],
	["Queenstown", -45.0312, 168.6626], ["Oamaru", -45.0970, 170.9700],
	["Dunedin", -45.8742, 170.5036], ["Invercargill", -46.4132, 168.3538],
	["Blenheim", -41.5130, 173.9610], ["Nelson", -41.2706, 173.2840],
	["Picton", -41.2930, 174.0050], ["Wellington", -41.2865, 174.7762],
	["Palmerston North", -40.3520, 175.6080], ["Napier", -39.4928, 176.9120],
	["Taupo", -38.6860, 176.0700], ["Rotorua", -38.1368, 176.2497],
	["Tauranga", -37.6870, 176.1650], ["Hamilton", -37.7870, 175.2793],
	["Auckland", -36.8485, 174.7633], ["Whangarei", -35.7250, 174.3240],
]
const MAIN := ["motorway", "trunk", "primary", "secondary", "tertiary"]
const SIGN_SPACING := 600.0
const ZEBRA_SPACING := 150.0

const KERB := Color(0.68, 0.67, 0.64)
const PAVING := Color(0.45, 0.43, 0.40)
const GREEN := Color(0.01, 0.36, 0.22)
const WHITE := Color(0.93, 0.93, 0.91)
const BLUE := Color(0.05, 0.24, 0.66)
const ORANGE := Color(1.0, 0.55, 0.05)
const POST := Color(0.55, 0.57, 0.58)

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
## Island surfaces (driven over) and poles (crashed into).
var road := PackedVector3Array()
var solid := PackedVector3Array()
## Zebra stripes, at road height before draping.
var paint := PackedVector3Array()
var labels: Array = []
var islands := 0
var crossings := 0
var signs := 0
var _terrain
var _inside := Rect2()
var _geo: Callable
var _islands_at: Array = []
var _crossings_at: Array = []
var _signs_at: Array = []  # [position, travel]


func result() -> Dictionary:
	if vertices.is_empty():
		return {}
	return {"vertices": vertices, "normals": normals, "colors": colors, "road": road,
		"solid": solid, "labels": labels}


## "geo" turns a cell position into [latitude, longitude].
func plan(data, graph, local, terrain, inside: Rect2, geo: Callable) -> void:
	_terrain = terrain
	_inside = inside
	_geo = geo
	_mapped_crossings(data, graph)
	_shop_crossings(data, graph, local)
	_medians(graph)
	_distance_signs(graph)


# ------------------------------------------------------------------------- crossings
func _mapped_crossings(data, graph) -> void:
	for node in data.signs:
		var tags: Dictionary = node["tags"]
		var id: int = node["id"]
		if str(node["kind"]) != "crossing" or not graph.nodes.has(id) or graph.degree(id) != 2:
			continue
		var marked: bool = SignRules.crossing_has_sign(tags)
		var island := str(tags.get("crossing:island", "")) == "yes"
		if not marked and not island:
			continue
		var centre: Vector2 = graph.nodes[id]["pos"]
		var arm: Dictionary = graph.nodes[id]["arms"][0]
		var along: Vector2 = arm["dir"]
		var half: float = arm["half"]
		if not _inside.has_point(centre):
			continue
		if marked:
			_beacons(centre, along, half)
			_crossings_at.append(centre)
			crossings += 1
		if island and half >= 4.0:
			# An island each side of the walkway.
			_island(centre + along * 2.0, centre + along * 6.5, 0.7)
			_island(centre - along * 2.0, centre - along * 6.5, 0.7)


## A zebra on a street where shops cluster, if the map has none nearby.
func _shop_crossings(data, graph, local) -> void:
	var shops: Array[Vector2] = []
	for shop in data.shops:
		var world: Vector3 = local.to_world(shop["lat"], shop["lon"])
		shops.append(Vector2(world.x, world.z))
	if shops.size() < 4:
		return
	for way in graph.ways:
		if not str(way["kind"]) in ["residential", "unclassified", "tertiary", "secondary", "primary"]:
			continue
		var points: PackedVector2Array = way["points"]
		var half: float = float(way["width"]) * 0.5
		for i in range(1, points.size()):
			var length := points[i - 1].distance_to(points[i])
			if length < 12.0:
				continue
			var along := (points[i] - points[i - 1]) / length
			var at := 6.0
			while at < length - 6.0:
				var spot := points[i - 1] + along * at
				at += 10.0
				if not _inside.has_point(spot) or _near(spot, _crossings_at, ZEBRA_SPACING):
					continue
				var close := 0
				for shop in shops:
					if shop.distance_squared_to(spot) < 1600.0:
						close += 1
				# The junction test is the slow one, so it comes last.
				if close < 4 or _near_junction(spot, graph, 18.0):
					continue
				_zebra(spot, along, half)
				_beacons(spot, along, half)
				_crossings_at.append(spot)
				crossings += 1


## White bars along the road, one every metre.
func _zebra(centre: Vector2, along: Vector2, half: float) -> void:
	var across := along.orthogonal()
	var step := -(half - 0.4)
	while step + 0.5 <= half - 0.399:
		var a := centre + across * step - along * 1.5
		var b := centre + across * (step + 0.5) - along * 1.5
		var c := centre + across * (step + 0.5) + along * 1.5
		var d := centre + across * step + along * 1.5
		var corners := [a, b, c, d]
		var order := [0, 1, 2, 0, 2, 3]
		if (b - a).cross(c - a) < 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for index in order:
			var corner: Vector2 = corners[index]
			paint.append(Vector3(corner.x, 0.035, corner.y))
		step += 1.0


## A striped pole with an orange disc on each side of a crossing.
func _beacons(centre: Vector2, along: Vector2, half: float) -> void:
	var across := along.orthogonal()
	for side: float in [-1.0, 1.0]:
		var at: Vector2 = centre + across * side * (half + 0.6)
		var y: float = _terrain.road_height(at)
		for k in 8:
			_box(Vector3(at.x, y + 0.15 + k * 0.3, at.y), Vector3(0.09, 0.3, 0.09),
				WHITE if k % 2 == 0 else Color(0.08, 0.08, 0.09), along)
		_disc(Vector3(at.x, y + 2.6, at.y), along, 0.24, ORANGE)
		_post_collision(Vector3(at.x, y, at.y), 2.6)


# --------------------------------------------------------------------------- medians
func _medians(graph) -> void:
	for way in graph.ways:
		var tags: Dictionary = way["tags"]
		var kind := str(way["kind"])
		var width: float = way["width"]
		if str(tags.get("oneway", "no")) in ["yes", "-1"] \
				or str(tags.get("junction", "")) in ["roundabout", "circular"] or width < 9.0:
			continue
		var points: PackedVector2Array = way["points"]
		var ids: PackedInt64Array = way["ids"]
		# A road often runs on through a junction, so look at every node on it.
		for i in ids.size():
			var id: int = ids[i]
			if int(graph.degree(id)) < 3:
				continue
			var roundabout_arm := _on_roundabout(graph, id)
			var wide_road := width >= 11.0 and kind in MAIN
			# The way into a side street off a through road.
			var entrance := kind == "residential" and _on_main_road(graph, id)
			if not (roundabout_arm or wide_road or entrance):
				continue
			var start: float = float(graph.max_half_width(id)) + (2.0 if roundabout_arm else 4.0)
			var finish := start + (10.0 if wide_road else 7.0)
			for step: int in [-1, 1]:
				var room := _clear_run(graph, points, ids, i, step)
				var end_at := minf(finish, room - 3.0)
				if end_at - start < 4.0:
					continue
				var from := _walk(points, i, step, start)
				var to := _walk(points, i, step, end_at)
				if from.distance_to(to) < 3.5 or _near((from + to) * 0.5, _crossings_at, 10.0):
					continue
				_island(from, to, 0.65)


## Metres of road from point "i" in direction "step" before the next junction or its end.
static func _clear_run(graph, points: PackedVector2Array, ids: PackedInt64Array, i: int,
		step: int) -> float:
	var total := 0.0
	var k := i
	while k + step >= 0 and k + step < points.size():
		total += points[k].distance_to(points[k + step])
		k += step
		if int(graph.degree(ids[k])) >= 3 or total > 100.0:
			break
	return total


## The point "distance" metres along the road from point "i" in direction "step".
static func _walk(points: PackedVector2Array, i: int, step: int, distance: float) -> Vector2:
	var k := i
	var left_to_go := distance
	while k + step >= 0 and k + step < points.size():
		var length := points[k].distance_to(points[k + step])
		if length >= left_to_go:
			return points[k].move_toward(points[k + step], left_to_go)
		left_to_go -= length
		k += step
	return points[k]


func _on_roundabout(graph, id: int) -> bool:
	for way in graph.ways:
		if str(way["tags"].get("junction", "")) in ["roundabout", "circular"] \
				and (way["ids"] as PackedInt64Array).has(id):
			return true
	return false


func _on_main_road(graph, id: int) -> bool:
	for way in graph.ways:
		if str(way["kind"]) in MAIN and (way["ids"] as PackedInt64Array).has(id):
			return true
	return false


## A kerbed strip in the middle of the road with shrubs and a "keep left" sign at
## each end.
func _island(from: Vector2, to: Vector2, half: float) -> void:
	var middle := (from + to) * 0.5
	if not _inside.has_point(middle) or _near(middle, _islands_at, 5.0):
		return
	_islands_at.append(middle)
	islands += 1
	var along := (to - from).normalized()
	var across := along.orthogonal()
	var pieces := maxi(1, ceili(from.distance_to(to) / 2.0))
	for k in pieces:
		var a := from.lerp(to, float(k) / pieces)
		var b := from.lerp(to, float(k + 1) / pieces)
		var ya: float = float(_terrain.road_height(a)) + 0.02
		var yb: float = float(_terrain.road_height(b)) + 0.02
		var inner := half - 0.2
		var rows: Array = []
		for pair in [[a, ya], [b, yb]]:
			var p: Vector2 = pair[0]
			var y: float = pair[1]
			var row: Array = []
			for item in [[-half, 0.0], [-inner, 0.12], [inner, 0.12], [half, 0.0]]:
				var flat: Vector2 = p + across * float(item[0])
				row.append(Vector3(flat.x, y + float(item[1]), flat.y))
			rows.append(row)
		for s in 3:
			var colour := PAVING if s == 1 else KERB
			_face(rows[0][s], rows[0][s + 1], rows[1][s + 1], rows[1][s], Vector3.UP, colour, true)
	for end in [[from, -along], [to, along]]:
		var p: Vector2 = end[0]
		var y: float = float(_terrain.road_height(p)) + 0.02
		var outward: Vector2 = end[1]
		var l := p + outward.orthogonal() * half
		var r := p - outward.orthogonal() * half
		_face(Vector3(l.x, y, l.y), Vector3(r.x, y, r.y), Vector3(r.x, y + 0.12, r.y),
			Vector3(l.x, y + 0.12, l.y), Vector3(outward.x, 0.0, outward.y), KERB, true)
		_keep_left(p - outward * 0.5, outward)
	var count := maxi(0, floori((from.distance_to(to) - 2.4) / 1.3))
	for k in count:
		var at := from + along * (1.4 + k * 1.3)
		var y: float = float(_terrain.road_height(at)) + 0.28
		_box(Vector3(at.x, y, at.y), Vector3(0.45, 0.28, 0.45),
			Color(0.20, 0.36, 0.13).lightened(0.07 * (k % 3)), Vector2.from_angle(k * 1.1))


## Blue disc with a white arrow pointing down to the left, facing "toward".
func _keep_left(at: Vector2, toward: Vector2) -> void:
	var y: float = _terrain.road_height(at)
	_box(Vector3(at.x, y + 0.55, at.y), Vector3(0.06, 0.9, 0.06), POST, toward)
	var centre := Vector3(at.x, y + 1.2, at.y)
	_disc(centre, toward, 0.26, BLUE)
	var front := Vector3(toward.x, 0.0, toward.y) * 0.04
	# To the left as seen by a driver looking at the sign.
	var left := Vector3(-toward.y, 0.0, toward.x)
	var up := Vector3.UP
	var tip := centre + front + left * 0.14 - up * 0.14
	_face(tip, tip + up * 0.17, tip - left * 0.17, tip - left * 0.17, front.normalized(), WHITE)
	var a := centre + front + left * 0.06 - up * 0.01
	var b := centre + front + left * 0.01 - up * 0.06
	var c := centre + front - left * 0.14 + up * 0.09
	var d := centre + front - left * 0.09 + up * 0.14
	_face(a, d, c, b, front.normalized(), WHITE)


# -------------------------------------------------------------------- distance signs
## Green boards on main roads, a little after a junction, naming towns ahead.
func _distance_signs(graph) -> void:
	for way in graph.ways:
		if not str(way["kind"]) in MAIN:
			continue
		var tags: Dictionary = way["tags"]
		var points: PackedVector2Array = way["points"]
		var ids: PackedInt64Array = way["ids"]
		var half: float = float(way["width"]) * 0.5
		var one_way := str(tags.get("oneway", "no"))
		var steps: Array[int] = []
		if one_way != "-1":
			steps.append(1)
		if one_way != "yes":
			steps.append(-1)
		for i in ids.size():
			if int(graph.degree(ids[i])) < 3:
				continue
			for step: int in steps:
				# 45 m along the road from the junction, if the road goes that far.
				if _clear_run(graph, points, ids, i, step) < 55.0:
					continue
				var at := _walk(points, i, step, 45.0)
				var travel := (at - _walk(points, i, step, 40.0)).normalized()
				_sign(at, travel, half)


func _sign(at: Vector2, travel: Vector2, half: float) -> void:
	# New Zealand drives on the left, so the sign stands on the left.
	var spot := at + Vector2(travel.y, -travel.x) * (half + 2.2)
	if not _inside.has_point(spot):
		return
	for other in _signs_at:
		if spot.distance_to(other[0]) < SIGN_SPACING and travel.dot(other[1]) > 0.3:
			return
	var lines := towns_ahead(at, travel)
	if lines.is_empty():
		return
	_signs_at.append([spot, travel])
	signs += 1
	var longest := 0
	for line in lines:
		longest = maxi(longest, line.length())
	var wide := longest * 0.15 + 0.5
	var tall := lines.size() * 0.36 + 0.2
	var y: float = _terrain.road_height(spot)
	var facing := -travel
	var side := Vector2(facing.y, -facing.x)
	var middle := Vector3(spot.x, y + 1.5 + tall * 0.5, spot.y)
	_box(middle, Vector3(wide + 0.1, tall + 0.1, 0.04), WHITE, facing)
	_box(middle + Vector3(facing.x, 0.0, facing.y) * 0.012, Vector3(wide, tall, 0.045), GREEN, facing)
	for post: float in [-1.0, 1.0]:
		var foot: Vector2 = spot + side * post * (wide * 0.35) - facing * 0.07
		_box(Vector3(foot.x, y + (1.5 + tall) * 0.5, foot.y), Vector3(0.09, 1.5 + tall, 0.09),
			POST, facing)
		_post_collision(Vector3(foot.x, y, foot.y), 1.5 + tall)
	labels.append({"pos": middle, "yaw": atan2(facing.x, facing.y),
		"text": "\n".join(lines), "pixel": 0.0027, "front": 0.045, "both": false, "near": 180.0})


## Up to three lines like "Rangiora  3 km": towns roughly in the direction of travel.
func towns_ahead(at: Vector2, travel: Vector2) -> PackedStringArray:
	var here: PackedFloat64Array = _geo.call(at)
	var there: PackedFloat64Array = _geo.call(at + travel * 100.0)
	var shrink := cos(deg_to_rad(here[0]))
	var heading := Vector2((there[1] - here[1]) * shrink, there[0] - here[0]).normalized()
	var ahead: Array = []  # [km, name]
	for town in TOWNS:
		var away := Vector2((float(town[2]) - here[1]) * shrink, float(town[1]) - here[0]) * 111.32
		var km := away.length()
		if km >= 2.0 and km < 400.0 and away.normalized().dot(heading) > 0.55:
			ahead.append([km, str(town[0])])
	ahead.sort_custom(func(a, b): return a[0] < b[0])
	var shown: Array = ahead.slice(0, 2)
	for town in ahead:
		if town[1] == "Christchurch" and not shown.has(town):
			shown.append(town)
	var lines := PackedStringArray()
	for town in shown:
		lines.append("%s  %d km" % [town[1], roundi(town[0])])
	return lines


# --------------------------------------------------------------------------- shapes
static func _near(point: Vector2, others: Array, reach: float) -> bool:
	for other in others:
		if point.distance_to(other) < reach:
			return true
	return false


static func _near_junction(point: Vector2, graph, reach: float) -> bool:
	for id in graph.nodes:
		if int(graph.degree(id)) >= 3 and point.distance_to(graph.nodes[id]["pos"]) < reach:
			return true
	return false


func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, colour: Color,
		collide := false) -> void:
	for corner in [a, b, c, a, c, d]:
		vertices.append(corner)
		normals.append(normal)
		colors.append(colour)
	if collide:
		for corner in [a, b, c, a, c, d]:
			road.append(corner)


## A box turned so that its depth points along "facing".
func _box(centre: Vector3, size: Vector3, colour: Color, facing: Vector2) -> void:
	var w := Vector3(facing.x, 0.0, facing.y).normalized()
	var u := Vector3(w.z, 0.0, -w.x)
	var x := u * size.x * 0.5
	var y := Vector3(0.0, size.y * 0.5, 0.0)
	var z := w * size.z * 0.5
	for side in [[w, z, -x], [-w, -z, x], [u, x, z], [-u, -x, -z]]:
		var normal: Vector3 = side[0]
		var middle: Vector3 = centre + side[1]
		var across: Vector3 = side[2]
		_face(middle - across - y, middle + across - y, middle + across + y, middle - across + y,
			normal, colour)
	_face(centre + y - x - z, centre + y + x - z, centre + y + x + z, centre + y - x + z,
		Vector3.UP, colour)


func _disc(centre: Vector3, facing: Vector2, radius: float, colour: Color) -> void:
	var w := Vector3(facing.x, 0.0, facing.y).normalized()
	var u := Vector3(w.z, 0.0, -w.x)
	for face: float in [1.0, -1.0]:
		var middle: Vector3 = centre + w * face * 0.03
		for k in 12:
			var a := TAU * k / 12.0
			var b := TAU * (k + 1) / 12.0
			var first := middle + (u * cos(a) + Vector3.UP * sin(a)) * radius
			var second := middle + (u * cos(b) + Vector3.UP * sin(b)) * radius
			# Clockwise as seen from the side this face looks to.
			var rim: Array = [second, first] if face > 0.0 else [first, second]
			for corner in [middle, rim[0], rim[1]]:
				vertices.append(corner)
				normals.append(w * face)
				colors.append(colour)


func _post_collision(foot: Vector3, height: float) -> void:
	var half := 0.06
	var corners := [Vector3(-half, 0, -half), Vector3(half, 0, -half), Vector3(half, 0, half),
		Vector3(-half, 0, half)]
	var up := Vector3(0.0, height, 0.0)
	for i in 4:
		var a: Vector3 = foot + corners[i]
		var b: Vector3 = foot + corners[(i + 1) % 4]
		for corner in [a, b, b + up, a, b + up, a + up]:
			solid.append(corner)
