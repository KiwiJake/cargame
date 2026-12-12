extends "res://src/landmarks/landmark_base.gd"
## Riccarton House: a two-storey white weatherboard homestead with gabled bays, a cedar
## shingle roof, chimneys and a verandah. Params: height, wall, roof.


func build(builder, points: PackedVector2Array, box: Dictionary, base: float, high: float,
		_pick: int, ground: Callable, streets: Array) -> void:
	_builder = builder
	_ground = ground
	var height := param(spec, "height", 7.2)
	var top := high + height
	var wall := colour(spec, "wall", Color(0.93, 0.92, 0.86))
	var shingle := colour(spec, "roof", Color(0.40, 0.31, 0.24))
	var rise := clampf(float(box["half_short"]) * 0.55, 1.8, 4.0)
	builder._add_pitched_roof(points, box, top, rise, false, shingle, wall)
	var middle := Vector2.ZERO
	for point in points:
		middle += point / float(points.size())
	var toward := toward_street(middle, streets)
	var porch_done := false
	for item: Array in _wall_list(points):
		var length: float = item[0]
		var a: Vector2 = item[1]
		var b: Vector2 = item[2]
		if length < 1.5:
			continue
		builder._add_wall(a, b, base, high, top, Color(wall, 1.0), true)
		_face(a, b)
		_panel(0.0, length, high + 0.2, high + 0.5, 0.05, wall.darkened(0.1), 0.0)
		for y in [high + 1.1, high + 4.1]:
			var count := int(floor(length / 4.0))
			for k in count:
				var s := (length / float(maxi(count, 1))) * (float(k) + 0.5)
				_window(s - 0.55, s + 0.55, y, y + 1.7, 2, 0.0)
		# A verandah along the longest wall that faces the street (or the longest wall).
		if not porch_done and length > 8.0 and (toward == Vector2.ZERO or _out.dot(toward) > 0.3):
			porch_done = true
			var eave := high + 3.3
			var count := int(floor(length / 2.6))
			for k in count + 1:
				_box(_at(minf(2.6 * float(k) + 0.6, length - 0.3), high + 1.65, 2.5),
					Vector3(0.18, 3.3, 0.18), Color(wall, PLAIN))
			_rect(_at(0.0, eave + 0.4, 0.0), _at(length, eave + 0.4, 0.0), _at(length, eave, 2.8),
				_at(0.0, eave, 2.8), Vector3(_out.x, 1.0, _out.y), Color(shingle.darkened(0.1), 0.0))
			_rect(_at(0.0, eave + 0.4, 0.0), _at(0.0, eave, 2.8), _at(length, eave, 2.8),
				_at(length, eave + 0.4, 0.0), Vector3(0.0, -1.0, 0.0), Color(wall, PLAIN))
	# Two chimneys on the ridge.
	var axis: Vector2 = box["axis"]
	_frame(box["centre"] - axis * float(box["half_long"]) * 0.55, axis)
	for k in 2:
		var shift := float(box["half_long"]) * 1.1 * float(k)
		_box(_at(shift, top + rise + 0.5, 0.0), Vector3(0.9, 3.0, 0.9), Color(0.55, 0.30, 0.24))
