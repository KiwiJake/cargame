extends RefCounted
## A newer New Zealand house: brick walls, dark hip roof, a gable with two tall
## windows, a sectional garage door, a concrete driveway, a letterbox, a boulder,
## young maples and shrubs. Used only in the areas listed in config/house_styles.json.
##
## The house's SHAPE and place come from the map. Doors, windows, colours and the
## garden are invented: no map has them. Safe to call from a worker thread.
##
## The shader (building.gdshader) tells surfaces apart by the colour's alpha:
const PLAIN := 0.15  # Painted parts and the garden: no windows, no roof ribs.
const GLASS := 0.25
const BRICK := 0.75

const BRICKS := [Color(0.82, 0.74, 0.57), Color(0.84, 0.77, 0.62), Color(0.80, 0.71, 0.54),
	Color(0.68, 0.65, 0.60), Color(0.58, 0.34, 0.25)]
const ROOF := Color(0.20, 0.21, 0.23)
const TRIM := Color(0.11, 0.12, 0.13)
const WHITE := Color(0.92, 0.92, 0.90)
const CLADDING := Color(0.52, 0.52, 0.50)
const CONCRETE := Color(0.62, 0.61, 0.59)
## Height of the walls to the eaves.
const WALL := 2.6
const GARAGE_WIDE := 4.8
const BAY_WIDE := 4.4
## How far the gable bay stands out from the wall.
const BAY_OUT := 0.6
## The doorway cut in the front wall.
const DOOR_WIDE := 1.0

var _builder  # The building builder, for walls, roof and collision.
var _ground: Callable
var _a := Vector2.ZERO  # Start of the wall being decorated.
var _along := Vector2.RIGHT
var _out := Vector2.UP
var _door := {}  # The front door: {a (start of its wall), out, from, to}.


## "streets" is [[a, b, half width], ...] near the house. "points" runs anticlockwise
## as the builder leaves it, "high" is the highest ground under the house.
func build(builder, points: PackedVector2Array, box: Dictionary, base: float, high: float,
		pick: int, ground: Callable, streets: Array) -> void:
	_builder = builder
	_ground = ground
	var top := high + WALL
	var brick: Color = BRICKS[pick % BRICKS.size()]
	brick.a = BRICK
	var rise := clampf(float(box["half_short"]) * 0.45, 1.2, 2.4)
	builder._add_pitched_roof(points, box, top, rise, true, ROOF, brick)
	_fascia(points, top)

	var middle := Vector2.ZERO
	for point in points:
		middle += point / float(points.size())
	var street := _nearest(middle, streets)
	var toward := Vector2.ZERO
	if not street.is_empty():
		toward = ((street["spot"] as Vector2) - middle).normalized()

	# Walls facing the street, longest first; the rest get ordinary windows.
	var fronts: Array = []
	var others: Array = []
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var direction := (b - a).normalized()
		var normal := Vector2(direction.y, -direction.x)
		var length := a.distance_to(b)
		if length >= 3.0 and toward != Vector2.ZERO and normal.dot(toward) > 0.7:
			fronts.append([length, a, b])
		else:
			others.append([length, a, b])
	fronts.sort_custom(func(first: Array, second: Array) -> bool: return first[0] > second[0])
	for wall in others:
		_face(wall[1], wall[2])
		var count := floori((float(wall[0]) - 0.8) / 3.4)
		for k in count:
			var centre: float = float(wall[0]) * (float(k) + 0.5) / count
			_window(centre - 0.8, centre + 0.8, high + 0.85, high + 2.15, 2)

	var garage_done := false
	var door_done := false
	@warning_ignore("integer_division")
	var mirrored := (pick / 3) % 2 == 0
	var garden_wall: Array = []
	for number in fronts.size():
		var wall: Array = fronts[number]
		var length: float = wall[0]
		_face(wall[1], wall[2])
		var used := 0.25  # Metres of this wall already taken, from its "start" side.
		if number == 0:
			garden_wall = wall
			if length >= BAY_WIDE + GARAGE_WIDE + 0.8:
				_gable_bay(_place(used, BAY_WIDE, length, mirrored), high, base, brick)
				used += BAY_WIDE + 0.35
			if length - used >= GARAGE_WIDE + 0.25:
				var left := _place(used, GARAGE_WIDE, length, mirrored)
				_garage(left, high)
				_driveway(left + GARAGE_WIDE * 0.5, streets, pick)
				garage_done = true
				used += GARAGE_WIDE + 0.35
		if not door_done and length - used >= 1.7:
			_front_door(_place(used, 1.5, length, mirrored), high)
			door_done = true
			used += 1.85
		while length - used >= 1.25:
			var left := _place(used, 1.0, length, mirrored)
			_window(left, left + 1.0, high + 0.25, high + 2.3, 1)
			used += 2.3
	if not garden_wall.is_empty():
		_face(garden_wall[1], garden_wall[2])
		_garden(float(garden_wall[0]), streets, pick, mirrored, garage_done)
	# The walls, with the front door left open so that it can be walked through.
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var span: Array = []
		if not _door.is_empty() and _door["a"] == a:
			span = [_door["from"], _door["to"]]
		var cut: bool = builder._add_wall(a, b, base, high, top, brick, true, span)
		if cut and not span.is_empty():
			builder.add_entrance(points, box, high, top, pick, a, (b - a).normalized(),
				_door["out"], _door["from"], _door["to"])


## Distance along the wall of something "wide" that starts "used" metres in, counted
## from one end or, mirrored, from the other.
func _place(used: float, wide: float, length: float, mirrored: bool) -> float:
	return length - used - wide if mirrored else used


func _face(a: Vector2, b: Vector2) -> void:
	_a = a
	_along = (b - a).normalized()
	_out = Vector2(_along.y, -_along.x)


## A point "s" metres along the wall and "out" metres in front of it.
func _at(s: float, y: float, out := 0.0) -> Vector3:
	var flat := _a + _along * s + _out * out
	return Vector3(flat.x, y, flat.y)


func _panel(s0: float, s1: float, y0: float, y1: float, out: float, color: Color,
		alpha := PLAIN) -> void:
	_quad(_at(s0, y0, out), _at(s1, y0, out), _at(s1, y1, out), _at(s0, y1, out),
		Vector3(_out.x, 0.0, _out.y), Color(color, alpha))


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	for corner in [a, b, c, a, c, d]:
		_builder._vertex(corner, normal, color, Vector2.ZERO, Vector2.ZERO)


## A white framed window with "panes" side by side and a sill.
func _window(s0: float, s1: float, y0: float, y1: float, panes: int, out := 0.0) -> void:
	_panel(s0 - 0.06, s1 + 0.06, y0 - 0.06, y1 + 0.06, out + 0.025, WHITE)
	_panel(s0, s1, y0, y1, out + 0.035, Color(0.10, 0.13, 0.17), GLASS)
	for k in range(1, panes):
		var s := lerpf(s0, s1, float(k) / panes)
		_panel(s - 0.025, s + 0.025, y0, y1, out + 0.045, WHITE)
	if y1 - y0 > 1.6:
		_panel(s0, s1, y0 + 0.62, y0 + 0.68, out + 0.045, WHITE)
	_panel(s0 - 0.1, s1 + 0.1, y0 - 0.12, y0 - 0.06, out + 0.07, Color(0.55, 0.52, 0.47))


func _garage(s: float, floor_y: float) -> void:
	_panel(s - 0.14, s + GARAGE_WIDE + 0.14, floor_y - 0.25, floor_y + 2.3, 0.02, WHITE)
	_panel(s, s + GARAGE_WIDE, floor_y - 0.25, floor_y + 2.18, 0.03, Color(0.20, 0.19, 0.18))
	for k in 5:
		var low := floor_y - 0.2 + k * 0.47
		_panel(s + 0.02, s + GARAGE_WIDE - 0.02, low, low + 0.44, 0.04,
			Color(0.37, 0.35, 0.32).lightened(0.025 * k))


func _front_door(s: float, floor_y: float) -> void:
	# The opening itself is cut in the wall (see build); this is its frame, the sidelight
	# beside it and the lintel.
	_door = {"a": _a, "out": _out, "from": s + 0.05, "to": s + 0.05 + DOOR_WIDE}
	var opening: float = _door["to"]
	_panel(s - 0.04, s + 0.05, floor_y - 0.1, floor_y + 2.2, 0.025, WHITE)
	_panel(opening, opening + 0.09, floor_y - 0.1, floor_y + 2.2, 0.025, WHITE)
	_panel(s - 0.04, opening + 0.09, floor_y + 2.1, floor_y + 2.2, 0.03, WHITE)
	_panel(opening + 0.09, s + 1.5, floor_y - 0.1, floor_y + 2.25, 0.025, WHITE)
	_panel(opening + 0.15, s + 1.44, floor_y + 0.15, floor_y + 2.18, 0.035, Color(0.10, 0.13, 0.17),
		GLASS)


## The gable that stands forward of the front wall, with two tall windows, grey
## boards above them and a narrow conifer between.
func _gable_bay(s: float, floor_y: float, base: float, brick: Color) -> void:
	var eaves := floor_y + WALL
	var apex := eaves + 1.5
	var s1 := s + BAY_WIDE
	var mid := s + BAY_WIDE * 0.5
	var front := Vector3(_out.x, 0.0, _out.y)
	var side := Vector3(_along.x, 0.0, _along.y)
	# Walls, with the brick courses measured along and up.
	_brick(_at(s, base, BAY_OUT), _at(s1, base, BAY_OUT), _at(s1, eaves, BAY_OUT),
		_at(s, eaves, BAY_OUT), front, brick, floor_y, BAY_WIDE)
	_brick(_at(s, base, 0.0), _at(s, base, BAY_OUT), _at(s, eaves, BAY_OUT),
		_at(s, eaves, 0.0), -side, brick, floor_y, BAY_OUT)
	_brick(_at(s1, base, BAY_OUT), _at(s1, base, 0.0), _at(s1, eaves, 0.0),
		_at(s1, eaves, BAY_OUT), side, brick, floor_y, BAY_OUT)
	var peak := _at(mid, apex, BAY_OUT)
	for corner in [_at(s, eaves, BAY_OUT), _at(s1, eaves, BAY_OUT), peak]:
		var along_wall: float = Vector2(corner.x - _a.x, corner.z - _a.y).dot(_along) - s
		_builder._vertex(corner, front, brick, Vector2(along_wall, corner.y - floor_y), Vector2.ZERO)
	for corner in [_at(s, base, BAY_OUT), _at(s1, base, BAY_OUT), _at(s1, eaves, BAY_OUT),
			_at(s, base, BAY_OUT), _at(s1, eaves, BAY_OUT), _at(s, eaves, BAY_OUT)]:
		_builder.add_solid(corner)
	# Two roof slopes running back into the main roof, with dark boards on the edge.
	var lip := BAY_OUT + 0.35
	var back := -2.6
	for edge in [[s - 0.3, -1.0], [s1 + 0.3, 1.0]]:
		var low_s: float = edge[0]
		var low_y := eaves - 0.2
		var high_y := apex + 0.04
		var slope := Vector3(_along.x * float(edge[1]) * 0.6, 0.8, _along.y * float(edge[1]) * 0.6)
		# Corners go round the other way on the second slope, so both face upwards.
		var near_low := _at(low_s, low_y, lip)
		var far_low := _at(low_s, low_y, back)
		var near_high := _at(mid, high_y, lip)
		var far_high := _at(mid, high_y, back)
		var board_low := _at(low_s, low_y - 0.18, lip + 0.01)
		var board_low_top := _at(low_s, low_y + 0.03, lip + 0.01)
		var board_high := _at(mid, high_y - 0.18, lip + 0.01)
		var board_high_top := _at(mid, high_y + 0.03, lip + 0.01)
		var board := Color(TRIM, PLAIN)
		if float(edge[1]) < 0.0:
			_quad(near_low, near_high, far_high, far_low, slope.normalized(), Color(ROOF, 0.0))
			_quad(board_low, board_high, board_high_top, board_low_top, front, board)
		else:
			_quad(near_high, near_low, far_low, far_high, slope.normalized(), Color(ROOF, 0.0))
			_quad(board_high, board_low, board_low_top, board_high_top, front, board)
	for window_at in [s + 0.55, s1 - 1.35]:
		_window(window_at, window_at + 0.8, floor_y + 0.2, floor_y + 2.35, 1, BAY_OUT)
		# Grey boards above, following the slope of the roof.
		var left: float = window_at - 0.06
		var right: float = window_at + 0.86
		var rake := (apex - eaves) / (BAY_WIDE * 0.5)
		var top_left := minf(eaves + (left - s) * rake, eaves + (s1 - left) * rake) - 0.2
		var top_right := minf(eaves + (right - s) * rake, eaves + (s1 - right) * rake) - 0.2
		_quad(_at(left, floor_y + 2.41, BAY_OUT + 0.02), _at(right, floor_y + 2.41, BAY_OUT + 0.02),
			_at(right, maxf(top_right, floor_y + 2.45), BAY_OUT + 0.02),
			_at(left, maxf(top_left, floor_y + 2.45), BAY_OUT + 0.02), front, Color(CLADDING, PLAIN))
	var foot := _at(mid, 0.0, BAY_OUT + 0.45)
	foot.y = _ground.call(Vector2(foot.x, foot.z))
	_conifer(foot, 3.0, 0.34)


func _brick(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, brick: Color,
		floor_y: float, wide: float) -> void:
	var corners := [a, b, c, d]
	var coords := [Vector2(0.0, a.y - floor_y), Vector2(wide, b.y - floor_y),
		Vector2(wide, c.y - floor_y), Vector2(0.0, d.y - floor_y)]
	for index in [0, 1, 2, 0, 2, 3]:
		_builder._vertex(corners[index], normal, brick, coords[index], Vector2.ZERO)


## Dark boards round the edge of the roof.
func _fascia(points: PackedVector2Array, top: float) -> void:
	var grown := Geometry2D.offset_polygon(points, 0.37, Geometry2D.JOIN_MITER)
	if grown.size() != 1 or grown[0].size() < 3:
		return
	var ring: PackedVector2Array = grown[0]
	if Geometry2D.is_polygon_clockwise(ring) != Geometry2D.is_polygon_clockwise(points):
		ring.reverse()
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var direction := (b - a).normalized()
		_quad(Vector3(a.x, top - 0.16, a.y), Vector3(b.x, top - 0.16, b.y),
			Vector3(b.x, top + 0.03, b.y), Vector3(a.x, top + 0.03, a.y),
			Vector3(direction.y, 0.0, -direction.x), Color(TRIM, PLAIN))


# ---------------------------------------------------------------------- the front yard
## Concrete from the garage to the road, and the letterbox beside it.
func _driveway(s: float, streets: Array, pick: int) -> void:
	var start := _a + _along * s
	var reach := -1.0
	for step in range(2, 61):
		var spot := start + _out * (step * 0.5)
		var street := _nearest(spot, streets)
		if not street.is_empty() and float(street["gap"]) <= 0.15:
			reach = step * 0.5
			break
	if reach < 2.0:
		return
	var pieces := ceili(reach)
	for k in pieces:
		var t0 := float(k) / pieces
		var t1 := float(k + 1) / pieces
		var w0 := lerpf(2.6, 1.9, t0)
		var w1 := lerpf(2.6, 1.9, t1)
		_slab(start, reach * t0, reach * t1, w0, w1,
			CONCRETE.darkened(0.04 * float(k % 2)))
	# The street planner parks a car just inside the front of the section.
	var gate := start + _out * maxf(reach - 2.4, 0.5)
	_builder.driveways.append([gate, -_out])
	if reach > 4.5:
		@warning_ignore("integer_division")
		var beside := start + _along * (2.45 if (pick / 5) % 2 == 0 else -2.45) \
			+ _out * (reach - 2.6)
		_letterbox(beside)


func _slab(start: Vector2, from: float, to: float, wide_from: float,
		wide_to: float, color: Color) -> void:
	var corners: Array = []
	for item in [[from, wide_from], [from, -wide_from], [to, -wide_to], [to, wide_to]]:
		var flat: Vector2 = start + _out * float(item[0]) + _along * float(item[1])
		corners.append(Vector3(flat.x, float(_ground.call(flat)) + 0.11, flat.y))
	_quad(corners[0], corners[1], corners[2], corners[3], Vector3.UP, Color(color, PLAIN))


func _letterbox(at: Vector2) -> void:
	var y: float = _ground.call(at)
	_box(Vector3(at.x, y + 0.45, at.y), Vector3(0.42, 0.9, 0.42), Color(0.78, 0.72, 0.60))
	_box(Vector3(at.x, y + 0.94, at.y), Vector3(0.52, 0.08, 0.52), Color(0.86, 0.83, 0.74))
	var face := at + _out * 0.22
	_box(Vector3(face.x, y + 0.62, face.y), Vector3(0.24, 0.3, 0.04), Color(0.28, 0.29, 0.30))


## Pebbles and shrubs along the wall, a boulder and young trees on the lawn.
func _garden(length: float, streets: Array, pick: int, mirrored: bool, has_garage: bool) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = pick
	# The garage end of the wall stays clear for the driveway.
	var from := 0.4
	var to := length - 0.4
	if has_garage:
		# With a gable bay the lawn is in front of it; without, beyond the garage.
		var low := 0.4
		var high := minf(BAY_WIDE + 0.6, length - 0.4)
		if length < BAY_WIDE + GARAGE_WIDE + 0.8:
			low = GARAGE_WIDE + 0.65
			high = length - 0.4
		from = length - high if mirrored else low
		to = length - low if mirrored else high
	if to - from < 1.5:
		return
	var s := from
	while s < to:
		var next := minf(s + 1.0, to)
		var corners: Array = []
		for item in [[next, 0.05], [s, 0.05], [s, 0.75], [next, 0.75]]:
			var flat: Vector2 = _a + _along * float(item[0]) + _out * float(item[1])
			corners.append(Vector3(flat.x, float(_ground.call(flat)) + 0.06, flat.y))
		_quad(corners[0], corners[1], corners[2], corners[3], Vector3.UP,
			Color(Color(0.52, 0.51, 0.49), PLAIN))
		s = next
	for k in 3:
		var spot := _a + _along * random.randf_range(from, to) + _out * 0.5
		var radius := random.randf_range(0.22, 0.42)
		_ball(Vector3(spot.x, float(_ground.call(spot)) + radius * 0.7, spot.y),
			Vector3(radius, radius * 0.85, radius),
			Color(0.17, 0.33, 0.12).lightened(random.randf_range(0.0, 0.18)), 0.18, random)
	# Out on the lawn, only where there is room between the house and the footpath.
	var front := _nearest(_a + _along * (from + to) * 0.5, streets)
	if front.is_empty():
		return
	# How far out the lawn reaches: the street edge less the footpath.
	var lawn := clampf(float(front["gap"]) - 2.4, 1.5, 6.0)
	for k in 4:
		var spot := _a + _along * lerpf(from, to, (k + random.randf_range(0.25, 0.75)) / 4.0) \
			+ _out * random.randf_range(1.4, lawn)
		var street := _nearest(spot, streets)
		if street.is_empty() or float(street["gap"]) < 2.2:
			continue
		var y: float = _ground.call(spot)
		match (pick + k) % 4:
			0, 2:
				_maple(Vector3(spot.x, y, spot.y), random.randf_range(2.1, 2.9), random)
			1:
				_weeping(Vector3(spot.x, y, spot.y), random)
			3:
				_ball(Vector3(spot.x, y + 0.28, spot.y), Vector3(0.75, 0.48, 0.55),
					Color(0.47, 0.46, 0.44), 0.22, random)


## A young maple: a thin trunk and a light, open crown.
func _maple(foot: Vector3, height: float, random: RandomNumberGenerator) -> void:
	_box(foot + Vector3(0.0, height * 0.3, 0.0), Vector3(0.07, height * 0.62, 0.07),
		Color(0.42, 0.34, 0.26))
	var leaf := Color(0.30, 0.50, 0.14).lightened(random.randf_range(0.0, 0.12))
	_ball(foot + Vector3(0.0, height * 0.72, 0.0), Vector3(0.55, height * 0.24, 0.55), leaf,
		0.3, random)
	for k in 4:
		var angle := k * TAU / 4.0 + random.randf()
		_ball(foot + Vector3(cos(angle) * 0.38, height * random.randf_range(0.55, 0.85),
			sin(angle) * 0.38), Vector3(0.32, 0.3, 0.32), leaf.darkened(0.06 * (k % 2)), 0.35, random)


## A weeping tree: a mop of drooping branches almost down to the grass.
func _weeping(foot: Vector3, random: RandomNumberGenerator) -> void:
	_box(foot + Vector3(0.0, 0.5, 0.0), Vector3(0.12, 1.0, 0.12), Color(0.36, 0.29, 0.22))
	var leaf := Color(0.38, 0.46, 0.13)
	_ball(foot + Vector3(0.0, 1.05, 0.0), Vector3(0.95, 0.55, 0.95), leaf, 0.22, random)
	for k in 9:
		var angle := k * TAU / 9.0
		_ball(foot + Vector3(cos(angle) * 0.8, 0.68, sin(angle) * 0.8), Vector3(0.24, 0.55, 0.24),
			leaf.darkened(0.04 * (k % 3)), 0.3, random)


func _conifer(foot: Vector3, height: float, radius: float) -> void:
	var color := Color(0.13, 0.30, 0.12)
	var rings := [[0.05, 0.5], [0.25, 1.0], [0.6, 0.95], [0.85, 0.65], [1.0, 0.02]]
	for r in range(1, rings.size()):
		for side in 9:
			var corners: Array = []
			for item in [[side, r - 1], [side + 1, r - 1], [side + 1, r], [side, r]]:
				var angle := TAU * float(item[0]) / 9.0
				var ring: Array = rings[item[1]]
				corners.append(foot + Vector3(cos(angle) * radius * float(ring[1]),
					height * float(ring[0]), sin(angle) * radius * float(ring[1])))
			var out := Vector3(cos(TAU * (side + 0.5) / 9.0), 0.2, sin(TAU * (side + 0.5) / 9.0))
			_quad(corners[0], corners[1], corners[2], corners[3], out.normalized(),
				Color(color.lightened(0.03 * (side % 3)), PLAIN))


## A lumpy ball: shrubs, tree crowns and rocks.
func _ball(centre: Vector3, size: Vector3, color: Color, lump: float,
		random: RandomNumberGenerator) -> void:
	var sides := 7
	var bands := 4
	var points: Array = []
	for band in bands + 1:
		var lat := PI * float(band) / bands
		var ring: Array = []
		for side in sides:
			var lon := TAU * float(side) / sides
			var swell := 1.0 + (random.randf_range(-lump, lump) if band > 0 and band < bands else 0.0)
			ring.append(Vector3(sin(lat) * cos(lon), cos(lat), sin(lat) * sin(lon)) * size * swell)
		points.append(ring)
	for band in bands:
		for side in sides:
			var next := (side + 1) % sides
			var corners := [points[band + 1][side], points[band + 1][next], points[band][next],
				points[band][side]]
			for index in [0, 1, 2, 0, 2, 3]:
				var offset: Vector3 = corners[index]
				_builder._vertex(centre + offset, (offset / size).normalized(),
					Color(color, PLAIN), Vector2.ZERO, Vector2.ZERO)


func _box(centre: Vector3, size: Vector3, color: Color) -> void:
	var half := size * 0.5
	var u := Vector3(_along.x, 0.0, _along.y)
	var w := Vector3(_out.x, 0.0, _out.y)
	for face in [[u, -w, half.x, half.z], [-u, w, half.x, half.z], [w, u, half.z, half.x],
			[-w, -u, half.z, half.x]]:
		var normal: Vector3 = face[0]
		var across: Vector3 = face[1]
		var middle: Vector3 = centre + normal * float(face[2])
		var wide: Vector3 = across * float(face[3])
		var up := Vector3(0.0, half.y, 0.0)
		_quad(middle - wide - up, middle + wide - up, middle + wide + up, middle - wide + up,
			normal, Color(color, PLAIN))
	var top := centre + Vector3(0.0, half.y, 0.0)
	_quad(top + u * half.x - w * half.z, top - u * half.x - w * half.z,
		top - u * half.x + w * half.z, top + u * half.x + w * half.z, Vector3.UP, Color(color, PLAIN))


## The nearest street: {"spot": point on its middle line, "gap": metres to its edge}.
static func _nearest(point: Vector2, streets: Array) -> Dictionary:
	var found: Dictionary = {}
	var best := 60.0
	for street in streets:
		var closest := Geometry2D.get_closest_point_to_segment(point, street[0], street[1])
		var gap := point.distance_to(closest) - float(street[2])
		if gap < best:
			best = gap
			found = {"spot": closest, "gap": gap}
	return found
