extends Node
## Writes down what the game was doing whenever a frame took too long, so that
## the cause of stutters and freezes can be found. It changes nothing in the
## game. Press L whenever you feel lag.
##
## The report is lag_report.txt in the project folder. The one from the time
## before is kept as lag_report_previous.txt. It records the graphics card and
## driver, but no position, keys or account details.

const Mirrors = preload("res://vehicles/runtime/mirrors.gd")
const Notes = preload("res://src/diagnostics/lag_notes.gd")

const MARK_KEY := KEY_L
## A frame this long, in milliseconds, is a visible stutter at 60 FPS.
const SLOW_MS := 28.0
## No new frame for this long means the game has stopped responding.
const STUCK_MS := 1500.0
const SUMMARY_SECONDS := 5.0
const MOST_SLOW_PER_SUMMARY := 40
const MOST_LINES := 20000
## Frames remembered for the L key.
const REMEMBERED := 180
const PIPELINES := [["mesh", Performance.PIPELINE_COMPILATIONS_MESH],
	["surface", Performance.PIPELINE_COMPILATIONS_SURFACE],
	["draw", Performance.PIPELINE_COMPILATIONS_DRAW],
	["canvas", Performance.PIPELINE_COMPILATIONS_CANVAS]]


## Runs after all the game's own scripts, to see how long they took.
class AfterScripts extends Node:
	var recorder

	func _process(_delta: float) -> void:
		recorder.frame_scripts_done()

	func _physics_process(_delta: float) -> void:
		recorder.physics_scripts_done()


var _file: FileAccess
var _file_lock := Mutex.new()
var _lines := 0
var _watcher: Thread
var _beat_lock := Mutex.new()
var _beat := 0  # Time of the last frame, in microseconds.
var _phase := "starting"  # What the main thread was last seen doing.
var _quit := false
var _viewport: RID

var _started := 0
var _last := 0
var _physics_from := 0
var _frame_from := 0
var _physics_ms := 0.0
var _frame_ms := 0.0
var _steps := 0

var _summary_at := 0
var _frames := 0
var _total_ms := 0.0
var _worst_ms := 0.0
var _slow := 0
var _recent: Array[float] = []

var _cells: Dictionary = {}  # Map cell -> which copy of it is loaded.
var _photos: Dictionary = {}  # Map cell -> which photo is on it.
var _states: Dictionary = {}  # Name -> last value seen.
var _pipelines: Array[float] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # Keep recording while paused.
	process_priority = -100000  # Before the game's scripts.
	process_physics_priority = -100000
	var after := AfterScripts.new()
	after.recorder = self
	after.process_priority = 100000
	after.process_physics_priority = 100000
	add_child(after)

	_started = Time.get_ticks_usec()
	_last = _started
	_beat = _started
	_summary_at = _started
	for item in PIPELINES:
		_pipelines.append(Performance.get_monitor(item[1]))
	_viewport = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	RenderingServer.frame_pre_draw.connect(_set_phase.bind("drawing (graphics driver)"))
	RenderingServer.frame_post_draw.connect(_set_phase.bind("between frames (window and input)"))
	_open()
	_watcher = Thread.new()
	_watcher.start(_watch)


func _exit_tree() -> void:
	_beat_lock.lock()
	_quit = true
	_beat_lock.unlock()
	if _watcher != null and _watcher.is_started():
		_watcher.wait_to_finish()
	_write("%s game closed normally" % _stamp())
	_file_lock.lock()
	_file = null
	_file_lock.unlock()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_write("%s the game window lost focus" % _stamp())
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_write("%s the game window has focus" % _stamp())


## Sees Esc before the pause menu takes it.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE:
		_write("%s Esc pressed" % _stamp())


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode != MARK_KEY:
		return
	var worst := 0.0
	var sum := 0.0
	var late := 0
	for ms in _recent:
		worst = maxf(worst, ms)
		sum += ms
		if ms > 20.0:
			late += 1
	_write("%s ===== L PRESSED (lag felt). Last %d frames: average %.1f ms, worst %.1f ms, %d over 20 ms"
		% [_stamp(), _recent.size(), sum / maxi(_recent.size(), 1), worst, late])


func _physics_process(_delta: float) -> void:
	_set_phase("game physics code")
	_physics_from = Time.get_ticks_usec()


func physics_scripts_done() -> void:
	_physics_ms += (Time.get_ticks_usec() - _physics_from) / 1000.0
	_steps += 1
	_set_phase("physics engine")


func frame_scripts_done() -> void:
	_frame_ms = (Time.get_ticks_usec() - _frame_from) / 1000.0
	_set_phase("after the game code")


## Once a frame. The time since the last call covers everything the game did.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last) / 1000.0
	_last = now
	_frame_from = now
	_beat_lock.lock()
	_beat = now
	_phase = "game frame code"
	_beat_lock.unlock()

	var events := _look()
	var notes: Array = Notes.take()  # How long the larger jobs took.
	var timed := "; ".join(PackedStringArray(notes))
	var compiled := _new_pipelines()
	_frames += 1
	_total_ms += ms
	_worst_ms = maxf(_worst_ms, ms)
	_recent.append(ms)
	if _recent.size() > REMEMBERED:
		_recent.pop_front()

	if ms > SLOW_MS:
		_slow += 1
		if _slow <= MOST_SLOW_PER_SUMMARY:
			_write(("%s SLOW %.0f ms | game scripts: physics %.1f ms (%d steps), frame %.1f ms"
				+ " | drawing: cpu %.1f, setup %.1f, graphics card %.1f ms | new shaders: %s"
				+ " | map building %.1f ms | %s | %s | timed: %s") % [_stamp(), ms, _physics_ms,
				_steps, _frame_ms,
				RenderingServer.viewport_get_measured_render_time_cpu(_viewport),
				RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.viewport_get_measured_render_time_gpu(_viewport),
				compiled if compiled != "" else "none", _map_work(), _situation(),
				"; ".join(PackedStringArray(events)) if not events.is_empty() else "no events",
				timed if timed != "" else "nothing"])
	elif not events.is_empty():
		_write("%s      %s%s" % [_stamp(), "; ".join(PackedStringArray(events)),
			" | timed: " + timed if timed != "" else ""])
	_physics_ms = 0.0
	_steps = 0

	if (now - _summary_at) / 1000000.0 >= SUMMARY_SECONDS:
		_summary_at = now
		_write("%s summary: %.0f FPS, worst frame %.0f ms, %d slow | %s | video memory %.0f MB, draw calls %.0f"
			% [_stamp(), 1000.0 * _frames / maxf(_total_ms, 1.0), _worst_ms, _slow, _situation(),
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		_frames = 0
		_total_ms = 0.0
		_worst_ms = 0.0
		_slow = 0


## What has changed in the game since the last frame.
func _look() -> Array[String]:
	var events: Array[String] = []
	var game := get_parent()
	_changed(events, "paused", get_tree().paused)
	_changed(events, "mirrors on", Mirrors.enabled)

	var streamer = game.get("_streamer")
	if streamer != null:
		var chunks: Dictionary = streamer.chunks
		for cell in chunks:
			var copy: int = chunks[cell].get_instance_id()
			if not _cells.has(cell):
				events.append("map cell added %s" % cell)
			elif _cells[cell] != copy:
				events.append("map cell updated %s" % cell)
			_cells[cell] = copy
		for cell in _cells.keys():
			if not chunks.has(cell):
				events.append("map cell removed %s" % cell)
				_cells.erase(cell)
		var far = streamer.get("_far")
		if far != null and far.mesh != null:
			_changed(events, "distant landscape", far.mesh.get_instance_id())
		_changed(events, "world re-centred at", Vector2(streamer.offset_x, streamer.offset_z))

	var auto = game.get("_auto")
	if auto != null and auto.provider != null:
		_changed(events, "map downloading", auto.provider.is_busy())
		_changed(events, "map being saved", int(auto.get("_task")) >= 0)
	var provider = game.get("_provider")
	if provider != null and provider.has_method("is_busy"):
		_changed(events, "requested map downloading", provider.is_busy())
	var terrain = game.get("_terrain")
	if terrain != null:
		_changed(events, "hills downloading", terrain.is_busy())
	var aerial = game.get("_aerial")
	if aerial != null:
		var shown: Dictionary = aerial.get("_shown")
		for cell in shown:
			var photo: int = shown[cell]["texture"].get_instance_id()
			if _photos.get(cell, 0) != photo:
				_photos[cell] = photo
				events.append("aerial photo put on %s" % cell)
	var car = game.get("_car")
	if car != null:
		_changed(events, "car number", car.get_instance_id())
	return events


## Notes a value that differs from the last one seen.
func _changed(events: Array[String], what: String, value: Variant) -> void:
	if _states.has(what) and _states[what] == value:
		return
	if _states.has(what) or (value is bool and value):
		events.append("%s: %s" % [what, value])
	_states[what] = value


## Shaders the graphics driver had to prepare since the last frame.
func _new_pipelines() -> String:
	var found := PackedStringArray()
	for i in PIPELINES.size():
		var total: float = Performance.get_monitor(PIPELINES[i][1])
		if total > _pipelines[i]:
			found.append("%s %d" % [PIPELINES[i][0], int(total - _pipelines[i])])
		_pipelines[i] = total
	return ", ".join(found)


func _situation() -> String:
	var game := get_parent()
	var car = game.get("_car")
	var streamer = game.get("_streamer")
	var speed := 0.0
	if car != null:
		speed = car.speed_kmh()
	var cells := 0
	var building := false
	if streamer != null:
		cells = streamer.chunks.size()
		building = streamer.is_building()
	return "%.0f km/h, %d map cells%s" % [speed, cells,
		", preparing a cell" if building else ""]


## Milliseconds the map streamer spent building in this frame.
func _map_work() -> float:
	var streamer = get_parent().get("_streamer")
	if streamer == null:
		return 0.0
	return int(streamer.get("_work_time")) / 1000.0


func _set_phase(phase: String) -> void:
	_beat_lock.lock()
	_phase = phase
	_beat_lock.unlock()


## Runs on its own thread, so it can still write when the game is stuck.
func _watch() -> void:
	var stuck := false
	var next_note := 0.0  # Seconds without a frame at which to write again.
	while true:
		OS.delay_msec(250)
		_beat_lock.lock()
		var quit := _quit
		var waited := (Time.get_ticks_usec() - _beat) / 1000.0
		var phase := _phase
		_beat_lock.unlock()
		if quit:
			return
		if waited > STUCK_MS and not stuck:
			stuck = true
			next_note = 5.0
			_write("%s !!!!! NOT RESPONDING: no new frame for %.1f s, stopped in: %s"
				% [_stamp(), waited / 1000.0, phase])
		elif stuck and waited < STUCK_MS:
			stuck = false
			_write("%s responding again" % _stamp())
		elif stuck and waited / 1000.0 >= next_note:
			_write("%s !!!!! still not responding after %.0f s, stopped in: %s"
				% [_stamp(), waited / 1000.0, phase])
			next_note *= 3.0


func _open() -> void:
	var folder := "res://" if OS.has_feature("editor") else "user://"
	var path := folder + "lag_report.txt"
	var previous := folder + "lag_report_previous.txt"
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(previous):
			DirAccess.remove_absolute(previous)
		DirAccess.rename_absolute(path, previous)
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		push_warning("The lag report could not be created.")
		return
	_write("NZDriving lag report, started %s" % Time.get_datetime_string_from_system(false, true))
	_write("Godot %s, run from the editor: %s" % [Engine.get_version_info()["string"],
		OS.has_feature("editor")])
	_write("renderer %s, driver %s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name()])
	_write("graphics card %s, API %s" % [RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_api_version()])
	_write("graphics driver %s" % ", ".join(OS.get_video_adapter_driver_info()))
	_write("processor %s" % OS.get_processor_name())
	_write("screen %.0f Hz, vsync mode %d, window %s" % [DisplayServer.screen_get_refresh_rate(),
		DisplayServer.window_get_vsync_mode(), DisplayServer.window_get_size()])
	_write("----- times are seconds since the start. The first few seconds are loading.")


func _stamp() -> String:
	return "[%8.2f]" % ((Time.get_ticks_usec() - _started) / 1000000.0)


func _write(text: String) -> void:
	_file_lock.lock()
	if _file != null and _lines < MOST_LINES:
		_file.store_line(text)
		_file.flush()
		_lines += 1
	_file_lock.unlock()
	print_verbose(text)
