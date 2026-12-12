extends "res://src/buildings/modern_house.gd"
## Shared by the landmark styles (see landmarks.gd): drawing helpers on top of ModernHouse's
## wall-frame helpers. Each style's build() takes the same arguments as ModernHouse.build,
## plus "spec", the landmark's entry from config/landmarks.json with "tags" and "area" added.
## The SHAPE and place of a landmark come from the map; heights, colours and details are
## estimated from photographs and descriptions, a likeness and not a survey. Safe to call from
## a worker thread.

var spec := {}  # This landmark's entry from config/landmarks.json.

const GLASS_DARK := Color(0.10, 0.13, 0.17)
const SLATE := Color(0.27, 0.29, 0.32)


## A colour from a "#rrggbb" string in the config, or "fallback".
static func hex(value, fallback: Color) -> Color:
	if value is String and Color.html_is_valid(str(value)):
		return Color.html(str(value))
	return fallback


## A number from the landmark's "params", or "fallback".
static func param(spec: Dictionary, key: String, fallback: float) -> float:
	var params: Dictionary = spec.get("params", {})
	return float(params.get(key, fallback))


## A colour from the landmark's "params", or "fallback".
static func colour(spec: Dictionary, key: String, fallback: Color) -> Color:
	var params: Dictionary = spec.get("params", {})
	return hex(params.get(key, ""), fallback)


## A triangle that faces the side "toward" points to, whichever way round it is given.
## Godot draws the clockwise side as the front.
func _flat(a: Vector3, b: Vector3, c: Vector3, toward: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.000001:
		return
	normal = normal.normalized()
	if normal.dot(toward) < 0.0:
		normal = -normal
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


## A convex shape given round its edge, facing "toward".
func _poly(corners: Array, toward: Vector3, color: Color) -> void:
	for i in range(1, corners.size() - 1):
		_flat(corners[0], corners[i], corners[i + 1], toward, color)


## Like _rect, and the car can hit it.
func _solid_rect(a: Vector3, b: Vector3, c: Vector3, d: Vector3, toward: Vector3,
		color: Color) -> void:
	_rect(a, b, c, d, toward, color)
	for corner: Vector3 in [a, b, c, a, c, d]:
		_builder.add_solid(corner)


## Sets the frame that _at, _panel and _box draw in: origin, and the direction "along".
func _frame(origin: Vector2, along: Vector2) -> void:
	_a = origin
	_along = along.normalized()
	_out = Vector2(_along.y, -_along.x)


func _outward() -> Vector3:
	return Vector3(_out.x, 0.0, _out.y)


## The outline's walls as [length, a, b], longest first.
func _wall_list(points: PackedVector2Array) -> Array:
	var walls: Array = []
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		walls.append([a.distance_to(b), a, b])
	walls.sort_custom(func(first: Array, second: Array) -> bool: return first[0] > second[0])
	return walls


## True if the wall runs across the building's long axis (an end wall, under a gable).
static func is_end(a: Vector2, b: Vector2, box: Dictionary) -> bool:
	return absf((b - a).normalized().dot(box["axis"])) < 0.5


## The streets' direction nearest a point, or Vector2.ZERO if none is close.
static func toward_street(point: Vector2, streets: Array) -> Vector2:
	var found := _nearest(point, streets)
	if found.is_empty():
		return Vector2.ZERO
	return ((found["spot"] as Vector2) - point).normalized()


## A Gothic window: a pointed arch standing on the wall, with a stone surround, a dark
## glass pane and one mullion. "middle" is metres along the wall.
func _pointed_window(middle: float, y0: float, y1: float, half: float, out: float,
		trim: Color) -> void:
	var toward := _outward()
	var grow := 0.22
	var peak := half * 1.45
	_poly([_at(middle - half - grow, y0 - 0.2, out + 0.03), _at(middle + half + grow, y0 - 0.2, out + 0.03),
		_at(middle + half + grow, y1, out + 0.03), _at(middle, y1 + peak + grow * 1.6, out + 0.03),
		_at(middle - half - grow, y1, out + 0.03)], toward, Color(trim, 0.0))
	_poly([_at(middle - half, y0, out + 0.06), _at(middle + half, y0, out + 0.06),
		_at(middle + half, y1, out + 0.06), _at(middle, y1 + peak, out + 0.06),
		_at(middle - half, y1, out + 0.06)], toward, Color(GLASS_DARK, GLASS))
	_panel(middle - 0.04, middle + 0.04, y0, y1 + peak * 0.55, out + 0.08, trim, 0.0)


## A round window with spokes, centred "middle" along the wall and "y" high.
func _rose_window(middle: float, y: float, radius: float, out: float, trim: Color) -> void:
	var toward := _outward()
	var steps := 16
	for i in steps:
		var one := TAU * float(i) / steps
		var two := TAU * float(i + 1) / steps
		var centre := _at(middle, y, out + 0.05)
		for ring: Array in [[radius + 0.4, radius, trim, 0.0, 0.03], [radius, 0.0, GLASS_DARK, GLASS, 0.06]]:
			var outer: float = ring[0]
			var inner: float = ring[1]
			var paint: Color = ring[2]
			var alpha: float = ring[3]
			var lift: float = ring[4]
			var a := _at(middle + cos(one) * outer, y + sin(one) * outer, out + lift)
			var b := _at(middle + cos(two) * outer, y + sin(two) * outer, out + lift)
			if inner <= 0.0:
				_flat(centre, a, b, toward, Color(paint, alpha))
			else:
				var c := _at(middle + cos(two) * inner, y + sin(two) * inner, out + lift)
				var d := _at(middle + cos(one) * inner, y + sin(one) * inner, out + lift)
				_rect(a, b, c, d, toward, Color(paint, alpha))
	for i in 8:
		var turn := TAU * float(i) / 8.0
		var tip := Vector2(cos(turn), sin(turn))
		var side := Vector2(-tip.y, tip.x) * 0.05
		var from := Vector2.ZERO
		var to := tip * radius
		_rect(_at(middle + from.x - side.x, y + from.y - side.y, out + 0.09),
			_at(middle + from.x + side.x, y + from.y + side.y, out + 0.09),
			_at(middle + to.x + side.x, y + to.y + side.y, out + 0.09),
			_at(middle + to.x - side.x, y + to.y - side.y, out + 0.09), toward, Color(trim, 0.0))


## A square stone tower with pointed belfry windows, corner buttresses, a stringcourse and a
## parapet, topped by a pyramid spire if "spire" is above 0. "axis" turns it with the building.
func _tower(centre: Vector2, axis: Vector2, side: float, floor_y: float, top: float,
		stone: Color, trim: Color, roof: Color, spire: float) -> void:
	var across := axis.orthogonal()
	var half := side * 0.5
	var corners: Array = []
	for pair: Array in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
		corners.append(centre + axis * half * float(pair[0]) + across * half * float(pair[1]))
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var outward := ((a + b) * 0.5 - centre).normalized()
		_solid_rect(Vector3(a.x, floor_y, a.y), Vector3(b.x, floor_y, b.y),
			Vector3(b.x, top, b.y), Vector3(a.x, top, a.y), Vector3(outward.x, 0.0, outward.y),
			Color(stone, 0.0))
		# Face the wall frame along this side to hang the details on it.
		var along := (b - a).normalized()
		_frame(a, along)
		if Vector2(_out).dot(outward) < 0.0:
			_frame(b, -along)
		var length := side
		var belfry := top - 6.5
		_panel(0.0, length, top - 1.4, top - 1.1, 0.12, trim, 0.0)
		_panel(0.0, length, floor_y + (top - floor_y) * 0.45, floor_y + (top - floor_y) * 0.45 + 0.3,
			0.1, trim, 0.0)
		if top - floor_y > 12.0:
			_pointed_window(length * 0.5, belfry, belfry + 3.0, minf(1.0, half * 0.28), 0.06, trim)
			_pointed_window(length * 0.5, floor_y + (top - floor_y) * 0.25,
				floor_y + (top - floor_y) * 0.25 + 2.2, 0.5, 0.06, trim)
		# A parapet, with its stone bars.
		_panel(0.0, length, top - 0.05, top + 0.9, 0.0, stone, 0.0)
		_panel(-0.15, length + 0.15, top + 0.85, top + 1.0, 0.15, trim, 0.0)
	_frame(corners[0], axis)
	for corner: Vector2 in corners:
		var lean := (corner - centre).normalized() * 0.3
		var at := corner + lean
		_box(Vector3(at.x, floor_y + (top - floor_y) * 0.5 + 0.5, at.y),
			Vector3(0.7, top - floor_y + 1.0, 0.7), trim)
	if spire > 0.0:
		var apex := Vector3(centre.x, top + 1.0 + spire, centre.y)
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[(i + 1) % 4]
			var outward := ((a + b) * 0.5 - centre).normalized()
			_flat(Vector3(a.x, top + 1.0, a.y), Vector3(b.x, top + 1.0, b.y), apex,
				Vector3(outward.x, 0.4, outward.y), Color(roof, 0.0))
