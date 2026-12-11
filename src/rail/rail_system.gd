extends Node3D
## The railway in the game: loads the saved railway data, hands it to the map streamer (which
## draws the track), runs the train timetable and draws trains near the camera.
##
## Nothing here talks to the internet except Downloader, which only runs when the player
## asks (F9). Without railway data the game works as before.

const Network = preload("res://src/rail/rail_network.gd")
const Sim = preload("res://src/rail/train_sim.gd")
const Meshes = preload("res://src/rail/train_meshes.gd")
const Planner = preload("res://src/rail/rail_planner.gd")
const Downloader = preload("res://src/rail/rail_downloader.gd")

const NETWORK_FILE := "user://rail/network.bin"
const TRAINS_FILE := "res://config/rail/trains.json"
const SERVICES_FILE := "res://config/rail/services.json"
const USER_SERVICES_FILE := "user://rail/services.json"
const SIM_STEP := 0.2
## Trains are drawn when any part of them is this near the camera, metres.
const SHOW_RANGE := 3000.0
## Seconds before a train arrives that level crossing lights start to flash.
const CROSSING_WARNING := 22.0
const CROSSING_CHECK := 0.25
## Height of the rail head above the ground (ballast, sleeper, rail).
const RAIL_TOP := Planner.BED + Planner.SLEEPER_THICK + Planner.RAIL_HEIGHT
const LAYER_BUILDING := 4

## Something to tell the player.
signal message(text: String)

var streamer
var atmosphere
var network
var sim
var downloader
var status := "No railway data yet. Press F9 to download it (free, from OpenStreetMap)."

var _load_task := -1
var _loaded_network
var _plan_task := -1
var _planned_sim
var _session_clock := 0.0
var _running := false
var _accumulator := 0.0
var _views: Dictionary = {}  # train id -> Array of car bodies
var _meshes: Dictionary = {}
var _steam_mesh: Mesh
var _material: StandardMaterial3D
var _drawn := 0
var _crossing_timer := 0.0
var _nearest_text := ""


func setup(world_streamer, sky, budget, rail_config: Dictionary) -> void:
	streamer = world_streamer
	atmosphere = sky
	downloader = Downloader.new()
	downloader.budget = budget
	downloader.settings = rail_config
	add_child(downloader)
	downloader.progress.connect(func(text: String) -> void:
		status = text
		message.emit(text))
	downloader.finished.connect(_on_download_finished)
	_material = StandardMaterial3D.new()
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	_material.roughness = 0.6
	_material.metallic = 0.15
	if FileAccess.file_exists(NETWORK_FILE):
		_begin_loading()


## F9: downloads the railway data (parts already saved are reused; "refresh" fetches all
## again) and rebuilds the railway file.
func download(refresh := false) -> void:
	if downloader.is_busy() or _load_task >= 0:
		message.emit("Railway data is already being prepared.")
		return
	message.emit("Downloading the railways from OpenStreetMap (free). This takes a few minutes; you can keep driving.")
	downloader.start(refresh)


## F10: rebuilds the railway file from the saved downloads and from files in
## user://rail/import (no internet).
func rebuild() -> void:
	if downloader.is_busy() or _load_task >= 0:
		message.emit("Railway data is already being prepared.")
		return
	downloader.start_import_only()


func _on_download_finished(ok: bool, text: String) -> void:
	status = text
	message.emit(text)
	if ok:
		_begin_loading()


func _begin_loading() -> void:
	status = "Loading the railways..."
	_stop_trains()
	_load_task = WorkerThreadPool.add_task(_load_job, false, "Load railways")


func _load_job() -> void:
	var loaded = Network.new()
	_loaded_network = loaded if loaded.load_file(NETWORK_FILE) else null


func _plan_job() -> void:
	var made = Sim.new()
	var cars: Dictionary = {}
	var types: Dictionary = {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TRAINS_FILE))
	if parsed is Dictionary:
		cars = parsed.get("cars", {})
		types = parsed.get("trains", {})
	made.setup(network, cars, types)
	var services = null
	if FileAccess.file_exists(USER_SERVICES_FILE):
		services = JSON.parse_string(FileAccess.get_file_as_string(USER_SERVICES_FILE))
	if not services is Dictionary:
		services = JSON.parse_string(FileAccess.get_file_as_string(SERVICES_FILE))
	if services is Dictionary:
		made.plan_services(services.get("services", []))
	else:
		made.problems.append("services.json could not be read.")
	# Placing the trains already on their way takes a while, so it is done here and not
	# on the main thread (the game would freeze).
	made.start_session(_session_clock)
	# Every service that could not be planned, with the reason, for reading in a text editor.
	var report := FileAccess.open("user://rail/problems.txt", FileAccess.WRITE)
	if report != null:
		report.store_string("%d services planned.\n%s\n" % [made.plans.size(),
			"\n".join(PackedStringArray(made.problems))])
		report.close()
	_planned_sim = made


func _process(_delta: float) -> void:
	if _load_task >= 0 and WorkerThreadPool.is_task_completed(_load_task):
		WorkerThreadPool.wait_for_task_completion(_load_task)
		_load_task = -1
		if _loaded_network == null:
			status = "The railway file could not be read. Press F9 to download it again."
			message.emit(status)
		else:
			network = _loaded_network
			streamer.rail_network = network
			# The map sections are rebuilt in the background, now with track; the old ones
			# stay in place until their replacement is ready (so nothing freezes or falls).
			streamer.invalidate(streamer.chunks.keys())
			status = "Railways loaded: %.0f km of track." % (network.track_length() / 1000.0)
			_session_clock = _clock()
			_plan_task = WorkerThreadPool.add_task(_plan_job, false, "Plan train services")
	if _plan_task >= 0 and WorkerThreadPool.is_task_completed(_plan_task):
		WorkerThreadPool.wait_for_task_completion(_plan_task)
		_plan_task = -1
		sim = _planned_sim
		sim.set_clock(_clock())
		_running = true
		status = "Railways: %.0f km of track, %d train services." % [
			network.track_length() / 1000.0, sim.plans.size()]


func _clock() -> float:
	return atmosphere.hour * 3600.0 if atmosphere != null else 0.0


func _stop_trains() -> void:
	_running = false
	for id in _views.keys():
		_free_view(id)
	sim = null


func _physics_process(delta: float) -> void:
	if not _running or sim == null:
		return
	_accumulator += minf(delta, 0.5)
	var steps := 0
	while _accumulator >= SIM_STEP and steps < 5:
		sim.step(SIM_STEP, _clock())
		_accumulator -= SIM_STEP
		steps += 1
	_update_views()
	_crossing_timer += delta
	if _crossing_timer >= CROSSING_CHECK:
		_crossing_timer = 0.0
		_update_crossings()


# ---------------------------------------------------------------- level crossings

## Switches the lights and barrier arms of the loaded level crossings on while a train is near.
func _update_crossings() -> void:
	for node: Node in get_tree().get_nodes_in_group("rail_crossings"):
		node.set_active(sim.crossing_occupied(node.index, CROSSING_WARNING))


# ---------------------------------------------------------------- drawing trains

func _world_xz(x: float, y: float) -> Vector2:
	var origin: PackedFloat64Array = streamer.frame.origin_grid()
	return Vector2(x - origin[0] - streamer.offset_x, y - origin[1] - streamer.offset_z)


func _loaded(point: Vector2) -> bool:
	return streamer.chunks.has(streamer.cell_at(point))


## World position of the rail head at a place on a plan's path, or Vector3.INF if the map
## there is not loaded yet.
func _rail_point(plan: Dictionary, s: float) -> Vector3:
	var at: PackedFloat64Array = sim.path_sample(plan, s)
	var point := _world_xz(at[0], at[1])
	if not _loaded(point):
		return Vector3.INF
	var ground: float = streamer.ground_height(point)
	var edge := int(at[4])
	var way: Dictionary = network.way_of(edge)
	if bool(way.get("bridge", false)) or bool(way.get("tunnel", false)):
		var length := float(network.edges[edge]["length"])
		var low: PackedFloat64Array = network.sample(edge, 0.0)
		var high: PackedFloat64Array = network.sample(edge, length)
		var p0 := _world_xz(low[0], low[1])
		var p1 := _world_xz(high[0], high[1])
		if _loaded(p0) and _loaded(p1):
			ground = lerpf(streamer.ground_height(p0), streamer.ground_height(p1),
				clampf(float(at[5]) / length, 0.0, 1.0))
	return Vector3(point.x, ground + RAIL_TOP, point.y)


func _update_views() -> void:
	var camera := get_viewport().get_camera_3d()
	var here := Vector2.ZERO
	if camera != null:
		here = Vector2(camera.global_position.x, camera.global_position.z)
	var alive: Dictionary = {}
	_drawn = 0
	var nearest_m := INF
	var nearest_name := ""
	for train in sim.trains:
		alive[train.id] = true
		var plan: Dictionary = train.plan
		var head: PackedFloat64Array = sim.path_sample(plan, train.s)
		var tail: PackedFloat64Array = sim.path_sample(plan, train.s - train.length)
		var near := minf(here.distance_to(_world_xz(head[0], head[1])),
			here.distance_to(_world_xz(tail[0], tail[1])))
		if near < nearest_m:
			nearest_m = near
			nearest_name = str(plan.get("name", "train"))
		if near > SHOW_RANGE:
			if _views.has(train.id):
				_free_view(train.id)
			continue
		if not _views.has(train.id):
			_views[train.id] = _make_view(train)
		_place_cars(train, _views[train.id])
		_drawn += 1
	for id in _views.keys():
		if not alive.has(id):
			_free_view(id)
	_nearest_text = "" if nearest_name == "" else "nearest train: %s, %.1f km away" % [
		nearest_name, nearest_m / 1000.0]


func _make_view(train) -> Array:
	var bodies: Array = []
	for car: Dictionary in train.cars:
		var spec: Dictionary = sim.car_specs.get(str(car["car"]), {})
		var body := AnimatableBody3D.new()
		body.sync_to_physics = true
		body.collision_layer = LAYER_BUILDING
		body.collision_mask = 0
		body.set_meta("surface", "building")
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var height := float(spec.get("height", 3.6))
		box.size = Vector3(float(spec.get("width", 2.7)), height, float(spec.get("length", 20.0)))
		shape.shape = box
		shape.position.y = height * 0.5 + 0.2
		body.add_child(shape)
		var instance := MeshInstance3D.new()
		instance.mesh = _mesh_of(str(car["car"]), spec)
		instance.material_override = _material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body.add_child(instance)
		var smoke: Array = spec.get("smoke", [])
		if smoke.size() == 3:
			body.add_child(_steam_plume(Vector3(float(smoke[0]), float(smoke[1]), float(smoke[2]))))
		body.visible = false
		add_child(body)
		bodies.append(body)
	return bodies


## Puffs of steam from a chimney: soft white balls that rise, swell and fade, left behind in
## the air as the engine moves on.
func _steam_plume(at: Vector3) -> CPUParticles3D:
	if _steam_mesh == null:
		var ball := SphereMesh.new()
		ball.radius = 0.5
		ball.height = 1.0
		ball.radial_segments = 8
		ball.rings = 4
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.vertex_color_use_as_albedo = true
		paint.albedo_color = Color(0.96, 0.96, 0.97)
		ball.material = paint
		_steam_mesh = ball
	var plume := CPUParticles3D.new()
	plume.position = at
	plume.mesh = _steam_mesh
	plume.amount = 36
	plume.lifetime = 5.0
	plume.local_coords = false
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plume.direction = Vector3.UP
	plume.spread = 14.0
	plume.initial_velocity_min = 2.0
	plume.initial_velocity_max = 3.4
	plume.gravity = Vector3(0.0, 0.5, 0.0)
	plume.damping_min = 0.5
	plume.damping_max = 0.8
	plume.scale_amount_min = 0.7
	plume.scale_amount_max = 1.1
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 3.6))
	plume.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	fade.set_color(1, Color(0.9, 0.9, 0.92, 0.0))
	fade.add_point(0.08, Color(1.0, 1.0, 1.0, 0.7))
	fade.add_point(0.55, Color(0.93, 0.93, 0.95, 0.45))
	plume.color_ramp = fade
	plume.emitting = true
	return plume


func _mesh_of(car_id: String, spec: Dictionary) -> ArrayMesh:
	if not _meshes.has(car_id):
		_meshes[car_id] = Meshes.build(spec)
	return _meshes[car_id]


func _place_cars(train, bodies: Array) -> void:
	for i in train.cars.size():
		var car: Dictionary = train.cars[i]
		var body: AnimatableBody3D = bodies[i]
		var middle: float = float(train.s) - float(car["offset"])
		var base := maxf(float(car["length"]) * 0.5 - 2.5, 0.5)
		var front := _rail_point(train.plan, middle + base)
		var rear := _rail_point(train.plan, middle - base)
		if front == Vector3.INF or rear == Vector3.INF or front.distance_to(rear) < 0.1:
			body.visible = false
			continue
		body.visible = true
		var look := (front - rear).normalized()
		body.global_transform = Transform3D(Basis.looking_at(look, Vector3.UP),
			(front + rear) * 0.5)


func _free_view(id) -> void:
	for body: Node in _views[id]:
		body.queue_free()
	_views.erase(id)


# ---------------------------------------------------------------- information

## One line for the F3 screen.
func status_line() -> String:
	if sim == null or network == null:
		return "railways: " + status
	var running: int = sim.trains.size()
	return "railways: %.0f km track, %d/%d services planned, trains %d (drawn %d), taken off the line %d%s" % [
		network.track_length() / 1000.0, sim.plans.size(), sim.plans.size() + sim.problems.size(),
		running, _drawn, sim.withdrawn_count,
		(("\n  " + _nearest_text) if _nearest_text != "" else "")
		+ ("\n  not planned: " + "; ".join(PackedStringArray(sim.problems.slice(0, 3)))) if not sim.problems.is_empty() else ""]
