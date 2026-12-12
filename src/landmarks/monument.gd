extends "res://src/landmarks/landmark_base.gd"
## Bridge of Remembrance: a stone triumphal arch the road runs through. It is built at a place
## and heading from the config (not from a map building), and has no collision, so it can never
## block a road if it sits a little off. Params: span, depth, height, pier, stone.


func build(builder, points: PackedVector2Array, box: Dictionary, _base: float, high: float,
		_pick: int, ground: Callable, _streets: Array) -> void:
	_builder = builder
	_ground = ground
	var stone := colour(spec, "stone", Color(0.83, 0.79, 0.70))
	var trim := stone.lightened(0.08)
	var span := param(spec, "span", 11.0)
	var depth := param(spec, "depth", 6.0)
	var pier := param(spec, "pier", 4.2)
	var height := param(spec, "height", 13.0)
	var opening := param(spec, "opening", 6.8)
	var along: Vector2 = box["axis"]  # The direction the road runs.
	var side := along.orthogonal()
	var centre: Vector2 = box["centre"]
	# Piers either side of the road, a deck over the opening, and an attic above.
	for sign_s in [-1.0, 1.0]:
		var p: Vector2 = centre + side * (span * 0.5 + pier * 0.5) * sign_s
		var y := float(ground.call(p))
		_frame(p - along * depth * 0.5 - side * pier * 0.5, along)
		_box_at(p, along, Vector2(depth, pier), y + height * 0.5, height, stone)
		_box_at(p, along, Vector2(depth + 0.8, pier + 0.8), y + height - 0.3, 0.6, trim)
	var low := high
	var lintel := centre
	_box_at(lintel, along, Vector2(depth, span), low + opening + (height - opening) * 0.5,
		height - opening, stone)
	_box_at(lintel, along, Vector2(depth + 0.8, span + 2.0 * pier + 0.8), low + height + 0.4, 0.8, trim)
	# The attic: a lower block carrying the name panel.
	_box_at(lintel, along, Vector2(depth - 1.0, span + pier), low + height + 1.8, 2.0, stone)
	_box_at(lintel, along, Vector2(depth - 0.6, span + pier + 0.8), low + height + 3.0, 0.5, trim)


## A block whose plan is "size" (along the road, across it) centred on "at".
func _box_at(at: Vector2, along: Vector2, size: Vector2, y_middle: float, tall: float,
		color: Color) -> void:
	_frame(at, along)
	_box(Vector3(at.x, y_middle, at.y), Vector3(size.x, tall, size.y), color)
