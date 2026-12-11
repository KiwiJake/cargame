extends RefCounted
## Reads railway data into a RailNetwork. Two formats, so that the source can change without
## touching the game:
##   - Overpass JSON (OpenStreetMap, "out body geom"), the format the downloader saves;
##   - GeoJSON (for example an export of a KiwiRail or LINZ layer), in WGS84 or NZTM2000.
## Run it on a worker thread: a whole-country file has hundreds of thousands of points.
##
## Usage:
##   var importer = RailImporter.new()
##   importer.add_overpass(text, "OpenStreetMap contributors")
##   importer.add_geojson(text, "KiwiRail", {"licence": "...", "kind": "main"})
##   importer.finish()          # builds the graph
##   importer.network.save("user://rail/network.bin")

const Network = preload("res://src/rail/rail_network.gd")
const NztmProjection = preload("res://src/geo/nztm_projection.gd")

const OSM_LICENCE := "ODbL 1.0"
const OSM_CREDIT := "© OpenStreetMap contributors"
const SERVICE_KINDS := ["siding", "yard", "spur", "crossover"]
const WAY_RAILWAYS := ["rail", "light_rail", "narrow_gauge"]
const STATION_RAILWAYS := ["station", "halt"]

var network = Network.new()
## Lines of text saying what was read, for the player or the log.
var report: Array[String] = []
var _projection = NztmProjection.new()
var _seen_ways: Dictionary = {}
var _seen_points: Dictionary = {}


## Adds an Overpass JSON reply. Returns the number of features added, or -1 if the text
## is not usable.
func add_overpass(text: String, source_name := "OpenStreetMap") -> int:
	var root = JSON.parse_string(text)
	if not root is Dictionary or not root.get("elements") is Array:
		report.append("%s: not an Overpass JSON file." % source_name)
		return -1
	_add_source(source_name, OSM_LICENCE, OSM_CREDIT)
	var added := 0
	var skipped := 0
	for element in root["elements"]:
		if not element is Dictionary:
			continue
		var tags: Dictionary = element.get("tags", {})
		var kind := str(element.get("type", ""))
		var id := int(element.get("id", 0))
		var tag := "%s%d" % [kind[0] if not kind.is_empty() else "?", id]
		if _seen_points.has(tag):
			continue  # The same object in two downloads.
		if kind == "way":
			var xy := _way_points(element.get("geometry", []))
			if xy.size() < 4:
				skipped += 1
				continue
			var railway := str(tags.get("railway", ""))
			if railway in WAY_RAILWAYS and not _is_unused(tags):
				_seen_points[tag] = true
				network.ways.append(_osm_way(id, tags, xy))
				added += 1
			elif railway in STATION_RAILWAYS or (str(tags.get("public_transport", "")) == "station"
					and str(tags.get("train", "")) == "yes"):
				# A station drawn as an outline: its centre stands for it.
				var low_x := xy[0]
				var high_x := xy[0]
				var low_y := xy[1]
				var high_y := xy[1]
				for i in range(0, xy.size() - 1, 2):
					low_x = minf(low_x, xy[i])
					high_x = maxf(high_x, xy[i])
					low_y = minf(low_y, xy[i + 1])
					high_y = maxf(high_y, xy[i + 1])
				_seen_points[tag] = true
				network.stations.append({"name": str(tags.get("name", "")),
					"kind": railway if railway in STATION_RAILWAYS else "station",
					"x": (low_x + high_x) * 0.5, "y": (low_y + high_y) * 0.5})
				added += 1
			elif railway == "platform" or str(tags.get("public_transport", "")) == "platform" \
					and str(tags.get("train", "")) == "yes":
				_seen_points[tag] = true
				var closed: bool = xy.size() >= 8 and absf(xy[0] - xy[xy.size() - 2]) < 0.5 \
					and absf(xy[1] - xy[xy.size() - 1]) < 0.5
				network.platforms.append({"name": str(tags.get("name", "")), "xy": xy,
					"closed": closed})
				added += 1
		elif kind == "node":
			if not element.has("lat") or not element.has("lon"):
				continue
			var grid := _grid(float(element["lat"]), float(element["lon"]))
			var railway := str(tags.get("railway", ""))
			if railway in STATION_RAILWAYS or (str(tags.get("public_transport", "")) == "station"
					and str(tags.get("train", "")) == "yes"):
				railway = railway if railway in STATION_RAILWAYS else "station"
				_seen_points[tag] = true
				network.stations.append({"name": str(tags.get("name", "")), "kind": railway,
					"x": grid[0], "y": grid[1]})
				added += 1
			elif railway == "level_crossing":
				_seen_points[tag] = true
				network.crossings.append({"x": grid[0], "y": grid[1],
					"barrier": str(tags.get("crossing:barrier", "no")) not in ["no", ""],
					"lights": str(tags.get("crossing:light", "no")) == "yes"
						or str(tags.get("crossing", "")) == "traffic_signals"})
				added += 1
			elif railway == "signal":
				_seen_points[tag] = true
				network.signals.append({"x": grid[0], "y": grid[1],
					"dir": str(tags.get("railway:signal:direction", ""))})
				added += 1
			elif railway == "switch":
				_seen_points[tag] = true
				network.switches.append({"x": grid[0], "y": grid[1]})
				added += 1
	report.append("%s: %d features read%s." % [source_name, added,
		(", %d without usable geometry" % skipped) if skipped > 0 else ""])
	return added


## Adds a GeoJSON text. options:
##   "crs"     "auto" (default), "wgs84" or "nztm"
##   "kind"    track kind for every line: "main" (default), "branch", "industrial", "service"
##   "name"    property holding the line name (default: tries name, linesection, line_name)
##   "points"  what Point features are: "station", "crossing", "signal" or "switch"
##   "licence" and "credit": recorded with the source and shown in the credits
## Returns the number of features added, or -1.
func add_geojson(text: String, source_name: String, options := {}) -> int:
	var root = JSON.parse_string(text)
	if not root is Dictionary:
		report.append("%s: not a GeoJSON file." % source_name)
		return -1
	_add_source(source_name, str(options.get("licence", "unknown (see the data provider)")),
		str(options.get("credit", source_name)))
	var features: Array = []
	_collect(root, features)
	var mode := str(options.get("crs", "auto")).to_lower()
	if mode == "auto":
		mode = _detect_crs(root, features)
	var kind := str(options.get("kind", "main"))
	var added := 0
	var ignored := 0
	for feature: Dictionary in features:
		var geometry: Dictionary = feature.get("geometry", {})
		var props: Dictionary = _lowercase(feature.get("properties", {}))
		var lines: Array = []
		match str(geometry.get("type", "")):
			"LineString":
				lines = [geometry.get("coordinates", [])]
			"MultiLineString":
				lines = geometry.get("coordinates", [])
			"Point":
				if _add_point(geometry.get("coordinates", []), props, options, mode):
					added += 1
				else:
					ignored += 1
				continue
			_:
				ignored += 1
				continue
		for line in lines:
			var xy := _line_points(line, mode)
			if xy.size() < 4:
				ignored += 1
				continue
			var name := ""
			for key in [str(options.get("name", "name")).to_lower(), "linesection", "line_name"]:
				if props.has(key) and str(props[key]) != "":
					name = str(props[key])
					break
			network.ways.append({"id": 0, "kind": kind, "name": name,
				"bridge": _truthy(props.get("bridge", false)),
				"tunnel": _truthy(props.get("tunnel", false)),
				"electrified": _truthy(props.get("electrified", false)),
				"speed": float(str(props.get("maxspeed", 0)).to_float()), "xy": xy})
			added += 1
	report.append("%s: %d features read%s." % [source_name, added,
		(", %d ignored" % ignored) if ignored > 0 else ""])
	return added


## Builds the graph and returns a summary line.
func finish() -> String:
	network.build_graph()
	var line := "%d ways, %d track pieces (%.0f km), %d stations, %d level crossings, %d platforms." % [
		network.ways.size(), network.edges.size(), network.track_length() / 1000.0,
		network.stations.size(), network.crossings.size(), network.platforms.size()]
	report.append(line)
	return line


# ------------------------------------------------------------------ helpers

func _add_source(source_name: String, licence: String, credit: String) -> void:
	for source: Dictionary in network.sources:
		if source["name"] == source_name:
			return
	network.sources.append({"name": source_name, "licence": licence, "credit": credit})


## [x, y] grid position in 64-bit numbers (a Vector2 would lose precision).
func _grid(lat: float, lon: float) -> PackedFloat64Array:
	var en: PackedFloat64Array = _projection.forward(lat, lon)
	return PackedFloat64Array([en[0], -en[1]])


func _way_points(geometry: Array) -> PackedFloat64Array:
	var xy := PackedFloat64Array()
	for point in geometry:
		if point is Dictionary and point.has("lat") and point.has("lon"):
			var en: PackedFloat64Array = _projection.forward(float(point["lat"]), float(point["lon"]))
			xy.append(en[0])
			xy.append(-en[1])
	return xy


func _osm_way(id: int, tags: Dictionary, xy: PackedFloat64Array) -> Dictionary:
	var kind := "main"
	var service := str(tags.get("service", ""))
	if service in SERVICE_KINDS:
		kind = "service"
	else:
		match str(tags.get("usage", "")):
			"branch":
				kind = "branch"
			"industrial":
				kind = "industrial"
			"tourism":
				kind = "branch"
	var bridge := str(tags.get("bridge", "no")) not in ["no", ""]
	var tunnel := str(tags.get("tunnel", "no")) in ["yes", "building_passage"]
	var electrified := str(tags.get("electrified", "no")) in ["contact_line", "yes", "rail", "4th_rail"]
	return {"id": id, "kind": kind, "name": str(tags.get("name", "")), "bridge": bridge,
		"tunnel": tunnel, "electrified": electrified, "speed": _speed(str(tags.get("maxspeed", ""))),
		"xy": xy}


## "80", "80 km/h" or "50 mph" in km/h; 0 if missing or not a number.
static func _speed(text: String) -> float:
	var value := text.to_float()
	if value <= 0.0:
		return 0.0
	return value * 1.609 if text.contains("mph") else value


static func _is_unused(tags: Dictionary) -> bool:
	return tags.has("disused") or tags.has("abandoned") or tags.has("razed") \
		or str(tags.get("railway", "")) == "abandoned" or str(tags.get("construction", "")) != ""


static func _truthy(value) -> bool:
	if value is bool:
		return value
	return str(value).to_lower() in ["yes", "true", "1", "y"]


static func _lowercase(source) -> Dictionary:
	var result: Dictionary = {}
	if source is Dictionary:
		for key in source:
			result[str(key).to_lower()] = source[key]
	return result


func _collect(node, into: Array) -> void:
	if not node is Dictionary:
		return
	match str(node.get("type", "")):
		"FeatureCollection":
			for feature in node.get("features", []):
				_collect(feature, into)
		"GeometryCollection":
			for geometry in node.get("geometries", []):
				into.append({"geometry": geometry, "properties": {}})
		"Feature":
			var geometry = node.get("geometry", {})
			if geometry is Dictionary and str(geometry.get("type", "")) == "GeometryCollection":
				for inner in geometry.get("geometries", []):
					into.append({"geometry": inner, "properties": node.get("properties", {})})
			else:
				into.append(node)
		"LineString", "MultiLineString", "Point":
			into.append({"geometry": node, "properties": {}})


## "wgs84" or "nztm": from the file's crs member, otherwise from the size of the numbers.
func _detect_crs(root: Dictionary, features: Array) -> String:
	var crs = root.get("crs", {})
	if crs is Dictionary:
		var label := str(crs.get("properties", {}).get("name", "")) if crs.get("properties") is Dictionary else ""
		if label.contains("2193"):
			return "nztm"
		if label.contains("4326") or label.contains("CRS84") or label.contains("4167"):
			return "wgs84"
	for feature: Dictionary in features:
		var geometry: Dictionary = feature.get("geometry", {})
		var coordinates = geometry.get("coordinates", [])
		while coordinates is Array and not coordinates.is_empty() and coordinates[0] is Array:
			coordinates = coordinates[0]
		if coordinates is Array and coordinates.size() >= 2:
			return "nztm" if absf(float(coordinates[0])) > 400.0 else "wgs84"
	return "wgs84"


func _line_points(line, mode: String) -> PackedFloat64Array:
	var xy := PackedFloat64Array()
	if not line is Array:
		return xy
	for point in line:
		if not point is Array or point.size() < 2:
			continue
		if mode == "nztm":
			xy.append(float(point[0]))
			xy.append(-float(point[1]))
		else:
			var en: PackedFloat64Array = _projection.forward(float(point[1]), float(point[0]))
			xy.append(en[0])
			xy.append(-en[1])
	return xy


func _add_point(coordinates, props: Dictionary, options: Dictionary, mode: String) -> bool:
	if not coordinates is Array or coordinates.size() < 2:
		return false
	var xy := _line_points([coordinates], mode)
	if xy.size() < 2:
		return false
	match str(options.get("points", "")):
		"station":
			network.stations.append({"name": str(props.get("name", "")), "kind": "station",
				"x": xy[0], "y": xy[1]})
		"crossing":
			network.crossings.append({"x": xy[0], "y": xy[1], "barrier": false, "lights": false})
		"signal":
			network.signals.append({"x": xy[0], "y": xy[1], "dir": ""})
		"switch":
			network.switches.append({"x": xy[0], "y": xy[1]})
		_:
			return false
	return true
