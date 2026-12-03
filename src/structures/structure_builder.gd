extends RefCounted
## Bridges and road tunnels for one map cell. Safe to call from a worker thread.
## The ends that join ordinary roads sit on the ground; heights between them are
## even slopes. Bridges get a deck, side walls and piers. Tunnels get a floor,
## walls, a roof and an entrance, and an opening is cut through the hillside.

const Graph = preload("res://src/roads/road_graph.gd")
const Rules = preload("res://src/roads/road_rules.gd")

const PIECE := 15.0
const DECK_THICKNESS := 0.7
const SHOULDER := 0.5
const PARAPET := 1.0
const PIER_SPACING := 20.0
## Height inside a tunnel, and the wall gap beside the road.
const HEADROOM := 5.2
const TUNNEL_SIDE := 0.6
## The terrain shader accepts at most this many openings per cell.
const MAX_CUTS := 32
const CONCRETE := Color(0.62, 0.61, 0.58, 0.0)
## Steepest slope believed for an end that joins no loaded road.
const MAX_GRADE := 0.1

## Road triangles on decks and tunnel floors, with collision.
var road := PackedVector3Array()
var paint := PackedVector3Array()
## Concrete surfaces, in the format of the building mesh.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var solid := PackedVector3Array()
## Tunnel lining. UV is metres along the tunnel and above its floor.
var lining := PackedVector3Array()
var lining_uvs := PackedVector2Array()
## Every tunnel piece near this cell: { "a": Vector3, "b": Vector3, "half", "name" }.
var tunnels: Array = []
var bridge_pieces := 0
var _ground_lines: Array = []  # [a, b, half] of ordinary roads.


static func is_bridge(tags: Dictionary) -> bool:
	return str(tags.get("bridge", "no")) != "no"


static func is_tunnel(kind: String, tags: Dictionary) -> bool:
	return kind != "service" and str(tags.get("tunnel", "no")) in ["yes", "avalanche_protector"]


## Splits roads into [ordinary, bridges and tunnels].
static func split(roads: Array) -> Array:
	var ordinary: Array = []
	var special: Array = []
	for feature in roads:
		if is_bridge(feature["tags"]) or is_tunnel(feature["kind"], feature["tags"]):
			special.append(feature)
		else:
			ordinary.append(feature)
	return [ordinary, special]


## "terrain" is the cell's HeightGrid, already levelled for the ordinary roads.
## Only pieces centred inside "bounds" are drawn.
func build(special: Array, ordinary: Array, local, terrain, bounds: Rect2) -> void:
	for way in ordinary:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			_ground_lines.append([points[i - 1], points[i], float(way["width"]) * 0.5])
	var touching: Dictionary = {}  # Node ids shared with ordinary roads.
	for way in ordinary:
		for id in way["ids"]:
			touching[id] = true
	for tunnel in [false, true]:
		var ways: Array = []
		for feature in special:
			if is_tunnel(feature["kind"], feature["tags"]) == tunnel:
				var way := _way_of(feature, local)
				if way["points"].size() >= 2:
					ways.append(way)
		for chain in _chains(ways):
			_build_chain(chain, touching, terrain, bounds, tunnel)


func _way_of(feature: Dictionary, local) -> Dictionary:
	var coords: PackedFloat64Array = feature["coords"]
	var ids: PackedInt64Array = feature["node_ids"]
	var points := PackedVector2Array()
	if ids.size() * 2 == coords.size():
		for i in ids.size():
			var world: Vector3 = local.to_world(coords[i * 2], coords[i * 2 + 1])
			points.append(Vector2(world.x, world.z))
	return {"points": points, "ids": ids, "name": feature["name"],
		"kind": feature["kind"], "tags": feature["tags"],
		"half": Rules.width_for(feature["kind"], feature["tags"]) * 0.5}


## Groups ways that share end points into one structure.
static func _chains(ways: Array) -> Array:
	var chains: Array = []
	for way in ways:
		var merged: Array = [way]
		var ids: Dictionary = {}
		for id in way["ids"]:
			ids[id] = true
		for i in range(chains.size() - 1, -1, -1):
			var joins := false
			for id in chains[i]["ids"]:
				if ids.has(id):
					joins = true
					break
			if joins:
				merged.append_array(chains[i]["ways"])
				ids.merge(chains[i]["ids"])
				chains.remove_at(i)
		chains.append({"ways": merged, "ids": ids})
	return chains


func _build_chain(chain: Dictionary, touching: Dictionary, terrain, bounds: Rect2,
		tunnel: bool) -> void:
	var positions: Dictionary = {}
	var uses: Dictionary = {}  # How many segments end at each point.
	for way in chain["ways"]:
		var ids: PackedInt64Array = way["ids"]
		for i in ids.size():
			positions[ids[i]] = way["points"][i]
			uses[ids[i]] = int(uses.get(ids[i], 0)) + (1 if i == 0 or i == ids.size() - 1 else 2)
	var levels := _levels(positions, uses, touching, terrain)
	if levels.is_empty():
		return

	var along := 0.0
	var since_pier := 0.0
	for way in chain["ways"]:
		var ids: PackedInt64Array = way["ids"]
		var half: float = way["half"]
		for i in range(1, ids.size()):
			var from: Vector2 = way["points"][i - 1]
			var to: Vector2 = way["points"][i]
			var length := from.distance_to(to)
			if length < 0.05:
				continue
			var pieces := ceili(length / PIECE)
			for k in pieces:
				var t0 := float(k) / pieces
				var t1 := float(k + 1) / pieces
				var p := from.lerp(to, t0)
				var q := from.lerp(to, t1)
				var a := Vector3(p.x, lerpf(levels[ids[i - 1]], levels[ids[i]], t0), p.y)
				var b := Vector3(q.x, lerpf(levels[ids[i - 1]], levels[ids[i]], t1), q.y)
				if not tunnel:
					# A deck never dips into the ground.
					a.y = maxf(a.y, terrain.height(p))
					b.y = maxf(b.y, terrain.height(q))
				var step := length / pieces
				var middle := (p + q) * 0.5
				var owned := bounds.has_point(middle)
				if tunnel:
					if bounds.grow(PIECE + half).has_point(middle):
						tunnels.append({"a": a, "b": b, "half": half + TUNNEL_SIDE,
							"name": way["name"]})
					if owned:
						_tunnel_piece(a, b, half, along, terrain)
				elif owned:
					since_pier += step
					_deck_piece(a, b, half, terrain)
					if since_pier >= PIER_SPACING:
						since_pier = 0.0
						_pier(b, half, terrain)
				if owned and not Rules.marking_offsets(way["kind"], way["tags"],
						half * 2.0).is_empty():
					paint.append_array(
						_quad_strip(a, a.lerp(b, minf(3.0 / step, 1.0)), 0.06, 0.03))
				along += step
		if tunnel:
			for end in [0, ids.size() - 1]:
				var id: int = ids[end]
				var at: Vector2 = way["points"][end]
				if touching.has(id) and bounds.has_point(at):
					var inner: Vector2 = way["points"][1 if end == 0 else end - 1]
					_portal(Vector3(at.x, levels[id], at.y), (inner - at).normalized(), half)


## Heights of a structure's points: fixed where its ends meet the ground, with
## even slopes between. Returns {} if no end is known.
static func _levels(positions: Dictionary, uses: Dictionary, touching: Dictionary,
		terrain) -> Dictionary:
	var anchors: Dictionary = {}  # node id -> height
	for id in positions:
		if touching.has(id):
			anchors[id] = terrain.road_height(positions[id])
	var joined: Array = anchors.keys()
	# A loose end rests on the ground too, if the slope to it is believable.
	# (A long tunnel cut off inside a hill must not climb to the hilltop.)
	for id in positions:
		if uses[id] != 1 or anchors.has(id):
			continue
		var level: float = terrain.natural(positions[id])
		var believable := true
		for other in joined:
			var run: float = positions[id].distance_to(positions[other])
			if absf(level - anchors[other]) > 4.0 + MAX_GRADE * run:
				believable = false
		if believable:
			anchors[id] = level
	var levels: Dictionary = {}
	if anchors.is_empty():
		return levels
	for id in positions:
		if anchors.has(id):
			levels[id] = anchors[id]
			continue
		var total := 0.0
		var weights := 0.0
		for anchor in anchors:
			var weight: float = 1.0 / maxf(positions[id].distance_to(positions[anchor]), 0.01)
			total += anchors[anchor] * weight
			weights += weight
		levels[id] = total / weights
	return levels


## Triangles of a flat strip from a to b, lifted a little.
static func _quad_strip(a: Vector3, b: Vector3, half: float,
		lift: float) -> PackedVector3Array:
	var side := _side(a, b) * half
	var up := Vector3(0.0, lift, 0.0)
	var strip := PackedVector3Array()
	for vertex in [a - side, a + side, b + side, a - side, b + side, b - side]:
		strip.append(vertex + up)
	return strip


static func _side(a: Vector3, b: Vector3) -> Vector3:
	var flat := Vector2(b.x - a.x, b.z - a.z).normalized().orthogonal()
	return Vector3(flat.x, 0.0, flat.y)


func _deck_piece(a: Vector3, b: Vector3, half: float, terrain) -> void:
	bridge_pieces += 1
	# Overlap the next piece a little, so bends have no cracks.
	var extra := (b - a).normalized() * 0.25
	a -= extra
	b += extra
	road.append_array(_quad_strip(a, b, half + SHOULDER, 0.02))
	var side := _side(a, b) * (half + SHOULDER)
	var down := Vector3(0.0, -DECK_THICKNESS, 0.0)
	_face([a - side + down, b - side + down, b + side + down, a + side + down], false)
	for edge in [side, -side]:
		var start: Vector3 = a + edge
		var finish: Vector3 = b + edge
		_face([start + down, finish + down, finish, start], false)
		# No parapet across a road that meets or passes through at this level.
		if not _crosses_road(start, finish, terrain):
			var top := Vector3(0.0, PARAPET, 0.0)
			_face([start, finish, finish + top, start + top], true)


## True if an ordinary road crosses this line at about the same height.
func _crosses_road(a: Vector3, b: Vector3, terrain) -> bool:
	var p := Vector2(a.x, a.z)
	var q := Vector2(b.x, b.z)
	for line in _ground_lines:
		var hit = Geometry2D.segment_intersects_segment(p, q, line[0], line[1])
		if hit != null and absf(terrain.road_height(hit) - (a.y + b.y) * 0.5) < 2.5:
			return true
	return false


func _pier(at: Vector3, half: float, terrain) -> void:
	var point := Vector2(at.x, at.z)
	var ground: float = terrain.height(point)
	if at.y - ground < 2.0:
		return
	for line in _ground_lines:
		if point.distance_to(Geometry2D.get_closest_point_to_segment(
				point, line[0], line[1])) < line[2] + 2.0:
			return  # Never in the middle of a road underneath.
	_box(Vector3(at.x, ground - 1.0, at.z), Vector3(at.x, at.y - DECK_THICKNESS, at.z),
		Vector2.RIGHT, 0.7, maxf(half * 0.35, 0.7))


## An upright box. "ahead" is its direction on the ground.
func _box(foot: Vector3, head: Vector3, ahead: Vector2, deep: float, wide: float) -> void:
	var forward := Vector3(ahead.x, 0.0, ahead.y) * deep
	var across := Vector3(-ahead.y, 0.0, ahead.x) * wide
	var ring := [-forward - across, forward - across, forward + across, -forward + across]
	for i in 4:
		var u: Vector3 = ring[i]
		var v: Vector3 = ring[(i + 1) % 4]
		_face([foot + u, foot + v, head + v, head + u], true)
	_face([head + ring[0], head + ring[1], head + ring[2], head + ring[3]], false)


## One four-cornered concrete face.
func _face(corners: Array, can_hit: bool) -> void:
	var normal: Vector3 = (corners[1] - corners[0]).cross(corners[3] - corners[0]).normalized()
	for index in [0, 1, 2, 0, 2, 3]:
		vertices.append(corners[index])
		normals.append(normal)
		colors.append(CONCRETE)
		uvs.append(Vector2.ZERO)
		if can_hit:
			solid.append(corners[index])


func _tunnel_piece(a: Vector3, b: Vector3, half: float, along: float, terrain) -> void:
	road.append_array(_quad_strip(a, b, half + TUNNEL_SIDE, 0.02))
	var side := _side(a, b) * (half + TUNNEL_SIDE)
	var low := Vector3(0.0, -0.3, 0.0)
	var high := Vector3(0.0, HEADROOM, 0.0)
	var far := along + a.distance_to(b)
	for edge in [side, -side]:
		# Never wall off a road that crosses at this level.
		if _crosses_road(a + edge, b + edge, terrain):
			continue
		var corners := [a + edge + low, b + edge + low, b + edge + high, a + edge + high]
		var coords := [Vector2(along, -0.3), Vector2(far, -0.3),
			Vector2(far, HEADROOM), Vector2(along, HEADROOM)]
		for index in [0, 1, 2, 0, 2, 3]:
			lining.append(corners[index])
			lining_uvs.append(coords[index])
			solid.append(corners[index])
	var roof := [a - side + high, b - side + high, b + side + high, a + side + high]
	var across := [Vector2(along, HEADROOM + 1.0), Vector2(far, HEADROOM + 1.0),
		Vector2(far, HEADROOM + 2.0), Vector2(along, HEADROOM + 2.0)]
	for index in [0, 1, 2, 0, 2, 3]:
		lining.append(roof[index])
		lining_uvs.append(across[index])


## A concrete frame around the entrance.
func _portal(at: Vector3, inward: Vector2, half: float) -> void:
	var across := Vector3(-inward.y, 0.0, inward.x)
	var reach := half + TUNNEL_SIDE + 0.8
	for sign_of in [-1.0, 1.0]:
		var foot: Vector3 = at + across * (reach * sign_of)
		_box(foot + Vector3(0, -0.5, 0), foot + Vector3(0, HEADROOM + 1.6, 0), inward, 0.6, 0.8)
	_box(at + Vector3(0, HEADROOM, 0), at + Vector3(0, HEADROOM + 1.6, 0), inward, 0.6,
		reach - 0.8)


## Arrays for the concrete mesh, or [] if there is none.
func concrete_arrays() -> Array:
	if vertices.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uvs
	return arrays


func lining_arrays() -> Array:
	if lining.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = lining
	arrays[Mesh.ARRAY_TEX_UV] = lining_uvs
	return arrays


## The openings to cut in this cell's ground: tunnel pieces where the ground is
## at the height of the tunnel.
func cuts(terrain) -> Array:
	var found: Array = []
	for piece in tunnels:
		var a: Vector3 = piece["a"]
		var b: Vector3 = piece["b"]
		for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var at := a.lerp(b, t)
			var above: float = terrain.height(Vector2(at.x, at.z)) - at.y
			if above > -1.0 and above < HEADROOM + 1.5:
				found.append(piece)
				break
		if found.size() >= MAX_CUTS:
			break
	return found


## Collision triangles of the ground, without those blocking a tunnel mouth.
static func open_ground(faces: PackedVector3Array, openings: Array) -> PackedVector3Array:
	if openings.is_empty():
		return faces
	var start: Vector3 = openings[0]["a"]
	var area := Rect2(start.x, start.z, 0.0, 0.0)
	for piece in openings:
		area = area.expand(Vector2(piece["a"].x, piece["a"].z))
		area = area.expand(Vector2(piece["b"].x, piece["b"].z))
	area = area.grow(30.0)  # Wider than a ground triangle plus half a tunnel.
	var kept := PackedVector3Array()
	for t in range(0, faces.size() - 2, 3):
		var a := faces[t]
		var b := faces[t + 1]
		var c := faces[t + 2]
		var blocked := false
		if area.has_point(Vector2(a.x, a.z)):
			for sample in [a, b, c, (a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5,
					(a + b + c) / 3.0]:
				if inside_tunnel(openings, sample, 0.8):
					blocked = true
					break
		if not blocked:
			kept.append(a)
			kept.append(b)
			kept.append(c)
	return kept


## True if a point is within the space of one of these tunnel pieces.
static func inside_tunnel(pieces: Array, point: Vector3, margin := 0.0) -> bool:
	for piece in pieces:
		var a: Vector3 = piece["a"]
		var b: Vector3 = piece["b"]
		var line := Vector2(b.x - a.x, b.z - a.z)
		var offset := Vector2(point.x - a.x, point.z - a.z)
		var t := offset.dot(line) / maxf(line.length_squared(), 0.0001)
		if t < 0.0 or t > 1.0:
			continue
		var floor_y := lerpf(a.y, b.y, t)
		if offset.distance_to(line * t) < float(piece["half"]) + margin \
				and point.y > floor_y - 1.0 and point.y < floor_y + HEADROOM + 0.5:
			return true
	return false
