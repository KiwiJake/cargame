extends Node
## Fetches the map squares missing around and ahead of the car, a few at a time,
## and saves them in the background. Squares already saved are never asked for
## again. Uses a free public server that allows applications, one request at a
## time, within daily limits. Nothing personal is sent: only the game's name and
## the area wanted.

const Grid = preload("res://src/streaming/cell_grid.gd")
const CellStore = preload("res://src/streaming/cell_store.gd")
const Parser = preload("res://src/map/osm_json_parser.gd")
const Overpass = preload("res://src/map/osm_overpass_provider.gd")

## Map squares were saved.
signal saved(cells: Array)

const SETTINGS_PATH := "user://settings.cfg"
## Squares along each side of one request.
const BLOCK := 2
## Squares along each side of a request for bridges and tunnels, which are few and small.
const STRUCTURE_BLOCK := 4
## Squares this close to the car, or to a point ahead of it, are wanted.
const REACH := 2200.0
const LOOK_AHEAD := 1500.0
## Seconds before trying again after a problem, doubling each time.
const FIRST_WAIT := 15
## Other free servers to try, in turn, when the main one does not answer.
## config/map_config.json can list its own under auto_download > fallback_endpoints.
## This one covers Oceania only: change it before driving anywhere else in the world.
## Not overpass-api.de (for the OpenStreetMap community only), and not overpass.kumi.systems
## (the old name of the main server, so no help when that is down).
const FALLBACK_ENDPOINTS := ["https://ovp.dresel.systems/api-oc/interpreter"]
const LONGEST_WAIT := 600
## Seconds before turning to a server that has not been tried since the problem started.
const SWITCH_WAIT := 3
## Seconds to wait for an automatic request. Squares are small, so a server this slow is
## busy: it is better to ask another one.
const TIMEOUT := 60

## False in tests: then nothing is requested and no settings are written.
var allowed := true
## The player's switch in the pause menu.
var enabled := true
var settings_path := SETTINGS_PATH
var problem := ""
var frame
var store
var provider
var _asked: Dictionary = {}  # Squares already fetched since the game started.
var _asked_structures: Dictionary = {}  # Squares whose bridges and tunnels were fetched.
var _structures := false  # True while the request in flight is for bridges and tunnels.
var _requested: Array[Vector2i] = []
var _reply: Dictionary = {}  # A response waiting to be saved.
var _task := -1
var _result: Dictionary = {}
var _held  # The streamer that is waiting for the save to finish.
var _failures := 0
var _retry_at := 0  # Time in milliseconds.
var _check_at := 0
var _endpoints: Array = []
var _endpoint_index := 0
var _block := BLOCK  # Squares along a request: 1 after a failure, as a smaller request is quicker.


func setup(config: Dictionary, budget, world_frame, cell_store) -> void:
	frame = world_frame
	store = cell_store
	var options: Dictionary = config.get("auto_download", {})
	if allowed:
		var file := ConfigFile.new()
		if file.load(settings_path) == OK:
			enabled = bool(file.get_value("download", "automatic", true))
	provider = Overpass.new()
	provider.region = config.get("region", {})
	provider.settings = {"endpoint": options.get("endpoint", ""),
		"limits": options.get("limits", {}), "budget_id": "osm_auto", "timeout": TIMEOUT}
	_endpoints = [str(options.get("endpoint", ""))]
	for extra in options.get("fallback_endpoints", FALLBACK_ENDPOINTS):
		if str(extra).begins_with("https://") and not _endpoints.has(str(extra)):
			_endpoints.append(str(extra))
	provider.budget = budget
	provider.raw_areas = true
	provider.raw_received.connect(_on_received)
	provider.load_failed.connect(_on_failed)
	add_child(provider)


func set_enabled(value: bool) -> void:
	enabled = value
	_retry_at = 0
	_save_settings()


func is_active() -> bool:
	return allowed and enabled


## Something to tell the driver while the map here is incomplete.
func status() -> String:
	if not is_active():
		return ""
	# One slow server is not worth mentioning while another is still to be tried.
	if problem == "" or _failures < _endpoints.size():
		return "Downloading the map around you..."
	var why := "The free map server is busy."
	if problem.contains("internet"):
		why = "Could not reach the map server (check your internet)."
	var seconds := ceili(maxi(0, _retry_at - Time.get_ticks_msec()) / 1000.0)
	if seconds <= 0:
		return "%s Trying again..." % why
	return "%s Trying again in %d s." % [why, seconds]


## True if a square lacks roads, detail, the points that street signs come from or the
## named shops. Squares saved before those were added are fetched once more.
static func needs(cell_store, cell: Vector2i) -> bool:
	return cell_store.coverage(cell) != "full" or not cell_store.has_detail(cell) \
		or not cell_store.has_signs(cell) or not cell_store.has_shops(cell) \
		or not cell_store.has_signals(cell) or not cell_store.has_stops(cell)


## True if roads or buildings are missing, which the driver can see. Squares lacking only
## signs, shop names or signals are still fetched, but quietly.
static func lacks_map(cell_store, cell: Vector2i) -> bool:
	return cell_store.coverage(cell) != "full" or not cell_store.has_detail(cell)


## The next squares to ask for: the most useful missing one, with its missing
## neighbours. "x" and "y" are the car's grid position.
static func next_cells(cell_store, x: float, y: float, forward: Vector2,
		asked: Dictionary, block_size := BLOCK, structures := false) -> Array[Vector2i]:
	var centre := Grid.cell_of(x, y)
	var scores: Dictionary = {}  # Vector2i -> lower is more useful
	var best := centre
	var best_score := INF
	for step_x in range(-4, 5):
		for step_y in range(-4, 5):
			var cell := centre + Vector2i(step_x, step_y)
			var near := Grid.distance_to(cell, x, y)
			var ahead := Grid.distance_to(cell, x + forward.x * LOOK_AHEAD,
				y + forward.y * LOOK_AHEAD)
			if minf(near, ahead) > REACH or asked.has(cell):
				continue
			if structures:
				if not cell_store.has_data(cell) or cell_store.has_whole_structures(cell):
					continue
			elif not needs(cell_store, cell):
				continue
			var from_x: float = (cell.x + 0.5) * Grid.SIZE - x - forward.x * 600.0
			var from_y: float = (cell.y + 0.5) * Grid.SIZE - y - forward.y * 600.0
			var score := sqrt(from_x * from_x + from_y * from_y)
			scores[cell] = score
			if score < best_score:
				best = cell
				best_score = score
	var chosen: Array[Vector2i] = []
	if scores.is_empty():
		return chosen
	var chosen_total := INF
	for corner in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		var block: Array[Vector2i] = []
		var total := 0.0
		for i in block_size:
			for j in block_size:
				var cell: Vector2i = best + corner + Vector2i(i, j)
				if scores.has(cell):
					block.append(cell)
					total += scores[cell]
		if block.size() > chosen.size() \
				or (block.size() == chosen.size() and total < chosen_total):
			chosen = block
			chosen_total = total
	return chosen


## Call every frame. Requests are only sent if "may_request" is true.
func tick(streamer, x: float, y: float, forward: Vector2, may_request: bool) -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			finish()
		return
	if not _reply.is_empty():
		# Wait until no map square is being read, then save.
		_held = streamer
		streamer.hold = true
		if not streamer.is_building():
			_start_save()
		return
	var now := Time.get_ticks_msec()
	if not may_request or not is_active() or now < _check_at or now < _retry_at \
			or provider.is_busy():
		return
	_check_at = now + 1000
	if provider.seconds_until_allowed() > 0:
		return
	var cells := next_cells(store, x, y, forward, _asked, _block)
	_structures = false
	if cells.is_empty():
		# Nothing else is missing: now fetch the bridges and tunnels whole, because the
		# downloads above cut a long one off at the edge of each request.
		cells = next_cells(store, x, y, forward, _asked_structures, STRUCTURE_BLOCK, true)
		_structures = true
	if cells.is_empty():
		return
	_requested = cells
	provider.structures_only = _structures
	provider.download_area(Grid.geo_bounds_of(cells, frame))


## Waits for a save in progress. Call before reading or replacing map files.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_release()
	if _result.get("error", "The save stopped unexpectedly.") != "":
		_on_failed(_result.get("error", "The save stopped unexpectedly."))
		return
	for cell in _requested:
		if _structures:
			_asked_structures[cell] = true
		else:
			_asked[cell] = true
	_failures = 0
	_block = mini(_block + 1, BLOCK)
	problem = ""
	store.forget(_result["cells"])
	saved.emit(_result["cells"])


## Drops anything unsaved, before the map folder is replaced.
func reset() -> void:
	finish()
	_reply = {}
	_asked.clear()
	_asked_structures.clear()
	_release()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _release() -> void:
	if _held != null:
		_held.hold = false
		_held = null


func _on_received(body: PackedByteArray, bounds: PackedFloat64Array) -> void:
	_reply = {"body": body, "bounds": bounds, "structures": _structures}


func _on_failed(message: String) -> void:
	_failures += 1
	# Bridges and tunnels are only a refinement: after two failures leave them for this session.
	if _structures and _failures >= 2:
		for cell in _requested:
			_asked_structures[cell] = true
	# A busy or slow server: ask for less next time, and try another server in turn.
	_block = 1
	if _endpoints.size() > 1 and provider != null:
		_endpoint_index = (_endpoint_index + 1) % _endpoints.size()
		provider.settings["endpoint"] = _endpoints[_endpoint_index]
	# Every server gets a turn before the wait is doubled.
	@warning_ignore("integer_division")
	var rounds := (_failures - 1) / maxi(1, _endpoints.size())
	var wait := mini(FIRST_WAIT * (1 << mini(rounds, 6)), LONGEST_WAIT)
	if _failures < _endpoints.size():
		wait = SWITCH_WAIT
	_retry_at = Time.get_ticks_msec() + wait * 1000
	problem = message
	push_warning("Automatic map download: %s" % message)


func _start_save() -> void:
	var reply := _reply
	_reply = {}
	_result = {}
	store.has_detail(Vector2i.ZERO)  # Read the lists now, not while they are rewritten.
	store.has_signs(Vector2i.ZERO)
	store.has_shops(Vector2i.ZERO)
	store.has_signals(Vector2i.ZERO)
	store.has_stops(Vector2i.ZERO)
	_task = WorkerThreadPool.add_task(
		_save.bind(reply["body"], reply["bounds"], store.dir, _endpoint_index > 0,
			bool(reply["structures"]), _requested.duplicate()),
		false, "Save downloaded map")


## Runs on a worker thread, with its own CellStore.
func _save(body: PackedByteArray, bounds: PackedFloat64Array, folder: String,
		from_fallback: bool, structures: bool, asked: Array) -> void:
	var parsed: Dictionary = Parser.parse(body.get_string_from_utf8(), false)
	if parsed["data"] == null:
		var start := ""
		if structures:
			# What the server really sent, to tell a refused query from a busy server.
			start = " (reply began: %s)" % body.get_string_from_utf8().substr(0, 200).replace("\n", " ")
		_result = {"error": str(parsed["error"]) + start}
		return
	# A spare server with nothing at all here may not cover the area. Saving that would leave
	# the squares empty for good, so the main server is asked instead.
	if structures:
		# Few areas have any tunnel or bridge, so an empty answer is a true one.
		var fixer = CellStore.new(folder)
		fixer.world_frame = frame
		_result = fixer.repair_structures(parsed["root"], asked, frame)
		return
	if from_fallback and parsed["root"]["elements"].is_empty():
		_result = {"error": "The spare map server had nothing for this area."}
		return
	# Records which details were asked for, even where there turn out to be none.
	parsed["root"]["nz_detail"] = 6  # 6: bus stops and car parks were asked for too.
	var writer = CellStore.new(folder)
	writer.world_frame = frame
	_result = writer.save_area(parsed["root"], bounds, frame)


func _save_settings() -> void:
	if not allowed:
		return
	var file := ConfigFile.new()
	file.load(settings_path)
	file.set_value("download", "automatic", enabled)
	if file.save(settings_path) != OK:
		push_warning("Could not save the download settings.")
