extends "res://src/map/map_provider.gd"
## OpenStreetMap data from an Overpass API server, cached on disk.
## Usage policy: https://wiki.openstreetmap.org/wiki/Overpass_API

const Parser = preload("res://src/map/osm_json_parser.gd")
const CACHE_DIR := "user://map_cache"

## An area response, not yet read, for a caller that reads it on a worker thread.
signal raw_received(body: PackedByteArray, bounds: PackedFloat64Array)

## If true, area downloads are reported with raw_received.
var raw_areas := false
## If true, the next requests fetch only bridges and tunnels, whole. The main query cuts every way
## off at the edge of the area, which ends a long tunnel inside the hill.
var structures_only := false

var _http: HTTPRequest
## Bounds of the running area download; empty for the whole configured region.
var _area := PackedFloat64Array()


## Also the name under which requests are counted.
func provider_id() -> String:
	return str(settings.get("budget_id", "osm_overpass"))


func is_paid() -> bool:
	return false


func cache_path() -> String:
	return "%s/%s.osm.json" % [CACHE_DIR, region.get("id", "region")]


## [south, west, north, east] of the configured region.
func region_bounds() -> PackedFloat64Array:
	return PackedFloat64Array([
		region["south"], region["west"], region["north"], region["east"]])


func manual_query() -> String:
	return query_for(region_bounds())


func query_for(bounds: PackedFloat64Array) -> String:
	var bbox := "%.6f,%.6f,%.6f,%.6f" % [bounds[0], bounds[1], bounds[2], bounds[3]]
	var roads := "|".join(PackedStringArray(Parser.DRIVABLE))
	if structures_only:
		# No global bounding box here: it would cut the geometry off again. Each statement
		# filters by the box instead, and the ways come back with all their points.
		return "\n".join(PackedStringArray([
			"[out:json][timeout:%d];" % mini(90, int(settings.get("timeout", 120)) - 10),
			"(",
			"  way[\"highway\"~\"^(%s)$\"][\"tunnel\"~\"^(yes|avalanche_protector)$\"](%s);" % [roads, bbox],
			"  way[\"highway\"~\"^(%s)$\"][\"bridge\"][\"bridge\"!=\"no\"](%s);" % [roads, bbox],
			");",
			"out body geom qt;",
		]))
	var waterways := "|".join(PackedStringArray(Parser.WATERWAYS))
	var places := "|".join(PackedStringArray(Parser.ShopRules.AMENITY.keys()))
	var tourism := "|".join(PackedStringArray(Parser.ShopRules.TOURISM.keys()))
	return "\n".join(PackedStringArray([
		# The server is asked to give up shortly before the game does.
		"[out:json][timeout:%d][maxsize:67108864][bbox:%s];" % [
			mini(90, int(settings.get("timeout", 120)) - 10), bbox],
		"(",
		"  way[\"highway\"~\"^(%s)$\"];" % roads,
		"  way[\"waterway\"~\"^(%s)$\"];" % waterways,
		"  way[\"natural\"~\"^(water|coastline)$\"];",
		"  way[\"building\"];",
		"  way[\"building:part\"];",
		"  relation[\"building\"];",
		"  relation[\"building:part\"];",
		"  node[\"natural\"=\"tree\"];",
		"  node[\"highway\"~\"^(stop|give_way)$\"];",
		"  node[\"highway\"=\"crossing\"][\"crossing\"~\"^(zebra|uncontrolled|marked|traffic_signals)$\"];",
		"  node[\"highway\"=\"traffic_signals\"];",
		"  node[\"highway\"=\"bus_stop\"];",
		"  way[\"amenity\"=\"parking\"];",
		"  node[\"highway\"=\"crossing\"][\"crossing_ref\"=\"zebra\"];",
		"  way[\"natural\"~\"^(wood|scrub|tree_row)$\"];",
		"  way[\"landuse\"=\"forest\"];",
		"  way[\"leisure\"~\"^(park|garden)$\"];",
		"  nwr[\"man_made\"~\"^(tower|chimney|mast|water_tower|lighthouse)$\"];",
		"  node[\"shop\"][\"name\"];",
		"  way[\"shop\"][\"name\"];",
		"  node[\"amenity\"~\"^(%s)$\"][\"name\"];" % places,
		"  way[\"amenity\"~\"^(%s)$\"][\"name\"];" % places,
		"  node[\"tourism\"~\"^(%s)$\"][\"name\"];" % tourism,
		"  way[\"tourism\"~\"^(%s)$\"][\"name\"];" % tourism,
		");",
		"out body geom qt;",
	]))


func has_local_data() -> bool:
	return FileAccess.file_exists(cache_path())


func saved_file() -> String:
	return cache_path() if has_local_data() else ""


func read_saved_region() -> Dictionary:
	if not has_local_data():
		return {"error": "No saved data yet."}
	var result: Dictionary = Parser.parse(FileAccess.get_file_as_string(cache_path()))
	if result["data"] == null:
		return {"error": "Saved file could not be used. %s" % result["error"]}
	return {"root": result["root"], "bounds": region_bounds(), "error": ""}


func load_local() -> void:
	if not has_local_data():
		load_failed.emit("No saved data yet.")
		return
	var result: Dictionary = Parser.parse(FileAccess.get_file_as_string(cache_path()))
	if result["data"] == null:
		load_failed.emit("Saved file could not be used. %s" % result["error"])
		return
	map_loaded.emit(result["data"], "saved file (no internet used)")


func is_busy() -> bool:
	return _http != null


func seconds_until_allowed() -> int:
	return budget.seconds_until_allowed(provider_id(), settings.get("limits", {}))


func download() -> void:
	_request(PackedFloat64Array())


func download_area(bounds: PackedFloat64Array) -> void:
	_request(bounds)


func _request(area: PackedFloat64Array) -> void:
	if _http != null:
		load_failed.emit("A download is already running.")
		return
	var endpoint := str(settings.get("endpoint", ""))
	if not endpoint.begins_with("https://"):
		load_failed.emit("The endpoint in map_config.json must start with https://")
		return
	var limits: Dictionary = settings.get("limits", {})
	var refusal: String = budget.refusal_reason(provider_id(), limits, is_paid())
	if not refusal.is_empty():
		load_failed.emit(refusal)
		return
	if not budget.record_request(provider_id()):
		load_failed.emit("Could not save the usage count, so nothing was sent.")
		return

	_area = area
	_http = HTTPRequest.new()
	_http.timeout = float(settings.get("timeout", 120))
	# Not on a separate thread: if the server stops answering, Godot waits for
	# that thread when the time runs out, and the whole game freezes.
	_http.use_threads = false
	_http.download_chunk_size = 262144  # Read once a frame, so in large pieces.
	_http.process_mode = Node.PROCESS_MODE_ALWAYS  # Carries on while paused.
	var response_cap := int(float(limits.get("max_response_megabytes", 32)) * 1048576.0)
	_http.body_size_limit = mini(response_cap, budget.remaining_bytes(provider_id(), limits))
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

	# The public server rejects generic User-Agent strings, so identify the app.
	var agent := "NZDriving/0.6 (Godot hobby game)"
	var contact := str(settings.get("contact", "")).strip_edges()
	if not contact.is_empty():
		agent = "NZDriving/0.6 (Godot hobby game; %s)" % contact
	var headers := PackedStringArray([
		"User-Agent: %s" % agent,
		"Content-Type: application/x-www-form-urlencoded",
	])
	var error := _http.request(endpoint, headers, HTTPClient.METHOD_POST,
		"data=" + query_for(region_bounds() if area.is_empty() else area).uri_encode())
	if error != OK:
		_finish()
		load_failed.emit("Could not start the download (%s)." % error_string(error))


func _on_request_completed(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	var received := maxi(body.size(), _http.get_downloaded_bytes())
	_finish()
	budget.record_bytes(provider_id(), received)
	if result == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		load_failed.emit("Response was larger than your configured size limit.")
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		var why := "Network error (result %d)." % result
		if result == HTTPRequest.RESULT_TIMEOUT:
			why = "The map server took too long to answer."
		elif result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE,
				HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR]:
			why = "Could not reach the map server (check your internet)."
		load_failed.emit(why)
		return
	if code != 200:
		load_failed.emit(http_problem(code))
		return
	if raw_areas and not _area.is_empty():
		raw_received.emit(body, _area)
		return
	var text := body.get_string_from_utf8()
	var whole_region := _area.is_empty()
	var parsed: Dictionary = Parser.parse(text, whole_region)
	if parsed["data"] == null:
		load_failed.emit(parsed["error"])
		return
	# Records which details were asked for, even where there turn out to be none.
	parsed["root"]["nz_detail"] = 6  # 6: bus stops and car parks were asked for too.
	if not whole_region:
		area_received.emit(parsed["root"], _area)
		return
	var source := "downloaded from OpenStreetMap"
	if not _save_cache(JSON.stringify(parsed["root"], "", false, true)):
		source += " (warning: could not save it to disk)"
	map_loaded.emit(parsed["data"], source)


## What a refusal from the server means.
static func http_problem(code: int) -> String:
	if code == 429:
		return "The free map server asks for fewer requests (HTTP 429). Wait a few minutes."
	if code == 504:
		return "The free map server is too busy right now (HTTP 504). Try again in a few minutes."
	if code == 502 or code == 503:
		return "The free map server is busy or restarting (HTTP %d)." % code
	return "Server returned HTTP %d. It may be busy: wait a few minutes, or use the manual method in README.md." % code


## Writes to a temporary file first so a good cache is not left half-written.
func _save_cache(text: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(CACHE_DIR) != OK:
		return false
	var temp := cache_path() + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return false
	return DirAccess.rename_absolute(temp, cache_path()) == OK


func _finish() -> void:
	if _http != null:
		_http.queue_free()
		_http = null
