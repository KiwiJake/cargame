extends RefCounted
## The edges of town streets for one map cell: concrete kerb and channel, saw cuts in the
## footpaths, curved corners with garden beds and clipped shrubs, drain grates, and cycle
## lanes. Safe to call from a worker thread.
##
## What comes from the map: the streets, their widths and kinds, and any cycleway tags.
## What is INVENTED: kerbs, gardens, shrubs, grates, and cycle lanes on main town streets
## that have no cycleway tag. Nothing here is solid, so the car can drive over all of it.

const Mesher = preload("res://src/roads/road_mesh_builder.gd")
const Rules = preload("res://src/roads/road_rules.gd")

## Kerb: width, top height, and top height where a driveway crosses it.
const KERB_WIDTH := 0.15
const KERB_TOP := 0.13
const KERB_LOW := 0.045
## The concrete channel lies on the road edge, inside the kerb.
const CHANNEL_WIDTH := 0.3
## Footpath corners: how far behind the kerb the path swings, to leave room for a garden.
const BED_DEPTH := 1.6
## Cycle lanes: widest and narrowest, and the least room each traffic lane keeps.
const BIKE_WIDE := 1.6
const BIKE_NARROW := 1.2
const TRAFFIC_ROOM := 2.8
const BIKE_KINDS := ["primary", "secondary", "tertiary"]
const GROUP := 64.0
## Road kit (see road_kit_library.gd): a manhole about every MANHOLE_EVERY metres along town
## streets, and cat's eyes every STUD_EVERY metres down the middle of main roads.
const MANHOLE_EVERY := 70.0
const STUD_EVERY := 10.0
## Real studs are about 10 cm wide and nearly invisible from a car in a game, so they are drawn
## a little over twice the size.
const STUD_SCALE := 2.4
const STUD_KINDS := ["motorway", "trunk", "primary", "secondary"]
## How high the models' own origin is above the ground: the road, and the drain channel.
const ROAD_LIFT := 0.02
const CHANNEL_LIFT := 0.026
const BUCKET := 40.0
## Corner curves are drawn as this many straight pieces.
const PIECES := 14

## Layer heights above the ground (the road is at 0.02, paint at 0.03, footpaths at 0.08).
const GREEN_Y := 0.0245
const CHANNEL_Y := 0.027
const GRATE_Y := 0.033
const SLOT_Y := 0.037
const JOINT_Y := 0.084
const BED_Y := 0.09

const KERB := Color(0.66, 0.65, 0.62)
const CHANNEL := Color(0.52, 0.52, 0.50)
const JOINT := Color(0.34, 0.33, 0.31)
const GRATE := Color(0.10, 0.10, 0.11)
const GRATE_BAR := Color(0.38, 0.38, 0.39)
const BARK := Color(0.23, 0.15, 0.10)
const CHIPS := Color(0.60, 0.55, 0.45)
const GREEN := Color(0.18, 0.47, 0.30)

## Kerbs and other upright pieces, ready to draw.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
## Flat layers still to be laid onto the ground: Color -> Array of Vector3 (y = height).
var flat_layers: Dictionary = {}
## Flat triangles for the road, footpath and white paint materials, also to be draped.
var road: Array = []
var path: Array = []
var paint: Array = []
## [kind ("bush" or "shrub"), group square] -> Array of Transform3D
var shrubs: Dictionary = {}
## Road kit copies (manholes, grates, cat's eyes), grouped the same way: [kind, square] -> transforms.
var kit: Dictionary = {}
## Where gardens are, so that fences and weeds keep out: [middle, radius].
var gardens: Array = []
var corners := 0
var _roads: Dictionary = {}  # Vector2i -> [[a, b, half width], ...]
var _outlines: Array = []  # [low, high, outline]
var _driveways: Array = []
var _terrain
var _inside := Rect2()
## [way number, node id] -> how far from that junction the straight kerb starts.
var _kerb_clear: Dictionary = {}


## "outlines" are [outline, middle, feature] building entries.
func setup(ways: Array, outlines: Array, terrain, inside: Rect2) -> void:
	_terrain = terrain
	_inside = inside
	for way in ways:
		var points: PackedVector2Array = way["points"]
		var half: float = float(way["width"]) * 0.5
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			_file(_roads, a.min(b), a.max(b), half + 4.0, [a, b, half])
	for entry in outlines:
		var outline: PackedVector2Array = entry[0]
		if outline.size() < 3:
			continue
		var low := outline[0]
		var high := outline[0]
		for point in outline:
			low = low.min(point)
			high = high.max(point)
		_outlines.append([low, high, outline])


## Corners first: they decide where the straight kerbs stop, and where gardens are.
func plan_corners(graph) -> void:
	var arms: Dictionary = {}  # node id -> Array of arm dictionaries
	for number in graph.ways.size():
		var way: Dictionary = graph.ways[number]
		for chain in _chains(graph, way):
			var points: PackedVector2Array = chain["points"]
			var total := _length(points)
			for end: int in [0, 1]:
				var id: int = chain["ids"][end]
				if int(graph.degree(id)) < 3:
					continue
				var other: int = chain["ids"][1 - end]
				var outward := points.duplicate()
				if end == 1:
					outward.reverse()
				var reach: float = graph.max_half_width(id) + 3.0
				var other_reach: float = 0.0
				if int(graph.degree(other)) >= 3:
					other_reach = graph.max_half_width(other) + 3.0
				if total < 1.0:
					continue
				if not arms.has(id):
					arms[id] = []
				arms[id].append({"number": number, "points": outward, "total": total,
					"half": float(way["width"]) * 0.5, "reach": reach,
					"paved": Mesher.has_footpaths(way) and total - reach - other_reach > 4.0,
					"angle": (outward[1] - outward[0]).angle()})
	for id in arms:
		var list: Array = arms[id]
		if list.size() < 2:
			continue
		list.sort_custom(func(first: Dictionary, second: Dictionary) -> bool:
			return float(first["angle"]) < float(second["angle"]))
		var centre: Vector2 = graph.nodes[id]["pos"]
		for i in list.size():
			var a: Dictionary = list[i]
			var b: Dictionary = list[(i + 1) % list.size()]
			if a["paved"] and b["paved"]:
				_corner(id, centre, a, b)


## The curve (or straight run) joining two neighbouring streets at a junction. Angles
## increase from arm "a" to arm "b", so that is the side of each arm which faces the corner.
func _corner(id: int, centre: Vector2, a: Dictionary, b: Dictionary) -> void:
	var turn := fposmod(float(b["angle"]) - float(a["angle"]), TAU)
	var degrees := rad_to_deg(turn)
	var bend := degrees > 45.0 and degrees < 135.0
	if not bend and (degrees < 150.0 or degrees > 210.0):
		return
	var half_a: float = a["half"]
	var half_b: float = b["half"]
	var at_a := _along(a["points"], float(a["reach"]))
	var at_b := _along(b["points"], float(b["reach"]))
	var away_a: Vector2 = at_a[1]
	var away_b: Vector2 = at_b[1]
	var side_a := Vector2(-away_a.y, away_a.x)
	var side_b := Vector2(away_b.y, -away_b.x)
	var kerb_a: Vector2 = at_a[0] + side_a * half_a
	var kerb_b: Vector2 = at_b[0] + side_b * half_b
	var length_a: float = a["reach"]
	var length_b: float = b["reach"]
	var cross := Vector2.ZERO
	var diagonal := Vector2.ZERO
	var control_a := kerb_a.lerp(kerb_b, 1.0 / 3.0)
	var control_b := kerb_a.lerp(kerb_b, 2.0 / 3.0)
	if bend:
		var found = Geometry2D.line_intersects_line(kerb_a, away_a, kerb_b, away_b)
		if found == null:
			return
		cross = found
		diagonal = (away_a + away_b).normalized()
		# Long enough that the rounded kerb stays outside the asphalt of the junction.
		length_a = maxf(float(a["reach"]), (cross - centre).dot(away_a) + 4.4)
		length_b = maxf(float(b["reach"]), (cross - centre).dot(away_b) + 4.4)
		if length_a > float(a["total"]) - 1.0 or length_b > float(b["total"]) - 1.0:
			return
		var end_a := _along(a["points"], length_a)
		var end_b := _along(b["points"], length_b)
		kerb_a = end_a[0] + Vector2(-end_a[1].y, end_a[1].x) * half_a
		kerb_b = end_b[0] + Vector2(end_b[1].y, -end_b[1].x) * half_b
		control_a = kerb_a.lerp(cross, 2.0 / 3.0)
		control_b = kerb_b.lerp(cross, 2.0 / 3.0)

	var kerb := PackedVector2Array()
	for i in PIECES + 1:
		kerb.append(kerb_a.bezier_interpolate(control_a, control_b, kerb_b, float(i) / PIECES))

	# The footpath runs from where each straight footpath ends.
	var offset := Mesher.PATH_GAP + Mesher.PATH_WIDTH * 0.5
	var start: Vector2 = at_a[0] + side_a * (half_a + offset)
	var finish: Vector2 = at_b[0] + side_b * (half_b + offset)
	var span := start.distance_to(finish) / 3.0
	var lead := 1.0 if bend else span
	var first := start - away_a * lead
	var second := finish - away_b * lead
	var swing := 0.0
	if bend:
		var middle := start.bezier_interpolate(first, second, finish, 0.5)
		var wanted: float = (kerb[PIECES >> 1] - middle).dot(diagonal) + BED_DEPTH \
			+ Mesher.PATH_WIDTH * 0.5
		swing = clampf(wanted, 0.0, 3.0)
	var walk := PackedVector2Array()
	for i in PIECES + 1:
		var t := float(i) / PIECES
		var wave := sin(PI * t)
		walk.append(start.bezier_interpolate(first, second, finish, t)
			+ diagonal * swing * wave * wave)
	for i in range(1, PIECES):
		if not _clear(walk[i], 0.3):
			return

	corners += 1
	_kerb_clear[[a["number"], id]] = length_a
	_kerb_clear[[b["number"], id]] = length_b
	if not _inside.has_point(centre):
		# The neighbouring cell draws this corner.
		return
	# Which way across each curve leads from the road to the footpath.
	var kerb_sign := _sign_of(kerb, side_a)
	var walk_sign := _sign_of(walk, side_a)
	_kerb_line(kerb, kerb_sign, false)
	if bend:
		for i in PIECES:
			_flat(road, cross, kerb[i], kerb[i + 1], Mesher.ROAD_Y)
	var inner := _beside(walk, walk_sign, -Mesher.PATH_WIDTH * 0.5)
	var outer := _beside(walk, walk_sign, Mesher.PATH_WIDTH * 0.5)
	for i in PIECES:
		_flat(path, inner[i], outer[i], outer[i + 1], Mesher.PATH_Y)
		_flat(path, inner[i], outer[i + 1], inner[i + 1], Mesher.PATH_Y)
	for i in range(2, PIECES - 1, 3):
		_stripe(_layer(JOINT), inner[i], outer[i], 0.025, JOINT_Y)

	var random := RandomNumberGenerator.new()
	random.seed = hash([id, int(a["number"]), int(b["number"]), "corner"])
	if bend:
		var back := _beside(kerb, kerb_sign, KERB_WIDTH)
		_garden(random, back, inner, outer, walk_sign)
	else:
		# A path that carries straight on past a side street needs only a kerb ramp.
		pass


## A bed of bark or stone chips between the kerb and the footpath, with low round shrubs,
## and a row of big clipped bushes behind the footpath.
func _garden(random: RandomNumberGenerator, back: PackedVector2Array,
		inner: PackedVector2Array, outer: PackedVector2Array, _walk_sign: float) -> void:
	var ground: Color = CHIPS if random.randf() < 0.4 else BARK
	var layer := _layer(ground)
	var middle := Vector2.ZERO
	for i in PIECES:
		var room := (inner[i] - back[i]).dot(inner[i] - back[i])
		var next_room := (inner[i + 1] - back[i + 1]).dot(inner[i + 1] - back[i + 1])
		if room < 0.04 and next_room < 0.04:
			continue
		_flat(layer, back[i], inner[i], inner[i + 1], BED_Y)
		_flat(layer, back[i], inner[i + 1], back[i + 1], BED_Y)
	for i in range(2, PIECES - 1):
		var depth := back[i].distance_to(inner[i])
		if depth < 0.7:
			continue
		for n in 1 + int(depth > 1.3):
			var share := random.randf_range(0.25, 0.75) if depth <= 1.3 \
				else 0.28 + 0.44 * n + random.randf_range(-0.08, 0.08)
			var size := minf(random.randf_range(0.2, 0.34), depth * 0.35)
			_shrub("shrub", back[i].lerp(inner[i], share), size, random)
	middle = back[PIECES >> 1].lerp(inner[PIECES >> 1], 0.5)
	gardens.append([middle, 3.2])
	for i in range(2, PIECES - 1, 2):
		var out := (outer[i] - inner[i]).normalized()
		var size := random.randf_range(0.5, 0.72)
		var spot := outer[i] + out * (size + 0.1)
		if _clear(spot, 1.9 + size) and not _in_building(spot, size):
			_shrub("bush", spot, size, random)
			gardens.append([spot, 1.2])


## Kerb, channel, footpath saw cuts, grates and cycle lanes along the streets.
func plan_streets(graph, driveways: Array) -> void:
	_driveways = driveways
	for number in graph.ways.size():
		var way: Dictionary = graph.ways[number]
		var paved: bool = Mesher.has_footpaths(way)
		var bike := bike_width(way)
		var raised := str(way["tags"].get("bridge", "no")) != "no" \
			or str(way["tags"].get("tunnel", "no")) != "no"
		if raised:
			continue  # Decks and tunnels have their own heights, so the kit stays off them.
		if str(way["kind"]) in STUD_KINDS:
			for chain in _chains(graph, way):
				_cats_eyes(graph, chain)
		if not paved and bike <= 0.0:
			continue
		var half: float = float(way["width"]) * 0.5
		for chain in _chains(graph, way):
			var points: PackedVector2Array = chain["points"]
			var total := _length(points)
			var ends: Array = chain["ids"]
			if paved:
				_edges(graph, number, points, total, ends, half)
				_manholes(graph, number, points, total, ends, half)
			if bike > 0.0:
				_cycle_lanes(graph, way, points, total, ends, bike)


func _edges(graph, number: int, points: PackedVector2Array, total: float, ends: Array,
		half: float) -> void:
	var clear: Array = [0.0, 0.0]
	var walk_clear: Array = [0.0, 0.0]
	for end: int in [0, 1]:
		if int(graph.degree(ends[end])) >= 3:
			walk_clear[end] = float(graph.max_half_width(ends[end])) + 3.0
			clear[end] = _kerb_clear.get([number, ends[end]], walk_clear[end])
	var from: float = clear[0]
	var to: float = total - float(clear[1])
	if to - from < 1.0:
		return
	for side: float in [-1.0, 1.0]:
		# Short pieces, so that the kerb follows the ground and driveways can cross it.
		var line := PackedVector2Array()
		var steps := maxi(1, ceili((to - from) / 1.5))
		for i in steps + 1:
			var here := _along(points, from + (to - from) * i / steps)
			var away: Vector2 = here[1]
			line.append(here[0] + Vector2(-away.y, away.x) * half * side)
		_kerb_line(line, side, true)
		# Saw cuts across the footpath.
		var cut: float = float(walk_clear[0]) + 1.5
		while cut < total - float(walk_clear[1]) - 1.0:
			var here := _along(points, cut)
			var away: Vector2 = here[1]
			var across := Vector2(-away.y, away.x) * side
			var near: Vector2 = here[0] + across * (half + Mesher.PATH_GAP + 0.03)
			if _inside.has_point(near):
				_stripe(_layer(JOINT), near,
					near + across * (Mesher.PATH_WIDTH - 0.05), 0.022, JOINT_Y)
			cut += 3.0
	# A storm drain in the channel near each junction.
	for end: int in [0, 1]:
		if float(clear[end]) <= 0.0:
			continue
		var distance: float = from + 0.8 if end == 0 else to - 0.8
		var here := _along(points, distance)
		var away: Vector2 = here[1]
		for side: float in [-1.0, 1.0]:
			var spot: Vector2 = here[0] + Vector2(-away.y, away.x) * side * (half - 0.17)
			if _inside.has_point(spot):
				_grate(spot, away)


func _grate(spot: Vector2, along: Vector2) -> void:
	# The model of the grate sits over the painted one, which stays as a fallback.
	_place("road_grate", spot, along, CHANNEL_LIFT)
	var across := along.orthogonal()
	_stripe(_layer(GRATE), spot - along * 0.45, spot + along * 0.45, 0.16, GRATE_Y)
	for k in 6:
		var at := spot + along * (k * 0.14 - 0.35)
		_stripe(_layer(GRATE_BAR), at - across * 0.12 - along * 0.04,
			at + across * 0.12 + along * 0.04, 0.022, SLOT_Y)


## "line" is the road edge. "side" says which way across it leads off the road.
func _kerb_line(line: PackedVector2Array, side: float, drops: bool) -> void:
	var road_edge := line
	var back := _beside(line, side, KERB_WIDTH)
	var gutter := _beside(line, side, -CHANNEL_WIDTH)
	for i in range(1, line.size()):
		var a := road_edge[i - 1]
		var b := road_edge[i]
		var middle := (a + b) * 0.5
		if drops and (not _inside.has_point(middle) or not _clear(middle, -0.1)):
			continue
		var layer := _layer(CHANNEL)
		_flat(layer, gutter[i - 1], a, b, CHANNEL_Y)
		_flat(layer, gutter[i - 1], b, gutter[i], CHANNEL_Y)
		var top := KERB_LOW if drops and _at_driveway(middle) else KERB_TOP
		var low_a: float = _terrain.road_height(a)
		var low_b: float = _terrain.road_height(b)
		var front_a := Vector3(a.x, low_a, a.y)
		var front_b := Vector3(b.x, low_b, b.y)
		var behind_a := Vector3(back[i - 1].x, low_a, back[i - 1].y)
		var behind_b := Vector3(back[i].x, low_b, back[i].y)
		var out := (back[i] - b).normalized()
		_rounded_kerb(front_a, front_b, behind_a, behind_b, out, top)


## One piece of kerb with a rounded top edge, like poured concrete: a short vertical face,
## a quarter-round roll over the front, the flat top, and a small bevel at the back.
## "top" is its height above the road.
func _rounded_kerb(front_a: Vector3, front_b: Vector3, behind_a: Vector3, behind_b: Vector3,
		out: Vector2, top: float) -> void:
	var roll := minf(0.075, (top - 0.02) * 0.65)
	var bevel := minf(0.035, (top - 0.02) * 0.4)
	var wide := KERB_WIDTH
	# [how far back from the road edge, height]
	var profile: Array = [[0.0, 0.02], [0.0, top - roll],
		[roll - roll * 0.7071, top - roll + roll * 0.7071], [roll, top],
		[wide - bevel, top], [wide, top - bevel], [wide, 0.02]]
	var toward := Vector3(out.x, 0.0, out.y)
	for k in profile.size() - 1:
		var from: Array = profile[k]
		var to: Array = profile[k + 1]
		var along_from: float = float(from[0]) / wide
		var along_to: float = float(to[0]) / wide
		var a0 := front_a.lerp(behind_a, along_from) + Vector3(0.0, float(from[1]), 0.0)
		var b0 := front_b.lerp(behind_b, along_from) + Vector3(0.0, float(from[1]), 0.0)
		var b1 := front_b.lerp(behind_b, along_to) + Vector3(0.0, float(to[1]), 0.0)
		var a1 := front_a.lerp(behind_a, along_to) + Vector3(0.0, float(to[1]), 0.0)
		# The outward normal of this step of the profile, in (back, up).
		var step := Vector2(float(to[0]) - float(from[0]), float(to[1]) - float(from[1])).normalized()
		var normal := toward * (-step.y) + Vector3.UP * step.x
		var shade := 0.0
		if normal.dot(toward) < 0.0:
			shade = 0.14 * (1.0 - normal.y)
		else:
			shade = 0.2 * (1.0 - normal.y)
		_face(a0, b0, b1, a1, normal, KERB.darkened(shade))


## Width of the cycle lane on each side of this street, or 0 for none.
static func bike_width(way: Dictionary) -> float:
	var kind: String = way["kind"]
	var tags: Dictionary = way["tags"]
	if str(tags.get("junction", "")) in ["roundabout", "circular"]:
		return 0.0
	var mapped := false
	for key: String in ["cycleway", "cycleway:both", "cycleway:left", "cycleway:right"]:
		var value := str(tags.get(key, ""))
		if value in ["lane", "track", "opposite_lane"]:
			mapped = true
		elif value in ["no", "none", "separate"] and key in ["cycleway", "cycleway:both"]:
			return 0.0
	if not mapped and not (kind in BIKE_KINDS and Mesher.has_footpaths(way)):
		return 0.0
	var width: float = way["width"]
	var widest := 0.0
	for offset in Rules.marking_offsets(kind, tags, width):
		widest = maxf(widest, absf(float(offset)))
	var room := minf(BIKE_WIDE, width * 0.5 - 0.4 - widest - TRAFFIC_ROOM)
	return room if room >= BIKE_NARROW else 0.0


## A white line, a bicycle painted every 45 m, and green surfacing near junctions. New
## Zealand keeps left, so each lane is on the left of the traffic it carries.
func _cycle_lanes(graph, way: Dictionary, points: PackedVector2Array, total: float,
		ends: Array, bike: float) -> void:
	var half: float = float(way["width"]) * 0.5
	var one_way := Rules.is_one_way(way["kind"], way["tags"])
	var reversed := str(way["tags"].get("oneway", "")) == "-1"
	var clear: Array = [0.0, 0.0]
	for end: int in [0, 1]:
		if int(graph.degree(ends[end])) >= 3:
			clear[end] = float(graph.max_half_width(ends[end])) + 3.0
	var from: float = clear[0]
	var to: float = total - float(clear[1])
	if to - from < 6.0:
		return
	var outer := half - 0.42
	var inner := half - 0.4 - bike
	for forward: bool in [true, false]:
		if one_way and forward == reversed:
			continue
		# Seen along the points, forward traffic keeps to the "-orthogonal" side.
		var side := 1.0 if forward else -1.0
		var steps := maxi(1, ceili((to - from) / 3.0))
		var before := Vector2.ZERO
		var before_out := Vector2.ZERO
		for i in steps + 1:
			var distance: float = from + (to - from) * i / steps
			var here := _along(points, distance)
			var away: Vector2 = here[1]
			var left := Vector2(away.y, -away.x) * side
			var spot: Vector2 = here[0]
			if i > 0 and _inside.has_point((before + spot) * 0.5):
				_stripe(paint, before + before_out * inner, spot + left * inner, 0.06,
					Mesher.MARK_Y)
				var travelled := distance - from if forward else to - distance
				var left_to_go := to - from - travelled
				var near_end := (float(clear[1 if forward else 0]) > 0.0 and left_to_go < 12.0) \
					or (float(clear[0 if forward else 1]) > 0.0 and travelled < 6.0)
				if near_end:
					var layer := _layer(GREEN)
					_flat(layer, before + before_out * (inner + 0.07), before + before_out * outer,
						spot + left * outer, GREEN_Y)
					_flat(layer, before + before_out * (inner + 0.07), spot + left * outer,
						spot + left * (inner + 0.07), GREEN_Y)
			before = spot
			before_out = left
		var along := 9.0
		while along < to - from - 3.0:
			var here := _along(points, from + along if forward else to - along)
			var heading: Vector2 = here[1] if forward else -here[1]
			var at: Vector2 = here[0] + Vector2(heading.y, -heading.x) * (inner + outer) * 0.5
			if _inside.has_point(at):
				_bicycle(at, heading)
			along += 45.0


## A bicycle seen from the side, stretched along the lane so a driver can read it.
func _bicycle(at: Vector2, heading: Vector2) -> void:
	var right := Vector2(-heading.y, heading.x)
	var spot := func(across: float, up: float) -> Vector2:
		return at + right * across + heading * up * 1.8
	for wheel: float in [-0.34, 0.34]:
		for k in 12:
			var first := TAU * k / 12.0
			var next := TAU * (k + 1) / 12.0
			_stripe(paint, spot.call(wheel + cos(first) * 0.24, sin(first) * 0.24),
				spot.call(wheel + cos(next) * 0.24, sin(next) * 0.24), 0.035, Mesher.MARK_Y)
	# Back wheel, pedals, saddle, front of the frame and handlebars.
	for line in [[-0.34, 0.0, -0.04, 0.0], [-0.34, 0.0, -0.12, 0.34], [-0.04, 0.0, -0.14, 0.4],
			[-0.12, 0.34, 0.2, 0.34], [-0.04, 0.0, 0.2, 0.34], [0.34, 0.0, 0.18, 0.46],
			[-0.2, 0.4, -0.08, 0.4], [0.1, 0.46, 0.26, 0.46]]:
		_stripe(paint, spot.call(float(line[0]), float(line[1])),
			spot.call(float(line[2]), float(line[3])), 0.035, Mesher.MARK_Y)


# ------------------------------------------------------------------------- helpers
## A way cut into runs between junctions: [{ "points", "ids": [first, last] }].
func _chains(graph, way: Dictionary) -> Array:
	var result: Array = []
	var points: PackedVector2Array = way["points"]
	var ids: PackedInt64Array = way["ids"]
	var start := 0
	for i in range(1, ids.size()):
		if i == ids.size() - 1 or int(graph.degree(ids[i])) >= 3:
			var chain := points.slice(start, i + 1)
			if _length(chain) > 0.1:
				result.append({"points": chain, "ids": [ids[start], ids[i]]})
			start = i
	return result


static func _length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


## [position, direction] at a distance along a path.
static func _along(points: PackedVector2Array, distance: float) -> Array:
	var travelled := 0.0
	var direction := Vector2.RIGHT
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var length := a.distance_to(b)
		if length < 0.0001:
			continue
		direction = (b - a) / length
		if travelled + length >= distance:
			return [a + direction * (distance - travelled), direction]
		travelled += length
	return [points[points.size() - 1], direction]


## The sign which makes "sideways" at the start of a curve agree with "wanted".
static func _sign_of(curve: PackedVector2Array, wanted: Vector2) -> float:
	var direction := (curve[1] - curve[0]).normalized()
	return 1.0 if Vector2(-direction.y, direction.x).dot(wanted) >= 0.0 else -1.0


## A copy of a curve moved sideways.
static func _beside(curve: PackedVector2Array, side: float, offset: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in curve.size():
		var direction := (curve[mini(i + 1, curve.size() - 1)] - curve[maxi(i - 1, 0)]).normalized()
		result.append(curve[i] + Vector2(-direction.y, direction.x) * side * offset)
	return result


## True if a point keeps at least "margin" beyond the edge of every road.
func _clear(point: Vector2, margin: float) -> bool:
	for entry in _roads.get(Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET)), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, entry[0], entry[1])
		if point.distance_to(closest) < float(entry[2]) + margin:
			return false
	return true


func _in_building(point: Vector2, margin: float) -> bool:
	for entry in _outlines:
		var low: Vector2 = entry[0]
		var high: Vector2 = entry[1]
		if point.x < low.x - margin or point.y < low.y - margin \
				or point.x > high.x + margin or point.y > high.y + margin:
			continue
		var outline: PackedVector2Array = entry[2]
		if Geometry2D.is_point_in_polygon(point, outline):
			return true
		for i in outline.size():
			var closest := Geometry2D.get_closest_point_to_segment(point, outline[i - 1], outline[i])
			if point.distance_to(closest) < margin:
				return true
	return false


## A driveway is a point on the fence line and the direction leading in from the road.
func _at_driveway(point: Vector2) -> bool:
	for drive in _driveways:
		var gate: Vector2 = drive[0]
		var inward: Vector2 = drive[1]
		var closest := Geometry2D.get_closest_point_to_segment(point, gate - inward * 4.0, gate)
		if point.distance_to(closest) < 1.7:
			return true
	return false


func _shrub(kind: String, spot: Vector2, size: float, random: RandomNumberGenerator) -> void:
	var turn := random.randf() * TAU
	var tall := random.randf_range(0.75, 1.0)
	var basis := Basis(Vector3.UP, turn) * Basis.from_scale(Vector3(size, size * tall, size))
	var height: float = _terrain.height(spot)
	var key := [kind, Vector2i(floori(spot.x / GROUP), floori(spot.y / GROUP))]
	if not shrubs.has(key):
		shrubs[key] = []
	shrubs[key].append(Transform3D(basis, Vector3(spot.x, height + 0.05, spot.y)))


## A manhole cover now and then in a traffic lane, clear of the junctions at each end.
func _manholes(graph, number: int, points: PackedVector2Array, total: float, ends: Array,
		half: float) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = hash([number, int(points[0].x), int(points[0].y)])
	var margin := 0.0
	for end: int in [0, 1]:
		if int(graph.degree(ends[end])) >= 3:
			margin = maxf(margin, float(graph.max_half_width(ends[end])) + 6.0)
	var distance := 25.0 + random.randf() * MANHOLE_EVERY * 0.5
	var side := 1.0 if random.randf() < 0.5 else -1.0
	while distance < total - margin - 10.0:
		if distance > margin:
			var here := _along(points, distance)
			var away: Vector2 = here[1]
			var spot: Vector2 = here[0] + Vector2(-away.y, away.x) * side * half * 0.5 \
				+ away * random.randf_range(-0.3, 0.3)
			if _inside.has_point(spot):
				_place("road_manhole", spot, away, ROAD_LIFT)
		distance += MANHOLE_EVERY * random.randf_range(0.8, 1.3)
		side = -side


## Cat's eyes down the centre line of a main road, clear of the junctions at each end.
func _cats_eyes(graph, chain: Dictionary) -> void:
	var points: PackedVector2Array = chain["points"]
	var ends: Array = chain["ids"]
	var total := _length(points)
	var margin := 0.0
	for end: int in [0, 1]:
		if int(graph.degree(ends[end])) >= 3:
			margin = maxf(margin, float(graph.max_half_width(ends[end])) + 4.0)
	var distance := maxf(margin, 3.0)
	while distance < total - margin:
		var here := _along(points, distance)
		var spot: Vector2 = here[0]
		if _inside.has_point(spot):
			_place("road_cat_eye", spot, here[1], ROAD_LIFT, STUD_SCALE)
		distance += STUD_EVERY


## One copy of a road kit model at "spot", its long side along "along", "lift" above the road.
func _place(kind: String, spot: Vector2, along: Vector2, lift: float, size := 1.0) -> void:
	var basis := Basis(Vector3.UP, atan2(along.x, along.y)) * Basis.from_scale(Vector3.ONE * size)
	var height: float = _terrain.road_height(spot)
	var key := [kind, Vector2i(floori(spot.x / GROUP), floori(spot.y / GROUP))]
	if not kit.has(key):
		kit[key] = []
	kit[key].append(Transform3D(basis, Vector3(spot.x, height + lift, spot.y)))


func _layer(colour: Color) -> Array:
	if not flat_layers.has(colour):
		flat_layers[colour] = []
	return flat_layers[colour]


## A flat strip from a to b.
func _stripe(layer: Array, a: Vector2, b: Vector2, half: float, height: float) -> void:
	if a.distance_squared_to(b) < 0.0001:
		return
	var side := (b - a).normalized().orthogonal() * half
	_flat(layer, a - side, a + side, b + side, height)
	_flat(layer, a - side, b + side, b - side, height)


## A flat triangle facing up (clockwise seen from above, as Godot expects).
func _flat(layer: Array, a: Vector2, b: Vector2, c: Vector2, height: float) -> void:
	var turn := (b - a).cross(c - a)
	if absf(turn) < 0.0001:
		return
	if turn < 0.0:
		var swap := b
		b = c
		c = swap
	layer.append(Vector3(a.x, height, a.y))
	layer.append(Vector3(b.x, height, b.y))
	layer.append(Vector3(c.x, height, c.y))


## An upright or level rectangle a-b-c-d facing "normal".
func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3,
		colour: Color) -> void:
	for triangle in [[a, b, c], [a, c, d]]:
		var p: Vector3 = triangle[0]
		var q: Vector3 = triangle[1]
		var r: Vector3 = triangle[2]
		if (q - p).cross(r - p).dot(normal) > 0.0:
			var swap := q
			q = r
			r = swap
		for corner: Vector3 in [p, q, r]:
			vertices.append(corner)
			normals.append(normal)
			colors.append(colour)


static func _file(buckets: Dictionary, low: Vector2, high: Vector2, reach: float,
		entry: Array) -> void:
	var from := (low - Vector2.ONE * reach) / BUCKET
	var to := (high + Vector2.ONE * reach) / BUCKET
	# Only the part of the map near this cell matters.
	for x in range(maxi(floori(from.x), -8), mini(floori(to.x), 32) + 1):
		for y in range(maxi(floori(from.y), -8), mini(floori(to.y), 32) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(entry)
