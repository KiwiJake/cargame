extends "res://src/landmarks/landmark_base.gd"
## Tūranga, the central library: five storeys of glass wrapped in gold-bronze vertical fins.
## Params: height, fin (colour), fin_gap.


func build(builder, points: PackedVector2Array, _box: Dictionary, base: float, high: float,
		_pick: int, ground: Callable, _streets: Array) -> void:
	_builder = builder
	_ground = ground
	var height := param(spec, "height", 23.0)
	var top := high + height
	var fin := colour(spec, "fin", Color(0.72, 0.56, 0.30))
	var gap := param(spec, "fin_gap", 1.3)
	var glass := Color(0.16, 0.20, 0.24)
	for wall: Array in _wall_list(points):
		var length: float = wall[0]
		var a: Vector2 = wall[1]
		var b: Vector2 = wall[2]
		if length < 1.0:
			continue
		builder._add_wall(a, b, base, high, top, Color(glass, GLASS), true)
		_face(a, b)
		# Floor bands, and a glazed ground floor with no fins.
		for level in range(1, 5):
			var y := high + height * float(level) / 5.0
			_panel(0.0, length, y - 0.15, y + 0.15, 0.08, fin, 0.0)
		_panel(0.0, length, top - 0.2, top + 0.7, 0.05, fin, 0.0)
		var count := int(floor(length / gap))
		for k in range(1, count):
			var s := gap * float(k) + (length - gap * float(count)) * 0.5
			_box(_at(s, high + height * 0.6 + 0.9, 0.18), Vector3(0.22, height * 0.8 - 1.0, 0.36), fin)
	builder._add_flat_roof(points, top, Color(0.30, 0.31, 0.32))
