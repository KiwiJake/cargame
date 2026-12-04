extends RefCounted
## What was left in the streets when everyone disappeared: parked cars, cafe tables and
## umbrellas, and bus stops. Runs on a worker thread, so nothing here may touch the scene
## tree. Positions are Vector2(x, z), or Vector3 with y up, in metres from the cell's corner.
##
## Real, from OpenStreetMap: where the bus stops, car parks and food places are, and
## whether a place says it has (or has not) outdoor seating.
## Invented, the same every time: which cars there are, the furniture itself, trolleys and
## litter, seating at places that do not say, and shelters at stops that do not say.

const BUCKET := 40.0
const ROAD_REACH := 40.0
const SEATING_PLACES := ["cafe", "restaurant", "bar", "pub", "ice_cream"]
## Repeated names make a kind more common.
const MIX := ["car_hatch", "car_hatch", "car_hatch", "car_hatch", "car_suv", "car_suv",
	"car_suv", "car_suv", "car_sedan", "car_sedan", "car_wagon", "car_ute", "car_ute", "car_van"]
const PAINTS := [Color(0.90, 0.91, 0.92), Color(0.90, 0.91, 0.92), Color(0.62, 0.64, 0.66),
	Color(0.62, 0.64, 0.66), Color(0.36, 0.38, 0.41), Color(0.07, 0.07, 0.08),
	Color(0.10, 0.22, 0.45), Color(0.66, 0.07, 0.07), Color(0.18, 0.33, 0.24),
	Color(0.80, 0.62, 0.12)]
const CANVAS := [Color(0.72, 0.17, 0.13), Color(0.12, 0.30, 0.22), Color(0.12, 0.18, 0.34),
	Color(0.88, 0.84, 0.72), Color(0.14, 0.14, 0.15), Color(0.85, 0.46, 0.12)]

## For an open driver's door on each kind of car: half its width, how much taller than
## the door model it is, and where the hinge is along it.
const DOORS := {"car_hatch": Vector3(0.88, 0.97, 0.80), "car_sedan": Vector3(0.90, 0.98, 1.03),
	"car_suv": Vector3(0.94, 1.11, 0.90), "car_wagon": Vector3(0.90, 0.98, 1.02),
	"car_ute": Vector3(0.94, 1.12, 1.34), "car_van": Vector3(0.95, 1.18, 1.82)}

## Cars: [model, Transform3D, colour].
var cars: Array = []
## Furniture and bus stop pieces: [model, Transform3D, colour].
var items: Array = []
## Collision boxes for furniture and shelters: [Transform3D of the middle, size].
var blocks: Array = []
## Car park surfaces and bay lines, as triangles still to be laid on the ground.
var pads := PackedVector3Array()
var lines := PackedVector3Array()
## Bus stop names, in the form the chunk's lettering uses.
var labels: Array = []
## Where bus stops stand, so that fences and parked cars leave room.
var stop_spots: Array = []

var _roads: Dictionary = {}  # Vector2i -> [[a, b, half width, way], ...]
var _buildings: Dictionary = {}  # Vector2i -> [outline, ...]
var _taken: Dictionary = {}  # Vector2i -> [middle of a parked car, ...]
var _markets: Array = []  # Where supermarkets are.
var _ways: Array = []
var _terrain
var _inside := Rect2()


func is_empty() -> bool:
	return cars.is_empty() and items.is_empty() and pads.is_empty()


## "ways" are the road graph's ways, "outlines" the buildings as [outline, middle, feature].
func setup(ways: Array, outlines: Array, terrain, inside: Rect2) -> void:
	_ways = ways
	_terrain = terrain
	_inside = inside
	for number in ways.size():
		var points: PackedVector2Array = ways[number]["points"]
		var half: float = float(ways[number]["width"]) * 0.5
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			_file(_roads, a.min(b), a.max(b), half + ROAD_REACH, [a, b, half, number])
	for item in outlines:
		var outline: PackedVector2Array = item[0]
		if outline.size() < 3:
			continue
		var low := outline[0]
		var high := outline[0]
		for point in outline:
			low = low.min(point)
			high = high.max(point)
		_file(_buildings, low, high, 7.0, outline)


# ---- Bus stops ----

func plan_stops(data, local) -> void:
	for stop in data.stops:
		var world: Vector3 = local.to_world(float(stop["lat"]), float(stop["lon"]))
		var point := Vector2(world.x, world.z)
		if point.x < -50.0 or point.y < -50.0 or point.x > _inside.size.x + 50.0 \
				or point.y > _inside.size.y + 50.0:
			continue
		var road := _nearest_road(point, 20.0, true)
		if road.is_empty():
			continue
		var closest: Vector2 = road["point"]
		var along: Vector2 = road["along"]
		var half: float = road["half"]
		# The kerb the stop is mapped on. New Zealand drives on the left.
		var left := Vector2(along.y, -along.x)
		var gap := (point - closest).dot(left)
		var side := -1.0 if gap < -0.3 else 1.0
		var out := left * side
		var pole := closest + out * clampf(absf(gap), half + 0.5, half + 1.5)
		var shelter := closest + out * (half + 2.7) + along * side * 2.6
		var tags: Dictionary = stop["tags"]
		var pick := absi(hash(int(stop["id"])))
		var has_shelter := str(tags.get("shelter", "")) == "yes" \
			or (str(tags.get("shelter", "")) != "no" and pick % 2 == 0)
		var open_to := -out
		var turned := Basis(Vector3.UP, atan2(open_to.x, open_to.y))
		has_shelter = has_shelter and _clear_box(shelter, out, 1.5, 3.4) \
			and not _near_road(shelter, 1.5)
		stop_spots.append(pole)
		if has_shelter:
			stop_spots.append(shelter)
		if not _inside.has_point(pole):
			continue
		var heading := Basis(Vector3.UP, atan2(along.x, along.y))
		var ground: float = _terrain.height(pole)
		var foot := Vector3(pole.x, ground, pole.y)
		items.append(["bus_pole", Transform3D(heading, foot), Color.WHITE])
		blocks.append([Transform3D(heading, foot + Vector3(0.0, 1.35, 0.0)), Vector3(0.1, 2.7, 0.1)])
		var text := str(tags.get("name", "")).strip_edges()
		if text != "":
			labels.append({"pos": foot + Vector3(0.0, 2.17, 0.0), "yaw": atan2(along.x, along.y),
				"text": text.substr(0, 26), "front": 0.035, "pixel": 0.0008, "both": true,
				"near": 40.0})
		if has_shelter:
			var base := Vector3(shelter.x, _terrain.height(shelter), shelter.y)
			items.append(["bus_shelter", Transform3D(turned, base), Color.WHITE])
			blocks.append([Transform3D(turned, base + turned * Vector3(0.0, 1.2, -0.63)),
				Vector3(3.2, 2.4, 0.08)])
			for x in [-1.55, 1.55]:
				blocks.append([Transform3D(turned, base + turned * Vector3(x, 1.2, -0.2)),
					Vector3(0.08, 2.4, 0.85)])


# ---- Cafe seating ----

func plan_seating(data, local) -> void:
	var done: Array = []
	for place in data.shops:
		var amenity := str(place.get("amenity", ""))
		var says := str(place.get("seating", ""))
		if says == "no" or not (SEATING_PLACES.has(amenity) or says == "yes"):
			continue
		var world: Vector3 = local.to_world(float(place["lat"]), float(place["lon"]))
		var point := Vector2(world.x, world.z)
		if not _inside.has_point(point):
			continue
		var pick := absi(hash(int(place["id"])))
		# Places that do not say: about two in three have tables outside.
		if says != "yes" and pick % 3 == 0:
			continue
		var again := false
		for other in done:
			again = again or point.distance_to(other) < 7.0
		if again:
			continue
		done.append(point)
		_seat(point, pick)


## Tables along the wall of the place's building that faces the nearest road.
func _seat(point: Vector2, pick: int) -> void:
	var road := _nearest_road(point, ROAD_REACH, false)
	if road.is_empty():
		return
	var street: Vector2 = road["point"]
	var best_score := INF
	var wall_start := Vector2.ZERO
	var wall_along := Vector2.RIGHT
	var wall_out := Vector2.DOWN
	var wall_length := 0.0
	for outline in _buildings.get(_key(point), []):
		if not Geometry2D.is_point_in_polygon(point, outline) and _edge_gap(point, outline) > 6.0:
			continue
		for i in outline.size():
			var a: Vector2 = outline[i]
			var b: Vector2 = outline[(i + 1) % outline.size()]
			var length := a.distance_to(b)
			if length < 3.0:
				continue
			var along := (b - a) / length
			var out := Vector2(along.y, -along.x)
			if Geometry2D.is_point_in_polygon((a + b) * 0.5 + out * 0.3, outline):
				out = -out
			var middle := (a + b) * 0.5
			if out.dot(street - middle) <= 0.0:
				continue
			var score := point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) \
				+ middle.distance_to(street) * 0.5
			if score < best_score:
				best_score = score
				wall_start = a
				wall_along = along
				wall_out = out
				wall_length = length
	if wall_length <= 0.0:
		return
	var tables := mini(1 + pick % 3, floori((wall_length - 0.8) / 2.2) + 1)
	var centre := clampf((point - wall_start).dot(wall_along), wall_length * 0.25, wall_length * 0.75)
	@warning_ignore("integer_division")
	var canvas: Color = CANVAS[(pick / 7) % CANVAS.size()]
	@warning_ignore("integer_division")
	var shaded := (pick / 13) % 5 != 0
	for number in tables:
		var along_wall := centre + (number - (tables - 1) * 0.5) * 2.2
		if along_wall < 0.8 or along_wall > wall_length - 0.8:
			continue
		for out_by in [1.25, 0.8]:
			var spot: Vector2 = wall_start + wall_along * along_wall + wall_out * out_by
			if _inside_building(spot) or _near_road(spot, 0.7):
				continue
			_table(spot, absi(hash([pick, number])), canvas, shaded)
			break


func _table(spot: Vector2, pick: int, canvas: Color, shaded: bool) -> void:
	var ground: float = _terrain.height(spot) + 0.08
	var foot := Vector3(spot.x, ground, spot.y)
	var turn := (pick % 628) * 0.01
	items.append(["cafe_table", Transform3D(Basis(Vector3.UP, turn), foot), Color.WHITE])
	blocks.append([Transform3D(Basis.IDENTITY, foot + Vector3(0.0, 0.38, 0.0)),
		Vector3(0.7, 0.76, 0.7)])
	if shaded:
		items.append(["umbrella", Transform3D(Basis(Vector3.UP, turn), foot), canvas])
	var seats := 2 + pick % 3
	for k in seats:
		var seat_pick := absi(hash([pick, k]))
		# Chairs left as they were: pushed back and turned, and now and then knocked over.
		var angle := turn + TAU * k / seats + (seat_pick % 70 - 35) * 0.01
		var reach := 0.55 + (seat_pick % 23) * 0.01
		var seat := foot + Vector3(sin(angle), 0.0, cos(angle)) * reach
		if _inside_building(Vector2(seat.x, seat.z)):
			continue
		var facing := Basis(Vector3.UP, angle + PI + (seat_pick % 90 - 45) * 0.01)
		if seat_pick % 11 == 0:
			facing = facing * Basis(Vector3.RIGHT, -PI * 0.5)
			seat.y += 0.23
		items.append(["cafe_chair", Transform3D(facing, seat), Color.WHITE])


# ---- Trolleys and litter ----

## Call before plan_car_parks(), which leaves trolleys near supermarkets.
func plan_litter(data, local) -> void:
	_markets = []
	for place in data.shops:
		var world: Vector3 = local.to_world(float(place["lat"]), float(place["lon"]))
		var point := Vector2(world.x, world.z)
		var market := str(place.get("shop", "")) == "supermarket"
		if market:
			_markets.append(point)
		if not _inside.has_point(point):
			continue
		var pick := absi(hash(int(place["id"])))
		var road := _nearest_road(point, ROAD_REACH, true)
		if road.is_empty():
			continue
		var closest: Vector2 = road["point"]
		var along: Vector2 = road["along"]
		var half: float = road["half"]
		var out := (point - closest).normalized()
		if out == Vector2.ZERO:
			continue
		# Along the footpath outside the place.
		var drops := 1 if pick % 3 == 0 else 0
		var trolleys := 3 + pick % 3 if market else 0
		for k in drops + trolleys:
			var chance := absi(hash([pick, k]))
			var spot := closest + out * (half + 0.5 + (chance % 12) * 0.1) \
				+ along * ((chance % 90) * 0.1 - 4.5)
			if _inside_building(spot) or _near_road(spot, 0.3):
				continue
			_drop("trolley" if k >= drops else "litter", spot, chance, 0.08)


func _drop(model: String, spot: Vector2, pick: int, lift: float) -> void:
	var foot := Vector3(spot.x, _terrain.height(spot) + lift, spot.y)
	var basis := Basis(Vector3.UP, (pick % 628) * 0.01)
	# About one trolley in six lies on its side.
	if model == "trolley" and pick % 6 == 0:
		basis = basis * Basis(Vector3.BACK, PI * 0.5)
		foot.y += 0.29
	items.append([model, Transform3D(basis, foot), Color.WHITE])


# ---- Parked cars ----
# No car is ever put on a road: only in driveways and car parks.


## "driveways" are [point on the fence line, direction away from the road].
func plan_driveways(driveways: Array) -> void:
	for drive in driveways:
		var gate: Vector2 = drive[0]
		var inward: Vector2 = drive[1]
		var pick := absi(hash(Vector2i(roundi(gate.x), roundi(gate.y))))
		if pick % 100 >= 45:
			continue
		var spot := gate + inward * 3.1
		if not _inside.has_point(spot) or not _clear_box(spot, inward, 2.1, 5.3) \
				or _box_on_road(spot, inward, 2.1, 5.3):
			continue
		@warning_ignore("integer_division")
		var heading := inward if (pick / 100) % 3 != 0 else -inward
		var before := cars.size()
		_park(spot, heading, pick, 4.8, 0.0)
		# Now and then somebody had only just got out.
		@warning_ignore("integer_division")
		var chance := (pick / 17) % 100
		if cars.size() > before and chance < 18:
			_open_door()


func plan_car_parks(parking: Array, local) -> void:
	for lot in parking:
		var coords: PackedFloat64Array = lot["coords"]
		var outline := PackedVector2Array()
		for i in range(0, coords.size() - 1, 2):
			var world: Vector3 = local.to_world(coords[i], coords[i + 1])
			outline.append(Vector2(world.x, world.z))
		if outline.size() > 1 and outline[0].distance_to(outline[outline.size() - 1]) < 0.05:
			outline.remove_at(outline.size() - 1)
		if outline.size() < 3:
			continue
		var middle := Vector2.ZERO
		var u := Vector2.RIGHT
		var longest := 0.0
		for i in outline.size():
			middle += outline[i]
			var edge := outline[(i + 1) % outline.size()] - outline[i]
			if edge.length() > longest:
				longest = edge.length()
				u = edge.normalized()
		middle /= float(outline.size())
		if not _inside.has_point(middle):
			continue
		var triangles := Geometry2D.triangulate_polygon(outline)
		for i in range(0, triangles.size() - 2, 3):
			_flat_triangle(false, outline[triangles[i]], outline[triangles[i + 1]],
				outline[triangles[i + 2]], 0.012)
		var v := Vector2(-u.y, u.x)
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for point in outline:
			var turned := Vector2(point.dot(u), point.dot(v))
			low = low.min(turned)
			high = high.max(turned)
		# Rows of bays with an aisle between each pair.
		var row := low.y + 0.3
		var rows := 0
		while row + 5.0 <= high.y and rows < 24:
			var column := low.x + 0.3
			var columns := 0
			while column + 2.6 <= high.x and columns < 60:
				_bay(outline, u, v, column, row)
				column += 2.6
				columns += 1
			row += 11.0 if rows % 2 == 0 else 5.0
			rows += 1


func _bay(outline: PackedVector2Array, u: Vector2, v: Vector2, column: float, row: float) -> void:
	for corner in [Vector2(0.05, 0.05), Vector2(2.55, 0.05), Vector2(0.05, 4.95), Vector2(2.55, 4.95),
			Vector2(0.05, 2.5), Vector2(2.55, 2.5), Vector2(1.3, 0.05), Vector2(1.3, 4.95)]:
		var at: Vector2 = u * (column + corner.x) + v * (row + corner.y)
		if not Geometry2D.is_point_in_polygon(at, outline) or _near_road(at, 0.8) \
				or _inside_building(at):
			return
	var start := u * column + v * row
	var across := u * 0.05
	var deep := v * 5.0
	_flat_triangle(true, start - across, start + across, start + across + deep, 0.025)
	_flat_triangle(true, start - across, start + across + deep, start - across + deep, 0.025)
	var spot := u * (column + 1.3) + v * (row + 2.5)
	var pick := absi(hash(Vector2i(roundi(spot.x * 2.0), roundi(spot.y * 2.0))))
	if pick % 100 < 45:
		@warning_ignore("integer_division")
		var heading := v if (pick / 100) % 2 == 0 else -v
		_park(spot, heading, pick, 2.3, 0.012)
	elif pick % 7 == 0 and _close_to(spot, _markets, 90.0):
		_drop("trolley", spot, pick, 0.012)
	elif pick % 23 == 1:
		_drop("litter", spot, pick, 0.016)


## A triangle at height "lift", facing up.
func _flat_triangle(line: bool, a: Vector2, b: Vector2, c: Vector2,
		lift: float) -> void:
	if (b - a).cross(c - a) < 0.0:
		var keep := b
		b = c
		c = keep
	var corners := PackedVector3Array([Vector3(a.x, lift, a.y), Vector3(b.x, lift, b.y),
		Vector3(c.x, lift, c.y)])
	if line:
		lines.append_array(corners)
	else:
		pads.append_array(corners)


## Opens the driver's door of the car added last.
func _open_door() -> void:
	var car: Array = cars[cars.size() - 1]
	var fit: Vector3 = DOORS[car[0]]
	var placed: Transform3D = car[1]
	var hinge := Transform3D(Basis.from_scale(Vector3(1.0, fit.y, 1.0)),
		Vector3(-fit.x, 0.0, fit.z))
	items.append(["car_door", placed * hinge, car[2]])


func _park(spot: Vector2, heading: Vector2, pick: int, apart: float, lift: float) -> void:
	var key := _key(spot)
	for x in range(key.x - 1, key.x + 2):
		for y in range(key.y - 1, key.y + 2):
			if _close_to(spot, _taken.get(Vector2i(x, y), []), apart):
				return
	if not _taken.has(key):
		_taken[key] = []
	_taken[key].append(spot)
	@warning_ignore("integer_division")
	var model: String = MIX[(pick / 101) % MIX.size()]
	@warning_ignore("integer_division")
	var paint: Color = PAINTS[(pick / 1009) % PAINTS.size()]
	var forward := heading.normalized()
	var front := spot + forward * 1.5
	var back := spot - forward * 1.5
	var front_y: float = _terrain.height(front)
	var back_y: float = _terrain.height(back)
	# Tilted to sit on a slope. Models face +z.
	var nose := Vector3(front.x - back.x, front_y - back_y, front.y - back.y).normalized()
	var right := Vector3.UP.cross(nose).normalized()
	var basis := Basis(right, nose.cross(right), nose)
	var at := Vector3(spot.x, (front_y + back_y) * 0.5 + lift, spot.y)
	cars.append([model, Transform3D(basis, at), paint])


# ---- Lookups ----

## { "point", "along", "half" } of the nearest road within "reach", or empty.
func _nearest_road(point: Vector2, reach: float, streets_only: bool) -> Dictionary:
	var best := {}
	var best_distance := reach
	for entry in _roads.get(_key(point), []):
		if streets_only and str(_ways[entry[3]]["kind"]) == "service":
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, entry[0], entry[1])
		var distance := point.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			var along: Vector2 = (entry[1] - entry[0]).normalized()
			best = {"point": closest, "along": along, "half": float(entry[2])}
	return best


## True within "margin" metres of the edge of any road.
func _near_road(point: Vector2, margin: float) -> bool:
	for entry in _roads.get(_key(point), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, entry[0], entry[1])
		if point.distance_to(closest) < float(entry[2]) + margin:
			return true
	return false


## True if any part of a rectangle comes within half a metre of a road or driveway.
func _box_on_road(centre: Vector2, forward: Vector2, wide: float, long: float) -> bool:
	var side := Vector2(-forward.y, forward.x)
	for x in [-0.5, 0.0, 0.5]:
		for y in [-0.5, -0.25, 0.0, 0.25, 0.5]:
			if _near_road(centre + side * (wide * x) + forward * (long * y), 0.5):
				return true
	return false


func _inside_building(point: Vector2) -> bool:
	for outline in _buildings.get(_key(point), []):
		if Geometry2D.is_point_in_polygon(point, outline):
			return true
	return false


## True if a rectangle "wide" across and "long" along "forward" is free of buildings.
func _clear_box(centre: Vector2, forward: Vector2, wide: float, long: float) -> bool:
	var side := Vector2(-forward.y, forward.x)
	for x in [-0.5, 0.0, 0.5]:
		for y in [-0.5, 0.0, 0.5]:
			if _inside_building(centre + side * (wide * x) + forward * (long * y)):
				return false
	return true


func _edge_gap(point: Vector2, outline: PackedVector2Array) -> float:
	var best := INF
	for i in outline.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, outline[i],
			outline[(i + 1) % outline.size()])
		best = minf(best, point.distance_to(closest))
	return best


static func _close_to(point: Vector2, others: Array, distance: float) -> bool:
	for other in others:
		if point.distance_to(other) < distance:
			return true
	return false


## Files an entry under every bucket that the box, widened by "reach", touches.
func _file(buckets: Dictionary, low: Vector2, high: Vector2, reach: float, entry) -> void:
	var from := (low - Vector2.ONE * reach) / BUCKET
	var to := (high + Vector2.ONE * reach) / BUCKET
	# Only the part of the map near this cell matters.
	for x in range(maxi(floori(from.x), -8), mini(floori(to.x), 32) + 1):
		for y in range(maxi(floori(from.y), -8), mini(floori(to.y), 32) + 1):
			var key := Vector2i(x, y)
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(entry)


static func _key(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))
