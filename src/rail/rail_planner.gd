extends RefCounted
## Turns the railway of one map cell into geometry. Called by ChunkBuilder on a worker
## thread, so nothing here may touch the scene tree. Positions are metres from the cell's
## corner (the subtraction is made in 64-bit numbers).
##
## Drawn from real data only: track, bridges and tunnels where the data says so, level
## crossings, mapped platforms, station name boards, mapped signals and points. Nothing is
## invented, with two plain exceptions that are marked in docs/RAIL.md: the posts of
## crossing signs, and the sleepers/ballast, which are standard NZ dimensions.
## One mesh with vertex colours comes out, plus collision for the ballast and platforms.

const Network = preload("res://src/rail/rail_network.gd")

const GAUGE_HALF := 0.567  # Rail centres 1.134 m apart: NZ's 1067 mm gauge plus the rail head.
const HEAD_HALF := 0.035
const BED := 0.28  # Ballast top above the ground.
const SLEEPER_THICK := 0.12
const RAIL_HEIGHT := 0.16
const SLEEPER_STEP := 0.6
const SLEEPER_HALF := 1.25
const SLEEPER_DEPTH := 0.13  # Half the sleeper's width along the track.
const BALLAST_TOP := 1.75
const BALLAST_TOE := 2.7
const STEP := 3.0  # Distance between samples along the track.
const MAST_STEP := 54.0
const PIER_STEP := 14.0
const LEVEL_WIDTH := 6.0  # Width the ground is levelled to.
const PLATFORM_HEIGHT := 1.46  # Above the ground beside the track.

const STEEL := Color(0.42, 0.39, 0.37)
const CONCRETE_SLEEPER := Color(0.52, 0.5, 0.48)
const TIMBER_SLEEPER := Color(0.26, 0.19, 0.13)
const BALLAST := Color(0.4, 0.38, 0.36)
const BRIDGE_STEEL := Color(0.33, 0.37, 0.4)
const CONCRETE := Color(0.62, 0.61, 0.58)
const TUNNEL_LINING := Color(0.3, 0.3, 0.32)
## Height of the tunnel roof above the rail, plus a metre of earth over it.
const TUNNEL_COVER := 6.5
const PANEL := Color(0.3, 0.3, 0.32)
const MAST := Color(0.5, 0.5, 0.5)
const WIRE := Color(0.12, 0.12, 0.12)

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var solid := PackedVector3Array()
## Station name boards: { "position": Vector3, "yaw": float, "text": String }.
var labels: Array = []
## Level crossings that have lights or barriers, which the game animates:
## { "index": crossing number, "lamps_a"/"lamps_b": triangles of the two flashing groups,
##   "arms": [{ "pivot": Vector3, "direction": Vector3 }] }.
var crossings: Array = []

## Road centre lines of the cell as { "points": PackedVector2Array, "width": float }, in the
## cell's own coordinates. Set before plan(); crossing posts are placed beside these roads.
var roads: Array = []

var _net
var _cell := Vector2i.ZERO
var _cx := 0.0
var _cy := 0.0
var _inside := Rect2(0.0, 0.0, Network.CELL, Network.CELL)
var _terrain
var _frame
var _sampler
var _spots := PackedVector2Array()  # Level crossings near the cell.
var _tunnel_section := PackedVector2Array()


func _init() -> void:
	# Cross-section of a tunnel: side walls, then an arch. (across, up from the rail bed)
	_tunnel_section.append(Vector2(-2.7, -0.3))
	_tunnel_section.append(Vector2(-2.7, 1.8))
	for step in range(1, 8):
		var angle := PI - PI * float(step) / 8.0
		_tunnel_section.append(Vector2(2.7 * cos(angle), 1.8 + 2.7 * sin(angle)))
	_tunnel_section.append(Vector2(2.7, 1.8))
	_tunnel_section.append(Vector2(2.7, -0.3))


func is_empty() -> bool:
	return vertices.is_empty()


func result() -> Dictionary:
	return {"vertices": vertices, "normals": normals, "colors": colors, "solid": solid,
		"labels": labels, "crossings": crossings}


## Centre lines the terrain must be levelled along, as { "points", "width" } like road ways.
## Bridges and tunnels are left out: they cross the ground rather than lie on it.
static func ground_ways(network, cell: Vector2i) -> Array:
	var ways: Array = []
	var corner_x := cell.x * Network.CELL
	var corner_y := cell.y * Network.CELL
	var reach := Rect2(-700.0, -700.0, Network.CELL + 1400.0, Network.CELL + 1400.0)
	for number: int in network.edges_for_cell(cell):
		var way: Dictionary = network.way_of(number)
		if bool(way.get("bridge", false)) or bool(way.get("tunnel", false)):
			continue
		var xy: PackedFloat64Array = network.edges[number]["xy"]
		var run := PackedVector2Array()
		for i in range(0, xy.size() - 3, 2):
			var a := Vector2(xy[i] - corner_x, xy[i + 1] - corner_y)
			var b := Vector2(xy[i + 2] - corner_x, xy[i + 3] - corner_y)
			if reach.intersects(Rect2(a.min(b), (a.max(b) - a.min(b)))):
				if run.is_empty():
					run.append(a)
				run.append(b)
			elif not run.is_empty():
				ways.append({"points": run, "width": LEVEL_WIDTH})
				run = PackedVector2Array()
		if not run.is_empty():
			ways.append({"points": run, "width": LEVEL_WIDTH})
	return ways


## Builds the cell. "sampler" gives raw elevation for the ends of bridges and tunnels
## (it may be null on flat ground).
func plan(network, cell: Vector2i, terrain, frame, sampler) -> void:
	_net = network
	_cell = cell
	_cx = cell.x * Network.CELL
	_cy = cell.y * Network.CELL
	_terrain = terrain
	_frame = frame
	_sampler = sampler
	for index: int in network.crossings_near(cell, 12.0):
		var spot: Dictionary = network.crossings[index]
		_spots.append(Vector2(float(spot["x"]) - _cx, float(spot["y"]) - _cy))
	for number: int in network.edges_for_cell(cell):
		_edge(number)
	_platforms()
	_stations()
	_signals()
	_switches()
	_crossing_signs()


# ---------------------------------------------------------------- track

func _local(xy: PackedFloat64Array, point: int) -> Vector2:
	return Vector2(xy[point * 2] - _cx, xy[point * 2 + 1] - _cy)


func _touches(xy: PackedFloat64Array, segment: int, area: Rect2) -> bool:
	var a := _local(xy, segment)
	var b := _local(xy, segment + 1)
	return area.intersects(Rect2(a.min(b), a.max(b) - a.min(b)))


func _edge(number: int) -> void:
	var data: Dictionary = _net.edges[number]
	var xy: PackedFloat64Array = data["xy"]
	@warning_ignore("integer_division")
	var count := xy.size() / 2
	var area := _inside.grow(20.0)
	var i := 0
	while i < count - 1:
		if not _touches(xy, i, area):
			i += 1
			continue
		var first := i
		while i < count - 1 and _touches(xy, i, area):
			i += 1
		_run(number, first, i)


## Builds the points first..last of an edge (segments first .. last-1).
func _run(number: int, first: int, last: int) -> void:
	var data: Dictionary = _net.edges[number]
	var way: Dictionary = _net.ways[int(data["way"])]
	var xy: PackedFloat64Array = data["xy"]
	var cum: PackedFloat64Array = data["cum"]
	var length := float(data["length"])
	var bridge := bool(way.get("bridge", false))
	var tunnel := bool(way.get("tunnel", false))
	var timber: bool = str(way.get("kind", "main")) != "main"
	var electrified := bool(way.get("electrified", false)) and not tunnel

	# Samples along the track.
	var P := PackedVector2Array()
	var D := PackedFloat64Array()
	for k in range(first, last):
		var a := _local(xy, k)
		var b := _local(xy, k + 1)
		var pieces := maxi(1, ceili(a.distance_to(b) / STEP))
		for j in pieces:
			var t := float(j) / float(pieces)
			P.append(a.lerp(b, t))
			D.append(cum[k] + (cum[k + 1] - cum[k]) * t)
	P.append(_local(xy, last))
	D.append(cum[last])
	var n := P.size()

	var T := PackedVector2Array()
	T.resize(n)
	for s in n:
		var direction := Vector2.ZERO
		if s > 0:
			direction += (P[s] - P[s - 1]).normalized()
		if s < n - 1:
			direction += (P[s + 1] - P[s]).normalized()
		T[s] = direction.normalized() if direction.length() > 0.001 else Vector2.RIGHT

	var H := _heights(P, D, length, bridge or tunnel, xy, tunnel)
	var K := PackedFloat32Array()
	K.resize(n)
	for s in n:
		K[s] = _crossing_factor(P[s])

	for s in n - 1:
		if not _inside.has_point(P[s]):
			continue
		_segment(P[s], P[s + 1], T[s], T[s + 1], H[s], H[s + 1], K[s], K[s + 1], D[s], D[s + 1],
			bridge, tunnel, timber, electrified, number, s == 0 and first == 0,
			s == n - 2 and last == count_points(xy) - 1, s)


static func count_points(xy: PackedFloat64Array) -> int:
	@warning_ignore("integer_division")
	return xy.size() / 2


## Track height at every sample: ground levelled along the track, or a straight grade
## between the ends of a bridge or tunnel.
func _heights(P: PackedVector2Array, D: PackedFloat64Array, length: float, structure: bool,
		xy: PackedFloat64Array, tunnel := false) -> PackedFloat32Array:
	var H := PackedFloat32Array()
	H.resize(P.size())
	if _terrain.flat:
		return H  # Flat world: everything at zero.
	for s in P.size():
		H[s] = _terrain.road_height(P[s])
	if not structure:
		return H
	var start := _raw(xy[0], xy[1])
	var end := _raw(xy[xy.size() - 2], xy[xy.size() - 1])
	if is_nan(start) or is_nan(end):
		return H  # No elevation for the ends: keep the ground height.
	for s in P.size():
		H[s] = lerpf(start, end, clampf(D[s] / length, 0.0, 1.0))
	if tunnel:
		_bury(H, P, D, length)
	return H


## How far a tunnel track must be lowered where the ground above it is "surface" and the
## straight grade between its mouths would put the rail at "rail": its roof keeps a metre
## of earth over it, easing to nothing at the mouths. The trains use the same rule.
static func tunnel_drop(surface: float, rail: float, from_mouth: float) -> float:
	var fade := smoothstep(5.0, 70.0, from_mouth)
	return maxf(rail + TUNNEL_COVER - surface, 0.0) * fade


## A tunnel stays under the ground (see tunnel_drop).
func _bury(H: PackedFloat32Array, P: PackedVector2Array, D: PackedFloat64Array,
		length: float) -> void:
	for s in P.size():
		H[s] -= tunnel_drop(_terrain.height(P[s]), H[s], minf(D[s], length - D[s]))


func _raw(x: float, y: float) -> float:
	if _sampler == null:
		return NAN
	var geo: PackedFloat64Array = _frame.from_grid(x, y)
	var value: float = _sampler.height(geo[0], geo[1])
	return NAN if is_nan(value) else maxf(value, 0.0)


## 0 on ordinary track, 1 on a level crossing, easing between over 4 m.
func _crossing_factor(point: Vector2) -> float:
	var best := 7.0
	for spot in _spots:
		best = minf(best, point.distance_to(spot))
	return 1.0 - smoothstep(3.2, 7.0, best)


func _segment(p0: Vector2, p1: Vector2, t0: Vector2, t1: Vector2, h0: float, h1: float,
		k0: float, k1: float, d0: float, d1: float, bridge: bool, tunnel: bool, timber: bool,
		electrified: bool, number: int, at_start: bool, at_end: bool, _sample: int) -> void:
	var n0 := Vector2(-t0.y, t0.x)
	var n1 := Vector2(-t1.y, t1.x)
	var bed0 := lerpf(BED, 0.03, k0)
	var bed1 := lerpf(BED, 0.03, k1)
	var top0 := h0 + bed0
	var top1 := h1 + bed1
	var sleeper0 := top0 + SLEEPER_THICK * (1.0 - k0)
	var sleeper1 := top1 + SLEEPER_THICK * (1.0 - k1)
	var on_road := k0 > 0.5 or k1 > 0.5
	var toe := 1.9 if bridge else BALLAST_TOE
	var up := Vector3.UP

	# Ballast bed.
	if not on_road:
		var tl0 := _v(p0 + n0 * BALLAST_TOP, top0)
		var tr0 := _v(p0 - n0 * BALLAST_TOP, top0)
		var tl1 := _v(p1 + n1 * BALLAST_TOP, top1)
		var tr1 := _v(p1 - n1 * BALLAST_TOP, top1)
		_quad(tl0, tr0, tr1, tl1, up, BALLAST, true)
		var bl0 := _v(p0 + n0 * toe, h0 - 0.1)
		var br0 := _v(p0 - n0 * toe, h0 - 0.1)
		var bl1 := _v(p1 + n1 * toe, h1 - 0.1)
		var br1 := _v(p1 - n1 * toe, h1 - 0.1)
		var left := (Vector3(n0.x, 0.0, n0.y) * 0.5 + up).normalized()
		var right := (Vector3(-n0.x, 0.0, -n0.y) * 0.5 + up).normalized()
		_quad(bl0, tl0, tl1, bl1, left, BALLAST, true)
		_quad(tr0, br0, br1, tr1, right, BALLAST, true)

	# Crossing panel between and beside the rails.
	if k0 > 0.9 and k1 > 0.9:
		_quad(_v(p0 + n0 * 1.5, h0 + 0.05), _v(p0 - n0 * 1.5, h0 + 0.05),
			_v(p1 - n1 * 1.5, h1 + 0.05), _v(p1 + n1 * 1.5, h1 + 0.05), up, PANEL, false)

	# Rails.
	for side: float in [-1.0, 1.0]:
		var c0 := p0 + n0 * (GAUGE_HALF * side)
		var c1 := p1 + n1 * (GAUGE_HALF * side)
		var in0 := n0 * HEAD_HALF
		var in1 := n1 * HEAD_HALF
		var base0 := sleeper0
		var base1 := sleeper1
		var peak0 := base0 + RAIL_HEIGHT
		var peak1 := base1 + RAIL_HEIGHT
		_quad(_v(c0 + in0, peak0), _v(c0 - in0, peak0), _v(c1 - in1, peak1),
			_v(c1 + in1, peak1), up, STEEL, false)
		var out_normal := Vector3(n0.x, 0.0, n0.y) * side
		_quad(_v(c0 + in0 * side, base0), _v(c0 + in0 * side, peak0),
			_v(c1 + in1 * side, peak1), _v(c1 + in1 * side, base1), out_normal, STEEL, false)
		_quad(_v(c0 - in0 * side, base0), _v(c0 - in0 * side, peak0),
			_v(c1 - in1 * side, peak1), _v(c1 - in1 * side, base1), -out_normal, STEEL, false)

	# Sleepers, in the same places whichever cell draws them.
	if not on_road and d1 > d0:
		var step := ceili(d0 / SLEEPER_STEP)
		var along := (p1 - p0).normalized()
		var across := Vector2(-along.y, along.x)
		var paint := TIMBER_SLEEPER if timber else CONCRETE_SLEEPER
		while float(step) * SLEEPER_STEP < d1:
			var distance := float(step) * SLEEPER_STEP
			var t := (distance - d0) / (d1 - d0)
			var middle := p0.lerp(p1, t)
			var top := lerpf(sleeper0, sleeper1, t)
			var shade := 0.94 + 0.12 * fmod(float(step) * 0.618, 1.0)
			_sleeper(middle, along, across, top, paint * shade)
			step += 1

	if bridge:
		_bridge(p0, p1, n0, n1, h0, h1, d0, d1)
	if tunnel:
		_tunnel(p0, p1, t0, t1, n0, n1, top0, top1, number, at_start, at_end)
	if electrified:
		_masts(p0, p1, n0, h0, h1, d0, d1)


func _sleeper(middle: Vector2, along: Vector2, across: Vector2, top: float, paint: Color) -> void:
	var low := top - SLEEPER_THICK
	var f := along * SLEEPER_DEPTH
	var s := across * SLEEPER_HALF
	_quad(_v(middle - f + s, top), _v(middle - f - s, top), _v(middle + f - s, top),
		_v(middle + f + s, top), Vector3.UP, paint, false)
	var front := Vector3(along.x, 0.0, along.y)
	_quad(_v(middle + f + s, low), _v(middle + f + s, top), _v(middle + f - s, top),
		_v(middle + f - s, low), front, paint * 0.85, false)
	_quad(_v(middle - f - s, low), _v(middle - f - s, top), _v(middle - f + s, top),
		_v(middle - f + s, low), -front, paint * 0.85, false)


# ---------------------------------------------------------------- structures

func _bridge(p0: Vector2, p1: Vector2, n0: Vector2, n1: Vector2, h0: float, h1: float,
		d0: float, d1: float) -> void:
	var half := 2.6
	var drop := 0.9
	var rise := 0.95
	var n3 := Vector3(n0.x, 0.0, n0.y)
	# Underside and the two girder faces.
	_quad(_v(p0 + n0 * half, h0 - drop), _v(p1 + n1 * half, h1 - drop),
		_v(p1 - n1 * half, h1 - drop), _v(p0 - n0 * half, h0 - drop), Vector3.DOWN,
		BRIDGE_STEEL, false)
	_quad(_v(p0 + n0 * half, h0 - drop), _v(p0 + n0 * half, h0 + rise),
		_v(p1 + n1 * half, h1 + rise), _v(p1 + n1 * half, h1 - drop), n3, BRIDGE_STEEL, false)
	_quad(_v(p0 - n0 * half, h0 - drop), _v(p0 - n0 * half, h0 + rise),
		_v(p1 - n1 * half, h1 + rise), _v(p1 - n1 * half, h1 - drop), -n3, BRIDGE_STEEL, false)
	# Inner faces of the parapets and their tops.
	var inner := half - 0.2
	_quad(_v(p0 + n0 * inner, h0), _v(p0 + n0 * inner, h0 + rise),
		_v(p1 + n1 * inner, h1 + rise), _v(p1 + n1 * inner, h1), -n3, BRIDGE_STEEL, false)
	_quad(_v(p0 - n0 * inner, h0), _v(p0 - n0 * inner, h0 + rise),
		_v(p1 - n1 * inner, h1 + rise), _v(p1 - n1 * inner, h1), n3, BRIDGE_STEEL, false)
	_quad(_v(p0 + n0 * half, h0 + rise), _v(p0 + n0 * inner, h0 + rise),
		_v(p1 + n1 * inner, h1 + rise), _v(p1 + n1 * half, h1 + rise), Vector3.UP,
		BRIDGE_STEEL, false)
	_quad(_v(p0 - n0 * inner, h0 + rise), _v(p0 - n0 * half, h0 + rise),
		_v(p1 - n1 * half, h1 + rise), _v(p1 - n1 * inner, h1 + rise), Vector3.UP,
		BRIDGE_STEEL, false)
	# Deck, solid for anyone standing on it.
	_quad(_v(p0 + n0 * inner, h0), _v(p0 - n0 * inner, h0), _v(p1 - n1 * inner, h1),
		_v(p1 + n1 * inner, h1), Vector3.UP, BRIDGE_STEEL, true)
	# Piers where the ground is well below.
	if _terrain.flat:
		return
	var step := ceili(d0 / PIER_STEP)
	while float(step) * PIER_STEP < d1:
		var t := (float(step) * PIER_STEP - d0) / maxf(d1 - d0, 0.001)
		var spot := p0.lerp(p1, t)
		var deck := lerpf(h0, h1, t)
		var ground: float = _terrain.height(spot)
		if deck - drop - ground > 1.0 and _inside.has_point(spot):
			var along := (p1 - p0).normalized()
			_box(spot, along, 0.5, 1.6, ground - 0.5, deck - drop, CONCRETE)
		step += 1


func _tunnel(p0: Vector2, p1: Vector2, t0: Vector2, t1: Vector2, n0: Vector2, n1: Vector2,
		top0: float, top1: float, number: int, at_start: bool, at_end: bool) -> void:
	var centre := Vector2(0.0, 1.5)
	# Where the ground is still low beside a mouth, the shell would stand in the open: leave an
	# open cutting there and close the tunnel where the hill rises over it.
	var open_cutting: bool = not _terrain.flat \
		and maxf(_terrain.height(p0) - top0, _terrain.height(p1) - top1) < 3.0
	for i in range(_tunnel_section.size() - 1 if not open_cutting else 0):
		var a := _tunnel_section[i]
		var b := _tunnel_section[i + 1]
		var edge := b - a
		var inward := Vector2(-edge.y, edge.x).normalized()
		if inward.dot(centre - (a + b) * 0.5) < 0.0:
			inward = -inward
		var normal := Vector3(n0.x, 0.0, n0.y) * inward.x + Vector3.UP * inward.y
		_quad(_v(p0 + n0 * a.x, top0 + a.y), _v(p0 + n0 * b.x, top0 + b.y),
			_v(p1 + n1 * b.x, top1 + b.y), _v(p1 + n1 * a.x, top1 + a.y), normal,
			TUNNEL_LINING, false)
	# A concrete frame round the mouth, only at the real ends of a tunnel.
	var data: Dictionary = _net.edges[number]
	if at_start and not _joins_tunnel(int(data["a"]), number):
		_portal(p0, t0, n0, top0, -1.0)
	if at_end and not _joins_tunnel(int(data["b"]), number):
		_portal(p1, t1, n1, top1, 1.0)


## True if another tunnel edge meets this one at the node (so no portal belongs there).
func _joins_tunnel(node: int, number: int) -> bool:
	for other: int in _net.node_edges[node]:
		if other != number and bool(_net.way_of(other).get("tunnel", false)):
			return true
	return false


func _portal(point: Vector2, tangent: Vector2, across: Vector2, top: float, way: float) -> void:
	if not _inside.has_point(point):
		return
	var out := Vector3(tangent.x, 0.0, tangent.y) * way
	var centre := Vector2(0.0, 1.5)
	for i in range(_tunnel_section.size() - 1):
		var a := _tunnel_section[i]
		var b := _tunnel_section[i + 1]
		var outer_a := centre + (a - centre) * 1.22
		var outer_b := centre + (b - centre) * 1.22
		_quad(_v(point + across * a.x, top + a.y), _v(point + across * outer_a.x, top + outer_a.y),
			_v(point + across * outer_b.x, top + outer_b.y), _v(point + across * b.x, top + b.y),
			out, CONCRETE, false)


func _masts(p0: Vector2, p1: Vector2, n0: Vector2, h0: float, h1: float, d0: float,
		d1: float) -> void:
	var wire0 := _v(p0, h0 + 5.5)
	var wire1 := _v(p1, h1 + 5.5)
	var side := Vector3(n0.x, 0.0, n0.y) * 0.03
	_quad(wire0 + side, wire0 - side, wire1 - side, wire1 + side, Vector3.UP, WIRE, false)
	var step := ceili(d0 / MAST_STEP)
	while float(step) * MAST_STEP < d1:
		var t := (float(step) * MAST_STEP - d0) / maxf(d1 - d0, 0.001)
		var spot := p0.lerp(p1, t) + n0 * (3.3 if step % 2 == 0 else -3.3)
		var base := lerpf(h0, h1, t)
		_box(spot, (p1 - p0).normalized(), 0.13, 0.13, base, base + 6.2, MAST)
		step += 1


# ---------------------------------------------------------------- stations and fittings

func _stations() -> void:
	for index: int in _net.points_in("stations", _cell):
		var station: Dictionary = _net.stations[index]
		var x := float(station["x"])
		var y := float(station["y"])
		var near: Dictionary = _net.nearest(x, y, 80.0)
		if near.is_empty():
			continue
		var at: PackedFloat64Array = _net.sample(int(near["edge"]), float(near["distance"]))
		var point := Vector2(at[0] - _cx, at[1] - _cy)
		var along := Vector2(at[2], at[3])
		var across := Vector2(-along.y, along.x)
		var here := Vector2(x - _cx, y - _cy)
		if (here - point).dot(across) < 0.0:
			across = -across
		var spot := point + across * 3.6
		var ground := _ground(spot) + 0.1
		_box(spot, along, 0.07, 0.07, ground, ground + 2.5, MAST)
		# The board: broad side faces the track.
		var board := Color(0.05, 0.22, 0.45)
		_box(spot, across, 0.05, 0.9, ground + 1.9, ground + 2.5, board)
		var yaw := atan2(across.x, across.y)
		labels.append({"position": Vector3(spot.x, ground + 2.2, spot.y) - Vector3(across.x, 0.0, across.y) * 0.08,
			"yaw": yaw + PI, "text": str(station["name"])})


func _signals() -> void:
	for index: int in _net.points_in("signals", _cell):
		var data: Dictionary = _net.signals[index]
		var near: Dictionary = _net.nearest(float(data["x"]), float(data["y"]), 12.0)
		if near.is_empty():
			continue
		var at: PackedFloat64Array = _net.sample(int(near["edge"]), float(near["distance"]))
		var point := Vector2(at[0] - _cx, at[1] - _cy)
		var along := Vector2(at[2], at[3])
		if str(data["dir"]) == "backward":
			along = -along
		var across := Vector2(-along.y, along.x)
		var spot := point + across * 2.8
		var ground := _ground(spot)
		_box(spot, along, 0.06, 0.06, ground, ground + 4.0, MAST)
		_box(spot, along, 0.12, 0.2, ground + 3.0, ground + 4.1, Color(0.08, 0.08, 0.08))
		# Three lamps on the face towards the driver (shown unlit: no signalling is simulated).
		var face := Vector3(-along.x, 0.0, -along.y)
		var lamps := [Color(0.36, 0.1, 0.1), Color(0.36, 0.3, 0.08), Color(0.1, 0.3, 0.12)]
		for lamp in 3:
			var centre := _v(spot - along * 0.125, ground + 3.85 - float(lamp) * 0.3)
			var sideways := Vector3(across.x, 0.0, across.y) * 0.07
			_quad(centre - sideways, centre + sideways, centre + sideways + Vector3.UP * 0.14,
				centre - sideways + Vector3.UP * 0.14, face, lamps[lamp], false)


func _switches() -> void:
	for index: int in _net.points_in("switches", _cell):
		var data: Dictionary = _net.switches[index]
		var near: Dictionary = _net.nearest(float(data["x"]), float(data["y"]), 6.0)
		if near.is_empty():
			continue
		var at: PackedFloat64Array = _net.sample(int(near["edge"]), float(near["distance"]))
		var along := Vector2(at[2], at[3])
		var spot := Vector2(at[0] - _cx, at[1] - _cy) + Vector2(-along.y, along.x) * 2.2
		var ground := _ground(spot)
		_box(spot, along, 0.25, 0.25, ground, ground + 0.55, Color(0.55, 0.45, 0.1))


## Crossbuck signs and, where mapped, warning lights at level crossings. The posts stand just
## off the edge of the road that crosses the track (found in "roads"), however it meets the
## track; where no road is known they stand at fixed distances from the track.
func _crossing_signs() -> void:
	for index: int in _net.points_in("crossings", _cell):
		var data: Dictionary = _net.crossings[index]
		var x := float(data["x"])
		var y := float(data["y"])
		var near: Dictionary = _net.nearest(x, y, 8.0)
		if near.is_empty():
			continue
		var at: PackedFloat64Array = _net.sample(int(near["edge"]), float(near["distance"]))
		var along := Vector2(at[2], at[3])
		var across := Vector2(-along.y, along.x)
		var middle := Vector2(x - _cx, y - _cy)
		var road := _road_at(middle, across)
		# "beam" lies across the road, "face" lies along it (the way drivers look).
		var beam := along
		var face_axis := across
		if not road.is_empty():
			face_axis = road["direction"]
			beam = Vector2(-face_axis.y, face_axis.x)
		var lights := bool(data["lights"])
		var lamps_a := PackedVector3Array()
		var lamps_b := PackedVector3Array()
		var arms: Array = []
		for side_lateral: float in [-1.0, 1.0]:
			for side_across: float in [-1.0, 1.0]:
				var spot: Vector2
				var arm_length := 4.4
				if road.is_empty():
					spot = middle + along * (4.6 * side_lateral) + across * (3.8 * side_across)
					arm_length = 4.6
				else:
					# Just off the edge of the carriageway, 3.8 m from the track.
					arm_length = float(road["half_width"]) + 1.0
					var base: Vector2 = Vector2(road["point"]) + beam * (side_lateral * arm_length)
					var run: float = (side_across * 3.8 - (base - middle).dot(across)) / face_axis.dot(across)
					spot = base + face_axis * run
				var ground := _ground(spot)
				_box(spot, beam, 0.05, 0.05, ground, ground + 2.7, MAST)
				var facing := Vector3(face_axis.x, 0.0, face_axis.y) * (-side_across)
				var centre := _v(spot, ground + 2.3) + facing * 0.06
				var beam_3d := Vector3(beam.x, 0.0, beam.y)
				for lean: float in [1.0, -1.0]:
					var direction: Vector3 = (beam_3d + Vector3.UP * lean).normalized()
					var width: Vector3 = (beam_3d - Vector3.UP * lean).normalized() * 0.09
					_quad(centre - direction * 0.65 - width, centre + direction * 0.65 - width,
						centre + direction * 0.65 + width, centre - direction * 0.65 + width,
						facing, Color(0.92, 0.92, 0.9), false)
				if lights:
					# The light housing is wide across the road and thin along it, so its
					# faces look along the road. Two lamps on each face flash in turn.
					_box(spot, face_axis, 0.12, 0.35, ground + 1.15, ground + 1.85, Color(0.1, 0.1, 0.1))
					for face: float in [-1.0, 1.0]:
						for row: float in [0.0, 1.0]:
							for lamp_side: float in [-1.0, 1.0]:
								var lamp_centre: Vector2 = spot + face_axis * (0.125 * face) + beam * (0.17 * lamp_side)
								var quad := _lamp(lamp_centre, ground + 1.62 - 0.32 * row,
									face_axis * face, beam)
								if lamp_side > 0.0:
									lamps_a.append_array(quad)
								else:
									lamps_b.append_array(quad)
				if bool(data["barrier"]) and side_across * side_lateral > 0.0:
					# One arm for each direction of traffic, hinged on its post and reaching
					# to the middle of the road.
					arms.append({"pivot": _v(spot, ground + 1.0), "length": arm_length,
						"direction": Vector3(-beam.x * side_lateral, 0.0, -beam.y * side_lateral)})
		if not arms.is_empty() or not lamps_a.is_empty():
			crossings.append({"index": index, "lamps_a": lamps_a, "lamps_b": lamps_b, "arms": arms})


## The road that crosses the track at a point: { "point", "direction", "half_width" }, or {}.
## "direction" points the same way as "across" (the way across the track). Roads that run
## nearly along the track are ignored.
func _road_at(middle: Vector2, across: Vector2) -> Dictionary:
	var best := {}
	var best_gap := 14.0
	for way: Dictionary in roads:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			var segment := b - a
			var length_sq := segment.length_squared()
			if length_sq < 0.01:
				continue
			var closest := a + segment * clampf((middle - a).dot(segment) / length_sq, 0.0, 1.0)
			var gap := closest.distance_to(middle)
			if gap >= best_gap:
				continue
			var direction := segment / sqrt(length_sq)
			if absf(direction.dot(across)) < 0.35:
				continue
			if direction.dot(across) < 0.0:
				direction = -direction
			best_gap = gap
			best = {"point": closest, "direction": direction,
				"half_width": float(way["width"]) * 0.5}
	return best


## One small square lamp on a housing face, as two triangles.
func _lamp(centre: Vector2, height: float, outward: Vector2, along: Vector2) -> PackedVector3Array:
	var out := Vector3(outward.x, 0.0, outward.y).normalized() * 0.012
	var side := Vector3(along.x, 0.0, along.y).normalized() * 0.11
	var middle := _v(centre, height) + out
	var up := Vector3.UP * 0.11
	var a := middle - side - up
	var b := middle + side - up
	var c := middle + side + up
	var d := middle - side + up
	return PackedVector3Array([a, b, c, a, c, d])


func _platforms() -> void:
	for index: int in _net.points_in("platforms", _cell):
		var data: Dictionary = _net.platforms[index]
		var xy: PackedFloat64Array = data["xy"]
		var points := PackedVector2Array()
		for i in range(0, xy.size() - 1, 2):
			points.append(Vector2(xy[i] - _cx, xy[i + 1] - _cy))
		if bool(data["closed"]):
			points.remove_at(points.size() - 1)
			_platform_area(points)
		else:
			_platform_strip(points)


func _platform_area(points: PackedVector2Array) -> void:
	if points.size() < 3:
		return
	var indices := Geometry2D.triangulate_polygon(points)
	if indices.is_empty():
		return
	var middle := Vector2.ZERO
	for point in points:
		middle += point
	middle /= float(points.size())
	var base: float = _ground(middle)
	var top := base + PLATFORM_HEIGHT
	for t in range(0, indices.size() - 2, 3):
		_triangle(_v(points[indices[t]], top), _v(points[indices[t + 1]], top),
			_v(points[indices[t + 2]], top), Vector3.UP, CONCRETE, true)
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var outward := Vector2(b.y - a.y, a.x - b.x).normalized()
		if outward.dot((a + b) * 0.5 - middle) < 0.0:
			outward = -outward
		_quad(_v(a, base - 0.2), _v(a, top), _v(b, top), _v(b, base - 0.2),
			Vector3(outward.x, 0.0, outward.y), CONCRETE * 0.9, true)


func _platform_strip(points: PackedVector2Array) -> void:
	if points.size() < 2:
		return
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in points.size():
		var direction := Vector2.ZERO
		if i > 0:
			direction += (points[i] - points[i - 1]).normalized()
		if i < points.size() - 1:
			direction += (points[i + 1] - points[i]).normalized()
		direction = direction.normalized() if direction.length() > 0.001 else Vector2.RIGHT
		var across := Vector2(-direction.y, direction.x) * 1.5
		left.append(points[i] + across)
		right.append(points[i] - across)
	for i in points.size() - 1:
		var base0: float = _ground(points[i])
		var base1: float = _ground(points[i + 1])
		var top0 := base0 + PLATFORM_HEIGHT
		var top1 := base1 + PLATFORM_HEIGHT
		_quad(_v(left[i], top0), _v(right[i], top0), _v(right[i + 1], top1),
			_v(left[i + 1], top1), Vector3.UP, CONCRETE, true)
		var out := Vector3(left[i].x - points[i].x, 0.0, left[i].y - points[i].y).normalized()
		_quad(_v(left[i], base0 - 0.2), _v(left[i], top0), _v(left[i + 1], top1),
			_v(left[i + 1], base1 - 0.2), out, CONCRETE * 0.9, true)
		_quad(_v(right[i], base0 - 0.2), _v(right[i], top0), _v(right[i + 1], top1),
			_v(right[i + 1], base1 - 0.2), -out, CONCRETE * 0.9, true)


# ---------------------------------------------------------------- drawing helpers

func _ground(point: Vector2) -> float:
	return 0.0 if _terrain.flat else _terrain.road_height(point)


static func _v(point: Vector2, height: float) -> Vector3:
	return Vector3(point.x, height, point.y)


func _triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, paint: Color,
		collide: bool) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	for i in 3:
		normals.append(normal)
		colors.append(paint)
	if collide:
		solid.append(a)
		solid.append(b)
		solid.append(c)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, paint: Color,
		collide: bool) -> void:
	_triangle(a, b, c, normal, paint, collide)
	_triangle(a, c, d, normal, paint, collide)


## An upright box centred on a point, "half_along" and "half_across" in metres, from
## height low to high. Top and four sides.
func _box(centre: Vector2, along: Vector2, half_along: float, half_across: float, low: float,
		high: float, paint: Color) -> void:
	var direction := along.normalized()
	var side := Vector2(-direction.y, direction.x)
	var f := direction * half_along
	var s := side * half_across
	var corners := [centre + f + s, centre + f - s, centre - f - s, centre - f + s]
	_quad(_v(corners[0], high), _v(corners[1], high), _v(corners[2], high),
		_v(corners[3], high), Vector3.UP, paint, false)
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var out := (a + b) * 0.5 - centre
		var normal := Vector3(out.x, 0.0, out.y).normalized()
		_quad(_v(a, low), _v(a, high), _v(b, high), _v(b, low), normal, paint * 0.9, false)
