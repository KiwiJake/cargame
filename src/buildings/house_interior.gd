extends RefCounted
## The inside of a house, behind the doorway the building builder cut in its front wall:
## a floor, ceiling and walls with skirting boards and windows (with curtains), inner walls
## with doorways, and furnished rooms: a living room (sofa, TV, rug, bookshelf), a kitchen
## (cupboards, sink, stove, fridge, table and chairs), bedrooms (bed, bedside tables, wardrobe)
## and a small bathroom (bath, toilet, basin) off the last bedroom. No map has the inside of a
## house, so the layout is made up from the house's outline; only the outline, door and
## height are real.
##
## It is made when the player comes near and removed when they leave (see
## RoadChunk.update_interiors), so thousands of houses do not carry rooms they never show.
## Runs on the main thread: it is small, a house takes a fraction of a millisecond.
##
## The building shader draws alpha 0.35 as a surface lit from inside (INTERIOR), so rooms are
## bright without needing a lamp in each one, and 0.38 as daylight in a window (WINDOW),
## which goes dark at night.

const INTERIOR := 0.35
const WINDOW := 0.38
const LAYER_BUILDING := 4
## Height of the rooms: the ceiling is this far above the floor, or just under the roof.
const CEILING := 2.45
const DOOR_HIGH := 2.1
## Inner doorways.
const DOORWAY := 0.9
const DOORWAY_HIGH := 2.05
## The thickness of inner walls.
const THICK := 0.1

const WALLS := [Color(0.91, 0.89, 0.83), Color(0.87, 0.89, 0.87), Color(0.92, 0.90, 0.84),
	Color(0.88, 0.85, 0.80)]
const FLOORS := [Color(0.56, 0.43, 0.31), Color(0.63, 0.59, 0.53), Color(0.50, 0.41, 0.33)]
const CARPETS := [Color(0.70, 0.66, 0.60), Color(0.55, 0.58, 0.62), Color(0.64, 0.58, 0.55)]
const TILES := Color(0.78, 0.80, 0.80)
const BATH_TILES := Color(0.72, 0.82, 0.85)
const CEILING_COLOR := Color(0.95, 0.95, 0.93)
const SOFAS := [Color(0.34, 0.40, 0.46), Color(0.45, 0.30, 0.26), Color(0.38, 0.38, 0.36),
	Color(0.25, 0.36, 0.30)]
const RUGS := [Color(0.58, 0.28, 0.24), Color(0.25, 0.42, 0.46), Color(0.62, 0.52, 0.34)]
const CURTAINS := [Color(0.80, 0.74, 0.62), Color(0.62, 0.70, 0.74), Color(0.78, 0.62, 0.58)]
const QUILTS := [Color(0.35, 0.45, 0.62), Color(0.55, 0.70, 0.60), Color(0.72, 0.52, 0.52)]
const DOORS := [Color(0.52, 0.45, 0.37), Color(0.20, 0.34, 0.27), Color(0.55, 0.18, 0.15),
	Color(0.90, 0.90, 0.88), Color(0.18, 0.24, 0.40)]
## How far a door swings open (radians), into the house.
const DOOR_OPEN := 1.55
const WOOD := Color(0.47, 0.34, 0.23)
const PALE_WOOD := Color(0.70, 0.58, 0.42)
const WHITE := Color(0.90, 0.90, 0.88)
const DARK := Color(0.12, 0.12, 0.13)
const STEEL := Color(0.62, 0.64, 0.66)
const SKY_LOW := Color(0.80, 0.88, 0.97)
const SKY_HIGH := Color(0.55, 0.74, 0.95)

var _verts := PackedVector3Array()
var _norms := PackedVector3Array()
var _cols := PackedColorArray()
var _solid := PackedVector3Array()
var _outline := PackedVector2Array()
var _floor := 0.0
var _ceiling := 0.0
var _pick := 0
var _landing := Vector2.ZERO  # Just inside the front door: kept clear of furniture.
# The house's own frame: "u" runs along its long axis, "v" across it, from its middle.
var _centre := Vector2.ZERO
var _axis := Vector2.RIGHT
var _across := Vector2.DOWN
var _half_long := 5.0
var _half_short := 3.0
## Places already taken by walls, doorways or furniture: Rect2(u, v, wide, deep).
var _taken: Array = []
var _ensuite_done := false
## The part of the house being furnished: Rect2(u, v, wide, deep). Furniture stays inside it.
var _bounds := Rect2(-100.0, -100.0, 200.0, 200.0)


## Builds the rooms for one entrance (see BuildingBuilder.entrances). "ground" gives the
## ground height at a point of the cell. Returns the node to add to the cell, or null.
func create(entrance: Dictionary, ground: Callable, material: Material) -> Node3D:
	_outline = entrance["outline"]
	var box: Dictionary = entrance["box"]
	_pick = int(entrance["pick"])
	var base_floor: float = entrance["floor"]
	_floor = base_floor + 0.02
	_ceiling = minf(float(entrance["top"]) - 0.12, base_floor + CEILING)
	if _ceiling - _floor < 2.1 or _outline.size() < 3:
		return null
	var cut := Geometry2D.triangulate_polygon(_outline)
	if cut.size() < 3:
		return null
	_centre = box["centre"]
	_axis = (box["axis"] as Vector2).normalized()
	_across = Vector2(-_axis.y, _axis.x)
	_half_long = box["half_long"]
	_half_short = box["half_short"]
	var a: Vector2 = entrance["a"]
	var along: Vector2 = entrance["along"]
	var out: Vector2 = entrance["out"]
	var from: float = entrance["from"]
	var to: float = entrance["to"]
	var middle := a + along * (from + to) * 0.5
	_landing = middle - out * 0.9

	var floor_color: Color = FLOORS[_pick % FLOORS.size()]
	for k in range(0, cut.size() - 2, 3):
		var p0 := _outline[cut[k]]
		var p1 := _outline[cut[k + 1]]
		var p2 := _outline[cut[k + 2]]
		_tri(_at(p0, _floor), _at(p1, _floor), _at(p2, _floor), Vector3.UP, floor_color, true)
		_tri(_at(p0, _ceiling), _at(p1, _ceiling), _at(p2, _ceiling),
			Vector3.DOWN, CEILING_COLOR, false)
	_lining(a, from, to)
	_step(middle, along, out, from, to, ground)
	_rooms()
	var root := _node(material)
	_door(root, entrance, material)
	return root


func _at(point: Vector2, y: float) -> Vector3:
	return Vector3(point.x, y, point.y)


func _tri(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color, solid: bool,
		glow := INTERIOR) -> void:
	for corner in [a, b, c]:
		_verts.append(corner)
		_norms.append(normal)
		_cols.append(Color(color, glow))
		if solid:
			_solid.append(corner)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color,
		solid: bool, glow := INTERIOR) -> void:
	_tri(a, b, c, normal, color, solid, glow)
	_tri(a, c, d, normal, color, solid, glow)


## A box. "s" runs along "along" and "o" along "inward" (a direction across it), both
## measured from "origin"; y0 to y1 is the height. The sides are a little darker than the
## top. The bottom is left out.
func _slab(origin: Vector2, along: Vector2, inward: Vector2, s0: float, s1: float, o0: float,
		o1: float, y0: float, y1: float, color: Color, solid := true) -> void:
	if s1 - s0 < 0.005 or o1 - o0 < 0.005 or y1 - y0 < 0.005:
		return
	var corners: Array = [origin + along * s0 + inward * o0, origin + along * s1 + inward * o0,
		origin + along * s1 + inward * o1, origin + along * s0 + inward * o1]
	_quad(_at(corners[0], y1), _at(corners[1], y1), _at(corners[2], y1), _at(corners[3], y1),
		Vector3.UP, color, solid)
	var sides := [[0, 1, -inward, 0.84], [1, 2, along, 0.78], [2, 3, inward, 0.84],
		[3, 0, -along, 0.78]]
	for side in sides:
		var p: Vector2 = corners[side[0]]
		var q: Vector2 = corners[side[1]]
		var direction: Vector2 = side[2]
		var shade: float = side[3]
		_quad(_at(p, y0), _at(q, y0), _at(q, y1), _at(p, y1),
			Vector3(direction.x, 0.0, direction.y), Color(color.r * shade, color.g * shade, color.b * shade),
			solid)


## A flat quad lying on the floor, in the house's own frame (a rug, a tiled floor).
func _flat(u0: float, u1: float, v0: float, v1: float, lift: float, color: Color) -> void:
	_quad(_at(_pt(u0, v0), _floor + lift), _at(_pt(u1, v0), _floor + lift),
		_at(_pt(u1, v1), _floor + lift), _at(_pt(u0, v1), _floor + lift), Vector3.UP, color, false)


func _pt(u: float, v: float) -> Vector2:
	return _centre + _axis * u + _across * v


## A box in the house's own frame, from the floor up: "wide" along the house, "deep" across.
func _put(u: float, v: float, wide: float, deep: float, y0: float, y1: float, color: Color,
		solid := true) -> void:
	_slab(_centre, _axis, _across, u - wide * 0.5, u + wide * 0.5, v - deep * 0.5, v + deep * 0.5,
		_floor + y0, _floor + y1, color, solid)


func _reserve(u: float, v: float, wide: float, deep: float) -> void:
	_taken.append(Rect2(u - wide * 0.5, v - deep * 0.5, wide, deep))


## True if a box of that size fits in the house there, clear of everything already placed.
func _fits(u: float, v: float, wide: float, deep: float) -> bool:
	if wide < 0.2 or deep < 0.1:
		return false
	var rect := Rect2(u - wide * 0.5, v - deep * 0.5, wide, deep)
	if not _bounds.encloses(rect):
		return false
	for corner in [rect.position, rect.position + Vector2(rect.size.x, 0.0), rect.end,
			rect.position + Vector2(0.0, rect.size.y)]:
		if not Geometry2D.is_point_in_polygon(_pt(corner.x, corner.y), _outline):
			return false
	for other: Rect2 in _taken:
		if other.intersects(rect):
			return false
	return true


## Reserves the room for a piece of furniture if it fits. True if it did.
func _claim(u: float, v: float, wide: float, deep: float) -> bool:
	if not _fits(u, v, wide, deep):
		return false
	_reserve(u, v, wide, deep)
	return true


## Paint just inside the outer walls, so that they are bright and plain from inside: skirting
## boards, windows with curtains, and the doorway left open.
func _lining(door_wall: Vector2, door_from: float, door_to: float) -> void:
	var color: Color = WALLS[_pick % WALLS.size()]
	var curtain: Color = CURTAINS[_pick % CURTAINS.size()]
	for i in _outline.size():
		var a := _outline[i]
		var b := _outline[(i + 1) % _outline.size()]
		var length := a.distance_to(b)
		if length < 0.05:
			continue
		var along := (b - a) / length
		var inward := Vector2(-along.y, along.x)
		var normal := Vector3(inward.x, 0.0, inward.y)
		var is_door_wall := a == door_wall
		# Openings in this wall: [from, to, bottom, top, is a window].
		var holes: Array = []
		if is_door_wall:
			holes.append([door_from, door_to, 0.0, DOOR_HIGH, false])
		var bays := floori(length / 3.0)
		var margin := (length - float(bays) * 3.0) * 0.5
		for k in bays:
			var middle := margin + 1.5 + 3.0 * float(k)
			if is_door_wall and absf(middle - (door_from + door_to) * 0.5) < 1.6:
				continue
			holes.append([middle - 0.75, middle + 0.75, 0.9, 2.05, true])
		holes.sort_custom(func(first: Array, second: Array) -> bool: return first[0] < second[0])
		var at := 0.0
		for hole in holes:
			var s0: float = hole[0]
			var s1: float = hole[1]
			var low: float = hole[2]
			var high: float = hole[3]
			_wall_piece(a, along, inward, normal, at, s0, 0.0, 1000.0, color)
			_wall_piece(a, along, inward, normal, s0, s1, 0.0, low, color)
			_wall_piece(a, along, inward, normal, s0, s1, high, 1000.0, color)
			if hole[4]:
				_window(a, along, inward, normal, s0, s1, low, high, curtain)
			at = s1
		_wall_piece(a, along, inward, normal, at, length, 0.0, 1000.0, color)
		# Skirting boards, except across the doorway.
		var runs: Array = [[0.0, length]]
		if is_door_wall:
			runs = [[0.0, door_from], [door_to, length]]
		for run in runs:
			_slab(a, along, inward, run[0], run[1], 0.03, 0.05, _floor, _floor + 0.1, WHITE, false)


## Wall paint from "s0" to "s1" along a wall, between two heights above the floor (clipped to
## the ceiling).
func _wall_piece(a: Vector2, along: Vector2, inward: Vector2, normal: Vector3, s0: float, s1: float,
		low: float, high: float, color: Color) -> void:
	var y0 := _floor + low
	var y1 := minf(_floor + high, _ceiling)
	if s1 - s0 < 0.02 or y1 - y0 < 0.02:
		return
	var p := a + along * s0 + inward * 0.03
	var q := a + along * s1 + inward * 0.03
	_quad(_at(p, y0), _at(q, y0), _at(q, y1), _at(p, y1), normal, color, false)


## Daylight in a window: a pane of sky, a white frame with a bar down the middle, a sill and
## a curtain at each side.
func _window(a: Vector2, along: Vector2, inward: Vector2, normal: Vector3, s0: float, s1: float,
		low: float, high: float, curtain: Color) -> void:
	var y0 := _floor + low
	var y1 := _floor + high
	var middle_y := (y0 + y1) * 0.5
	var p := a + along * s0 + inward * 0.03
	var q := a + along * s1 + inward * 0.03
	_quad(_at(p, y0), _at(q, y0), _at(q, middle_y), _at(p, middle_y), normal, SKY_LOW, false, WINDOW)
	_quad(_at(p, middle_y), _at(q, middle_y), _at(q, y1), _at(p, y1), normal, SKY_HIGH, false, WINDOW)
	var frame := 0.05
	_slab(a, along, inward, s0, s0 + frame, 0.03, 0.08, y0, y1, WHITE, false)
	_slab(a, along, inward, s1 - frame, s1, 0.03, 0.08, y0, y1, WHITE, false)
	_slab(a, along, inward, s0, s1, 0.03, 0.08, y1 - frame, y1, WHITE, false)
	_slab(a, along, inward, s0, s1, 0.03, 0.08, y0, y0 + frame, WHITE, false)
	_slab(a, along, inward, (s0 + s1) * 0.5 - 0.02, (s0 + s1) * 0.5 + 0.02, 0.03, 0.07, y0, y1, WHITE, false)
	_slab(a, along, inward, s0 - 0.04, s1 + 0.04, 0.03, 0.17, y0 - 0.04, y0, WHITE, false)
	_slab(a, along, inward, s0 - 0.28, s0 - 0.04, 0.03, 0.12, y0 - 0.15, _ceiling - 0.12, curtain, false)
	_slab(a, along, inward, s1 + 0.04, s1 + 0.28, 0.03, 0.12, y0 - 0.15, _ceiling - 0.12, curtain, false)


## A small ramp from the doorway down to (or up to) the ground outside, so the doorstep
## can be walked over whatever the slope.
func _step(middle: Vector2, along: Vector2, out: Vector2, from: float, to: float,
		ground: Callable) -> void:
	var wide := (to - from) * 0.5 + 0.15
	var gap := float(ground.call(middle + out * 1.6)) - _floor
	var length := clampf(absf(gap) * 3.0, 1.0, 4.0)
	var level := float(ground.call(middle + out * length))
	if absf(level - _floor) < 0.03:
		level = _floor
	var sides := along * wide
	var near := middle - out * 0.05
	var far := middle + out * length
	var color := Color(0.62, 0.61, 0.59)
	_quad(_at(near - sides, _floor), _at(near + sides, _floor), _at(far + sides, level),
		_at(far - sides, level), Vector3.UP, color, true)


func _rooms() -> void:
	var length := _half_long * 2.0
	var count := clampi(roundi(length / 4.2), 1, 4)
	var landing := _landing - _centre
	var door_t := landing.dot(_axis)
	var door_v := landing.dot(_across)
	# The front doorway and the space just inside it stay clear.
	_reserve(door_t, door_v, 2.0, 2.0)
	var edges: Array = [-_half_long]
	for k in range(1, count):
		var t := -_half_long + length * float(k) / float(count)
		if absf(t - door_t) < 1.4:
			t = door_t + (1.4 if t >= door_t else -1.4)
		edges.append(t)
	edges.append(_half_long)
	var low := -_half_short + 0.1
	var high := _half_short - 0.1
	for k in range(1, count):
		_cross_wall(float(edges[k]), low - 0.4, high + 0.4, k)
	# Which bay is the front door in; the room it opens into is the living room.
	var door_bay := 0
	for i in count:
		if door_t >= float(edges[i]) and door_t <= float(edges[i + 1]):
			door_bay = i
	var names: Array = [["open"], ["open", "bedroom"], ["living", "kitchen", "bedroom"],
		["living", "kitchen", "bedroom", "bedroom"]][count - 1]
	var order: Array = []
	for i in count:
		order.append(i)
	order.sort_custom(func(first: int, second: int) -> bool:
		var near_first := absi(first - door_bay)
		var near_second := absi(second - door_bay)
		return near_first < near_second or (near_first == near_second and first > second))
	var kinds: Array = []
	kinds.resize(count)
	for j in count:
		kinds[order[j]] = names[j]
	for i in count:
		var u0 := float(edges[i]) + (THICK * 0.5 + 0.08 if i > 0 else 0.1)
		var u1 := float(edges[i + 1]) - (THICK * 0.5 + 0.08 if i < count - 1 else 0.1)
		if u1 - u0 < 1.4:
			continue
		_bay(str(kinds[i]), u0, u1, low, high, i == order[count - 1] and count > 1)


## One room's worth of the house, between two positions along it.
func _bay(kind: String, u0: float, u1: float, v0: float, v1: float, last: bool) -> void:
	var depth := v1 - v0
	var span := u1 - u0
	var middle_u := (u0 + u1) * 0.5
	_light(middle_u, (v0 + v1) * 0.5)
	match kind:
		"open":
			if depth >= 6.4 and span >= 2.8:
				var mid := v0 + depth * 0.5
				_floor_patch(u0, u1, mid, v1, TILES)
				_bounds = Rect2(u0, v0, span, mid - v0)
				_living(u0, u1, v0, 1.0, depth * 0.5)
				_bounds = Rect2(u0, mid, span, v1 - mid)
				_kitchen(u0, u1, v1, -1.0, depth * 0.5, true)
			else:
				_bounds = Rect2(u0, v0, span, depth)
				_living(u0, u1, v0, 1.0, depth)
		"living":
			_bounds = Rect2(u0, v0, span, depth)
			_living(u0, u1, v0, 1.0, depth)
		"kitchen":
			_floor_patch(u0, u1, v0, v1, TILES)
			_bounds = Rect2(u0, v0, span, depth)
			_kitchen(u0, u1, v0, 1.0, depth, depth >= 4.2 and span >= 3.2)
		_:
			var bedroom_depth := depth
			if last and not _ensuite_done and depth >= 6.2 and span >= 3.2:
				_ensuite_done = true
				bedroom_depth = depth - 2.5
				var wall_v := v1 - 2.4
				_length_wall(wall_v, u0 - 0.1, u1 + 0.1, middle_u + 0.3)
				_floor_patch(u0, u1, wall_v, v1, BATH_TILES)
				_bounds = Rect2(u0, wall_v + THICK * 0.5, span, v1 - wall_v - THICK * 0.5)
				_bathroom(u0, u1, v1)
				_light(middle_u, v1 - 1.2)
			_bounds = Rect2(u0, v0, span, bedroom_depth)
			_bedroom(u0, u1, v0, 1.0, bedroom_depth)


## A ceiling light.
func _light(u: float, v: float) -> void:
	_put(u, v, 0.4, 0.4, _ceiling - _floor - 0.05, _ceiling - _floor, Color(1.0, 0.98, 0.90), false)


## A different floor (tiles, carpet) over part of the room.
func _floor_patch(u0: float, u1: float, v0: float, v1: float, color: Color) -> void:
	for corner in [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]:
		if not Geometry2D.is_point_in_polygon(_pt(corner.x, corner.y), _outline):
			return
	_flat(u0 - 0.05, u1 + 0.05, v0, v1, 0.012, color)


# ------------------------------------------------------------------------------- inner walls
## An inner wall across the house (at "u" along it), from v0 to v1, cut to the outline, with a
## doorway in each piece long enough for one.
func _cross_wall(u: float, v0: float, v1: float, number: int) -> void:
	var line := PackedVector2Array([_pt(u, v0), _pt(u, v1)])
	var pieces: Array = Geometry2D.intersect_polyline_with_polygon(line, _outline)
	for piece in pieces:
		var points: PackedVector2Array = piece
		if points.size() < 2:
			continue
		var from_v := (points[0] - _centre).dot(_across)
		var to_v := (points[points.size() - 1] - _centre).dot(_across)
		var lo := minf(from_v, to_v)
		var hi := maxf(from_v, to_v)
		if hi - lo < 0.6:
			continue
		var doorway := -1.0
		if hi - lo >= DOORWAY + 0.9:
			var share := 0.3 + 0.4 * float((_pick * 7 + number * 13) % 10) / 9.0
			doorway = clampf(lo + (hi - lo) * share, lo + DOORWAY * 0.5 + 0.45, hi - DOORWAY * 0.5 - 0.45)
			_reserve(u, doorway, 1.6, DOORWAY + 0.6)
		_wall_run(_centre, _axis, _across, u, lo, hi, doorway)


## An inner wall along the house (at "v" across it), from u0 to u1, with a doorway near "door".
func _length_wall(v: float, u0: float, u1: float, door: float) -> void:
	var line := PackedVector2Array([_pt(u0, v), _pt(u1, v)])
	var pieces: Array = Geometry2D.intersect_polyline_with_polygon(line, _outline)
	for piece in pieces:
		var points: PackedVector2Array = piece
		if points.size() < 2:
			continue
		var from_u := (points[0] - _centre).dot(_axis)
		var to_u := (points[points.size() - 1] - _centre).dot(_axis)
		var lo := minf(from_u, to_u)
		var hi := maxf(from_u, to_u)
		if hi - lo < 0.6:
			continue
		var doorway := -1.0
		if hi - lo >= DOORWAY + 0.9:
			doorway = clampf(door, lo + DOORWAY * 0.5 + 0.45, hi - DOORWAY * 0.5 - 0.45)
			_reserve(doorway, v, DOORWAY + 0.6, 1.6)
		# The same wall, seen with the axes swapped.
		_wall_run(_centre, _across, _axis, v, lo, hi, doorway)


## A wall in the frame (origin, along, inward) standing at "level" across, from "lo" to "hi"
## along the other direction, with a doorway at "doorway" (or none if negative). In the
## frame given, "along" is the direction the wall is thin in.
func _wall_run(origin: Vector2, thin: Vector2, long: Vector2, level: float, lo: float, hi: float,
		doorway: float) -> void:
	var floor_y := _floor
	var pieces: Array = [[lo, hi, 0.0, true]]
	if doorway >= 0.0:
		var open_from := doorway - DOORWAY * 0.5
		var open_to := doorway + DOORWAY * 0.5
		pieces = [[lo, open_from, 0.0, true], [open_to, hi, 0.0, true],
			[open_from, open_to, DOORWAY_HIGH, false]]
		# White trim round the doorway.
		_slab(origin, thin, long, level - THICK * 0.5 - 0.02, level + THICK * 0.5 + 0.02,
			open_from - 0.07, open_from, floor_y, floor_y + DOORWAY_HIGH + 0.07, WHITE, false)
		_slab(origin, thin, long, level - THICK * 0.5 - 0.02, level + THICK * 0.5 + 0.02,
			open_to, open_to + 0.07, floor_y, floor_y + DOORWAY_HIGH + 0.07, WHITE, false)
		_slab(origin, thin, long, level - THICK * 0.5 - 0.02, level + THICK * 0.5 + 0.02,
			open_from - 0.07, open_to + 0.07, floor_y + DOORWAY_HIGH, floor_y + DOORWAY_HIGH + 0.07, WHITE, false)
	var color: Color = WALLS[(_pick + 1) % WALLS.size()]
	for piece in pieces:
		var y0: float = floor_y + float(piece[2])
		_slab(origin, thin, long, level - THICK * 0.5, level + THICK * 0.5, float(piece[0]),
			float(piece[1]), y0, _ceiling, color, bool(piece[3]))
		if bool(piece[3]):
			_slab(origin, thin, long, level - THICK * 0.5 - 0.012, level + THICK * 0.5 + 0.012,
				float(piece[0]), float(piece[1]), floor_y, floor_y + 0.1, WHITE, false)


# ------------------------------------------------------------------------------- furniture
## "wall" is where the room's wall is across the house (v) and "way" which way the room
## runs from it (+1 or -1); "depth" is how far it runs. "back" is a place that distance from
## the wall.
func _back(wall: float, way: float, offset: float) -> float:
	return wall + way * offset


## A living room: sofa with a back and arms, coffee table, TV on a stand, rug, bookshelf,
## armchair and a standard lamp.
func _living(u0: float, u1: float, wall: float, way: float, depth: float) -> void:
	var span := u1 - u0
	var middle := (u0 + u1) * 0.5
	if span < 2.6 or depth < 3.0:
		return
	var sofa: Color = SOFAS[_pick % SOFAS.size()]
	var rug: Color = RUGS[_pick % RUGS.size()]
	var sofa_wide := minf(2.2, span - 1.0)
	var sofa_v := _back(wall, way, depth - 0.6)
	if _claim(middle, sofa_v, sofa_wide + 0.3, 1.0):
		_put(middle, sofa_v, sofa_wide, 0.95, 0.0, 0.42, sofa)
		_put(middle, sofa_v + way * 0.36, sofa_wide, 0.22, 0.42, 0.88, sofa)
		_put(middle - sofa_wide * 0.5 + 0.09, sofa_v, 0.18, 0.95, 0.42, 0.62, sofa)
		_put(middle + sofa_wide * 0.5 - 0.09, sofa_v, 0.18, 0.95, 0.42, 0.62, sofa)
		# Cushions.
		_put(middle - 0.55, sofa_v + way * 0.15, 0.4, 0.14, 0.42, 0.78, Color(0.85, 0.80, 0.68), false)
		_put(middle + 0.55, sofa_v + way * 0.15, 0.4, 0.14, 0.42, 0.78, Color(0.55, 0.30, 0.28), false)
		# Rug and coffee table in front of it.
		var table_v := _back(wall, way, depth - 2.1)
		if _fits(middle, table_v, 2.4, 1.7):
			_flat(middle - 1.2, middle + 1.2, table_v - 0.85, table_v + 0.85, 0.014, rug)
		if _claim(middle, table_v, 1.1, 0.65):
			_put(middle, table_v, 0.9, 0.5, 0.0, 0.34, DARK)
			_put(middle, table_v, 1.05, 0.6, 0.34, 0.4, PALE_WOOD)
	# The TV on its stand against the wall opposite the sofa.
	var tv_v := _back(wall, way, 0.3)
	if _claim(middle, tv_v, 1.6, 0.5):
		_put(middle, tv_v, 1.4, 0.42, 0.0, 0.5, WOOD)
		_put(middle, tv_v, 1.05, 0.07, 0.52, 0.98, DARK, false)
		_put(middle, tv_v, 0.3, 0.2, 0.5, 0.54, DARK, false)
	# A bookshelf in the corner, with a few books.
	var shelf_u := u0 + 0.5
	var shelf_v := _back(wall, way, 0.28)
	if span >= 3.6 and _claim(shelf_u, shelf_v, 0.9, 0.4):
		_put(shelf_u, shelf_v, 0.9, 0.34, 0.0, 1.8, WOOD)
		var book := [Color(0.55, 0.25, 0.20), Color(0.25, 0.35, 0.50), Color(0.70, 0.62, 0.35),
			Color(0.30, 0.45, 0.32)]
		for row in 4:
			for k in 3:
				_put(shelf_u - 0.25 + 0.25 * float(k), shelf_v + way * 0.02, 0.18, 0.26,
					0.3 + 0.4 * float(row), 0.3 + 0.4 * float(row) + 0.28, book[(row + k) % 4], false)
	# An armchair beside the coffee table and a standard lamp in the far corner.
	var chair_u := u1 - 0.75
	var chair_v := _back(wall, way, depth * 0.55)
	if span >= 3.8 and _claim(chair_u, chair_v, 0.95, 0.95):
		_put(chair_u, chair_v, 0.85, 0.85, 0.0, 0.42, sofa)
		_put(chair_u + 0.3, chair_v, 0.2, 0.85, 0.42, 0.9, sofa)
	var lamp_u := u1 - 0.3
	var lamp_v := _back(wall, way, depth - 0.3)
	if _claim(lamp_u, lamp_v, 0.4, 0.4):
		_put(lamp_u, lamp_v, 0.05, 0.05, 0.0, 1.5, DARK)
		_put(lamp_u, lamp_v, 0.1, 0.1, 0.0, 0.03, DARK)
		_put(lamp_u, lamp_v, 0.34, 0.34, 1.45, 1.75, Color(0.95, 0.88, 0.68), false)


## A kitchen: a run of cupboards along the wall with a bench top, sink, stove and hanging
## cupboards above, a fridge, and (if "dining") a table and chairs.
func _kitchen(u0: float, u1: float, wall: float, way: float, depth: float, dining: bool) -> void:
	var span := u1 - u0
	var middle := (u0 + u1) * 0.5
	if span < 2.4 or depth < 2.6:
		return
	var run := minf(span - 1.2, 3.6)
	var bench_v := _back(wall, way, 0.34)
	var bench_u := u0 + 0.95 + run * 0.5
	if run >= 1.2 and _claim(bench_u, bench_v, run, 0.7):
		_put(bench_u, bench_v, run, 0.62, 0.0, 0.88, WHITE)
		_put(bench_u, bench_v, run + 0.02, 0.68, 0.88, 0.92, Color(0.30, 0.30, 0.32))
		# Doors and handles on the cupboards.
		var doors := floori(run / 0.6)
		for k in doors:
			var door_u := bench_u - run * 0.5 + (float(k) + 0.5) * run / float(doors)
			_put(door_u, bench_v + way * 0.325, 0.03, 0.03, 0.55, 0.75, STEEL, false)
		# The sink and the stove.
		_put(bench_u - run * 0.5 + 0.7, bench_v, 0.7, 0.44, 0.92, 0.935, STEEL, false)
		_put(bench_u - run * 0.5 + 0.7, bench_v - way * 0.2, 0.04, 0.04, 0.92, 1.12, STEEL, false)
		var stove_u := bench_u + run * 0.5 - 0.4
		_put(stove_u, bench_v, 0.6, 0.6, 0.0, 0.9, Color(0.72, 0.73, 0.74))
		_put(stove_u, bench_v, 0.6, 0.6, 0.9, 0.93, DARK)
		for ring in [Vector2(-0.14, -0.14), Vector2(0.14, -0.14), Vector2(-0.14, 0.14), Vector2(0.14, 0.14)]:
			_put(stove_u + ring.x, bench_v + ring.y, 0.17, 0.17, 0.93, 0.94, Color(0.30, 0.30, 0.32), false)
		# Hanging cupboards.
		_put(bench_u, _back(wall, way, 0.2), run, 0.34, 1.45, 2.1, WHITE, false)
	# The fridge at the end of the run.
	var fridge_u := u0 + 0.5
	var fridge_v := _back(wall, way, 0.4)
	if _claim(fridge_u, fridge_v, 0.8, 0.8):
		_put(fridge_u, fridge_v, 0.7, 0.7, 0.0, 1.85, Color(0.80, 0.81, 0.82))
		_put(fridge_u, fridge_v + way * 0.36, 0.7, 0.012, 1.1, 1.12, Color(0.55, 0.56, 0.58), false)
		_put(fridge_u + 0.28, fridge_v + way * 0.37, 0.03, 0.03, 0.9, 1.5, STEEL, false)
	if not dining or depth < 4.0:
		return
	var table_v := _back(wall, way, minf(depth - 0.9, 2.7))
	if span >= 3.0 and _claim(middle, table_v, 2.0, 1.9):
		_put(middle, table_v, 1.5, 0.85, 0.72, 0.77, PALE_WOOD)
		for leg in [Vector2(-0.68, -0.35), Vector2(0.68, -0.35), Vector2(-0.68, 0.35), Vector2(0.68, 0.35)]:
			_put(middle + leg.x, table_v + leg.y, 0.07, 0.07, 0.0, 0.72, PALE_WOOD)
		# Four chairs: a seat, four legs and a back.
		for chair in [Vector2(-0.4, -0.7), Vector2(0.4, -0.7), Vector2(-0.4, 0.7), Vector2(0.4, 0.7)]:
			var offset: Vector2 = chair
			var facing: float = 1.0 if offset.y < 0.0 else -1.0
			var cu: float = middle + offset.x
			var cv: float = table_v + offset.y
			_put(cu, cv, 0.44, 0.44, 0.44, 0.48, WOOD)
			_put(cu, cv - facing * 0.2, 0.44, 0.05, 0.48, 0.92, WOOD)
			for leg in [Vector2(-0.18, -0.18), Vector2(0.18, -0.18), Vector2(-0.18, 0.18), Vector2(0.18, 0.18)]:
				_put(cu + leg.x, cv + leg.y, 0.04, 0.04, 0.0, 0.44, WOOD)


## A bedroom: a double bed with a headboard, pillows and a quilt, bedside tables with lamps,
## a wardrobe and a chest of drawers.
func _bedroom(u0: float, u1: float, wall: float, way: float, depth: float) -> void:
	var span := u1 - u0
	var middle := (u0 + u1) * 0.5
	if span < 2.6 or depth < 3.0:
		return
	var quilt: Color = QUILTS[_pick % QUILTS.size()]
	var head_v := _back(wall, way, depth - 0.1)
	var bed_v := _back(wall, way, depth - 1.15)
	if _claim(middle, bed_v, 1.7, 2.2):
		_put(middle, bed_v, 1.6, 2.05, 0.0, 0.3, WOOD)
		_put(middle, bed_v, 1.5, 1.95, 0.3, 0.52, Color(0.88, 0.88, 0.85))
		_put(middle, bed_v - way * 0.3, 1.52, 1.4, 0.52, 0.6, quilt, false)
		_put(middle, head_v, 1.7, 0.08, 0.0, 1.05, WOOD)
		_put(middle - 0.4, head_v - way * 0.3, 0.55, 0.34, 0.52, 0.62, Color(0.95, 0.95, 0.93), false)
		_put(middle + 0.4, head_v - way * 0.3, 0.55, 0.34, 0.52, 0.62, Color(0.95, 0.95, 0.93), false)
		# Bedside tables, one with a lamp.
		for side in [-1.0, 1.0]:
			var table_u: float = middle + side * 1.1
			if _claim(table_u, head_v - way * 0.25, 0.5, 0.45):
				_put(table_u, head_v - way * 0.25, 0.46, 0.4, 0.0, 0.5, WOOD)
				if side > 0.0:
					_put(table_u, head_v - way * 0.25, 0.05, 0.05, 0.5, 0.65, DARK, false)
					_put(table_u, head_v - way * 0.25, 0.22, 0.22, 0.62, 0.84, Color(0.95, 0.88, 0.68), false)
		var rug: Color = RUGS[(_pick + 1) % RUGS.size()]
		if _fits(middle, bed_v - way * 1.5, 2.2, 1.0):
			_flat(middle - 1.0, middle + 1.0, bed_v - way * 1.5 - 0.5, bed_v - way * 1.5 + 0.5, 0.014, rug)
	# A wardrobe against the near wall and a chest of drawers beside it.
	var wardrobe_v := _back(wall, way, 0.32)
	if _claim(u0 + 0.8, wardrobe_v, 1.3, 0.6):
		_put(u0 + 0.8, wardrobe_v, 1.2, 0.55, 0.0, 2.0, PALE_WOOD)
		_put(u0 + 0.8, wardrobe_v + way * 0.28, 0.012, 0.012, 0.1, 1.9, WOOD, false)
		_put(u0 + 0.35, wardrobe_v + way * 0.28, 0.03, 0.03, 0.95, 1.15, STEEL, false)
		_put(u0 + 1.25, wardrobe_v + way * 0.28, 0.03, 0.03, 0.95, 1.15, STEEL, false)
	if span >= 3.6 and _claim(u1 - 0.7, wardrobe_v - way * 0.05, 1.0, 0.55):
		_put(u1 - 0.7, wardrobe_v - way * 0.05, 0.95, 0.45, 0.0, 0.85, PALE_WOOD)


## A bathroom along the back wall: bath, toilet and a basin on a cupboard with a mirror.
func _bathroom(u0: float, u1: float, wall: float) -> void:
	var span := u1 - u0
	if span < 2.8:
		return
	# The bath, from the near end.
	var bath_u := u0 + 0.95
	var bath_v := wall - 0.45
	if _claim(bath_u, bath_v, 1.8, 0.85):
		_put(bath_u, bath_v, 1.7, 0.75, 0.0, 0.56, WHITE)
		_put(bath_u, bath_v, 1.5, 0.55, 0.52, 0.565, Color(0.78, 0.86, 0.90), false)
		_put(bath_u - 0.75, bath_v + 0.3, 0.04, 0.04, 0.56, 0.7, STEEL, false)
	# The toilet at the far end, facing along the room.
	var toilet_u := u1 - 0.4
	var toilet_v := wall - 0.4
	if _claim(toilet_u, toilet_v, 0.5, 0.75):
		_put(toilet_u, toilet_v, 0.36, 0.5, 0.0, 0.4, WHITE)
		_put(toilet_u, toilet_v + 0.26, 0.38, 0.18, 0.4, 0.82, WHITE)
	# The basin and a mirror between them.
	var basin_u := (u0 + 1.9 + u1 - 0.8) * 0.5
	if basin_u - u0 > 1.9 and u1 - basin_u > 0.8 and _claim(basin_u, wall - 0.3, 0.7, 0.55):
		_put(basin_u, wall - 0.3, 0.6, 0.45, 0.0, 0.82, PALE_WOOD)
		_put(basin_u, wall - 0.3, 0.5, 0.36, 0.82, 0.86, WHITE, false)
		_put(basin_u, wall + 0.07, 0.55, 0.02, 1.15, 1.9, Color(0.72, 0.84, 0.90), false)


## The front door itself, hinged at one side of the doorway. It starts shut; RoadChunk.toggle_door
## swings it. The root keeps the swinging part in the "leaf" meta.
func _door(root: Node3D, entrance: Dictionary, material: Material) -> void:
	var a: Vector2 = entrance["a"]
	var along: Vector2 = entrance["along"]
	var from: float = entrance["from"]
	var wide: float = float(entrance["to"]) - from
	var hinge := a + along * from
	var frame := Node3D.new()
	frame.name = "DoorFrame"
	# Its x axis runs along the wall, its z axis into the house.
	frame.position = Vector3(hinge.x, float(entrance["floor"]) + 0.02, hinge.y)
	frame.rotation.y = atan2(-along.y, along.x)
	root.add_child(frame)
	var leaf := Node3D.new()
	leaf.name = "Door"
	frame.add_child(leaf)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var paint: Color = DOORS[int(entrance["pick"]) % DOORS.size()]
	var metal := Color(0.75, 0.76, 0.78)
	for part in [[Vector3(0.02, 0.0, -0.025), Vector3(wide - 0.02, DOOR_HIGH - 0.03, 0.025), paint],
			[Vector3(wide - 0.2, 0.98, 0.025), Vector3(wide - 0.1, 1.04, 0.075), metal],
			[Vector3(wide - 0.2, 0.98, -0.075), Vector3(wide - 0.1, 1.04, -0.025), metal]]:
		_local_box(verts, norms, cols, part[0], part[1], part[2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	leaf.add_child(instance)
	var shape := BoxShape3D.new()
	shape.size = Vector3(wide - 0.04, DOOR_HIGH - 0.03, 0.06)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(wide * 0.5, (DOOR_HIGH - 0.03) * 0.5, 0.0)
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_BUILDING
	body.collision_mask = 0
	body.set_meta("surface", "building")
	body.add_child(collision)
	leaf.add_child(body)
	root.set_meta("leaf", leaf)


## A box between two corners, in the node's own space. Painted as plain wall (no windows).
func _local_box(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray,
		low: Vector3, high: Vector3, color: Color) -> void:
	var paint := Color(color, 0.15)
	var corner := func(x: bool, y: bool, z: bool) -> Vector3:
		return Vector3(high.x if x else low.x, high.y if y else low.y, high.z if z else low.z)
	var faces := [
		[Vector3.RIGHT, [corner.call(true, false, false), corner.call(true, false, true), corner.call(true, true, true), corner.call(true, true, false)]],
		[Vector3.LEFT, [corner.call(false, false, true), corner.call(false, false, false), corner.call(false, true, false), corner.call(false, true, true)]],
		[Vector3.UP, [corner.call(false, true, false), corner.call(true, true, false), corner.call(true, true, true), corner.call(false, true, true)]],
		[Vector3.BACK, [corner.call(false, false, true), corner.call(true, false, true), corner.call(true, true, true), corner.call(false, true, true)]],
		[Vector3.FORWARD, [corner.call(true, false, false), corner.call(false, false, false), corner.call(false, true, false), corner.call(true, true, false)]]]
	for face in faces:
		var quad: Array = face[1]
		for index in [0, 1, 2, 0, 2, 3]:
			verts.append(quad[index])
			norms.append(face[0])
			cols.append(paint)


func _node(material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "HouseInterior"
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(instance)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_solid)
	shape.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_BUILDING
	body.collision_mask = 0
	body.set_meta("surface", "building")
	body.add_child(collision)
	root.add_child(body)
	return root
