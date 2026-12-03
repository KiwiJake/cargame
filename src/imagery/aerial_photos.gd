extends Node
## Puts aerial photographs from LINZ Basemaps on the ground and roofs near the
## car: sharp close by, coarser farther away. The photos are free but need the
## player's own LINZ key; without one nothing is requested. Downloaded tiles are
## kept on disk. Licence: CC BY 4.0, shown on screen while photos are visible.

const Grid = preload("res://src/streaming/cell_grid.gd")
const PhotoTiles = preload("res://src/imagery/photo_tiles.gd")
const SecretStore = preload("res://src/map/secret_store.gd")

const PROVIDER_ID := "linz_imagery"
const KEY_NAME := "LINZ_API_KEY"
const DEFAULT_URL := "https://basemaps.linz.govt.nz/v1/tiles/aerial/WebMercatorQuad/{z}/{x}/{y}.webp?api={key}"
const DEFAULT_LIMITS := {"max_requests_per_day": 20000, "max_megabytes_per_day": 600,
	"max_response_megabytes": 2, "min_seconds_between_requests": 0}
const KEY_PAGE := "https://basemaps.linz.govt.nz/"
const CREDIT_PAGE := "https://www.linz.govt.nz/data/linz-data/linz-basemaps/data-attribution"
const CREDIT := "Aerial photos: LINZ CC BY 4.0 © Imagery Basemap contributors\n" \
	+ "linz.govt.nz/data/linz-data/linz-basemaps/data-attribution"
const SETTINGS_PATH := "user://settings.cfg"
const SECRETS_PATH := "user://secrets.cfg"
## Squares closer than this get sharp photos, and keep them to the second distance.
const NEAR := 500.0
const NEAR_KEEP := 900.0
## Requests running at once, and seconds between starting them.
const PARALLEL := 4
const GAP := 0.08

## False in tests: then nothing is requested and no settings are written.
var allowed := true
var enabled := true
var folder := "user://imagery"
var problem := ""
var frame
var budget
var _url := DEFAULT_URL
var _limits: Dictionary = DEFAULT_LIMITS
var _zoom := [0, 16, 18]  # By level: 1 coarse, 2 sharp.
var _size := [0, 1024, 2048]
var _key := ""
var _shown: Dictionary = {}  # Vector2i -> {level, texture, u, v, chunk}
var _job: Dictionary = {}  # {cell, level, plan}
var _queue: Array[Vector3i] = []
var _active: Dictionary = {}  # HTTPRequest -> tile
var _idle: Array[HTTPRequest] = []
var _tries: Dictionary = {}  # Tile -> failed attempts
var _given_up: Dictionary = {}  # Tiles not asked for again this time.
var _task := -1
var _image: Image
var _gap_left := 0.0
var _wait_until := 0  # Time in milliseconds.
var _choose_at := 0
var _refused := false  # The server rejected the key.


func setup(config: Dictionary, request_budget, world_frame) -> void:
	frame = world_frame
	budget = request_budget
	var options: Dictionary = config.get("imagery", {})
	_url = str(options.get("url", DEFAULT_URL))
	_limits = options.get("limits", DEFAULT_LIMITS)
	_zoom = [0, clampi(int(options.get("far_zoom", 16)), 10, 19),
		clampi(int(options.get("near_zoom", 18)), 10, 20)]
	if allowed:
		var file := ConfigFile.new()
		if file.load(SETTINGS_PATH) == OK:
			enabled = bool(file.get_value("imagery", "photos", true))
		_key = clean_key(SecretStore.get_secret(KEY_NAME))


func has_key() -> bool:
	return _key != ""


## A key, taken from the key itself or from a web address containing "api=".
## Returns "" if the text does not look like a key.
static func clean_key(text: String) -> String:
	var value := text.strip_edges()
	var at := value.find("api=")
	if at >= 0:
		value = value.substr(at + 4).get_slice("&", 0).strip_edges()
	if value.length() < 20 or value.length() > 200:
		return ""
	for i in value.length():
		var letter := value.unicode_at(i)
		var fine := (letter >= 48 and letter <= 57) or (letter >= 65 and letter <= 90) \
			or (letter >= 97 and letter <= 122) or letter == 45 or letter == 95
		if not fine:
			return ""
	return value


## Saves the player's key outside the project. Text that is not a key is ignored.
func set_key(text: String) -> void:
	var key := clean_key(text)
	if key == "" or not allowed:
		return
	_key = key
	_refused = false
	problem = ""
	_wait_until = 0
	_given_up.clear()
	_tries.clear()
	var file := ConfigFile.new()
	file.load(SECRETS_PATH)  # Keeps any other keys.
	file.set_value("keys", KEY_NAME, key)
	if file.save(SECRETS_PATH) != OK:
		push_warning("Could not save the LINZ key.")


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_drop_job()
		problem = ""
	if not allowed:
		return
	var file := ConfigFile.new()
	file.load(SETTINGS_PATH)
	file.set_value("imagery", "photos", enabled)
	if file.save(SETTINGS_PATH) != OK:
		push_warning("Could not save the photo setting.")


## The text that must be on screen while photos are, or "".
func credit() -> String:
	return "" if _shown.is_empty() else CREDIT


## Call every frame while driving. "pos" is the car's ground position.
func tick(streamer, pos: Vector2, delta: float) -> void:
	_gap_left = maxf(_gap_left - delta, 0.0)
	_update_shown(streamer)
	if not enabled:
		return
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			_finish_picture(streamer)
		return
	var grid: PackedFloat64Array = streamer.grid_at(pos)
	if not _job.is_empty():
		# Give up a square that the car has left behind.
		if not streamer.chunks.has(_job["cell"]) or (_job["level"] == 2
				and Grid.distance_to(_job["cell"], grid[0], grid[1]) > NEAR_KEEP):
			_drop_job()
	if _job.is_empty():
		var now := Time.get_ticks_msec()
		if now < _choose_at:
			return
		_choose_at = now + 250
		_choose(streamer, grid[0], grid[1])
		if _job.is_empty():
			return
	if _queue.is_empty() and _active.is_empty():
		_start_picture()
	else:
		_send()


## Keeps photos on squares that were rebuilt, and forgets unloaded ones.
func _update_shown(streamer) -> void:
	for cell in _shown.keys():
		var entry: Dictionary = _shown[cell]
		var chunk = streamer.chunks.get(cell)
		if chunk == null or not enabled:
			if chunk != null:
				chunk.set_photo(null, Vector3.ZERO, Vector3.ZERO)
			_shown.erase(cell)
		elif chunk.get_instance_id() != entry["chunk"]:
			chunk.set_photo(entry["texture"], entry["u"], entry["v"])
			entry["chunk"] = chunk.get_instance_id()


## The level a square should have now, given the one it has.
static func wanted_level(distance: float, current: int) -> int:
	if distance < NEAR or (current == 2 and distance < NEAR_KEEP):
		return 2
	return 1


## Picks the next square: first a quick coarse picture for squares nearby that
## have none, then sharp ones close to the car, then the rest.
func _choose(streamer, x: float, y: float) -> void:
	if _key == "" or _refused or not allowed:
		return
	var best_score := INF
	var best := Vector2i.ZERO
	var best_level := 0
	for cell in streamer.chunks:
		if not streamer.chunks[cell].has_ground():
			continue
		var distance := Grid.distance_to(cell, x, y)
		var current: int = _shown[cell]["level"] if _shown.has(cell) else 0
		var want := wanted_level(distance, current)
		if current == want:
			continue
		var level := 1 if current == 0 else want
		var score := distance
		if current == 1:
			score = NEAR_KEEP + distance
		elif current == 2:
			score = NEAR
		if score < best_score:
			best_score = score
			best = cell
			best_level = level
	if best_level == 0:
		return
	var photo_plan := PhotoTiles.plan(best, frame, _zoom[best_level])
	_job = {"cell": best, "level": best_level, "plan": photo_plan}
	_queue.clear()
	for tile in photo_plan["tiles"]:
		if not _given_up.has(tile) and not FileAccess.file_exists(PhotoTiles.path_of(folder, tile)):
			_queue.append(tile)


func _drop_job() -> void:
	_job = {}
	_queue.clear()


func _send() -> void:
	if _queue.is_empty() or _active.size() >= PARALLEL or _gap_left > 0.0 \
			or Time.get_ticks_msec() < _wait_until or _key == "" or _refused or not allowed:
		return
	if not _url.begins_with("https://"):
		problem = "The photo address in map_config.json must start with https://"
		return
	var refusal: String = budget.refusal_reason(PROVIDER_ID, _limits, false)
	if refusal != "":
		problem = refusal
		_pause_for(300)
		return
	var tile: Vector3i = _queue.front()
	if _active.values().has(tile):
		_queue.pop_front()  # Already on its way.
		return
	if not budget.record_request(PROVIDER_ID):
		problem = "Could not save the usage count, so nothing was sent."
		_pause_for(300)
		return
	_queue.pop_front()
	var http: HTTPRequest
	if _idle.is_empty():
		http = HTTPRequest.new()
		http.timeout = 30.0
		# Not on a separate thread: if the server stops answering, Godot waits for
		# that thread when the time runs out, and the whole game freezes.
		http.use_threads = false
		http.download_chunk_size = 262144  # Read once a frame, so in large pieces.
		http.process_mode = Node.PROCESS_MODE_ALWAYS  # Carries on while paused.
		add_child(http)
		http.request_completed.connect(_on_completed.bind(http))
	else:
		http = _idle.pop_back()
	http.body_size_limit = int(float(_limits.get("max_response_megabytes", 2)) * 1048576.0)
	_active[http] = tile
	_gap_left = GAP
	# The address holds the key: never print it.
	var address := _url.format({"z": tile.z, "x": tile.x, "y": tile.y, "key": _key})
	var error := http.request(address,
		PackedStringArray(["User-Agent: NZDriving/0.6 (Godot hobby game)"]))
	if error != OK:
		_release(http)
		_failed(tile, "Could not start a photo download (%s)." % error_string(error))


func _on_completed(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray, http: HTTPRequest) -> void:
	var tile: Vector3i = _active.get(http, Vector3i.ZERO)
	# The request node is only free again after this signal has returned.
	_release.call_deferred(http)
	budget.record_bytes(PROVIDER_ID, body.size())
	if result != HTTPRequest.RESULT_SUCCESS:
		# Probably no connection: keep the tile, however long it lasts.
		_failed(tile, "Network error while downloading photos (result %d)." % result, false)
	elif code == 204 or code == 404:
		PhotoTiles.save(folder, tile, PackedByteArray())  # No photo there.
	elif code == 400 or code == 401 or code == 403:
		_refused = true
		problem = "LINZ refused the photo key (HTTP %d). It may have expired: press Esc and paste a new one." % code
		push_warning(problem)
		_drop_job()
	elif code == 429:
		_failed(tile, "LINZ asked the game to slow down.")
		_pause_for(90)
	elif code != 200 or not PhotoTiles.is_webp(body):
		_failed(tile, "The photo server returned HTTP %d." % code)
	elif not PhotoTiles.save(folder, tile, body):
		_failed(tile, "A photo could not be saved.")
	else:
		problem = ""


func _release(http: HTTPRequest) -> void:
	_active.erase(http)
	if not _idle.has(http):
		_idle.append(http)


## Tries again after a wait. If "count" is true, a tile that fails three times
## is left out.
func _failed(tile: Vector3i, message: String, count := true) -> void:
	problem = message
	push_warning(message)
	_tries[tile] = int(_tries.get(tile, 0)) + (1 if count else 0)
	if _tries[tile] >= 3:
		_given_up[tile] = true
	elif not _job.is_empty() and _job["plan"]["tiles"].has(tile):
		_queue.append(tile)
	_pause_for(20)


func _pause_for(seconds: int) -> void:
	_wait_until = maxi(_wait_until, Time.get_ticks_msec() + seconds * 1000)


func _start_picture() -> void:
	_image = null
	_task = WorkerThreadPool.add_task(
		_compose.bind(_job["plan"], folder, _size[_job["level"]]), false, "Join aerial photos")


func _compose(photo_plan: Dictionary, from: String, max_size: int) -> void:
	_image = PhotoTiles.compose(photo_plan, from, max_size)


func _finish_picture(streamer) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var job := _job
	_drop_job()
	if job.is_empty() or _image == null:
		return
	var chunk = streamer.chunks.get(job["cell"])
	if chunk == null:
		return
	var entry := {"level": job["level"], "texture": ImageTexture.create_from_image(_image),
		"u": job["plan"]["u"], "v": job["plan"]["v"], "chunk": chunk.get_instance_id()}
	_image = null
	_shown[job["cell"]] = entry
	chunk.set_photo(entry["texture"], entry["u"], entry["v"])


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
