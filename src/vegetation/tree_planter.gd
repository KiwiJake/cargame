extends RefCounted
## Decides where trees stand in one map cell. Single trees and tree rows are
## where OpenStreetMap puts them. Woods and parks are mapped as areas, so trees
## are spread evenly inside them. Safe to call from a worker thread.

const BROADLEAF := 0
const CONIFER := 1
const POHUTUKAWA := 2
const CABBAGE := 3
const BUCKET := 25.0
const MAXIMUM := 6000
## Metres between trees inside each kind of area.
const SPACING := {"wood": 9.0, "forest": 8.0, "scrub": 6.0, "park": 26.0}

## One Array of Transform3D for each tree shape.
var placed: Array = [[], [], [], []]
## Triangles of the trunks, which the car can hit.
var solid := PackedVector3Array()
var count := 0
var _bounds: Rect2
var _ground: Callable
var _lines: Dictionary = {}  # Vector2i -> [[a, b, clearance], ...]
var _outlines: Dictionary = {}  # Vector2i -> [outline, ...]


## "bounds" is the cell; "ground" returns the ground height under a point.
func setup(bounds: Rect2, ground: Callable) -> void:
	_bounds = bounds
	_ground = ground


## No tree stands within "clearance" of this line (a road or waterway).
func keep_clear(points: PackedVector2Array, clearance: float) -> void:
	for i in range(1, points.size()):
		var segment := [points[i - 1], points[i], clearance]
		var area := Rect2(points[i - 1], Vector2.ZERO).expand(points[i]).grow(clearance)
		for key in _keys(area):
			if not _lines.has(key):
				_lines[key] = []
			_lines[key].append(segment)


func keep_out_of(outline: PackedVector2Array) -> void:
	if outline.size() < 3:
		return
	var area := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		area = area.expand(point)
	for key in _keys(area):
		if not _outlines.has(key):
			_outlines[key] = []
		_outlines[key].append(outline)


## A tree mapped on its own.
func add_single(point: Vector2, tags_shape := BROADLEAF) -> void:
	_plant(point, tags_shape, 1.0, true)


func add_row(points: PackedVector2Array) -> void:
	var along := 0.0
	for i in range(1, points.size()):
		var length := points[i - 1].distance_to(points[i])
		while along < length:
			_plant(points[i - 1].lerp(points[i], along / length), BROADLEAF, 0.9, true)
			along += 8.0
		along -= length


func add_area(outline: PackedVector2Array, kind: String) -> void:
	if outline.size() < 3 or not SPACING.has(kind):
		return
	var area := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		area = area.expand(point)
	area = area.intersection(_bounds)
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	var spacing: float = SPACING[kind]
	for i in range(floori(area.position.x / spacing), floori(area.end.x / spacing) + 1):
		for j in range(floori(area.position.y / spacing), floori(area.end.y / spacing) + 1):
			# The same scatter every time, without a random number generator.
			var jitter := Vector2(_noise(i, j, 1) - 0.5, _noise(i, j, 2) - 0.5) * 0.75
			var point := (Vector2(i + 0.5, j + 0.5) + jitter) * spacing
			if not Geometry2D.is_point_in_polygon(point, outline):
				continue
			var shape := BROADLEAF
			if kind == "forest" or (kind == "wood" and _noise(i, j, 3) < 0.4):
				shape = CONIFER
			var size := 0.3 if kind == "scrub" else 1.0
			_plant(point, shape, size, kind != "scrub")


static func _noise(i: int, j: int, salt: int) -> float:
	return float(absi(hash(Vector3i(i, j, salt))) % 10000) / 10000.0


func _plant(point: Vector2, shape: int, size: float, has_trunk: bool) -> void:
	if count >= MAXIMUM or not _bounds.has_point(point):
		return
	var key := Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))
	for segment in _lines.get(key, []):
		if point.distance_to(Geometry2D.get_closest_point_to_segment(
				point, segment[0], segment[1])) < segment[2]:
			return
	for outline in _outlines.get(key, []):
		if Geometry2D.is_point_in_polygon(point, outline):
			return
	var pick := absi(hash(Vector2i(roundi(point.x * 10.0), roundi(point.y * 10.0))))
	# Some broadleaf trees are pohutukawa or cabbage trees, chosen by position.
	if shape == BROADLEAF and size >= 0.9:
		@warning_ignore("integer_division")
		var kind := (pick / 7) % 20
		if kind < 4:
			shape = POHUTUKAWA
		elif kind == 4:
			shape = CABBAGE
	var scale := size * (0.75 + float(pick % 100) * 0.006)
	var base: float = _ground.call(point)
	var turn := Basis(Vector3.UP, float(pick % 628) * 0.01).scaled(Vector3.ONE * scale)
	placed[shape].append(Transform3D(turn, Vector3(point.x, base - 0.1, point.y)))
	count += 1
	if has_trunk:
		_add_trunk(Vector3(point.x, base - 0.3, point.y), 0.22 * scale)


func _add_trunk(foot: Vector3, half: float) -> void:
	var corners := [Vector3(-half, 0, -half), Vector3(half, 0, -half),
		Vector3(half, 0, half), Vector3(-half, 0, half)]
	var up := Vector3(0.0, 2.0, 0.0)
	for i in 4:
		var a: Vector3 = foot + corners[i]
		var b: Vector3 = foot + corners[(i + 1) % 4]
		for vertex in [a, b, b + up, a, b + up, a + up]:
			solid.append(vertex)


func _keys(area: Rect2) -> Array[Vector2i]:
	var keys: Array[Vector2i] = []
	# Only the part inside the cell can matter.
	var inside := area.intersection(_bounds.grow(BUCKET))
	if inside.size.x < 0.0 or inside.size.y < 0.0 or not area.intersects(_bounds.grow(BUCKET), true):
		return keys
	for x in range(floori(inside.position.x / BUCKET), floori(inside.end.x / BUCKET) + 1):
		for y in range(floori(inside.position.y / BUCKET), floori(inside.end.y / BUCKET) + 1):
			keys.append(Vector2i(x, y))
	return keys
