extends "res://src/rail/train_meshes.gd"
## A steam locomotive and its tender, and a vintage passenger coach, modelled on the
## British LNER A3 Pacific "Flying Scotsman" (4-6-2) and its maroon-and-cream coaches.
## Built from boxes and tubes with vertex colours, like the other train shapes (see
## train_meshes.gd, which hands these kinds to this file): the front is towards -Z and the
## origin is at rail-top level in the middle of the car.
##
## The real engine is for 1435 mm track; here the wheels sit on New Zealand's 1067 mm rails and
## the body overhangs them. The wheels and rods are a still picture (they do not turn). It has
## no text on it: the number and name plates are not drawn.
##
## Kinds: "steam_loco", "steam_tender", "vintage_coach".

const BLACK := Color(0.07, 0.07, 0.08)
const SILVER := Color(0.66, 0.68, 0.70)
const STEEL := Color(0.42, 0.43, 0.45)
const BRASS := Color(0.78, 0.58, 0.18)
const COAL := Color(0.04, 0.04, 0.045)
const CREAM := Color(0.90, 0.85, 0.66)
## Wheel centre line from the middle of the track, and half the tyre width (metres).
const WHEEL_X := 0.585
const TYRE_HALF := 0.065
## How far the crank pins sit from the axle.
const CRANK := 0.38
## Connecting rod length, and the height of the crossheads (the cylinder centre line).
const ROD_LENGTH := 2.3
const CROSS_Y := 1.2


func _make(spec: Dictionary) -> void:
	var length := float(spec.get("length", 12.4))
	var green := Color.html(str(spec.get("body", "#33753c")))
	var red := Color.html(str(spec.get("stripe", "#b3141b")))
	match str(spec.get("kind", "")):
		"steam_loco":
			_locomotive(length, green, red)
		"steam_tender":
			_tender(length, green, red)
		_:
			_coach(spec)


## Letters and figures, 5 pixels wide and 7 high, for the number and name plates.
const FONT := {
	"A": [".XXX.", "X...X", "X...X", "XXXXX", "X...X", "X...X", "X...X"],
	"C": [".XXXX", "X....", "X....", "X....", "X....", "X....", ".XXXX"],
	"E": ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "XXXXX"],
	"F": ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "X...."],
	"G": [".XXXX", "X....", "X....", "X..XX", "X...X", "X...X", ".XXXX"],
	"I": ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "XXXXX"],
	"L": ["X....", "X....", "X....", "X....", "X....", "X....", "XXXXX"],
	"M": ["X...X", "XX.XX", "X.X.X", "X.X.X", "X...X", "X...X", "X...X"],
	"N": ["X...X", "XX..X", "X.X.X", "X..XX", "X...X", "X...X", "X...X"],
	"O": [".XXX.", "X...X", "X...X", "X...X", "X...X", "X...X", ".XXX."],
	"R": ["XXXX.", "X...X", "X...X", "XXXX.", "X.X..", "X..X.", "X...X"],
	"S": [".XXXX", "X....", "X....", ".XXX.", "....X", "....X", "XXXX."],
	"T": ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "..X.."],
	"Y": ["X...X", "X...X", ".X.X.", "..X..", "..X..", "..X..", "..X.."],
	"0": [".XXX.", "X...X", "X..XX", "X.X.X", "XX..X", "X...X", ".XXX."],
	"1": ["..X..", ".XX..", "..X..", "..X..", "..X..", "..X..", ".XXX."],
	"3": ["XXXX.", "....X", "....X", ".XXX.", "....X", "....X", "XXXX."],
	"6": [".XXX.", "X....", "X....", "XXXX.", "X...X", "X...X", ".XXX."],
}


## Writes text on the side of the car (plane x = x_abs, on the side -1 or +1), reading
## towards the front as seen from outside. "z_low" is the end of the text with the smaller z,
## "y_top" the top of the letters, "pixel" the size of one dot.
func _text_side(text: String, side: float, z_low: float, y_top: float, pixel: float,
		paint: Color, x_abs := 1.315) -> void:
	var width := float(text.length()) * 6.0 * pixel - pixel
	var start := z_low + width if side > 0.0 else z_low
	var direction := -side
	var x := side * x_abs
	for i in text.length():
		var glyph: Array = FONT.get(text[i], [])
		for row in glyph.size():
			var line: String = glyph[row]
			for column in line.length():
				if line[column] != "X":
					continue
				var z0 := start + direction * (float(i) * 6.0 + float(column)) * pixel
				var z1 := z0 + direction * pixel
				var y1 := y_top - float(row) * pixel
				var y0 := y1 - pixel
				_face(Vector3(x, y0, z0), Vector3(x, y1, z0), Vector3(x, y1, z1), Vector3(x, y0, z1),
					Vector3(side, 0.0, 0.0), paint)


## Writes text on a face looking towards the front (-Z), centred on x_centre.
func _text_front(text: String, x_centre: float, y_top: float, z: float, pixel: float, paint: Color) -> void:
	var width := float(text.length()) * 6.0 * pixel - pixel
	for i in text.length():
		var glyph: Array = FONT.get(text[i], [])
		for row in glyph.size():
			var line: String = glyph[row]
			for column in line.length():
				if line[column] != "X":
					continue
				# Seen from the front, the right-hand side of the reader is towards -X.
				var x0 := x_centre + width * 0.5 - (float(i) * 6.0 + float(column)) * pixel
				var x1 := x0 - pixel
				var y1 := y_top - float(row) * pixel
				var y0 := y1 - pixel
				_face(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z),
					Vector3.FORWARD, paint)


# ---------------------------------------------------------------- parts that move

## Where the moving parts of the engine sit, for the game to turn and slide them.
static func layout(length: float) -> Dictionary:
	var f := -length * 0.5
	return {"radius": 1.016, "crank": CRANK, "axle_y": 1.016, "axles": [f + 5.3, f + 7.55, f + 9.8],
		"rod_length": ROD_LENGTH, "cross_y": CROSS_Y}


## One moving part of the engine for one side (-1 left, +1 right): "wheel" (a driving wheel
## about its own centre, with a short crank pin), "wheel_long" (the middle wheel, whose pin
## carries the connecting rod), "coupling" (the rod joining the three pins, drawn where it
## sits when the pins point forward), "rod" (the connecting rod, drawn from its pin backwards
## along -Z), "cross" (the crosshead and piston rod, drawn at its own centre).
func _make_part(part: String, side: float, length: float) -> void:
	var f := -length * 0.5
	match part:
		"wheel", "wheel_long":
			_wheel(side, 0.0, 0.0, 1.016, false, true, BLACK, 24)
			var reach := 0.98 if part == "wheel_long" else 0.8
			_tube(Vector3(0.0, 0.0, -CRANK), 0, side * 0.66, side * reach, 0.055, 0.055, SILVER, 8)
		"coupling":
			_bar(side * 0.69, side * 0.755, Vector2(1.016, f + 5.3 - CRANK), Vector2(1.016, f + 9.8 - CRANK), 0.1, SILVER)
		"rod":
			_bar(side * 0.92, side * 0.98, Vector2(0.0, 0.0), Vector2(0.0, -ROD_LENGTH), 0.11, SILVER)
		"cross":
			_bar(side * 0.9, side * 0.99, Vector2(0.0, -0.12), Vector2(0.0, 0.12), 0.2, STEEL)
			_tube(Vector3(side * 0.95, 0.0, 0.0), 2, -1.25, 0.0, 0.035, 0.035, SILVER, 8)


# ---------------------------------------------------------------- the engine

func _locomotive(length: float, green: Color, red: Color) -> void:
	var f := -length * 0.5
	var b := length * 0.5
	var boiler_y := 2.74
	var cab_front := b - 2.6
	# Frames, buffer beam, buffers, drawhook.
	_box(Vector3(-0.5, 0.9, f + 0.3), Vector3(0.5, 1.35, b - 0.1), BLACK)
	_box(Vector3(-0.62, 1.3, f + 0.3), Vector3(0.62, 1.85, cab_front), BLACK)
	_box(Vector3(-1.37, 0.86, f), Vector3(1.37, 1.42, f + 0.26), red)
	for side: float in [-1.0, 1.0]:
		_tube(Vector3(side * 0.86, 1.14, 0.0), 2, f - 0.4, f, 0.09, 0.09, BLACK, 8)
		_tube(Vector3(side * 0.86, 1.14, 0.0), 2, f - 0.52, f - 0.4, 0.2, 0.2, SILVER, 12)
		# Lamp on each end of the buffer beam.
		_box(Vector3(side * 0.62 - 0.08, 1.42, f + 0.04), Vector3(side * 0.62 + 0.08, 1.72, f + 0.2), BLACK)
		_face(Vector3(side * 0.62 - 0.05, 1.5, f + 0.035), Vector3(side * 0.62 - 0.05, 1.64, f + 0.035),
			Vector3(side * 0.62 + 0.05, 1.64, f + 0.035), Vector3(side * 0.62 + 0.05, 1.5, f + 0.035),
			Vector3.FORWARD, CREAM)
	_box(Vector3(-0.05, 1.0, f - 0.3), Vector3(0.05, 1.14, f), SILVER * 0.8)
	# Running boards along both sides, with a dark edge below.
	for side: float in [-1.0, 1.0]:
		var x_in := side * 0.7
		var x_out := side * 1.37
		_box(Vector3(minf(x_in, x_out), 2.02, f + 0.5), Vector3(maxf(x_in, x_out), 2.12, cab_front), BLACK)
		_box(Vector3(minf(side * 1.34, x_out), 1.9, f + 0.5), Vector3(maxf(side * 1.34, x_out), 2.02, cab_front), green * 0.85)
	# Smokebox, door with a silver ring, handle and number plate.
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 0.3, f + 2.35, 0.95, 0.95, BLACK, 24)
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 0.2, f + 0.3, 0.88, 0.88, SILVER, 24)
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 0.14, f + 0.2, 0.76, 0.76, BLACK * 1.4, 24)
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 0.04, f + 0.14, 0.09, 0.07, SILVER, 8)
	for k in 6:
		var angle := TAU * float(k) / 6.0
		_tube(Vector3(0.82 * cos(angle), boiler_y + 0.82 * sin(angle), 0.0), 2, f + 0.12, f + 0.2,
			0.05, 0.05, SILVER, 6)
	_box(Vector3(-0.36, boiler_y + 0.46, f + 0.08), Vector3(0.36, boiler_y + 0.7, f + 0.14), BLACK * 0.6)
	_text_front("60103", 0.0, boiler_y + 0.58, f + 0.075, 0.021, Color(0.96, 0.95, 0.9))
	_box(Vector3(-0.08, boiler_y + 0.95, f + 0.6), Vector3(0.08, boiler_y + 1.1, f + 0.75), BLACK)
	# Boiler barrel, firebox, bands.
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 2.35, f + 7.6, 0.92, 0.92, green, 24)
	_tube(Vector3(0.0, boiler_y, 0.0), 2, f + 7.6, cab_front, 0.92, 1.06, green, 24)
	for z: float in [f + 3.3, f + 4.4, f + 5.9, f + 6.9]:
		_tube(Vector3(0.0, boiler_y, 0.0), 2, z, z + 0.1, 0.935, 0.935, BLACK, 24, false)
	# Handrails along the boiler.
	for side: float in [-1.0, 1.0]:
		_tube(Vector3(side * 0.97, 3.05, 0.0), 2, f + 0.7, cab_front, 0.02, 0.02, SILVER, 6)
	# Chimney (double chimney with a copper rim), dome, safety valve cover and whistle.
	_tube(Vector3(0.0, 0.0, f + 1.3), 1, 3.55, 3.88, 0.17, 0.2, BLACK, 14)
	_tube(Vector3(0.0, 0.0, f + 1.3), 1, 3.88, 4.0, 0.2, 0.27, BLACK, 14)
	_tube(Vector3(0.0, 0.0, f + 1.3), 1, 3.99, 4.02, 0.24, 0.24, BRASS, 14)
	_tube(Vector3(0.0, 0.0, f + 5.0), 1, 3.5, 3.88, 0.42, 0.33, green, 16)
	_tube(Vector3(0.0, 0.0, f + 5.0), 1, 3.88, 3.94, 0.36, 0.36, BRASS, 16)
	_tube(Vector3(0.0, 0.0, f + 7.9), 1, 3.6, 3.88, 0.17, 0.15, BRASS, 10)
	_tube(Vector3(0.0, 0.0, f + 8.6), 1, 3.62, 3.82, 0.04, 0.04, BRASS, 6)
	# Cylinders (three on the real engine: the outside two show), slide bars, pins and rods.
	for side: float in [-1.0, 1.0]:
		_tube(Vector3(side * 0.95, 1.2, 0.0), 2, f + 3.5, f + 4.3, 0.22, 0.22, BLACK, 14)
		_tube(Vector3(side * 0.95, 1.2, 0.0), 2, f + 3.42, f + 3.5, 0.17, 0.17, SILVER, 14)
		_tube(Vector3(side * 0.95, 1.2, 0.0), 2, f + 4.3, f + 4.45, 0.04, 0.04, SILVER, 6)
	# The driving wheels, coupling rods, connecting rods and crossheads are not in this still
	# model: they are separate parts (see _make_part) that the game turns and slides.
	for side: float in [-1.0, 1.0]:
		# Bogie wheels under the front, trailing wheel under the cab.
		_wheel(side, 0.48, f + 1.3, 0.48, true, false, BLACK * 1.3, 16)
		_wheel(side, 0.48, f + 2.9, 0.48, true, false, BLACK * 1.3, 16)
		_wheel(side, 0.56, f + 11.55, 0.56, true, false, BLACK * 1.3, 16)
	# Axles.
	for axle: Vector2 in [Vector2(0.48, f + 1.3), Vector2(0.48, f + 2.9), Vector2(1.016, f + 5.3),
			Vector2(1.016, f + 7.55), Vector2(1.016, f + 9.8), Vector2(0.56, f + 11.55)]:
		_tube(Vector3(0.0, axle.x, axle.y), 0, -WHEEL_X, WHEEL_X, 0.08, 0.08, BLACK, 6, false)
	# Cab with side windows, roof, and the sandboxes under the running boards.
	_box(Vector3(-1.3, 1.7, cab_front), Vector3(1.3, 3.95, b), green)
	_box(Vector3(-1.38, 3.95, cab_front - 0.1), Vector3(1.38, 4.03, b + 0.1), BLACK * 1.5)
	_box(Vector3(-0.9, 4.03, cab_front), Vector3(0.9, 4.09, b), BLACK * 1.3)
	for side: float in [-1.0, 1.0]:
		var x := side * 1.31
		for span: Array in [[cab_front + 0.35, cab_front + 1.15], [cab_front + 1.5, cab_front + 2.3]]:
			_face(Vector3(x, 2.85, span[0]), Vector3(x, 3.6, span[0]), Vector3(x, 3.6, span[1]),
				Vector3(x, 2.85, span[1]), Vector3(side, 0.0, 0.0), WINDOWS)
		# The engine number on the cab side, gold, and the name on a plate on the boiler.
		_text_side("60103", side, cab_front + 0.45, 2.7, 0.04, BRASS * 1.15)
		_box(Vector3(minf(side * 0.74, side * 0.95), 2.2, f + 2.55), Vector3(maxf(side * 0.74, side * 0.95), 2.62, f + 6.0), green * 0.6)
		_text_side("FLYING SCOTSMAN", side, f + 2.7, 2.54, 0.036, BRASS * 1.15, 0.955)
		# A cream line along the cab side.
		_face(Vector3(x, 2.2, cab_front + 0.1), Vector3(x, 2.26, cab_front + 0.1), Vector3(x, 2.26, b - 0.1),
			Vector3(x, 2.2, b - 0.1), Vector3(side, 0.0, 0.0), CREAM)
	_face(Vector3(-1.0, 1.9, b + 0.01), Vector3(-1.0, 3.4, b + 0.01), Vector3(1.0, 3.4, b + 0.01),
		Vector3(1.0, 1.9, b + 0.01), Vector3.BACK, BLACK * 0.5)
	# Smokebox top lamp.
	_box(Vector3(-0.1, boiler_y + 0.95, f + 0.55), Vector3(0.1, boiler_y + 1.12, f + 0.75), BLACK)


func _tender(length: float, green: Color, red: Color) -> void:
	var f := -length * 0.5
	var b := length * 0.5
	# Frame, tank, coal and the rear buffer beam.
	_box(Vector3(-0.9, 0.95, f), Vector3(0.9, 1.5, b), BLACK)
	_box(Vector3(-1.3, 1.45, f), Vector3(1.3, 3.4, b), green)
	_box(Vector3(-1.33, 3.4, f - 0.02), Vector3(1.33, 3.5, b + 0.02), green * 0.7)
	_box(Vector3(-1.15, 3.5, f + 0.5), Vector3(1.15, 3.78, b - 1.1), COAL)
	_box(Vector3(-0.9, 3.78, f + 0.8), Vector3(0.9, 3.95, b - 2.6), COAL * 1.2)
	_tube(Vector3(0.0, 0.0, b - 0.7), 1, 3.5, 3.58, 0.3, 0.3, SILVER * 0.6, 12)
	_box(Vector3(-1.37, 0.86, b - 0.26), Vector3(1.37, 1.45, b), red)
	for side: float in [-1.0, 1.0]:
		_tube(Vector3(side * 0.86, 1.14, 0.0), 2, b, b + 0.4, 0.09, 0.09, BLACK, 8)
		_tube(Vector3(side * 0.86, 1.14, 0.0), 2, b + 0.4, b + 0.52, 0.2, 0.2, SILVER, 12)
		var x := side * 1.31
		_text_side("LNER", side, -0.8, 3.1, 0.07, CREAM, 1.315)
		# A cream line and a dark panel line along the tank, and the three wheels each side.
		_face(Vector3(x, 2.3, f + 0.3), Vector3(x, 2.36, f + 0.3), Vector3(x, 2.36, b - 0.3),
			Vector3(x, 2.3, b - 0.3), Vector3(side, 0.0, 0.0), CREAM)
		_face(Vector3(x, 1.7, f + 0.3), Vector3(x, 1.74, f + 0.3), Vector3(x, 1.74, b - 0.3),
			Vector3(x, 1.7, b - 0.3), Vector3(side, 0.0, 0.0), BLACK)
		for z: float in [f + 1.5, f + 4.45, f + 7.4]:
			_wheel(side, 0.55, z, 0.55, true, false, BLACK * 1.3, 16)
	# The walkway across the gap to the cab.
	_box(Vector3(-1.0, 1.9, f - 0.8), Vector3(1.0, 2.0, f), BLACK)
	for z: float in [f + 1.5, f + 4.45, f + 7.4]:
		_tube(Vector3(0.0, 0.55, z), 0, -WHEEL_X, WHEEL_X, 0.07, 0.07, BLACK, 6, false)
	_face(Vector3(-0.7, 2.6, b + 0.01), Vector3(-0.7, 3.2, b + 0.01), Vector3(0.7, 3.2, b + 0.01),
		Vector3(0.7, 2.6, b + 0.01), Vector3.BACK, BLACK * 0.6)


# ---------------------------------------------------------------- the coach

func _coach(spec: Dictionary) -> void:
	var length := float(spec.get("length", 20.0))
	var width := float(spec.get("width", 2.74))
	var maroon := Color.html(str(spec.get("body", "#6e1a22")))
	var cream := Color.html(str(spec.get("stripe", "#e6dcb4")))
	var roof := Color.html(str(spec.get("roof", "#8d8f92")))
	var half := width * 0.5
	var f := -length * 0.5
	var b := length * 0.5
	_box(Vector3(-half * 0.8, 0.72, f + 0.3), Vector3(half * 0.8, 1.05, b - 0.3), UNDERFRAME)
	for z: float in [f + 3.0, b - 3.0]:
		_box(Vector3(-half * 0.55, 0.3, z - 1.3), Vector3(half * 0.55, 0.62, z + 1.3), BLACK)
		for z2: float in [z - 1.0, z + 1.0]:
			for side: float in [-1.0, 1.0]:
				_wheel(side, 0.45, z2, 0.45, true, false, BLACK * 1.3, 14)
			_tube(Vector3(0.0, 0.45, z2), 0, -WHEEL_X, WHEEL_X, 0.06, 0.06, BLACK, 6, false)
	# Lower body maroon, upper body cream with a row of dark windows, a pale rounded roof.
	_box(Vector3(-half, 1.0, f), Vector3(half, 2.15, b), maroon)
	_box(Vector3(-half, 2.15, f), Vector3(half, 3.35, b), cream)
	_box(Vector3(-half * 0.9, 3.35, f + 0.1), Vector3(half * 0.9, 3.5, b - 0.1), roof)
	_box(Vector3(-half * 0.6, 3.5, f + 0.2), Vector3(half * 0.6, 3.58, b - 0.2), roof * 0.9)
	_window_band(half, 2.4, 3.1, f + 1.2, b - 1.2)
	# Dark end doors / corridor connections.
	for z: float in [f, b]:
		_box(Vector3(-0.7, 1.15, z - 0.06 if z < 0.0 else z), Vector3(0.7, 3.2, z if z < 0.0 else z + 0.06), BLACK * 1.4)


# ---------------------------------------------------------------- building blocks

## One quad, wound the way Godot draws it (clockwise as seen from outside) whichever way
## round the corners are given.
func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, paint: Color) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		_quad(a, b, c, d, normal, paint)
	else:
		_quad(a, d, c, b, normal, paint)


func _push(point: Vector3, normal: Vector3, paint: Color) -> void:
	_vertices.append(point)
	_normals.append(normal.normalized())
	_colors.append(paint)


## One triangle with a normal at each corner, wound clockwise as seen from outside.
func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, paint: Color) -> void:
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		_push(a, na, paint)
		_push(c, nc, paint)
		_push(b, nb, paint)
	else:
		_push(a, na, paint)
		_push(b, nb, paint)
		_push(c, nc, paint)


## A point "along" an axis (0 = X, 1 = Y, 2 = Z) with two sideways offsets.
func _axis_point(axis: int, along: float, u: float, v: float) -> Vector3:
	if axis == 0:
		return Vector3(along, u, v)
	if axis == 1:
		return Vector3(u, along, v)
	return Vector3(u, v, along)


## A round tube or cone around a line through "origin" in the direction of an axis, from
## a0 to a1 along it, with radius r0 at the start and r1 at the end. Smooth shaded.
func _tube(origin: Vector3, axis: int, a0: float, a1: float, r0: float, r1: float, paint: Color,
		segs := 16, caps := true) -> void:
	if r0 <= 0.0 and r1 <= 0.0:
		return
	for i in segs:
		var t0 := TAU * float(i) / float(segs)
		var t1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(t0)
		var s0 := sin(t0)
		var c1 := cos(t1)
		var s1 := sin(t1)
		var p00 := origin + _axis_point(axis, a0, r0 * c0, r0 * s0)
		var p01 := origin + _axis_point(axis, a0, r0 * c1, r0 * s1)
		var p10 := origin + _axis_point(axis, a1, r1 * c0, r1 * s0)
		var p11 := origin + _axis_point(axis, a1, r1 * c1, r1 * s1)
		var n0 := _axis_point(axis, 0.0, c0, s0)
		var n1 := _axis_point(axis, 0.0, c1, s1)
		_tri(p00, p01, p11, n0, n1, n1, paint)
		_tri(p00, p11, p10, n0, n1, n0, paint)
		if caps:
			var forward := _axis_point(axis, 1.0 if a1 >= a0 else -1.0, 0.0, 0.0)
			_tri(origin + _axis_point(axis, a0, 0.0, 0.0), p01, p00, -forward, -forward, -forward, paint * 0.8)
			_tri(origin + _axis_point(axis, a1, 0.0, 0.0), p10, p11, forward, forward, forward, paint * 0.9)


## A flat ring around the X axis: tyres.
func _ring(origin: Vector3, x0: float, x1: float, r_in: float, r_out: float, paint: Color, segs: int) -> void:
	var lo := minf(x0, x1)
	var hi := maxf(x0, x1)
	for i in segs:
		var t0 := TAU * float(i) / float(segs)
		var t1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(t0)
		var s0 := sin(t0)
		var c1 := cos(t1)
		var s1 := sin(t1)
		var o0 := Vector3(0.0, s0, c0)
		var o1 := Vector3(0.0, s1, c1)
		# Outer face, inner face and the two sides.
		_tri(origin + Vector3(lo, r_out * s0, r_out * c0), origin + Vector3(lo, r_out * s1, r_out * c1),
			origin + Vector3(hi, r_out * s1, r_out * c1), o0, o1, o1, paint)
		_tri(origin + Vector3(lo, r_out * s0, r_out * c0), origin + Vector3(hi, r_out * s1, r_out * c1),
			origin + Vector3(hi, r_out * s0, r_out * c0), o0, o1, o0, paint)
		_tri(origin + Vector3(lo, r_in * s0, r_in * c0), origin + Vector3(lo, r_in * s1, r_in * c1),
			origin + Vector3(hi, r_in * s1, r_in * c1), -o0, -o1, -o1, paint * 0.7)
		_tri(origin + Vector3(lo, r_in * s0, r_in * c0), origin + Vector3(hi, r_in * s1, r_in * c1),
			origin + Vector3(hi, r_in * s0, r_in * c0), -o0, -o1, -o0, paint * 0.7)
		for end in 2:
			var x := lo if end == 0 else hi
			var n := Vector3.LEFT if end == 0 else Vector3.RIGHT
			_tri(origin + Vector3(x, r_in * s0, r_in * c0), origin + Vector3(x, r_out * s0, r_out * c0),
				origin + Vector3(x, r_out * s1, r_out * c1), n, n, n, paint * 0.9)
			_tri(origin + Vector3(x, r_in * s0, r_in * c0), origin + Vector3(x, r_out * s1, r_out * c1),
				origin + Vector3(x, r_in * s1, r_in * c1), n, n, n, paint * 0.9)


## A flat bar in the Y-Z plane between two points ("y, z" in each Vector2), "width" wide,
## from x0 to x1 across. For spokes and rods.
func _bar(x0: float, x1: float, a: Vector2, b: Vector2, width: float, paint: Color) -> void:
	var lo := minf(x0, x1)
	var hi := maxf(x0, x1)
	if hi - lo < 0.001 or a.distance_to(b) < 0.001:
		return
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	var h := n * width * 0.5
	var p0 := a - h
	var p1 := a + h
	var p2 := b + h
	var p3 := b - h
	_face(_yz(lo, p0), _yz(lo, p1), _yz(lo, p2), _yz(lo, p3), Vector3.LEFT, paint * 0.85)
	_face(_yz(hi, p0), _yz(hi, p1), _yz(hi, p2), _yz(hi, p3), Vector3.RIGHT, paint)
	_face(_yz(lo, p0), _yz(hi, p0), _yz(hi, p1), _yz(lo, p1), Vector3(0.0, -d.x, -d.y), paint * 0.7)
	_face(_yz(lo, p1), _yz(hi, p1), _yz(hi, p2), _yz(lo, p2), Vector3(0.0, n.x, n.y), paint * 0.9)
	_face(_yz(lo, p2), _yz(hi, p2), _yz(hi, p3), _yz(lo, p3), Vector3(0.0, d.x, d.y), paint * 0.7)
	_face(_yz(lo, p3), _yz(hi, p3), _yz(hi, p0), _yz(lo, p0), Vector3(0.0, -n.x, -n.y), paint * 0.6)


func _yz(x: float, point: Vector2) -> Vector3:
	return Vector3(x, point.x, point.y)


## One wheel on the given side (-1 left, +1 right): a steel tyre, and either a solid disc
## (disc true) or open spokes (with a balance weight on the side opposite the crank pin, towards +Z).
func _wheel(side: float, y: float, z: float, r: float, disc: bool, weight: bool,
		centre: Color, segs: int) -> void:
	var origin := Vector3(0.0, y, z)
	_ring(origin, side * (WHEEL_X - TYRE_HALF), side * (WHEEL_X + TYRE_HALF), r - 0.11, r, STEEL, segs)
	var x0 := side * (WHEEL_X - 0.03)
	var x1 := side * (WHEEL_X + 0.03)
	if disc:
		_tube(origin, 0, x0, x1, r - 0.1, r - 0.1, centre, segs)
	else:
		var count := 10
		for k in count:
			var angle := TAU * float(k) / float(count)
			var inner := 0.16
			_bar(x0, x1, Vector2(y + inner * sin(angle), z + inner * cos(angle)),
				Vector2(y + (r - 0.1) * sin(angle), z + (r - 0.1) * cos(angle)), 0.1, centre * 1.2)
		if weight:
			for k in 5:
				var angle := (float(k) - 2.0) * 0.17
				_bar(x0, x1, Vector2(y + 0.3 * sin(angle), z + 0.3 * cos(angle)),
					Vector2(y + (r - 0.1) * sin(angle), z + (r - 0.1) * cos(angle)), 0.14, centre * 1.2)
	_tube(origin, 0, side * (WHEEL_X - 0.09), side * (WHEEL_X + 0.09), r * 0.15, r * 0.15, centre * 1.5, 10)
