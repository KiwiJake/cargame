extends "res://src/buildings/modern_house.gd"
## One particular house on Maple Place, laid out from the owner's description by photo:
## a brick gable standing forward with two tall windows and a conifer between them,
## a wing set back each side, the garage in the gable block's right-hand wall, the
## front door across the driveway, and the lawn with its trees, rock and letterbox.
##
## Sizes are estimated by eye, so it is a likeness and not a survey. The map still
## says where the house stands and how big it is. Safe to call from a worker thread.
##
## Model positions: "u" is metres from the left end as seen from the street, "d" is
## metres back from the front of the gable.

const WIDE := 18.5
const DEEP := 11.0
const EAVES := 2.45
## Height of the front gable above the eaves.
const PEAK := 1.75
const CREAM := Color(0.84, 0.77, 0.60)
const DOOR := Color(0.55, 0.47, 0.39)
const PALING := Color(0.13, 0.12, 0.11)

var _origin := Vector2.ZERO
var _right := Vector2.RIGHT
var _in := Vector2.UP
var _sx := 1.0
var _sz := 1.0
var _floor := 0.0
var _top := 0.0
var _map_box := {}  # The map's box round the house, kept for the rooms behind the front door.
var _wall_u := 0.0  # "u" where the front wall being decorated starts (its right end).


## "box" is the smallest box round the map outline and "viewer" is where the player
## stood when choosing the house: the front is turned that way.
func build_photo(builder, box: Dictionary, viewer: Vector2, ground: Callable,
		streets: Array) -> void:
	_builder = builder
	_ground = ground
	_map_box = box
	var centre: Vector2 = box["centre"]
	var axis: Vector2 = (box["axis"] as Vector2).normalized()
	var toward := (viewer - centre).normalized()
	var out := axis
	var best := -2.0
	for choice: Vector2 in [axis, -axis, axis.orthogonal(), -axis.orthogonal()]:
		if choice.dot(toward) > best:
			best = choice.dot(toward)
			out = choice
	var end_on := absf(out.dot(axis)) > 0.7
	var half_long: float = box["half_long"]
	var half_short: float = box["half_short"]
	var frontage := 2.0 * (half_short if end_on else half_long)
	var depth := 2.0 * (half_long if end_on else half_short)
	# Stretched a little toward the size on the map, never out of shape.
	_sx = clampf(frontage / WIDE, 0.8, 1.1)
	_sz = clampf(depth / DEEP, 0.95, 1.15)
	_in = -out
	_right = Vector2(out.y, -out.x)
	_origin = centre + out * (DEEP * _sz * 0.5) - _right * (WIDE * _sx * 0.5)

	var low := INF
	var high := -INF
	for corner: Vector2 in [Vector2(0, 0), Vector2(WIDE, 0), Vector2(WIDE, DEEP), Vector2(0, DEEP),
			Vector2(7, 0), Vector2(13, 0)]:
		var y: float = _ground.call(_p(corner.x, corner.y))
		low = minf(low, y)
		high = maxf(high, y)
	_floor = high
	_top = high + EAVES

	_walls(low - 0.3)
	_roofs()
	_front_of_gable()
	_wings()
	_garage_side()
	_screen_fence()
	_yard(streets)


func _p(u: float, d: float) -> Vector2:
	return _origin + _right * (u * _sx) + _in * (d * _sz)


func _p3(u: float, d: float, y: float) -> Vector3:
	var flat := _p(u, d)
	return Vector3(flat.x, y, flat.y)


## Decorate the street-facing wall that starts at "u" and runs left, "d" back.
func _facing_street(u: float, d: float) -> void:
	_wall_u = u
	_face(_p(u, d), _p(u - 1.0, d))


## Distance along that wall of model position "u".
func _s(u: float) -> float:
	return (_wall_u - u) * _sx


## A window from model "u0" (left) to "u1", heights above the floor.
func _front_window(u0: float, u1: float, y0: float, y1: float, panes: int) -> void:
	_window(_s(u1), _s(u0), _floor + y0, _floor + y1, panes)


func _walls(base: float) -> void:
	var brick := CREAM
	brick.a = BRICK
	var corners: Array[Vector2] = [Vector2(18.5, 5.5), Vector2(13, 5.5), Vector2(13, 0),
		Vector2(7, 0), Vector2(7, 3), Vector2(0, 3), Vector2(0, DEEP), Vector2(18.5, DEEP)]
	var outline := PackedVector2Array()
	for corner in corners:
		outline.append(_p(corner.x, corner.y))
	# The front door is in the first wall, 14.0 to 13.1 along from the right: it is left open
	# so that it can be walked through (see house_interior.gd), and shut by a door that swings.
	var first_from := (18.5 - 14.0) * _sx
	var door_from := first_from
	var door_to := first_from + maxf((14.0 - 13.05) * _sx, 0.9)
	for i in corners.size():
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % corners.size()]
		var span: Array = [door_from, door_to] if i == 0 else []
		var cut: bool = _builder._add_wall(_p(a.x, a.y), _p(b.x, b.y), base, _floor, _top, brick,
			true, span)
		if cut and i == 0:
			var along := (_p(b.x, b.y) - _p(a.x, a.y)).normalized()
			_door = {"a": _p(a.x, a.y), "out": Vector2(along.y, -along.x), "from": door_from,
				"to": door_to}
			_builder.add_entrance(outline, _map_box, _floor, _top, 0, _p(a.x, a.y), along,
				_door["out"], door_from, door_to)


# ----------------------------------------------------------------------------- the roof
## A triangle seen from the side "toward" points to; the winding is set to match.
func _flat(a: Vector3, b: Vector3, c: Vector3, toward: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(toward) < 0.0:
		normal = -normal
	var corners: Array[Vector3] = [a, b, c]
	if (b - a).cross(c - a).dot(normal) > 0.0:
		corners = [a, c, b]
	for corner: Vector3 in corners:
		_builder._vertex(corner, normal, color, Vector2.ZERO, Vector2.ZERO)


func _slope(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_flat(a, b, c, Vector3.UP, Color(ROOF, 0.0))
	_flat(a, c, d, Vector3.UP, Color(ROOF, 0.0))


## The dark board along an eave from "a" to "b" (model positions).
func _eave(a: Vector2, b: Vector2, out: Vector2) -> void:
	var toward := _right * out.x + _in * out.y
	var normal := Vector3(toward.x, 0.0, toward.y)
	var p := _p3(a.x, a.y, _top - 0.16)
	var q := _p3(b.x, b.y, _top - 0.16)
	var lift := Vector3(0.0, 0.2, 0.0)
	_flat(p, q, q + lift, normal, Color(TRIM, PLAIN))
	_flat(p, q + lift, p + lift, normal, Color(TRIM, PLAIN))


func _hip(u0: float, u1: float, d0: float, d1: float, rise: float) -> void:
	var half := (d1 - d0) * 0.5
	var near_left := _p3(u0, d0, _top)
	var near_right := _p3(u1, d0, _top)
	var far_right := _p3(u1, d1, _top)
	var far_left := _p3(u0, d1, _top)
	var left := _p3(u0 + half, d0 + half, _top + rise)
	var right := _p3(u1 - half, d0 + half, _top + rise)
	_slope(near_left, near_right, right, left)
	_slope(far_right, far_left, left, right)
	_flat(near_right, far_right, right, Vector3.UP, Color(ROOF, 0.0))
	_flat(far_left, near_left, left, Vector3.UP, Color(ROOF, 0.0))
	_eave(Vector2(u0, d0), Vector2(u1, d0), Vector2(0, -1))
	_eave(Vector2(u1, d0), Vector2(u1, d1), Vector2(1, 0))
	_eave(Vector2(u0, d1), Vector2(u1, d1), Vector2(0, 1))
	_eave(Vector2(u0, d0), Vector2(u0, d1), Vector2(-1, 0))


func _roofs() -> void:
	_hip(-0.35, 10.0, 2.65, 11.35, 1.7)
	_hip(10.0, 18.85, 5.15, 11.35, 1.3)
	# The gable roof running from the street back into the others.
	var apex := _top + PEAK
	var ridge_front := _p3(10.0, -0.35, apex)
	var ridge_back := _p3(10.0, 7.5, apex)
	_slope(_p3(6.65, -0.35, _top), ridge_front, ridge_back, _p3(6.65, 11.35, _top))
	_slope(ridge_front, _p3(13.35, -0.35, _top), _p3(13.35, 11.35, _top), ridge_back)
	_flat(_p3(6.65, 11.35, _top), _p3(13.35, 11.35, _top), ridge_back, Vector3.UP,
		Color(ROOF, 0.0))
	_eave(Vector2(13.35, -0.35), Vector2(13.35, 5.5), Vector2(1, 0))
	_eave(Vector2(6.65, -0.35), Vector2(6.65, 3.0), Vector2(-1, 0))
	# Dark barge boards up both sides of the gable.
	var front := Vector3(-_in.x, 0.0, -_in.y)
	for u: float in [6.65, 13.35]:
		var foot := _p3(u, -0.37, _top - 0.18)
		var head := _p3(10.0, -0.37, apex - 0.18)
		var lift := Vector3(0.0, 0.24, 0.0)
		_flat(foot, head, head + lift, front, Color(TRIM, PLAIN))
		_flat(foot, head + lift, foot + lift, front, Color(TRIM, PLAIN))


## Height of the gable roof at model "u".
func _roof_at(u: float) -> float:
	return _top + PEAK * (1.0 - absf(u - 10.0) / 3.35)


# ------------------------------------------------------------------------ the front face
func _front_of_gable() -> void:
	var brick := CREAM
	brick.a = BRICK
	var front := Vector3(-_in.x, 0.0, -_in.y)
	_facing_street(13.0, 0.0)
	# The brick triangle under the roof.
	var shape: Array[Vector2] = [Vector2(13.0, _top), Vector2(7.0, _top),
		Vector2(7.0, _roof_at(7.0)), Vector2(10.0, _roof_at(10.0)), Vector2(13.0, _roof_at(13.0))]
	for i in range(1, shape.size() - 1):
		var picked: Array[Vector2] = [shape[0], shape[i], shape[i + 1]]
		var corners: Array[Vector3] = []
		for item: Vector2 in picked:
			corners.append(_p3(item.x, 0.0, item.y))
		if (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(front) > 0.0:
			picked = [picked[0], picked[2], picked[1]]
		for item: Vector2 in picked:
			_builder._vertex(_p3(item.x, 0.0, item.y), front, brick,
				Vector2(_s(item.x), item.y - _floor), Vector2.ZERO)
	# Two tall windows, with grey boards above them up to the roof.
	for left: float in [8.2, 10.95]:
		var right := left + 0.7
		_front_window(left, right, 0.12, 2.25, 1)
		var a := _p3(left, -0.03, _floor + 2.32)
		var b := _p3(right, -0.03, _floor + 2.32)
		var c := _p3(right, -0.03, _roof_at(right) - 0.14)
		var d := _p3(left, -0.03, _roof_at(left) - 0.14)
		_flat(a, b, c, front, Color(CLADDING, PLAIN))
		_flat(a, c, d, front, Color(CLADDING, PLAIN))
	# The white meter box.
	_panel(_s(12.6), _s(12.15), _floor + 1.15, _floor + 1.75, 0.07, WHITE)
	_panel(_s(12.47), _s(12.28), _floor + 1.53, _floor + 1.62, 0.08, TRIM)
	_conifer(_p3(9.9, -0.45, float(_ground.call(_p(9.9, -0.45)))), 2.95, 0.4)


## The two wings set back from the gable.
func _wings() -> void:
	# Left of the gable.
	_facing_street(7.0, 3.0)
	_front_window(1.0, 2.1, 0.95, 2.1, 2)
	_front_window(4.7, 5.9, 0.95, 2.1, 2)
	_front_window(6.1, 6.55, 0.95, 2.1, 1)
	# Right of it: the front door with a narrow light, and two tall windows.
	_facing_street(18.5, 5.5)
	if _door.is_empty():
		# No doorway could be cut (a road runs through): paint the shut door as before.
		_panel(_s(14.45), _s(13.05), _floor - 0.1, _floor + 2.27, 0.025, WHITE)
		_panel(_s(14.0), _s(13.1), _floor - 0.1, _floor + 2.2, 0.035, DOOR)
		_panel(_s(13.95), _s(13.89), _floor + 0.95, _floor + 1.1, 0.05, Color(0.75, 0.76, 0.78))
	else:
		# The frame round the doorway; the door itself is the swinging leaf of the rooms.
		var open_from: float = _door["from"]
		var open_to: float = _door["to"]
		_panel(_s(14.45), open_from, _floor - 0.1, _floor + 2.27, 0.025, WHITE)
		if _s(13.05) - open_to > 0.02:
			_panel(open_to, _s(13.05), _floor - 0.1, _floor + 2.27, 0.025, WHITE)
		_panel(open_from, open_to, _floor + 2.1, _floor + 2.27, 0.03, WHITE)
	_panel(_s(14.38), _s(14.1), _floor + 0.1, _floor + 2.2, 0.035, Color(0.10, 0.13, 0.17), GLASS)
	_front_window(15.0, 15.75, 0.12, 2.27, 1)
	_front_window(17.3, 18.05, 0.12, 2.27, 1)
	# Plain windows round the sides and back.
	for wall: Array in [[Vector2(0, 3), Vector2(0, DEEP)], [Vector2(0, DEEP), Vector2(18.5, DEEP)],
			[Vector2(18.5, DEEP), Vector2(18.5, 5.5)]]:
		var a: Vector2 = wall[0]
		var b: Vector2 = wall[1]
		var start := _p(a.x, a.y)
		var end := _p(b.x, b.y)
		_face(start, end)
		var length := start.distance_to(end)
		var count := floori((length - 0.8) / 3.4)
		for k in count:
			var middle := length * (float(k) + 0.5) / float(count)
			_window(middle - 0.75, middle + 0.75, _floor + 0.9, _floor + 2.15, 2)


## The garage door, in the right-hand wall of the gable block.
func _garage_side() -> void:
	var start := _p(13.0, 5.5)
	var end := _p(13.0, 0.0)
	_face(start, end)
	_garage((start.distance_to(end) - GARAGE_WIDE) * 0.5, _floor)


## The tall dark fence between the gable and the left wing.
func _screen_fence() -> void:
	_facing_street(7.0, 0.05)
	var foot := minf(float(_ground.call(_p(5.6, 0.05))), float(_ground.call(_p(7.0, 0.05))))
	var wide := 1.4 * _sx
	_panel(0.0, wide, foot, _floor + 1.7, 0.0, PALING)
	for k in 9:
		var at := wide * float(k) / 9.0
		_panel(at + 0.02, at + wide / 9.0 - 0.02, foot, _floor + 1.7, 0.012,
			PALING.lightened(0.07))
	var a := _p3(7.0, 0.05, foot)
	var b := _p3(5.6, 0.05, foot)
	var lift := Vector3(0.0, _floor + 1.7 - foot, 0.0)
	for corner: Vector3 in [a, b, b + lift, a, b + lift, a + lift]:
		_builder.add_solid(corner)


# ------------------------------------------------------------------------- the front yard
## Flat ground cover between two model positions, one metre at a time.
func _cover(u0: float, u1: float, d0: float, d1: float, lift: float, color: Color) -> void:
	var pieces := maxi(1, ceili(absf(d1 - d0)))
	for k in pieces:
		var near := lerpf(d0, d1, float(k) / float(pieces))
		var far := lerpf(d0, d1, float(k + 1) / float(pieces))
		var corners: Array[Vector3] = []
		for item: Vector2 in [Vector2(u0, near), Vector2(u1, near), Vector2(u1, far),
				Vector2(u0, far)]:
			var flat := _p(item.x, item.y)
			corners.append(Vector3(flat.x, float(_ground.call(flat)) + lift, flat.y))
		_flat(corners[0], corners[1], corners[2], Vector3.UP, Color(color, PLAIN))
		_flat(corners[0], corners[2], corners[3], Vector3.UP, Color(color, PLAIN))


## A point on the ground at a model position.
func _on_ground(u: float, d: float, above := 0.0) -> Vector3:
	var flat := _p(u, d)
	return Vector3(flat.x, float(_ground.call(flat)) + above, flat.y)


func _yard(streets: Array) -> void:
	# How far out the road is, walking forward from the driveway.
	var reach := 9.0
	for step in range(2, 51):
		var probe := _p(15.7, 0.0) - _in * (float(step) * 0.5)
		var street := _nearest(probe, streets)
		if not street.is_empty() and float(street["gap"]) <= 0.3:
			reach = float(step) * 0.5
			break
	var out_far := reach / _sz
	_cover(13.0, 18.4, 5.5, 0.0, 0.11, CONCRETE)
	_cover(13.0, 18.4, 0.0, -maxf(out_far - 2.0, 0.5), 0.11, CONCRETE)
	_cover(12.6, 18.9, -maxf(out_far - 2.0, 0.5), -out_far, 0.11, CONCRETE)
	_builder.driveways.append([_p(15.7, -maxf(out_far - 2.4, 0.5)), _in])

	var random := RandomNumberGenerator.new()
	random.seed = 4

	# Pebbles and low plants along the front of the gable.
	_cover(5.2, 13.0, 0.0, -0.8, 0.06, Color(0.55, 0.54, 0.52))
	for u: float in [7.8, 8.5, 9.2, 10.6]:
		var size := random.randf_range(0.16, 0.26)
		_ball(_on_ground(u, -0.35, size * 0.5), Vector3(size, size * 0.6, size),
			Color(0.17, 0.20, 0.12), 0.3, random)
	_ball(_on_ground(5.4, -0.45, 0.14), Vector3(0.24, 0.18, 0.2), Color(0.80, 0.79, 0.75), 0.2,
		random)
	# Shrubs under the left wing's windows.
	for u: float in [0.6, 1.6, 2.4, 4.9]:
		var size := random.randf_range(0.35, 0.6)
		_ball(_on_ground(u, 2.45, size * 0.7), Vector3(size, size * 0.85, size),
			Color(0.17, 0.31, 0.12), 0.22, random)
	# The hose reel.
	_facing_street(13.0, 0.0)
	_box(_on_ground(12.4, -0.2, 0.22), Vector3(0.36, 0.34, 0.22), Color(0.08, 0.45, 0.30))

	# Out on the lawn: as far as there is room before the road.
	var lawn := clampf(out_far - 2.0, 2.0, 9.0)
	_maple(_on_ground(5.0, -lawn * 0.55), 3.3, random)
	_maple(_on_ground(1.8, -lawn * 0.75), 1.9, random)
	_weeping(_on_ground(10.9, -lawn * 0.55), random)
	_weeping(_on_ground(0.2, -lawn * 0.65), random)
	_ball(_on_ground(12.0, -lawn, 0.32), Vector3(0.62, 0.48, 0.52), Color(0.46, 0.45, 0.42), 0.2,
		random)
	var post := _p(12.5, -lawn * 0.75)
	_letterbox(post)
	_driveway_hedge(out_far, random)
	_corner_bed(out_far, random)
	_front_shrubs(random)


# --------------------------------------------------------------- hedge, shrubs and mulch
## The tall clipped hedge along the right-hand side of the driveway, from beside the front
## door nearly out to the road. Two rows of dense, dark, lumpy mounds make it look clipped
## by hand, not poured.
func _driveway_hedge(out_far: float, random: RandomNumberGenerator) -> void:
	var from := 3.6
	var to := -maxf(out_far - 5.8, 1.0)
	var length := (from - to) * _sz
	var pieces := maxi(int(length / 0.85), 3)
	for k in pieces + 1:
		var d := lerpf(from, to, float(k) / float(pieces))
		var tall := random.randf_range(1.85, 2.15)
		var colour := Color(0.12, 0.25, 0.10).lightened(random.randf_range(0.0, 0.09))
		for row: float in [19.45, 19.95]:
			var wide := random.randf_range(0.62, 0.78)
			_ball(_on_ground(row + random.randf_range(-0.08, 0.08), d, tall * 0.47),
				Vector3(wide, tall * 0.5, wide), colour, 0.13, random)


## A bed of bark mulch at the road corner with big rounded, close-clipped shrubs, a flax
## and, standing over them, a tall tree with cream and green leaves.
func _corner_bed(out_far: float, random: RandomNumberGenerator) -> void:
	var near := -maxf(out_far - 5.8, 1.0)
	var far := -maxf(out_far - 0.8, 1.8)
	_cover(19.2, 23.6, near, far, 0.07, Color(0.31, 0.21, 0.14))
	# Pale chips of bark scattered on the mulch.
	for k in 26:
		var u := random.randf_range(19.4, 23.4)
		var d := random.randf_range(far, near)
		_box(_on_ground(u, d, 0.09), Vector3(random.randf_range(0.07, 0.14), 0.02,
			random.randf_range(0.04, 0.07)), Color(0.66, 0.55, 0.42).darkened(random.randf_range(0.0, 0.2)))
	# Big rounded shrubs: a lime-green and an olive kind, as high as a knee to a waist.
	var mounds := [[20.2, 0.15, 0.95, 0], [21.7, 0.55, 1.15, 1], [22.9, 0.25, 0.85, 0],
		[21.0, 0.75, 0.8, 1], [23.0, 0.85, 0.7, 1]]
	for mound: Array in mounds:
		var d: float = lerpf(near, far, float(mound[1]))
		var radius: float = mound[2]
		var colour := Color(0.40, 0.48, 0.15) if int(mound[3]) == 0 else Color(0.30, 0.38, 0.13)
		_ball(_on_ground(float(mound[0]), d, radius * 0.5), Vector3(radius, radius * 0.66, radius),
			colour.lightened(random.randf_range(0.0, 0.08)), 0.16, random)
		# A second, smaller lump on top gives the cloud-pruned look.
		_ball(_on_ground(float(mound[0]) + 0.2, d - 0.15, radius * 0.85),
			Vector3(radius * 0.6, radius * 0.4, radius * 0.6), colour.lightened(0.07), 0.2, random)
	# A tall, bushy, dark shrub behind them, and a flax in the middle of the bed.
	_ball(_on_ground(22.2, near - 0.3, 1.2), Vector3(1.05, 1.2, 1.05), Color(0.26, 0.29, 0.13),
		0.2, random)
	_flax(_on_ground(21.0, lerpf(near, far, 0.35)), 1.5, random)
	_flax(_on_ground(22.5, lerpf(near, far, 0.7)), 1.1, random)
	_variegated_tree(_on_ground(19.9, near - 1.6), 4.3, random)


## A flax: sword-shaped leaves in a fan, arching out at the tips.
func _flax(foot: Vector3, height: float, random: RandomNumberGenerator) -> void:
	var blades := 13
	for k in blades:
		var angle := TAU * float(k) / float(blades) + random.randf() * 0.4
		var along := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-along.z, 0.0, along.x) * 0.05
		var tall := height * random.randf_range(0.6, 1.0)
		var lean := random.randf_range(0.3, 0.75)
		var colour := Color(0.31, 0.39, 0.12) if k % 3 != 0 else Color(0.42, 0.32, 0.15)
		var middle := foot + along * (lean * 0.3) + Vector3(0.0, tall * 0.62, 0.0)
		var tip := foot + along * (lean + 0.25) + Vector3(0.0, tall * 0.8, 0.0)
		_quad(foot - side, foot + side, middle + side * 0.7, middle - side * 0.7, along,
			Color(colour, PLAIN))
		_quad(middle - side * 0.7, middle + side * 0.7, tip + side * 0.12, tip - side * 0.12, along,
			Color(colour.darkened(0.08), PLAIN))


## A tall, round-headed tree with pale cream-and-green leaves.
func _variegated_tree(foot: Vector3, height: float, random: RandomNumberGenerator) -> void:
	_box(foot + Vector3(0.0, height * 0.3, 0.0), Vector3(0.2, height * 0.6, 0.2),
		Color(0.34, 0.28, 0.22))
	var crown := Color(0.60, 0.68, 0.40)
	_ball(foot + Vector3(0.0, height * 0.72, 0.0), Vector3(1.25, height * 0.2, 1.25), crown, 0.12, random)
	for k in 6:
		var angle := TAU * float(k) / 6.0 + random.randf()
		var lift := height * random.randf_range(0.62, 0.9)
		_ball(foot + Vector3(cos(angle) * 0.7, lift, sin(angle) * 0.7),
			Vector3(0.75, 0.62, 0.75), crown.lightened(0.06 * float(k % 2)).darkened(
			0.05 * float((k + 1) % 2)), 0.2, random)


## Rounded olive shrubs along the front of the left wing, as in the photos.
func _front_shrubs(random: RandomNumberGenerator) -> void:
	var mounds := [[-0.9, 0.9, 0.8], [0.8, 0.3, 0.7], [2.9, 0.5, 0.75], [4.4, 0.35, 0.6]]
	for mound: Array in mounds:
		var radius: float = mound[2]
		_ball(_on_ground(float(mound[0]), float(mound[1]), radius * 0.5),
			Vector3(radius, radius * 0.62, radius),
			Color(0.34, 0.40, 0.14).lightened(random.randf_range(0.0, 0.08)), 0.15, random)
