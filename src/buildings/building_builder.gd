extends RefCounted
## Turns OpenStreetMap building outlines into walls and roofs. Safe to call from
## a worker thread. Heights come from the map tags when present; otherwise they
## are estimated from the building type and size.
## Landmarks gain their detail from "Simple 3D Buildings" tags: separate parts,
## roof shapes (spires, domes), colours and materials.

## Newer houses, in the areas listed in config/house_styles.json.
const ModernHouse = preload("res://src/buildings/modern_house.gd")
const LandmarkList = preload("res://src/landmarks/landmarks.gd")
## A script that fails to load here only leaves the chosen house looking ordinary.
const PHOTO_HOUSE := "res://src/buildings/maple_house.gd"
## Other chosen buildings (key M, with Shift for the pub), by model name. This one is
## built along the map's own outline, so it takes the same arguments as ModernHouse.
const PHOTO_OUTLINE := {"slattery": "res://src/buildings/heritage_pub.gd"}
const HOUSE_TYPES := ["house", "detached", "semidetached_house", "residential",
	"bungalow", "cabin", "terrace", "farm"]
const SHED_TYPES := ["garage", "garages", "shed", "carport", "hut", "greenhouse", "roof"]
## A building tagged only "yes" is treated as a house below this ground area (m2).
const HOUSE_AREA := 300.0
const STOREY := 2.8
const WINDOW_SPACING := 3.0
const EAVE := 0.35
const ROAD_BUCKET := 50.0
## Height of the opening where a road passes through a building.
const PASSAGE_HEIGHT := 4.8
## The front door of an ordinary house, cut right through the wall so it can be walked through.
const DOOR_WIDE := 1.0
const DOOR_HIGH := 2.1
## Flat roofs sit this far below the top of the walls, leaving a parapet.
const PARAPET_DEPTH := 0.55
## Mapped outlines sometimes overlap, putting two walls in the same place, where they
## flicker through each other. The later building is pushed out by this much.
const STAND_OUT := 0.09
const SAME_PLACE := 0.06
## How often the ground is checked along each wall.
const GROUND_STEP := 4.0
const TOWER_HEIGHTS := {"tower": 20.0, "chimney": 30.0, "mast": 30.0,
	"water_tower": 20.0, "lighthouse": 15.0}
## Roofs that rise to the middle: [fraction of the width, fraction of the height].
const PROFILES := {
	"pyramidal": [[1.0, 0.0], [0.0, 1.0]],
	"dome": [[1.0, 0.0], [0.92, 0.38], [0.71, 0.71], [0.38, 0.92], [0.0, 1.0]],
	"onion": [[1.0, 0.0], [1.15, 0.25], [0.9, 0.55], [0.4, 0.8], [0.0, 1.0]],
}
const MATERIALS := {"brick": Color(0.60, 0.32, 0.24), "stone": Color(0.64, 0.61, 0.54),
	"limestone": Color(0.78, 0.74, 0.62), "sandstone": Color(0.75, 0.62, 0.45),
	"glass": Color(0.40, 0.52, 0.62), "wood": Color(0.52, 0.38, 0.24),
	"timber_framing": Color(0.52, 0.38, 0.24), "concrete": Color(0.66, 0.66, 0.64),
	"metal": Color(0.55, 0.58, 0.60), "plaster": Color(0.84, 0.81, 0.73),
	"copper": Color(0.36, 0.62, 0.52), "slate": Color(0.24, 0.27, 0.31),
	"tile": Color(0.50, 0.24, 0.17), "roof_tiles": Color(0.50, 0.24, 0.17)}

const HOUSE_WALLS := [Color(0.84, 0.82, 0.76), Color(0.82, 0.74, 0.57),
	Color(0.56, 0.63, 0.70), Color(0.62, 0.67, 0.56), Color(0.62, 0.33, 0.25),
	Color(0.70, 0.54, 0.40), Color(0.66, 0.66, 0.63), Color(0.88, 0.87, 0.84)]
const LARGE_WALLS := [Color(0.70, 0.69, 0.66), Color(0.55, 0.58, 0.62),
	Color(0.76, 0.70, 0.60), Color(0.60, 0.38, 0.30), Color(0.80, 0.80, 0.78),
	Color(0.45, 0.50, 0.55)]
const ROOFS := [Color(0.19, 0.20, 0.22), Color(0.48, 0.19, 0.14),
	Color(0.21, 0.33, 0.27), Color(0.43, 0.45, 0.47), Color(0.33, 0.23, 0.17),
	Color(0.22, 0.25, 0.30)]
const FLAT_ROOFS := [Color(0.36, 0.37, 0.38), Color(0.48, 0.47, 0.45),
	Color(0.28, 0.29, 0.31)]

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
## Wall triangles the car can crash into.
var solid := PackedVector3Array()
var count := 0
## Lettering for the chosen photo buildings: same fields as the shop labels (shop_planner.gd).
var sign_labels: Array = []
var _road_buckets: Dictionary = {}
## Streets for turning modern houses to face them: [[a, b, half width], ...].
var _streets: Array = []
## Garage driveways of modern houses: [point near the front of the section, inwards].
var driveways: Array = []
## Houses with a doorway that can be walked through (see house_interior.gd, which furnishes
## them when the player is near): {outline, box, floor, top, pick, a, along, out, from, to}.
var entrances: Array = []
## Map ids of the buildings drawn as modern houses.
var modern_ids: Dictionary = {}
## Finished buildings, so that raised parts can be stood on them.
var _stood: Dictionary = {}  # Vector2i -> [[outline, wall top], ...]
var _faces: Dictionary = {}  # Vector2i -> [[a, b, bottom, top, level], ...]


## Draws a landmark's model on this footprint. False if its script is missing.
func _build_landmark(entry: Dictionary, points: PackedVector2Array, box: Dictionary, base: float,
		high: float, pick: int, ground: Callable, near: Array) -> bool:
	var path: String = LandmarkList.SCRIPTS.get(str(entry.get("style", "")), "")
	if path == "":
		return false
	var script = load(path)
	if script == null or not script.can_instantiate():
		return false
	var model = script.new()
	model.spec = entry
	model.build(self, points, box, base, high, pick, ground, near)
	count += 1
	return true


## A landmark placed by position and heading (a monument): "centre" and the direction "along"
## the road, on the ground plane.
func add_monument(entry: Dictionary, centre: Vector2, heading_degrees: float, ground: Callable) -> void:
	var along := Vector2(sin(deg_to_rad(heading_degrees)), -cos(deg_to_rad(heading_degrees)))
	var side := along.orthogonal()
	var points := PackedVector2Array([centre - along * 3.0 - side * 8.0, centre + along * 3.0 - side * 8.0,
		centre + along * 3.0 + side * 8.0, centre - along * 3.0 + side * 8.0])
	if _signed_area(points) < 0.0:
		points.reverse()
	var box := {"area": 96.0, "centre": centre, "axis": along, "half_long": 3.0, "half_short": 8.0}
	var level: float = ground.call(centre)
	_build_landmark(entry, points, box, level, level, 0, ground, [])


## One corner of a wall the car can hit (used by modern_house.gd).
func add_solid(corner: Vector3) -> void:
	solid.append(corner)


## Call before add(): roads that pass through a building leave an opening.
## Driveways ("service") only do so when tagged as passing through.
func set_roads(ways: Array) -> void:
	for way in ways:
		var tags: Dictionary = way["tags"]
		if way["kind"] != "service":
			var line: PackedVector2Array = way["points"]
			for i in range(1, line.size()):
				_streets.append([line[i - 1], line[i], float(way.get("width", 8.0)) * 0.5])
		if way["kind"] == "service" and str(tags.get("tunnel", "")) != "building_passage" \
				and str(tags.get("covered", "")) != "yes":
			continue
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			var low := points[i - 1].min(points[i]) / ROAD_BUCKET
			var high := points[i - 1].max(points[i]) / ROAD_BUCKET
			for x in range(floori(low.x), floori(high.x) + 1):
				for y in range(floori(low.y), floori(high.y) + 1):
					var key := Vector2i(x, y)
					if not _road_buckets.has(key):
						_road_buckets[key] = []
					_road_buckets[key].append([points[i - 1], points[i],
						float(way.get("width", 8.0)) * 0.5])


## Adds one building. "outline" is its footprint on the ground plane and
## "ground" returns the ground height under a point.
func add(outline: PackedVector2Array, tags: Dictionary, id: int, ground: Callable,
		modern := false, chosen_from := Vector2.INF, model := "maple_place",
		landmark := {}) -> void:
	var points := _clean(outline)
	if points.size() < 3:
		return
	var signed_area := _signed_area(points)
	if absf(signed_area) < 4.0:
		return
	if signed_area < 0.0:
		points.reverse()
	var area := absf(signed_area)
	var kind := str(tags.get("building", tags.get("building:part", "yes")))
	var tower := str(tags.get("man_made", ""))
	var part := tags.has("building:part")
	var shed := SHED_TYPES.has(kind) or (kind == "yes" and area < 30.0 and not part)
	var house := not shed and not part \
		and (HOUSE_TYPES.has(kind) or (kind == "yes" and area < HOUSE_AREA))
	var pick := absi(hash(id))
	# A bigger house with its garage can pass the usual size for "yes".
	modern = modern and (house or (kind == "yes" and area < 450.0)) and not part \
		and area >= 70.0 and not tags.has("name") and not tags.has("shop") \
		and not tags.has("amenity") and _number(tags.get("building:levels", "")) <= 1.0

	var box := _smallest_box(points)
	var shape := str(tags.get("roof:shape", ""))
	if shape == "":
		var simple: bool = (house or shed and area > 20.0) \
			and area / maxf(box["area"], 1.0) > 0.6
		shape = ("hipped" if pick % 2 == 0 else "gabled") if simple else "flat"
	var rise := _number(tags.get("roof:height", ""))
	if rise <= 0.0:
		rise = _number(tags.get("roof:levels", "")) * STOREY
	if rise <= 0.0:
		if shape in ["dome", "onion"]:
			rise = box["half_short"]
		elif shape == "pyramidal":
			rise = box["half_short"] * 1.4
		else:
			rise = minf(box["half_short"] * 0.55, 2.6 if house or shed else 6.0)
	if shape == "flat":
		rise = 0.0

	# Where the walls start above the ground (arches, upper parts of towers).
	var start := _number(tags.get("min_height", ""))
	if start <= 0.0:
		start = _number(tags.get("building:min_level", "")) * 3.3
	var wall := wall_height(tags, kind, area, house, shed, pick, rise)
	if tower != "" and _number(tags.get("height", "")) <= 0.0:
		wall = TOWER_HEIGHTS.get(tower, wall)
	if _number(tags.get("height", "")) > 0.0:
		var total := _number(tags.get("height", ""))
		rise = minf(rise, maxf(total - start, 0.5))
		wall = maxf(total - rise, start)
	else:
		wall = maxf(wall, start + (0.0 if part else 2.0))

	var low := INF
	var high := -INF
	for point in points:
		var y: float = ground.call(point)
		low = minf(low, y)
		high = maxf(high, y)
	# The ground can dip between two corners: look along the walls as well.
	var middle := Vector2.ZERO
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		middle += a / float(points.size())
		var pieces := ceili(a.distance_to(b) / GROUND_STEP)
		for k in range(1, pieces):
			low = minf(low, ground.call(a.lerp(b, float(k) / pieces)))
	var base := high + start if start > 0.0 else low - 0.3
	var top := high + wall
	# A part that starts above the ground must rest on something, or have a road
	# passing under it. Otherwise its walls are carried down.
	if start > 0.0 and not _road_under(points):
		var support := _support_under(points, middle)
		base = minf(base, support if support > -INF else low - 0.3)
	var bucket := Vector2i(floori(middle.x / ROAD_BUCKET), floori(middle.y / ROAD_BUCKET))
	if not _stood.has(bucket):
		_stood[bucket] = []
	_stood[bucket].append([points, top])

	var palette: Array = HOUSE_WALLS if house or shed else LARGE_WALLS
	var wall_color: Color = palette[pick % palette.size()]
	wall_color = _colour(tags, "building:colour", "building:material", wall_color)
	# Alpha tells the shader to draw windows.
	wall_color.a = 0.0 if shed or tower != "" \
		or kind in ["church", "cathedral", "roof", "stadium"] else 1.0
	var near: Array = []
	if modern or chosen_from.is_finite() or not landmark.is_empty():
		for street in _streets:
			if Geometry2D.get_closest_point_to_segment(middle, street[0], street[1]) \
					.distance_to(middle) < 60.0:
				near.append(street)
	# A famous building (config/landmarks.json) gets its own model.
	if not landmark.is_empty() and not chosen_from.is_finite() and not part \
			and _build_landmark(landmark, points, box, base, high, pick, ground, near):
		modern_ids[id] = true
		return
	# The house the player chose with M, modelled from their photos.
	if chosen_from.is_finite() and PHOTO_OUTLINE.has(model):
		var pub_script = load(PHOTO_OUTLINE[model])
		if pub_script != null and pub_script.can_instantiate():
			pub_script.new().build(self, points, box, base, high, pick, ground, near)
			modern_ids[id] = true
			count += 1
			return
	elif chosen_from.is_finite():
		var photo_script = load(PHOTO_HOUSE)
		if photo_script != null and photo_script.can_instantiate():
			photo_script.new().build_photo(self, box, chosen_from, ground, near)
			modern_ids[id] = true
			count += 1
			return
	if modern:
		ModernHouse.new().build(self, points, box, base, high, pick, ground, near)
		modern_ids[id] = true
		count += 1
		return
	var level := _claim_walls(points, base, top)
	var drawn := points
	if level > 0:
		var grown_out := Geometry2D.offset_polygon(points, STAND_OUT * level,
			Geometry2D.JOIN_MITER)
		if grown_out.size() == 1 and grown_out[0].size() >= 3:
			drawn = grown_out[0]
			if _signed_area(drawn) < 0.0:
				drawn.reverse()
	var door := {}
	if house and not part and start < 0.1 and top - base > 2.6 and area >= 40.0 and area <= 500.0 \
			and drawn.size() <= 30 and not (tags.has("shop") or tags.has("amenity")
			or tags.has("office") or tags.has("tourism")):
		door = _plan_door(drawn)
	if top - base > 0.05:
		for i in drawn.size():
			var span: Array = []
			if not door.is_empty() and door["index"] == i:
				span = [door["from"], door["to"]]
			var next := drawn[(i + 1) % drawn.size()]
			var cut := _add_wall(drawn[i], next, base, high, top, wall_color, start < 4.0, span)
			if cut and not span.is_empty():
				var along := (next - drawn[i]).normalized()
				var out := Vector2(along.y, -along.x)
				_door_frame(drawn[i], along, out, door["from"], door["to"], high)
				add_entrance(drawn, box, high, top, pick, drawn[i], along, out,
					door["from"], door["to"])
	# Roofs at the very same height would flicker too.
	points = drawn
	top += 0.04 * level

	@warning_ignore("integer_division")
	var roof_pick := pick / 11
	var palette_roof: Array = ROOFS if rise > 0.0 else FLAT_ROOFS
	var roof_color: Color = palette_roof[roof_pick % palette_roof.size()]
	roof_color = _colour(tags, "roof:colour", "roof:material", roof_color)
	if PROFILES.has(shape):
		_add_profile_roof(points, box["centre"], top, rise, PROFILES[shape], roof_color)
	elif shape == "skillion":
		_add_skillion_roof(points, box, top, rise, roof_color, wall_color)
	elif rise > 0.0:
		_add_pitched_roof(points, box, top, rise, shape == "hipped", roof_color, wall_color)
		if house and pick % 5 < 2:
			_add_chimney(box, top, rise, pick)
	else:
		var walled := not part and not shed and top - base > 4.0
		_add_flat_roof(points, top - (PARAPET_DEPTH if walled else 0.0), roof_color)
		if walled and area > 150.0:
			_add_roof_plant(points, box, top - PARAPET_DEPTH, area, pick)
	count += 1


## The longest wall that faces a street, and a place on it for the front door:
## {"index", "from", "to"} (metres along that wall), or {} if there is no good place.
func _plan_door(points: PackedVector2Array) -> Dictionary:
	var middle := Vector2.ZERO
	for point in points:
		middle += point / float(points.size())
	var nearest := 60.0
	var toward := Vector2.ZERO
	for street in _streets:
		var spot := Geometry2D.get_closest_point_to_segment(middle, street[0], street[1])
		if spot.distance_to(middle) < nearest:
			nearest = spot.distance_to(middle)
			toward = spot - middle
	if toward == Vector2.ZERO:
		return {}
	toward = toward.normalized()
	var best := {}
	var best_length := 3.4
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var length := a.distance_to(b)
		if length <= best_length:
			continue
		var along := (b - a) / length
		if Vector2(along.y, -along.x).dot(toward) < 0.5 or not _passages(a, b).is_empty():
			continue
		best_length = length
		# Not always in the middle, so that rows of houses do not all look the same.
		var centre := length * (0.5 if (hash(i) + points.size()) % 2 == 0 or length < 6.0 else 0.35)
		best = {"index": i, "from": centre - DOOR_WIDE * 0.5, "to": centre + DOOR_WIDE * 0.5}
	return best


## Remembers a door that can be walked through.
func add_entrance(outline: PackedVector2Array, box: Dictionary, floor_y: float, top: float,
		pick: int, a: Vector2, along: Vector2, out: Vector2, from: float, to: float) -> void:
	entrances.append({"outline": outline, "box": box, "floor": floor_y, "top": top,
		"pick": pick, "a": a, "along": along, "out": out, "from": from, "to": to})


## White frame strips round a doorway cut in a wall.
func _door_frame(a: Vector2, along: Vector2, out: Vector2, from: float, to: float,
		floor_y: float) -> void:
	var normal := Vector3(out.x, 0.0, out.y)
	var color := Color(0.92, 0.92, 0.90, 0.15)
	for part in [[from - 0.09, from, 0.0, DOOR_HIGH + 0.09], [to, to + 0.09, 0.0, DOOR_HIGH + 0.09],
			[from - 0.09, to + 0.09, DOOR_HIGH, DOOR_HIGH + 0.09]]:
		var corners := []
		for corner in [[part[0], part[2]], [part[1], part[2]], [part[1], part[3]], [part[0], part[3]]]:
			var flat := a + along * float(corner[0]) + out * 0.02
			corners.append(Vector3(flat.x, floor_y + float(corner[1]), flat.y))
		for index in [0, 1, 2, 0, 2, 3]:
			_vertex(corners[index], normal, color, Vector2.ZERO, Vector2.ZERO)


## How far out this building must stand so that none of its walls lies in the same
## place as an earlier one: 0 when it overlaps nothing. Its walls are then remembered.
func _claim_walls(points: PackedVector2Array, bottom: float, top: float) -> int:
	var level := 0
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var length := a.distance_to(b)
		if length < 0.3:
			continue
		var along := (b - a) / length
		var key := _face_key(along, a)
		var near: Array = []
		for x in range(-1, 2):
			for y in range(-1, 2):
				near.append_array(_faces.get(key + Vector2i(x, y), []))
		for other in near:
			var c: Vector2 = other[0]
			var d: Vector2 = other[1]
			if along.dot((d - c).normalized()) < 0.999 or minf(top, other[3]) - maxf(bottom, other[2]) < 0.3:
				continue
			if absf(along.cross(c - a)) > SAME_PLACE:
				continue
			var from := along.dot(c - a)
			var to := along.dot(d - a)
			if minf(to, length) - maxf(from, 0.0) > 0.3:
				level = maxi(level, mini(int(other[4]) + 1, 5))
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		if a.distance_to(b) < 0.3:
			continue
		var key := _face_key((b - a).normalized(), a)
		if not _faces.has(key):
			_faces[key] = []
		_faces[key].append([a, b, bottom, top, level])
	return level


## Walls on the same line share a key: their direction, and how far the line passes
## from the cell's corner (in steps wide enough to forgive rounding).
func _face_key(along: Vector2, point: Vector2) -> Vector2i:
	return Vector2i(roundi(along.angle() * 20.0), roundi(along.cross(point) / 25.0))


## A brick chimney near one end of the ridge, with a pot on top.
func _add_chimney(box: Dictionary, top: float, rise: float, pick: int) -> void:
	var axis: Vector2 = box["axis"]
	var along: float = maxf(float(box["half_long"]) - float(box["half_short"]), 0.6)
	var at: Vector2 = box["centre"] + axis * along * (0.6 if pick % 2 == 0 else -0.6)
	_add_block(at, axis, Vector2(0.6, 0.45), top + rise * 0.4, top + rise + 0.35,
		Color(0.52, 0.27, 0.20, 0.0))
	_add_block(at, axis, Vector2(0.26, 0.26), top + rise + 0.35, top + rise + 0.5,
		Color(0.30, 0.20, 0.17, 0.0))


## Lift rooms, vents and air conditioning boxes on a large flat roof.
func _add_roof_plant(points: PackedVector2Array, box: Dictionary, floor_y: float,
		area: float, pick: int) -> void:
	var axis: Vector2 = box["axis"]
	var random := RandomNumberGenerator.new()
	random.seed = pick
	var wanted := clampi(int(area / 140.0), 1, 6)
	var placed := 0
	for attempt in 30:
		if placed >= wanted:
			break
		var at: Vector2 = box["centre"] \
			+ axis * float(box["half_long"]) * random.randf_range(-0.75, 0.75) \
			+ axis.orthogonal() * float(box["half_short"]) * random.randf_range(-0.65, 0.65)
		var size := Vector2(random.randf_range(1.0, 2.6), random.randf_range(0.8, 1.8))
		var fits := true
		for corner in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
			var spot: Vector2 = at + axis * (corner.x * (size.x * 0.5 + 0.5)) \
				+ axis.orthogonal() * (corner.y * (size.y * 0.5 + 0.5))
			fits = fits and Geometry2D.is_point_in_polygon(spot, points)
		if not fits:
			continue
		var tone := random.randf_range(0.42, 0.68)
		_add_block(at, axis, size, floor_y, floor_y + random.randf_range(0.8, 1.5),
			Color(tone, tone, tone * 1.02, 0.0))
		placed += 1


## A plain box standing on a roof. It has no collision.
func _add_block(at: Vector2, axis: Vector2, size: Vector2, bottom: float, top: float,
		color: Color) -> void:
	var along := axis * size.x * 0.5
	var across := axis.orthogonal() * size.y * 0.5
	var ring := PackedVector2Array([at - along - across, at + along - across,
		at + along + across, at - along + across])
	if _signed_area(ring) < 0.0:
		ring.reverse()
	for i in 4:
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		var side := (b - a).normalized()
		var normal := Vector3(side.y, 0.0, -side.x)
		var corners := [Vector3(a.x, bottom, a.y), Vector3(b.x, bottom, b.y),
			Vector3(b.x, top, b.y), Vector3(a.x, top, a.y)]
		for index in [0, 1, 2, 0, 2, 3]:
			_vertex(corners[index], normal, color, Vector2.ZERO, Vector2.ZERO)
	for index in [0, 1, 2, 0, 2, 3]:
		_vertex(Vector3(ring[index].x, top, ring[index].y), Vector3.UP, color,
			Vector2.ZERO, Vector2.ZERO)


## The highest finished wall top under this outline, or -INF if there is none.
func _support_under(points: PackedVector2Array, middle: Vector2) -> float:
	var best := -INF
	var bucket := Vector2i(floori(middle.x / ROAD_BUCKET), floori(middle.y / ROAD_BUCKET))
	for x in range(-1, 2):
		for y in range(-1, 2):
			for other in _stood.get(bucket + Vector2i(x, y), []):
				if Geometry2D.is_point_in_polygon(middle, other[0]) \
						or Geometry2D.is_point_in_polygon(points[0].lerp(middle, 0.1), other[0]):
					best = maxf(best, other[1])
	return best


## True if a road runs under any wall of this outline.
func _road_under(points: PackedVector2Array) -> bool:
	for i in points.size():
		if not _passages(points[i], points[(i + 1) % points.size()]).is_empty():
			return true
	return false


## A colour from the map tags ("#aa8866" or a name), else from the material.
static func _colour(tags: Dictionary, colour_tag: String, material_tag: String,
		otherwise: Color) -> Color:
	var text := str(tags.get(colour_tag, ""))
	if text != "":
		return Color.from_string(text.replace(" ", "").replace("_", ""), otherwise)
	return MATERIALS.get(str(tags.get(material_tag, "")), otherwise)


## Height of the walls in metres.
static func wall_height(tags: Dictionary, kind: String, area: float, house: bool,
		shed: bool, pick: int, rise: float) -> float:
	var total := _number(tags.get("height", ""))
	if total > 0.0:
		return clampf(total - rise, 2.0, 200.0)
	var levels := _number(tags.get("building:levels", ""))
	if levels > 0.0:
		return clampf(levels * (STOREY if house else 3.3), 2.3, 200.0)
	if shed:
		return 2.3
	if house:
		return STOREY
	if kind in ["church", "cathedral", "stadium"]:
		return 10.0
	if kind == "apartments":
		return 3.0 * STOREY
	if kind in ["industrial", "warehouse", "supermarket"]:
		return 6.0
	if area < HOUSE_AREA:
		return STOREY * 2.0
	return STOREY * (2.0 + float(pick % 3))


static func _number(value) -> float:
	var text := str(value).strip_edges().trim_suffix("m").strip_edges()
	return text.to_float() if text.is_valid_float() else 0.0


## Drops repeated points, including the closing one.
static func _clean(outline: PackedVector2Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in outline:
		if points.is_empty() or points[points.size() - 1].distance_squared_to(point) > 0.01:
			points.append(point)
	if points.size() > 1 and points[0].distance_squared_to(points[points.size() - 1]) <= 0.01:
		points.remove_at(points.size() - 1)
	return points


static func _signed_area(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in points.size():
		var a := points[i] - points[0]
		var b := points[(i + 1) % points.size()] - points[0]
		total += a.cross(b)
	return total * 0.5


## The smallest rectangle around the outline, lined up with one of its edges.
static func _smallest_box(points: PackedVector2Array) -> Dictionary:
	var best: Dictionary = {}
	for i in points.size():
		var along := (points[(i + 1) % points.size()] - points[i]).normalized()
		var across := along.orthogonal()
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for point in points:
			var local := Vector2(point.dot(along), point.dot(across))
			low = low.min(local)
			high = high.max(local)
		var size := high - low
		if best.is_empty() or size.x * size.y < best["area"]:
			var middle := (low + high) * 0.5
			var longer := size.x >= size.y
			best = {"area": size.x * size.y,
				"centre": along * middle.x + across * middle.y,
				"axis": along if longer else across,
				"half_long": maxf(size.x, size.y) * 0.5,
				"half_short": minf(size.x, size.y) * 0.5}
	return best


## Stretches of the wall from a to b that a road passes through, as [from, to] in
## metres along it, in order and not overlapping.
func _passages(a: Vector2, b: Vector2) -> Array:
	var found: Array = []
	var length := a.distance_to(b)
	if length < 0.01:
		return found
	var along := (b - a) / length
	var low := a.min(b) / ROAD_BUCKET
	var high := a.max(b) / ROAD_BUCKET
	for x in range(floori(low.x), floori(high.x) + 1):
		for y in range(floori(low.y), floori(high.y) + 1):
			for road in _road_buckets.get(Vector2i(x, y), []):
				var hit = Geometry2D.segment_intersects_segment(a, b, road[0], road[1])
				if hit == null:
					continue
				var slant := absf(along.cross(((road[1] as Vector2) - road[0]).normalized()))
				var reach: float = (float(road[2]) + 0.6) / clampf(slant, 0.35, 1.0)
				var at := a.distance_to(hit)
				found.append([maxf(at - reach, 0.0), minf(at + reach, length)])
	found.sort_custom(func(first: Array, second: Array) -> bool: return first[0] < second[0])
	var merged: Array = []
	for span in found:
		if not merged.is_empty() and span[0] <= merged[-1][1]:
			merged[-1][1] = maxf(merged[-1][1], span[1])
		else:
			merged.append(span)
	return merged


## "door" is [from, to] in metres along the wall for a doorway to leave open. Returns true
## if that doorway was cut (it is not where a road passes through).
func _add_wall(a: Vector2, b: Vector2, base: float, floor_y: float, top: float,
		color: Color, can_hit: bool, door: Array = []) -> bool:
	var length := a.distance_to(b)
	if length < 0.01:
		return false
	var along := (b - a) / length
	var normal := Vector3(along.y, 0.0, -along.x)
	# Whole windows only, centred along the wall.
	var usable := floorf(length / WINDOW_SPACING) * WINDOW_SPACING
	var margin := (length - usable) * 0.5
	var size := Vector2(usable, top - floor_y)
	var panels: Array = []  # [from, to, bottom]
	var done := 0.0
	var spans: Array = []  # [from, to, height of the opening]
	for span in (_passages(a, b) if can_hit else []):
		spans.append([span[0], span[1], PASSAGE_HEIGHT])
	var door_cut := false
	if can_hit and door.size() == 2:
		door_cut = true
		for span in spans:
			if float(door[0]) < float(span[1]) + 0.3 and float(door[1]) > float(span[0]) - 0.3:
				door_cut = false
		if door_cut:
			spans.append([door[0], door[1], DOOR_HIGH])
			spans.sort_custom(func(first: Array, second: Array) -> bool: return first[0] < second[0])
	for span in spans:
		if span[0] - done > 0.05:
			panels.append([done, span[0], base])
		# The wall carries on over the opening, if the building is tall enough.
		var over: float = floor_y + float(span[2])
		if top - over > 0.3:
			panels.append([span[0], span[1], maxf(over, base)])
		done = span[1]
	if length - done > 0.05:
		panels.append([done, length, base])
	for panel in panels:
		var from: float = panel[0]
		var to: float = panel[1]
		var bottom: float = panel[2]
		var p := a + along * from
		var q := a + along * to
		var corners := [Vector3(p.x, bottom, p.y), Vector3(q.x, bottom, q.y),
			Vector3(q.x, top, q.y), Vector3(p.x, top, p.y)]
		var coords := [Vector2(from - margin, bottom - floor_y), Vector2(to - margin, bottom - floor_y),
			Vector2(to - margin, top - floor_y), Vector2(from - margin, top - floor_y)]
		for index in [0, 1, 2, 0, 2, 3]:
			_vertex(corners[index], normal, color, coords[index], size)
			if can_hit:
				solid.append(corners[index])
	return door_cut


## A hip or gable roof: each edge of the eaves rises to a central ridge.
func _add_pitched_roof(points: PackedVector2Array, box: Dictionary, top: float, rise: float,
		hip: bool, color: Color, wall_color: Color) -> void:
	var eaves := points
	var grown := Geometry2D.offset_polygon(points, EAVE, Geometry2D.JOIN_MITER)
	if grown.size() == 1 and grown[0].size() >= 3:
		eaves = grown[0]
	var reach: float = box["half_long"] - (box["half_short"] if hip else -EAVE)
	var ridge: Vector2 = box["axis"] * maxf(reach, 0.0)
	var from: Vector2 = box["centre"] - ridge
	var to: Vector2 = box["centre"] + ridge
	for i in eaves.size():
		var a := eaves[i]
		var b := eaves[(i + 1) % eaves.size()]
		var ridge_a := from
		var ridge_b := from
		if from.distance_squared_to(to) > 0.01:
			ridge_a = Geometry2D.get_closest_point_to_segment(a, from, to)
			ridge_b = Geometry2D.get_closest_point_to_segment(b, from, to)
		var low_a := Vector3(a.x, top, a.y)
		var low_b := Vector3(b.x, top, b.y)
		var high_a := Vector3(ridge_a.x, top + rise, ridge_a.y)
		var high_b := Vector3(ridge_b.x, top + rise, ridge_b.y)
		_roof_triangle(low_a, low_b, high_b, color, wall_color)
		_roof_triangle(low_a, high_b, high_a, color, wall_color)


func _add_flat_roof(points: PackedVector2Array, top: float, color: Color) -> void:
	for index in Geometry2D.triangulate_polygon(points):
		_vertex(Vector3(points[index].x, top, points[index].y), Vector3.UP,
			Color(color, 0.0), Vector2.ZERO, Vector2.ZERO)


## Spires, pyramids and domes: the outline shrinks towards the centre as it rises.
func _add_profile_roof(points: PackedVector2Array, centre: Vector2, top: float, rise: float,
		profile: Array, color: Color) -> void:
	for level in range(1, profile.size()):
		var below: Array = profile[level - 1]
		var above: Array = profile[level]
		for i in points.size():
			var a := points[i] - centre
			var b := points[(i + 1) % points.size()] - centre
			var corners: Array = []
			for item in [[a, below], [b, below], [b, above], [a, above]]:
				var at: Vector2 = centre + item[0] * item[1][0]
				corners.append(Vector3(at.x, top + rise * item[1][1], at.y))
			_roof_triangle(corners[0], corners[1], corners[2], color, color)
			_roof_triangle(corners[0], corners[2], corners[3], color, color)


## A single sloping roof, falling across the short side.
func _add_skillion_roof(points: PackedVector2Array, box: Dictionary, top: float, rise: float,
		color: Color, wall_color: Color) -> void:
	var across: Vector2 = box["axis"].orthogonal()
	var heights := PackedFloat32Array()
	for point in points:
		var t: float = (point - box["centre"]).dot(across) / maxf(box["half_short"] * 2.0, 0.1)
		heights.append(top + rise * clampf(t + 0.5, 0.0, 1.0))
	for i in points.size():
		var j := (i + 1) % points.size()
		var a := Vector3(points[i].x, heights[i], points[i].y)
		var b := Vector3(points[j].x, heights[j], points[j].y)
		var low_a := Vector3(a.x, top, a.z)
		var low_b := Vector3(b.x, top, b.z)
		_roof_triangle(low_a, low_b, b, color, wall_color)
		_roof_triangle(low_a, b, a, color, wall_color)
	for index in Geometry2D.triangulate_polygon(points):
		_vertex(Vector3(points[index].x, heights[index], points[index].y), Vector3.UP,
			Color(color, 0.0), Vector2.ZERO, Vector2.ZERO)


## Upright triangles (the ends of a gable roof) are painted like the walls.
func _roof_triangle(a: Vector3, b: Vector3, c: Vector3, color: Color,
		wall_color: Color) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0001:
		return
	normal = normal.normalized()
	if normal.y < 0.0:
		normal = -normal
	var paint := Color(color, 0.0)
	if normal.y < 0.15:
		paint = Color(wall_color, 0.0)
	for corner in [a, b, c]:
		_vertex(corner, normal, paint, Vector2.ZERO, Vector2.ZERO)


func _vertex(at: Vector3, normal: Vector3, color: Color, uv: Vector2, uv2: Vector2) -> void:
	vertices.append(at)
	normals.append(normal)
	colors.append(color)
	uvs.append(uv)
	uv2s.append(uv2)


## Arrays for ArrayMesh.add_surface_from_arrays, or [] if there are no buildings.
func mesh_arrays() -> Array:
	if vertices.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	return arrays
