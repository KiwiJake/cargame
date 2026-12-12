extends "res://src/landmarks/landmark_base.gd"
## Christchurch Town Hall: pale concrete, deep window bands, vertical fins, and a taller
## auditorium block rising in the middle. Params: height, tall (extra height), concrete.


func build(builder, points: PackedVector2Array, _box: Dictionary, base: float, high: float,
		_pick: int, ground: Callable, _streets: Array) -> void:
	_builder = builder
	_ground = ground
	var height := param(spec, "height", 11.0)
	var top := high + height
	var concrete := colour(spec, "concrete", Color(0.66, 0.65, 0.62))
	for wall: Array in _wall_list(points):
		var length: float = wall[0]
		var a: Vector2 = wall[1]
		var b: Vector2 = wall[2]
		if length < 1.0:
			continue
		builder._add_wall(a, b, base, high, top, Color(concrete, 0.0), true)
		_face(a, b)
		for y in [high + 3.0, high + 7.0]:
			_panel(0.0, length, y, y + 1.6, 0.08, Color(0.10, 0.13, 0.17), GLASS)
			_panel(0.0, length, y - 0.25, y, 0.2, concrete.lightened(0.1), 0.0)
		var count := int(floor(length / 3.0))
		for k in count + 1:
			var s := minf(3.0 * float(k) + (length - 3.0 * float(count)) * 0.5, length)
			_box(_at(s, high + height * 0.5, 0.3), Vector3(0.5, height, 0.6), concrete.lightened(0.06))
		_panel(0.0, length, top - 0.1, top + 0.8, 0.1, concrete.darkened(0.1), 0.0)
	builder._add_flat_roof(points, top, Color(0.40, 0.40, 0.40))
	# The auditorium block, set back from the edges.
	var inner := Geometry2D.offset_polygon(points, -param(spec, "set_back", 7.0), Geometry2D.JOIN_MITER)
	if inner.size() == 1 and inner[0].size() >= 3:
		var raised: PackedVector2Array = inner[0]
		if Geometry2D.is_polygon_clockwise(raised) != Geometry2D.is_polygon_clockwise(points):
			raised.reverse()
		var tall := top + param(spec, "tall", 9.0)
		for i in raised.size():
			var p := raised[i]
			var q := raised[(i + 1) % raised.size()]
			builder._add_wall(p, q, top, top, tall, Color(concrete.darkened(0.04), 0.0), false)
		builder._add_flat_roof(raised, tall, Color(0.42, 0.42, 0.42))
