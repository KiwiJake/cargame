extends RefCounted
## Builds flat road triangles from a RoadGraph, grouped into square tiles.
## Road pieces may overlap at joins. This is harmless because they share one
## height and a world-space texture, so overlaps look identical.

const Rules = preload("res://src/roads/road_rules.gd")
const Signs = preload("res://src/signs/sign_rules.gd")

const TILE_SIZE := 256.0
const ROAD_Y := 0.02
const MARK_Y := 0.03
const DASH := 3.0
const GAP := 7.0
const MARK_HALF_WIDTH := 0.06
## Solid edge lines on main roads, and give way / stop lines at side streets.
const EDGE_HALF_WIDTH := 0.075
const EDGE_INSET := 0.4
const STOP_DEPTH := 0.4
## Footpaths: width, the small gap left at the road edge, and the height above the ground
## (8 cm, like a kerb; lower and the grass shows through and flickers).
const PATH_WIDTH := 1.8
const PATH_GAP := 0.1
const PATH_Y := 0.08
## Streets that get footpaths when they are in a town (limit 60 or less, lit, or residential).
const PATH_KINDS := ["residential", "living_street", "unclassified", "tertiary", "secondary", "primary"]
## Zebra crossing bars: width of one bar (and of the gap), and their length along the road.
const ZEBRA_BAR := 0.5
const ZEBRA_LENGTH := 3.0

## Vector2i tile -> { "road": Array of Vector3, "marks": Array of Vector3 }
var tiles: Dictionary = {}
## If set, only geometry centred inside this rectangle is built. Streaming uses
## it so that neighbouring map cells never build the same piece twice.
var bounds := Rect2()
## Mapped crossing nodes: [{ "id": int, "tags": Dictionary }]. Marked ones get zebra stripes.
var crossings: Array = []


func build(graph) -> void:
	tiles.clear()
	for way in graph.ways:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			if _owns((points[i - 1] + points[i]) * 0.5):
				_add_strip("road", points[i - 1], points[i], way["width"] * 0.5, ROAD_Y)
	for id in graph.nodes:
		_add_joint(graph, id)
	for way in graph.ways:
		_add_markings(graph, way)
		_add_stop_lines(graph, way)
		_add_footpaths(graph, way)
	for node in crossings:
		_add_zebra(graph, node)


## Fills the gaps where segments meet: bends, width changes and intersections.
func _add_joint(graph, id: int) -> void:
	var arms: Array = graph.nodes[id]["arms"]
	if arms.size() < 2:
		return
	if arms.size() == 2 and arms[0]["dir"].dot(arms[1]["dir"]) < -0.9995 \
			and is_equal_approx(arms[0]["half"], arms[1]["half"]):
		return  # Straight road: the two strips already meet exactly.
	var centre: Vector2 = graph.nodes[id]["pos"]
	if not _owns(centre):
		return
	var reach := 0.0
	if arms.size() >= 3:
		reach = graph.max_half_width(id) + 2.0
	var corners := PackedVector2Array()
	for arm in arms:
		var direction: Vector2 = arm["dir"]
		var side: Vector2 = direction.orthogonal() * float(arm["half"])
		corners.append(centre + side)
		corners.append(centre - side)
		if reach > 0.0:
			var far: Vector2 = centre + direction * minf(reach, arm["length"])
			corners.append(far + side)
			corners.append(far - side)
	var hull := Geometry2D.convex_hull(corners)
	for i in range(1, hull.size() - 1):
		_add_triangle("road", hull[0], hull[i], hull[i + 1], ROAD_Y)


## Dashed lane lines and solid edge lines, stopping short of intersections.
func _add_markings(graph, way: Dictionary) -> void:
	var offsets: Array = Rules.marking_offsets(way["kind"], way["tags"], way["width"])
	var edge: float = Rules.edge_line_offset(way["kind"], way["tags"], way["width"])
	if offsets.is_empty() and edge <= 0.0:
		return
	var points: PackedVector2Array = way["points"]
	var ids: PackedInt64Array = way["ids"]
	var start := 0
	for i in range(1, ids.size()):
		if i == ids.size() - 1 or graph.degree(ids[i]) >= 3:
			var chain := points.slice(start, i + 1)
			if not offsets.is_empty():
				_mark_chain(chain, _clearance(graph, ids[start]),
					_clearance(graph, ids[i]), offsets)
			if edge > 0.0:
				_edge_chain(chain, _edge_clearance(graph, ids[start]),
					_edge_clearance(graph, ids[i]), edge)
			start = i


## Give way / stop lines across the lane that leaves a side street, where it
## meets a wider road. Equal roads get none: who goes first is not in the map.
func _add_stop_lines(graph, way: Dictionary) -> void:
	var width: float = way["width"]
	var tags: Dictionary = way["tags"]
	if width < 5.5 or str(tags.get("junction", "")) in ["roundabout", "circular"]:
		return
	var one_way := Rules.is_one_way(way["kind"], tags)
	var forward := str(tags.get("oneway", "")) != "-1"
	var points: PackedVector2Array = way["points"]
	var ids: PackedInt64Array = way["ids"]
	for i in ids.size():
		if graph.degree(ids[i]) < 3:
			continue
		var widest: float = graph.max_half_width(ids[i])
		if width * 0.5 >= widest - 0.01:
			continue
		var clear := widest + 3.0
		for step in [-1, 1]:
			var j: int = i + step
			if j < 0 or j >= points.size():
				continue
			# One-way traffic only approaches along one of the two arms.
			if one_way and (step == -1) != forward:
				continue
			var arm: Vector2 = points[j] - points[i]
			var length := arm.length()
			if length < clear + STOP_DEPTH + 1.0:
				continue
			var direction := arm / length
			var base: Vector2 = points[i] + direction * (clear + STOP_DEPTH * 0.5)
			if not _owns(base):
				continue
			# Traffic drives on the left. It comes toward the junction, so its
			# left is the opposite side to this arm's "orthogonal".
			var left := -direction.orthogonal()
			var outer := width * 0.5 - EDGE_INSET
			var from := base - left * outer if one_way else base + left * 0.15
			_add_strip("marks", from, base + left * outer, STOP_DEPTH * 0.5, MARK_Y)


## Zebra stripes across the road at a marked crossing in the middle of a street. The bars run
## along the road, one every metre, over the full width of the carriageway.
func _add_zebra(graph, node: Dictionary) -> void:
	var id: int = node["id"]
	if not graph.nodes.has(id) or graph.degree(id) != 2:
		return
	if not Signs.crossing_has_sign(node["tags"]):
		return
	var centre: Vector2 = graph.nodes[id]["pos"]
	if not _owns(centre):
		return
	var arms: Array = graph.nodes[id]["arms"]
	var along: Vector2 = arms[0]["dir"]
	var across := along.orthogonal()
	var half := minf(float(arms[0]["half"]), float(arms[1]["half"]))
	if half < 2.0:
		return
	var reach := half - EDGE_INSET
	var bar := ZEBRA_BAR * 0.5
	var step := -reach
	while step + ZEBRA_BAR <= reach + 0.001:
		var middle := centre + across * (step + bar)
		_add_strip("marks", middle - along * ZEBRA_LENGTH * 0.5,
			middle + along * ZEBRA_LENGTH * 0.5, bar, MARK_Y)
		step += ZEBRA_BAR * 2.0


## Concrete footpaths on both sides of town streets, stopping short of junctions. They are
## flat and part of the picture only (the car can drive over them).
func _add_footpaths(graph, way: Dictionary) -> void:
	var width: float = way["width"]
	if not has_footpaths(way):
		return
	var points: PackedVector2Array = way["points"]
	var ids: PackedInt64Array = way["ids"]
	var start := 0
	for i in range(1, ids.size()):
		if i == ids.size() - 1 or graph.degree(ids[i]) >= 3:
			var chain := points.slice(start, i + 1)
			var total := 0.0
			for k in range(1, chain.size()):
				total += chain[k - 1].distance_to(chain[k])
			var from := _clearance(graph, ids[start])
			var to := total - _clearance(graph, ids[i])
			if to - from > 4.0:
				var path := _sub_path(chain, from, to)
				var middle := width * 0.5 + PATH_GAP + PATH_WIDTH * 0.5
				_add_offset_line(path, -middle, PATH_WIDTH * 0.5, "path", PATH_Y)
				_add_offset_line(path, middle, PATH_WIDTH * 0.5, "path", PATH_Y)
			start = i


## True for town streets, which have footpaths (and kerbs, see street_edges.gd).
static func has_footpaths(way: Dictionary) -> bool:
	var kind: String = way["kind"]
	var tags: Dictionary = way["tags"]
	if not kind in PATH_KINDS or float(way["width"]) < 5.5:
		return false
	if str(tags.get("sidewalk", "")) in ["no", "none"] \
			or str(tags.get("junction", "")) in ["roundabout", "circular"]:
		return false
	var town := kind in ["residential", "living_street"] or str(tags.get("lit", "")) == "yes"
	var limit := int(str(tags.get("maxspeed", "")).to_int())
	if limit > 0 and limit <= 60:
		town = true
	return town and limit <= 60


func _clearance(graph, id: int) -> float:
	if graph.degree(id) < 3:
		return 0.0
	return graph.max_half_width(id) + 3.0


## Edge lines stop a little closer to junctions, just clear of the side street.
func _edge_clearance(graph, id: int) -> float:
	if graph.degree(id) < 3:
		return 0.0
	return graph.max_half_width(id) + 1.5


## One solid line along each side of a run of road.
func _edge_chain(points: PackedVector2Array, clear_start: float, clear_end: float,
		offset: float) -> void:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	if total - clear_end - clear_start < 1.0:
		return
	var path := _sub_path(points, clear_start, total - clear_end)
	_add_offset_line(path, -offset, EDGE_HALF_WIDTH)
	_add_offset_line(path, offset, EDGE_HALF_WIDTH)


## The part of a path between two distances along it.
func _sub_path(points: PackedVector2Array, from: float, to: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	var travelled := 0.0
	for i in range(1, points.size()):
		var a: Vector2 = points[i - 1]
		var b: Vector2 = points[i]
		var length := a.distance_to(b)
		if length < 0.0001:
			continue
		var low := maxf(from, travelled)
		var high := minf(to, travelled + length)
		if high - low > 0.001:
			var direction := (b - a) / length
			var p := a + direction * (low - travelled)
			var q := a + direction * (high - travelled)
			if result.is_empty() or result[result.size() - 1].distance_squared_to(p) > 0.0001:
				result.append(p)
			result.append(q)
		travelled += length
	return result


## A continuous line beside a path. Corners are mitred, so that a bend leaves
## no notch in the line.
func _add_offset_line(path: PackedVector2Array, offset: float, half: float,
		layer := "marks", height := MARK_Y) -> void:
	if path.size() < 2:
		return
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in path.size():
		var before := Vector2.ZERO
		var after := Vector2.ZERO
		if i > 0:
			before = (path[i] - path[i - 1]).normalized()
		if i < path.size() - 1:
			after = (path[i + 1] - path[i]).normalized()
		var along := before + after
		var segment := after if after != Vector2.ZERO else before
		along = along.normalized() if along.length_squared() > 0.0001 else segment
		var normal := along.orthogonal()
		var stretch := 1.0 / maxf(normal.dot(segment.orthogonal()), 0.35)
		inner.append(path[i] + normal * (offset - half) * stretch)
		outer.append(path[i] + normal * (offset + half) * stretch)
	for i in range(1, path.size()):
		if not _owns((path[i - 1] + path[i]) * 0.5):
			continue
		_add_triangle(layer, inner[i - 1], outer[i - 1], outer[i], height)
		_add_triangle(layer, inner[i - 1], outer[i], inner[i], height)


func _mark_chain(points: PackedVector2Array, clear_start: float, clear_end: float,
		offsets: Array) -> void:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	var at := clear_start
	while at + DASH <= total - clear_end:
		_add_dash(points, at, at + DASH, offsets)
		at += DASH + GAP


## Draws the part of the path between two distances along it.
func _add_dash(points: PackedVector2Array, from: float, to: float, offsets: Array) -> void:
	var travelled := 0.0
	for i in range(1, points.size()):
		var a: Vector2 = points[i - 1]
		var b: Vector2 = points[i]
		var length := a.distance_to(b)
		var low := maxf(from, travelled)
		var high := minf(to, travelled + length)
		if high - low > 0.01:
			var direction := (b - a) / length
			var side := direction.orthogonal()
			var p := a + direction * (low - travelled)
			var q := a + direction * (high - travelled)
			if _owns((p + q) * 0.5):
				for offset in offsets:
					var shift: Vector2 = side * float(offset)
					_add_strip("marks", p + shift, q + shift, MARK_HALF_WIDTH, MARK_Y)
		travelled += length


func _owns(point: Vector2) -> bool:
	return bounds.size == Vector2.ZERO or bounds.has_point(point)


func _add_strip(layer: String, a: Vector2, b: Vector2, half: float, height: float) -> void:
	if a.distance_squared_to(b) < 0.0001:
		return
	var side := (b - a).normalized().orthogonal() * half
	_add_triangle(layer, a - side, a + side, b + side, height)
	_add_triangle(layer, a - side, b + side, b - side, height)


## Adds an upward-facing triangle (clockwise seen from above, as Godot expects).
func _add_triangle(layer: String, a: Vector2, b: Vector2, c: Vector2, height: float) -> void:
	var turn := (b - a).cross(c - a)
	if absf(turn) < 0.0001:
		return
	if turn < 0.0:
		var swap := b
		b = c
		c = swap
	var centre := (a + b + c) / 3.0
	var key := Vector2i(floori(centre.x / TILE_SIZE), floori(centre.y / TILE_SIZE))
	if not tiles.has(key):
		tiles[key] = {"road": [], "marks": [], "path": []}
	var vertices: Array = tiles[key][layer]
	vertices.append(Vector3(a.x, height, a.y))
	vertices.append(Vector3(b.x, height, b.y))
	vertices.append(Vector3(c.x, height, c.y))
