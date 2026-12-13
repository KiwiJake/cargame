extends Node
## Phase 1 to 5 self-test (takes about a minute). Open tests/test_runner.tscn and press F6.
## Uses a tiny made-up map (never shown in the game). Makes no network requests.

const ProviderBase = preload("res://src/map/map_provider.gd")
## A made-up map file for testing the import.
const FIXTURE := "res://tests/data/tiny_fixture.pbf"

const SCRIPTS := [
	"res://src/geo/nztm_projection.gd", "res://src/geo/world_frame.gd",
	"res://src/signs/sign_rules.gd", "res://src/signs/sign_planner.gd",
	"res://src/signs/sign_library.gd",
	"res://src/signals/signal_planner.gd",
	"res://src/map/map_data.gd", "res://src/map/osm_json_parser.gd",
	"res://src/map/request_budget.gd", "res://src/map/secret_store.gd",
	"res://src/map/map_provider.gd", "res://src/map/osm_overpass_provider.gd",
	"res://src/map/provider_registry.gd", "res://src/map/config_loader.gd",
	"res://src/view/map_renderer.gd", "res://src/view/map_camera.gd",
	"res://src/view/hud.gd", "res://src/view/street_camera.gd",
	"res://src/roads/road_rules.gd", "res://src/roads/road_graph.gd",
	"res://src/roads/road_mesh_builder.gd", "res://src/roads/road_world.gd",
	"res://src/vehicle/vehicle_spec.gd", "res://src/vehicle/gearbox.gd",
	"res://src/vehicle/tyre_model.gd", "res://src/vehicle/car.gd", "res://src/vehicle/drivetrain.gd",
	"res://src/input/force_feedback.gd",
	"res://src/vehicle/car_visuals.gd", "res://src/vehicle/car_camera.gd",
	"res://src/view/speedometer.gd", "res://src/view/drive_hud.gd",
	"res://src/view/pause_menu.gd",
	"res://src/view/menu_theme.gd", "res://src/input/gamepad.gd",
	"res://src/streaming/cell_grid.gd", "res://src/streaming/cell_store.gd",
	"res://src/streaming/street_index.gd", "res://src/streaming/chunk_builder.gd",
	"res://src/streaming/road_chunk.gd", "res://src/streaming/world_streamer.gd",
	"res://src/import/pbf_reader.gd", "res://src/import/pbf_importer.gd",
	"res://src/environment/atmosphere.gd", "res://src/environment/climate.gd", "res://src/save/saved_places.gd", "res://src/buildings/building_builder.gd",
	"res://src/terrain/elevation_tiles.gd", "res://src/terrain/elevation_sampler.gd",
	"res://src/terrain/height_grid.gd", "res://src/terrain/far_builder.gd",
	"res://src/terrain/elevation_downloader.gd",
	"res://src/vegetation/tree_planter.gd", "res://src/vegetation/tree_meshes.gd",
	"res://src/structures/structure_builder.gd", "res://src/map/auto_downloader.gd",
	"res://src/imagery/photo_tiles.gd", "res://src/imagery/aerial_photos.gd",
	"res://src/lamps/lamp_planner.gd", "res://src/lamps/lamp_library.gd",
	"res://src/fences/fence_planner.gd", "res://src/street/street_planner.gd",
	"res://src/street/street_library.gd",
	"res://src/nature/overgrowth_planner.gd", "res://src/nature/overgrowth_meshes.gd", "res://src/nature/grass_field.gd",
	"res://src/roads/street_edges.gd", "res://src/buildings/heritage_pub.gd", "res://src/landmarks/landmarks.gd", "res://src/landmarks/gothic.gd", "res://src/landmarks/glass_fins.gd", "res://src/landmarks/brutalist.gd", "res://src/landmarks/a_frame.gd", "res://src/landmarks/weatherboard.gd", "res://src/landmarks/monument.gd", "res://src/buildings/house_interior.gd",
	"res://src/radio/radio_player.gd", "res://src/character/car_entry.gd", "res://src/vehicle/car_doors.gd", "res://src/vehicle/car_windows.gd", "res://src/radio/live_radio.gd", "res://src/radio/radio_display.gd", "res://src/radio/radio_screen.gd",
	"res://src/rail/rail_network.gd", "res://src/rail/rail_importer.gd",
	"res://src/rail/rail_planner.gd", "res://src/rail/rail_downloader.gd",
	"res://src/rail/train_meshes.gd", "res://src/rail/train_sim.gd",
	"res://src/rail/rail_system.gd",
	"res://src/main.gd",
]
const TEMP := "user://selftest"
const TEMP_REGION := "selftest_tmp"
const CELLS := TEMP + "/cells"
const ORIGIN_LAT := -43.5309
const ORIGIN_LON := 172.6365

## Synthetic test input, not real map data.
const SAMPLE := """{"osm3s":{"timestamp_osm_base":"test"},"elements":[
{"type":"way","id":1,"nodes":[10,11],"tags":{"highway":"residential","name":"Test Road"},
 "geometry":[{"lat":-43.5309,"lon":172.6365},{"lat":-43.5309,"lon":172.6375}]},
{"type":"way","id":2,"nodes":[11,12],"tags":{"highway":"footway"},
 "geometry":[{"lat":-43.5309,"lon":172.6365},{"lat":-43.5319,"lon":172.6365}]},
{"type":"way","id":3,"nodes":[13,14],"tags":{"waterway":"river","name":"Test River"},
 "geometry":[{"lat":-43.5320,"lon":172.6360},{"lat":-43.5321,"lon":172.6370}]}
]}"""

## Stands in for the map server, so the tests send nothing.
class FakeProvider extends ProviderBase:
	var wait := 20
	var busy := false
	var requests := 0

	func is_busy() -> bool:
		return busy

	func seconds_until_allowed() -> int:
		return wait

	func download_area(_bounds: PackedFloat64Array) -> void:
		requests += 1
		busy = true


var _passed := 0
var _failures: Array[String] = []
var _lines: Array[String] = []
var _loaded_data = null


func _ready() -> void:
	var waiting := Label.new()
	waiting.text = "Running tests, about a minute. Please wait..."
	add_child(waiting)
	var all_load := true
	for path in SCRIPTS:
		var resource = load(path)
		var ok: bool = resource != null and resource.can_instantiate()
		_check(ok, "script compiles: %s" % path)
		all_load = all_load and ok
	if all_load:
		_clean_up()  # Remove anything left by an interrupted run.
		DirAccess.make_dir_recursive_absolute(TEMP)
		# A test that crashes returns false, so it cannot be silently skipped.
		for test in [_test_projection, _test_world_frame, _test_parser, _test_budget,
				_test_secrets, _test_config_and_provider, _test_renderer, _test_main_scene,
				_test_road_rules, _test_road_graph, _test_road_mesh, _test_vehicle_logic,
				_test_cell_grid, _test_cell_store, _test_whole_structures, _test_chunks,
				_test_import, _test_buildings, _test_terrain, _test_detail, _test_structures,
				_test_auto_download, _test_aerial_photos, _test_signs, _test_shops,
				_test_street_life,
				_test_fences_and_gps,
				_test_modern_house_and_roads,
				_test_photo_house, _test_climate,
				_test_saved_places,
				_test_street_edges, _test_heritage_pub, _test_landmarks, _test_level_roads, _test_radio, _test_gamepad, _test_live_radio, _test_road_crest, _test_car_entry, _test_car_windows, _test_drift_physics, _test_rail]:
			var finished = test.call()
			_check(typeof(finished) == TYPE_BOOL and finished, "%s ran to completion" % test.get_method())
		# These need the physics engine to run, so they wait between steps.
		var physics_finished = await _test_road_collision()
		_check(typeof(physics_finished) == TYPE_BOOL and physics_finished,
			"_test_road_collision ran to completion")
		var driving_finished = await _test_driving()
		_check(typeof(driving_finished) == TYPE_BOOL and driving_finished,
			"_test_driving ran to completion")
		var game_finished = await _test_game()
		_check(typeof(game_finished) == TYPE_BOOL and game_finished,
			"_test_game ran to completion")
		_clean_up()
	waiting.queue_free()
	_report()


## Railway: importing, junctions, routing, saving, track geometry and train running, all on
## made-up test data (not real railway data).
func _test_rail() -> bool:
	var Network = load("res://src/rail/rail_network.gd")
	var Importer = load("res://src/rail/rail_importer.gd")
	var Planner = load("res://src/rail/rail_planner.gd")
	var Sim = load("res://src/rail/train_sim.gd")
	var Meshes = load("res://src/rail/train_meshes.gd")
	var Downloader = load("res://src/rail/rail_downloader.gd")
	var lat0 := -43.5309
	var lon0 := 172.6365
	var geometry := func(points: Array) -> Array:
		var list: Array = []
		for p in points:
			list.append({"lat": lat0 + float(p[0]), "lon": lon0 + float(p[1])})
		return list
	var elements: Array = [
		{"type": "way", "id": 1, "tags": {"railway": "rail", "maxspeed": "80", "electrified": "contact_line"},
			"geometry": geometry.call([[0, 0], [0, 0.01], [0, 0.02]])},
		{"type": "way", "id": 2, "tags": {"railway": "rail", "bridge": "yes"},
			"geometry": geometry.call([[0, 0.02], [0, 0.03], [0, 0.04]])},
		{"type": "way", "id": 3, "tags": {"railway": "rail", "usage": "branch", "tunnel": "yes"},
			"geometry": geometry.call([[0, 0.02], [-0.005, 0.0225], [-0.01, 0.025]])},
		{"type": "way", "id": 4, "tags": {"railway": "platform"},
			"geometry": geometry.call([[-0.00006, 0.0001], [-0.00006, 0.0004], [-0.00012, 0.0004],
				[-0.00012, 0.0001], [-0.00006, 0.0001]])},
		{"type": "way", "id": 5, "tags": {"railway": "abandoned"},
			"geometry": geometry.call([[0.01, 0], [0.01, 0.01]])},
		{"type": "node", "id": 11, "lat": lat0, "lon": lon0 + 0.0001,
			"tags": {"railway": "station", "name": "Alpha Railway Station"}},
		{"type": "node", "id": 12, "lat": lat0, "lon": lon0 + 0.0399,
			"tags": {"railway": "station", "name": "Ōmega"}},
		{"type": "node", "id": 13, "lat": lat0 - 0.0098, "lon": lon0 + 0.0249,
			"tags": {"railway": "halt", "name": "Branch Halt"}},
		{"type": "node", "id": 14, "lat": lat0, "lon": lon0 + 0.005,
			"tags": {"railway": "level_crossing", "crossing:light": "yes"}},
		{"type": "node", "id": 15, "lat": lat0, "lon": lon0 + 0.012, "tags": {"railway": "signal"}},
		{"type": "node", "id": 16, "lat": lat0, "lon": lon0 + 0.02, "tags": {"railway": "switch"}},
	]
	var importer = Importer.new()
	var added: int = importer.add_overpass(JSON.stringify({"elements": elements}), "test")
	_check(added == 10, "rail: the importer reads ways, platform and points (%d)" % added)
	_check(importer.add_overpass("not json", "bad") == -1, "rail: a bad file is refused")
	importer.add_overpass(JSON.stringify({"elements": elements}), "test")  # Same objects again.
	var network = importer.network
	_check(network.ways.size() == 3, "rail: abandoned track is left out, repeated ways are not doubled")
	importer.finish()
	@warning_ignore("integer_division")
	_check(network.edges.size() == 3 and network.node_xy.size() / 2 == 4,
		"rail: the junction splits the ways into 3 pieces joined at 4 nodes")
	_check(network.stations.size() == 3 and network.crossings.size() == 1 \
		and network.signals.size() == 1 and network.switches.size() == 1 and network.platforms.size() == 1,
		"rail: stations, crossing, signal, switch and platform are kept")
	_check(network.crossings[0]["lights"], "rail: crossing lights are read")
	var projection = load("res://src/geo/nztm_projection.gd").new()
	var en: PackedFloat64Array = projection.forward(lat0, lon0)
	var first: PackedFloat64Array = network.ways[0]["xy"]
	_check(absf(first[0] - en[0]) < 0.01 and absf(first[1] + en[1]) < 0.01,
		"rail: positions are NZTM grid coordinates in 64-bit numbers")
	_check(Sim.normalise("Ōtira Railway Station") == "otira" and Sim.normalise("Arthur's Pass") == "arthurs pass",
		"rail: station names are compared without macrons and 'station'")

	# GeoJSON in NZTM and in WGS84 gives the same track.
	var nztm_line := [[en[0], en[1]], [en[0] + 100.0, en[1]]]
	var geojson = Importer.new()
	var both := {"type": "FeatureCollection", "crs": {"type": "name", "properties": {"name": "urn:ogc:def:crs:EPSG::2193"}},
		"features": [{"type": "Feature", "properties": {"name": "Line"},
			"geometry": {"type": "LineString", "coordinates": nztm_line}}]}
	var wgs := {"type": "FeatureCollection", "features": [{"type": "Feature", "properties": {},
		"geometry": {"type": "LineString", "coordinates": [[lon0, lat0], [lon0 + 0.001, lat0]]}}]}
	_check(geojson.add_geojson(JSON.stringify(both), "nztm file") == 1
		and geojson.add_geojson(JSON.stringify(wgs), "wgs file") == 1, "rail: GeoJSON lines are read")
	var a: PackedFloat64Array = geojson.network.ways[0]["xy"]
	var b: PackedFloat64Array = geojson.network.ways[1]["xy"]
	_check(absf(a[0] - b[0]) < 0.01 and absf(a[1] - b[1]) < 0.01,
		"rail: NZTM and WGS84 GeoJSON land on the same spot")
	_check(geojson.network.sources.size() == 2, "rail: every source is recorded for the credits")

	# Saving.
	var file := TEMP + "/rail.bin"
	_check(network.save(file), "rail: the network saves")
	var again = Network.new()
	_check(again.load_file(file) and again.edges.size() == 3 and again.stations.size() == 3,
		"rail: the saved network loads back")

	# Finding and routing.
	var alpha: Dictionary = {}
	var sim = Sim.new()
	sim.setup(network, {"car": {"length": 20.0, "width": 2.8, "height": 3.6, "kind": "emu"}},
		{"unit": {"category": "passenger", "max_speed_kmh": 90, "acceleration": 0.6, "braking": 0.8,
			"consist": [{"car": "car", "count": 2}]}})
	alpha = sim.find_station(["Alpha"])
	var omega: Dictionary = sim.find_station(["Omega"])
	var halt: Dictionary = sim.find_station(["Branch Halt"])
	_check(not alpha.is_empty() and not omega.is_empty() and not halt.is_empty(),
		"rail: stations are found on the track by name (with or without macrons)")
	var way_there: Array = network.route(alpha, omega)
	var length := 0.0
	for piece: Dictionary in way_there:
		length += absf(float(piece["to"]) - float(piece["from"]))
	_check(way_there.size() == 2 and length > 3100.0 and length < 3400.0,
		"rail: a route follows the track for about 3.2 km (%.0f m)" % length)
	var to_halt: Array = network.route(omega, halt)
	_check(to_halt.size() >= 2 and int(to_halt[to_halt.size() - 1]["edge"]) == int(halt["edge"]),
		"rail: a route turns off at the junction onto the branch")
	_check(network.route(alpha, {"edge": 0, "distance": 10.0}).size() == 1,
		"rail: a route on one piece of track is direct")

	# Track geometry for the cell holding the start.
	var cell: Vector2i = Network.cell_of(float(network.stations[0]["x"]), float(network.stations[0]["y"]))
	var terrain = load("res://src/terrain/height_grid.gd").new()
	var planner = Planner.new()
	var world_frame = load("res://src/geo/world_frame.gd").new(lat0, lon0)
	planner.plan(network, cell, terrain, world_frame, null)
	var made: Dictionary = planner.result()
	_check(not planner.is_empty() and made["vertices"].size() % 3 == 0
		and made["vertices"].size() == made["normals"].size() and made["vertices"].size() == made["colors"].size(),
		"rail: the cell gets track geometry with matching arrays (%d vertices)" % made["vertices"].size())
	_check(made["solid"].size() > 0 and made["solid"].size() % 3 == 0,
		"rail: ballast and platforms have collision")
	var names: Array = []
	for board in made["labels"]:
		names.append(board["text"])
	_check("Alpha Railway Station" in names, "rail: a station gets its name board")
	var levelled: Array = Planner.ground_ways(network, cell)
	_check(not levelled.is_empty(), "rail: ground is levelled along ordinary track")
	var bridge_only = Importer.new()
	bridge_only.add_overpass(JSON.stringify({"elements": [elements[1]]}), "bridge")
	bridge_only.finish()
	_check(Planner.ground_ways(bridge_only.network, Network.cell_of(first[0] + 2400.0, first[1])).is_empty(),
		"rail: bridges are not levelled into the ground")
	var crossing_cell: Vector2i = Network.cell_of(float(network.crossings[0]["x"]), float(network.crossings[0]["y"]))
	var crossing_planner = Planner.new()
	crossing_planner.plan(network, crossing_cell, terrain, world_frame, null)
	var animated: Array = crossing_planner.result()["crossings"]
	_check(animated.size() == 1 and int(animated[0]["index"]) == 0
		and animated[0]["lamps_a"].size() == 96 and animated[0]["lamps_b"].size() == 96
		and animated[0]["arms"].is_empty(),
		"rail: a crossing with lights gets two groups of flashing lamps and no barrier arms")
	# With a wide road across the track, the posts stand beside the road and not in it.
	var spot_x: float = float(network.crossings[0]["x"]) - float(crossing_cell.x) * Network.CELL
	var spot_y: float = float(network.crossings[0]["y"]) - float(crossing_cell.y) * Network.CELL
	var road_planner = Planner.new()
	road_planner.roads = [{"points": PackedVector2Array([Vector2(spot_x, spot_y - 80.0), Vector2(spot_x, spot_y + 80.0)]),
		"width": 14.0}]
	road_planner.plan(network, crossing_cell, terrain, world_frame, null)
	var beside: Array = road_planner.result()["crossings"]
	var nearest_post := 1000.0
	for lamp: Vector3 in beside[0]["lamps_a"]:
		nearest_post = minf(nearest_post, absf(lamp.x - spot_x))
	_check(beside.size() == 1 and nearest_post > 7.0,
		"rail: crossing posts stand outside the road edge (%.1f m from its middle, road half-width 7)" % nearest_post)
	var empty_cell = Planner.new()
	empty_cell.plan(network, Vector2i(cell.x + 40, cell.y), terrain, world_frame, null)
	_check(empty_cell.is_empty(), "rail: a cell with no track stays empty")

	# Train shapes.
	for kind in ["loco", "wagon", "emu", "carriage"]:
		var mesh: ArrayMesh = Meshes.build({"kind": kind, "length": 18.0, "width": 2.8, "height": 3.7,
			"body": "#c8102e", "stripe": "#222222", "roof": "#888888"})
		_check(mesh.get_surface_count() == 1, "rail: a '%s' train shape is made" % kind)
	# The Flying Scotsman: every triangle must face the way its normal says (Godot draws the
	# clockwise side as the front), and nothing may be left empty.
	for kind in ["steam_loco", "steam_tender", "vintage_coach"]:
		var steam: ArrayMesh = Meshes.build({"kind": kind, "length": 12.4, "width": 2.74, "height": 4.0,
			"body": "#2f6a35", "stripe": "#b3141b", "roof": "#8d8f92"})
		var arrays: Array = steam.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var wrong := 0
		for i in range(0, points.size() - 2, 3):
			var facing := (points[i + 1] - points[i]).cross(points[i + 2] - points[i])
			if facing.length() > 0.00001 and facing.dot(normals[i] + normals[i + 1] + normals[i + 2]) > 0.0:
				wrong += 1
		_check(points.size() > 300 and points.size() % 3 == 0, "rail: the '%s' model has triangles (%d)" % [kind, points.size()])
		_check(wrong == 0, "rail: the '%s' model faces outwards (%d wrong)" % [kind, wrong])
	# The engine's moving parts (turned and slid by the game) and its sounds.
	var steam_spec := {"kind": "steam_loco", "length": 12.4, "width": 2.74, "height": 4.0}
	var moving: Dictionary = Meshes.parts(steam_spec)
	_check(moving.size() == 10, "rail: the engine has its 10 moving parts (%d)" % moving.size())
	var parts_ok := true
	for key in moving:
		var pieces: PackedVector3Array = (moving[key] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		parts_ok = parts_ok and pieces.size() >= 36 and pieces.size() % 3 == 0
	_check(parts_ok, "rail: every moving part of the engine has triangles")
	_check(not Meshes.rig(steam_spec).is_empty() and Meshes.rig({"kind": "wagon"}).is_empty(),
		"rail: only a steam engine has a wheel and rod layout")
	var Audio = load("res://src/rail/rail_audio.gd")
	for sound in ["steam_chuff", "steam_whistle", "crossing_bell"]:
		var loaded = Audio.stream(sound, sound != "steam_whistle")
		_check(loaded != null and loaded.data.size() > 10000, "rail: the sound '%s' loads" % sound)
	var chuff = Audio.stream("steam_chuff", true)
	_check(chuff != null and chuff.loop_mode == AudioStreamWAV.LOOP_FORWARD, "rail: the chuffing sound loops")
	var types_file := FileAccess.get_file_as_string("res://config/rail/trains.json")
	var service_file := FileAccess.get_file_as_string("res://config/rail/services.json")
	var types_json = JSON.parse_string(types_file)
	var services_json = JSON.parse_string(service_file)
	_check(types_json is Dictionary and services_json is Dictionary, "rail: train and service files are valid JSON")
	if types_json is Dictionary and services_json is Dictionary:
		var known := true
		for id in types_json["trains"]:
			for part in types_json["trains"][id]["consist"]:
				known = known and types_json["cars"].has(part["car"])
		for service in services_json["services"]:
			known = known and types_json["trains"].has(service["train"])
		_check(known, "rail: every train and service in the config files refers to something that exists")

	# Running trains.
	var services := [
		{"id": "east", "name": "East", "train": "unit", "every_minutes": 3.0, "offset_minutes": 0.0,
			"stops": [{"station": "Alpha", "dwell": 0}, {"station": "Omega", "dwell": 0}]},
		{"id": "west", "name": "West", "train": "unit", "every_minutes": 3.0, "offset_minutes": 1.5,
			"stops": [{"station": "Omega", "dwell": 0}, {"station": "Alpha", "dwell": 0}]},
		{"id": "branch", "name": "Branch", "train": "unit", "departures": ["10:00"],
			"stops": [{"station": "Alpha", "dwell": 0}, {"station": "Branch Halt", "dwell": 20}]},
		{"id": "ghost", "name": "Ghost", "train": "unit", "every_minutes": 5.0,
			"stops": [{"station": "Alpha"}, {"station": "Nowhere Town"}]},
		{"id": "wrong", "name": "Wrong", "train": "steam", "every_minutes": 5.0,
			"stops": [{"station": "Alpha"}, {"station": "Omega"}]},
	]
	var planned: int = sim.plan_services(services)
	_check(planned == 3 and sim.problems.size() == 2,
		"rail: services with a missing station or train type are skipped and explained (%d planned)" % planned)
	var plan: Dictionary = sim.plans[0]
	var total := float(plan["total"])
	_check(total > 3100.0 and plan["stops"].size() == 2 and float(plan["stops"][1]["s"]) == total,
		"rail: a plan joins its stops along the track")
	var head: PackedFloat64Array = sim.path_sample(plan, 0.0)
	var behind: PackedFloat64Array = sim.path_sample(plan, -50.0)
	_check(absf(head[0] - behind[0] - 50.0 * head[2]) < 0.01, "rail: the track is continued behind the start")
	var pace: PackedFloat64Array = sim.path_sample(plan, 1000.0)
	_check(pace[0] > head[0] + 900.0, "rail: positions along the plan run along the track")

	var run := func(target, seconds: float, clock0: float) -> Dictionary:
		var overlaps := 0
		var fastest := 0.0
		for tick in int(seconds / 0.5):
			target.step(0.5, clock0 + float(tick) * 0.5)
			var spans: Array = []
			for train in target.trains:
				fastest = maxf(fastest, train.v)
				for item: Array in target.footprint(train):
					spans.append([train.id, item[0], item[1], item[2]])
			for i in spans.size():
				for j in range(i + 1, spans.size()):
					if spans[i][0] != spans[j][0] and spans[i][1] == spans[j][1] \
							and spans[i][3] > spans[j][2] and spans[j][3] > spans[i][2]:
						overlaps += 1
		return {"overlaps": overlaps, "fastest": fastest}

	# Trains going the same way, and a branch service started by the game clock.
	var follow = Sim.new()
	follow.setup(network, sim.car_specs, sim.train_types)
	follow.plan_services([services[0], services[2]])
	follow.start_session(9.99 * 3600.0)  # Just before the 10:00 departure.
	var first_count: int = follow.trains.size()
	var outcome: Dictionary = run.call(follow, 1200.0, 9.99 * 3600.0)
	_check(first_count >= 1, "rail: trains already under way are placed at the start (%d)" % first_count)
	_check(outcome["overlaps"] == 0, "rail: following trains never share a stretch of track (%d)" % outcome["overlaps"])
	_check(follow.completed_count > 3, "rail: trains reach their last stop (%d did)" % follow.completed_count)
	_check(outcome["fastest"] <= 90.0 / 3.6 + 0.01 and outcome["fastest"] > 10.0,
		"rail: speeds stay within the train's limit (%.1f m/s)" % outcome["fastest"])

	# Level crossing lights: off with no train, on as a train comes, off again once it has passed.
	var lights = Sim.new()
	lights.setup(network, sim.car_specs, sim.train_types)
	lights.plan_services([{"id": "once", "name": "Once", "train": "unit", "departures": ["23:59"],
		"stops": [{"station": "Alpha", "dwell": 0}, {"station": "Omega", "dwell": 0}]}])
	_check(lights.crossing_track(0).size() == 2 and not lights.crossing_occupied(0, 22.0),
		"rail: crossing lights are off when no train is near")
	lights.spawn(lights.plans[0], 0.0)
	var was_on := false
	var went_off := false
	for tick in 800:
		lights.step(0.5, 0.0)
		var on: bool = lights.crossing_occupied(0, 22.0)
		if on:
			was_on = true
		elif was_on:
			went_off = true
	_check(was_on and went_off, "rail: crossing lights come on as a train approaches and go off after it passes")
	# Trains meeting head on, on one track: they must stop short and one is taken off.
	var opposed = Sim.new()
	opposed.setup(network, sim.car_specs, sim.train_types)
	opposed.plan_services([services[0], services[1]])
	opposed.start_session(0.0)
	var meeting: Dictionary = run.call(opposed, 1800.0, 0.0)
	_check(meeting["overlaps"] == 0, "rail: trains meeting head on stop short (%d overlaps)" % meeting["overlaps"])
	_check(opposed.withdrawn_count > 0, "rail: a stuck train is taken off the line (%d)" % opposed.withdrawn_count)
	_check(Downloader.query_for(-45.0, -44.0).contains("railway") and Downloader.query_for(-45.0, -44.0).contains("[bbox:"),
		"rail: the download query asks for railways in a band")
	return true


func _test_projection() -> bool:
	var projection = load("res://src/geo/nztm_projection.gd").new()
	# Reference values from an independent Redfearn-series calculation.
	var cases := [
		[-43.5309, 172.6365, 1570628.0673, 5180162.7441],
		[-43.545, 172.617, 1569059.6159, 5178589.7436],
		[-43.517, 172.657, 1572278.1680, 5181713.4929],
		[-36.8485, 174.7633, 1757209.2535, 5920482.8089],
	]
	for c in cases:
		var en: PackedFloat64Array = projection.forward(c[0], c[1])
		_check(absf(en[0] - c[2]) < 0.01 and absf(en[1] - c[3]) < 0.01,
			"NZTM forward %s, %s -> %.4f, %.4f" % [c[0], c[1], en[0], en[1]])
		var geo: PackedFloat64Array = projection.inverse(en[0], en[1])
		_check(absf(geo[0] - c[0]) < 0.0000001 and absf(geo[1] - c[1]) < 0.0000001,
			"NZTM inverse returns to %s, %s" % [c[0], c[1]])
	return true


func _test_world_frame() -> bool:
	var frame = load("res://src/geo/world_frame.gd").new(-43.5309, 172.6365)
	_check(frame.to_world(-43.5309, 172.6365).length() < 0.001, "origin maps to (0,0,0)")
	var north: Vector3 = frame.to_world(-43.5209, 172.6365)
	_check(north.distance_to(Vector3(-4.852, 0, -1110.587)) < 0.02, "north is -Z: %s" % north)
	var east: Vector3 = frame.to_world(-43.5309, 172.6465)
	_check(east.distance_to(Vector3(808.032, 0, -3.482)) < 0.02, "east is +X: %s" % east)
	var back: PackedFloat64Array = frame.to_geo(east)
	_check(absf(back[0] + 43.5309) < 0.000001 and absf(back[1] - 172.6465) < 0.000001,
		"world position converts back to latitude/longitude")
	return true


func _test_parser() -> bool:
	var parser = load("res://src/map/osm_json_parser.gd")
	var result: Dictionary = parser.parse(SAMPLE)
	_check(result["data"] != null, "sample parses: %s" % result["error"])
	var data = result["data"]
	_check(data.roads.size() == 1 and data.water.size() == 1, "footway excluded, river kept")
	_check(data.roads[0]["name"] == "Test Road" and data.roads[0]["node_ids"][1] == 11,
		"road name and node ids kept")
	_check(parser.parse("not json")["data"] == null, "invalid JSON rejected")
	_check(parser.parse("{\"elements\":[]}")["data"] == null, "empty data rejected")
	var timed_out := "{\"remark\":\"runtime error: timed out\",\"elements\":[]}"
	_check(parser.parse(timed_out)["error"].contains("timed out"), "server error reported")
	return true


func _test_budget() -> bool:
	var budget_script = load("res://src/map/request_budget.gd")
	var usage := TEMP + "/usage.json"
	var approvals := TEMP + "/approvals.cfg"
	DirAccess.remove_absolute(usage)
	DirAccess.remove_absolute(approvals)
	var budget = budget_script.new(usage, approvals)
	var limits := {"max_requests_per_day": 2, "max_megabytes_per_day": 1,
		"min_seconds_between_requests": 0}
	_check(budget.refusal_reason("free", limits, false) == "", "free request allowed")
	_check(budget.refusal_reason("paid", limits, true) != "", "paid provider blocked")
	budget.record_request("free")
	budget.record_request("free")
	_check(budget.refusal_reason("free", limits, false).contains("request limit"),
		"daily request limit enforced")
	_check(budget_script.new(usage, approvals).refusal_reason("free", limits, false) != "",
		"limit survives restart")
	budget.record_bytes("big", 2 * 1048576)
	_check(budget.refusal_reason("big", limits, false).contains("download limit"),
		"daily size limit enforced")
	budget.record_request("slow")
	var spaced := limits.duplicate()
	spaced["min_seconds_between_requests"] = 60
	_check(budget.refusal_reason("slow", spaced, false).contains("wait"), "request spacing enforced")
	var seconds: int = budget.seconds_until_allowed("slow", spaced)
	_check(seconds > 50 and seconds <= 60, "waiting time is known: %d s" % seconds)
	_check(budget.seconds_until_allowed("slow", limits) == 0, "no wait without spacing")
	var provider_script = load("res://src/map/osm_overpass_provider.gd")
	_check(provider_script.http_problem(504).contains("busy"), "a busy server is explained")
	var cfg := ConfigFile.new()
	cfg.set_value("paid", "approved", true)
	cfg.save(approvals)
	_check(budget.refusal_reason("paid", limits, true) == "", "explicit approval is honoured")
	_check(budget.refusal_reason("paid", {}, true) != "", "approval without limits is blocked")
	_write(usage, "damaged")
	_check(budget.refusal_reason("free", limits, false) != "", "damaged usage file blocks requests")
	return true


func _test_secrets() -> bool:
	var store = load("res://src/map/secret_store.gd")
	var path := TEMP + "/secrets.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("keys", "NZD_SELFTEST_KEY", "dummy")
	cfg.save(path)
	_check(store.get_secret("NZD_SELFTEST_KEY", path) == "dummy", "key read from user file")
	_check(store.get_secret("NZD_SELFTEST_MISSING", path) == "", "missing key is empty")
	return true


func _test_config_and_provider() -> bool:
	var loaded: Dictionary = load("res://src/map/config_loader.gd").load_config()
	_check(loaded["error"] == "", "map_config.json is valid: %s" % loaded["error"])
	var registry = load("res://src/map/provider_registry.gd")
	var budget = load("res://src/map/request_budget.gd").new(
		TEMP + "/provider_usage.json", TEMP + "/approvals.cfg")
	_check(registry.create({"provider": "nope"}, budget) == null, "unknown provider rejected")
	var config: Dictionary = loaded["config"].duplicate(true)
	config["region"]["id"] = TEMP_REGION
	var provider = registry.create(config, budget)
	add_child(provider)
	_check(not provider.is_paid(), "OpenStreetMap provider is free")
	_check(provider.manual_query().contains("-43.545000,172.617000,-43.517000,172.657000"),
		"query uses configured bounds")
	_check(provider._save_cache("old") and provider._save_cache(SAMPLE),
		"cache can be written and replaced")
	provider.map_loaded.connect(func(data, _source) -> void: _loaded_data = data)
	provider.load_local()
	_check(_loaded_data != null and _loaded_data.roads.size() == 1, "cached data loads")
	var saved: Dictionary = provider.read_saved_region()
	_check(saved["error"] == "" and saved["root"]["elements"].size() == 3
		and saved["bounds"].size() == 4, "saved region can be split into map cells")
	var messages: Array[String] = []
	provider.load_failed.connect(func(message) -> void: messages.append(message))
	provider.settings = {"endpoint": "http://example.invalid"}
	provider.download()
	_check(messages.size() == 1 and messages[0].contains("https"), "insecure endpoint refused")
	provider.queue_free()
	return true


func _test_renderer() -> bool:
	var frame = load("res://src/geo/world_frame.gd").new(-43.5309, 172.6365)
	var data = load("res://src/map/osm_json_parser.gd").parse(SAMPLE)["data"]
	var renderer = load("res://src/view/map_renderer.gd").new()
	add_child(renderer)
	renderer.show_map(data, frame)
	var mesh_node: MeshInstance3D = renderer.get_child(0)
	_check(mesh_node.mesh != null and mesh_node.mesh.get_surface_count() == 1, "map mesh built")
	_check(absf(renderer.road_length_km - 0.0808) < 0.001,
		"road length is %.4f km" % renderer.road_length_km)
	_check(renderer.road_name_near(Vector2(40, 0)) == "Test Road", "road found under cursor")
	_check(renderer.road_name_near(Vector2(40, 500)) == "", "no road far away")
	renderer.queue_free()
	return true


func _test_main_scene() -> bool:
	var scene = load("res://scenes/main.tscn")
	_check(scene != null and scene.can_instantiate(), "main scene loads")
	return true


## Fences, cars, cafe tables and bus stops on a made-up street with twenty houses.
func _test_street_life() -> bool:
	var frame := FlatFrame.new()
	var data = load("res://src/map/map_data.gd").new()
	# One street running east, 500 m down the cell.
	data.roads.append(_road("residential", [1, 2], [Vector2(0, 500), Vector2(1000, 500)]))
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build(data.roads, frame)
	var terrain = load("res://src/terrain/height_grid.gd").new()
	terrain.setup(null, Callable())
	var outlines: Array = []
	for i in 20:
		var x := 20.0 + i * 45.0
		var outline := PackedVector2Array([Vector2(x, 515), Vector2(x + 10, 515),
			Vector2(x + 10, 525), Vector2(x, 525)])
		outlines.append([outline, Vector2(x + 5, 520), {"id": 100 + i, "tags": {"building": "house"}}])
	data.stops.append({"id": 5, "lat": 495.0, "lon": 300.0, "tags": {"shelter": "yes"}})
	data.shops.append({"id": 9, "lat": 520.0, "lon": 700.0, "amenity": "cafe", "shop": "",
		"seating": "yes"})
	data.parking.append({"id": 7, "tags": {}, "coords": PackedFloat64Array(
		[540, 100, 540, 160, 570, 160, 570, 100])})
	var inside := Rect2(0.0, 0.0, 1000.0, 1000.0)

	var street = load("res://src/street/street_planner.gd").new()
	street.setup(graph.ways, outlines, terrain, inside)
	street.plan_stops(data, frame)
	var fences = load("res://src/fences/fence_planner.gd").new()
	fences.keep_clear = street.stop_spots
	fences.plan(graph.ways, outlines, terrain, inside)
	street.plan_seating(data, frame)
	street.plan_litter(data, frame)
	street.plan_driveways(fences.driveways)
	street.plan_car_parks(data.parking, frame)

	_check(not fences.driveways.is_empty(), "houses get driveways")
	_check(not street.cars.is_empty(), "cars are left in driveways and car parks")
	var off_road := true
	for car in street.cars:
		var placed: Transform3D = car[1]
		off_road = off_road and absf(placed.origin.z - 500.0) > 5.5
	_check(off_road, "no car stands on the road")
	var found: Dictionary = {}
	for item in street.items:
		found[item[0]] = true
	_check(found.has("bus_pole") and found.has("bus_shelter"), "the bus stop has a sign and shelter")
	_check(found.has("cafe_table") and found.has("cafe_chair"), "the cafe has tables outside")
	var meshes: Dictionary = load("res://src/street/street_library.gd").load_meshes()
	_check(not meshes.is_empty(), "street models load")
	var nature = load("res://src/nature/overgrowth_planner.gd").new()
	nature.plan(graph.ways, terrain, inside)
	_check(nature.count > 100, "grass and leaves grow along the street")
	var lanes_clear := true
	for key in nature.groups:
		for placed in nature.groups[key]:
			lanes_clear = lanes_clear and absf(placed.origin.z - 500.0) > 4.0
	_check(lanes_clear, "the driving lanes stay clear")
	_check(load("res://src/nature/overgrowth_meshes.gd").make().size() == 4, "grass and shrub shapes are made")
	# Field grass: with no ground to land on, none is planted and nothing breaks; the world
	# moving shifts it along with the world.
	var field = load("res://src/nature/grass_field.gd").new()
	add_child(field)
	field.tuft = load("res://src/nature/overgrowth_meshes.gd").make()["tuft"]
	field.follow(Vector3(10.0, 0.0, 10.0))
	field._physics_process(0.016)
	_check(field._planted.is_empty(), "no grass is planted where there is no ground")
	_check(field._multi != null and field._multi.instance_count == field.MAX_TUFTS, "the field has room for its tufts")
	field.shifted(Vector3(200.0, 0.0, 0.0))
	_check(is_equal_approx(field.position.x, -200.0), "field grass moves with the world")
	field.queue_free()
	var names: Array = []
	for uniform in (load("res://src/nature/overgrowth.gdshader") as Shader).get_shader_uniform_list():
		names.append(uniform["name"])
	_check(names.has("wind") and names.has("wind_direction"), "the grass shader follows the wind")
	var windy: Dictionary = {}
	for uniform in (load("res://src/vegetation/tree.gdshader") as Shader).get_shader_uniform_list():
		windy[uniform["name"]] = true
	_check(windy.has("wind") and windy.has("wind_direction"), "the trees follow the wind")
	return true


## Neighbouring houses are fenced from each other; their front yards stay mostly open.
## The GPS turns the map so that ahead is up.
func _test_fences_and_gps() -> bool:
	var frame := FlatFrame.new()
	var roads: Array = [_road("residential", [1, 2], [Vector2(0, 500), Vector2(400, 500)])]
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build(roads, frame)
	var terrain = load("res://src/terrain/height_grid.gd").new()
	terrain.setup(null, Callable())
	var outlines: Array = []
	for i in 10:
		var x := 40.0 + i * 20.0
		var outline := PackedVector2Array([Vector2(x, 515), Vector2(x + 10, 515),
			Vector2(x + 10, 527), Vector2(x, 527)])
		outlines.append([outline, Vector2(x + 5, 521), {"id": 200 + i, "tags": {"building": "house"}}])
	var fences = load("res://src/fences/fence_planner.gd").new()
	fences.plan(graph.ways, outlines, terrain, Rect2(0.0, 0.0, 1000.0, 1000.0))
	_check(fences.boundary_count > 20, "fences stand between and behind houses")
	_check(fences.front_count < 25, "most front yards are open")
	var behind := true
	for key in fences.groups:
		var points: PackedVector3Array = fences.groups[key]["vertices"]
		var paints: PackedColorArray = fences.groups[key]["colors"]
		for i in points.size():
			if paints[i].a > 0.9:
				behind = behind and points[i].z >= 514.9
	_check(behind, "tall fences start at the front of the houses")

	var map = load("res://src/gps/gps_map.gd")
	var ahead: Vector2 = map.to_screen(Vector2(0, -50), Vector2.ZERO, Vector2(0, -1), 1.0)
	var right: Vector2 = map.to_screen(Vector2(50, 0), Vector2.ZERO, Vector2(0, -1), 1.0)
	_check(ahead.is_equal_approx(map.ANCHOR + Vector2(0, -50)), "GPS shows ahead as up")
	_check(right.is_equal_approx(map.ANCHOR + Vector2(50, 0)), "GPS shows right as right")
	_check(map.compass_point(Vector2(1, 0), Vector2(0, -1)) == "E", "GPS compass")
	_check(map.nearest_town(-43.5309, 172.6365) == "Christchurch", "GPS knows the nearest town")
	var unit = load("res://src/gps/gps_unit.gd")
	_check(unit != null and unit.can_instantiate(), "GPS unit loads")
	return true


## A modern house faces its street with a garage and driveway. Medians, a zebra's
## beacons and a town distance sign are placed on test roads.
func _test_modern_house_and_roads() -> bool:
	var frame := FlatFrame.new()
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build([_road("residential", [1, 2], [Vector2(0, 500), Vector2(200, 500)])], frame)
	var builder = load("res://src/buildings/building_builder.gd").new()
	builder.set_roads(graph.ways)
	var outline := PackedVector2Array([Vector2(50, 515), Vector2(66, 515), Vector2(66, 525),
		Vector2(50, 525)])
	var level := func(_point: Vector2) -> float: return 0.0
	builder.add(outline, {"building": "house"}, 5, level, true)
	_check(builder.modern_ids.has(5), "modern house is built")
	_check(builder.driveways.size() == 1, "modern house has a driveway")
	if builder.driveways.size() == 1:
		var gate: Vector2 = builder.driveways[0][0]
		_check(gate.y > 500.0 and gate.y < 515.0, "driveway runs from the house to the street")
	var brick := false
	var glass := false
	for color in builder.colors:
		brick = brick or absf(color.a - 0.75) < 0.01
		glass = glass or absf(color.a - 0.25) < 0.01
	_check(brick and glass, "modern house has brick walls and windows")

	var data = load("res://src/map/map_data.gd").new()
	data.signs.append({"id": 2, "kind": "crossing", "lat": 500.0, "lon": 100.0,
		"tags": {"highway": "crossing", "crossing": "zebra"}})
	var roads: Array = [
		_road("primary", [1, 2, 3, 4], [Vector2(0, 500), Vector2(100, 500), Vector2(200, 500),
			Vector2(400, 500)]),
		_road("residential", [3, 5], [Vector2(200, 500), Vector2(200, 600)])]
	var crossed = load("res://src/roads/road_graph.gd").new()
	crossed.build(roads, frame)
	var terrain = load("res://src/terrain/height_grid.gd").new()
	terrain.setup(null, Callable())
	var geo := func(point: Vector2) -> PackedFloat64Array:
		return PackedFloat64Array([-43.3113 - point.y / 111320.0,
			172.5793 + point.x / 81000.0])
	var extras = load("res://src/roads/road_extras.gd").new()
	extras.plan(data, crossed, frame, terrain, Rect2(0.0, 0.0, 1000.0, 1000.0), geo)
	_check(extras.crossings == 1, "zebra crossing gets its beacons")
	_check(extras.islands > 0 and not extras.road.is_empty(), "raised medians are built")
	var towns := "\n".join(extras.towns_ahead(Vector2.ZERO, Vector2(0, 1)))
	_check(towns.contains("Christchurch  25 km"), "distance sign names Christchurch")
	return true


## The house chosen with M: it faces the viewer, and its driveway runs to the street.
func _test_photo_house() -> bool:
	var frame := FlatFrame.new()
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build([_road("residential", [1, 2], [Vector2(0, 500), Vector2(200, 500)])], frame)
	var builder = load("res://src/buildings/building_builder.gd").new()
	builder.set_roads(graph.ways)
	var outline := PackedVector2Array([Vector2(50, 515), Vector2(68, 515), Vector2(68, 526),
		Vector2(50, 526)])
	var level := func(_point: Vector2) -> float: return 0.0
	builder.add(outline, {"building": "house"}, 9, level, false, Vector2(59, 500))
	_check(builder.modern_ids.has(9), "photo house is built")
	_check(builder.driveways.size() == 1, "photo house has a driveway")
	if builder.driveways.size() == 1:
		var gate: Vector2 = builder.driveways[0][0]
		_check(gate.y > 500.0 and gate.y < 515.0, "photo house driveway faces the viewer")
	_check(builder.entrances.size() == 1, "the photo house has a front doorway that can be walked through")
	if builder.entrances.size() == 1:
		var door: Dictionary = builder.entrances[0]
		var rooms = load("res://src/buildings/house_interior.gd").new().create(door, level,
			StandardMaterial3D.new())
		_check(rooms != null and rooms.get_meta("leaf", null) != null, "the photo house has rooms and a door")
		if rooms != null:
			rooms.free()
	return true


## Climbing into and out of the car: the person ends in the seat (or at the door), ducking on the
## way, in about a second.
func _test_car_entry() -> bool:
	var car := Node3D.new()
	add_child(car)
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar last_feet := Vector3.ZERO\nvar last_head := 0.0\n" \
		+ "var min_head := 99.0\nfunc current_yaw():\n\treturn 0.0\nfunc current_pitch():\n\treturn 0.0\n" \
		+ "func animate(_delta, feet, _yaw, _body, _pitch, head, _speed):\n\tglobal_position = feet\n" \
		+ "\tlast_feet = feet\n\tlast_head = head\n\tmin_head = minf(min_head, head)\n"
	fake.reload()
	var walker = fake.new()
	add_child(walker)
	walker.global_position = Vector3(2.5, 0.0, 0.0)
	var eye := Vector3(0.37, 0.62, 0.15)
	var door := Vector3(1.5, -0.5, 0.15)
	var entry = load("res://src/character/car_entry.gd").new()
	entry.start(true, car, walker, 1.0, eye.x, door, eye)
	var steps := 0
	while entry.update(1.0 / 60.0) and steps < 400:
		steps += 1
	var seat: Vector3 = car.to_global(Vector3(eye.x, eye.y - 1.18, eye.z))
	_check(not entry.active and steps > 165 and steps < 195, "climbing in takes about three seconds: %d steps" % steps)
	_check(walker.last_feet.distance_to(seat) < 0.01, "the person ends in the seat")
	_check(absf(walker.last_head - 1.18) < 0.001 and walker.min_head < 1.3, "the head ducks, then ends at sitting height")
	entry.start(false, car, walker, 1.0, eye.x, door, eye)
	steps = 0
	while entry.update(1.0 / 60.0) and steps < 400:
		steps += 1
	_check(walker.last_feet.distance_to(door) < 0.01 and absf(walker.last_head - 1.62) < 0.001,
		"climbing out ends standing at the door")
	_check(entry.door_amount(0.0) == 0.0 and entry.door_amount(0.5) > 0.99 and entry.door_amount(1.0) < 0.01,
		"the door is shut, open while climbing out, then shut again")
	# Getting in reaches for the handle before the door opens, and lets go once it has swung away.
	entry.kind = "in"
	_check(entry.reach_amount(0.05) == 0.0 and entry.reach_amount(0.3) > 0.99 and entry.reach_amount(0.6) == 0.0,
		"the arm reaches for the handle, holds it, then lets go")
	_check(entry.door_amount(0.27) == 0.0 and entry.door_amount(0.6) > 0.99,
		"the door only starts to open once the hand is on the handle")
	var person = load("res://src/character/humanoid.gd").new()
	add_child(person)
	var handle_point: Vector3 = person.to_global(Vector3(0.35, 1.1, -0.35))
	person.pose_walk(0.0, 0.016)
	person.reach_for(handle_point, 1.0)
	var hand: Vector3 = person._fore[1].to_global(Vector3(0.0, -0.27, 0.0))
	_check(hand.distance_to(handle_point) < 0.03, "a reaching hand ends on the handle: %.3f m away" % hand.distance_to(handle_point))
	person.pose_walk(0.0, 0.016)
	person.reach_for(handle_point, 0.0)
	_check(absf(person.torso.basis.get_euler().x) < 0.01, "the body straightens once the reach is over")
	person.queue_free()
	# The person walks with a gait that eases in, swings arms against legs and twists the body.
	var walker_model = load("res://src/character/humanoid.gd").new()
	add_child(walker_model)
	walker_model.pose_walk(1.4, 0.016)
	var first_step: float = absf(walker_model._thigh[0].basis.get_euler().x)
	for frame in 60:
		walker_model.pose_walk(1.4, 0.016)
	_check(first_step < 0.2, "the first step is gentle: %.2f rad" % first_step)
	var arm_swing: float = walker_model._upper[0].basis.get_euler().x
	var leg_swing: float = walker_model._thigh[0].basis.get_euler().x
	_check(arm_swing * leg_swing <= 0.0, "an arm swings against the leg on its side")
	_check(absf(walker_model.hips.basis.get_euler().y) > 0.001 or absf(walker_model.torso.basis.get_euler().y) > 0.001,
		"the hips and shoulders twist while walking")
	walker_model.queue_free()
	# A driver leans into a left turn (away from it, to the right), and rocks forward when braking.
	var driver = load("res://src/character/humanoid.gd").new()
	add_child(driver)
	var seat_hands: Array[Vector3] = [Vector3(-0.2, 1.0, -0.4), Vector3(0.2, 1.0, -0.4)]
	var seat_feet: Array[Vector3] = [Vector3(-0.1, 0.4, -0.7), Vector3(0.1, 0.4, -0.7)]
	driver.sit(Vector3(0.0, 0.1, 0.0), seat_hands, seat_feet)
	for frame in 90:
		driver.drive(0.3, 12.0, 0.016)
	_check(driver.torso.basis.y.x > 0.001, "the driver leans to the right in a left turn")
	_check(driver.head.basis.get_euler().y > 0.05, "the driver looks into a left turn")
	var upright: float = driver.torso.basis.get_euler().x
	for frame in 30:
		driver.drive(0.0, 12.0 - frame * 0.4, 0.016)
	_check(driver.torso.basis.get_euler().x < upright, "the driver rocks forward when the car brakes")
	driver.queue_free()
	# A door built on a box-shaped body opens outward and shuts again.
	var body := MeshInstance3D.new()
	body.name = "BODY_shell_2"
	var box := BoxMesh.new()
	box.size = Vector3(1.7, 1.0, 4.0)
	body.mesh = box
	car.add_child(body)
	var doors = load("res://src/vehicle/car_doors.gd").new()
	car.add_child(doors)
	doors.build(car, 0.15)
	_check(doors.built, "doors are built on the body")
	doors.set_open(1.0, 1.0)
	var hinge: Node3D = doors._hinges[1.0]
	_check(hinge.rotation.y > 1.0 and absf(hinge.position.x - 0.85) < 0.05, "the right door hinges on the body's side and swings outward")
	var tip: Vector3 = hinge.to_global(Vector3(0, 0, 1.0))
	_check(tip.x > 1.5, "an open right door's rear edge is out beside the car: x %.2f" % tip.x)
	doors.close_all()
	_check(absf(hinge.rotation.y) < 0.001, "close_all shuts the door")
	_check(not doors._gaps[1.0].visible, "no doorway shows round a shut door")
	doors.set_open(-1.0, 1.0)
	_check(doors._hinges[-1.0].rotation.y < -1.0, "the left door swings the other way")
	car.queue_free()
	walker.queue_free()
	return true


## The side windows are cut out of the glass and slide down into the doors.
## The tyre model, the engine and gearbox, and the controller vibration, without a car.
func _test_drift_physics() -> bool:
	var tyre = load("res://src/vehicle/tyre_model.gd")
	var load_force := 4000.0
	var peak: Vector2 = tyre.combined(load_force, 0.0, -0.14, 1.0, 0.12, 0.14, 0.86)
	_check(absf(peak.y - load_force) < 5.0 and absf(peak.x) < 1.0, "a tyre at its peak slip angle gives all its grip sideways: %s" % peak)
	var sliding: Vector2 = tyre.combined(load_force, 0.0, -0.5, 1.0, 0.12, 0.14, 0.86)
	_check(sliding.y > load_force * 0.8 and sliding.y < load_force * 0.9, "a sliding tyre keeps a little less grip than at its peak: %.0f" % sliding.y)
	var spinning: Vector2 = tyre.combined(load_force, 0.6, -0.3, 1.0, 0.12, 0.14, 0.86)
	_check(absf(spinning.y) < absf(sliding.y) and spinning.x > 0.0, "wheel spin takes sideways grip away")
	_check(tyre.combined(load_force, 0.0, 0.0, 1.0, 0.12, 0.14, 0.86) == Vector2.ZERO, "no slip means no force")

	var drive = load("res://src/vehicle/drivetrain.gd").new()
	drive.setup(130000.0, {"gears": [3.3, 1.95, 1.36, 1.0, 0.76], "final": 4.1, "idle": 900.0,
		"limit": 7400.0, "shift": 6400.0, "reverse": 3.4})
	var best := 0.0
	for rpm in range(1000, 7401, 200):
		best = maxf(best, drive.curve(float(rpm)) * float(rpm) * TAU / 60.0)
	_check(absf(best - 130000.0) < 4000.0, "the engine makes its rated power: %.0f W" % best)
	# Pulling away in first: the clutch slips and the wheels get a big push.
	var out: Dictionary = {}
	for i in 30:
		out = drive.step(1.0, 2.0, false, 0.0, false, 1.0 / 120.0)
	_check(float(out["torque"]) > 2000.0, "first gear pulls hard at the wheels: %.0f Nm" % float(out["torque"]))
	# Cruising: wheels and engine locked together, shifted into a taller gear.
	var cruise = load("res://src/vehicle/drivetrain.gd").new()
	cruise.setup(130000.0, {"gears": [3.3, 1.95, 1.36, 1.0, 0.76], "final": 4.1, "idle": 900.0,
		"limit": 7400.0, "shift": 6400.0, "reverse": 3.4})
	for i in 240:
		cruise.step(0.3, 100.0, false, 0.0, false, 1.0 / 120.0)
	_check(cruise.gear >= 3 and cruise.locked and cruise.rpm > 1500.0 and cruise.rpm < 6400.0, "the gearbox shifts up at speed (gear %d at %.0f rpm)" % [cruise.gear, cruise.rpm])
	# A clutch kick: the clutch in with the engine revving, then let go.
	var kick = load("res://src/vehicle/drivetrain.gd").new()
	kick.setup(130000.0, {"gears": [3.3, 1.95, 1.36, 1.0, 0.76], "final": 4.1, "idle": 900.0,
		"limit": 7400.0, "shift": 6400.0, "reverse": 3.4})
	for i in 150:
		kick.step(1.0, 30.0, false, 1.0, false, 1.0 / 120.0)
	var revved: float = kick.rpm
	var burst: Dictionary = kick.step(1.0, 30.0, false, 0.0, false, 1.0 / 120.0)
	_check(revved > 5500.0 and float(burst["torque"]) > 1500.0, "a clutch kick sends a burst of torque to the wheels: %.0f rpm, %.0f Nm" % [revved, float(burst["torque"])])
	var held = load("res://src/vehicle/drivetrain.gd").new()
	held.setup(130000.0, {"gears": [3.3, 1.95, 1.36, 1.0, 0.76], "final": 4.1, "idle": 900.0,
		"limit": 7400.0, "shift": 6400.0, "reverse": 3.4})
	_check(float(held.step(1.0, 30.0, false, 1.0, false, 1.0 / 120.0)["torque"]) == 0.0, "with the clutch pressed no torque reaches the wheels")

	var feel = load("res://src/input/force_feedback.gd")
	var calm: Vector2 = feel.motors({"front_slip": 0.2, "rear_slip": 0.2}, 20.0, false, 0.0, 0.0)
	var drifting: Vector2 = feel.motors({"front_slip": 0.5, "rear_slip": 3.0, "drift_angle": 0.5}, 20.0, false, 0.0, 0.0)
	_check(drifting.x > calm.x + 0.3 and drifting.y > calm.y, "a slide buzzes the controller more than gripping tyres")
	var parked: Vector2 = feel.motors({"front_slip": 0.0, "rear_slip": 0.0}, 0.0, false, 0.0, 0.0)
	_check(parked.x < 0.01 and parked.y < 0.01, "a parked car does not vibrate the controller")
	var smooth: Vector2 = feel.motors({}, 20.0, false, 0.0, 0.0)
	var kerb_hit: Vector2 = feel.motors({"kerb": 1.0}, 20.0, false, 0.0, 0.0)
	_check(kerb_hit.y > smooth.y + 0.4, "hitting a kerb gives a hard hit in the heavy motor")
	var rough: Vector2 = feel.motors({"road": 0.8}, 20.0, false, 0.1, 0.0)
	_check(rough.x > smooth.x + 0.1, "a rough road adds texture to the light motor")
	var stopping: Vector2 = feel.motors({"abs": 1.0}, 20.0, false, 0.02, 0.0)
	_check(stopping.y > 0.3, "braking at the limit pulses the controller")
	var config: Dictionary = feel.DEFAULTS.duplicate()
	config["kerb"] = 0.0
	_check(feel.motors({"kerb": 1.0}, 20.0, false, 0.0, 0.0, config).y < kerb_hit.y, "the kerb slider turns the kerb effect down")
	config = feel.DEFAULTS.duplicate()
	config["gain"] = 0.0
	var off: Vector2 = feel.motors({"front_slip": 3.0, "kerb": 1.0}, 20.0, false, 0.0, 1.0, config)
	_check(off.x == 0.0 and off.y == 0.0, "gain at zero turns all vibration off")
	config = feel.DEFAULTS.duplicate()
	config["min_force"] = 0.3
	_check(feel.motors({"front_slip": 1.6}, 20.0, false, 0.0, 0.0, config).x >= 0.3, "minimum force lifts weak effects so the motor turns")
	var crawl: Vector2 = feel.motors({"kerb": 1.0}, 0.5, false, 0.0, 0.0)
	_check(crawl.y < kerb_hit.y, "effects are reduced at walking pace")
	return true


func _test_car_windows() -> bool:
	var car := Node3D.new()
	add_child(car)
	var glass := MeshInstance3D.new()
	glass.name = "GLASS_2"
	var vertices := PackedVector3Array([
		# Right side window (faces +x), left side window (faces -x), windscreen (faces -z).
		Vector3(0.7, 0.9, -0.5), Vector3(0.7, 1.3, -0.5), Vector3(0.7, 0.9, 0.5),
		Vector3(-0.7, 0.9, -0.5), Vector3(-0.7, 0.9, 0.5), Vector3(-0.7, 1.3, -0.5),
		Vector3(-0.6, 0.9, -1.0), Vector3(0.6, 0.9, -1.0), Vector3(0.0, 1.3, -1.0)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	glass.mesh = mesh
	car.add_child(glass)
	var windows = load("res://src/vehicle/car_windows.gd").new()
	car.add_child(windows)
	var made: int = windows.build(car)
	_check(made == 2, "both side windows are cut out of the glass: %d panes" % made)
	_check(glass.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() == 3, "the windscreen stays in the glass")
	var side_glass := (car.get_node("SideWindowR") as MeshInstance3D).mesh.surface_get_material(0) as StandardMaterial3D
	var screen_glass := glass.mesh.surface_get_material(0) as StandardMaterial3D
	_check(side_glass != null and screen_glass != null and side_glass.albedo_color.a > screen_glass.albedo_color.a + 0.3
		and side_glass.albedo_color.v < 0.1, "side windows are tinted dark, the windscreen only lightly")
	var pane: MeshInstance3D = car.get_node("SideWindowR")
	windows.amount = 1.0
	windows.apply()
	_check(pane.position.y < -0.05 and not pane.visible and absf(pane.scale.y - 1.0) < 0.001, "a lowered window has slid down out of sight without squashing")
	windows.amount = 0.5
	windows.apply()
	_check(pane.position.y < -0.01 and pane.position.y > -0.6 and pane.visible and absf(pane.scale.y - 1.0) < 0.001, "half way down it has moved half way, full size")
	windows.amount = 0.0
	windows.apply()
	_check(pane.visible and absf(pane.position.y) < 0.001, "and comes back up")
	_check(windows.toggle() and windows.down and not windows.toggle(), "toggle goes down, then up")
	car.queue_free()
	# A car with its glass listed in car_data draws windows from that list.
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar car_data := {\"window_glass\": {\"right\": [[[0.7, 0.3, 0.5], [0.6, 0.7, 0.0], [0.7, 0.3, -0.5]]], \"front\": [[[0.5, 0.4, -1.0], [-0.5, 0.4, -1.0], [0.0, 0.7, -0.5]]]}}\n"
	fake.reload()
	var listed = fake.new()
	add_child(listed)
	var listed_windows = load("res://src/vehicle/car_windows.gd").new()
	listed.add_child(listed_windows)
	_check(listed_windows.build(listed) == 1, "windows are drawn from the glass listed in car_data.json")
	_check(listed.has_node("WindowFront") and listed.has_node("WindowRight"), "windscreen and side window exist")
	var listed_pane: MeshInstance3D = listed.get_node("WindowRight")
	_check(listed_pane.mesh.surface_get_material(0).cull_mode == BaseMaterial3D.CULL_DISABLED, "the glass shows from inside and out")
	listed_windows.amount = 0.5
	listed_windows.apply()
	var cutter := listed_pane.material_override as ShaderMaterial
	_check(cutter != null and float(cutter.get_shader_parameter("drop")) > 0.0, "a sinking window has its lower part cut away at the door slot")
	listed.queue_free()
	return true


## A sharp crest in the hill data is rounded off under a road, not laid on as a ridge.
func _test_road_crest() -> bool:
	var fake := GDScript.new()
	fake.source_code = "extends RefCounted\nfunc height(lat, lon):\n\treturn 20.0 - 0.05 * absf(lat)\n"
	fake.reload()
	var terrain = load("res://src/terrain/height_grid.gd").new()
	# Hill height 20 m with a crest along z = 500: it falls 5 cm for each metre either side.
	terrain.setup(fake.new(), func(p: Vector2) -> Array: return [p.y - 500.0, p.x])
	terrain.add_roads([{"width": 7.0,
		"points": PackedVector2Array([Vector2(300, 100), Vector2(300, 900)])}])
	var crest: float = terrain.road_height(Vector2(300, 500))
	_check(crest < 19.5 and crest > 17.5, "a road rounds off a crest in the hills: %.2f m instead of 20" % crest)
	var slope: float = terrain.road_height(Vector2(300, 300))
	_check(absf(slope - 10.0) < 0.2, "a steady slope is not changed by the rounding: %.2f m" % slope)
	return true


## Roundabouts are level, roads end at the ground's own height, and only tunnel mouths open buildings.
func _test_level_roads() -> bool:
	var fake := GDScript.new()
	fake.source_code = "extends RefCounted\nfunc height(lat, lon):\n\treturn 20.0 + 0.1 * lat + 0.5 * sin(lat * 0.2)\n"
	fake.reload()
	var terrain = load("res://src/terrain/height_grid.gd").new()
	terrain.setup(fake.new(), func(p: Vector2) -> Array: return [p.y, p.x])
	var ring := PackedVector2Array()
	for k in 17:
		var turn := TAU * float(k) / 16.0
		ring.append(Vector2(300.0 + 15.0 * cos(turn), 500.0 + 15.0 * sin(turn)))
	terrain.add_roads([
		{"width": 7.0, "points": ring, "tags": {"junction": "roundabout"}},
		{"width": 7.0, "points": PackedVector2Array([Vector2(300, 100), Vector2(300, 485)])}])
	var low := INF
	var high := -INF
	for point in ring:
		var h: float = terrain.road_height(point)
		low = minf(low, h)
		high = maxf(high, h)
	_check(high - low < 0.25, "a roundabout is level: %.2f m between its highest and lowest" % (high - low))
	var joined: float = terrain.road_height(Vector2(300, 485))
	_check(absf(joined - terrain.road_height(Vector2(300, 500))) < 1.0,
		"the road meets the roundabout at its height")
	# A road ending on a slope keeps the ground's own height at its end.
	var ending = load("res://src/terrain/height_grid.gd").new()
	ending.setup(fake.new(), func(p: Vector2) -> Array: return [p.y, p.x])
	ending.add_roads([{"width": 7.0, "points": PackedVector2Array([Vector2(300, 100), Vector2(300, 400)])}])
	var expect := 20.0 + 0.1 * 400.0 + 0.5 * sin(400.0 * 0.2)
	_check(absf(ending.road_height(Vector2(300, 400)) - expect) < 1.0,
		"a road keeps the ground's height at its end: %.2f m, ground %.2f" % [ending.road_height(Vector2(300, 400)), expect])
	var lumpy := GDScript.new()
	lumpy.source_code = "extends RefCounted\nfunc height(lat, lon):\n\treturn 30.0 + 4.0 * sin(lon * 0.045) + 3.0 * sin(lat * 0.06)\n"
	lumpy.reload()
	var meet = load("res://src/terrain/height_grid.gd").new()
	meet.setup(lumpy.new(), func(p: Vector2) -> Array: return [p.y, p.x])
	meet.add_roads([
		{"width": 7.0, "points": PackedVector2Array([Vector2(100, 500), Vector2(300, 500), Vector2(500, 500)])},
		{"width": 7.0, "points": PackedVector2Array([Vector2(300, 500), Vector2(300, 900)])}])
	var along_main: float = meet.road_height(Vector2(306, 500))
	var along_side: float = meet.road_height(Vector2(300, 506))
	_check(absf(along_main - along_side) < 0.6,
		"roads that meet are at one height there: %.2f m and %.2f m" % [along_main, along_side])
	var wall := GDScript.new()
	wall.source_code = "extends RefCounted\nfunc height(lat, lon):\n\treturn 5.0 + 0.5 * lat\n"
	wall.reload()
	var steep = load("res://src/terrain/height_grid.gd").new()
	steep.setup(wall.new(), func(p: Vector2) -> Array: return [p.y, p.x])
	steep.add_roads([{"width": 7.0, "points": PackedVector2Array([Vector2(300, 100), Vector2(300, 700)])}])
	var worst := 0.0
	for z in range(200, 600, 10):
		worst = maxf(worst, absf(steep.road_height(Vector2(300, z + 10)) - steep.road_height(Vector2(300, z))) / 10.0)
	_check(worst < 0.18, "a road on a 50 percent hill is held to a believable grade: %.2f" % worst)
	var planner = load("res://src/rail/rail_planner.gd")
	_check(is_equal_approx(planner.tunnel_drop(10.0, 8.0, 200.0), 4.5), "a tunnel under shallow ground is lowered")
	_check(planner.tunnel_drop(10.0, 8.0, 0.0) == 0.0, "a tunnel mouth stays at the ground")
	_check(planner.tunnel_drop(40.0, 8.0, 200.0) == 0.0, "a tunnel deep in a hill is not moved")
	var local := FlatFrame.new()
	var tunnel := {"kind": "primary", "name": "Tunnel", "tags": {"tunnel": "yes"},
		"coords": PackedFloat64Array([500, 100, 500, 300, 500, 500])}
	var mouths: Array = load("res://src/structures/structure_builder.gd").portal_ways([tunnel], local, 60.0)
	var reach_ok := mouths.size() == 2
	for way in mouths:
		var line: PackedVector2Array = way["points"]
		reach_ok = reach_ok and line.size() >= 2 and absf(line[0].distance_to(line[line.size() - 1]) - 60.0) < 0.5
	_check(reach_ok, "only the first and last 60 m of a tunnel open buildings")
	return true


## Live radio helpers: station lists are filtered to playable MP3 streams, addresses are split
## correctly, and MP3 frames are found. (No internet is needed.)
func _test_live_radio() -> bool:
	var live = load("res://src/radio/live_radio.gd")
	var text := '[{"name":"Good FM","url_resolved":"http://a.example/live","codec":"MP3","bitrate":128,"lastcheckok":1,"state":"Auckland"},' \
		+ '{"name":"Aac Radio","url_resolved":"http://b.example/live","codec":"AAC","lastcheckok":1},' \
		+ '{"name":"Dead FM","url_resolved":"http://c.example/live","codec":"MP3","lastcheckok":0},' \
		+ '{"name":"Playlist","url_resolved":"http://d.example/live.m3u8","codec":"MP3","lastcheckok":1},' \
		+ '{"name":"good fm","url_resolved":"http://e.example/other","codec":"MP3","lastcheckok":1}]'
	var found: Array = live.parse_stations(text)
	_check(found.size() == 1 and found[0]["name"] == "Good FM", "only the working MP3 station is kept: %s" % [found])
	_check(live.parse_stations("not json").is_empty(), "a broken station list gives no stations")
	var mine: Array = live.parse_custom("# note\nMy Station | https://x.example/stream\nbad line\nNo Address |\n")
	_check(mine.size() == 1 and mine[0]["url"] == "https://x.example/stream", "own stations are read from the text file")
	var parts: Dictionary = live.parse_url("https://radio.example:8443/live/stream.mp3")
	_check(parts["tls"] and parts["host"] == "radio.example" and parts["port"] == 8443 and parts["path"] == "/live/stream.mp3", "https address split")
	var plain: Dictionary = live.parse_url("http://radio.example")
	_check(not plain["tls"] and plain["port"] == 80 and plain["path"] == "/", "plain address gets port 80 and path /")
	_check(live.parse_url("ftp://x").is_empty(), "other address types are refused")
	_check(live.redirect_target(plain, "/next") == "http://radio.example:80/next", "redirect to a path on the same host")
	_check(live.redirect_target(plain, "https://other.example/s") == "https://other.example/s", "redirect to a full address")
	var bytes := PackedByteArray([1, 2, 3, 0xFF, 0xFB, 0x90, 0x44, 9, 9, 0xFF, 0xFB, 0x90, 0x44, 0])
	_check(live.next_frame_start(bytes, 0) == 3, "finds the first MP3 frame")
	_check(live.next_frame_start(bytes, 4) == 9, "finds the next MP3 frame")
	_check(live.next_frame_start(PackedByteArray([1, 2, 3, 4, 5, 6]), 0) == -1, "no frame in junk bytes")
	return true


## Controller pedals: a light squeeze gives a small throttle, keys still give the full amount, and
## the pad code is quiet when no controller is plugged in.
func _test_gamepad() -> bool:
	var gearbox = load("res://src/vehicle/gearbox.gd").new()
	var keys: Dictionary = gearbox.update(true, false, 10.0, 0.016)
	_check(keys["throttle"] == 1.0 and keys["brake"] == 0.0, "keys still give a full throttle")
	var light: Dictionary = gearbox.update(true, false, 10.0, 0.016, 0.3, 0.0)
	_check(is_equal_approx(light["throttle"], 0.3), "a light trigger gives 0.3 throttle: %s" % light["throttle"])
	var braking: Dictionary = gearbox.update(false, true, 10.0, 0.016, 0.0, 0.6)
	_check(is_equal_approx(braking["brake"], 0.6) and braking["throttle"] == 0.0, "a half-pressed brake trigger brakes by 0.6")
	var pad = load("res://src/input/gamepad.gd")
	if not pad.connected():
		_check(pad.steer() == 0.0 and pad.accelerate() == 0.0 and pad.left_stick() == Vector2.ZERO,
			"with no controller the pad reads zero")
	return true


## The car radio finds music files, steps through them, keeps its volume in range, and skips
## a file it cannot read instead of crashing. (Real songs are not needed: the files below are
## deliberately not valid audio.)
func _test_radio() -> bool:
	var folder := "user://radio_test_music"
	DirAccess.make_dir_recursive_absolute(folder + "/album")
	for name_made in ["b_second.mp3", "a_first.ogg", "notes.txt", "album/c_third.mp3"]:
		var file := FileAccess.open(folder + "/" + name_made, FileAccess.WRITE)
		file.store_string("not audio")
		file.close()
	var radio = load("res://src/radio/radio_player.gd").new()
	radio.folder = folder
	add_child(radio)
	_check(radio.tracks.size() == 3, "radio finds the three music files, not the text file: %d" % radio.tracks.size())
	_check(radio.current_title() == "a first", "radio lists songs by name: %s" % radio.current_title())
	radio.next()
	_check(radio.index == 1 and not radio.playing, "next moves on without starting the radio")
	radio.previous()
	radio.previous()
	_check(radio.index == 2, "previous wraps round to the last song")
	var before: float = radio.volume
	for press in 20:
		radio.change_volume(1)
	_check(radio.volume == 1.0, "volume stops at the top")
	for press in 20:
		radio.change_volume(-1)
	_check(radio.volume == 0.0, "volume stops at the bottom")
	radio.volume = before
	radio.toggle()
	_check(not radio.playing, "unreadable files are skipped and the radio stays off")
	var display = load("res://src/radio/radio_display.gd").new()
	display.radio = radio
	add_child(display)
	display.queue_redraw()
	_check(radio.title_at(radio.index + 1) != "", "radio can name the next song")
	display.queue_free()
	radio.queue_free()
	for name_made in ["b_second.mp3", "a_first.ogg", "notes.txt", "album/c_third.mp3"]:
		DirAccess.remove_absolute(folder + "/" + name_made)
	DirAccess.remove_absolute(folder + "/album")
	DirAccess.remove_absolute(folder)
	return true


## The pub chosen with Shift+M follows the map outline and gets a front on the street side.
func _test_heritage_pub() -> bool:
	var frame := FlatFrame.new()
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build([_road("primary", [1, 2], [Vector2(0, 500), Vector2(200, 500)])], frame)
	var builder = load("res://src/buildings/building_builder.gd").new()
	builder.set_roads(graph.ways)
	var outline := PackedVector2Array([Vector2(40, 512), Vector2(78, 512), Vector2(78, 526),
		Vector2(40, 526)])
	var level := func(_point: Vector2) -> float: return 0.0
	builder.add(outline, {"building": "yes", "name": "Pub"}, 12, level, false, Vector2(59, 500),
		"slattery")
	_check(builder.modern_ids.has(12), "pub is built")
	var plain = load("res://src/buildings/building_builder.gd").new()
	plain.set_roads(graph.ways)
	plain.add(outline, {"building": "yes", "name": "Pub"}, 12, level)
	_check(not plain.modern_ids.has(12), "an unchosen building stays ordinary")
	return true


## Famous buildings are found by name (accents ignored) or position, and every model draws.
func _test_landmarks() -> bool:
	var landmarks = load("res://src/landmarks/landmarks.gd")
	_check(landmarks.normal("Tūranga") == "turanga", "macrons are ignored in names")
	_check(landmarks.name_matches({"name": "ChristChurch Cathedral"}, ["Christ Church Cathedral",
		"ChristChurch Cathedral"]), "a mapped name matches")
	_check(not landmarks.name_matches({"name": "Church Hall"}, ["Cardboard Cathedral"]),
		"another name does not match")
	var entries: Array = landmarks.read()
	_check(entries.size() >= 8, "the landmark file lists the places")
	var every_style := true
	for entry: Dictionary in entries:
		every_style = every_style and landmarks.SCRIPTS.has(str(entry.get("style", "")))
	_check(every_style, "each landmark names a model that exists")
	var frame := FlatFrame.new()
	var outlines: Array = []
	var near := PackedVector2Array([Vector2(0, 0), Vector2(30, 0), Vector2(30, 20), Vector2(0, 20)])
	var far := PackedVector2Array([Vector2(300, 0), Vector2(330, 0), Vector2(330, 20), Vector2(300, 20)])
	outlines.append([near, Vector2(15, 10), {"id": 1, "tags": {"building": "yes"}}])
	outlines.append([far, Vector2(315, 10), {"id": 2, "tags": {"building": "yes", "name": "Town Hall"}}])
	var spot_entry := {"names": ["Town Hall"], "style": "brutalist", "lat": 0.0, "lon": 0.0, "radius": 40}
	var found: Dictionary = landmarks.match_buildings(outlines, frame, Rect2(-500, -500, 1000, 1000),
		[spot_entry])
	_check(found.has(2) and not found.has(1), "the named building wins over the nearest one")
	var unnamed: Dictionary = landmarks.match_buildings([outlines[0]], frame,
		Rect2(-500, -500, 1000, 1000), [spot_entry])
	_check(unnamed.has(1), "with no named building the one at the position is used")
	var level := func(_point: Vector2) -> float: return 0.0
	for entry: Dictionary in entries:
		var style := str(entry["style"])
		var builder = load("res://src/buildings/building_builder.gd").new()
		if style == "monument":
			builder.add_monument(entry, Vector2(0, 0), 90.0, level)
		else:
			var wide := PackedVector2Array([Vector2(0, 0), Vector2(40, 0), Vector2(40, 22), Vector2(0, 22)])
			var bent := PackedVector2Array([Vector2(0, 0), Vector2(40, 0), Vector2(40, 10), Vector2(20, 10),
				Vector2(20, 24), Vector2(0, 24)])
			builder.add(wide, {"building": "yes"}, 5, level, false, Vector2.INF, "maple_place", entry)
			builder.add(bent, {"building": "yes"}, 6, level, false, Vector2.INF, "maple_place", entry)
		_check(builder.count >= 1 and builder.vertices.size() > 100,
			"%s is drawn" % str(entry["id"]))
		var tidy: bool = builder.vertices.size() % 3 == 0 and builder.normals.size() == builder.vertices.size()
		_check(tidy, "%s makes whole triangles" % str(entry["id"]))
		var in_range := true
		for v in builder.vertices:
			in_range = in_range and v.y > -1.0 and v.y < 90.0
		_check(in_range, "%s stays within a sane height" % str(entry["id"]))
	return true


## New Zealand's seasons fall in the right months, and weather changes sensibly.
func _test_climate() -> bool:
	var climate = load("res://src/environment/climate.gd")
	_check(climate.season_index(climate.year_day_of(12, 6)) == 0, "December is summer")
	_check(climate.season_index(climate.year_day_of(4, 15)) == 1, "April is autumn")
	_check(climate.season_index(climate.year_day_of(7, 15)) == 2, "July is winter")
	_check(climate.season_index(climate.year_day_of(10, 15)) == 3, "October is spring")
	var always_one := true
	for day in range(0, 365, 5):
		var total := 0.0
		for share in climate.weights(float(day)):
			total += share
		always_one = always_one and absf(total - 1.0) < 0.001
	_check(always_one, "season shares always add up to one")
	_check(climate.seasonal(climate.SUNSET, climate.middle_of(0))
		> climate.seasonal(climate.SUNSET, climate.middle_of(2)), "summer evenings are longer")
	var sensible := true
	for step in 100:
		var kind: int = climate.next_weather(0, 14.0, climate.CLEAR, step / 100.0)
		sensible = sensible and kind != climate.CLEAR and kind != climate.FOG
	_check(sensible, "weather changes, with no fog in the afternoon")
	return true


## Places for fast travel are kept, named without clashes and removed.
func _test_saved_places() -> bool:
	var places = load("res://src/save/saved_places.gd")
	var path := TEMP + "/places.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	_check(places.read(path).is_empty(), "no saved places to begin with")
	_check(places.add("Maple Place", -43.31136, 172.57934, Vector2(0, 1), path), "place is saved")
	var kept: Array = places.read(path)
	_check(kept.size() == 1 and absf(float(kept[0]["lat"]) + 43.31136) < 0.000001,
		"saved place keeps its position")
	_check(places.free_name("Maple Place", path) == "Maple Place 2", "second name does not clash")
	_check(places.remove(0, path) and places.read(path).is_empty(), "place is deleted")
	_check(places.parse_position("-43.31136, 172.57934").size() == 2, "GPS position is understood")
	_check(places.parse_position("51.5, -0.1").is_empty(), "outside New Zealand is refused")
	_check(places.parse_position("hello").is_empty(), "other text is refused")
	return true


## Flat test coordinates: "latitude" is world z and "longitude" is world x.
class FlatFrame:
	func to_world(lat: float, lon: float, height: float = 0.0) -> Vector3:
		return Vector3(lon, height, lat)

	func to_geo(world: Vector3) -> PackedFloat64Array:
		return PackedFloat64Array([world.z, world.x])


func _road(kind: String, ids: Array, points: Array, extra := {}) -> Dictionary:
	var coords := PackedFloat64Array()
	for point in points:
		coords.append(point.y)
		coords.append(point.x)
	var tags := {"highway": kind}
	tags.merge(extra)
	return {"id": 0, "kind": kind, "name": "", "coords": coords,
		"node_ids": PackedInt64Array(ids), "tags": tags}


## Synthetic roads: a crossroads, a separate right-angle bend and a tunnel.
func _test_roads() -> Array[Dictionary]:
	var roads: Array[Dictionary] = [
		_road("residential", [1, 2, 3], [Vector2(-30, 0), Vector2(0, 0), Vector2(30, 0)]),
		_road("residential", [4, 2, 5], [Vector2(0, -30), Vector2(0, 0), Vector2(0, 30)]),
		_road("residential", [6, 7, 8], [Vector2(100, 0), Vector2(120, 0), Vector2(120, 20)]),
		_road("service", [9, 10], [Vector2(0, 80), Vector2(20, 80)],
			{"tunnel": "yes", "layer": "-1"}),
	]
	return roads


func _test_road_rules() -> bool:
	var rules = load("res://src/roads/road_rules.gd")
	_check(is_equal_approx(rules.width_for("residential", {}), 9.5), "default road width")
	_check(is_equal_approx(rules.width_for("residential", {"lanes": "3"}), 11.5), "width from lanes")
	_check(is_equal_approx(rules.width_for("service", {"width": "5.5 m"}), 5.5), "width from tag")
	_check(is_equal_approx(rules.width_for("primary", {"oneway": "yes"}), 8.45), "one-way is narrower")
	_check(rules.width_for("residential", {"oneway": "yes", "lanes": "1"}) >= 5.2,
		"a one-lane street is still wide enough to drive")
	_check(not rules.is_surface_road({"tunnel": "yes", "layer": "-1"}), "tunnel left out")
	_check(rules.is_surface_road({"bridge": "yes", "layer": "1"}), "bridge kept")
	_check(rules.marking_offsets("residential", {}, 8.0) == [0.0], "two-way road has centre line")
	_check(rules.marking_offsets("service", {}, 8.0).is_empty(), "no lines on service lanes")
	_check(rules.edge_line_offset("primary", {}, 12.0) > 5.0, "main roads have edge lines")
	_check(rules.edge_line_offset("residential", {}, 8.0) == 0.0, "side streets have none")
	_check(rules.marking_offsets("primary", {"oneway": "yes", "lanes": "3"}, 9.6).size() == 2,
		"three lanes have two dividers")
	return true


func _test_road_graph() -> bool:
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build(_test_roads(), FlatFrame.new())
	var stats: Dictionary = graph.stats()
	_check(stats["junctions"] == 1 and graph.degree(2) == 4, "one four-way intersection")
	_check(stats["dead_ends"] == 6, "dead ends counted: %d" % stats["dead_ends"])
	_check(stats["networks"] == 2, "two separate networks: %d" % stats["networks"])
	_check(is_equal_approx(stats["largest_share"], 0.625), "largest network share")
	_check(stats["skipped"] == 1 and stats["nodes"] == 8, "tunnel not in network")
	return true


func _test_road_mesh() -> bool:
	var graph = load("res://src/roads/road_graph.gd").new()
	graph.build(_test_roads(), FlatFrame.new())
	var builder = load("res://src/roads/road_mesh_builder.gd").new()
	builder.build(graph)
	var road: Array = []
	var marks: Array = []
	for tile in builder.tiles.values():
		road.append_array(tile["road"])
		marks.append_array(tile["marks"])
	_check(_covered(road, Vector2(0.31, 0.57)), "intersection centre has road")
	_check(_covered(road, Vector2(4.45, 4.55)), "intersection corner is filled")
	_check(not _covered(road, Vector2(6, 6)), "no road beyond the corner")
	_check(_covered(road, Vector2(121.5, -1.5)), "outside of bend is filled")
	_check(not _covered(road, Vector2(124, -4)), "no road outside the bend")
	var all_up := true
	for i in range(0, road.size(), 3):
		var normal: Vector3 = (road[i + 1] - road[i]).cross(road[i + 2] - road[i])
		all_up = all_up and normal.y < 0.0  # Clockwise from above faces up in Godot.
	_check(all_up and road.size() > 0, "road triangles face up")
	var nearest := INF
	for vertex in marks:
		if absf(vertex.x) < 50.0:
			nearest = minf(nearest, Vector2(vertex.x, vertex.z).length())
	_check(nearest > 7.65 and nearest < 7.95, "lane lines stop before intersection: %.2f m" % nearest)
	return true


func _covered(vertices: Array, point: Vector2) -> bool:
	for i in range(0, vertices.size(), 3):
		if Geometry2D.point_is_inside_triangle(point,
				Vector2(vertices[i].x, vertices[i].z),
				Vector2(vertices[i + 1].x, vertices[i + 1].z),
				Vector2(vertices[i + 2].x, vertices[i + 2].z)):
			return true
	return false


func _test_road_collision() -> bool:
	var data = load("res://src/map/map_data.gd").new()
	data.roads = _test_roads()
	# A river reaching far beyond the roads; the ground must extend under it.
	var river := _road("river", [20, 21], [Vector2(800, 0), Vector2(900, 0)])
	data.water.append(river)
	var world = load("res://src/roads/road_world.gd").new()
	add_child(world)
	world.build(data, FlatFrame.new())
	for i in 3:
		await get_tree().physics_frame

	var hit := _ray_down(world, Vector2(0.31, 0.57), 1)
	_check(not hit.is_empty() and absf(hit["position"].y - 0.02) < 0.005
		and hit["collider"].get_meta("surface") == "road", "ray hits road at intersection")
	_check(not _ray_down(world, Vector2(4.45, 4.55), 1).is_empty(), "intersection corner is solid")
	_check(_ray_down(world, Vector2(60, 60), 1).is_empty(), "no road collision off the road")
	var ground := _ray_down(world, Vector2(60, 60), 3)
	_check(not ground.is_empty() and absf(ground["position"].y) < 0.005
		and ground["collider"].get_meta("surface") == "ground", "ground is solid off the road")

	_check(not _ray_down(world, Vector2(900, 40), 2).is_empty(), "ground extends under distant water")

	var spot: Dictionary = world.nearest_road_spot(Vector2(110, 3))
	_check(not spot.is_empty() and spot["position"].distance_to(Vector2(110, -2.375)) < 0.01
		and spot["direction"].distance_to(Vector2(1, 0)) < 0.01,
		"starting spot is on the left side of the road")

	# The ball only collides with road, so it must be held up by the road mesh.
	var ball := RigidBody3D.new()
	ball.collision_mask = 1
	ball.collision_layer = 4
	var shape := SphereShape3D.new()
	shape.radius = 0.5
	var collision := CollisionShape3D.new()
	collision.shape = shape
	ball.add_child(collision)
	ball.position = Vector3(110.3, 1.5, 0.7)
	add_child(ball)
	for i in 150:
		await get_tree().physics_frame
	_check(absf(ball.position.y - 0.52) < 0.05, "ball rests on road at height %.3f" % ball.position.y)
	ball.queue_free()
	world.queue_free()
	return true


func _ray_down(node: Node3D, at: Vector2, mask: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(at.x, 5.0, at.y), Vector3(at.x, -5.0, at.y), mask)
	return node.get_world_3d().direct_space_state.intersect_ray(query)


func _test_vehicle_logic() -> bool:
	var box = load("res://src/vehicle/gearbox.gd").new()
	var pedals: Dictionary = box.update(true, false, 0.0, 0.1)
	_check(pedals["throttle"] == 1.0 and not box.reverse, "W accelerates forward")
	pedals = box.update(false, true, 10.0, 1.0)
	_check(pedals["brake"] == 1.0 and not box.reverse, "S brakes while moving")
	box.update(false, true, 0.0, 0.1)
	_check(not box.reverse, "reverse waits briefly at standstill")
	pedals = box.update(false, true, 0.0, 0.2)
	_check(box.reverse and pedals["throttle"] == 1.0, "holding S selects reverse")
	pedals = box.update(true, false, -5.0, 0.1)
	_check(pedals["brake"] == 1.0 and box.reverse, "W brakes while reversing")
	box.update(true, false, 0.0, 0.3)
	_check(not box.reverse, "holding W returns to drive")

	var tyre = load("res://src/vehicle/tyre_model.gd")
	var force: Vector2 = tyre.rolling(3500.0, 10.0, 2.0, 0.0, 0.0, 1.0, 0.14, 350.0, 1.0 / 120.0)
	_check(force.y < 0.0 and force.length() <= 3500.1, "tyre resists sideways sliding")
	force = tyre.rolling(3500.0, 10.0, 2.0, 9000.0, 0.0, 1.0, 0.14, 350.0, 1.0 / 120.0)
	_check(force.length() <= 3500.1, "tyre force never exceeds grip")
	force = tyre.rolling(3500.0, 0.001, 0.0, 0.0, 9000.0, 1.0, 0.14, 350.0, 1.0 / 120.0)
	_check(absf(force.x) <= 42.1, "brakes cannot push a stopped car backward")
	return true


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _new_car(at: Vector2) -> RigidBody3D:
	var car = load("res://src/vehicle/car.gd").new()
	car.keyboard = false
	car.place(at, Vector2(0, -1))
	add_child(car)
	return car


## Drives real cars with real physics on a straight test road.
func _test_driving() -> bool:
	await _frames(5)
	var data = load("res://src/map/map_data.gd").new()
	var straight: Array[Dictionary] = [
		_road("residential", [30, 31], [Vector2(0, 100), Vector2(0, -400)])]
	data.roads = straight
	var world = load("res://src/roads/road_world.gd").new()
	add_child(world)
	world.build(data, FlatFrame.new())
	await _frames(3)

	var car = _new_car(Vector2(-2, 0))
	await _frames(240)
	_check(car.wheels_on_ground == 4 and car.surface_name() == "road", "four wheels rest on road")
	_check(absf(car.position.y - 0.572) < 0.04, "ride height %.3f" % car.position.y)
	_check(car.speed_kmh() < 0.5 and car.global_basis.y.y > 0.99, "parked car is still and level")

	car.input_forward = true
	await _frames(480)
	var speed: float = car.forward_speed()
	_check(speed > 14.0 and speed < 21.0, "4 seconds of throttle gives %.1f m/s" % speed)
	_check(car.position.z < -25.0 and absf(car.position.x + 2.0) < 0.6,
		"drives straight ahead: x %.2f z %.1f" % [car.position.x, car.position.z])
	_check(absf(car.speed_kmh() - speed * 3.6) < 1.5, "speedometer reads %.0f km/h" % car.speed_kmh())

	car.input_forward = false
	car.input_back = true
	var brake_start: float = car.position.z
	for i in 600:
		if car.forward_speed() < 0.3:
			break
		await get_tree().physics_frame
	var distance: float = brake_start - car.position.z
	_check(car.forward_speed() < 0.35 and distance < 30.0, "brakes stop in %.1f m" % distance)
	await _frames(360)
	_check(car.gearbox.reverse and car.forward_speed() < -2.5,
		"reverses at %.1f m/s" % car.forward_speed())
	car.input_back = false
	car.input_forward = true
	await _frames(480)
	_check(not car.gearbox.reverse and car.forward_speed() > 2.0, "changes back to drive")
	car.queue_free()

	car = _new_car(Vector2(-2, -50))
	await _frames(120)
	car.input_forward = true
	car.input_steer = 1.0
	await _frames(240)
	var heading: Vector3 = -car.global_basis.z
	_check(heading.x < -0.3 and car.position.x < -3.0, "steering left turns left: %s" % heading)
	_check(car.global_basis.y.y > 0.95, "car stays upright when turning")
	car.queue_free()

	car = _new_car(Vector2(-2, 50))
	await _frames(120)
	car.input_forward = true
	await _frames(360)
	car.input_forward = false
	car.input_handbrake = true
	await _frames(960)
	_check(car.speed_kmh() < 1.0, "handbrake stops the car: %.1f km/h" % car.speed_kmh())
	car.queue_free()

	car = _new_car(Vector2(40, 0))
	await _frames(180)
	_check(car.wheels_on_ground == 4 and car.surface_name() == "grass", "grass is detected")
	car.queue_free()
	world.queue_free()
	await _frames(5)
	return true


func _frame_at_origin():
	return load("res://src/geo/world_frame.gd").new(ORIGIN_LAT, ORIGIN_LON)


## A made-up road in the saved-map format. Points are metres from the origin.
func _osm_way(frame, id: int, street: String, node_ids: Array, points: Array) -> Dictionary:
	var geometry: Array = []
	for point in points:
		var geo: PackedFloat64Array = frame.to_geo(Vector3(point.x, 0.0, point.y))
		geometry.append({"lat": geo[0], "lon": geo[1]})
	return {"type": "way", "id": id, "nodes": node_ids, "geometry": geometry,
		"tags": {"highway": "residential", "name": street}}


## A straight road along z = 0 with a point every 100 m.
func _long_road(frame, from_x: int, to_x: int) -> Dictionary:
	var ids: Array = []
	var points: Array = []
	for x in range(from_x, to_x + 1, 100):
		ids.append(100000 + x)
		points.append(Vector2(x, 0))
	return _osm_way(frame, 900, "Long Road", ids, points)


## Map cells from x = first to x = last, in the origin's row and its neighbours.
func _cell_block(first: int, last: int) -> Array:
	var cells: Array = []
	for x in range(first, last + 1):
		for y in range(-5182, -5179):
			cells.append(Vector2i(x, y))
	return cells


func _test_cell_grid() -> bool:
	var grid = load("res://src/streaming/cell_grid.gd")
	var frame = _frame_at_origin()
	var origin: PackedFloat64Array = frame.origin_grid()
	_check(grid.cell_of(origin[0], origin[1]) == Vector2i(1570, -5181), "origin is in the expected cell")
	_check(grid.distance_to(Vector2i(1570, -5181), origin[0], origin[1]) == 0.0,
		"distance inside a cell is zero")
	_check(absf(grid.distance_to(Vector2i(1572, -5181), origin[0], origin[1])
		- (1572000.0 - origin[0])) < 0.001, "distance to a cell further east")
	var there: PackedFloat64Array = frame.to_grid(-41.2866, 174.7756)
	var back: PackedFloat64Array = frame.from_grid(there[0], there[1])
	_check(absf(back[0] + 41.2866) < 0.0000001 and absf(back[1] - 174.7756) < 0.0000001,
		"grid position converts back far from the origin")
	var east: Vector3 = frame.to_world(-43.5309, 172.6465)
	var east_grid: PackedFloat64Array = frame.to_grid(-43.5309, 172.6465)
	_check(absf((east_grid[0] - origin[0]) - east.x) < 0.001
		and absf((east_grid[1] - origin[1]) - east.z) < 0.001, "grid and world axes agree")
	return true


## A tunnel cut off at the edge of a download is replaced by the whole of it, once, and a normal
## download of the square asks for that again.
func _test_whole_structures() -> bool:
	var grid = load("res://src/streaming/cell_grid.gd")
	var frame = _frame_at_origin()
	var store = load("res://src/streaming/cell_store.gd").new(TEMP + "/store_whole")
	var home := Vector2i(1570, -5181)
	var whole: PackedFloat64Array = grid.geo_bounds_of([home], frame)
	var cut := _osm_way(frame, 700, "Tunnel Road", [1, 2], [Vector2(-50, 0), Vector2(50, 0)])
	store.save_area({"elements": [cut]}, whole, frame)
	_check(store.coverage(home) == "full" and not store.has_whole_structures(home),
		"a saved square has not had its tunnels fetched whole yet")

	var ids: Array = []
	var points: Array = []
	for x in range(-50, 3001, 100):
		ids.append(x + 100)
		points.append(Vector2(x, 0))
	var long_way := _osm_way(frame, 700, "Tunnel Road", ids, points)
	var first: Dictionary = store.repair_structures({"elements": [long_way]}, [home], frame)
	var cells: Array = first["cells"]
	_check(first["error"] == "" and cells.has(home) and store.has_whole_structures(home),
		"the whole tunnel is put into the square and the square is marked")
	var text := FileAccess.get_file_as_string(store.file_of(home))
	var saved = JSON.parse_string(text)
	var kept: int = 0
	if saved is Dictionary:
		for element in saved["elements"]:
			if int(element["id"]) == 700:
				kept = (element["geometry"] as Array).size()
	_check(kept == points.size(), "the square holds all %d points of the tunnel, not the cut-off 2: %d"
		% [points.size(), kept])
	var again: Dictionary = store.repair_structures({"elements": [long_way]}, [home], frame)
	var again_cells: Array = again["cells"]
	_check(again_cells.is_empty(), "the same tunnel again changes nothing")

	store.save_area({"elements": [cut], "nz_detail": 6}, whole, frame)
	_check(not store.has_whole_structures(home),
		"downloading the square again, which cuts the tunnel off, asks for the whole one again")

	var fetch = load("res://src/map/auto_downloader.gd")
	var origin: PackedFloat64Array = frame.origin_grid()
	var wanted: Array = fetch.next_cells(store, origin[0], origin[1], Vector2.RIGHT, {}, 4, true)
	_check(wanted.has(home), "the square is asked for again in a request for tunnels and bridges")
	return true


func _test_cell_store() -> bool:
	var grid = load("res://src/streaming/cell_grid.gd")
	var frame = _frame_at_origin()
	var folder := TEMP + "/store_cells"
	var store = load("res://src/streaming/cell_store.gd").new(folder)
	var home := Vector2i(1570, -5181)
	_check(store.is_empty() and store.coverage(home) == "none", "new map folder is empty")

	var road := _osm_way(frame, 1, "A", [1, 2], [Vector2(-50, 0), Vector2(50, 0)])
	var whole: PackedFloat64Array = grid.geo_bounds_of([home], frame)
	var saved: Dictionary = store.save_area({"elements": [road]}, whole, frame)
	_check(saved["error"] == "" and saved["cells"].has(home) and store.coverage(home) == "full",
		"a download covering a cell saves it as complete")

	# A small area inside the cell must not replace the complete copy.
	var small := PackedFloat64Array([whole[0] + 0.004, whole[1] + 0.004,
		whole[0] + 0.005, whole[1] + 0.005])
	var before := FileAccess.get_file_as_string(store.file_of(home))
	store.save_area({"elements": []}, small, frame)
	_check(store.coverage(home) == "full"
		and FileAccess.get_file_as_string(store.file_of(home)) == before,
		"a partial download keeps the complete cell")

	# Two partial downloads of another cell are combined.
	var other := Vector2i(1573, -5181)
	var there: PackedFloat64Array = grid.geo_bounds_of([other], frame)
	var corner := PackedFloat64Array([there[0], there[1], there[0] + 0.006, there[1] + 0.008])
	var first := _osm_way(frame, 11, "B", [11, 12], [Vector2(2500, 0), Vector2(2600, 0)])
	var second := _osm_way(frame, 12, "C", [13, 14], [Vector2(2500, 50), Vector2(2600, 50)])
	for way in [first, second]:
		for point in way["geometry"]:
			point["lat"] = there[0] + 0.003
			point["lon"] = there[1] + 0.004
	store.save_area({"elements": [first]}, corner, frame)
	_check(store.coverage(other) == "part", "a partly covered cell is marked incomplete")
	store.save_area({"elements": [second]}, corner, frame)
	var merged = JSON.parse_string(FileAccess.get_file_as_string(store.file_of(other)))
	_check(merged["elements"].size() == 2, "partial downloads are merged")
	store.save_area({"elements": [first]}, there, frame)
	_check(store.coverage(other) == "full" and not FileAccess.file_exists(store.path_of(other, "part")),
		"a complete download replaces the incomplete copy")

	var source := TEMP + "/region.json"
	_write(source, "{}")
	_check(store.needs_import(source), "a new saved map needs splitting")
	store.mark_imported(source)
	_check(not store.needs_import(source), "an unchanged saved map is not split again")

	for cell in _cell_block(1569, 1571):
		store.save_area({"elements": [], "nz_detail": 2},
			grid.geo_bounds_of([cell], frame), frame)
	_check(store.has_detail(Vector2i(1569, -5181)) and not store.has_detail(home),
		"cells saved with details are remembered")
	var wanted: Array = store.cells_to_download(home, Vector2(1, 0), 3)
	var ahead := not wanted.is_empty()
	for cell in wanted:
		ahead = ahead and cell.x > 1571 and store.coverage(cell) != "full"
	_check(ahead, "next download is the missing area ahead of the car")
	return true


## Two neighbouring cells must build each piece of road exactly once.
func _test_chunks() -> bool:
	var grid = load("res://src/streaming/cell_grid.gd")
	var frame = _frame_at_origin()
	var store = load("res://src/streaming/cell_store.gd").new(TEMP + "/chunk_cells")
	var cells := [Vector2i(1570, -5181), Vector2i(1571, -5181)]
	store.save_area({"elements": [_long_road(frame, -100, 900)]},
		grid.geo_bounds_of(cells, frame), frame)
	var triangles := 0
	var each_has_road := true
	var named := false
	for cell in cells:
		var job = load("res://src/streaming/chunk_builder.gd").new()
		job.cell = cell
		job.path = store.file_of(cell)
		job.frame = frame
		job.run()
		_check(job.result.get("error", "none") == "", "map cell %s builds" % cell)
		var count := 0
		for tile in job.result["tiles"]:
			count += floori(tile["road"].size() / 3.0)
		each_has_road = each_has_road and count > 0
		triangles += count
		if cell.x == 1570:
			# The origin, measured from this cell's corner.
			var origin: PackedFloat64Array = frame.origin_grid()
			var local: Vector2 = Vector2(origin[0] - cell.x * 1000.0, origin[1] - cell.y * 1000.0)
			named = job.result["streets"].name_near(local) == "Long Road"
	_check(each_has_road and triangles == 20,
		"road across two cells is built once: %d triangles" % triangles)
	_check(named, "street name is found in a map cell")
	return true


func _run_import(path: String, folder: String, cancelled := false):
	var importer = load("res://src/import/pbf_importer.gd").new()
	var store = load("res://src/streaming/cell_store.gd").new(folder)
	importer.setup(path, PackedFloat64Array([-43.56, 172.60, -43.50, 172.70]), store,
		_frame_at_origin())
	importer.cancel = cancelled
	importer.run()
	return importer


## The saved ways of a map square, by id.
func _ways_in(store, cell: Vector2i) -> Dictionary:
	var ways: Dictionary = {}
	var saved = JSON.parse_string(FileAccess.get_file_as_string(store.file_of(cell)))
	if saved is Dictionary:
		for way in saved["elements"]:
			ways[int(way["id"])] = way
	return ways


## Reads a made-up .osm.pbf file into map squares.
func _test_import() -> bool:
	var folder := TEMP + "/import_cells"
	var done: Dictionary = _run_import(FIXTURE, folder).result
	_check(done["error"] == "" and not done["cancelled"], "map file imports: %s" % done["error"])
	_check(done["roads"] == 3 and done["water"] == 1 and done["squares"] == 10,
		"roads and water chosen: %d, %d in %d squares"
		% [done["roads"], done["water"], done["squares"]])

	var store = load("res://src/streaming/cell_store.gd").new(folder)
	store.world_frame = _frame_at_origin()
	var home := Vector2i(1570, -5181)
	var ways := _ways_in(store, home)
	_check(ways.size() == 3 and ways.has(4000000001) and ways.has(4000000002)
		and ways.has(4000000006), "only drivable roads are kept")
	var quoted: Dictionary = ways[4000000002]["tags"]
	_check(quoted["name"] == "The \"Quoted\" Ōtākaro Road" and quoted["lanes"] == "2"
		and quoted["oneway"] == "yes" and not quoted.has("surface"), "road names and tags are read")
	var gap: Dictionary = ways[4000000006]
	_check(gap["nodes"].size() == 5 and gap["geometry"].size() == 5,
		"a point missing from the file is skipped")
	var fine: Dictionary = gap["geometry"][2]
	var single: Dictionary = gap["geometry"][4]
	_check(absf(fine["lat"] + 43.5280123) < 0.000002 and absf(fine["lon"] - 172.6361234) < 0.000002,
		"a differently scaled block is read correctly")
	_check(absf(single["lat"] + 43.5282) < 0.000002 and absf(single["lon"] - 172.6383) < 0.000002
		and int(gap["nodes"][4]) == 9000000600, "a single point and large ids are read correctly")
	_check(store.coverage(Vector2i(1572, -5181)) == "full"
		and _ways_in(store, Vector2i(1572, -5181)).has(4000000001), "a long road reaches each square")
	var river := _ways_in(store, Vector2i(1570, -5180))
	_check(river.has(4000000005) and river[4000000005]["geometry"].size() == 10,
		"only the nearby part of a river is saved")

	var empty := Vector2i(1570, -5183)
	_check(store.coverage(empty) == "full" and not store.has_data(empty),
		"an empty square in the imported area is complete")
	_check(store.coverage(Vector2i(1570, -5190)) == "none", "outside the imported area is not")
	_check(not store.is_empty(), "the import is remembered")

	var job = load("res://src/streaming/chunk_builder.gd").new()
	job.cell = home
	job.path = store.file_of(home)
	job.frame = _frame_at_origin()
	job.run()
	_check(job.result.get("error", "none") == "" and not job.result["tiles"].is_empty(),
		"an imported square builds into roads")
	var frame = _frame_at_origin()
	var grid: PackedFloat64Array = frame.to_grid(-43.5309, 172.6377)
	var local := Vector2(grid[0] - home.x * 1000.0, grid[1] - home.y * 1000.0)
	_check(job.result.get("streets") != null and job.result["streets"].name_near(local) == "Long Road",
		"an imported road is where it belongs")

	var stopped: Dictionary = _run_import(FIXTURE, TEMP + "/cancel_cells", true).result
	_check(stopped["cancelled"] and stopped["squares"] == 0, "an import can be cancelled")
	var wrong := TEMP + "/wrong.pbf"
	_write(wrong, "This is not a map file.")
	_check(_run_import(wrong, TEMP + "/wrong_cells").result["error"] != "", "a wrong file is refused")
	var whole := FileAccess.get_file_as_bytes(FIXTURE)
	var cut := TEMP + "/cut.pbf"
	var file := FileAccess.open(cut, FileAccess.WRITE)
	file.store_buffer(whole.slice(0, whole.size() - 10))
	file.close()
	_check(_run_import(cut, TEMP + "/cut_cells").result["error"] != "", "a cut-off file is refused")
	return true


## Runs the real main scene on made-up map cells: cockpit, menus, then a drive
## across the origin shift, loading, unloading and an area update.
func _test_game() -> bool:
	var grid = load("res://src/streaming/cell_grid.gd")
	var frame = _frame_at_origin()
	var store = load("res://src/streaming/cell_store.gd").new(CELLS)
	var cross := _osm_way(frame, 901, "Cross Street", [100200, 5],
		[Vector2(200, 0), Vector2(200, 100)])
	var block := _cell_block(1569, 1577)
	store.save_area({"elements": [_long_road(frame, -100, 6500), cross]},
		grid.geo_bounds_of(block, frame), frame)

	var game = load("res://scenes/main.tscn").instantiate()
	game.cell_dir = CELLS
	game.use_saved_region = false
	game.terrain_dir = TEMP + "/no_elevation"
	game.terrain_downloads = false  # The tests make no network requests.
	add_child(game)
	await _frames(180)
	var streamer = game._streamer
	_check(game._car != null and game._car.wheels_on_ground == 4
		and game._car.surface_name() == "road", "game starts with you in a car on the road")
	_check(game._drive_hud.visible and game._car_camera.current and not game._car_camera.chase,
		"cockpit view and speedometer shown")
	_check(not game._hud.panel_shown(), "setup panel hidden while driving")
	_check(streamer.road_name_near(game._here()) == "Long Road", "current street name shown")
	game._reset_car()
	await _frames(60)
	_check(game._car != null and game._car_camera.current, "car can be reset")
	game._pause.open()
	_check(get_tree().paused, "game pauses")
	game._pause.close()
	_check(not get_tree().paused, "game resumes")
	game._open_setup()
	_check(game._hud.panel_shown(), "map data panel opens from the menu")
	game._close_setup()
	_check(not game._hud.panel_shown(), "map data panel closes")

	# Drive past 1 km, where the world is moved back towards zero.
	streamer.load_now(Vector2(970, 0), 600.0)
	game._start_driving(Vector2(970, 0))
	game._car.keyboard = false
	await _frames(120)
	game._car.input_forward = true
	var last: PackedFloat64Array = streamer.grid_at(game._here())
	var biggest_step := 0.0
	var speed_before := 0.0
	var speed_after := -1.0
	var grounded := true
	for i in 960:
		var speed: float = game._car.forward_speed()
		await get_tree().physics_frame
		var now: PackedFloat64Array = streamer.grid_at(game._here())
		biggest_step = maxf(biggest_step, Vector2(now[0] - last[0], now[1] - last[1]).length())
		last = now
		grounded = grounded and game._car.wheels_on_ground == 4
		if streamer.offset_x == 0.0:
			speed_before = speed
		elif speed_after < 0.0:
			await _frames(30)
			speed_after = game._car.forward_speed()
			last = streamer.grid_at(game._here())
			break
	_check(streamer.offset_x == 1000.0 and absf(game._car.position.x) < 50.0,
		"world re-centres while driving: offset %.0f, car x %.1f"
		% [streamer.offset_x, game._car.position.x])
	_check(biggest_step < 0.5, "true position never jumps: %.3f m" % biggest_step)
	_check(grounded and game._car.surface_name() == "road", "car stays on the road during the shift")
	_check(speed_after >= speed_before - 0.5 and speed_after > 5.0,
		"speed is kept: %.1f then %.1f m/s" % [speed_before, speed_after])

	# Jump far east: new cells load, distant cells are freed.
	var start_cell := Vector2i(1569, -5181)
	_check(streamer.chunks.has(start_cell), "starting area is in memory")
	var target: Vector2 = Vector2(4900.0 - streamer.offset_x, 0.0)
	streamer.load_now(target, 600.0)
	game._start_driving(target)
	game._car.keyboard = false
	await _frames(120)
	_check(not streamer.chunks.has(start_cell), "distant map cells are unloaded")
	var distant := Vector2i(1577, -5181)
	for i in 1200:
		if streamer.chunks.has(distant):
			break
		await get_tree().physics_frame
	_check(streamer.chunks.has(distant), "map cells load in the background")
	_check(streamer.chunks.size() <= streamer.MAX_CHUNKS,
		"memory limit respected: %d cells" % streamer.chunks.size())
	var geo: PackedFloat64Array = streamer.geo_at(game._here())
	var true_grid: PackedFloat64Array = frame.to_grid(geo[0], geo[1])
	var origin: PackedFloat64Array = frame.origin_grid()
	_check(absf(true_grid[0] - origin[0] - 4900.0) < 2.0
		and absf(true_grid[1] - origin[1] + 2.0) < 1.0, "geographic position stays accurate")
	_check(game._car.wheels_on_ground == 4 and game._car.surface_name() == "road",
		"car drives on newly loaded cells")

	# Newly downloaded data replaces loaded cells without restarting.
	var added := _osm_way(frame, 902, "New Street", [6, 7],
		[Vector2(4850, 40), Vector2(4950, 40)])
	var car_before = game._car
	game._on_area_received({"elements": [_long_road(frame, -100, 6500), cross, added]},
		grid.geo_bounds_of(block, frame))
	var spot: Vector2 = Vector2(4900.0 - streamer.offset_x, 40.0)
	for i in 2400:
		if streamer.road_name_near(spot) == "New Street":
			break
		await get_tree().physics_frame
	_check(streamer.road_name_near(spot) == "New Street", "downloaded area appears while driving")
	_check(game._car == car_before, "the car is not moved by a download")

	# A download that must wait is queued, then sent once.
	var real = game._provider
	var fake := FakeProvider.new()
	game.add_child(fake)
	game._provider = fake
	game._store = load("res://src/streaming/cell_store.gd").new(TEMP + "/no_cells")
	game._download_area()
	for i in 3:
		await get_tree().process_frame
	_check(fake.requests == 0 and game._current_notice().contains("starts in"),
		"a download that must wait is queued")
	fake.wait = 0
	for i in 3:
		await get_tree().process_frame
	_check(fake.requests == 1, "the queued download is sent by itself")
	game._download_area()
	_check(fake.requests == 1 and game._current_notice().contains("already running"),
		"a second download waits for the first")
	game._provider = real

	# Import a map file from inside the game.
	game._start_import(FIXTURE, 0)
	_check(game._car == null, "driving stops during an import")
	var started := Time.get_ticks_msec()
	while game._importer != null and Time.get_ticks_msec() - started < 20000:
		await get_tree().process_frame
	_check(game._importer == null and game._car != null and game._hud.panel_shown()
		and game._hud._status.text.contains("Import finished"), "the import finishes in the game")
	_check(game._store.coverage(Vector2i(1570, -5183)) == "full",
		"the game knows the imported area")
	game.queue_free()
	await _frames(2)
	return true


func _test_buildings() -> bool:
	var builder_script = load("res://src/buildings/building_builder.gd")
	var flat := func(_point: Vector2) -> float: return 0.0
	var house := PackedVector2Array([Vector2(0, 0), Vector2(12, 0), Vector2(12, 8),
		Vector2(0, 8), Vector2(0, 0)])
	var builder = builder_script.new()
	builder.add(house, {"building": "house"}, 5, flat)
	var top := 0.0
	for vertex in builder.vertices:
		top = maxf(top, vertex.y)
	_check(builder.count == 1 and builder.solid.size() == 24, "a house has four solid walls")
	_check(top > 3.5 and top < 6.0, "a house has a raised roof: %.1f m" % top)
	var outward := true
	for i in builder.vertices.size():
		var normal: Vector3 = builder.normals[i]
		if absf(normal.y) < 0.01 and builder.vertices[i].y < 2.0:
			var out: Vector3 = builder.vertices[i] - Vector3(6.0, builder.vertices[i].y, 4.0)
			outward = outward and normal.dot(out) > 0.0
	_check(outward, "walls face outwards")
	var tall = builder_script.new()
	tall.add(house, {"building": "office", "height": "30 m"}, 6, flat)
	var highest := 0.0
	for vertex in tall.vertices:
		highest = maxf(highest, vertex.y)
	_check(absf(highest - 30.0) < 0.1, "the mapped height is used: %.1f m" % highest)
	var block = builder_script.new()
	block.add(house, {"building": "office", "height": "12 m", "roof:shape": "flat"}, 9, flat)
	var roof_y := 0.0
	for i in block.vertices.size():
		if block.normals[i].y > 0.9:
			roof_y = maxf(roof_y, block.vertices[i].y)
	_check(absf(roof_y - 11.45) < 0.05, "a flat roof has a rim round it: %.2f m" % roof_y)
	var twice = builder_script.new()
	twice.add(house, {"building": "office", "height": "9 m"}, 10, flat)
	twice.add(house, {"building": "office", "height": "9 m"}, 11, flat)
	var west := {}
	for vertex in twice.solid:
		if vertex.x < 0.01:
			west[snappedf(vertex.x, 0.01)] = true
	_check(west.size() == 2, "walls in the same place are held apart: %s" % str(west.keys()))
	var passage = builder_script.new()
	passage.set_roads([{"kind": "residential", "tags": {},
		"points": PackedVector2Array([Vector2(6, -20), Vector2(6, 20)])}])
	passage.add(house, {"building": "house"}, 7, flat)
	var open_way := true
	for vertex in passage.solid:
		open_way = open_way and absf(vertex.x - 6.0) > 3.9
	_check(passage.solid.size() == 36 and open_way, "a road through a building leaves it open")
	var raised = builder_script.new()
	raised.add(house, {"building:part": "yes", "min_height": "10 m", "height": "15 m"}, 8, flat)
	var foot := INF
	for vertex in raised.vertices:
		foot = minf(foot, vertex.y)
	_check(foot < 0.0, "a part with nothing under it reaches the ground")
	# A house facing a street gets a doorway to walk through, and rooms behind it.
	var fronted = builder_script.new()
	fronted.set_roads([{"kind": "residential", "tags": {},
		"points": PackedVector2Array([Vector2(-30, -20), Vector2(40, -20)])}])
	fronted.add(house, {"building": "house"}, 7, flat)
	_check(fronted.entrances.size() == 1 and fronted.solid.size() == 36,
		"a house facing a street has a doorway cut in its front wall")
	if fronted.entrances.size() == 1:
		var door: Dictionary = fronted.entrances[0]
		var x0: float = (door["a"] as Vector2).x + (door["along"] as Vector2).x * float(door["from"])
		var x1: float = (door["a"] as Vector2).x + (door["along"] as Vector2).x * float(door["to"])
		var blocked := false
		var lintel := false
		for vertex in fronted.solid:
			if absf(vertex.z) < 0.01 and vertex.y < 2.0 and vertex.x > minf(x0, x1) + 0.01 \
					and vertex.x < maxf(x0, x1) - 0.01:
				blocked = true
			if absf(vertex.z) < 0.01 and absf(vertex.y - 2.1) < 0.01:
				lintel = true
		_check(lintel and not blocked and absf(x1 - x0) >= 0.99, "the doorway is open at walking height under a lintel")
		var rooms = load("res://src/buildings/house_interior.gd").new().create(door, flat,
			StandardMaterial3D.new())
		_check(rooms != null, "a house gets rooms behind its doorway")
		if rooms != null:
			var mesh_node: MeshInstance3D = rooms.get_child(0)
			var count: int = mesh_node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
			var faces: PackedVector3Array = rooms.get_child(1).get_child(0).shape.get_faces()
			_check(count > 400 and faces.size() > 150, "the rooms have a floor, walls, windows and furniture: %d vertices" % count)
			var middle: Vector2 = (door["a"] as Vector2) + (door["along"] as Vector2) * (float(door["from"]) + float(door["to"])) * 0.5
			var landing: Vector2 = middle - (door["out"] as Vector2) * 0.9
			var in_the_way := false
			for vertex in faces:
				if vertex.y > 0.1 and vertex.y < 1.8 and Vector2(vertex.x, vertex.z).distance_to(landing) < 0.6:
					in_the_way = true
			_check(not in_the_way, "nothing stands just inside the front door")
			var leaf: Node3D = rooms.get_meta("leaf", null)
			_check(leaf != null and leaf.get_child_count() == 2 and leaf.get_child(1) is StaticBody3D,
				"the front door is a solid leaf that can be swung")
			rooms.free()
	var parser = load("res://src/map/osm_json_parser.gd")
	var text := """{"elements":[{"type":"way","id":9,"tags":{"building":"yes"},"geometry":[
{"lat":-43.53,"lon":172.63},{"lat":-43.53,"lon":172.6301},{"lat":-43.5301,"lon":172.6301}]}]}"""
	_check(parser.parse(text, false)["data"].buildings.size() == 1, "buildings are read")
	return true


## One made-up elevation tile in which the ground rises to the east.
func _test_terrain() -> bool:
	var tiles_script = load("res://src/terrain/elevation_tiles.gd")
	var tiles = tiles_script.new(TEMP + "/elevation")
	var image := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
	for x in 256:
		for y in 256:
			image.set_pixel(x, y, Color8(128, x, 0))  # Height = x metres.
	var png := image.save_png_to_buffer()
	var tile := Vector3i(floori(tiles_script.tile_x(ORIGIN_LON, 14)),
		floori(tiles_script.tile_y(ORIGIN_LAT, 14)), 14)
	_check(not tiles.any(), "no hills before a download")
	_check(not tiles.save(tile, "not a picture".to_utf8_buffer()), "a damaged tile is refused")
	_check(tiles.save(tile, png) and tiles.any() and tiles.covers(ORIGIN_LAT, ORIGIN_LON),
		"an elevation tile is saved")
	_check(absf(tiles.heights_of(tile)[256 + 100] - 100.0) < 0.01, "heights are decoded")
	var sampler = load("res://src/terrain/elevation_sampler.gd").new(tiles)
	var middle_lon := (tile.x + 0.5) / float(1 << 14) * 360.0 - 180.0
	var height: float = sampler.height(ORIGIN_LAT, middle_lon)
	_check(absf(height - 127.5) < 0.1, "height between pixels: %.2f" % height)
	_check(is_nan(sampler.height(-41.0, 175.0)), "no height where there is no data")

	var frame = _frame_at_origin()
	var cell := Vector2i(1570, -5181)
	var job = load("res://src/streaming/chunk_builder.gd").new()
	job.cell = cell
	job.path = ""
	job.frame = frame
	job.tiles = tiles
	job.run()
	_check(job.result["error"] == "" and not job.result["ground"].is_empty(),
		"a cell with only hills builds")
	var grid_script = load("res://src/terrain/height_grid.gd")
	var terrain = grid_script.new()
	terrain.setup(sampler, job._geo_of)
	terrain.add_roads([{"width": 7.0,
		"points": PackedVector2Array([Vector2(300, 100), Vector2(300, 900)])}])
	# The cell is placed so that some of it lies on the tile.
	var road := PackedVector3Array([Vector3(100, 0.02, 100), Vector3(160, 0.02, 100),
		Vector3(160, 0.02, 170)])
	var laid: PackedVector3Array = terrain.drape(road)
	var follows := laid.size() >= 3
	var area := 0.0
	for i in range(0, laid.size(), 3):
		var a := Vector2(laid[i].x, laid[i].z)
		var b := Vector2(laid[i + 1].x, laid[i + 1].z)
		var c := Vector2(laid[i + 2].x, laid[i + 2].z)
		area += absf((b - a).cross(c - a)) * 0.5
		var centre := (laid[i] + laid[i + 1] + laid[i + 2]) / 3.0
		follows = follows and absf(centre.y - terrain.height(Vector2(centre.x, centre.z))
			- 0.02) < 0.01
	_check(follows, "roads lie on the ground")
	_check(absf(area - 2100.0) < 1.0, "cutting a road keeps its area: %.1f" % area)
	if not terrain.flat:
		_check(absf(terrain.height(Vector2(296.5, 500)) - terrain.height(Vector2(303.5, 500)))
			< 0.05, "the ground is level across a road")
	if not terrain.flat:
		var river = grid_script.new()
		river.setup(sampler, job._geo_of)
		var line := PackedVector2Array([Vector2(300, 100), Vector2(300, 900)])
		river.add_channels([line])
		var bank: float = river.road_height(Vector2(300, 500))
		_check(absf(bank - river.height(Vector2(300, 500)) - 2.8) < 0.01,
			"a river bed is cut, but road height ignores it")
		var beside = grid_script.new()
		beside.setup(sampler, job._geo_of)
		beside.add_roads([{"width": 7.0, "points": line}])
		beside.add_channels([line])
		_check(is_equal_approx(beside.height(Vector2(300, 500)),
			beside.road_height(Vector2(300, 500))), "no river bed under a road")
	if not terrain.flat:
		var coast = grid_script.new()
		coast.setup(sampler, job._geo_of)
		# Drawn northwards (towards -Z), so the sea is to the east.
		coast.add_coast([PackedVector2Array([Vector2(505, 1100), Vector2(505, 500),
			Vector2(505, -100)])])
		_check(coast.is_sea(Vector2(555, 500)) and coast.is_sea(Vector2(905, 305)),
			"the sea is on the right of the coastline")
		_check(not coast.is_sea(Vector2(455, 500)) and not coast.is_sea(Vector2(105, 805)),
			"land is on its left")
		_check(is_zero_approx(coast.height(Vector2(755, 500))), "the sea is at sea level")
		var shore: Dictionary = coast.build_mesh()
		var seen := {}
		for uv in shore["arrays"][Mesh.ARRAY_TEX_UV]:
			seen[snappedf(uv.x, 0.1)] = true
		_check(seen.size() == 3, "the mesh marks land, shallows and deep water")
		var causeway = grid_script.new()
		causeway.setup(sampler, job._geo_of)
		causeway.add_roads([{"width": 7.0,
			"points": PackedVector2Array([Vector2(700, 100), Vector2(700, 900)])}])
		causeway.add_coast([PackedVector2Array([Vector2(505, 1100), Vector2(505, -100)])])
		_check(not causeway.is_sea(Vector2(701, 505)), "a road over the water stays on land")
	var offsets: PackedFloat64Array = load("res://src/terrain/far_builder.gd").offsets()
	_check(offsets[0] == -150000.0 and offsets[offsets.size() - 1] == 150000.0
		and offsets.size() < 220, "distant landscape grid: %d lines" % offsets.size())
	var downloader = load("res://src/terrain/elevation_downloader.gd")
	var wanted: Array = downloader.missing_tiles(tiles, ORIGIN_LAT, ORIGIN_LON)
	_check(not wanted.has(tile) and wanted.size() > 20 and wanted.size() < 120,
		"%d elevation tiles requested for a new area" % wanted.size())
	return true


## Trees and detailed landmarks.
func _test_detail() -> bool:
	var parser = load("res://src/map/osm_json_parser.gd")
	var text := """{"elements":[
{"type":"node","id":1,"lat":-43.53,"lon":172.63,"tags":{"natural":"tree"}},
{"type":"node","id":2,"lat":-43.531,"lon":172.63,"tags":{"man_made":"chimney"}},
{"type":"way","id":3,"tags":{"natural":"wood"},"geometry":[
{"lat":-43.53,"lon":172.63},{"lat":-43.53,"lon":172.631},{"lat":-43.531,"lon":172.631}]},
{"type":"relation","id":4,"tags":{"type":"multipolygon","building":"church"},"members":[
{"type":"way","role":"outer","geometry":[{"lat":-43.53,"lon":172.63},
{"lat":-43.53,"lon":172.631},{"lat":-43.531,"lon":172.631}]},
{"type":"way","role":"outer","geometry":[{"lat":-43.53,"lon":172.63},
{"lat":-43.531,"lon":172.63},{"lat":-43.531,"lon":172.631}]}]}]}"""
	var data = parser.parse(text, false)["data"]
	_check(data.trees.size() == 2 and data.greens.size() == 1, "trees and woods are read")
	_check(data.buildings.size() == 2, "towers and multi-part buildings are read")

	var planter = load("res://src/vegetation/tree_planter.gd").new()
	planter.setup(Rect2(0, 0, 1000, 1000), func(_point: Vector2) -> float: return 0.0)
	var line := PackedVector2Array([Vector2(0, 50), Vector2(100, 50)])
	planter.keep_clear(line, 10.0)
	planter.add_single(Vector2(20, 52))
	_check(planter.count == 0, "no tree on a road")
	planter.add_area(PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100),
		Vector2(0, 100)]), "wood")
	var clear := true
	for shape in planter.placed:
		for tree in shape:
			clear = clear and absf(tree.origin.z - 50.0) >= 10.0
	_check(planter.count > 40 and clear, "a wood is planted beside the road: %d" % planter.count)
	var meshes: Array = load("res://src/vegetation/tree_meshes.gd").make(Vector3.UP)
	_check(meshes.size() == 2 and meshes[0].get_surface_count() > 0, "tree shapes are made")

	var spire = load("res://src/buildings/building_builder.gd").new()
	spire.add(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10),
		Vector2(0, 10)]), {"building": "yes", "height": "30", "roof:shape": "pyramidal",
		"roof:height": "10"}, 8, func(_point: Vector2) -> float: return 0.0)
	var highest := 0.0
	var pointed := true
	for vertex in spire.vertices:
		highest = maxf(highest, vertex.y)
		if vertex.y > 29.9:
			pointed = pointed and Vector2(vertex.x, vertex.z).distance_to(Vector2(5, 5)) < 0.5
	_check(absf(highest - 30.0) < 0.1 and pointed, "a spire reaches a point: %.1f" % highest)
	return true


## Made-up ground: a dip or a hill between x = 45 and x = 155.
class FakeTerrain:
	var middle := 0.0

	func height(point: Vector2) -> float:
		return middle if point.x > 45.0 and point.x < 155.0 else 0.0

	func road_height(_point: Vector2) -> float:
		return 0.0

	func natural(point: Vector2) -> float:
		return height(point)


func _test_structures() -> bool:
	var script = load("res://src/structures/structure_builder.gd")
	var graph_script = load("res://src/roads/road_graph.gd")
	var built: Array = []
	for tags in [{"bridge": "yes", "layer": "1"}, {"tunnel": "yes", "layer": "-1"}]:
		var roads := [
			_road("residential", [1, 2], [Vector2(0, 0), Vector2(40, 0)]),
			_road("residential", [2, 3], [Vector2(40, 0), Vector2(160, 0)], tags),
			_road("residential", [3, 4], [Vector2(160, 0), Vector2(200, 0)]),
		]
		var parts: Array = script.split(roads)
		_check(parts[0].size() == 2 and parts[1].size() == 1, "%s road set apart" % tags.keys()[0])
		var graph = graph_script.new()
		graph.build(parts[0], FlatFrame.new())
		var ground := FakeTerrain.new()
		ground.middle = -8.0 if tags.has("bridge") else 30.0
		var structures = script.new()
		structures.build(parts[1], graph.ways, FlatFrame.new(), ground,
			Rect2(-100, -100, 400, 200))
		built.append([structures, ground])

	var bridge = built[0][0]
	var level: bool = not bridge.road.is_empty()
	for vertex in bridge.road:
		level = level and absf(vertex.y - 0.02) < 0.01
	_check(level, "a bridge deck stays level over a dip")
	var lowest := 0.0
	for vertex in bridge.vertices:
		lowest = minf(lowest, vertex.y)
	_check(lowest < -7.0 and not bridge.solid.is_empty(), "a bridge has piers and side walls")
	var steel := 0
	var kerb := 0
	for tint in bridge.colors:
		if tint.is_equal_approx(bridge.STEEL):
			steel += 1
		elif tint.is_equal_approx(bridge.KERB_COLOR):
			kerb += 1
	_check(steel > 0 and kerb > 0, "a bridge has a steel rail on a concrete kerb: %d steel, %d kerb vertices" % [steel, kerb])
	var crash_height := 0.0
	for vertex in bridge.solid:
		crash_height = maxf(crash_height, vertex.y)
	_check(crash_height >= 0.8, "the bridge crash wall is still tall enough to stop a car")

	# A bridge crossing a road is raised so that the road fits under it.
	var long_roads := [
		_road("residential", [1, 2], [Vector2(-100, 0), Vector2(0, 0)]),
		_road("residential", [2, 3], [Vector2(0, 0), Vector2(60, 0)], {"bridge": "yes"}),
		_road("residential", [3, 4], [Vector2(60, 0), Vector2(200, 0)]),
		_road("residential", [5, 6], [Vector2(30, -80), Vector2(30, 80)]),
	]
	var apart: Array = script.split(long_roads)
	apart = script.add_ramps(apart[0], apart[1], FlatFrame.new())
	_check(apart[1].size() == 3, "ramps are added at both ends of the bridge")
	var under = graph_script.new()
	under.build(apart[0], FlatFrame.new())
	var over = script.new()
	over.build(apart[1], under.ways, FlatFrame.new(), FakeTerrain.new(),
		Rect2(-500, -500, 1000, 1000))
	var lowest_over := INF
	for vertex in over.road:
		if absf(vertex.x - 30.0) < 5.0:
			lowest_over = minf(lowest_over, vertex.y)
	_check(lowest_over - script.DECK_THICKNESS > 4.0,
		"a car fits under a bridge: %.1f m" % lowest_over)

	# A bridge over a railway line is raised, with ramps, and has its rail where the track is clear.
	var rail_roads := [
		_road("residential", [1, 2], [Vector2(-100, 0), Vector2(0, 0)]),
		_road("residential", [2, 3], [Vector2(0, 0), Vector2(60, 0)], {"bridge": "yes"}),
		_road("residential", [3, 4], [Vector2(60, 0), Vector2(200, 0)]),
	]
	var track: Array = [{"points": PackedVector2Array([Vector2(30, -80), Vector2(30, 80)]), "width": 6.0}]
	var rail_split: Array = script.split(rail_roads)
	rail_split = script.add_ramps(rail_split[0], rail_split[1], FlatFrame.new(), track)
	_check(rail_split[1].size() == 3, "ramps are added to a bridge over a railway")
	var rail_ground = graph_script.new()
	rail_ground.build(rail_split[0], FlatFrame.new())
	var rail_over = script.new()
	rail_over.build(rail_split[1], rail_ground.ways, FlatFrame.new(), FakeTerrain.new(),
		Rect2(-500, -500, 1000, 1000), track)
	var lowest_rail := INF
	for vertex in rail_over.road:
		if absf(vertex.x - 30.0) < 5.0:
			lowest_rail = minf(lowest_rail, vertex.y)
	_check(lowest_rail - script.DECK_THICKNESS > 4.0,
		"a train fits under a road bridge: %.1f m" % lowest_rail)

	var tunnel = built[1][0]
	var floor_level: bool = not tunnel.road.is_empty()
	for vertex in tunnel.road:
		floor_level = floor_level and absf(vertex.y - 0.02) < 0.01
	_check(floor_level and not tunnel.lining.is_empty(), "a tunnel runs level under a hill")
	_check(script.inside_tunnel(tunnel.tunnels, Vector3(100, 1, 0))
		and not script.inside_tunnel(tunnel.tunnels, Vector3(100, 30, 0)),
		"inside and above a tunnel are told apart")
	var openings: Array = tunnel.cuts(built[1][1])
	var faces := PackedVector3Array([
		Vector3(40, 0, -4), Vector3(50, 0, -4), Vector3(40, 0, 6),
		Vector3(40, 0, 50), Vector3(50, 0, 50), Vector3(40, 0, 60)])
	var kept: PackedVector3Array = script.open_ground(faces, openings)
	_check(not openings.is_empty() and kept.size() == 3, "the tunnel mouth is open")
	return true


## Choosing and saving squares automatically. Nothing is requested.
func _test_auto_download() -> bool:
	var script = load("res://src/map/auto_downloader.gd")
	var frame = _frame_at_origin()
	var grid = load("res://src/streaming/cell_grid.gd")
	var store = load("res://src/streaming/cell_store.gd").new(TEMP + "/auto_cells")
	store.world_frame = frame
	var x := 1570500.0
	var y := -5180500.0
	var here: Vector2i = grid.cell_of(x, y)
	var first: Array = script.next_cells(store, x, y, Vector2.RIGHT, {})
	_check(first.size() == 4 and first.has(here + Vector2i(1, 0)),
		"missing squares are chosen, ahead first: %s" % str(first))
	var other = load("res://src/streaming/cell_store.gd").new(TEMP + "/auto_cells")
	other.world_frame = frame
	other.save_area({"elements": [], "nz_detail": 6}, grid.geo_bounds_of(first, frame), frame)
	store.forget(first)
	var again: Array = script.next_cells(store, x, y, Vector2.RIGHT, {})
	var repeated := false
	for cell in again:
		repeated = repeated or first.has(cell)
	_check(not again.is_empty() and not repeated, "saved squares are not asked for again")
	var auto = script.new()
	auto.allowed = false
	_check(not auto.is_active() and auto.status() == "", "downloads are off in tests")
	auto.free()
	return true


## Fitting photo tiles onto a square, with made-up one-colour tiles.
func _test_aerial_photos() -> bool:
	var photos = load("res://src/imagery/photo_tiles.gd")
	var aerial = load("res://src/imagery/aerial_photos.gd")
	var frame = _frame_at_origin()
	var cell: Vector2i = load("res://src/streaming/cell_grid.gd").cell_of(1570500.0, -5180500.0)
	var plan: Dictionary = photos.plan(cell, frame, 16)
	var crop: Rect2i = plan["crop"]
	var u: Vector3 = plan["u"]
	var v: Vector3 = plan["v"]
	var inside := true
	var exact := true
	for x in [0.0, 500.0, 1000.0]:
		for z in [0.0, 500.0, 1000.0]:
			var at := Vector3(x, z, 1.0)
			var uv := Vector2(u.dot(at), v.dot(at))
			inside = inside and uv.x > 0.0 and uv.x < 1.0 and uv.y > 0.0 and uv.y < 1.0
			var pixel: PackedFloat64Array = photos.pixel_of(cell, frame, 16, x, z)
			var off := Vector2(uv.x * crop.size.x - (pixel[0] - crop.position.x),
				uv.y * crop.size.y - (pixel[1] - crop.position.y))
			exact = exact and off.length() < 1.0
	_check(inside, "the whole square lies inside its photo")
	_check(exact, "photo positions are right to within a pixel")
	var tiles: Array = plan["tiles"]
	_check(tiles.size() >= 4 and tiles.size() <= 25, "a coarse square needs %d tiles" % tiles.size())
	var folder := TEMP + "/imagery"
	var red := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	red.fill(Color(1.0, 0.0, 0.0))
	var bytes := red.save_webp_to_buffer()
	_check(photos.is_webp(bytes) and not photos.is_webp(PackedByteArray([1, 2, 3])),
		"photo files are recognised")
	var saved := true
	for i in tiles.size():
		# The first tile has no photo.
		saved = photos.save(folder, tiles[i], bytes if i > 0 else PackedByteArray()) and saved
	_check(saved, "photo tiles are saved")
	var small: Image = photos.compose(plan, folder, 256)
	_check(small != null and maxi(small.get_width(), small.get_height()) == 256
		and small.has_mipmaps(), "tiles are joined and reduced")
	var picture: Image = photos.compose(plan, folder, 4096)
	var middle := picture.get_pixel(picture.get_width() >> 1, picture.get_height() >> 1)
	_check(middle.r > 0.9 and middle.g < 0.1 and middle.a > 0.9, "the picture holds the photos")
	_check(picture.get_pixel(0, 0).a < 0.1, "a place without a photo stays clear")
	var key := "abcDEF123456abcDEF123456"
	_check(aerial.clean_key(" %s " % key) == key
		and aerial.clean_key("https://x.test/{z}.webp?api=%s&a=1" % key) == key
		and aerial.clean_key("not a key") == "", "keys are read from text or an address")
	_check(aerial.wanted_level(100.0, 0) == 2 and aerial.wanted_level(700.0, 2) == 2
		and aerial.wanted_level(700.0, 1) == 1 and aerial.wanted_level(1500.0, 2) == 1,
		"sharp photos only near the car")
	return true


## Street signs: tags to signs, where they stand, and the saved-cell flag.
func _test_signs() -> bool:
	var rules = load("res://src/signs/sign_rules.gd")
	_check(rules.speed_of({"maxspeed": "50"}) == 50 and rules.speed_of({"maxspeed": "48"}) == 50,
		"speed limit read and snapped to a sign")
	_check(rules.speed_of({"maxspeed": "30 mph"}) == 0 and rules.speed_of({"maxspeed": "none"}) == 0
		and rules.speed_of({}) == 0, "unusable speed limits give no sign")
	_check(rules.crossing_has_sign({"crossing": "zebra"}) and not rules.crossing_has_sign(
		{"crossing": "traffic_signals"}), "only marked crossings get a warning sign")
	_check(rules.direction_of("stop", {"direction": "forward"}) == "forward"
		and rules.direction_of("stop", {}) == "", "stop direction read")

	var data = load("res://src/map/map_data.gd").new()
	var graph = load("res://src/roads/road_graph.gd").new()
	var frame := FlatFrame.new()
	# A T junction: "Main Road" runs east to west (ids 1-2-3), "Side Street" comes
	# in from the north and ends on it at node 2. Main has a limit of 60, Side 30.
	var main_road := _road("residential", [1, 2, 3],
		[Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], {"maxspeed": "60"})
	main_road["name"] = "Main Road"
	var side := _road("residential", [4, 2], [Vector2(0, -100), Vector2(0, 0)],
		{"maxspeed": "30"})
	side["name"] = "Side Street"
	graph.build([main_road, side], frame)
	data.signs.append({"id": 2, "kind": "give_way", "lat": 0.0, "lon": 0.0, "tags": {}})
	data.signs.append({"id": 2, "kind": "crossing", "lat": 0.0, "lon": 0.0,
		"tags": {"crossing": "zebra"}})
	var planner = load("res://src/signs/sign_planner.gd").new()
	planner.plan(data, graph, load("res://src/terrain/height_grid.gd").new(),
		Rect2(-500.0, -500.0, 1000.0, 1000.0))
	var give_way: Array = []
	var speeds: Array = []
	var blades := 0
	var poles := 0
	for item in planner.items:
		if item["kind"] == "give_way":
			give_way.append(item)
		elif str(item["kind"]).begins_with("speed_"):
			speeds.append(item)
		elif item["kind"] == "blade":
			blades += 1
		elif item["kind"] == "blade_pole":
			poles += 1
	# Only the road that ends at the junction gives way, not the one running through.
	_check(give_way.size() == 1, "one give way sign at the T junction: %d" % give_way.size())
	if give_way.size() == 1:
		var at: Vector3 = give_way[0]["pos"]
		# Side Street runs south (towards +z) into the junction. On the left of
		# traffic heading south is the east side: x > 0. The sign is before the road, z < 0.
		_check(at.x > 0.0 and at.z < 0.0, "give way sign on the left, before the junction: %s" % str(at))
		# It faces the oncoming traffic, which is to the north: its front looks along -z.
		var look := Vector3(sin(float(give_way[0]["yaw"])), 0.0, cos(float(give_way[0]["yaw"])))
		_check(look.z < -0.99, "give way sign faces the oncoming traffic: %s" % str(look))
	_check(blades == 2 and poles == 1, "one street name pole with two blades (%d, %d)" % [blades, poles])
	var texts: Array = []
	for item in planner.items:
		if item["kind"] == "blade":
			texts.append(item["text"])
	_check(texts.has("Main Road") and texts.has("Side Street"), "blades carry both street names")
	# Side Street (30) joins Main Road (60): a 30 sign is needed, Main Road's limit
	# is unchanged at the through node, so Main's own ends (dead ends here) need none.
	var has_30 := false
	for item in speeds:
		has_30 = has_30 or item["kind"] == "speed_30"
	_check(has_30, "a 30 km/h sign where Side Street starts at the junction")
	_check(planner.solid.size() > 0 and planner.solid.size() % 36 == 0, "poles have collision")

	# Parsing a mapped stop node.
	var parser = load("res://src/map/osm_json_parser.gd")
	var text := JSON.stringify({"elements": [
		{"type": "node", "id": 77, "lat": -43.5, "lon": 172.6, "tags": {"highway": "stop"}},
		{"type": "node", "id": 78, "lat": -43.5, "lon": 172.6, "tags": {"highway": "street_lamp"}},
		{"type": "way", "id": 5, "nodes": [1, 2], "tags": {"highway": "residential"},
			"geometry": [{"lat": -43.5, "lon": 172.6}, {"lat": -43.501, "lon": 172.6}]}]})
	var parsed: Dictionary = parser.parse(text)
	_check(parsed["data"] != null and parsed["data"].signs.size() == 1
		and parsed["data"].signs[0]["id"] == 77 and parsed["data"].signs[0]["kind"] == "stop",
		"mapped stop node parsed as a sign point")

	# Saved squares remember whether they came with sign points.
	var grid = load("res://src/streaming/cell_grid.gd")
	var world = _frame_at_origin()
	var cells = load("res://src/streaming/cell_store.gd").new(TEMP + "/sign_cells")
	cells.world_frame = world
	var here: Vector2i = grid.cell_of(1570500.0, -5180500.0)
	var bounds: PackedFloat64Array = grid.geo_bounds_of([here], world)
	cells.save_area({"elements": [], "nz_detail": 2}, bounds, world)
	cells.forget([here])
	_check(cells.has_detail(here) and not cells.has_signs(here),
		"a square saved without sign points is flagged for another download")
	var auto = load("res://src/map/auto_downloader.gd")
	_check(auto.needs(cells, here), "such a square is downloaded again")
	cells.save_area({"elements": [], "nz_detail": 3}, bounds, world)
	cells.forget([here])
	_check(cells.has_signs(here) and not cells.has_shops(here) and auto.needs(cells, here),
		"a square saved without shop names is downloaded once more")
	cells.save_area({"elements": [], "nz_detail": 4}, bounds, world)
	cells.forget([here])
	_check(cells.has_shops(here) and not cells.has_signals(here) and auto.needs(cells, here),
		"a square saved without traffic signals is downloaded once more")
	cells.save_area({"elements": [], "nz_detail": 5}, bounds, world)
	cells.forget([here])
	_check(cells.has_signals(here) and not cells.has_stops(here) and auto.needs(cells, here),
		"a square saved without bus stops is downloaded once more")
	cells.save_area({"elements": [], "nz_detail": 6}, bounds, world)
	cells.forget([here])
	_check(cells.has_stops(here) and not auto.needs(cells, here),
		"a square saved with bus stops is not downloaded again")
	var model: Variant = load("res://assets/signs/nz_signs.glb")
	_check(model is PackedScene, "sign models file loads")
	if model is PackedScene:
		var meshes: Dictionary = load("res://src/signs/sign_library.gd").load_meshes()
		_check(meshes.has("sign_stop") and meshes.has("sign_speed_50") and meshes.has("sign_blade")
			and meshes.has("sign_blade_pole") and meshes.has("sign_pedestrian")
			and meshes.has("sign_give_way"), "sign models found by name: %s" % str(meshes.keys()))
	return true


func _test_shops() -> bool:
	var rules = load("res://src/shops/shop_rules.gd")
	_check(rules.category_of({"name": "Example Burgers", "amenity": "fast_food"}) == "food"
		and rules.category_of({"name": "Example Fuel", "amenity": "fuel"}) == "fuel"
		and rules.category_of({"name": "Example Shop", "shop": "supermarket"}) == "shop",
		"shops, food places and fuel stations are told apart")
	_check(rules.category_of({"amenity": "fast_food"}) == ""
		and rules.category_of({"name": "Empty", "shop": "vacant"}) == "",
		"places with no name, or empty shops, get no board")
	var text: String = rules.text_of({"name": "A very long shop name that will not fit on a board"})
	_check(text.length() <= rules.MAX_NAME, "a long name is shortened")
	var json := JSON.stringify({"elements": [
		{"type": "node", "id": 1, "lat": -43.5, "lon": 172.6,
			"tags": {"name": "Example Cafe", "amenity": "cafe"}},
		{"type": "way", "id": 2, "tags": {"name": "Example Fuel", "amenity": "fuel"},
			"geometry": [{"lat": -43.5, "lon": 172.6}, {"lat": -43.5, "lon": 172.601},
				{"lat": -43.501, "lon": 172.601}, {"lat": -43.5, "lon": 172.6}]}]})
	var parsed: Dictionary = load("res://src/map/osm_json_parser.gd").parse(json, false)
	_check(parsed["data"] != null and parsed["data"].shops.size() == 2,
		"a shop mapped as a point and one mapped as an outline are both read")
	var provider = load("res://src/map/osm_overpass_provider.gd").new()
	var query: String = provider.query_for(PackedFloat64Array([-43.6, 172.5, -43.5, 172.6]))
	provider.free()
	_check(query.contains("\"shop\"") and query.contains("fast_food"),
		"the map download asks for named shops and food places")
	return true


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		_lines.append("PASS  " + label)
	else:
		_failures.append(label)
		_lines.append("FAIL  " + label)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)


func _clean_up() -> void:
	_remove_folder(TEMP)
	DirAccess.remove_absolute("user://map_cache/%s.osm.json" % TEMP_REGION)


## Deletes a test folder and everything in it.
func _remove_folder(folder: String) -> void:
	if not folder.begins_with(TEMP) or not DirAccess.dir_exists_absolute(folder):
		return
	for file_name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + "/" + file_name)
	for folder_name in DirAccess.get_directories_at(folder):
		_remove_folder(folder + "/" + folder_name)
	DirAccess.remove_absolute(folder)


func _report() -> void:
	var summary := "ALL TESTS PASSED (%d checks)" % _passed
	if not _failures.is_empty():
		summary = "TESTS FAILED: %d failed, %d passed" % [_failures.size(), _passed]
	for line in _lines:
		print(line)
	print(summary)
	var label := RichTextLabel.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.text = summary + "\n\n" + "\n".join(PackedStringArray(_lines))
	label.selection_enabled = true
	add_child(label)
	if DisplayServer.get_name() == "headless":
		get_tree().quit(0 if _failures.is_empty() else 1)


func _test_street_edges() -> bool:
	# A crossroads of two wide town streets: four corners, kerbs and cycle lanes.
	var graph = load("res://src/roads/road_graph.gd").new()
	var script = load("res://src/roads/street_edges.gd")
	var main := {"kind": "secondary", "name": "Main", "tags": {"maxspeed": "50"},
		"width": 12.0, "points": PackedVector2Array([Vector2(-80, 0), Vector2.ZERO, Vector2(80, 0)]),
		"ids": PackedInt64Array([1, 2, 3])}
	var side := {"kind": "residential", "name": "Side", "tags": {}, "width": 9.5,
		"points": PackedVector2Array([Vector2(0, -80), Vector2.ZERO, Vector2(0, 80)]),
		"ids": PackedInt64Array([4, 2, 5])}
	graph.ways.assign([main, side])
	for way in graph.ways:
		for i in way["ids"].size():
			graph._add_node(way["ids"][i], way["points"][i])
			if i > 0:
				graph._connect(way["ids"][i - 1], way["ids"][i], way["width"] * 0.5)
	var flat = load("res://src/terrain/height_grid.gd").new()
	flat.flat = true
	var edges = script.new()
	edges.setup(graph.ways, [], flat, Rect2(-100, -100, 200, 200))
	edges.plan_corners(graph)
	_check(edges.corners == 4 and edges.gardens.size() >= 4, "four garden corners: %d" % edges.corners)
	edges.plan_streets(graph, [])
	_check(not edges.vertices.is_empty() and not edges.shrubs.is_empty(), "kerbs and shrubs made")
	_check(script.bike_width(main) >= 1.2, "main street has cycle lanes")
	_check(script.bike_width(side) == 0.0, "side street has none")
	var in_lanes := false
	for key in edges.shrubs:
		for placed in edges.shrubs[key]:
			var at := Vector2(placed.origin.x, placed.origin.z)
			in_lanes = in_lanes or absf(at.y) < 6.0 or absf(at.x) < 4.75
	_check(not in_lanes, "no shrubs on the road")
	# Road kit: cat's eyes down the middle of the main road, a drain grate at the kerb, and
	# nothing placed on the crossing itself.
	var studs := 0
	var grates := 0
	var in_junction := false
	for key in edges.kit:
		for placed in edges.kit[key]:
			if key[0] == "road_cat_eye":
				studs += 1
				_check(absf(placed.origin.z) < 0.01, "cat's eyes sit on the centre line")
			elif key[0] == "road_grate":
				grates += 1
			var at := Vector2(placed.origin.x, placed.origin.z)
			if key[0] != "road_grate":
				in_junction = in_junction or (absf(at.x) < 6.0 and absf(at.y) < 6.0)
	_check(studs >= 8, "cat's eyes placed on the main road: %d" % studs)
	_check(grates >= 2, "drain grates placed: %d" % grates)
	_check(not in_junction, "no road kit in the middle of the junction")
	return true
