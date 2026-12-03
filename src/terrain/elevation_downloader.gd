extends Node
## Downloads elevation tiles, one at a time, when the player asks or, while
## driving, when automatic downloading is on.
## The data is free and needs no account or key. Daily limits still apply.

const Tiles = preload("res://src/terrain/elevation_tiles.gd")

const PROVIDER_ID := "terrain_tiles"
const DEFAULT_URL := "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
const DEFAULT_LIMITS := {"max_requests_per_day": 600, "max_megabytes_per_day": 80,
	"max_response_megabytes": 2, "min_seconds_between_requests": 0}
## [zoom, metres around the player]: detail near, coarse far away.
const RINGS := [[14, 3500.0], [11, 25000.0], [8, 160000.0]]

signal finished(saved: int, error: String)

var tiles
var budget
## The "terrain" section of map_config.json.
var settings: Dictionary = {}
var _queue: Array[Vector3i] = []
var _total := 0
var _saved := 0
## The tiles saved by the latest download.
var saved_tiles: Array[Vector3i] = []
var _http: HTTPRequest


## The tiles still missing around a place, nearest ring first.
static func missing_tiles(elevation_tiles, lat: float, lon: float) -> Array[Vector3i]:
	var found: Array[Vector3i] = []
	for ring in RINGS:
		var zoom: int = ring[0]
		var north: float = ring[1] / 111320.0
		var east: float = north / maxf(cos(deg_to_rad(lat)), 0.1)
		for x in range(floori(Tiles.tile_x(lon - east, zoom)),
				floori(Tiles.tile_x(lon + east, zoom)) + 1):
			for y in range(floori(Tiles.tile_y(lat + north, zoom)),
					floori(Tiles.tile_y(lat - north, zoom)) + 1):
				var tile := Vector3i(x, y, zoom)
				if not elevation_tiles.has_tile(tile):
					found.append(tile)
	return found


func is_busy() -> bool:
	return _http != null


## "n of m" while downloading.
func progress() -> String:
	return "%d of %d" % [_total - _queue.size(), _total]


func start(wanted: Array[Vector3i]) -> void:
	if is_busy():
		return
	_queue = wanted.duplicate()
	_total = _queue.size()
	_saved = 0
	saved_tiles.clear()
	if _queue.is_empty():
		finished.emit(0, "")
		return
	_next()


func _next() -> void:
	if _queue.is_empty():
		_stop("")
		return
	var url := str(settings.get("url", DEFAULT_URL))
	if not url.begins_with("https://"):
		_stop("The terrain address in map_config.json must start with https://")
		return
	var limits: Dictionary = settings.get("limits", DEFAULT_LIMITS)
	var refusal: String = budget.refusal_reason(PROVIDER_ID, limits, false)
	if not refusal.is_empty():
		_stop(refusal)
		return
	if not budget.record_request(PROVIDER_ID):
		_stop("Could not save the usage count, so nothing was sent.")
		return
	var tile: Vector3i = _queue.pop_front()
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = 30.0
		add_child(_http)
		_http.request_completed.connect(_on_completed)
	var cap := int(float(limits.get("max_response_megabytes", 2)) * 1048576.0)
	_http.body_size_limit = mini(cap, budget.remaining_bytes(PROVIDER_ID, limits))
	_http.set_meta("tile", tile)
	var error := _http.request(url.format({"z": tile.z, "x": tile.x, "y": tile.y}),
		PackedStringArray(["User-Agent: NZDriving/0.5 (Godot hobby game)"]))
	if error != OK:
		_stop("Could not start the download (%s)." % error_string(error))


func _on_completed(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	budget.record_bytes(PROVIDER_ID, body.size())
	if result != HTTPRequest.RESULT_SUCCESS:
		_stop("Network error while downloading hills (result %d)." % result)
		return
	if code != 200:
		_stop("The elevation server returned HTTP %d." % code)
		return
	if not tiles.save(_http.get_meta("tile"), body):
		_stop("An elevation tile could not be saved.")
		return
	_saved += 1
	saved_tiles.append(_http.get_meta("tile"))
	# The request node is only free again after this signal has returned.
	_next.call_deferred()


func _stop(error: String) -> void:
	_queue.clear()
	if _http != null:
		_http.queue_free()
		_http = null
	finished.emit(_saved, error)
