extends "res://src/landmarks/landmark_base.gd"
## The Cardboard (Transitional) Cathedral: a tall A-frame of cardboard tubes, with a
## stained-glass triangle at each end. Params: rise (ridge height above the low walls), wall.

const PANES := [Color(0.16, 0.30, 0.62), Color(0.10, 0.55, 0.60), Color(0.90, 0.65, 0.15),
	Color(0.80, 0.22, 0.20), Color(0.45, 0.25, 0.60), Color(0.20, 0.60, 0.35)]


func build(builder, _points: PackedVector2Array, box: Dictionary, _base: float, high: float,
		_pick: int, ground: Callable, _streets: Array) -> void:
	_builder = builder
	_ground = ground
	var low := high + param(spec, "wall", 3.0)
	var peak := low + param(spec, "rise", 18.0)
	var axis: Vector2 = box["axis"]
	var across := axis.orthogonal()
	var centre: Vector2 = box["centre"]
	var hl: float = box["half_long"]
	var hs: float = box["half_short"]
	var roof := Color(0.88, 0.88, 0.84)
	var tube := Color(0.62, 0.50, 0.34)
	var corner := func(along: float, side: float, y: float) -> Vector3:
		var p: Vector2 = centre + axis * along + across * side
		return Vector3(p.x, y, p.y)
	for side in [-1.0, 1.0]:
		var outward := Vector3(across.x * side, 0.0, across.y * side)
		var up := Vector3(0.0, 1.0, 0.0)
		var slope := (outward * (peak - low) + up * hs).normalized()
		var f0: Vector3 = corner.call(-hl, hs * side, low)
		var f1: Vector3 = corner.call(hl, hs * side, low)
		var r1: Vector3 = corner.call(hl, 0.0, peak)
		var r0: Vector3 = corner.call(-hl, 0.0, peak)
		_rect(f0, f1, r1, r0, slope, Color(roof, PLAIN))
		# Low side wall (the shipping containers).
		var g0: Vector3 = corner.call(-hl, hs * side, high - 0.3)
		var g1: Vector3 = corner.call(hl, hs * side, high - 0.3)
		_solid_rect(g0, g1, f1, f0, outward, Color(0.55, 0.55, 0.52, PLAIN))
		# Cardboard tube ribs, every 3 metres.
		var count := int(floor(hl * 2.0 / 3.0))
		for k in count + 1:
			var along := -hl + minf(3.0 * float(k), hl * 2.0)
			var step := Vector3(axis.x, 0.0, axis.y) * 0.22
			var lift := slope * 0.06
			var a: Vector3 = corner.call(along, hs * side, low)
			var b: Vector3 = corner.call(along, 0.0, peak)
			_rect(a - step + lift, a + step + lift, b + step + lift, b - step + lift, slope, tube)
	# The two ends: stained glass in tall strips under the slope.
	for end in [-1.0, 1.0]:
		var toward := Vector3(axis.x * end, 0.0, axis.y * end)
		var strips := PANES.size() * 2
		for k in strips:
			var s0 := -hs + 2.0 * hs * float(k) / strips
			var s1 := -hs + 2.0 * hs * float(k + 1) / strips
			var tall := func(side: float) -> float:
				return peak - (peak - low) * absf(side) / hs
			var paint: Color = PANES[(k * 5) % PANES.size()]
			var q0: Vector3 = corner.call(hl * end, s0, high)
			var q1: Vector3 = corner.call(hl * end, s1, high)
			var q2: Vector3 = corner.call(hl * end, s1, tall.call(s1))
			var q3: Vector3 = corner.call(hl * end, s0, tall.call(s0))
			_rect(q0, q1, q2, q3, toward, Color(paint, GLASS))
		for k in range(0, 3):
			var s := -hs + hs * float(k)
			_rect(corner.call(hl * end + 0.05 * end, s - 0.15, high),
				corner.call(hl * end + 0.05 * end, s + 0.15, high),
				corner.call(hl * end + 0.05 * end, s + 0.15, peak - (peak - low) * absf(s) / hs),
				corner.call(hl * end + 0.05 * end, s - 0.15, peak - (peak - low) * absf(s) / hs),
				toward, tube)
	# The car can hit the end walls too.
	for end in [-1.0, 1.0]:
		for corner_point: Vector3 in [corner.call(hl * end, -hs, high), corner.call(hl * end, hs, high),
				corner.call(hl * end, hs, low), corner.call(hl * end, -hs, high),
				corner.call(hl * end, hs, low), corner.call(hl * end, -hs, low)]:
			builder.add_solid(corner_point)
