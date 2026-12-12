extends Node3D
## Loads map cells near the car and frees distant ones. Godot positions are kept
## small by moving the whole world back towards zero ("origin shifting"); the
## true position is kept separately in 64-bit numbers.

const Grid = preload("res://src/streaming/cell_grid.gd")
const ChunkBuilder = preload("res://src/streaming/chunk_builder.gd")
const RoadChunk = preload("res://src/streaming/road_chunk.gd")
const RoadWorld = preload("res://src/roads/road_world.gd")
const FarBuilder = preload("res://src/terrain/far_builder.gd")
const TERRAIN_SHADER = preload("res://src/terrain/terrain.gdshader")
const BUILDING_SHADER = preload("res://src/buildings/building.gdshader")
const Atmosphere = preload("res://src/environment/atmosphere.gd")
const TreeMeshes = preload("res://src/vegetation/tree_meshes.gd")
const TUNNEL_SHADER = preload("res://src/structures/tunnel.gdshader")
const LagNotes = preload("res://src/diagnostics/lag_notes.gd")

const LOAD_DISTANCE := 2000.0
const UNLOAD_DISTANCE := 2500.0
## Memory ceiling: never more than this many cells in memory.
const MAX_CHUNKS := 32
## Microseconds of map building allowed in one drawn frame, which has about
## 16700 in all at 60 frames a second.
const FRAME_BUDGET := 4000
## A new cell this close to the car (metres) is completed at once.
const URGENT := 120.0
const ALL_TILES := 1000000
const SHIFT_LIMIT := 1000.0
## A multiple of both ground texture repeats, so a shift is invisible.
const SHIFT_STEP := 100.0
const GROUND_SIZE := 8000.0
const GROUND_REACH := 500.0
const EDGE_WARNING_DISTANCE := 400.0
## The distant landscape is rebuilt when the car is this far from its centre.
const FAR_REBUILD := 1500.0
## The flat catch-all ground drops to here once there are hills.
const FALL_CATCH := -20.0

## The ground under the car changed height because its cell was rebuilt.
signal ground_moved(amount: float)

## While true no new background build starts (map files are being saved).
var hold := false
var _focus := Vector2.ZERO  # The car's ground position at the last update.
## Where the player's own car is, so that no parked car appears on top of it.
var car_spot := Vector2.INF
var _far_old := false  # New elevation data: rebuild the distant landscape.

var frame
var store
## ElevationTiles, set before setup(). Without it the world is flat.
var tiles
## True once elevation data exists.
var hills := false
## The railway (RailNetwork), or null. Set by RailSystem, which then calls clear().
var rail_network
var _covered: Dictionary = {}  # Vector2i -> true if there is elevation data
var _far: MeshInstance3D
var _far_centre := Vector2.ZERO  # Grid coordinates (rounded to 100 m).
var _far_job
var _far_task := -1
## Where Godot's zero is: metres east and south of the world origin.
var offset_x := 0.0
var offset_z := 0.0
var chunks: Dictionary = {}  # Vector2i -> RoadChunk
## Newer copies of loaded cells, built out of sight until they are complete.
var _pending: Dictionary = {}  # Vector2i -> RoadChunk
var _discarded: Array = []  # Cells taken out of the scene, being freed bit by bit.
var _work_frame := -1
var _work_time := 0  # Microseconds of map building in this drawn frame.
var _materials: Dictionary = {}
var _sky: Dictionary = {}  # Time of day and weather, from Atmosphere.sky_changed.
var _interiors_checked := 0  # Time (ms) of the last house rooms check.
var _labels_checked := 0  # Time (ms) of the last street name lettering check.
var _ground: Node3D
var _job  # The ChunkBuilder running in the background, or null.
var _task := -1
var _job_started := 0  # Time.get_ticks_usec() when the background job began.
var _stale: Dictionary = {}  # Loaded cells whose saved data has changed.
var _failed: Dictionary = {}  # Cells that could not be read.


func _ready() -> void:
	# Nothing here animates, and origin shifts must apply at once.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _exit_tree() -> void:
	_discard_job()
	_discard_far_job()
	_free_discarded(true)


## Starts afresh with a world frame and a CellStore.
func setup(world_frame, cell_store) -> void:
	clear()
	frame = world_frame
	store = cell_store
	offset_x = 0.0
	offset_z = 0.0
	if _ground == null:
		_create_ground()
	_ground.position = Vector3.ZERO
	_check_terrain()


## True while a map square is being read in the background.
func is_building() -> bool:
	return _job != null


## Call after more elevation data is saved and there were hills already. Only
## the cells it changes are rebuilt, while the game carries on.
func terrain_added(new_tiles: Array) -> void:
	if tiles != null:
		tiles.forget()
	_covered.clear()
	var cells: Array = chunks.keys()
	if _job != null:
		cells.append(_job.cell)
	var affected: Array = []
	for cell in cells:
		if _changes(cell, new_tiles):
			affected.append(cell)
	invalidate(affected)
	_far_old = true


## True if any of these tiles gives better heights somewhere in a cell.
func _changes(cell: Vector2i, new_tiles: Array) -> bool:
	var bounds := Grid.geo_bounds(cell, frame)
	var middle_lat := (bounds[0] + bounds[2]) * 0.5
	var middle_lon := (bounds[1] + bounds[3]) * 0.5
	for tile in new_tiles:
		var zoom: int = tile.z
		if tile.x < floori(tiles.tile_x(bounds[1], zoom)) \
				or tile.x > floori(tiles.tile_x(bounds[3], zoom)) \
				or tile.y < floori(tiles.tile_y(bounds[2], zoom)) \
				or tile.y > floori(tiles.tile_y(bounds[0], zoom)):
			continue
		# Coarser data matters only where there is no fine data.
		if zoom == 14 or not tiles.has_tile(Vector3i(floori(tiles.tile_x(middle_lon, 14)),
				floori(tiles.tile_y(middle_lat, 14)), 14)):
			return true
	return false


func clear() -> void:
	hold = false
	_discard_job()
	for cell in chunks.keys():
		_free_chunk(cell)
	_free_discarded(true)
	_stale.clear()
	_failed.clear()
	_covered.clear()
	_discard_far_job()
	if _far != null:
		remove_child(_far)
		_far.queue_free()
		_far = null


## Call after new elevation data is saved: everything is rebuilt.
func terrain_changed() -> void:
	clear()
	if tiles != null:
		tiles.forget()
	_check_terrain()


## Ground height at a Godot ground position (0 where nothing is loaded).
func ground_height(pos: Vector2) -> float:
	var cell := cell_at(pos)
	if not chunks.has(cell):
		return 0.0
	var chunk = chunks[cell]
	return chunk.height_at(pos - Vector2(chunk.position.x, chunk.position.z))


## True if a Godot ground position is out in the sea.
func in_sea(pos: Vector2) -> bool:
	var cell := cell_at(pos)
	if not chunks.has(cell):
		return false
	var chunk = chunks[cell]
	return chunk.in_sea(pos - Vector2(chunk.position.x, chunk.position.z))


## True if a Godot position is inside a tunnel (below the ground surface).
func in_tunnel(pos: Vector3) -> bool:
	var cell := cell_at(Vector2(pos.x, pos.z))
	if not chunks.has(cell):
		return false
	var chunk = chunks[cell]
	return chunk.in_tunnel(pos - chunk.position)


## Grid coordinates [x, y] of a Godot ground position.
func grid_at(pos: Vector2) -> PackedFloat64Array:
	var origin: PackedFloat64Array = frame.origin_grid()
	return PackedFloat64Array([origin[0] + offset_x + pos.x, origin[1] + offset_z + pos.y])


func cell_at(pos: Vector2) -> Vector2i:
	var grid := grid_at(pos)
	return Grid.cell_of(grid[0], grid[1])


## [latitude, longitude] of a Godot ground position.
func geo_at(pos: Vector2) -> PackedFloat64Array:
	var grid := grid_at(pos)
	return frame.from_grid(grid[0], grid[1])


## Where a cell's corner currently is in the Godot world.
func chunk_position(cell: Vector2i) -> Vector3:
	var origin: PackedFloat64Array = frame.origin_grid()
	return Vector3(cell.x * Grid.SIZE - origin[0] - offset_x, 0.0,
		cell.y * Grid.SIZE - origin[1] - offset_z)


## Call every physics step with the car's ground position.
func update(pos: Vector2) -> void:
	if frame == null:
		return
	_focus = pos
	# There can be several physics steps in one drawn frame: they share one budget.
	if Engine.get_process_frames() != _work_frame:
		_work_frame = Engine.get_process_frames()
		_work_time = 0
	_collect_job()
	var wanted := _wanted(pos, LOAD_DISTANCE)
	_unload(pos, wanted)
	if _job == null and not hold:
		for cell in wanted:
			if (not chunks.has(cell) or _stale.has(cell)) and not _failed.has(cell):
				_start_job(cell)
				break
	_build_cells(pos, wanted)
	_free_discarded(false)
	_move_ground(pos)
	_update_far(pos)
	_update_sign_labels(pos)
	_update_interiors(pos)


## Rooms behind house doorways, made for houses near the player. Checked four times a second.
func _update_interiors(pos: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if now - _interiors_checked < 250:
		return
	_interiors_checked = now
	for chunk in chunks.values():
		chunk.update_interiors(pos - Vector2(chunk.position.x, chunk.position.z))


## Street name lettering exists only near the car. Checked four times a second.
func _update_sign_labels(pos: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if now - _labels_checked < 250:
		return
	_labels_checked = now
	for cell in chunks:
		var chunk = chunks[cell]
		var local := pos - Vector2(chunk.position.x, chunk.position.z)
		if local.x > -200.0 and local.y > -200.0 and local.x < Grid.SIZE + 200.0 \
				and local.y < Grid.SIZE + 200.0:
			chunk.update_labels(local)


## Adds waiting pieces of the loaded cells, nearest first, until this frame's
## time is used up.
func _build_cells(pos: Vector2, wanted: Array[Vector2i]) -> void:
	var grid := grid_at(pos)
	var queue: Array = wanted.duplicate()
	for cell in _pending:
		if not queue.has(cell):
			queue.append(cell)
	for cell in queue:
		if not chunks.has(cell):
			continue
		var replacement: bool = _pending.has(cell)
		var chunk = _pending[cell] if replacement else chunks[cell]
		if not chunk.is_complete():
			# The old copy of a replaced cell is still in use, so only a new cell
			# can be urgent.
			var urgent: bool = not replacement \
				and Grid.distance_to(cell, grid[0], grid[1]) < URGENT
			_tell_car(chunk)
			while not chunk.is_complete() and (urgent or _work_time < FRAME_BUDGET):
				var began := Time.get_ticks_usec()
				chunk.attach(1)
				_work_time += Time.get_ticks_usec() - began
		if replacement and chunk.is_complete():
			_swap(cell)


## Call when the player's car is put down somewhere.
func clear_for_car(spot: Vector2) -> void:
	car_spot = spot
	for cell in chunks:
		_tell_car(chunks[cell])
		chunks[cell].clear_parked(chunks[cell].car_spot)
	for cell in _pending:
		_tell_car(_pending[cell])
		_pending[cell].clear_parked(_pending[cell].car_spot)


func _tell_car(chunk) -> void:
	chunk.car_spot = car_spot - Vector2(chunk.position.x, chunk.position.z)


## Loads every cell within "radius" at once. Used before placing the car.
func load_now(pos: Vector2, radius: float) -> void:
	if frame == null:
		return
	_discard_job()
	for cell in _wanted(pos, radius):
		if not chunks.has(cell) or _stale.has(cell):
			_stale.erase(cell)
			_failed.erase(cell)
			var job = _new_job(cell)
			var built_from := Time.get_ticks_usec()
			job.run()
			LagNotes.add("cell %d,%d built right now (game waits)" % [cell.x, cell.y], built_from, 0.0)
			_add_chunk(cell, job.result)
		if _pending.has(cell):
			_pending[cell].attach(ALL_TILES)
			_swap(cell)
		if chunks.has(cell):
			chunks[cell].attach(ALL_TILES)
	_move_ground(pos)
	_update_far(pos)


## Call after saved data changes; affected cells are rebuilt.
func invalidate(cells: Array) -> void:
	for cell in cells:
		_failed.erase(cell)
		if chunks.has(cell) or (_job != null and _job.cell == cell):
			_stale[cell] = true


## Waits for any background read to finish and adds its cell. Call before
## replacing map files, so that no file is open while it is being rewritten.
func finish_loading() -> void:
	if _job == null:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	var job = _job
	_job = null
	LagNotes.add("cell %d,%d built in the background (since start)" % [job.cell.x, job.cell.y],
		_job_started, 0.0)
	_add_chunk(job.cell, job.result)


## One of the grass or leaf meshes that are copied everywhere ("tuft", "leaves"), or null.
func growth_mesh(kind: String) -> Mesh:
	var meshes: Dictionary = _materials.get("overgrowth", {})
	return meshes.get(kind) as Mesh


## Moves the world back towards zero when the car is far from it. Returns the
## distance moved; the caller must subtract it from everything else.
func shift_if_needed(pos: Vector3) -> Vector3:
	if absf(pos.x) < SHIFT_LIMIT and absf(pos.z) < SHIFT_LIMIT:
		return Vector3.ZERO
	var started := Time.get_ticks_usec()
	var delta := Vector3(snappedf(pos.x, SHIFT_STEP), 0.0, snappedf(pos.z, SHIFT_STEP))
	_focus -= Vector2(delta.x, delta.z)
	car_spot -= Vector2(delta.x, delta.z)
	offset_x += delta.x
	offset_z += delta.z
	for cell in chunks:
		chunks[cell].position = chunk_position(cell)
		chunks[cell].sync_bodies()
	for cell in _pending:
		_pending[cell].position = chunk_position(cell)
		_pending[cell].sync_bodies()
	_place_far()
	_cut_holes()
	_ground.position -= delta
	_sync_ground()
	LagNotes.add("world re-centred", started)
	return delta


## The best starting place near a position, over all loaded cells.
func nearest_road_spot(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	for chunk in chunks.values():
		var corner: Vector2 = Vector2(chunk.position.x, chunk.position.z)
		var spot: Dictionary = chunk.nearest_road_spot(pos - corner)
		if not spot.is_empty() and (best.is_empty() or spot["score"] < best["score"]):
			spot["position"] += corner
			best = spot
	return best


func road_name_near(pos: Vector2) -> String:
	var cell := cell_at(pos)
	if not chunks.has(cell):
		return ""
	var chunk = chunks[cell]
	return chunk.street_near(pos - Vector2(chunk.position.x, chunk.position.z))


## A message for the driver when the map is missing or still loading.
## With "automatic" downloads there is no need to warn about the map's edge.
func notice(pos: Vector2, forward: Vector2, automatic := false) -> String:
	for ahead in [0.0, EDGE_WARNING_DISTANCE]:
		if not automatic and store.coverage(cell_at(pos + forward * ahead)) != "full":
			return "Near the edge of your downloaded map. Esc: download the area around you."
	var here := cell_at(pos)
	if not chunks.has(here) and not _failed.has(here):
		return "Loading map..."
	return ""


func stats() -> Dictionary:
	var triangles := 0
	var buildings := 0
	for chunk in chunks.values():
		triangles += chunk.triangle_count
		buildings += chunk.building_count
	return {"chunks": chunks.size(), "max_chunks": MAX_CHUNKS, "triangles": triangles,
		"buildings": buildings}


## Cells with saved data within "radius", nearest first, at most MAX_CHUNKS.
func _wanted(pos: Vector2, radius: float) -> Array[Vector2i]:
	var grid := grid_at(pos)
	var center := Grid.cell_of(grid[0], grid[1])
	var reach := ceili(radius / Grid.SIZE)
	var found: Array = []  # [distance, cell]
	for x in range(center.x - reach, center.x + reach + 1):
		for y in range(center.y - reach, center.y + reach + 1):
			var cell := Vector2i(x, y)
			var distance := Grid.distance_to(cell, grid[0], grid[1])
			if distance <= radius and (store.has_data(cell) or _has_terrain(cell)):
				found.append([distance, cell])
	found.sort_custom(func(a, b) -> bool: return a[0] < b[0])
	var cells: Array[Vector2i] = []
	for item in found.slice(0, MAX_CHUNKS):
		cells.append(item[1])
	return cells


func _unload(pos: Vector2, wanted: Array[Vector2i]) -> void:
	var grid := grid_at(pos)
	for cell in chunks.keys():
		if Grid.distance_to(cell, grid[0], grid[1]) > UNLOAD_DISTANCE:
			_free_chunk(cell)
	while chunks.size() > MAX_CHUNKS:
		var farthest := Vector2i.ZERO
		var farthest_distance := -1.0
		for cell in chunks:
			var distance := Grid.distance_to(cell, grid[0], grid[1])
			if not wanted.has(cell) and distance > farthest_distance:
				farthest = cell
				farthest_distance = distance
		if farthest_distance < 0.0:
			break
		_free_chunk(farthest)


func _new_job(cell: Vector2i):
	var job = ChunkBuilder.new()
	job.cell = cell
	job.path = store.file_of(cell) if store.has_data(cell) else ""
	job.frame = frame
	job.tiles = tiles if hills else null
	job.rail = rail_network
	return job


func _start_job(cell: Vector2i) -> void:
	_stale.erase(cell)
	_job = _new_job(cell)
	_job_started = Time.get_ticks_usec()
	_task = WorkerThreadPool.add_task(_job.run, false, "Build map cell")


func _collect_job() -> void:
	if _job != null and WorkerThreadPool.is_task_completed(_task):
		finish_loading()


## Waits for the background job and throws its result away.
func _discard_job() -> void:
	if _job == null:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	if chunks.has(_job.cell):
		_stale[_job.cell] = true  # It was being rebuilt; try again later.
	_job = null


func _add_chunk(cell: Vector2i, result: Dictionary) -> void:
	if result.get("error", "No result.") != "":
		_failed[cell] = true
		push_warning("Map cell could not be loaded. %s" % result.get("error", ""))
		return
	var started := Time.get_ticks_usec()
	_drop_pending(cell)  # An older replacement that was not finished.
	# A finished cell stays in use until its replacement is ready. An unfinished
	# one is replaced straight away.
	var replacing: bool = chunks.has(cell) and chunks[cell].is_complete()
	var moved_under_car: bool = chunks.has(cell) and not replacing and cell_at(_focus) == cell
	var old_height := ground_height(_focus) if moved_under_car else 0.0
	if chunks.has(cell) and not replacing:
		_free_chunk(cell)
	var chunk = RoadChunk.new()
	chunk.setup(cell, result, _materials)
	chunk.position = chunk_position(cell)
	_tell_car(chunk)
	if replacing:
		chunk.hold_back()
		_pending[cell] = chunk
	else:
		chunks[cell] = chunk
	add_child(chunk)
	chunk.attach(0)  # The ground, ready before the distant ground is cut.
	if not replacing:
		_cut_holes()
	if moved_under_car:
		ground_moved.emit(ground_height(_focus) - old_height)
	_work_time += Time.get_ticks_usec() - started
	LagNotes.add("replacement started" if replacing else "map section added", started, 1.0)


## Puts a finished replacement in place of the old copy of its cell.
func _swap(cell: Vector2i) -> void:
	var started := Time.get_ticks_usec()
	var chunk = _pending[cell]
	_pending.erase(cell)
	var under_car := cell_at(_focus) == cell
	var old_height := ground_height(_focus) if under_car else 0.0
	_free_chunk(cell)
	chunks[cell] = chunk
	chunk.show_now()
	_cut_holes()
	if under_car:
		ground_moved.emit(ground_height(_focus) - old_height)
	LagNotes.add("map section swapped", started, 1.0)


func _drop_pending(cell: Vector2i) -> void:
	if not _pending.has(cell):
		return
	var chunk = _pending[cell]
	_pending.erase(cell)
	remove_child(chunk)
	_discarded.append(chunk)


func _free_chunk(cell: Vector2i) -> void:
	var started := Time.get_ticks_usec()
	_drop_pending(cell)
	var chunk = chunks[cell]
	chunks.erase(cell)
	remove_child(chunk)
	_discarded.append(chunk)
	_cut_holes()
	LagNotes.add("map section removed", started, 1.0)


## Frees removed cells. Freeing a whole cell at once causes a stutter, so unless
## "everything" is asked for, this stops when the frame's time is used up.
func _free_discarded(everything: bool) -> void:
	while not _discarded.is_empty():
		var chunk: Node = _discarded[0]
		var began := Time.get_ticks_usec()
		if everything or chunk.get_child_count() == 0:
			_discarded.pop_front()
			chunk.free()
		else:
			chunk.get_child(chunk.get_child_count() - 1).free()
		_work_time += Time.get_ticks_usec() - began
		if not everything and _work_time >= FRAME_BUDGET:
			return


## One large flat ground square that follows the car.
func _create_ground() -> void:
	_materials = RoadWorld.make_materials()
	for road_material in ["asphalt", "paint"]:
		_materials[road_material].set_shader_parameter("sun_direction",
			Atmosphere.SUN_DIRECTION.normalized())
	_materials["terrain"] = _terrain_material()
	_materials["far"] = _terrain_material()
	var building := ShaderMaterial.new()
	building.shader = BUILDING_SHADER
	building.set_shader_parameter("sun_direction", Atmosphere.SUN_DIRECTION.normalized())
	_materials["building"] = building
	var lining := ShaderMaterial.new()
	lining.shader = TUNNEL_SHADER
	_materials["tunnel"] = lining
	var board_shader = load("res://src/shops/shop_board.gdshader")
	if board_shader != null:
		var boards := ShaderMaterial.new()
		boards.shader = board_shader
		_materials["shops"] = boards
	# Traffic lights, loaded with load() so a fault only removes them.
	var signal_shader = load("res://src/signals/signal.gdshader")
	if signal_shader != null:
		var signal_material := ShaderMaterial.new()
		signal_material.shader = signal_shader
		_materials["signals"] = signal_material
	# Blender-made traffic lights and shop lamps, with lamps painted by their own shader.
	var signal_library = load("res://src/signals/signal_library.gd")
	var lens_shader = load("res://src/signals/signal_lens.gdshader")
	if signal_library != null and lens_shader != null:
		var models: Dictionary = signal_library.load_meshes()
		_materials["signal_models"] = models
		if not models.is_empty():
			var kinds := ["red", "amber", "green"]
			for k in 3:
				for group in 2:
					_materials["lens_%s%d" % [kinds[k], group]] = _lens_material(lens_shader, k, group)
			_materials["lens_lamp"] = _lens_material(lens_shader, 3, 0)
	# The rounded Blender street lamp, if it has been built.
	var lamp_library = load("res://src/lamps/lamp_library.gd")
	if lamp_library != null:
		var lamp_model: ArrayMesh = lamp_library.load_mesh()
		if lamp_model != null:
			_materials["lamp_model"] = lamp_model
	# Street lamps (poles and the pools of light), loaded with load() like the shop boards.
	for lamp_part in [["lamps", "res://src/lamps/lamp.gdshader"],
			["lamp_pool", "res://src/lamps/lamp_pool.gdshader"]]:
		var lamp_shader = load(lamp_part[1])
		if lamp_shader != null:
			var lamp_material := ShaderMaterial.new()
			lamp_material.shader = lamp_shader
			_materials[lamp_part[0]] = lamp_material
	# Parked cars, cafe furniture and bus stops, loaded with load() in the same way.
	var street_library = load("res://src/street/street_library.gd")
	load("res://src/street/street_planner.gd")  # Ready before the worker thread needs it.
	if street_library != null and street_library.can_instantiate():
		_materials["street"] = street_library.load_meshes()
	# Grass and leaves, loaded with load() in the same way.
	var nature = load("res://src/nature/overgrowth_meshes.gd")
	load("res://src/nature/overgrowth_planner.gd")  # Ready before the worker thread needs it.
	if nature != null and nature.can_instantiate():
		var growth: Dictionary = nature.make()
		_materials["overgrowth"] = growth
		if growth.has("tuft"):
			_materials["overgrowth_paint"] = growth["tuft"].surface_get_material(0)
		# Manholes, drain grates and cat's eyes are drawn the same way, as copies.
		var kit_library = load("res://src/roads/road_kit_library.gd")
		if kit_library != null and kit_library.can_instantiate():
			var kit: Dictionary = kit_library.load_meshes()
			for kit_name: String in kit:
				growth[kit_name] = kit[kit_name]
	# Front fences, loaded with load() so a fault only removes them.
	var fence_shader = load("res://src/fences/fence.gdshader")
	if fence_shader != null:
		var fence_material := ShaderMaterial.new()
		fence_material.shader = fence_shader
		_materials["fences"] = fence_material
	# Rivers and lakes: moving ripples that mirror the sky. Loaded with load(), so that a fault in
	# the water shader leaves the plain flat water in place.
	var water_shader = load("res://src/environment/water.gdshader")
	if water_shader != null:
		var water := ShaderMaterial.new()
		water.shader = water_shader
		water.set_shader_parameter("noise", _materials["terrain"].get_shader_parameter("noise"))
		_materials["water"] = water
	_materials["trees"] = TreeMeshes.make(Atmosphere.SUN_DIRECTION.normalized())
	_materials["trees_near"] = TreeMeshes.make_near(Atmosphere.SUN_DIRECTION.normalized())
	# Street signs. Loaded with load() so that a fault in the sign code can only take
	# the signs away (see also chunk_builder.gd).
	_materials["signs"] = {}
	var library = load("res://src/signs/sign_library.gd")
	load("res://src/signs/sign_planner.gd")  # Ready before the worker thread needs it.
	if library != null and library.can_instantiate():
		_materials["signs"] = library.load_meshes()
	_push_sky()  # The sky may have been announced before these materials existed.
	_ground = Node3D.new()
	add_child(_ground)
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	var mesh := MeshInstance3D.new()
	mesh.mesh = plane
	mesh.material_override = _materials["ground"]
	_ground.add_child(mesh)
	var body := StaticBody3D.new()
	body.collision_layer = RoadWorld.LAYER_GROUND
	body.collision_mask = 0
	body.set_meta("surface", "ground")
	var box := BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE, 2.0, GROUND_SIZE)
	var collision := CollisionShape3D.new()
	collision.shape = box
	body.add_child(collision)
	body.position = Vector3(0.0, -1.0, 0.0)
	_ground.add_child(body)


func _move_ground(pos: Vector2) -> void:
	if Vector2(_ground.position.x, _ground.position.z).distance_to(pos) <= GROUND_REACH:
		return
	_ground.position = Vector3(snappedf(pos.x, SHIFT_STEP), 0.0, snappedf(pos.y, SHIFT_STEP))
	_sync_ground()


func _sync_ground() -> void:
	for child in _ground.get_children():
		if child is StaticBody3D:
			child.force_update_transform()


static func _terrain_material() -> ShaderMaterial:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	noise.fractal_octaves = 4
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.seamless = true
	texture.width = 256
	texture.height = 256
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	material.set_shader_parameter("noise", texture)
	material.set_shader_parameter("sun_direction", Atmosphere.SUN_DIRECTION.normalized())
	return material


## Follows the time of day and the weather: lit windows and shop boards at night, the sea going
## dark, and wet roads in the rain. "state" comes from Atmosphere.sky_changed.
func apply_sky(state: Dictionary) -> void:
	_sky = state
	if not _materials.is_empty():
		_push_sky()


func _push_sky() -> void:
	_push_season()
	_push_wind()
	var night: float = _sky.get("night", 0.0)
	var wet: float = _sky.get("wet", 0.0)
	for part in ["terrain", "far"]:
		_materials[part].set_shader_parameter("daylight", _sky.get("daylight", 1.0))
	_materials["building"].set_shader_parameter("night", night)
	_materials["building"].set_shader_parameter("wet", wet)
	for part in ["shops", "lamps", "lamp_pool", "signals"]:
		if _materials.has(part):
			_materials[part].set_shader_parameter("night", night)
	for part in _materials:
		if str(part).begins_with("lens_"):
			_materials[part].set_shader_parameter("night", night)
	for part in ["asphalt", "paint", "path", "fences", "overgrowth_paint"]:
		if _materials.has(part) and _materials[part] is ShaderMaterial:
			_materials[part].set_shader_parameter("wet", wet)


## The wind sways the long grass and the trees.
func _push_wind() -> void:
	var swaying: Array = []
	if _materials.has("overgrowth_paint"):
		swaying.append(_materials["overgrowth_paint"])
	for part in ["trees", "trees_near"]:
		for mesh in _materials.get(part, []):
			if mesh is Mesh and mesh.get_surface_count() > 0:
				swaying.append(mesh.surface_get_material(0))
	for material in swaying:
		if material is ShaderMaterial:
			material.set_shader_parameter("wind", float(_sky.get("wind", 0.25)))
			material.set_shader_parameter("wind_direction", _sky.get("wind_direction", Vector2(0.94, 0.33)))


## Season colours for the ground, the long grass and the trees.
func _push_season() -> void:
	var painted: Array = [_materials["terrain"], _materials["far"]]
	if _materials.has("overgrowth_paint"):
		painted.append(_materials["overgrowth_paint"])
	for part in ["trees", "trees_near"]:
		for mesh in _materials.get(part, []):
			if mesh is Mesh and mesh.get_surface_count() > 0:
				painted.append(mesh.surface_get_material(0))
	for material in painted:
		if material is ShaderMaterial:
			for season in ["summer", "autumn", "winter", "spring", "frost"]:
				material.set_shader_parameter(season, _sky.get(season, 0.0))


func _lens_material(shader: Shader, kind: int, group: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("kind", kind)
	material.set_shader_parameter("group", float(group))
	return material


func _check_terrain() -> void:
	hills = tiles != null and tiles.any()
	# With hills, the flat ground is only a hidden safety floor.
	for child in _ground.get_children():
		if child is MeshInstance3D:
			child.visible = not hills
		elif child is StaticBody3D:
			child.position.y = (FALL_CATCH if hills else 0.0) - 1.0
	_sync_ground()


func _has_terrain(cell: Vector2i) -> bool:
	if not hills:
		return false
	if not _covered.has(cell):
		var geo: PackedFloat64Array = frame.from_grid((cell.x + 0.5) * Grid.SIZE,
			(cell.y + 0.5) * Grid.SIZE)
		_covered[cell] = tiles.covers(geo[0], geo[1])
	return _covered[cell]


## Starts or collects the background build of the distant landscape.
func _update_far(pos: Vector2) -> void:
	if not hills:
		return
	if _far_job != null:
		if not WorkerThreadPool.is_task_completed(_far_task):
			return
		WorkerThreadPool.wait_for_task_completion(_far_task)
		var job = _far_job
		_far_job = null
		var started := Time.get_ticks_usec()
		if _far == null:
			_far = MeshInstance3D.new()
			add_child(_far)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.arrays)
		mesh.surface_set_material(0, _materials["far"])
		_far.mesh = mesh
		_far_centre = Vector2(job.centre_x - frame.origin_grid()[0],
			job.centre_y - frame.origin_grid()[1])
		_place_far()
		_cut_holes()
		LagNotes.add("distant hills updated", started)
		return
	var here := Vector2(offset_x, offset_z) + pos
	if _far != null and not _far_old and here.distance_to(_far_centre) < FAR_REBUILD:
		return
	_far_old = false
	var grid := grid_at(pos)
	_far_job = FarBuilder.new()
	_far_job.centre_x = snappedf(grid[0], FarBuilder.NEAR_STEP)
	_far_job.centre_y = snappedf(grid[1], FarBuilder.NEAR_STEP)
	_far_job.frame = frame
	_far_job.tiles = tiles
	_far_task = WorkerThreadPool.add_task(_far_job.run, false, "Build distant landscape")


## _far_centre is measured from the world origin, so it survives origin shifts.
func _place_far() -> void:
	if _far != null:
		_far.position = Vector3(_far_centre.x - offset_x, 0.0, _far_centre.y - offset_z)


func _discard_far_job() -> void:
	if _far_job == null:
		return
	WorkerThreadPool.wait_for_task_completion(_far_task)
	_far_job = null


## Hides the distant ground wherever a detailed cell is shown.
func _cut_holes() -> void:
	if not _materials.has("far"):
		return
	var corners := PackedVector2Array()
	for chunk in chunks.values():
		if corners.size() < MAX_CHUNKS:
			corners.append(Vector2(chunk.position.x, chunk.position.z))
	var count := corners.size()
	corners.resize(MAX_CHUNKS)
	_materials["far"].set_shader_parameter("holes", corners)
	_materials["far"].set_shader_parameter("hole_count", count)
