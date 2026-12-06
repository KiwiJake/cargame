extends Control
## The picture on the GPS screen: the roads around the car, turned so that the way
## you are heading is up, with the street you are on and where you are in the country.
## Everything is drawn from the map already downloaded; nothing is fetched.

const Places = preload("res://src/map/places.gd")

const SIZE := Vector2(512, 320)
const TOP := 46.0
const BOTTOM := 32.0
## Where the car's arrow sits: below the middle, to show more of the road ahead.
const ANCHOR := Vector2(256, 208)
## Pixels per metre when slow and when fast.
const SCALE_SLOW := 1.5
const SCALE_FAST := 0.8
const MAX_LABELS := 7
const COMPASS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

var _roads: Array = []  # [points on screen, colour, width, name]
var _street := ""
var _footer := ""
var _north := Vector2.UP  # Which way north is on the screen.
## Per loaded map square: instance id -> [[bounding box, points, kind, name], ...]
var _known: Dictionary = {}


func _init() -> void:
	size = SIZE


## "here" and "forward" are in world metres (x, z); "chunks" are the loaded map squares,
## "geo" is [latitude, longitude] and "north" the world direction of north.
func show_position(chunks: Array, here: Vector2, forward: Vector2, speed_kmh: float,
		street: String, geo: PackedFloat64Array, north: Vector2) -> void:
	var scale_now := lerpf(SCALE_SLOW, SCALE_FAST, clampf((speed_kmh - 20.0) / 80.0, 0.0, 1.0))
	# Only roads that can land on the screen: the far corners are about 340 pixels from the arrow.
	var reach := 340.0 / scale_now
	var window := Rect2(here - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
	_roads = []
	var seen: Dictionary = {}
	for chunk in chunks:
		var id: int = chunk.get_instance_id()
		seen[id] = true
		if not _known.has(id):
			_known[id] = _read(chunk.graph.ways)
		var corner := Vector2(chunk.position.x, chunk.position.z)
		var local_window := Rect2(window.position - corner, window.size)
		for road in _known[id]:
			var box: Rect2 = road[0]
			if not local_window.intersects(box):
				continue
			var points := PackedVector2Array()
			for point in road[1]:
				points.append(to_screen(point + corner, here, forward, scale_now))
			var look := _look(str(road[2]))
			_roads.append([points, look[0], float(look[1]) * scale_now, road[3]])
	for id in _known.keys():
		if not seen.has(id):
			_known.erase(id)
	# Narrow roads first, so that main roads are drawn on top of them.
	_roads.sort_custom(func(a, b): return a[2] < b[2])
	_street = street if street != "" else "Off the road"
	_north = (to_screen(here + north * 10.0, here, forward, 1.0) - ANCHOR).normalized()
	var heading := compass_point(forward, north)
	_footer = "Heading %s    %s    %.5f, %.5f" % [heading, nearest_town(geo[0], geo[1]),
		geo[0], geo[1]]
	queue_redraw()


## Where a world point is drawn: "forward" (a unit vector) points up the screen.
static func to_screen(point: Vector2, here: Vector2, forward: Vector2,
		pixels_per_metre: float) -> Vector2:
	var away := point - here
	var right := Vector2(-forward.y, forward.x)
	return ANCHOR + Vector2(away.dot(right), -away.dot(forward)) * pixels_per_metre


## "N", "NE" and so on.
static func compass_point(forward: Vector2, north: Vector2) -> String:
	var east := Vector2(-north.y, north.x)
	var angle := atan2(forward.dot(east), forward.dot(north))
	return COMPASS[posmod(roundi(angle / (PI / 4.0)), 8)]


## For example "12 km W of Christchurch", from the towns in the Travel list.
static func nearest_town(lat: float, lon: float) -> String:
	var best := INF
	var name_best := ""
	var away := Vector2.ZERO  # East and north of that town, in km.
	for place in Places.PLACES:
		var here := Vector2((lon - float(place[2])) * 111.32 * cos(deg_to_rad(lat)),
			(lat - float(place[1])) * 111.32)
		if here.length() < best:
			best = here.length()
			name_best = str(place[0]).get_slice(",", 0)
			away = here
	if best < 3.0:
		return name_best
	var angle := atan2(away.x, away.y)
	return "%d km %s of %s" % [roundi(best), COMPASS[posmod(roundi(angle / (PI / 4.0)), 8)],
		name_best]


func _read(ways: Array) -> Array:
	var list: Array = []
	for way in ways:
		var points: PackedVector2Array = way["points"]
		if points.size() < 2:
			continue
		var box := Rect2(points[0], Vector2.ZERO)
		for point in points:
			box = box.expand(point)
		list.append([box.grow(8.0), points, way["kind"], way["name"]])
	return list


## Colour, and width in metres (drawn a little wider than life, to be readable).
static func _look(kind: String) -> Array:
	var main := kind.trim_suffix("_link")
	if main == "motorway" or main == "trunk":
		return [Color(0.98, 0.58, 0.20), 14.0]
	if main == "primary" or main == "secondary":
		return [Color(0.99, 0.82, 0.30), 13.0]
	if main == "service" or main == "track":
		return [Color(0.55, 0.58, 0.62), 5.0]
	return [Color(0.93, 0.94, 0.95), 10.0]


func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.13, 0.17, 0.21))
	for road in _roads:
		draw_polyline(road[0], Color(0.05, 0.07, 0.09), float(road[2]) + 3.0, false)
	for road in _roads:
		draw_polyline(road[0], road[1], maxf(float(road[2]), 2.0), false)
	_draw_names(font)
	# The car: an arrow pointing up.
	var arrow := PackedVector2Array([ANCHOR + Vector2(0, -17), ANCHOR + Vector2(13, 13),
		ANCHOR + Vector2(0, 6), ANCHOR + Vector2(-13, 13)])
	draw_colored_polygon(arrow, Color(0.12, 0.55, 1.0))
	arrow.append(arrow[0])
	draw_polyline(arrow, Color.WHITE, 2.5, true)
	# North marker.
	var dial := Vector2(SIZE.x - 30.0, TOP + 30.0)
	draw_circle(dial, 20.0, Color(0.0, 0.0, 0.0, 0.6))
	draw_line(dial, dial + _north * 18.0, Color(0.95, 0.25, 0.2), 3.0, true)
	draw_string(font, dial + Vector2(-6, 6), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
	draw_rect(Rect2(0, 0, SIZE.x, TOP), Color(0.04, 0.36, 0.20))
	draw_string(font, Vector2(8, 33), _street, HORIZONTAL_ALIGNMENT_CENTER, SIZE.x - 16, 30,
		Color.WHITE)
	draw_rect(Rect2(0, SIZE.y - BOTTOM, SIZE.x, BOTTOM), Color(0.03, 0.04, 0.05))
	draw_string(font, Vector2(8, SIZE.y - 10.0), _footer, HORIZONTAL_ALIGNMENT_CENTER,
		SIZE.x - 16, 16, Color(0.85, 0.9, 0.95))
	draw_string(font, Vector2(6, SIZE.y - BOTTOM - 5.0), "© OpenStreetMap contributors",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.7, 0.75, 0.8))


## Names of nearby streets, each once, near the car and not on top of each other.
func _draw_names(font: Font) -> void:
	var area := Rect2(10, TOP + 6, SIZE.x - 80, SIZE.y - TOP - BOTTOM - 28)
	var spots: Dictionary = {}  # name -> the spot nearest the middle of the screen
	var middle := ANCHOR + Vector2(0, -60)
	for road in _roads:
		var street := str(road[3])
		if street == "" or street == _street:
			continue
		var points: PackedVector2Array = road[0]
		for i in range(1, points.size()):
			var spot := Geometry2D.get_closest_point_to_segment(middle, points[i - 1], points[i])
			if area.has_point(spot) and (not spots.has(street)
					or spot.distance_to(middle) < (spots[street] as Vector2).distance_to(middle)):
				spots[street] = spot
	var names: Array = spots.keys()
	names.sort_custom(func(a, b): return (spots[a] as Vector2).distance_to(middle) \
		< (spots[b] as Vector2).distance_to(middle))
	var taken: Array[Rect2] = [Rect2(ANCHOR - Vector2(20, 22), Vector2(40, 40))]
	var drawn := 0
	for street in names:
		if drawn >= MAX_LABELS:
			break
		var text := str(street)
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var corner: Vector2 = spots[street] + Vector2(-wide * 0.5, 6)
		var box := Rect2(corner - Vector2(3, 16), Vector2(wide + 6, 21))
		var free := true
		for other in taken:
			free = free and not box.intersects(other)
		if not free:
			continue
		taken.append(box)
		draw_string_outline(font, corner, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5,
			Color(0.03, 0.05, 0.08))
		draw_string(font, corner, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		drawn += 1
