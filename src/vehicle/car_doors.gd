extends Node3D
## The car's two doors, so they can swing open when the person climbs in or out.
##
## The car models have no separate door parts (the whole side is one body mesh), so each door is
## built here: a painted panel on the side of the body, hinged at its front edge, with a dark gap
## around it that shows as the doorway while the door is open. Where it goes is measured from the
## body mesh itself, so it fits whatever car is loaded. It adds no collision and no cost while
## closed beyond a few boxes.

## How far a door swings open, in degrees.
const OPEN_DEGREES := 68.0
const DOOR_LENGTH := 1.05
const THICKNESS := 0.035
## How far in front of the eyes the hinge is.
const HINGE_AHEAD := 0.8
## Lower and upper edge of the door, as shares of the body's height.
const LOW_SHARE := 0.16
const HIGH_SHARE := 0.62
const FALLBACK_SIDE_X := 0.82

## Hinge nodes by side: +1 right, -1 left.
var _hinges := {}
var built := false
## The doorway's colour: a plain dark grey like door lining (the old lookup of the car's lining
## material gave white, because that material's colour comes from a texture).
const INSIDE_COLOUR := Color(0.2, 0.2, 0.22)
var _gaps := {}
## Where each door's handle is while the door is shut, in the car's own space.
var _handle_rest := {}
var _handles := {}


## Builds both doors for "car". "eye_z" is the driver's eye position along the car.
func build(car: Node3D, eye_z: float) -> void:
	var body := _find_body(car)
	if body == null:
		return
	var points := _body_points(car, body)
	if points.is_empty():
		return
	var low := INF
	var high := -INF
	for p in points:
		low = minf(low, p.y)
		high = maxf(high, p.y)
	var span := high - low
	var y0 := low + LOW_SHARE * span
	var y1 := low + HIGH_SHARE * span
	var hinge_ahead := HINGE_AHEAD
	var door_length := DOOR_LENGTH
	var data: Variant = car.get("car_data")
	if data is Dictionary and (data as Dictionary).get("door") is Dictionary:
		var door: Dictionary = (data as Dictionary)["door"]
		hinge_ahead = float(door.get("hinge_ahead", HINGE_AHEAD))
		door_length = float(door.get("length", DOOR_LENGTH))
	var z0 := eye_z - hinge_ahead
	var z1 := z0 + door_length
	var paint: Material = body.get_active_material(0)
	for side: float in [1.0, -1.0]:
		var side_x := _side_surface(points, side, z0, z1, y0, y1)
		_make_door(side, side_x, y0, y1, z0, door_length, paint)
	built = not _hinges.is_empty()


## Opens a door: 0 closed, 1 fully open. "side" is +1 for the right door and -1 for the left.
func set_open(side: float, amount: float) -> void:
	var hinge: Node3D = _hinges.get(1.0 if side >= 0.0 else -1.0)
	if hinge == null:
		return
	hinge.rotation.y = deg_to_rad(OPEN_DEGREES) * clampf(amount, 0.0, 1.0) * (1.0 if side >= 0.0 else -1.0)
	var gap: Node3D = _gaps.get(1.0 if side >= 0.0 else -1.0)
	if gap != null:
		gap.visible = amount > 0.02


## Where the door's handle is now, in the world (it moves as the door opens).
func handle_position(side: float) -> Vector3:
	var handle: Node3D = _handles.get(1.0 if side >= 0.0 else -1.0)
	return handle.global_position if handle != null else global_position


## Where the handle is while the door is shut, in the car's own space.
func handle_rest(side: float) -> Vector3:
	return _handle_rest.get(1.0 if side >= 0.0 else -1.0, Vector3.ZERO)


func close_all() -> void:
	for side: float in _hinges:
		set_open(side, 0.0)


## The largest mesh named like a body shell, else the largest mesh in the car.
func _find_body(car: Node3D) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_score := -1.0
	for node in car.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or instance.mesh.get_surface_count() == 0:
			continue
		var size := instance.mesh.get_aabb().size
		var score := size.x * size.y * size.z
		var name_text := String(instance.name).to_lower()
		if name_text.contains("body_shell") or name_text.contains("shell"):
			score += 1000.0
		if score > best_score:
			best_score = score
			best = instance
	return best


## The body's vertices in the car's own space.
func _body_points(car: Node3D, body: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var to_car: Transform3D = car.global_transform.affine_inverse() * body.global_transform
	for surface in body.mesh.get_surface_count():
		var arrays := body.mesh.surface_get_arrays(surface)
		var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
		if vertices is PackedVector3Array:
			for v: Vector3 in vertices:
				out.append(to_car * v)
	return out


## How far out the body's side is across the door area (the largest sideways distance there).
func _side_surface(points: PackedVector3Array, side: float, z0: float, z1: float,
		y0: float, y1: float) -> float:
	var best := 0.0
	for p in points:
		if p.z < z0 or p.z > z1 or p.y < y0 or p.y > y1:
			continue
		if p.x * side > best:
			best = p.x * side
	return best if best > 0.3 else FALLBACK_SIDE_X


func _make_door(side: float, side_x: float, y0: float, y1: float, z0: float, length: float, paint: Material) -> void:
	var height := y1 - y0
	# The dark gap around the door: shows as the open doorway, and as the shut line when closed.
	var gap_material := StandardMaterial3D.new()
	gap_material.albedo_color = INSIDE_COLOUR
	gap_material.roughness = 1.0
	var gap := MeshInstance3D.new()
	var gap_mesh := BoxMesh.new()
	gap_mesh.size = Vector3(0.006, height - 0.03, length - 0.05)
	gap.mesh = gap_mesh
	gap.material_override = gap_material
	gap.position = Vector3(side * (side_x + 0.001), (y0 + y1) * 0.5, z0 + length * 0.5)
	gap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gap.visible = false  # Only shown while the door is open, so there is no line round a shut door.
	_gaps[side] = gap
	add_child(gap)
	# The hinge is at the front edge; the panel hangs behind it.
	var hinge := Node3D.new()
	hinge.position = Vector3(side * (side_x - THICKNESS * 0.5 + 0.006), (y0 + y1) * 0.5, z0)
	add_child(hinge)
	var panel := MeshInstance3D.new()
	var panel_mesh := BoxMesh.new()
	panel_mesh.size = Vector3(THICKNESS, height, length - 0.02)
	panel.mesh = panel_mesh
	if paint != null:
		panel.material_override = paint
	else:
		var grey := StandardMaterial3D.new()
		grey.albedo_color = Color(0.6, 0.6, 0.62)
		panel.material_override = grey
	panel.position = Vector3(0.0, 0.0, length * 0.5)
	hinge.add_child(panel)
	var handle_material := StandardMaterial3D.new()
	handle_material.albedo_color = Color(0.08, 0.08, 0.09)
	handle_material.metallic = 0.2
	handle_material.roughness = 0.5
	var handle := MeshInstance3D.new()
	var handle_mesh := BoxMesh.new()
	handle_mesh.size = Vector3(0.02, 0.025, 0.11)
	handle.mesh = handle_mesh
	handle.material_override = handle_material
	handle.position = Vector3(side * (THICKNESS * 0.5 + 0.008), height * 0.5 - 0.05, length * 0.82)
	hinge.add_child(handle)
	_hinges[side] = hinge
	_handles[side] = handle
	_handle_rest[side] = hinge.position + handle.position
