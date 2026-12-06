extends "res://src/buildings/modern_house.gd"
## Slattery & Sons on the corner of Quay Street and Britomart Place in Auckland, from the
## owner's photo: a red brick Edwardian building with sandstone bands and cornice, tall
## green-framed windows, a big arched entrance, a low tiled roof behind a parapet, green and
## white umbrellas, green planter boxes along the footpath and cabbage trees.
##
## The building's SHAPE and place come from the map, and so does the rest of the street.
## Window and bay spacing, heights and colours are estimated by eye from one photo: a
## likeness, not a survey. The name is not drawn on the building (the game already draws
## shop names). Safe to call from a worker thread.

const HEIGHT := 8.4
const BRICK_RED := Color(0.55, 0.25, 0.18)
const SAND := Color(0.76, 0.58, 0.36)
const GREEN := Color(0.09, 0.29, 0.20)
const TILE := Color(0.60, 0.27, 0.17)
const SAGE := Color(0.36, 0.48, 0.37)
const CANVAS := Color(0.93, 0.93, 0.88)
const DARK_GLASS := Color(0.12, 0.15, 0.18)
## One window bay, and the height of the sills and the tops of the tall windows.
const BAY := 5.2
const SILL := 2.3
const SIGN_GREEN := Color(0.07, 0.22, 0.13)
const GOLD := Color(0.93, 0.80, 0.48)
const NAME := "SLATTERY & SONS"
const HEAD := 5.9
const ARCH_HALF := 1.25
const ARCH_SPRING := 2.7
const ARCH_STEPS := 12


func build(builder, points: PackedVector2Array, box: Dictionary, base: float, high: float,
		pick: int, ground: Callable, streets: Array) -> void:
	_builder = builder
	_ground = ground
	# The pub's floor sits at the lowest ground under it, as a real street-corner pub does,
	# instead of at the highest. On a slope that removes the tall grey block foundation, and the
	# doors open straight onto the footpath. Higher ground along the wall just covers its foot.
	high = minf(high, base + 0.3)
	var top := high + HEIGHT
	var brick := BRICK_RED.lightened(float(pick % 5) * 0.02)
	brick.a = BRICK
	for i in points.size():
		builder._add_wall(points[i], points[(i + 1) % points.size()], base, high, top, brick, true)
	# The tiled roof sits behind the parapet, so it stays inside the walls.
	var inside := Geometry2D.offset_polygon(points, -0.5, Geometry2D.JOIN_MITER)
	var roof_points := points
	if inside.size() == 1 and inside[0].size() >= 3:
		roof_points = inside[0]
		if Geometry2D.is_polygon_clockwise(roof_points) != Geometry2D.is_polygon_clockwise(points):
			roof_points.reverse()
	var rise := clampf(float(box["half_short"]) * 0.4, 1.2, 2.6)
	builder._add_pitched_roof(roof_points, box, top - 1.0, rise, true, TILE, brick)

	var walls: Array = []
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		walls.append([a.distance_to(b), a, b])
	walls.sort_custom(func(first: Array, second: Array) -> bool: return first[0] > second[0])
	var trees_done := false
	for wall: Array in walls:
		var length: float = wall[0]
		var a: Vector2 = wall[1]
		var b: Vector2 = wall[2]
		if length < 2.0:
			continue
		_face(a, b)
		_coping(length, top)
		if length >= BAY * 0.8 and _faces_street(a, b, streets):
			_front(length, base, high, streets, pick, not trees_done)
			trees_done = true
		else:
			_side(length, high)


## True if this wall's outside looks at a street close by.
func _faces_street(a: Vector2, b: Vector2, streets: Array) -> bool:
	var middle := (a + b) * 0.5
	var street := _nearest(middle, streets)
	if street.is_empty() or float(street["gap"]) > 12.0:
		return false
	var direction := (b - a).normalized()
	var normal := Vector2(direction.y, -direction.x)
	return normal.dot(((street["spot"] as Vector2) - middle).normalized()) > 0.6


## A triangle that faces the side "toward" points to, whichever way round it is given.
func _flat(a: Vector3, b: Vector3, c: Vector3, toward: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(toward) < 0.0:
		normal = -normal
	# Godot draws the clockwise side as the front.
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var swap := b
		b = c
		c = swap
	for corner: Vector3 in [a, b, c]:
		_builder._vertex(corner, normal, color, Vector2.ZERO, Vector2.ZERO)


## A rectangle, any corner order, facing "toward".
func _rect(a: Vector3, b: Vector3, c: Vector3, d: Vector3, toward: Vector3, color: Color) -> void:
	_flat(a, b, c, toward, color)
	_flat(a, c, d, toward, color)


## Sandstone cap on the parapet and the cornice band below it.
func _coping(length: float, top: float) -> void:
	_panel(-0.2, length + 0.2, top - 0.05, top + 0.35, 0.18, SAND)
	_rect(_at(-0.2, top + 0.35, 0.18), _at(length + 0.2, top + 0.35, 0.18),
		_at(length + 0.2, top + 0.35, 0.0), _at(-0.2, top + 0.35, 0.0), Vector3.UP, Color(SAND, PLAIN))
	_panel(0.0, length, top - 1.9, top - 1.45, 0.12, SAND)


func _front(length: float, base: float, high: float, streets: Array, pick: int,
		with_trees: bool) -> void:
	var bays := maxi(1, roundi(length / BAY))
	var pitch := length / float(bays)
	var arch_bay := clampi(roundi(float(bays) * 0.38 - 0.5), 0, bays - 1)
	# The ground can slope along the wall, so the plinth stays low above its lowest point.
	# The plinth stops either side of the entrance, which goes right down to the footpath.
	var door_at := pitch * (float(arch_bay) + 0.5)
	var gap := ARCH_HALF + 0.5
	var plinth_top := minf(high + 0.7, base + 1.0)
	if door_at - gap > 0.1:
		_panel(0.0, door_at - gap, base - 0.1, plinth_top, 0.04, SAND.darkened(0.15))
	if door_at + gap < length - 0.1:
		_panel(door_at + gap, length, base - 0.1, plinth_top, 0.04, SAND.darkened(0.15))
	_panel(0.0, length, high + SILL - 0.3, high + SILL - 0.12, 0.08, SAND)
	_panel(0.0, length, high + HEAD + 0.3, high + HEAD + 0.5, 0.08, SAND)
	for k in bays:
		var middle := pitch * (float(k) + 0.5)
		if k == arch_bay:
			# The doors go down to the bottom of the wall, the lowest ground under the building.
			_arch_door(middle, high, base)
			_name_board(middle, high)
		else:
			_tall_window(middle, high)
	if with_trees:
		_no_entry(0.7, 1.0)
		_menu_board(1.9)
	var random := RandomNumberGenerator.new()
	random.seed = pick
	# Planter boxes along the footpath, wherever there is room beside the road.
	var s := 0.6
	while s < length - 1.2:
		var run := minf(random.randf_range(3.0, 5.0), length - 0.6 - s)
		if run >= 1.5 and _room(s + run * 0.5, 4.6, streets, 1.4) \
				and (not with_trees or absf(s + run * 0.5 - pitch * (float(arch_bay) + 0.5)) > 1.6):
			_planter(s + run * 0.5, run, 4.6, random)
		s += run + 0.35
	# Umbrellas, each with room to spare beside the road.
	var umbrella_at := 3.5
	while umbrella_at < length - 1.5:
		if _room(umbrella_at, 2.7, streets, 2.2):
			var spot := _a + _along * umbrella_at + _out * 2.7
			_umbrella(Vector3(spot.x, float(_ground.call(spot)), spot.y))
		umbrella_at += 7.0
	if with_trees:
		var door := pitch * (float(arch_bay) + 0.5)
		for item: Array in [[door - 2.3, 1.7, 3.6], [door + 3.4, 2.4, 2.9], [length - 1.5, 2.0, 3.3]]:
			if float(item[0]) > 0.5 and float(item[0]) < length - 0.5 \
					and _room(float(item[0]), float(item[1]), streets, 1.6):
				var spot := _a + _along * float(item[0]) + _out * float(item[1])
				_cabbage_tree(Vector3(spot.x, float(_ground.call(spot)), spot.y), float(item[2]),
					random)


## True if a point "out" metres in front of the wall, "s" along it, is at least "margin"
## metres from the edge of every street.
func _room(s: float, out: float, streets: Array, margin: float) -> bool:
	var spot := _a + _along * s + _out * out
	var street := _nearest(spot, streets)
	return street.is_empty() or float(street["gap"]) >= margin


## A tall green-framed window in a sandstone surround.
func _tall_window(middle: float, floor_y: float) -> void:
	var half := 0.85
	var y0 := floor_y + SILL
	var y1 := floor_y + HEAD
	_panel(middle - half - 0.22, middle + half + 0.22, y0 - 0.2, y1 + 0.25, 0.03, SAND)
	_panel(middle - half - 0.07, middle + half + 0.07, y0 - 0.07, y1 + 0.07, 0.05, GREEN)
	_panel(middle - half, middle + half, y0, y1, 0.06, DARK_GLASS, GLASS)
	_panel(middle - half, middle + half, y0 + 1.9, y0 + 1.98, 0.07, GREEN)
	_panel(middle - 0.03, middle + 0.03, y0, y1, 0.07, GREEN)
	_panel(middle - half - 0.15, middle + half + 0.15, y0 - 0.16, y0 - 0.05, 0.13, SAND)


## A plain window for the sides and back.
func _side(length: float, floor_y: float) -> void:
	var count := floori((length - 1.0) / 3.6)
	for k in count:
		var middle := length * (float(k) + 0.5) / float(count)
		_panel(middle - 0.68, middle + 0.68, floor_y + 2.18, floor_y + 4.72, 0.03, SAND)
		_panel(middle - 0.62, middle + 0.62, floor_y + 2.25, floor_y + 4.65, 0.05, GREEN)
		_panel(middle - 0.55, middle + 0.55, floor_y + 2.32, floor_y + 4.58, 0.06, DARK_GLASS, GLASS)
		_panel(middle - 0.76, middle + 0.76, floor_y + 2.08, floor_y + 2.2, 0.12, SAND)


## The big arched entrance: sandstone surround with corbels and keystone, green door frame,
## glazed doors and a fanlight.
func _arch_door(middle: float, floor_y: float, door_y: float) -> void:
	var spring := floor_y + ARCH_SPRING  # level with the windows, whatever the slope
	var toward := Vector3(_out.x, 0.0, _out.y)
	var outer := ARCH_HALF + 0.5
	_panel(middle - outer, middle - ARCH_HALF, door_y, spring, 0.04, SAND)
	_panel(middle + ARCH_HALF, middle + outer, door_y, spring, 0.04, SAND)
	for step in ARCH_STEPS:
		var t0 := PI * float(step) / ARCH_STEPS
		var t1 := PI * float(step + 1) / ARCH_STEPS
		_rect(_at(middle + cos(t0) * ARCH_HALF, spring + sin(t0) * ARCH_HALF, 0.04),
			_at(middle + cos(t0) * outer, spring + sin(t0) * outer, 0.04),
			_at(middle + cos(t1) * outer, spring + sin(t1) * outer, 0.04),
			_at(middle + cos(t1) * ARCH_HALF, spring + sin(t1) * ARCH_HALF, 0.04),
			toward, Color(SAND, PLAIN))
		# The glazed fanlight, and the green frame round it.
		var inner := ARCH_HALF - 0.1
		_flat(_at(middle, spring, 0.06), _at(middle + cos(t0) * inner, spring + sin(t0) * inner, 0.06),
			_at(middle + cos(t1) * inner, spring + sin(t1) * inner, 0.06), toward,
			Color(DARK_GLASS, GLASS))
		_rect(_at(middle + cos(t0) * inner, spring + sin(t0) * inner, 0.055),
			_at(middle + cos(t0) * ARCH_HALF, spring + sin(t0) * ARCH_HALF, 0.055),
			_at(middle + cos(t1) * ARCH_HALF, spring + sin(t1) * ARCH_HALF, 0.055),
			_at(middle + cos(t1) * inner, spring + sin(t1) * inner, 0.055), toward,
			Color(GREEN, PLAIN))
	# Corbel blocks at the spring of the arch, and the keystone.
	for side: float in [-1.0, 1.0]:
		var near := middle + side * (ARCH_HALF + 0.05)
		var far := middle + side * (ARCH_HALF + 0.7)
		_panel(minf(near, far), maxf(near, far), spring - 0.3, spring + 0.3, 0.14, SAND.lightened(0.05))
	_panel(middle - 0.3, middle + 0.3, spring + ARCH_HALF + 0.05, spring + ARCH_HALF + 0.55, 0.1,
		SAND.lightened(0.05))
	# Doors: green below, glass above, and a centre bar that carries on through the fanlight.
	_panel(middle - ARCH_HALF + 0.1, middle + ARCH_HALF - 0.1, door_y, floor_y + 1.0, 0.06, GREEN)
	_panel(middle - ARCH_HALF + 0.1, middle + ARCH_HALF - 0.1, floor_y + 1.0, spring, 0.06,
		DARK_GLASS, GLASS)
	_panel(middle - 0.04, middle + 0.04, door_y, spring + ARCH_HALF - 0.1, 0.07, GREEN)


## The green board across the glass doors, lettered in gold.
func _name_board(middle: float, floor_y: float) -> void:
	var half := 1.25
	var y0 := floor_y + 2.0
	var y1 := floor_y + 2.62
	_panel(middle - half - 0.05, middle + half + 0.05, y0 - 0.05, y1 + 0.05, 0.1, GOLD.darkened(0.25))
	_panel(middle - half, middle + half, y0, y1, 0.115, SIGN_GREEN)
	var width := half * 2.0
	var wanted := 0.36 / (96.0 * 0.7)
	var fit := (width - 0.3) / (float(NAME.length()) * 0.62 * 96.0 * 0.7)
	_builder.sign_labels.append({"pos": _at(middle, (y0 + y1) * 0.5, 0.0),
		"yaw": atan2(_out.x, _out.y), "text": NAME, "front": 0.13,
		"pixel": minf(wanted, fit), "both": false, "near": 90.0, "color": GOLD})


## The red No Entry disc on its pole at the end of the footpath, as in the photo.
func _no_entry(s: float, out: float) -> void:
	var spot := _a + _along * s + _out * out
	var y: float = _ground.call(spot)
	_box(Vector3(spot.x, y + 1.2, spot.y), Vector3(0.07, 2.4, 0.07), Color(0.62, 0.63, 0.64))
	var centre_y := y + 2.45
	var toward := Vector3(_out.x, 0.0, _out.y)
	var sides := 14
	for step in sides:
		var t0 := TAU * float(step) / sides
		var t1 := TAU * float(step + 1) / sides
		_flat(_at(s, centre_y, out + 0.05), _at(s + cos(t0) * 0.3, centre_y + sin(t0) * 0.3, out + 0.05),
			_at(s + cos(t1) * 0.3, centre_y + sin(t1) * 0.3, out + 0.05), toward, Color(0.80, 0.09, 0.10, PLAIN))
	_panel(s - 0.24, s + 0.24, centre_y - 0.05, centre_y + 0.05, 0.06 + out, Color(0.95, 0.95, 0.95))


## A white menu board standing against the wall by the corner.
func _menu_board(s: float) -> void:
	var spot := _a + _along * s + _out * 0.2
	var y: float = _ground.call(spot)
	_box(Vector3(spot.x, y + 0.95, spot.y), Vector3(0.9, 1.9, 0.08), Color(0.90, 0.90, 0.86))
	for line in 7:
		var top := y + 1.6 - float(line) * 0.17
		_panel(s - 0.34, s + 0.34 - (0.2 if line % 3 == 2 else 0.0), top - 0.03, top, 0.25,
			Color(0.22, 0.24, 0.26))
	_panel(s - 0.4, s + 0.4, y + 1.7, y + 1.8, 0.25, SIGN_GREEN)


# ----------------------------------------------------------------------- the footpath
func _planter(middle: float, run: float, out: float, random: RandomNumberGenerator) -> void:
	var spot := _a + _along * middle + _out * out
	var y: float = _ground.call(spot)
	_box(Vector3(spot.x, y + 0.55, spot.y), Vector3(run, 1.1, 0.9), SAGE)
	_box(Vector3(spot.x, y + 1.12, spot.y), Vector3(run + 0.08, 0.05, 0.98), SAGE.lightened(0.15))
	var count := maxi(2, roundi(run / 0.9))
	for k in count:
		var at := spot + _along * (-run * 0.5 + run * (float(k) + 0.5) / float(count))
		var size := random.randf_range(0.28, 0.42)
		_ball(Vector3(at.x, y + 1.15 + size * 0.5, at.y), Vector3(size, size * 0.8, size),
			Color(0.16, 0.34, 0.14).lightened(random.randf_range(0.0, 0.2)), 0.25, random)


## A white eight-sided umbrella with a green valance and cap.
func _umbrella(foot: Vector3) -> void:
	_box(foot + Vector3(0.0, 1.2, 0.0), Vector3(0.05, 2.4, 0.05), Color(0.78, 0.78, 0.76))
	var apex := foot + Vector3(0.0, 3.1, 0.0)
	var sides := 8
	for k in sides:
		var turn0 := TAU * float(k) / sides + 0.2
		var turn1 := TAU * float(k + 1) / sides + 0.2
		var middle := (turn0 + turn1) * 0.5
		var rim0 := foot + Vector3(cos(turn0) * 1.7, 2.45, sin(turn0) * 1.7)
		var rim1 := foot + Vector3(cos(turn1) * 1.7, 2.45, sin(turn1) * 1.7)
		var outward := Vector3(cos(middle), 0.5, sin(middle))
		_flat(apex, rim0, rim1, outward, Color(CANVAS.darkened(0.04 * float(k % 2)), PLAIN))
		var hem := Vector3(0.0, -0.26, 0.0)
		_rect(rim0, rim1, rim1 + hem, rim0 + hem, Vector3(cos(middle), 0.0, sin(middle)),
			Color(GREEN.lightened(0.1), PLAIN))
		var cap0 := foot + Vector3(cos(turn0) * 0.3, 2.98, sin(turn0) * 0.3)
		var cap1 := foot + Vector3(cos(turn1) * 0.3, 2.98, sin(turn1) * 0.3)
		_flat(apex + Vector3(0.0, 0.08, 0.0), cap0, cap1, outward, Color(GREEN, PLAIN))


## A cabbage tree: a grey trunk and a head of long, drooping, pointed leaves.
func _cabbage_tree(foot: Vector3, height: float, random: RandomNumberGenerator) -> void:
	_box(foot + Vector3(0.0, height * 0.5, 0.0), Vector3(0.22, height, 0.22), Color(0.42, 0.37, 0.31))
	_box(foot + Vector3(0.0, 0.3, 0.0), Vector3(0.32, 0.6, 0.32), Color(0.42, 0.37, 0.31))
	var head := foot + Vector3(0.0, height, 0.0)
	for k in 16:
		var turn := TAU * float(k) / 16.0 + random.randf_range(-0.15, 0.15)
		var way := Vector3(cos(turn), 0.0, sin(turn))
		var side := Vector3(-way.z, 0.0, way.x) * 0.07
		var lift := random.randf_range(0.5, 0.9)
		var middle := head + way * 0.7 + Vector3(0.0, lift, 0.0)
		var tip := head + way * random.randf_range(1.4, 1.9) + Vector3(0.0, lift - 0.45, 0.0)
		var green := Color(0.34, 0.42, 0.14).lightened(random.randf_range(0.0, 0.18))
		_flat(head - side, head + side, middle + side, Vector3.UP, Color(green, PLAIN))
		_flat(head - side, middle + side, middle - side, Vector3.UP, Color(green, PLAIN))
		_flat(middle - side, middle + side, tip, Vector3.UP, Color(green.darkened(0.08), PLAIN))
