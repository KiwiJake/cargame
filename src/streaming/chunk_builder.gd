extends RefCounted
## Turns one saved map cell into geometry. run() is called on a worker thread,
## so nothing here may touch the scene tree. Positions are metres from the
## cell's corner, which keeps them precise anywhere in the country.

const Grid = preload("res://src/streaming/cell_grid.gd")
const StreetIndex = preload("res://src/streaming/street_index.gd")
const Parser = preload("res://src/map/osm_json_parser.gd")
const MapData = preload("res://src/map/map_data.gd")
const Graph = preload("res://src/roads/road_graph.gd")
const Builder = preload("res://src/roads/road_mesh_builder.gd")
const RoadWorld = preload("res://src/roads/road_world.gd")
const HeightGrid = preload("res://src/terrain/height_grid.gd")
const Sampler = preload("res://src/terrain/elevation_sampler.gd")
const Buildings = preload("res://src/buildings/building_builder.gd")
const Planter = preload("res://src/vegetation/tree_planter.gd")
const Structures = preload("res://src/structures/structure_builder.gd")
## Loaded with load(), not preload(), so that a fault in the sign code can only
## take the street signs away. It can never stop the map from loading.
const SIGN_PLANNER := "res://src/signs/sign_planner.gd"
const SHOP_PLANNER := "res://src/shops/shop_planner.gd"
const LAMP_PLANNER := "res://src/lamps/lamp_planner.gd"
const FENCE_PLANNER := "res://src/fences/fence_planner.gd"
const STREET_PLANNER := "res://src/street/street_planner.gd"
const SIGNAL_PLANNER := "res://src/signals/signal_planner.gd"


## Looks like a world frame to the road code, but measures from a cell corner.
## The subtraction happens in 64-bit numbers before making a 32-bit Vector3.
class CellFrame:
	var frame
	var corner_x: float
	var corner_y: float

	func to_world(lat: float, lon: float, height: float = 0.0) -> Vector3:
		var grid: PackedFloat64Array = frame.to_grid(lat, lon)
		return Vector3(grid[0] - corner_x, height, grid[1] - corner_y)


var cell: Vector2i
var path: String
var frame
## ElevationTiles when hills are available, otherwise null.
var tiles
## Filled by run(). "error" is "" on success.
var result: Dictionary = {}


func run() -> void:
	if path == "":
		# Landscape only: no map has been downloaded for this cell.
		result = _build(MapData.new())
		return
	var parsed: Dictionary = Parser.parse(FileAccess.get_file_as_string(path), false)
	if parsed["data"] == null:
		result = {"error": "%s: %s" % [path, parsed["error"]]}
		return
	result = _build(parsed["data"])


func _build(data) -> Dictionary:
	var local := CellFrame.new()
	local.frame = frame
	local.corner_x = cell.x * Grid.SIZE
	local.corner_y = cell.y * Grid.SIZE
	var inside := Rect2(0.0, 0.0, Grid.SIZE, Grid.SIZE)

	var terrain = HeightGrid.new()
	terrain.setup(Sampler.new(tiles) if tiles != null else null, _geo_of)
	var graph = Graph.new()
	graph.build(data.roads, local)
	# On real ground, bridges and tunnels are built separately.
	var ground_graph = graph
	var special: Array = []
	if not terrain.flat:
		var split: Array = Structures.split(data.roads)
		split = Structures.add_ramps(split[0], split[1], local)
		special = split[1]
		ground_graph = Graph.new()
		ground_graph.build(split[0], local)
	var builder = Builder.new()
	builder.bounds = inside
	for sign_node in data.signs:
		if str(sign_node.get("kind", "")) == "crossing":
			builder.crossings.append(sign_node)
	builder.build(ground_graph)
	terrain.add_roads(ground_graph.ways)
	var channels: Array = []  # Centre lines of rivers and canals.
	var coasts: Array = []
	for feature in data.water:
		if feature["kind"] in ["river", "canal"]:
			channels.append(_points(feature, local))
		elif feature["kind"] == "coastline":
			coasts.append(_points(feature, local))
	terrain.add_channels(channels)
	terrain.open_water = path != "" and data.roads.is_empty() and data.buildings.is_empty() \
		and coasts.is_empty()
	terrain.add_coast(coasts)

	var structures = Structures.new()
	structures.build(special, ground_graph.ways, local, terrain, inside)
	var openings: Array = structures.cuts(terrain)

	var road_tiles: Array = []
	for tile in builder.tiles.values():
		road_tiles.append({"road": terrain.drape(PackedVector3Array(tile["road"])),
			"marks": terrain.drape(PackedVector3Array(tile["marks"])),
			"path": terrain.drape(PackedVector3Array(tile["path"]))})

	var buildings = Buildings.new()
	buildings.set_roads(ground_graph.ways)
	var planter = Planter.new()
	planter.setup(inside, terrain.height)
	for way in graph.ways:
		planter.keep_clear(way["points"], float(way["width"]) * 0.5 + 4.0)
	for feature in data.water:
		planter.keep_clear(_points(feature, local),
			10.0 if feature["kind"] == "river" else 3.0)

	var outlines: Array = []  # [outline, middle, feature]
	var parts: Array = []  # Middles of building parts.
	for feature in data.buildings:
		var outline := _points(feature, local)
		var middle := Vector2.ZERO
		for point in outline:
			middle += point
		middle /= float(outline.size())
		outlines.append([outline, middle, feature])
		planter.keep_out_of(outline)
		if feature["tags"].has("building:part"):
			parts.append(middle)
	# Lowest first, so that a raised part finds what it stands on.
	var from_ground: Array = outlines.duplicate()
	from_ground.sort_custom(func(first: Array, second: Array) -> bool:
		return _starts_at(first[2]["tags"]) < _starts_at(second[2]["tags"]))
	for item in from_ground:
		var tags: Dictionary = item[2]["tags"]
		# Each building belongs to the one cell holding its middle. An outline
		# that is drawn again as separate parts is left to those parts.
		if inside.has_point(item[1]) \
				and (tags.has("building:part") or not _has_part(item[0], parts)):
			buildings.add(item[0], tags, item[2]["id"], terrain.height)

	# Single trees first, so a crowded wood never pushes them out.
	for i in range(0, data.trees.size() - 1, 2):
		var world: Vector3 = local.to_world(data.trees[i], data.trees[i + 1])
		planter.add_single(Vector2(world.x, world.z))
	for feature in data.greens:
		if feature["kind"] == "tree_row":
			planter.add_row(_points(feature, local))
		else:
			planter.add_area(_points(feature, local), feature["kind"])

	var streets = StreetIndex.new()
	for way in graph.ways:
		var points: PackedVector2Array = way["points"]
		for i in range(1, points.size()):
			streets.add(points[i - 1], points[i], way["name"])
	for piece in structures.tunnels:
		streets.add(Vector2(piece["a"].x, piece["a"].z), Vector2(piece["b"].x, piece["b"].z),
			piece["name"])

	var ground: Dictionary = {}
	if tiles != null:
		ground = terrain.build_mesh()
		ground["faces"] = Structures.open_ground(ground["faces"], openings)

	# Street signs: where they stand, and the collision of their poles.
	var planned_signs: Array = []
	var sign_walls := PackedVector3Array()
	var planner_script = load(SIGN_PLANNER)
	if planner_script != null and planner_script.can_instantiate():
		var planner = planner_script.new()
		planner.plan(data, ground_graph, terrain, inside)
		planned_signs = planner.items
		sign_walls = planner.solid

	# Shop boards, the same way: a fault here can only take the boards away.
	var shop_boards: Dictionary = {}
	var shop_script = load(SHOP_PLANNER)
	if shop_script != null and shop_script.can_instantiate():
		var shops = shop_script.new()
		shops.plan(data, ground_graph.ways, terrain, inside, local, outlines)
		if not shops.is_empty():
			shop_boards = {"vertices": shops.vertices, "normals": shops.normals,
				"colors": shops.colors, "indices": shops.indices, "labels": shops.labels,
				"solid": shops.solid, "lamp_spots": shops.lamp_spots}

	# Street lamps: same safety, a fault here can only take the lamps away.
	var street_lamps: Dictionary = {}
	var lamp_script = load(LAMP_PLANNER)
	if lamp_script != null and lamp_script.can_instantiate():
		var lamps = lamp_script.new()
		lamps.plan(ground_graph.ways, terrain, inside)
		if not lamps.is_empty():
			street_lamps = {"vertices": lamps.vertices, "normals": lamps.normals,
				"colors": lamps.colors, "indices": lamps.indices,
				"pool_vertices": lamps.pool_vertices, "pool_uvs": lamps.pool_uvs,
				"pool_indices": lamps.pool_indices, "solid": lamps.solid, "spots": lamps.pole_spots}

	# Traffic lights, with the same safety: a fault here can only take the lights away.
	var traffic_lights: Dictionary = {}
	var signal_script = load(SIGNAL_PLANNER)
	if signal_script != null and signal_script.can_instantiate():
		var lights = signal_script.new()
		lights.plan_signals(data, ground_graph, terrain, inside)
		if not lights.is_empty():
			traffic_lights = {"vertices": lights.vertices, "normals": lights.normals,
				"colors": lights.colors, "indices": lights.indices, "solid": lights.solid,
				"spots": lights.spots}

	# Bus stops come first, so that fences leave room for them.
	var street = null
	var street_script = load(STREET_PLANNER)
	if street_script != null and street_script.can_instantiate():
		street = street_script.new()
		street.setup(ground_graph.ways, outlines, terrain, inside)
		street.plan_stops(data, local)

	# Front fences, with the same safety.
	var front_fences: Dictionary = {}
	var driveways: Array = []
	var fence_script = load(FENCE_PLANNER)
	if fence_script != null and fence_script.can_instantiate():
		var fences = fence_script.new()
		if street != null:
			fences.keep_clear = street.stop_spots
		fences.plan(ground_graph.ways, outlines, terrain, inside)
		if not fences.is_empty():
			front_fences = {"groups": fences.groups, "solid": fences.solid}

		driveways = fences.driveways

	# Cafe seating and parked cars.
	var street_life: Dictionary = {}
	if street != null:
		street.plan_seating(data, local)
		street.plan_litter(data, local)
		street.plan_driveways(driveways)
		street.plan_car_parks(data.parking, local)
		if not street.pads.is_empty():
			road_tiles.append({"road": terrain.drape(street.pads, true),
				"marks": terrain.drape(street.lines, true), "path": PackedVector3Array()})
		if not street.is_empty():
			street_life = {"cars": street.cars, "items": street.items, "blocks": street.blocks,
				"labels": street.labels}

	return {"error": "", "street": street_life, "fences": front_fences, "graph": graph, "signals": traffic_lights, "shops": shop_boards, "lamps": street_lamps, "tiles": road_tiles, "streets": streets,
		"signs": planned_signs, "sign_walls": sign_walls,
		"water": _water(data, local, inside, terrain),
		"terrain": terrain, "ground": ground,
		"deck": structures.road, "deck_marks": structures.paint,
		"concrete": structures.concrete_arrays(), "concrete_solid": structures.solid,
		"lining": structures.lining_arrays(), "tunnels": structures.tunnels,
		"openings": openings,
		"buildings": buildings.mesh_arrays(), "walls": buildings.solid,
		"building_count": buildings.count,
		"trees": planter.placed, "trunks": planter.solid}


## Rivers and canals lie level in their channels; other water follows the ground.
func _water(data, local, inside: Rect2, terrain) -> PackedVector3Array:
	if terrain.flat:
		return RoadWorld.water_vertices(data, local, inside)
	var other = MapData.new()
	var surface := PackedVector3Array()
	for feature in data.water:
		if feature["kind"] == "coastline":
			continue  # The sea itself shows where the coast is.
		if not feature["kind"] in ["river", "canal"]:
			other.water.append(feature)
			continue
		var points := _points(feature, local)
		if points.size() < 2:
			continue
		# The river's centre line in steps of about 20 m.
		var line := PackedVector2Array()
		for i in range(1, points.size()):
			var pieces := maxi(1, ceili(points[i - 1].distance_to(points[i]) / 20.0))
			for k in pieces:
				line.append(points[i - 1].lerp(points[i], float(k) / pieces))
		line.append(points[points.size() - 1])
		# Each point gets one sideways offset shared by the pieces on both sides of it, longer
		# on a bend. Separate offsets per piece left wedge-shaped gaps in the water on bends.
		var offsets := PackedVector2Array()
		for i in line.size():
			var behind := line[maxi(i - 1, 0)]
			var ahead := line[mini(i + 1, line.size() - 1)]
			var normal := (ahead - behind).normalized().orthogonal()
			var stretch := 1.0
			if i > 0 and i < line.size() - 1:
				var own := (line[i] - behind).normalized().orthogonal()
				stretch = 1.0 / clampf(normal.dot(own), 0.5, 1.0)
			offsets.append(normal * 10.0 * stretch)
		for i in range(1, line.size()):
			var p := line[i - 1]
			var q := line[i]
			if not inside.has_point((p + q) * 0.5) or p.distance_squared_to(q) < 0.0001:
				continue
			var a := Vector3(p.x, terrain.water_level(p), p.y)
			var b := Vector3(q.x, terrain.water_level(q), q.y)
			var side_a := Vector3(offsets[i - 1].x, 0.0, offsets[i - 1].y)
			var side_b := Vector3(offsets[i].x, 0.0, offsets[i].y)
			for vertex in [a - side_a, a + side_a, b + side_b, a - side_a, b + side_b,
					b - side_b]:
				surface.append(vertex)
	surface.append_array(terrain.drape(RoadWorld.water_vertices(other, local, inside), true))
	return surface


static func _points(feature: Dictionary, local) -> PackedVector2Array:
	var coords: PackedFloat64Array = feature["coords"]
	var points := PackedVector2Array()
	for i in range(0, coords.size() - 1, 2):
		var world: Vector3 = local.to_world(coords[i], coords[i + 1])
		points.append(Vector2(world.x, world.z))
	return points


## Roughly how high above the ground a building's walls begin.
static func _starts_at(tags: Dictionary) -> float:
	var start := str(tags.get("min_height", "")).to_float()
	return start if start > 0.0 else str(tags.get("building:min_level", "")).to_float() * 3.3


static func _has_part(outline: PackedVector2Array, parts: Array) -> bool:
	if parts.is_empty():
		return false
	var area := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		area = area.expand(point)
	for middle in parts:
		if area.has_point(middle) and Geometry2D.is_point_in_polygon(middle, outline):
			return true
	return false


## [latitude, longitude] of a position measured from the cell's corner.
func _geo_of(point: Vector2) -> PackedFloat64Array:
	return frame.from_grid(cell.x * Grid.SIZE + point.x, cell.y * Grid.SIZE + point.y)
