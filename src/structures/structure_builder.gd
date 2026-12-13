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
## The bridge barrier: a low concrete kerb with a galvanised steel W-beam rail on posts, like
## the ones on New Zealand motorways. Distances are from the deck edge inwards, and heights
## from the deck. The rail's face is just inside the kerb's, so a car meets the kerb first.
const KERB_WIDTH := 0.6
const KERB_HEIGHT := 0.28
const POST_SPACING := 2.0
const POST_TOP := 0.82
const POST_AT := 0.33
const WALL_AT := 0.62  # Where the invisible crash wall stands.
## The W-beam's cross-section as [distance inwards, height] points.
const W_BEAM: Array = [
	Vector2(0.42, 0.46), Vector2(0.49, 0.51), Vector2(0.49, 0.57), Vector2(0.42, 0.62),
	Vector2(0.49, 0.67), Vector2(0.49, 0.73), Vector2(0.42, 0.78),
]
const KERB_COLOR := Color(0.72, 0.71, 0.68, 0.0)
## Alpha 0.15 is the building shader's "plain, lightly grained" paint.
const STEEL := Color(0.74, 0.77, 0.80, 0.15)
const BOLT := Color(0.34, 0.36, 0.39, 0.15)
const PIER_SPACING := 20.0
## Height inside a tunnel, and the wall gap beside the road.
const HEADROOM := 5.2
const TUNNEL_SIDE := 0.6
## The straight part of a tunnel wall; the arched roof rises from there to HEADROOM.
const WALL_HEIGHT := 3.4
const ARCH_STEPS := 8
## The terrain shader accepts at most this many openings per cell.
const MAX_CUTS := 32
const CONCRETE := Color(0.62, 0.61, 0.58, 0.0)
## Steepest slope believed for an end that joins no loaded road.
const MAX_GRADE := 0.1
## Room wanted under a bridge that crosses a road, and the least that is accepted.
## A bridge that cannot get the least is laid level with the road instead, so that
## nothing ever hangs across a lane.
const CLEARANCE := 4.8
const LEAST_CLEARANCE := 4.2
## Slope of the ramps up to such a bridge, and the steepest they may become.
const RAMP_GRADE := 0.08
const STEEPEST_RAMP := 0.14
## Ramps start up to this far from the road being crossed.
const APPROACH := 75.0
## Gaps under a deck lower than this are filled in with concrete.
const FILL_BELOW := 3.2
const LINE_BUCKET := 50.0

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
var _tint := CONCRETE
var _hit_on := true
var _ground_lines: Array = []  # [a, b, half] of ordinary roads.
## Lines a bridge must clear: [a, b, height at a, height at b]. NAN means ground height.
var _under: Dictionary = {}  # Vector2i -> Array of such lines


static func is_bridge(tags: Dictionary) -> bool:
	return str(tags.get("bridge", "no")) != "no"


static func is_tunnel(kind: String, tags: Dictionary) -> bool:
	return kind != "service" and str(tags.get("tunnel", "no")) in ["yes", "avalanche_protector"]


## The ends of the road tunnels as [point, height]: the raw ground height there, which is what a
## tunnel's floor rests on (see _levels). Roads that meet a mouth are brought to the same height.
static func tunnel_mouths(special: Array, local, terrain) -> Array:
	var found: Array = []
	for feature in special:
		if not is_tunnel(feature["kind"], feature["tags"]):
			continue
		var coords: PackedFloat64Array = feature["coords"]
		var ids: PackedInt64Array = feature["node_ids"]
		if ids.size() < 2 or ids.size() * 2 != coords.size():
			continue
		for end: int in [0, ids.size() - 1]:
			var world: Vector3 = local.to_world(coords[end * 2], coords[end * 2 + 1])
			var at := Vector2(world.x, world.z)
			found.append([at, terrain.natural(at)])
	return found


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


## The mapped bridge is often only the span itself, with the slopes up to it left to
## the ground, which the elevation data is too coarse to show. For a bridge that crosses
## a road, this turns the nearby stretch of the joining roads into ramps of the bridge.
## Ramps stop at the first junction. Returns [ordinary, special] like split().
## "rail" is the railway's ground track ({ "points", "width" } like road ways): a bridge over it
## is raised and given ramps just as over a road.
static func add_ramps(ordinary: Array, special: Array, local, rail: Array = []) -> Array:
	var roads: Array = ordinary.duplicate()
	var raised: Array = special.duplicate()
	var users: Dictionary = {}  # node id -> indices into "roads"
	var lines: Dictionary = {}  # Vector2i -> [[a, b, id a, id b], ...]
	for number in roads.size():
		var ids: PackedInt64Array = roads[number]["node_ids"]
		var points := _points_of(roads[number], local)
		if points.size() != ids.size():
			continue
		for i in ids.size():
			if not users.has(ids[i]):
				users[ids[i]] = []
			users[ids[i]].append(number)
		if not Rules.is_surface_road(roads[number]["tags"]):
			continue
		for i in range(1, ids.size()):
			_file(lines, points[i - 1], points[i], [points[i - 1], points[i]])
	for track in rail:
		var along: PackedVector2Array = track["points"]
		for i in range(1, along.size()):
			_file(lines, along[i - 1], along[i], [along[i - 1], along[i]])
	var bridges: Array = []
	for feature in special:
		if not is_tunnel(feature["kind"], feature["tags"]):
			var points := _points_of(feature, local)
			if points.size() == (feature["node_ids"] as PackedInt64Array).size():
				bridges.append({"ids": feature["node_ids"], "points": points})
	var made := 0
	for chain in _chains(bridges):
		var crossings := PackedVector2Array()
		var uses: Dictionary = {}
		var at: Dictionary = {}
		for way in chain["ways"]:
			var ids: PackedInt64Array = way["ids"]
			var points: PackedVector2Array = way["points"]
			for i in ids.size():
				at[ids[i]] = points[i]
				uses[ids[i]] = int(uses.get(ids[i], 0)) \
					+ (1 if i == 0 or i == ids.size() - 1 else 2)
			for i in range(1, ids.size()):
				for line in _near(lines, points[i - 1], points[i]):
					var hit = _crossing(points[i - 1], points[i], line[0], line[1])
					if hit != null:
						crossings.append(hit)
		if crossings.is_empty():
			continue
		for end in uses:
			if uses[end] != 1 or not users.has(end):
				continue
			var nearest := INF
			for hit in crossings:
				nearest = minf(nearest, (at[end] as Vector2).distance_to(hit))
			var wanted := APPROACH - nearest
			var node: int = end
			# Follow the joining road away from the bridge, one way at a time.
			while wanted > 1.0 and users.get(node, []).size() == 1:
				var number: int = users[node][0]
				var joining: Dictionary = roads[number]
				var ids: PackedInt64Array = joining["node_ids"]
				var coords: PackedFloat64Array = joining["coords"]
				if ids.size() < 2 or (ids[0] != node and ids[ids.size() - 1] != node):
					break
				var order := range(ids.size())
				if ids[0] != node:
					order.reverse()
				var points := _points_of(joining, local)
				var taken_ids := PackedInt64Array([node])
				var taken := PackedFloat64Array([coords[order[0] * 2], coords[order[0] * 2 + 1]])
				var rest_ids := PackedInt64Array()
				var rest := PackedFloat64Array()
				var cut := -1  # Place in "order" where the remaining road begins.
				for k in range(1, order.size()):
					var from: int = order[k - 1]
					var to: int = order[k]
					var length := points[from].distance_to(points[to])
					if length > wanted + 1.0:
						# Part of the road along: a new point where the ramp ends.
						made += 1
						var fresh: int = -made - absi(hash([node, number])) * 1000
						var t := wanted / length
						var lat := lerpf(coords[from * 2], coords[to * 2], t)
						var lon := lerpf(coords[from * 2 + 1], coords[to * 2 + 1], t)
						taken_ids.append(fresh)
						taken.append_array(PackedFloat64Array([lat, lon]))
						rest_ids.append(fresh)
						rest.append_array(PackedFloat64Array([lat, lon]))
						users[fresh] = [number]
						cut = k
						wanted = 0.0
						break
					taken_ids.append(ids[to])
					taken.append_array(PackedFloat64Array([coords[to * 2], coords[to * 2 + 1]]))
					wanted -= length
					if k < order.size() - 1 and (users[ids[to]].size() > 1 or wanted <= 1.0):
						rest_ids.append(ids[to])
						rest.append_array(PackedFloat64Array([coords[to * 2], coords[to * 2 + 1]]))
						cut = k + 1
						wanted = 0.0
						break
				var ramp: Dictionary = joining.duplicate()
				var tags: Dictionary = (joining["tags"] as Dictionary).duplicate()
				tags["bridge"] = "yes"
				ramp["tags"] = tags
				ramp["node_ids"] = taken_ids
				ramp["coords"] = taken
				raised.append(ramp)
				if cut >= 0:
					for k in range(cut, order.size()):
						rest_ids.append(ids[order[k]])
						rest.append_array(PackedFloat64Array(
							[coords[order[k] * 2], coords[order[k] * 2 + 1]]))
				var far: int = taken_ids[taken_ids.size() - 1]
				for id in taken_ids:
					if users.has(id) and not rest_ids.has(id):
						users[id].erase(number)
				var remains: Dictionary = joining.duplicate()
				# Keep the original direction, so that one-way streets stay right.
				if ids[0] != node and rest_ids.size() > 1:
					rest_ids.reverse()
					var turned := PackedFloat64Array()
					for k in range(rest_ids.size() - 1, -1, -1):
						turned.append_array(PackedFloat64Array([rest[k * 2], rest[k * 2 + 1]]))
					rest = turned
				remains["node_ids"] = rest_ids
				remains["coords"] = rest
				roads[number] = remains
				node = far
	var kept: Array = roads.filter(func(joining: Dictionary) -> bool:
		return (joining["node_ids"] as PackedInt64Array).size() != 0 \
			or (joining["coords"] as PackedFloat64Array).size() != 0)
	return [kept, raised]


## The first and last "reach" metres of each tunnel, as ways, for buildings to open a passage
## where a tunnel mouth lies inside one. (Further in, the tunnel is under a hill and must not
## put holes in the houses above it.)
static func portal_ways(special: Array, local, reach := 60.0) -> Array:
	var found: Array = []
	for feature in special:
		if not is_tunnel(feature["kind"], feature["tags"]):
			continue
		var points := _points_of(feature, local)
		if points.size() < 2:
			continue
		var width: float = Rules.width_for(feature["kind"], feature["tags"])
		for backwards in [false, true]:
			var line := PackedVector2Array()
			var travelled := 0.0
			var count := points.size()
			for k in count:
				var at := points[count - 1 - k] if backwards else points[k]
				if k > 0:
					var before := points[count - k] if backwards else points[k - 1]
					var step := before.distance_to(at)
					if travelled + step > reach:
						line.append(before.lerp(at, (reach - travelled) / maxf(step, 0.0001)))
						break
					travelled += step
				line.append(at)
			if line.size() >= 2:
				found.append({"points": line, "kind": feature["kind"], "tags": feature["tags"],
					"width": width, "name": feature["name"]})
	return found


static func _points_of(feature: Dictionary, local) -> PackedVector2Array:
	var coords: PackedFloat64Array = feature["coords"]
	var points := PackedVector2Array()
	for i in range(0, coords.size() - 1, 2):
		var world: Vector3 = local.to_world(coords[i], coords[i + 1])
		points.append(Vector2(world.x, world.z))
	return points


static func _file(buckets: Dictionary, a: Vector2, b: Vector2, entry: Array) -> void:
	var low := a.min(b) / LINE_BUCKET
	var high := a.max(b) / LINE_BUCKET
	# Only the part of the map near this cell matters.
	for x in range(maxi(floori(low.x), -40), mini(floori(high.x), 60) + 1):
		for y in range(maxi(floori(low.y), -40), mini(floori(high.y), 60) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(entry)


static func _near(buckets: Dictionary, a: Vector2, b: Vector2) -> Array:
	var low := a.min(b) / LINE_BUCKET
	var high := a.max(b) / LINE_BUCKET
	var found: Array = []
	for x in range(floori(low.x), floori(high.x) + 1):
		for y in range(floori(low.y), floori(high.y) + 1):
			found.append_array(buckets.get(Vector2i(x, y), []))
	return found


## Where segment pq passes over segment ab, or null. Meeting at a shared point is a
## junction, not a crossing.
static func _crossing(p: Vector2, q: Vector2, a: Vector2, b: Vector2):
	var hit = Geometry2D.segment_intersects_segment(p, q, a, b)
	if hit == null:
		return null
	var at: Vector2 = hit
	if (at.distance_to(p) < 0.6 or at.distance_to(q) < 0.6) \
			and (at.distance_to(a) < 0.6 or at.distance_to(b) < 0.6):
		return null
	return at


## "terrain" is the cell's HeightGrid, already levelled for the ordinary roads.
## Only pieces centred inside "bounds" are drawn.
## "rail" is the railway's ground track, which a bridge has to clear like a road.
func build(special: Array, ordinary: Array, local, terrain, bounds: Rect2,
		rail: Array = []) -> void:
	for track in rail:
		var along: PackedVector2Array = track["points"]
		for i in range(1, along.size()):
			_ground_lines.append([along[i - 1], along[i], float(track["width"]) * 0.5])
			_file(_under, along[i - 1], along[i],
				[along[i - 1], along[i], float(track["width"]) * 0.5, NAN])
	for way in ordinary:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			_ground_lines.append([points[i - 1], points[i], float(way["width"]) * 0.5])
			_file(_under, points[i - 1], points[i],
				[points[i - 1], points[i], float(way["width"]) * 0.5, NAN])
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
		var chains := _chains(ways)
		if not tunnel:
			# Lowest first, so that a higher bridge can also clear a lower one.
			chains.sort_custom(func(first: Dictionary, second: Dictionary) -> bool:
				return _layer(first) < _layer(second))
		for chain in chains:
			_build_chain(chain, touching, terrain, bounds, tunnel)


static func _layer(chain: Dictionary) -> int:
	var layer := 1
	for way in chain["ways"]:
		layer = maxi(layer, str(way["tags"].get("layer", "1")).to_int())
	return layer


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
	var levels := _levels(positions, uses, touching, terrain, tunnel)
	if levels.is_empty():
		return

	# Cut into short pieces first: each end of a piece is a point with a height.
	var steps: Array = []  # [key a, key b, p, q, half deck width]
	var heights: Dictionary = {}
	var fixed: Dictionary = {}  # key -> height where the structure meets the ground
	for way in chain["ways"]:
		var ids: PackedInt64Array = way["ids"]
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
				var key_a := [ids[i - 1], ids[i], k] if k > 0 else [ids[i - 1]]
				var key_b := [ids[i - 1], ids[i], k + 1] if k + 1 < pieces else [ids[i]]
				var p := from.lerp(to, t0)
				var q := from.lerp(to, t1)
				heights[key_a] = lerpf(levels[ids[i - 1]], levels[ids[i]], t0)
				heights[key_b] = lerpf(levels[ids[i - 1]], levels[ids[i]], t1)
				if not tunnel:
					# A deck never dips into the ground.
					heights[key_a] = maxf(heights[key_a], terrain.height(p))
					heights[key_b] = maxf(heights[key_b], terrain.height(q))
				steps.append([key_a, key_b, p, q, float(way["half"]) + SHOULDER])
	if not tunnel:
		for id in positions:
			if touching.has(id) or uses[id] == 1:
				fixed[[id]] = levels[id]
		var joins := PackedVector2Array()  # Where the structure meets ordinary ground.
		for id in positions:
			if fixed.has([id]):
				joins.append(positions[id])
		_clear_roads(steps, heights, fixed, terrain)
		_clear_beside(steps, heights, fixed, joins, terrain)
		var layer := _layer(chain)
		for step_of in steps:
			# Remembered with its layer, for higher bridges that pass over this one.
			_file(_under, step_of[2], step_of[3], [step_of[2], step_of[3],
				heights[step_of[0]], heights[step_of[1]], layer])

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
				var key_a := [ids[i - 1], ids[i], k] if k > 0 else [ids[i - 1]]
				var key_b := [ids[i - 1], ids[i], k + 1] if k + 1 < pieces else [ids[i]]
				var a := Vector3(p.x, heights[key_a], p.y)
				var b := Vector3(q.x, heights[key_b], q.y)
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


## Raises a bridge so that roads fit under it, with ramps down to its ends. Where
## that is not possible the deck is laid level with the road, like a junction.
func _clear_roads(steps: Array, heights: Dictionary, fixed: Dictionary, terrain,
		beside: Array = []) -> void:
	# [step number, share along it, height of what is underneath]
	var found: Array = beside.duplicate()
	for number in steps.size():
		var p: Vector2 = steps[number][2]
		var q: Vector2 = steps[number][3]
		for line in _near(_under, p, q):
			var hit = _crossing(p, q, line[0], line[1])
			if hit == null:
				continue
			var at: Vector2 = hit
			var below: float = terrain.road_height(at)
			if line.size() > 4:
				var run: float = (line[0] as Vector2).distance_to(line[1])
				below = lerpf(line[2], line[3],
					(line[0] as Vector2).distance_to(at) / maxf(run, 0.01))
			found.append([number, p.distance_to(at) / maxf(p.distance_to(q), 0.01), below])
	if found.is_empty():
		return
	var level: Dictionary = {}  # Places in "found" that are laid flat.
	var base: Dictionary = heights.duplicate()
	for attempt in 12:
		var want: Dictionary = {}
		var cap: Dictionary = fixed.duplicate()
		for n in found.size():
			var step_of: Array = steps[found[n][0]]
			for key in [step_of[0], step_of[1]]:
				if level.has(n):
					cap[key] = minf(cap.get(key, INF), found[n][2])
				else:
					var need: float = found[n][2] + DECK_THICKNESS + CLEARANCE
					want[key] = maxf(want.get(key, -INF), need)
		# Spread both limits along the bridge, as slopes.
		var changed := true
		var rounds := 0
		while changed and rounds < 200:
			changed = false
			rounds += 1
			for n in steps.size():
				var step_of: Array = steps[n if rounds % 2 == 1 else steps.size() - 1 - n]
				var run: float = (step_of[2] as Vector2).distance_to(step_of[3])
				for pair in [[step_of[0], step_of[1]], [step_of[1], step_of[0]]]:
					var wanted: float = want.get(pair[0], -INF) - RAMP_GRADE * run
					if wanted > want.get(pair[1], -INF) + 0.001:
						want[pair[1]] = wanted
						changed = true
					var limit: float = cap.get(pair[0], INF) + STEEPEST_RAMP * run
					if limit < cap.get(pair[1], INF) - 0.001:
						cap[pair[1]] = limit
						changed = true
		for key in base:
			heights[key] = minf(maxf(base[key], want.get(key, -INF)), cap.get(key, INF))
		var flattened := false
		for n in found.size():
			if level.has(n):
				continue
			var step_of: Array = steps[found[n][0]]
			var deck: float = lerpf(heights[step_of[0]], heights[step_of[1]], found[n][1])
			if deck - DECK_THICKNESS - float(found[n][2]) < LEAST_CLEARANCE:
				level[n] = true
				flattened = true
		if not flattened:
			break


## A deck can also hang over a road it never crosses, running along one edge of it.
## Those places are treated like crossings: high enough to pass under, or level with it.
func _clear_beside(steps: Array, heights: Dictionary, fixed: Dictionary,
		joins: PackedVector2Array, terrain) -> void:
	var beside: Array = []
	for number in steps.size():
		var p: Vector2 = steps[number][2]
		var q: Vector2 = steps[number][3]
		var half: float = steps[number][4]
		for share in [0.1, 0.5, 0.9]:
			var spot := p.lerp(q, share)
			var deck: float = lerpf(heights[steps[number][0]], heights[steps[number][1]], share)
			var margin := Vector2.ONE * 16.0
			for line in _near(_under, spot - margin, spot + margin):
				if line.size() > 4:
					continue  # Another bridge.
				var closest := Geometry2D.get_closest_point_to_segment(spot, line[0], line[1])
				var reach: float = half + float(line[2]) - 1.0
				if spot.distance_to(closest) >= reach:
					continue
				# Where the deck leaves the road it joins, the two overlap by design.
				var joining := false
				for join in joins:
					joining = joining or spot.distance_to(join) < reach + 8.0
				var below: float = terrain.road_height(closest)
				if joining or deck - below < 0.3 or deck - DECK_THICKNESS - below >= LEAST_CLEARANCE:
					continue
				beside.append([number, share, below])
	if not beside.is_empty():
		_clear_roads(steps, heights, fixed, terrain, beside)


## Heights of a structure's points: fixed where its ends meet the ground, with
## even slopes between. Returns {} if no end is known.
static func _levels(positions: Dictionary, uses: Dictionary, touching: Dictionary,
		terrain, tunnel := false) -> Dictionary:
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
	if anchors.is_empty():
		return {}
	return _spread(positions, anchors)


## Heights for all points: the anchors as given, the rest weighted by distance to them.
static func _spread(positions: Dictionary, anchors: Dictionary) -> Dictionary:
	var levels: Dictionary = {}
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
	_fill_under(a, b, side, terrain)
	var down := Vector3(0.0, -DECK_THICKNESS, 0.0)
	_face([a - side + down, b - side + down, b + side + down, a + side + down], false)
	for edge in [side, -side]:
		var start: Vector3 = a + edge
		var finish: Vector3 = b + edge
		_face([start + down, finish + down, finish, start], false)
		# No parapet across a road that meets or passes through at this level.
		if not _crosses_road(start, finish, terrain) and not _over_road(start, finish, terrain):
			_barrier(start, finish, -edge.normalized())


## The bridge barrier along one deck edge, from start to finish. "inward" points from the edge
## towards the middle of the road.
func _barrier(start: Vector3, finish: Vector3, inward: Vector3) -> void:
	var up := Vector3.UP
	# The invisible wall a car crashes into, standing just in front of the kerb.
	var wall_start := start + inward * WALL_AT
	var wall_finish := finish + inward * WALL_AT
	var top := Vector3(0.0, PARAPET * 0.9, 0.0)
	for index in [0, 1, 2, 0, 2, 3]:
		solid.append([wall_start, wall_finish, wall_finish + top, wall_start + top][index])
	_hit_on = false
	# The concrete kerb: a top and a face towards the road.
	_tint = KERB_COLOR
	var kerb_up := up * KERB_HEIGHT
	var across := inward * KERB_WIDTH
	_quad([start + kerb_up, finish + kerb_up, finish + across + kerb_up, start + across + kerb_up], up)
	_quad([start + across, finish + across, finish + across + kerb_up, start + across + kerb_up], inward)
	# The W-beam: one strip along the edge for each side of its profile.
	_tint = STEEL
	for i in W_BEAM.size() - 1:
		var p: Vector2 = W_BEAM[i]
		var q: Vector2 = W_BEAM[i + 1]
		var corners := [
			start + inward * p.x + up * p.y, finish + inward * p.x + up * p.y,
			finish + inward * q.x + up * q.y, start + inward * q.x + up * q.y]
		_quad(corners, inward)
	# Posts, with a dark bolt where each holds the rail.
	var length := start.distance_to(finish)
	var count := maxi(int(ceil(length / POST_SPACING)), 1)
	var ahead := Vector2(finish.x - start.x, finish.z - start.z).normalized()
	for n in count:
		var at := start.lerp(finish, (float(n) + 0.5) / float(count))
		var foot := at + inward * POST_AT + up * KERB_HEIGHT
		_tint = STEEL
		_box(foot, Vector3(foot.x, at.y + POST_TOP, foot.z), ahead, 0.075, 0.05)
		_tint = BOLT
		for height: float in [0.54, 0.70]:
			var bolt: Vector3 = at + inward * 0.495 + up * height
			_box(bolt - up * 0.03, bolt + up * 0.03, ahead, 0.03, 0.02)
	_tint = CONCRETE
	_hit_on = true


## One flat face of the barrier, wound so it faces "toward".
func _quad(corners: Array, toward: Vector3) -> void:
	var normal: Vector3 = (corners[1] - corners[0]).cross(corners[3] - corners[0])
	if normal.dot(toward) < 0.0:
		corners = [corners[0], corners[3], corners[2], corners[1]]
	_face(corners, false)


## Solid sides under the low end of a ramp, so the deck does not seem to hover.
func _fill_under(a: Vector3, b: Vector3, side: Vector3, terrain) -> void:
	var middle := Vector2(a.x + b.x, a.z + b.z) * 0.5
	var rise: float = (a.y + b.y) * 0.5 - terrain.road_height(middle)
	if rise < 0.7 or rise > FILL_BELOW:
		return
	for edge in [side, -side]:
		var start: Vector3 = a + edge
		var finish: Vector3 = b + edge
		if _crosses_road(start, finish, terrain) or _over_road(start, finish, terrain):
			continue
		var low_start := Vector3(start.x, minf(terrain.height(Vector2(start.x, start.z)) - 0.3,
			start.y - DECK_THICKNESS), start.z)
		var low_finish := Vector3(finish.x, minf(terrain.height(Vector2(finish.x, finish.z)) - 0.3,
			finish.y - DECK_THICKNESS), finish.z)
		var down := Vector3(0.0, -DECK_THICKNESS, 0.0)
		_face([low_start, low_finish, finish + down, start + down], true)


## True if part of this line stands on an ordinary road at about the same height or
## above it, where a wall would be in the way of traffic.
func _over_road(a: Vector3, b: Vector3, terrain) -> bool:
	for share in [0.1, 0.5, 0.9]:
		var at := a.lerp(b, share)
		var spot := Vector2(at.x, at.z)
		var margin := Vector2.ONE * 16.0
		for line in _near(_under, spot - margin, spot + margin):
			if line.size() > 4:
				continue
			var closest := Geometry2D.get_closest_point_to_segment(spot, line[0], line[1])
			var rise: float = at.y - float(terrain.road_height(closest))
			if spot.distance_to(closest) < float(line[2]) - 0.2 and rise > -1.0 \
					and rise < LEAST_CLEARANCE:
				return true
	return false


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
				point, line[0], line[1])) < line[2] + maxf(half * 0.35, 0.7) + 1.2:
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
		colors.append(_tint)
		uvs.append(Vector2.ZERO)
		if can_hit and _hit_on:
			solid.append(corners[index])


func _tunnel_piece(a: Vector3, b: Vector3, half: float, along: float, terrain) -> void:
	road.append_array(_quad_strip(a, b, half + TUNNEL_SIDE, 0.02))
	var side := _side(a, b) * (half + TUNNEL_SIDE)
	var low := Vector3(0.0, -0.3, 0.0)
	var high := Vector3(0.0, WALL_HEIGHT, 0.0)
	var far := along + a.distance_to(b)
	for edge in [side, -side]:
		# Never wall off a road that crosses at this level.
		if _crosses_road(a + edge, b + edge, terrain):
			continue
		var corners := [a + edge + low, b + edge + low, b + edge + high, a + edge + high]
		var coords := [Vector2(along, -0.3), Vector2(far, -0.3),
			Vector2(far, WALL_HEIGHT), Vector2(along, WALL_HEIGHT)]
		for index in [0, 1, 2, 0, 2, 3]:
			lining.append(corners[index])
			lining_uvs.append(coords[index])
			solid.append(corners[index])
	# The roof is an arch: it springs from the top of the walls and rises to the full headroom
	# in the middle. The UV runs 6.2 to 7.2 across it, which the lining shader draws as roof,
	# with the lamps along the middle.
	var rise := HEADROOM - WALL_HEIGHT
	for k in ARCH_STEPS:
		var from_x := -1.0 + 2.0 * float(k) / ARCH_STEPS
		var to_x := -1.0 + 2.0 * float(k + 1) / ARCH_STEPS
		var from_up := Vector3(0.0, WALL_HEIGHT + rise * sqrt(maxf(1.0 - from_x * from_x, 0.0)), 0.0)
		var to_up := Vector3(0.0, WALL_HEIGHT + rise * sqrt(maxf(1.0 - to_x * to_x, 0.0)), 0.0)
		var panel := [a + side * from_x + from_up, b + side * from_x + from_up,
			b + side * to_x + to_up, a + side * to_x + to_up]
		var v_from := 6.2 + 0.5 * (from_x + 1.0)
		var v_to := 6.2 + 0.5 * (to_x + 1.0)
		var across := [Vector2(along, v_from), Vector2(far, v_from), Vector2(far, v_to),
			Vector2(along, v_to)]
		for index in [0, 1, 2, 0, 2, 3]:
			lining.append(panel[index])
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
