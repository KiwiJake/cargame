extends "res://src/landmarks/landmark_base.gd"
## Gothic Revival stone building: ChristChurch Cathedral, the Arts Centre, Canterbury Museum.
## Stone walls with buttresses and pointed windows, a steep slate roof, and (when the config
## asks) a rose window and a west tower. Params: height, rise, stone, trim, roof, rose,
## tower (height, 0 for none), spire (height of the spire, 0 for none), tower_side.

const STONE := Color(0.62, 0.60, 0.55)
const TRIM_STONE := Color(0.80, 0.77, 0.69)
const BAY_SPACING := 4.2


func build(builder, points: PackedVector2Array, box: Dictionary, base: float, high: float,
		_pick: int, ground: Callable, streets: Array) -> void:
	_builder = builder
	_ground = ground
	var wall_height := param(spec, "height", 12.0)
	var top := high + wall_height
	var stone := colour(spec, "stone", STONE)
	var trim := colour(spec, "trim", TRIM_STONE)
	var slate := colour(spec, "roof", SLATE)
	var rise := param(spec, "rise", clampf(float(box["half_short"]) * 0.9, 3.0, 11.0))
	var middle := Vector2.ZERO
	for point in points:
		middle += point / float(points.size())
	var toward_road := toward_street(middle, streets)
	var rose_done := false
	var tower_done := param(spec, "tower", 0.0) <= 0.0
	for wall: Array in _wall_list(points):
		var length: float = wall[0]
		var a: Vector2 = wall[1]
		var b: Vector2 = wall[2]
		if length < 1.5:
			continue
		builder._add_wall(a, b, base, high, top, Color(stone, 0.0), true)
		_face(a, b)
		_panel(-0.1, length + 0.1, top - 0.5, top + 0.12, 0.12, trim, 0.0)  # Cornice.
		_panel(-0.1, length + 0.1, high + 0.5, high + 0.9, 0.1, trim, 0.0)  # Plinth course.
		var end := is_end(a, b, box)
		var bays := maxi(int(floor(length / BAY_SPACING)), 1)
		var gap := length / float(bays)
		for k in bays:
			var middle_s := gap * (float(k) + 0.5)
			var out := 0.0
			var tall := minf(wall_height * 0.55, 7.0)
			if length > 6.0 and not (end and k == bays / 2 and bays % 2 == 1):
				_pointed_window(middle_s, high + 2.4, high + 2.4 + tall * 0.6,
					minf(0.75, gap * 0.22), out, trim)
		# Buttresses between the windows, stepping in as they rise.
		for k in range(0, bays + 1):
			var s := gap * float(k)
			if length > 6.0:
				_box(_at(s, high + wall_height * 0.3, 0.35), Vector3(0.7, wall_height * 0.6, 0.7), trim)
				_box(_at(s, high + wall_height * 0.7, 0.2), Vector3(0.5, wall_height * 0.45, 0.45), trim)
		if end and length > 6.0:
			var faces_road := toward_road != Vector2.ZERO and _out.dot(toward_road) > 0.2
			if not rose_done and (faces_road or toward_road == Vector2.ZERO):
				rose_done = true
				# The big door under the rose window.
				_pointed_window(length * 0.5, high, high + 3.4, 1.3, 0.0, trim)
				if param(spec, "rose", 1.0) > 0.0:
					_rose_window(length * 0.5, minf(high + wall_height * 0.78, high + 18.0),
						minf(param(spec, "rose_radius", 3.2), length * 0.18), 0.0, trim)
				if not tower_done:
					tower_done = true
					var side := param(spec, "tower_side", minf(length * 0.3, 9.0))
					var out_dir := _out
					var centre := (a + b) * 0.5 + out_dir * (side * 0.5 - 0.1)
					var floor_y := float(ground.call(centre))
					var axis := _along
					_tower(centre, axis, side, minf(floor_y, high), high + param(spec, "tower", 20.0),
						stone, trim, slate, param(spec, "spire", 0.0))
	# Steep slate roof with gable ends and a ridge cap.
	builder._add_pitched_roof(points, box, top, rise, false, slate, stone)
	var axis: Vector2 = box["axis"]
	var ridge_from: Vector2 = (box["centre"] as Vector2) - axis * float(box["half_long"])
	var ridge_to: Vector2 = (box["centre"] as Vector2) + axis * float(box["half_long"])
	_frame(ridge_from, axis)
	var ridge_len: float = ridge_from.distance_to(ridge_to)
	_box(_at(ridge_len * 0.5, top + rise + 0.1, 0.0), Vector3(ridge_len, 0.25, 0.4), trim)
