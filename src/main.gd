extends Node3D
## The game starts in the driver's seat. Map cells stream in around the car. A
## setup panel appears only when there is no map data yet, or from the menu.

const ConfigLoader = preload("res://src/map/config_loader.gd")
const Pad = preload("res://src/input/gamepad.gd")
const ForceFeedback = preload("res://src/input/force_feedback.gd")
const CarEntry = preload("res://src/character/car_entry.gd")
const CarDoors = preload("res://src/vehicle/car_doors.gd")
const CarWindows = preload("res://src/vehicle/car_windows.gd")
const Registry = preload("res://src/map/provider_registry.gd")
const Budget = preload("res://src/map/request_budget.gd")
const WorldFrame = preload("res://src/geo/world_frame.gd")
const CellGrid = preload("res://src/streaming/cell_grid.gd")
const CellStore = preload("res://src/streaming/cell_store.gd")
const Importer = preload("res://src/import/pbf_importer.gd")
const Streamer = preload("res://src/streaming/world_streamer.gd")
const Hud = preload("res://src/view/hud.gd")
const Car = preload("res://src/vehicle/car.gd")
const CarCamera = preload("res://src/vehicle/car_camera.gd")
## Optional: part of the car importer add-on. The game works without it.
const CAR_CHOICE := "res://vehicles/runtime/car_choice.gd"
const DriveHud = preload("res://src/view/drive_hud.gd")
const PauseMenu = preload("res://src/view/pause_menu.gd")
const Atmosphere = preload("res://src/environment/atmosphere.gd")
const Tiles = preload("res://src/terrain/elevation_tiles.gd")
const TerrainDownloader = preload("res://src/terrain/elevation_downloader.gd")
const RoadWorld = preload("res://src/roads/road_world.gd")
const AutoDownloader = preload("res://src/map/auto_downloader.gd")
const AerialPhotos = preload("res://src/imagery/aerial_photos.gd")
## Optional: the dashboard GPS. The game works without it.
const GPS_SCRIPT := "res://src/gps/gps_unit.gd"
## Optional: the car radio, which plays the player's own music files (see src/radio/).
const RADIO_PLAYER := "res://src/radio/radio_player.gd"
const RADIO_SCREEN := "res://src/radio/radio_screen.gd"

## Radius loaded immediately before the car is placed; the rest streams in.
const START_RADIUS := 600.0
## "Download the area around me" covers a square of this many 1 km cells.
const DOWNLOAD_BLOCK := 3
## Seconds between checks for missing hills, and the wait after a problem.
const HILLS_CHECK := 5.0
const HILLS_RETRY := 120.0
const LagNotes = preload("res://src/diagnostics/lag_notes.gd")

## The self-test changes these before the scene starts, to leave real data alone.
var cell_dir := CellStore.DEFAULT_DIR
var use_saved_region := true
var terrain_dir := Tiles.DEFAULT_DIR
var terrain_downloads := true

var _tiles
var _terrain  # The elevation downloader.
var _auto  # Downloads the map by itself while driving.
var _hills_wait := 0.0
var _map_missing := false
var _aerial  # Aerial photos on the ground.

var _provider
var _frame
var _store
var _streamer
var _atmosphere  # Sky, time of day and weather.
var _headlights: Node3D
var _sound  # Engine, road, wind and rain sound.
var _car_lights  # Indicators and brake lights.
var _headlight_mode := 0  # 0 automatic, 1 always on, 2 off (K key).
var _save_timer := 0.0
var _travel: Dictionary = {}  # Where we are going and how far the trip has got.
var _restored := false  # The saved game is used once, when the game starts.
var _walker  # The person on foot; only in the world while out of the car.
var _driver  # The person seated in the car, seen in the outside view.
var _on_foot := false
## Climbing into or out of the car (see car_entry.gd).
var _entry = CarEntry.new()
## The car's openable doors (see car_doors.gd). Null if they could not be built.
var _rumble = ForceFeedback.new()
var _doors = null
## The side windows (see car_windows.gd). Null until a car is placed.
var _windows = null
## From outside the car the radio is heard through an open window, fading out over this many metres.
const RADIO_HEARD_FROM := 22.0
const RADIO_CLOSE := 2.5
## Sitting in the passenger seat: the car is parked and cannot be driven from here.
var _passenger := false
var _door_hinted := false  # The "press E" line has been shown for the door you are at.
var _entry_passenger := false
var _exit_door := Vector3.ZERO
var _wheel_centre := Vector3.ZERO  # Steering wheel centre, in the car's space.
var _steer_node: Node3D  # The steering wheel in the car model.
var _steer_axis := Vector3.BACK  # What it turns about, in its own space.
var _wheel_normal := Vector3.BACK  # The wheel's axis towards the driver, in the car's space.
var _wheel_axle := Vector3.BACK  # The same axis, pointing the way the model turns about it.
var _hand_anchors: Array = []  # Hand spots on the wheel, in the wheel's own space.
var _cabin_light: OmniLight3D
var _car
var _car_camera
var _drive_hud
var _gps  # The GPS on the dashboard.
var _radio  # The music player; it stays when the car is reset.
var _radio_screen  # The radio's screen on the dashboard.
var _gps_street := ""
var _hud
var _pause
var _road_name := ""
var _notice := ""
## Seconds since the car was last inside a tunnel (large if it never was).
var _tunnel_clock := 999.0
var _tunnel_hold := false
var _tunnel_speed := Vector3.ZERO
## Seconds the car has lain overturned.
var _flipped := 0.0
var _name_timer := 0.0
var _message := ""
var _message_time := 0.0
var _show_stats := false
var _download_queued := false
var _download_started := 0  # Time in milliseconds.
var _importer  # The running map file import, or null.
var _rail  # Railways and trains, or null if their scripts cannot load.
var _grass  # Real 3D grass in open fields, or null if its script cannot load.
var _import_task := -1


const WALKER_SCRIPT := "res://src/character/walker.gd"
const HUMANOID_SCRIPT := "res://src/character/humanoid.gd"
const SOUND_SCRIPT := "res://src/audio/sound_system.gd"
const RAIL_SCRIPT := "res://src/rail/rail_system.gd"
const GRASS_SCRIPT := "res://src/nature/grass_field.gd"
const SAVE_SCRIPT := "res://src/save/save_game.gd"
const LIGHTS_SCRIPT := "res://src/vehicle/car_lights.gd"
const SAVE_EVERY := 5.0
## Metres from the middle of the steering wheel to the middle of its rim. The same as
## RIM_RADIUS in character/humanoid.gd.
const RIM_RADIUS := 0.162
## How near the person must be to get back in, and how slowly the car must roll to get out.
const GET_IN_RANGE := 3.5
const GET_OUT_SPEED_KMH := 8.0


func _ready() -> void:
	_add_lag_log()
	_add_environment()
	# Smoother edges: temporal anti-aliasing steadies thin things (leaves, wires, window frames)
	# that otherwise shimmer, and 4x multisampling smooths the rest.
	get_viewport().use_taa = true
	get_viewport().msaa_3d = Viewport.MSAA_4X
	_streamer = Streamer.new()
	add_child(_streamer)
	_add_radio_player()
	Input.joy_connection_changed.connect(_on_pad_changed)
	_streamer.apply_sky(_atmosphere.state())
	_car_camera = CarCamera.new()
	add_child(_car_camera)
	_drive_hud = DriveHud.new()
	_drive_hud.visible = false
	add_child(_drive_hud)
	_hud = Hud.new()
	add_child(_hud)
	_pause = PauseMenu.new()
	add_child(_pause)
	_pause.reset_pressed.connect(_reset_car)
	_pause.car_chosen.connect(_choose_car)
	_pause.map_data_pressed.connect(_open_setup)
	_pause.download_area_pressed.connect(_download_area)
	_pause.travel_requested.connect(_travel_to)
	_pause.save_place_requested.connect(_save_place)

	var loaded: Dictionary = ConfigLoader.load_config()
	if loaded["error"] != "":
		_report_error(loaded["error"])
		_hud.set_busy(true)
		return
	var config: Dictionary = loaded["config"]
	var region: Dictionary = config["region"]
	_frame = WorldFrame.new(region["origin_lat"], region["origin_lon"])
	_store = _new_store()
	_tiles = Tiles.new(terrain_dir)
	_streamer.tiles = _tiles
	_streamer.setup(_frame, _store)
	var budget := Budget.new()
	_terrain = TerrainDownloader.new()
	_terrain.tiles = _tiles
	_terrain.budget = budget
	_terrain.settings = config.get("terrain", {})
	_terrain.finished.connect(_on_terrain_finished)
	add_child(_terrain)
	_provider = Registry.create(config, budget)
	if _provider == null:
		_report_error("Unknown map provider in map_config.json.")
		_hud.set_busy(true)
		return
	add_child(_provider)
	_provider.map_loaded.connect(_on_map_loaded)
	_provider.area_received.connect(_on_area_received)
	_provider.load_failed.connect(_on_load_failed)
	_hud.download_pressed.connect(_on_download_pressed)
	_hud.reload_pressed.connect(_provider.load_local)
	_hud.copy_query_pressed.connect(_on_copy_query)
	_hud.open_folder_pressed.connect(_on_open_folder)
	_hud.close_pressed.connect(_close_setup)
	_hud.import_requested.connect(_start_import)
	_hud.import_cancel_pressed.connect(_cancel_import)
	_auto = AutoDownloader.new()
	_auto.allowed = terrain_downloads
	add_child(_auto)
	_auto.setup(config, budget, _frame, _store)
	_auto.saved.connect(_on_auto_saved)
	var rail_script: Script = load(RAIL_SCRIPT)
	if rail_script != null and rail_script.can_instantiate():
		_rail = rail_script.new()
		add_child(_rail)
		_rail.setup(_streamer, _atmosphere, budget, config.get("rail", {}))
		_rail.message.connect(func(text: String) -> void: _notify(text, 8.0))
	var grass_script: Script = load(GRASS_SCRIPT)
	if grass_script != null and grass_script.can_instantiate():
		_grass = grass_script.new()
		add_child(_grass)
		# No grass on the railway.
		_grass.exclude = func(point: Vector2) -> bool: return _rail != null and _rail.near_track(point, 7.0)
	_pause.show_download_settings(_auto.enabled)
	_pause.automatic_changed.connect(_auto.set_enabled)
	_streamer.ground_moved.connect(_on_ground_moved)
	_aerial = AerialPhotos.new()
	_aerial.allowed = terrain_downloads
	add_child(_aerial)
	_aerial.setup(config, budget, _frame)
	_pause.show_photo_settings(_aerial.enabled, _aerial.has_key())
	_pause.photos_changed.connect(_aerial.set_enabled)
	_pause.photo_key_changed.connect(_aerial.set_key)

	# Split a previously downloaded map into cells (no internet needed).
	if use_saved_region and _store.needs_import(_provider.saved_file()):
		_import_region()
	if _store.is_empty():
		_hud.set_status("No map data saved yet. Click the download button once to start.")
	else:
		_begin_driving()


func _exit_tree() -> void:
	if _importer != null:
		_importer.cancel = true
		WorkerThreadPool.wait_for_task_completion(_import_task)
		_importer = null


func _process(delta: float) -> void:
	_message_time -= delta
	_poll_import()
	_send_queued_download()
	var started := Time.get_ticks_usec()
	_download_automatically(delta)
	LagNotes.add("download checks", started, 2.0)
	if _radio != null:
		_radio.set_loudness(_radio_loudness())
	if _entry.active and not _entry.update(delta):
		_entry_done()
	if _car == null:
		return
	if _grass != null:
		if _grass.tuft == null:
			_grass.tuft = _streamer.growth_mesh("tuft")
		_grass.follow(_walker.position if _on_foot and _walker != null else _car.position)
	var here := _here()
	if _importer == null:
		started = Time.get_ticks_usec()
		_aerial.tick(_streamer, here, delta)
		LagNotes.add("aerial photos", started, 2.0)
	_name_timer -= delta
	if _name_timer <= 0.0:
		_name_timer = 0.25
		_road_name = _streamer.road_name_near(here)
		if _car != null:
			_streamer.car_spot = Vector2(_car.global_position.x, _car.global_position.z)
		var facing: Vector3 = _facing()
		var forward := Vector2(facing.x, facing.z).normalized()
		_map_missing = _auto != null and (
			AutoDownloader.lacks_map(_store, _streamer.cell_at(here))
			or AutoDownloader.lacks_map(_store, _streamer.cell_at(here + forward * 500.0)))
		_notice = _streamer.notice(here, forward, _auto != null and _auto.is_active())
	if _on_foot and _walker != null and not _entry.active and _near_car():
		_notify("Press F to get in the car", 0.3)
	_turn_driver_hands()
	_update_gps(delta)
	_update_sound(delta)
	_rumble.update(_car, not _on_foot and not _passenger and not _entry.active, delta)
	_travel_step()
	_save_timer -= delta
	if _save_timer <= 0.0:
		_save_timer = SAVE_EVERY
		_save_game()
	_atmosphere.set_rain_clear_zone(4.0 if not _on_foot and not _car_camera.chase else 0.0)
	_drive_hud.show_state(_car, _road_name, _current_notice(),
		_stats_text() if _show_stats else "", _aerial.credit())


## The most important thing to tell the driver.
func _current_notice() -> String:
	if _message_time > 0.0:
		return _message
	if _download_queued:
		return "The map download starts in %d s." % _provider.seconds_until_allowed()
	if _provider != null and _provider.is_busy():
		return "Downloading map... %d s (up to 90 s). You can keep driving." % floori(
			(Time.get_ticks_msec() - _download_started) / 1000.0)
	if _terrain != null and _terrain.is_busy() and not _streamer.hills:
		return "Downloading hills... %s. You can keep driving." % _terrain.progress()
	if _map_missing and _auto.status() != "":
		return _auto.status()
	if _aerial != null and _aerial.problem != "":
		return _aerial.problem
	return _notice


## Fetches missing map squares and hills around the car, without being asked.
func _download_automatically(delta: float) -> void:
	if _auto == null or _importer != null or _streamer.frame == null:
		return
	var here := _here()
	var grid: PackedFloat64Array = _streamer.grid_at(here)
	var forward := Vector2.ZERO
	if _car != null:
		var facing: Vector3 = _facing()
		forward = Vector2(facing.x, facing.z).normalized()
	# One map request at a time, whether asked for or automatic.
	_auto.tick(_streamer, grid[0], grid[1], forward,
		_car != null and not _provider.is_busy() and not _download_queued)
	_hills_wait -= delta
	if _car != null and _auto.is_active() and _hills_wait <= 0.0:
		_hills_wait = HILLS_CHECK
		var geo: PackedFloat64Array = _streamer.geo_at(here)
		_download_terrain(geo[0], geo[1])


func _on_auto_saved(cells: Array) -> void:
	LagNotes.add("new map downloaded (%d sections)" % cells.size(), Time.get_ticks_usec())
	_streamer.invalidate(cells)
	print("Map downloaded automatically: %d sections saved." % cells.size())


## Keeps the car on the ground when the ground under it is rebuilt.
func _on_ground_moved(amount: float) -> void:
	if _car == null or absf(amount) < 0.1:
		return
	_car.position.y += amount
	_car.force_update_transform()
	_car.reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	# Streaming stops while an import is rewriting the map files.
	if _streamer.frame == null or _importer != null:
		return
	_check_overturned(delta)
	# Safety net: put the car back if it leaves the world.
	if _on_foot and _walker != null:
		if _walker.position.y < _streamer.ground_height(_here()) - 6.0 \
				and not _streamer.in_tunnel(_walker.position):
			_put_walker_beside_car()
	elif _car != null and not _hold_in_tunnel(delta) \
			and _car.position.y < _streamer.ground_height(_here()) - 4.0 \
			and not _streamer.in_tunnel(_car.position):
		_reset_car()
	if _car != null and not _on_foot and _drove_into_sea():
		_reset_car()
	if _car != null:
		var focus: Vector3 = _walker.position if _on_foot and _walker != null else _car.position
		var moved: Vector3 = _streamer.shift_if_needed(focus)
		if moved != Vector3.ZERO:
			if _grass != null:
				_grass.shifted(moved)
			_car.position -= moved
			_car.force_update_transform()
			_car.reset_physics_interpolation()
			if _on_foot and _walker != null:
				_walker.position -= moved
				_walker.force_update_transform()
				_walker.reset_physics_interpolation()
	_streamer.update(_here())
	_door_hint()


## While the map around the car is rebuilt or still arriving (a download finishing, the next
## square of a long tunnel loading), a car inside a tunnel has nothing to drive on. Instead of
## throwing it out to another street, hold it still until the tunnel is back, for up to 20 s.
## Returns true while the car is held.
func _hold_in_tunnel(delta: float) -> bool:
	if _car == null or _on_foot:
		_release_tunnel_hold()
		return false
	var spot: Vector3 = _car.position
	if _streamer.in_tunnel(spot):
		_tunnel_clock = 0.0
		_release_tunnel_hold()
		return false
	_tunnel_clock += delta
	var loaded: bool = _streamer.chunks.has(_streamer.cell_at(Vector2(spot.x, spot.z)))
	var buried: bool = loaded and spot.y < _streamer.ground_height(_here()) - 4.0
	if _tunnel_clock < 20.0 and (not loaded or buried):
		if not _tunnel_hold:
			_tunnel_hold = true
			_tunnel_speed = _car.linear_velocity
			_car.freeze = true
			print("Tunnel hold: ", _tunnel_report(spot))
		_notify("Loading the rest of the tunnel... %s" % _tunnel_report(spot), 0.5)
		return true
	_release_tunnel_hold()
	return false


## What the game knows about the map squares under and just ahead of a car held in a tunnel,
## so that a missing square can be told apart from one that is only slow to build.
func _tunnel_report(spot: Vector3) -> String:
	var facing: Vector3 = _facing()
	var forward := Vector2(facing.x, facing.z).normalized()
	var parts := PackedStringArray()
	for ahead: float in [0.0, 40.0]:
		var at: Vector2 = Vector2(spot.x, spot.z) + forward * ahead
		var cell: Vector2i = _streamer.cell_at(at)
		var built: bool = _streamer.chunks.has(cell)
		parts.append("[square %d,%d map=%s built=%s]" % [cell.x, cell.y,
			_store.coverage(cell) if _store != null else "?", "yes" if built else "no"])
	parts.append("[hills=%s]" % str(_streamer.hills))
	var here: Vector2i = _streamer.cell_at(Vector2(spot.x, spot.z))
	if _store != null:
		parts.append("[whole tunnels fetched=%s]" % str(_store.has_whole_structures(here)))
	if _streamer.chunks.has(here):
		var chunk = _streamer.chunks[here]
		parts.append("[%s]" % chunk.tunnel_note(spot - chunk.position))
	return " ".join(parts)


func _release_tunnel_hold() -> void:
	if not _tunnel_hold:
		return
	_tunnel_hold = false
	if _car != null:
		_car.freeze = false
		_car.linear_velocity = _tunnel_speed
		_car.angular_velocity = Vector3.ZERO


## A car that lies on its roof or side and has stopped turns itself upright after a few seconds.
func _check_overturned(delta: float) -> void:
	if _car == null or _on_foot or _passenger or _entry.active or _tunnel_hold:
		_flipped = 0.0
		return
	if _car.global_basis.y.y < 0.35 and _car.linear_velocity.length() < 4.0:
		_flipped += delta
	else:
		_flipped = 0.0
	if _flipped > 2.5:
		_flipped = 0.0
		_right_car()


## Stands the car back on its wheels where it is, facing the way it was pointing.
func _right_car() -> void:
	if _car == null:
		return
	var ahead: Vector3 = -_car.global_basis.z
	ahead.y = 0.0
	if ahead.length() < 0.2:
		ahead = _car.global_basis.y
		ahead.y = 0.0
	if ahead.length() < 0.2:
		ahead = Vector3.FORWARD
	_car.global_transform = Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP),
		_car.global_position + Vector3.UP * 1.2)
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO
	_car.reset_physics_interpolation()
	_notify("The car is upright again", 3.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_pad_button(event.button_index)
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_R:
		# R stands an overturned car up where it is; otherwise it puts the car on the nearest road.
		if _car != null and not _on_foot and _car.global_basis.y.y < 0.6:
			_right_car()
		else:
			_reset_car()
	elif event.physical_keycode == KEY_F3:
		_show_stats = not _show_stats
	elif event.physical_keycode == KEY_F9 and _rail != null:
		# F9 downloads the railways; Shift+F9 fetches every part again.
		_rail.download(event.shift_pressed)
	elif event.physical_keycode == KEY_F10 and _rail != null:
		_rail.rebuild()
	elif event.physical_keycode == KEY_F:
		_toggle_car()
	elif event.physical_keycode == KEY_V:
		_change_view()
	elif event.physical_keycode == KEY_M:
		# M: the Maple Place house. Shift+M: the Slattery & Sons pub.
		_choose_house("slattery" if event.shift_pressed else "maple_place")
	elif event.physical_keycode == KEY_N and _gps != null:
		_notify(_gps.cycle(), 2.0)
	elif _radio != null and _radio_key(event.physical_keycode):
		pass
	elif event.physical_keycode == KEY_T:
		_notify(_atmosphere.cycle_speed(), 3.0)
	elif event.physical_keycode == KEY_Y:
		_notify("Time %s" % _atmosphere.skip_hours(3.0), 3.0)
	elif event.physical_keycode == KEY_B:
		_save_place("")
	elif event.physical_keycode == KEY_J:
		_notify(_atmosphere.skip_season(), 4.0)
	elif event.physical_keycode == KEY_G:
		_notify(_atmosphere.cycle_weather(), 3.0)
	elif event.physical_keycode == KEY_Q and _car_lights != null and not _on_foot:
		_car_lights.toggle_left()
	elif event.physical_keycode == KEY_E and _car_lights != null and not _on_foot:
		_car_lights.toggle_right()
	elif event.physical_keycode == KEY_E and _on_foot:
		_use_door()
	elif event.physical_keycode == KEY_C:
		_toggle_windows()
	elif event.physical_keycode == KEY_Z and _car_lights != null and not _on_foot:
		_car_lights.toggle_hazard()
	elif event.physical_keycode == KEY_K and not _on_foot:
		_headlight_mode = (_headlight_mode + 1) % 3
		_notify(["Headlights: automatic", "Headlights: on", "Headlights: off"][_headlight_mode], 3.0)
		_on_sky_changed(_atmosphere.state())


## A controller button was pressed (PS4: Triangle = Y, Circle = B, Square = X, Cross = A).
## The pedals, steering, sticks, horn and handbrake are read continuously elsewhere.
func _pad_button(button: int) -> void:
	match button:
		JOY_BUTTON_Y:
			_toggle_car()
		JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_TOUCHPAD:
			_change_view()
		JOY_BUTTON_DPAD_LEFT:
			if _radio != null:
				_radio_key(KEY_U)
		JOY_BUTTON_DPAD_RIGHT:
			if _radio != null:
				_radio_key(KEY_I)
		JOY_BUTTON_DPAD_UP:
			if not _on_foot:
				_headlight_mode = (_headlight_mode + 1) % 3
				_notify(["Headlights: automatic", "Headlights: on", "Headlights: off"][_headlight_mode], 3.0)
				_on_sky_changed(_atmosphere.state())
		JOY_BUTTON_DPAD_DOWN:
			if _radio != null:
				_radio_key(KEY_O)
		JOY_BUTTON_BACK:
			_toggle_windows()
		JOY_BUTTON_LEFT_SHOULDER:
			if _on_foot:
				_use_door()
			elif _car_lights != null:
				_car_lights.toggle_left()
		JOY_BUTTON_RIGHT_SHOULDER:
			if _car_lights != null and not _on_foot:
				_car_lights.toggle_right()


func _on_pad_changed(_device: int, connected: bool) -> void:
	if connected:
		_notify("Controller connected. Triggers drive and brake, left stick steers.", 5.0)
	elif not Pad.connected():
		_notify("Controller disconnected. The keyboard still works.", 4.0)


## M: the building in the middle of the view becomes the house modelled from photos,
## with its front turned toward the player. It appears the next time the game starts.
func _choose_house(model := "maple_place") -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _streamer == null or _streamer.frame == null:
		return
	var from := camera.global_position
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + ahead * 60.0,
		RoadWorld.LAYER_BUILDING)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_notify("No building straight ahead. Face the house and press M again.", 5.0)
		return
	# A little way past the wall that was hit, so the point is inside the house.
	var inside: Vector3 = hit["position"] + ahead * 0.8
	var chooser = load("res://src/buildings/my_houses.gd")
	if chooser != null and chooser.choose(model,
			_streamer.geo_at(Vector2(inside.x, inside.z)),
			_streamer.geo_at(Vector2(from.x, from.z))):
		_notify("Building chosen. Close the game and press F5 to see it.", 8.0)
	else:
		_notify("Could not save the chosen house.", 5.0)


## Keeps the spot where the player is now for fast travel. An empty name takes the
## street's name.
func _save_place(wanted: String) -> void:
	if _car == null or _streamer == null or _streamer.frame == null:
		return
	var places = load("res://src/save/saved_places.gd")
	if places == null:
		return
	var here := _here()
	var label := wanted
	if label == "":
		label = _streamer.road_name_near(here)
	if label == "":
		label = "My place"
	label = places.free_name(label)
	var geo: PackedFloat64Array = _streamer.geo_at(here)
	# Saved on foot: arrive on the nearest road, not in somebody's garden.
	var heading := Vector2.ZERO
	if not _on_foot:
		var nose: Vector3 = -_car.global_basis.z
		heading = Vector2(nose.x, nose.z).normalized()
	var saved: bool = places.add(label, geo[0], geo[1], heading)
	var message := "Saved: %s. Press P to travel." % label if saved else "Could not save the place."
	_notify(message, 4.0)
	_pause.show_saved_places(message)


## Follows the time of day: shop boards, windows, wet roads and the car's headlights.
func _on_sky_changed(state: Dictionary) -> void:
	if _streamer != null:
		_streamer.apply_sky(state)
	if _headlights != null:
		var strength: float = state.get("headlights", 0.0)
		if _headlight_mode == 1:
			strength = 1.0
		elif _headlight_mode == 2:
			strength = 0.0
		_headlights.visible = strength > 0.05
		if _cabin_light != null:
			_cabin_light.light_energy = 0.35 * clampf(state.get("night", 0.0) * 1.5, 0.0, 1.0)
		for lamp in _headlights.get_children():
			lamp.light_energy = 4.0 * strength


## True if the car is down at the water, with no road or bridge under it.
func _drove_into_sea() -> bool:
	if _car.position.y > 1.2 or not _streamer.in_sea(_here()):
		return false
	var query := PhysicsRayQueryParameters3D.create(_car.position + Vector3.UP,
		_car.position + Vector3.DOWN * 3.0, RoadWorld.LAYER_ROAD)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The car's ground position, or the world origin before there is a car.
func _here() -> Vector2:
	if _on_foot and _walker != null:
		return Vector2(_walker.position.x, _walker.position.z)
	if _car == null:
		return Vector2.ZERO
	return Vector2(_car.position.x, _car.position.z)


## The way the player is facing (the walker's view, or the car's nose).
func _facing() -> Vector3:
	if _on_foot and _walker != null:
		return _walker.facing_vector()
	return -_car.global_basis.z


## Switches to the car picked in the pause menu, at the current spot. The choice is remembered.
func _choose_car(folder: String) -> void:
	if ResourceLoader.exists(CAR_CHOICE):
		(load(CAR_CHOICE) as Script).call("select", folder)
	_reset_car()


func _reset_car() -> void:
	if _passenger or _entry.active:
		return
	if _car != null:
		_start_driving(_here())


## Loads the cells around the current position, then places the car there.
func _begin_driving() -> void:
	_auto.finish()
	var near := _here()
	var heading := Vector2.ZERO
	if not _restored:
		_restored = true
		var saved := _read_save()
		if not saved.is_empty():
			var world: Vector3 = _frame.to_world(saved["lat"], saved["lon"])
			near = Vector2(world.x, world.z)
			heading = saved["heading"]
			_atmosphere.hour = float(saved["hour"])
			_atmosphere.restore(float(saved.get("year_day", -1.0)), int(saved["weather"]),
				bool(saved.get("automatic", true)))
	# A saved game far from the start: bring the world's middle there first.
	var moved: Vector3 = _streamer.shift_if_needed(Vector3(near.x, 0.0, near.y))
	near -= Vector2(moved.x, moved.z)
	if _grass != null:
		_grass.shifted(moved)
		_grass.reset()
	_streamer.load_now(near, START_RADIUS)
	_start_driving(near, heading)


## The saved game from the last time, or an empty dictionary.
func _read_save() -> Dictionary:
	var script = load(SAVE_SCRIPT)
	if script == null:
		return {}
	return script.read()


## Remembers where the car is, which way it faces, the time and the weather.
func _save_game() -> void:
	if _car == null or _streamer == null or _streamer.frame == null:
		return
	var script = load(SAVE_SCRIPT)
	if script == null:
		return
	var geo: PackedFloat64Array = _streamer.geo_at(Vector2(_car.position.x, _car.position.z))
	var nose: Vector3 = -_car.global_basis.z
	script.write(geo[0], geo[1], Vector2(nose.x, nose.z), _atmosphere.hour,
		_atmosphere.weather, _atmosphere.year_day, _atmosphere.automatic)


## Saves when the window is closed.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_game()


## Puts a fresh car on the left side of the nearest loaded road.
func _start_driving(near_to: Vector2, heading := Vector2.ZERO) -> void:
	var spot: Dictionary = _streamer.nearest_road_spot(near_to)
	# A saved game puts the car back exactly where it was left, if a road is still there.
	if heading != Vector2.ZERO and not spot.is_empty() \
			and near_to.distance_to(spot["position"]) < 30.0:
		spot = {"position": near_to, "direction": heading}
	if spot.is_empty():
		# Nothing loaded nearby: go back to the starting point.
		_auto.finish()
		_streamer.setup(_frame, _store)
		_streamer.load_now(Vector2.ZERO, _streamer.LOAD_DISTANCE)
		spot = _streamer.nearest_road_spot(Vector2.ZERO)
	_remove_car()
	_tunnel_hold = false
	_tunnel_clock = 999.0
	if spot.is_empty():
		_report_error("There are no roads to drive on.")
		_open_setup()
		return
	_car = _new_car()
	var ahead: Vector2 = spot["direction"] * Car.PLACE_SPAN * 0.5
	_car.place(spot["position"], spot["direction"],
		_streamer.ground_height(spot["position"] + ahead),
		_streamer.ground_height(spot["position"] - ahead))
	add_child(_car)
	_streamer.clear_for_car(spot["position"])
	_add_headlights()
	_add_driver()
	_add_doors()
	_add_windows()
	_add_gps()
	_add_radio_screen()
	_car_camera.follow(_car)
	_car_camera.set_active(true)
	_name_timer = 0.0
	_drive_hud.visible = true
	_pause.driving = true
	_hud.set_panel_visible(false)


## The imported car named in vehicles/main_car.txt, else the game's own car.
func _new_car() -> RigidBody3D:
	if ResourceLoader.exists(CAR_CHOICE):
		var choice: Variant = load(CAR_CHOICE)
		if choice != null and choice.can_instantiate():
			var chosen: RigidBody3D = choice.create()
			if chosen != null:
				return chosen
	return Car.new()


func _remove_car() -> void:
	if _car == null:
		return
	_car_camera.follow(null)
	_entry.cancel()
	_passenger = false
	_car_camera.passenger = false
	_leave_foot_mode()
	_car_lights = null
	_doors = null
	_windows = null
	_gps = null
	_radio_screen = null
	remove_child(_car)
	_car.queue_free()
	_car = null
	_driver = null
	_drive_hud.visible = false
	_pause.driving = false


func _open_setup() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.set_panel_visible(true, _car != null)


func _close_setup() -> void:
	_hud.set_panel_visible(false)
	if _on_foot:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The music player. A fault in its script only removes the radio.
func _add_radio_player() -> void:
	var script = load(RADIO_PLAYER)
	if script == null or not script.can_instantiate():
		return
	_radio = script.new()
	add_child(_radio)


## The radio's screen on the dashboard.
func _add_radio_screen() -> void:
	_radio_screen = null
	if _radio == null:
		return
	var script = load(RADIO_SCREEN)
	if script == null or not script.can_instantiate():
		return
	_radio_screen = script.new()
	_car.add_child(_radio_screen)
	_radio_screen.build(_car.spec.eye_position, _radio, _car)


## Radio keys: O on/off, U and I previous and next song, - and = volume,
## X opens the music folder. Returns true if the key was one of them.
func _radio_key(key: int) -> bool:
	if _car == null:
		return false
	# The radio keeps playing, and keeps working, when you get out of the car.
	match key:
		KEY_O:
			_notify(_radio.toggle(), 3.0)
		KEY_I:
			_notify(_radio.next(), 3.0)
		KEY_U:
			_notify(_radio.previous(), 3.0)
		KEY_EQUAL:
			_notify(_radio.change_volume(1), 2.0)
		KEY_MINUS:
			_notify(_radio.change_volume(-1), 2.0)
		KEY_SLASH:
			_notify(_radio.switch_source(), 4.0)
		KEY_X:
			_radio.open_folder()
			_notify("Opening the folder", 3.0)
		_:
			return false
	return true


## The GPS on the dashboard. A fault in its scripts only removes the GPS.
func _add_gps() -> void:
	_gps = null
	_gps_street = ""
	var script = load(GPS_SCRIPT)
	if script == null or not script.can_instantiate():
		return
	_gps = script.new()
	_car.add_child(_gps)
	_gps.build(_car.spec.eye_position)


## Gives the GPS the car's position, a few times a second.
func _update_gps(delta: float) -> void:
	if _gps == null or _car == null or _streamer.frame == null or not _gps.due(delta):
		return
	var here := Vector2(_car.global_position.x, _car.global_position.z)
	var nose: Vector3 = -_car.global_basis.z
	var forward := Vector2(nose.x, nose.z).normalized()
	var geo: PackedFloat64Array = _streamer.geo_at(here)
	# Which way north is here, found by asking where two nearby points are on the globe.
	var east_of: PackedFloat64Array = _streamer.geo_at(here + Vector2(100.0, 0.0))
	var south_of: PackedFloat64Array = _streamer.geo_at(here + Vector2(0.0, 100.0))
	var north := Vector2(east_of[0] - geo[0], south_of[0] - geo[0]).normalized()
	# Keep showing the last street while crossing a verge or a car park.
	var street: String = _streamer.road_name_near(here)
	if street != "":
		_gps_street = street
	_gps.show_position(_streamer.chunks.values(), here, forward, _car.speed_kmh(),
		_gps_street, geo, north)


## The person seated at the wheel. Seen only in the outside view (V): from the cockpit
## the camera sits in the head. A fault in the character scripts only removes the person.
## The side windows. A fault only leaves the car without working windows.
func _add_windows() -> void:
	_windows = null
	var windows = CarWindows.new()
	_car.add_child(windows)
	windows.build(_car)
	_windows = windows


## C: windows down or up.
func _toggle_windows() -> void:
	if _windows == null or _on_foot or _entry.active:
		return
	var text := "Windows down" if _windows.toggle() else "Windows up"
	if _windows.pane_count == 0:
		text += " (no side glass found in this car model, so nothing moves)"
	_notify(text, 3.0)


## How loudly the radio is heard. In the car, fully. From outside, only through an open window (or
## an open door while climbing in or out), and quieter with every step away from the car.
func _radio_loudness() -> float:
	if not _on_foot:
		return 1.0
	if _car == null or _walker == null:
		return 0.0
	var open := 0.0
	if _entry.active:
		open = 1.0
	elif _windows != null:
		open = float(_windows.amount)
	if open < 0.05:
		return 0.0
	var far: float = _walker.global_position.distance_to(_car.global_position)
	var share := clampf((RADIO_HEARD_FROM - far) / (RADIO_HEARD_FROM - RADIO_CLOSE), 0.0, 1.0)
	return share * share * clampf(open, 0.0, 1.0)


## The doors that swing open when the person gets in or out. A fault only leaves the car without
## them: the climb still works.
func _add_doors() -> void:
	_doors = null
	var doors = CarDoors.new()
	_car.add_child(doors)
	doors.build(_car, _car.spec.eye_position.z)
	if doors.built:
		_doors = doors
	else:
		doors.queue_free()


func _add_driver() -> void:
	_driver = null
	var script = load(HUMANOID_SCRIPT)
	if script == null or not script.can_instantiate():
		return
	var eye: Vector3 = _car.spec.eye_position
	var hips := Vector3(eye.x, eye.y - 0.69, eye.z - 0.14)
	_wheel_centre = eye + Vector3(0.0, -0.34, -0.53)
	# The real steering wheel's position, when the car has one (the imported cars do).
	var visuals = _car.get("_visuals")
	var turning = visuals.get("_steering") if visuals != null else null
	if turning is Node3D:
		_wheel_centre = _car.to_local(turning.global_position)
	_steer_node = turning if turning is Node3D else visuals.get("_steering_wheel") if visuals != null else null
	_hand_anchors = []
	var axis = visuals.get("_steering_axis") if visuals != null else null
	_steer_axis = axis.normalized() if axis is Vector3 else Vector3.UP
	if _steer_node != null:
		# Two spots on the rim, fixed to the wheel itself, so the hands turn with it whatever
		# way the wheel is tilted: found at the wheel's centre, to its left and right.
		var wheel_world: Transform3D = _steer_node.global_transform
		for side in [-1.0, 1.0]:
			var spot: Vector3 = _car.to_global(_wheel_centre + Vector3(side * RIM_RADIUS, 0.0, 0.0))
			_hand_anchors.append(wheel_world.affine_inverse() * spot)
	var hands := _hands_at(0.0)
	var feet: Array[Vector3] = [hips + Vector3(-0.1, -0.5, -0.62), hips + Vector3(0.1, -0.5, -0.62)]
	_driver = script.new()
	_car.add_child(_driver)
	_driver.sit(hips - Vector3(0.0, 0.92, 0.0), hands, feet)
	if _steer_node != null:
		var axle: Vector3 = _car.global_transform.basis.inverse() \
			* (_steer_node.global_transform.basis * _steer_axis)
		_wheel_axle = axle.normalized()
		_wheel_normal = _wheel_axle * (1.0 if _wheel_axle.z >= 0.0 else -1.0)
		_driver.hold_wheel(_grips(hands))
	_driver.set_cockpit_view(not _car_camera.chase)
	_driver.visible = not _on_foot


## Which way each hand faces where it holds the rim (see hold_wheel in humanoid.gd).
func _grips(hands: Array[Vector3]) -> Array[Transform3D]:
	var grips: Array[Transform3D] = []
	for spot in hands:
		var out: Vector3 = spot - _wheel_centre
		out = (out - _wheel_normal * out.dot(_wheel_normal)).normalized()
		grips.append(Transform3D(Basis(out, _wheel_normal.cross(out), _wheel_normal), spot))
	return grips


## The two hands on the rim at their turning position: at 9 and 3 o'clock when going straight.
func _hands_at(turn: float) -> Array[Vector3]:
	var reach := RIM_RADIUS
	var along := Vector3(cos(turn), sin(turn), 0.0) * reach
	return [_wheel_centre - along, _wheel_centre + along]


## Keeps the driver's hands fixed to the rim, turning with it. The wheel itself turns no more
## than about 70 degrees each way (see wheel_turn in car.gd), so the arms never cross. How
## far it has turned is read from its smoothed (interpolated) position, so hands and wheel move
## together.
func _turn_driver_hands() -> void:
	if _driver == null or _on_foot or _car == null:
		return
	if _steer_node == null or _hand_anchors.size() != 2:
		return
	var wheel: Transform3D = _steer_node.get_global_transform_interpolated()
	var car_pose: Transform3D = _car.get_global_transform_interpolated()
	# Where the point that started at 3 o'clock is now.
	var now: Vector3 = car_pose.affine_inverse() * (wheel * _hand_anchors[1]) - _wheel_centre
	now -= _wheel_axle * now.dot(_wheel_axle)
	var turn := Basis(_wheel_axle, Vector3.RIGHT.signed_angle_to(now, _wheel_axle))
	var hands: Array[Vector3] = []
	for spot in _hands_at(0.0):
		hands.append(_wheel_centre + turn * (spot - _wheel_centre))
	_driver.drive(_car.steer_angle, _car.forward_speed(), get_process_delta_time())
	_driver.hold_wheel(_grips(hands))


## Tells the sound system what the car and the weather are doing.
func _update_sound(delta: float) -> void:
	if _sound == null or _car == null:
		return
	var rpm := 900.0
	var visuals = _car.get("_visuals")
	var engine = visuals.get("engine") if visuals != null else null
	if engine != null:
		rpm = float(engine.rpm)
	_sound.update(delta, {
		"driving": not _on_foot and not _passenger,
		"cockpit": not _car_camera.chase and not _on_foot,
		"speed": _car.speed_kmh() if not _on_foot else 0.0,
		"rpm": rpm,
		"throttle": 1.0 if _car.input_forward and not _on_foot else 0.0,
		"rain": float(_atmosphere.state().get("rain", 0.0)),
		"horn": Input.is_physical_key_pressed(KEY_H) or Pad.horn(),
		"skid": _skid_amount(),
		"walk_speed": _walk_speed(),
	})
	if _car_lights != null and not _on_foot:
		var braking: bool = _car.input_back and _car.forward_speed() > 0.5 \
			or Input.is_physical_key_pressed(KEY_SPACE) or Pad.handbrake()
		_car_lights.update(delta, _car.steer_angle, braking)


## 0 to 1: how much the tyres are sliding sideways, or locked by the handbrake at speed.
func _skid_amount() -> float:
	if _on_foot or _car.freeze:
		return 0.0
	var sideways: float = absf(_car.linear_velocity.dot(_car.global_basis.x))
	var speed: float = _car.speed_kmh()
	var slide := clampf((sideways - 2.5) / 5.0, 0.0, 1.0)
	if (Input.is_physical_key_pressed(KEY_SPACE) or Pad.handbrake()) and speed > 25.0:
		slide = maxf(slide, 0.7)
	return slide if speed > 15.0 else 0.0


## How fast the person on foot is walking, in metres a second (0 when standing or in the air).
func _walk_speed() -> float:
	if not _on_foot or _walker == null or not _walker.is_on_floor():
		return 0.0
	return Vector2(_walker.velocity.x, _walker.velocity.z).length()


## E (L1 on the pad), on foot: opens or shuts the house door you are standing at.
func _use_door() -> void:
	if _walker == null or _streamer == null or _entry.active:
		return
	var here := Vector2(_walker.global_position.x, _walker.global_position.z)
	for chunk in _streamer.chunks.values():
		var door: int = chunk.nearest_door(here - Vector2(chunk.position.x, chunk.position.z), 2.8)
		if door >= 0:
			chunk.toggle_door(door)
			if _sound != null:
				_sound.door()
			return
	var info := _door_totals(here)
	if info["doors"] == 0:
		_notify("No house door near here. Only houses facing a street have one.", 4.0)
	elif float(info["nearest"]) > 2.8:
		_notify("Walk up to the front door first: the nearest is %.0f m away." % float(info["nearest"]), 4.0)
	else:
		_notify("That door is not ready yet (the rooms behind it are still loading). Try again.", 4.0)


## House doors in the loaded cells: how many, how many have rooms, and the nearest one.
func _door_totals(here: Vector2) -> Dictionary:
	var total := {"doors": 0, "built": 0, "nearest": INF}
	for chunk in _streamer.chunks.values():
		var info: Dictionary = chunk.door_info(here - Vector2(chunk.position.x, chunk.position.z))
		total["doors"] += int(info["doors"])
		total["built"] += int(info["built"])
		total["nearest"] = minf(float(total["nearest"]), float(info["nearest"]))
	return total


## While walking: tells you that the door in front of you can be opened.
func _door_hint() -> void:
	if not _on_foot or _walker == null or _entry.active:
		_door_hinted = false
		return
	var here := Vector2(_walker.global_position.x, _walker.global_position.z)
	var near := false
	for chunk in _streamer.chunks.values():
		var door: int = chunk.nearest_door(here - Vector2(chunk.position.x, chunk.position.z), 3.5)
		if door >= 0:
			near = true
			if not _door_hinted:
				_notify("Press E to %s the door." % ("close" if chunk.door_is_open(door) else "open"), 2.5)
			break
	_door_hinted = near


## F: get out of the car, or back in when standing next to it.
func _toggle_car() -> void:
	if _car == null or _provider == null or _entry.active:
		return
	if _on_foot:
		if _near_car():
			_begin_get_in()
		else:
			_notify("Walk up to the car and press F to get in.", 3.0)
	else:
		_get_out()


## Which side of the car the driver sits on: +1 for the right (New Zealand), -1 for the left.
func _driver_side() -> float:
	return 1.0 if _car.spec.eye_position.x >= 0.0 else -1.0


## Climbs in through the door nearest the person. The other seat is the passenger's, and the
## car stays parked from there.
func _begin_get_in() -> void:
	var local: Vector3 = _car.to_local(_walker.global_position)
	var side := 1.0 if local.x >= 0.0 else -1.0
	_entry_passenger = side != _driver_side()
	var eye: Vector3 = _car.spec.eye_position
	var door := _ground_below(_car.to_global(Vector3(side * 1.5, 0.0, eye.z)))
	var seat_x: float = -eye.x if _entry_passenger else eye.x
	if _sound != null:
		_sound.door()
	_walker.begin_scripted()
	_entry.start(true, _car, _walker, side, seat_x, door, eye, _doors)


## The climb has finished: sit down (get in), or stand and walk (get out).
func _entry_done() -> void:
	_walker.end_scripted()
	if _entry.kind == "in":
		_get_in(_entry_passenger)
	else:
		var forward: Vector3 = -_car.global_basis.z
		_walker.place(_exit_door, atan2(-forward.x, -forward.z))
		if _sound != null:
			_sound.door()
		_notify("On foot: WASD walk, Shift run, Space jump, mouse look, V camera, F at a door to get in.", 8.0)


func _near_car() -> bool:
	return _walker != null and _walker.global_position.distance_to(_car.global_position) < GET_IN_RANGE


func _get_out() -> void:
	if _car.speed_kmh() > GET_OUT_SPEED_KMH:
		_notify("Stop the car before getting out.", 2.5)
		return
	var script = load(WALKER_SCRIPT)
	if script == null or not script.can_instantiate():
		_notify("The person on foot could not be loaded (see the Godot output).", 5.0)
		return
	if _walker == null:
		_walker = script.new()
	# Out through the door beside the seat: the driver's, or the passenger's.
	var eye: Vector3 = _car.spec.eye_position
	var side := -_driver_side() if _passenger else _driver_side()
	var seat_x: float = -eye.x if _passenger else eye.x
	_exit_door = _ground_below(_car.to_global(Vector3(side * 1.5, 0.0, eye.z)))
	var seat_feet: Vector3 = _car.to_global(Vector3(seat_x, eye.y - CarEntry.HEAD_SEATED, eye.z))
	var forward: Vector3 = -_car.global_basis.z
	add_child(_walker)
	_walker.place(seat_feet, atan2(-forward.x, -forward.z))
	_freeze_car(true)
	if _sound != null:
		_sound.door()
	_walker.camera.make_current()
	_car_camera.set_active(false)
	_car_camera.passenger = false
	_passenger = false
	_on_foot = true
	if _driver != null:
		_driver.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_walker.begin_scripted()
	_entry.start(false, _car, _walker, side, seat_x, _exit_door, eye, _doors)
	_entry.update(0.0)  # Stand the person in the seat before the first drawn frame.


func _get_in(passenger := false) -> void:
	_leave_foot_mode()
	if passenger:
		_freeze_car(true)  # Leaving foot mode gave the car back to the keyboard.
	_passenger = passenger
	_car_camera.passenger = passenger
	if _sound != null:
		_sound.door()
	_car_camera.follow(_car)
	_car_camera.set_active(true)
	if _driver != null:
		_driver.set_cockpit_view(not _car_camera.chase)
		_driver.visible = not passenger
	if passenger:
		var side := "right" if _driver_side() > 0.0 else "left"
		_notify("Passenger seat. You cannot drive from here: press F to get out and go round to the %s door." % side, 7.0)


## Takes the walker out of the world and gives the car back to the keyboard.
func _leave_foot_mode() -> void:
	if _walker != null and _walker.is_inside_tree():
		remove_child(_walker)
	if _on_foot:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_on_foot = false
	if _car != null:
		_freeze_car(false)


func _freeze_car(parked: bool) -> void:
	_car.freeze = parked
	if parked:
		_car.linear_velocity = Vector3.ZERO
		_car.angular_velocity = Vector3.ZERO
	if "keyboard" in _car:
		_car.keyboard = not parked
		_car.input_forward = false
		_car.input_back = false
		_car.input_steer = 0.0
		_car.input_handbrake = parked


## V: switch between the outside view and the cockpit, or first and third person on foot.
func _change_view() -> void:
	if _car == null:
		return
	if _on_foot and _walker != null:
		_walker.toggle_view()
		_notify("First person" if _walker.first_person else "Third person", 1.5)
	else:
		_car_camera.toggle()
		if _driver != null:
			_driver.set_cockpit_view(not _car_camera.chase)
		_notify("Outside view" if _car_camera.chase else "Cockpit view", 1.5)


## A spot on the road or ground below a point.
func _ground_below(point: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.5,
		point + Vector3.DOWN * 6.0, RoadWorld.LAYER_ROAD | RoadWorld.LAYER_GROUND)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return Vector3(point.x, _car.position.y - 0.4, point.z)
	return hit["position"] + Vector3.UP * 0.05


func _put_walker_beside_car() -> void:
	var door: Vector3 = _car.to_global(Vector3(1.5, 0.0, 0.0))
	_walker.place(_ground_below(door), 0.0)


## Shows a message on the driving screen for a few seconds.
## Two lamps on the front of the car, lit when it is dark or gloomy. The car points
## along -Z, so "forwards" is negative Z here.
func _add_headlights() -> void:
	_headlights = Node3D.new()
	_headlights.name = "Headlights"
	for side in [-1.0, 1.0]:
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(0.62 * side, 0.1, -2.1)
		lamp.spot_range = 80.0
		lamp.spot_angle = 38.0
		lamp.spot_attenuation = 0.9
		lamp.spot_angle_attenuation = 2.2  # Soft edge instead of a hard disc.
		lamp.rotation_degrees.x = -2.0  # Aimed slightly down at the road.
		lamp.light_color = Color(1.0, 0.95, 0.85)
		lamp.shadow_enabled = false
		_headlights.add_child(lamp)
	_car.add_child(_headlights)
	# An invisible box round the whole car: rain streaks that enter it disappear, so no
	# rain falls through the roof into the cabin.
	var shield := GPUParticlesCollisionBox3D.new()
	shield.name = "RainShield"
	shield.size = Vector3(3.0, 3.0, 6.0)
	shield.position = Vector3(0.0, 1.0, 0.0)
	_car.add_child(shield)
	# A faint glow inside the cabin at night, standing in for dashboard lighting.
	_cabin_light = OmniLight3D.new()
	_cabin_light.position = Vector3(0.0, 0.9, 0.0)
	_cabin_light.omni_range = 2.6
	_cabin_light.light_color = Color(1.0, 0.75, 0.5)
	_cabin_light.shadow_enabled = false
	_car.add_child(_cabin_light)
	var lights_script = load(LIGHTS_SCRIPT)
	if lights_script != null and lights_script.can_instantiate():
		_car_lights = lights_script.new()
		_car_lights.sound = _sound
		_car.add_child(_car_lights)
	_on_sky_changed(_atmosphere.state())


func _notify(text: String, seconds := 8.0) -> void:
	_message = text
	_message_time = seconds


## "Download the area around me". The map server wants a pause between requests,
## so the request may be queued; it is then sent once, when allowed.
func _download_area() -> void:
	if _car == null or _provider == null:
		return
	# Hills come from a different free server, so they need not wait.
	var geo: PackedFloat64Array = _streamer.geo_at(_here())
	_download_terrain(geo[0], geo[1])
	if _provider.is_busy():
		_notify("A map download is already running. Please wait for it to finish.")
		return
	_message_time = 0.0
	_download_queued = true
	_send_queued_download()


func _send_queued_download() -> void:
	if not _download_queued or _car == null or _provider.is_busy() \
			or _provider.seconds_until_allowed() > 0:
		return
	_download_queued = false
	var facing: Vector3 = -_car.global_basis.z
	var cells: Array = _store.cells_to_download(_streamer.cell_at(_here()),
		Vector2(facing.x, facing.z).normalized(), DOWNLOAD_BLOCK)
	if cells.is_empty():
		_notify("You already have the roads and buildings around and ahead of you.")
		return
	print("Requesting %d map sections." % cells.size())
	_message_time = 0.0
	_download_started = Time.get_ticks_msec()
	_provider.download_area(CellGrid.geo_bounds_of(cells, _frame))


## Travel tab: go to a town. If its map is not saved yet, it is downloaded first.
func _travel_to(label: String, lat: float, lon: float, heading := Vector2.ZERO) -> void:
	if _car == null or _provider == null or _streamer.frame == null:
		return
	_travel = {"label": label, "lat": lat, "lon": lon, "heading": heading, "sent": false}
	_notify("Travelling to %s..." % label, 6.0)
	_download_terrain(lat, lon)


## Called every frame while a trip is under way: send the map request, or arrive.
func _travel_step() -> void:
	if _travel.is_empty():
		return
	var grid: PackedFloat64Array = _frame.to_grid(_travel["lat"], _travel["lon"])
	var cell: Vector2i = CellGrid.cell_of(grid[0], grid[1])
	if _store.coverage(cell) == "full":
		_travel_arrive()
		return
	if _travel["sent"] or _provider.is_busy() or _provider.seconds_until_allowed() > 0:
		return
	_travel["sent"] = true
	_notify("Downloading the map for %s..." % _travel["label"], 60.0)
	_provider.download_area(CellGrid.geo_bounds_of([cell], _frame))


func _travel_arrive() -> void:
	var label: String = _travel["label"]
	var heading: Vector2 = _travel["heading"]
	var world: Vector3 = _frame.to_world(_travel["lat"], _travel["lon"])
	var local := Vector2(world.x - _streamer.offset_x, world.z - _streamer.offset_z)
	_travel.clear()
	_auto.finish()
	_remove_car()
	# Bring the world's middle to the new place, so numbers stay small and the physics steady.
	var moved: Vector3 = _streamer.shift_if_needed(Vector3(local.x, 0.0, local.y))
	local -= Vector2(moved.x, moved.z)
	if _grass != null:
		_grass.shifted(moved)
		_grass.reset()
	_streamer.load_now(local, START_RADIUS)
	var spot: Dictionary = _streamer.nearest_road_spot(local)
	if spot.is_empty() or Vector2(spot["position"]).distance_to(local) > 600.0:
		_notify("No road found at %s yet, so you are back at the start." % label, 8.0)
	else:
		_notify("Arrived: %s" % label, 5.0)
	# A saved place puts the car where and how it was, if a road is close by.
	_start_driving(local, heading)


func _download_terrain(lat: float, lon: float) -> void:
	if not terrain_downloads or _terrain.is_busy() or _importer != null:
		return
	var missing := TerrainDownloader.missing_tiles(_tiles, lat, lon)
	if missing.is_empty():
		return
	print("Requesting %d elevation tiles." % missing.size())
	_terrain.start(missing)


## Rebuilds the world with the new hills and puts the car back on its road.
func _on_terrain_finished(saved: int, error: String) -> void:
	if error != "":
		_report_error(error)
		_notify("Problem: %s" % error, 30.0)
		_hills_wait = HILLS_RETRY
	if saved == 0:
		return
	print("Saved %d elevation tiles." % saved)
	LagNotes.add("new hills downloaded (%d tiles)" % saved, Time.get_ticks_usec())
	if _streamer.hills and _car != null and _importer == null:
		_streamer.terrain_added(_terrain.saved_tiles)
		return
	_auto.finish()
	if error == "":
		_notify("Hills and mountains added.")
	if _car == null or _importer != null:
		_streamer.terrain_changed()
		return
	var panel_open: bool = _hud.panel_shown()
	var here := _here()
	_streamer.terrain_changed()
	_streamer.load_now(here, START_RADIUS)
	_start_driving(here)
	if panel_open:
		_open_setup()


func _on_download_pressed() -> void:
	var region: Dictionary = _provider.region
	_download_terrain((region["south"] + region["north"]) * 0.5,
		(region["west"] + region["east"]) * 0.5)
	_hud.set_busy(true)
	_hud.set_status("Downloading... this can take up to 90 seconds.")
	_download_started = Time.get_ticks_msec()
	_provider.download()


## Builds map squares from a downloaded map file. Driving stops meanwhile.
func _start_import(path: String, area: int) -> void:
	if _importer != null or _provider == null:
		return
	if _provider.is_busy():
		_hud.set_status("Wait for the download to finish, then import.")
		return
	_download_queued = false
	_auto.reset()
	_remove_car()
	_streamer.clear()
	_importer = Importer.new()
	_importer.setup(path, PackedFloat64Array(Importer.AREAS[area]["bounds"]),
		_new_store(), _frame)
	_hud.set_importing(true)
	_hud.set_status("Starting the import...")
	print("Importing %s: %s" % [Importer.AREAS[area]["name"], path])
	_import_task = WorkerThreadPool.add_task(_importer.run, false, "Import map file")


func _cancel_import() -> void:
	if _importer != null:
		_importer.cancel = true
		_hud.set_status("Stopping the import...")


func _poll_import() -> void:
	if _importer == null:
		return
	if not WorkerThreadPool.is_task_completed(_import_task):
		if not _importer.cancel:
			var progress: Dictionary = _importer.progress()
			_hud.set_status("%s: %d%% overall.\nLarge areas take a while. Keep the game open." % [
				progress["stage"], floori(progress["fraction"] * 100.0)])
		return
	WorkerThreadPool.wait_for_task_completion(_import_task)
	var done: Dictionary = _importer.result
	_importer = null
	_hud.set_importing(false)
	_store = _new_store()  # Read the folder afresh.
	_auto.store = _store
	_streamer.setup(_frame, _store)
	var message := ""
	if done.is_empty():
		message = "Problem: the import stopped unexpectedly. See the Debugger panel."
	elif done["error"] != "":
		message = "Problem: %s" % done["error"]
	elif done["cancelled"]:
		message = "Import cancelled. Squares already written are kept."
	else:
		message = "Import finished in %d s.\n%d map squares, %d road sections, %d water features, %d MB." % [
			roundi(done["seconds"]), done["squares"], done["roads"], done["water"],
			roundi(done["megabytes"])]
	print(message)
	if not _store.is_empty():
		_begin_driving()
	_hud.set_status(message)
	_open_setup()


func _new_store():
	var store = CellStore.new(cell_dir)
	store.world_frame = _frame
	return store


## Copies the saved region file into map cells. Returns false on failure.
func _import_region() -> bool:
	var saved: Dictionary = _provider.read_saved_region()
	if saved["error"] != "":
		_report_error(saved["error"])
		return false
	_auto.finish()
	_streamer.finish_loading()
	var written: Dictionary = _store.save_area(saved["root"], saved["bounds"], _frame)
	if written["error"] != "":
		_report_error(written["error"])
		return false
	_store.mark_imported(_provider.saved_file())
	_streamer.invalidate(written["cells"])
	print("Split the saved map into %d cells." % written["cells"].size())
	return true


## The configured region was downloaded or reloaded from its saved file.
func _on_map_loaded(data, source: String) -> void:
	_hud.set_busy(false)
	if _provider.saved_file() == "":
		_report_error("The map could not be saved, so it cannot be used.")
		return
	if not _import_region():
		return
	var message := "Loaded %d road sections, %s." % [data.roads.size(), source]
	_hud.set_status(message)
	print(message)
	_begin_driving()


## An area requested with "Download the area around me" arrived.
func _on_area_received(root: Dictionary, bounds: PackedFloat64Array) -> void:
	_hud.set_busy(false)
	_auto.finish()
	_streamer.finish_loading()
	var written: Dictionary = _store.save_area(root, bounds, _frame)
	_streamer.invalidate(written["cells"])
	if written["error"] != "":
		_notify(written["error"])
		_report_error(written["error"])
		return
	var message := "Map downloaded: %d sections saved." % written["cells"].size()
	_notify(message)
	_hud.set_status(message)
	print(message)
	if _car == null:
		_begin_driving()


func _on_load_failed(message: String) -> void:
	_hud.set_busy(false)
	_travel.clear()
	_report_error(message)
	if _car == null:
		_open_setup()
	else:
		_notify("Problem: %s" % message, 30.0)


func _on_copy_query() -> void:
	DisplayServer.clipboard_set(_provider.manual_query())
	_hud.set_status("Query copied. See README.md, 'Manual download'.")


func _on_open_folder() -> void:
	var folder := "user://map_cache"
	DirAccess.make_dir_recursive_absolute(folder)
	OS.shell_open(ProjectSettings.globalize_path(folder))


func _report_error(message: String) -> void:
	_hud.set_status("Problem: %s" % message)
	push_warning(message)


## Text shown with F3, for checking streaming and positioning.
func _stats_text() -> String:
	var stats: Dictionary = _streamer.stats()
	var geo: PackedFloat64Array = _streamer.geo_at(_here())
	return "%d FPS   map sections %d/%d   road triangles %d   buildings %d\nmemory %.0f MB   video memory %.0f MB\nlatitude %.5f   longitude %.5f   height %.0f m" % [
		Engine.get_frames_per_second(), stats["chunks"], stats["max_chunks"], stats["triangles"],
		stats["buildings"],
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		geo[0], geo[1], _streamer.ground_height(_here())] + _car_stats_text() \
		+ (("\n" + _rail.status_line()) if _rail != null else "")


## What the car's engine and wheels are doing, for finding handling problems (F3).
func _car_stats_text() -> String:
	var doors := ""
	if _streamer != null:
		var totals := _door_totals(_here())
		doors = "\nhouse doors loaded %d, with rooms %d, nearest %s" % [totals["doors"], totals["built"],
			("%.1f m" % float(totals["nearest"])) if float(totals["nearest"]) < 1.0e9 else "none"]
	if _car == null or not "drivetrain" in _car:
		return doors
	var d = _car.drivetrain
	var lines := "\ngear %s  rpm %.0f  clutch %s  locked %s  kick/limiter %s   keys: W %s  S %s  shift %s  space %s" % [
		d.gear_text(), d.rpm, str(_car.input_clutch), str(d.locked), str(d.limiter),
		str(_car.input_forward), str(_car.input_back), str(_car.input_clutch), str(_car.input_handbrake)]
	lines += "\nspeed %.1f m/s   frozen %s   on ground %d   steer %.1f deg" % [
		_car.forward_speed(), str(_car.freeze), _car.wheels_on_ground, rad_to_deg(_car.steer_angle)]
	for i in _car.wheels.size():
		var w: Dictionary = _car.wheels[i]
		lines += "\nwheel %d  grounded %s  load %.0f N  spin %.1f rad/s  slip use %.2f  side force %.0f" % [
			i, str(w["grounded"]), w["load"], w["omega"], w["usage"], w["side_force"]]
	return lines + doors


## Writes lag_report.txt, to find the cause of stutters and freezes. The game
## carries on without the recorder if it cannot be loaded.
func _add_lag_log() -> void:
	var recorder: Script = load("res://src/diagnostics/lag_log.gd")
	if recorder != null and recorder.can_instantiate():
		add_child(recorder.new())


func _add_environment() -> void:
	_atmosphere = Atmosphere.new()
	add_child(_atmosphere)
	_atmosphere.sky_changed.connect(_on_sky_changed)
	var sound_script = load(SOUND_SCRIPT)
	if sound_script != null and sound_script.can_instantiate():
		_sound = sound_script.new()
		add_child(_sound)
