extends Node
## Downloads New Zealand's railways from OpenStreetMap (free, no key) in a few horizontal
## bands, saves each reply under user://rail/raw/ and then imports everything into
## user://rail/network.bin. Started by the player only (never automatic), limited by the same
## RequestBudget as the map downloads. Saved replies are reused, so an update only needs
## the bands you delete or ask to refresh.
##
## Usage policy of the server: https://overpass.private.coffee/ (any project, no fixed
## limit); the spare server is listed in config/map_config.json.

const Importer = preload("res://src/rail/rail_importer.gd")

## Used when config/map_config.json has no "rail" section.
const DEFAULT_ENDPOINT := "https://overpass-api.de/api/interpreter"
const DEFAULT_LIMITS := {"max_requests_per_day": 60, "max_megabytes_per_day": 400,
	"max_response_megabytes": 96, "min_seconds_between_requests": 20}
## Tried in turn when a server is busy (HTTP 502/503/504/429 or an error page).
const SPARE_ENDPOINTS: Array[String] = ["https://overpass.private.coffee/api/interpreter",
	"https://overpass.kumi.systems/api/interpreter",
	"https://overpass.openstreetmap.fr/api/interpreter"]
## Tries per band, spread over the servers, before giving up.
const MAX_ATTEMPTS := 8
## Seconds to wait before trying again after a busy answer.
const RETRY_WAIT := 25.0
const RAW_DIR := "user://rail/raw"
## Put GeoJSON files here (and optionally "<name>.options.json" next to each) to add or replace data.
const IMPORT_DIR := "user://rail/import"
const NETWORK_FILE := "user://rail/network.bin"
## Bands of latitude, south to north. Each reply stays far below the size limit.
const BANDS: Array[Array] = [[-47.5, -46.4], [-46.4, -45.5], [-45.5, -44.6], [-44.6, -43.7],
	[-43.7, -42.8], [-42.8, -41.8], [-41.8, -40.7], [-40.7, -39.6], [-39.6, -38.5],
	[-38.5, -37.6], [-37.6, -36.8], [-36.8, -34.0]]

signal progress(message: String)
signal finished(ok: bool, message: String)

var budget
var settings: Dictionary = {}
var busy := false
var _http: HTTPRequest
var _band := 0
var _attempt := 0
var _refresh := false
var _task := -1
var _importer
var _summary := ""


func is_busy() -> bool:
	return busy


## Starts the download of every band that is not saved yet (all of them if "refresh").
func start(refresh := false) -> void:
	if busy:
		return
	busy = true
	_refresh = refresh
	_band = 0
	DirAccess.make_dir_recursive_absolute(RAW_DIR)
	_next_band()


## Rebuilds the railway file from what is already saved, with no internet.
func start_import_only() -> void:
	if busy:
		return
	busy = true
	DirAccess.make_dir_recursive_absolute(IMPORT_DIR)
	_import_all()


## The bands plus one last small download: stations drawn as outlines, for the whole country.
func _parts() -> int:
	return BANDS.size() + 1


func band_path(index: int) -> String:
	return "%s/band_%d.json" % [RAW_DIR, index]


func _next_band() -> void:
	while _band < _parts() and not _refresh and FileAccess.file_exists(band_path(_band)):
		_band += 1
	if _band >= _parts():
		_import_all()
		return
	var servers: Array[String] = [str(settings.get("endpoint", DEFAULT_ENDPOINT))]
	servers.append_array(SPARE_ENDPOINTS)
	var endpoint: String = servers[_attempt % servers.size()]
	if not endpoint.begins_with("https://"):
		_fail("The rail endpoint in config/map_config.json must start with https://")
		return
	var limits: Dictionary = settings.get("limits", DEFAULT_LIMITS)
	var provider_id := "osm_rail"
	var refusal: String = budget.refusal_reason(provider_id, limits, false)
	if not refusal.is_empty():
		_fail(refusal)
		return
	if not budget.record_request(provider_id):
		_fail("Could not save the usage count, so nothing was sent.")
		return
	progress.emit("Downloading railways, part %d of %d..." % [_band + 1, _parts()])
	_http = HTTPRequest.new()
	_http.timeout = float(settings.get("timeout", 150))
	_http.use_threads = false
	_http.download_chunk_size = 262144
	_http.process_mode = Node.PROCESS_MODE_ALWAYS
	_http.body_size_limit = mini(int(float(limits.get("max_response_megabytes", 96)) * 1048576.0),
		budget.remaining_bytes(provider_id, limits))
	add_child(_http)
	_http.request_completed.connect(_on_done)
	var headers := PackedStringArray(["User-Agent: NZDriving/0.6 (Godot hobby game)",
		"Content-Type: application/x-www-form-urlencoded"])
	var error := _http.request(endpoint, headers, HTTPClient.METHOD_POST,
		"data=" + (station_query() if _band >= BANDS.size()
			else query_for(BANDS[_band][0], BANDS[_band][1])).uri_encode())
	if error != OK:
		_fail("Could not start the download (%s)." % error_string(error))


## Stations (and halts) mapped as outlines or as public-transport stops, whole country.
static func station_query() -> String:
	return "\n".join(PackedStringArray([
		"[out:json][timeout:90][maxsize:67108864][bbox:-47.5,165.5,-34.0,179.0];",
		"(",
		"  way[\"railway\"=\"station\"];",
		"  way[\"railway\"=\"halt\"];",
		"  way[\"public_transport\"=\"station\"][\"train\"=\"yes\"];",
		"  node[\"public_transport\"=\"station\"][\"train\"=\"yes\"];",
		");",
		"out body geom qt;",
	]))


## The Overpass query for one band across the whole width of the country.
static func query_for(south: float, north: float) -> String:
	var box := "%.4f,%.4f,%.4f,%.4f" % [south, 165.5, north, 179.0]
	return "\n".join(PackedStringArray([
		"[out:json][timeout:90][maxsize:67108864][bbox:%s];" % box,
		"(",
		"  way[\"railway\"=\"rail\"];",
		"  way[\"railway\"=\"light_rail\"];",
		"  way[\"railway\"=\"narrow_gauge\"];",
		"  way[\"railway\"=\"platform\"];",
		"  node[\"railway\"=\"station\"];",
		"  node[\"railway\"=\"halt\"];",
		"  node[\"railway\"=\"level_crossing\"];",
		"  node[\"railway\"=\"signal\"];",
		"  node[\"railway\"=\"switch\"];",
		");",
		"out body geom qt;",
	]))


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var received := maxi(body.size(), _http.get_downloaded_bytes())
	_http.queue_free()
	_http = null
	budget.record_bytes("osm_rail", received)
	if result != HTTPRequest.RESULT_SUCCESS:
		if _retry("network problem %d" % result):
			return
		_fail("Could not download the railways (network problem %d). Check your internet." % result)
		return
	if code != 200:
		# Busy or overloaded servers: wait and try the next one.
		if code in [429, 500, 502, 503, 504] and _retry("HTTP %d" % code):
			return
		_fail("The free map servers answered HTTP %d for every try. Wait a few minutes and press F9 again; finished parts are kept." % code)
		return
	var text := body.get_string_from_utf8()
	# A busy server can send an error page or an empty answer with code 200.
	if not text.contains("\"elements\""):
		# Keep what the server said, so that the cause can be read.
		var note := FileAccess.open("user://rail/last_reply.txt", FileAccess.WRITE)
		if note != null:
			note.store_string(text)
			note.close()
		if _retry(error_text(text).substr(0, 80)):
			return
		_fail("The map server sent no railway data: %s (full reply: user://rail/last_reply.txt)" % error_text(text))
		return
	var file := FileAccess.open(band_path(_band) + ".tmp", FileAccess.WRITE)
	if file == null:
		_fail("Could not save the download in %s." % ProjectSettings.globalize_path(RAW_DIR))
		return
	file.store_string(text)
	file.close()
	DirAccess.rename_absolute(band_path(_band) + ".tmp", band_path(_band))
	_band += 1
	_attempt = 0
	# Requests are spaced by the budget, so wait out the pause before the next one.
	var wait: int = budget.seconds_until_allowed("osm_rail", settings.get("limits", DEFAULT_LIMITS))
	if wait > 0 and _band < _parts():
		progress.emit("Waiting %d s before the next part (server courtesy)..." % wait)
		await get_tree().create_timer(float(wait) + 0.5).timeout
	_next_band()


## Waits, then tries the same band on the next server. False when the tries are used up.
func _retry(reason: String) -> bool:
	_attempt += 1
	if _attempt >= MAX_ATTEMPTS:
		_attempt = 0
		return false
	var servers: Array[String] = [str(settings.get("endpoint", DEFAULT_ENDPOINT))]
	servers.append_array(SPARE_ENDPOINTS)
	var failed: String = servers[(_attempt - 1) % servers.size()].get_slice("/", 2)
	progress.emit("%s is down or busy (%s). Trying another server in %d s (try %d of %d)..." % [
		failed, reason, int(RETRY_WAIT), _attempt + 1, MAX_ATTEMPTS])
	_retry_later()
	return true


func _retry_later() -> void:
	await get_tree().create_timer(RETRY_WAIT, true).timeout
	if busy:
		_next_band()


func _import_all() -> void:
	progress.emit("Reading the railways (this takes a minute)...")
	_task = WorkerThreadPool.add_task(_import_job, false, "Import railways")
	set_process(true)


func _process(_delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		set_process(false)
		busy = false
		if _importer == null or _importer.network.is_empty():
			finished.emit(false, "No railway data was found in the downloads.")
		else:
			finished.emit(true, _summary)


## Worker thread: reads every saved band into one network and saves it.
func _import_job() -> void:
	_importer = Importer.new()
	var exclusive := false
	DirAccess.make_dir_recursive_absolute(IMPORT_DIR)
	# Files from the import folder: GeoJSON (for example a KiwiRail or LINZ export).
	# "<name>.options.json" may hold {"kind", "crs", "name", "points", "licence", "credit",
	# "exclusive"}. With "exclusive": true the OpenStreetMap downloads are left out, which
	# avoids drawing the same line twice.
	for file_name in DirAccess.get_files_at(IMPORT_DIR):
		var lower := file_name.to_lower()
		if not (lower.ends_with(".geojson") or (lower.ends_with(".json") and not lower.ends_with(".options.json"))):
			continue
		var options := {}
		var options_path := "%s/%s.options.json" % [IMPORT_DIR, file_name.get_basename()]
		if FileAccess.file_exists(options_path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(options_path))
			if parsed is Dictionary:
				options = parsed
		exclusive = exclusive or bool(options.get("exclusive", false))
		_importer.add_geojson(FileAccess.get_file_as_string("%s/%s" % [IMPORT_DIR, file_name]),
			file_name, options)
	if not exclusive:
		for index in _parts():
			if FileAccess.file_exists(band_path(index)):
				_importer.add_overpass(FileAccess.get_file_as_string(band_path(index)),
					"OpenStreetMap contributors")
	_summary = _importer.finish()
	if not _importer.network.is_empty() and not _importer.network.save(NETWORK_FILE):
		_summary += " (could not save the file)"
	# A plain list of the station names found, to check the names used in services.json.
	var names := PackedStringArray()
	for station: Dictionary in _importer.network.stations:
		names.append(str(station.get("name", "")))
	names.sort()
	var list := FileAccess.open("user://rail/stations.txt", FileAccess.WRITE)
	if list != null:
		list.store_string("\n".join(names))
		list.close()


func _fail(message: String) -> void:
	busy = false
	if _http != null:
		_http.queue_free()
		_http = null
	finished.emit(false, message)


## The readable part of an Overpass error page ("Error: ... timed out"), without markup.
static func error_text(page: String) -> String:
	# Overpass explains itself in a "remark" ("runtime error: ...").
	for marker in ["runtime error", "Error:", "\"remark\""]:
		var at := page.find(marker)
		if at >= 0:
			return page.substr(at, 200).replace("\n", " ")
	var body := page
	var body_at := page.find("<body")
	if body_at >= 0:
		body = page.substr(body_at)
	var plain := RegEx.new()
	plain.compile("<[^>]*>")
	body = plain.sub(body, " ", true)
	body = " ".join(body.replace("\n", " ").split(" ", false))
	if body.is_empty():
		body = page.strip_edges().substr(0, 200)
	return body.substr(0, 260)
