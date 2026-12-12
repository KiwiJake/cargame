extends Node3D
## Real 3D grass in open fields. Tufts grow on the ground around the player and are forgotten
## behind. They use the same tuft mesh and material as the long grass on the verges, so they
## sway in the wind, yellow in autumn, go to straw in winter and frost over, like it does.
##
## A tuft is planted only where a ray dropped from above hits the ground (surface "ground"),
## and where the ground within CLEAR metres on every side is ground too, so none grow on roads,
## footpaths, building yards or tree trunks. "exclude" is an extra test for the railway.

const CELL := 1.25  # One tuft at most in each square this size, metres.
const RADIUS := 34.0  # Tufts are planted this far round the player.
const KEEP := 42.0  # And forgotten beyond this.
const MAX_TUFTS := 3000
const PER_FRAME := 48  # Squares looked at in each physics frame.
const CLEAR := 5.0  # Ground must be open this far round (roads and paths would show as not ground).
const BLOCK := 4.0  # Open-ground checks are shared by squares this size.
const MASK := 7  # Road, ground and building collision.
const FLAT := 0.85  # The ground is too steep for grass below this normal.

## The tuft mesh (from overgrowth_meshes.gd), set by the world before grass can grow.
var tuft: Mesh
## Callable(Vector2 world_xz) -> bool: true where grass must not grow (railway).
var exclude := Callable()
var enabled := true:
	set(value):
		enabled = value
		if not enabled:
			reset()

var _focus := Vector3.ZERO
var _has_focus := false
var _multi: MultiMesh
var _planted: Dictionary = {}  # square -> slot in the multimesh, or -1 for "no grass here".
var _spare: Array[int] = []
var _queue: Array[Vector2i] = []
var _home := Vector2i(1 << 30, 1 << 30)
var _blocks: Dictionary = {}  # block -> true if its ground is open.
var _tidy := 0.0
var _rebuild := 0.0
var _hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)


## Tells the field where the player is, in the same world as the car. Call every frame.
func follow(point: Vector3) -> void:
	_focus = point
	_has_focus = true


## The world was moved back towards zero by this much (see WorldStreamer.shift_if_needed).
## Planted tufts keep their places because this node moves with the world.
func shifted(moved: Vector3) -> void:
	position -= moved


## Forgets all grass, for a jump to another place.
func reset() -> void:
	_planted.clear()
	_queue.clear()
	_blocks.clear()
	_home = Vector2i(1 << 30, 1 << 30)
	if _multi != null:
		_spare.clear()
		for i in MAX_TUFTS:
			_multi.set_instance_transform(MAX_TUFTS - 1 - i, _hidden)
			_spare.append(i)


func _make() -> void:
	_multi = MultiMesh.new()
	_multi.transform_format = MultiMesh.TRANSFORM_3D
	_multi.mesh = tuft
	_multi.instance_count = MAX_TUFTS
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _multi
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	reset()


func _physics_process(delta: float) -> void:
	if tuft == null or not _has_focus or not enabled:
		return
	if _multi == null:
		_make()
	var here := _focus - position
	var home := Vector2i(floori(here.x / CELL), floori(here.z / CELL))
	_rebuild -= delta
	var moved := Vector2(home - _home).length() * CELL
	# Look for new squares after moving a few metres, and every couple of seconds in case the map
	# has loaded where an earlier look found nothing.
	if moved >= 4.0 or _rebuild <= 0.0:
		_rebuild = 2.0
		if moved > KEEP:
			reset()
		_home = home
		_fill_queue(here)
		_multi.custom_aabb = AABB(here - Vector3(KEEP, 120.0, KEEP),
			Vector3(KEEP * 2.0, 240.0, KEEP * 2.0))
	_tidy -= delta
	if _tidy <= 0.0:
		_tidy = 0.5
		_forget(here)
	var budget := PER_FRAME
	while budget > 0 and not _queue.is_empty():
		_plant(_queue.pop_back(), here)
		budget -= 1


## The squares round "here" that have not been looked at, the nearest last (so pop_back takes it).
func _fill_queue(here: Vector3) -> void:
	var found: Array = []
	var reach := ceili(RADIUS / CELL)
	var home := Vector2(here.x, here.z)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var cell := Vector2i(_home.x + dx, _home.y + dz)
			if _planted.has(cell):
				continue
			var gap := (Vector2(cell) + Vector2(0.5, 0.5)) * CELL - home
			if gap.length() <= RADIUS:
				found.append([gap.length_squared(), cell])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	_queue.clear()
	for entry: Array in found:
		_queue.append(entry[1])


## Takes back the tufts that are now far behind.
func _forget(here: Vector3) -> void:
	var home := Vector2(here.x, here.z)
	for cell: Vector2i in _planted.keys():
		var gap := (Vector2(cell) + Vector2(0.5, 0.5)) * CELL - home
		if gap.length() > KEEP:
			var slot: int = _planted[cell]
			if slot >= 0:
				_multi.set_instance_transform(slot, _hidden)
				_spare.append(slot)
			_planted.erase(cell)
	if _blocks.size() > 3000:
		_blocks.clear()


func _noise(cell: Vector2i, salt: float) -> float:
	var n := sin(float(cell.x) * 127.1 + float(cell.y) * 311.7 + salt * 74.7) * 43758.5453
	return n - floorf(n)


func _plant(cell: Vector2i, here: Vector3) -> void:
	if _planted.has(cell) or _spare.is_empty():
		return
	var spot := Vector2((cell.x + 0.2 + 0.6 * _noise(cell, 1.0)) * CELL,
		(cell.y + 0.2 + 0.6 * _noise(cell, 2.0)) * CELL)
	var open := _open_block(spot, here.y)
	if open < 0:
		return  # The map is not loaded here yet: try again when the player moves on.
	if open == 0:
		_planted[cell] = -1
		return
	var hit := _ground_at(spot, here.y)
	if hit.is_empty():
		return
	if hit["surface"] != "ground" or float(hit["slope"]) < FLAT:
		_planted[cell] = -1
		return
	var slot: int = _spare.pop_back()
	var size := 1.0 + 0.8 * _noise(cell, 4.0)
	var turned := Basis(Vector3.UP, TAU * _noise(cell, 3.0)).scaled(Vector3(size * 1.1, size, size * 1.1))
	_multi.set_instance_transform(slot, Transform3D(turned, Vector3(spot.x, float(hit["y"]) - 0.03, spot.y)))
	_planted[cell] = slot


## 1 if the ground round this spot is open, 0 if a road, path, building or the railway is
## near, -1 if the map is not loaded yet.
func _open_block(spot: Vector2, ref_y: float) -> int:
	var block := Vector2i(floori(spot.x / BLOCK), floori(spot.y / BLOCK))
	if _blocks.has(block):
		return 1 if _blocks[block] else 0
	var middle := (Vector2(block) + Vector2(0.5, 0.5)) * BLOCK
	for step: Vector2 in [Vector2.ZERO, Vector2(CLEAR, 0.0), Vector2(-CLEAR, 0.0),
			Vector2(0.0, CLEAR), Vector2(0.0, -CLEAR)]:
		var hit := _ground_at(middle + step, ref_y)
		if hit.is_empty():
			return -1
		if hit["surface"] != "ground":
			_blocks[block] = false
			return 0
	if exclude.is_valid():
		var world := to_global(Vector3(middle.x, 0.0, middle.y))
		if exclude.call(Vector2(world.x, world.z)):
			_blocks[block] = false
			return 0
	_blocks[block] = true
	return 1


## What a ray dropped on this spot hits first: { "surface", "y" (height here), "slope" (how
## level, 1 is flat) }, or {} if it hits nothing.
func _ground_at(spot: Vector2, ref_y: float) -> Dictionary:
	var from := to_global(Vector3(spot.x, ref_y + 40.0, spot.y))
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -120.0, 0.0), MASK)
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var body := hit["collider"] as Node
	var surface := ""
	if body != null:
		surface = str(body.get_meta("surface", ""))
	var normal: Vector3 = hit["normal"]
	return {"surface": surface, "y": to_local(hit["position"]).y, "slope": normal.y}
