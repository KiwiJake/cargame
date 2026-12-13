extends "res://src/roads/road_world.gd"
## One loaded map cell: its roads, collision, water and street names. It is
## added to the scene in small pieces so that loading does not cause a stutter.

const Structures = preload("res://src/structures/structure_builder.gd")
const HouseInterior = preload("res://src/buildings/house_interior.gd")
const LagNotes = preload("res://src/diagnostics/lag_notes.gd")
const RailCrossing = preload("res://src/rail/rail_crossing.gd")
const TreeMeshes = preload("res://src/vegetation/tree_meshes.gd")
## Trees are grouped in squares this wide, so that each group can switch between its
## detailed and simple look by its own distance from the camera.
const TREE_GROUP := 64.0

## Corners in one piece of ground or building collision (2000 triangles). One
## shape for a whole cell takes too long to prepare in a single frame.
const PIECE := 6000
## Houses get rooms behind their doorway within this distance of the player (metres), and
## lose them beyond the second distance.
const BUILD_RANGE := 90.0
const DROP_RANGE := 130.0

var cell: Vector2i
var triangle_count := 0
var _tiles: Array = []
var _next := 0
var _water := PackedVector3Array()
var _streets
var _terrain
var _ground: Dictionary = {}
var _buildings: Array = []
var _walls := PackedVector3Array()
var building_count := 0
## Houses with a doorway, from the building builder, and the rooms built behind them while
## the player is near: index -> Node3D (null if the rooms could not be made).
var _entrances: Array = []
var _entrance_spots := PackedVector2Array()
var _interiors: Dictionary = {}
var _trees: Array = []
var _trunks := PackedVector3Array()
var _result: Dictionary = {}  # Bridge and tunnel geometry waiting to be added.
var _tunnels: Array = []
var _ground_mesh: MeshInstance3D
var _house_mesh: MeshInstance3D
var _photo: Array = []  # [texture, u, v] while a photo is shown.
var _solid: Array = []  # [faces, layer, surface] for collision still to be made.
var _held := false  # Hidden and not solid, while waiting to replace an old copy.
var _signs: Array = []  # Street signs still to be added (see src/signs/sign_planner.gd).
var _sign_walls := PackedVector3Array()
var _lamps: Dictionary = {}  # Street lamps from the planner, until they are added.
var _lights: Dictionary = {}  # Traffic lights from the planner, until they are added.
var _fences: Dictionary = {}  # Front fences from the planner, until they are added.
var _extras: Dictionary = {}  # Medians, beacons and distance signs, until added.
var _rails: Dictionary = {}  # Railway geometry from RailPlanner.
var _overgrowth: Array = []  # [kind, transforms] groups of grass and leaves still to add.
var _street_life: Dictionary = {}  # Parked cars, cafe seating and bus stops, until added.
var _parked: Array = []  # [MultiMesh, index, CollisionShape3D or null, Vector2 position]
## Where the player's car is, from this cell's corner: no parked car appears on top of it.
var car_spot := Vector2.INF
var _shops: Dictionary = {}  # Shop boards from the planner, until they are added.
var _blades: Array = []  # Street name blades: { pos, yaw, text, labels } for the lettering.

## Street name lettering is made for blades nearer than LABEL_NEAR metres and removed
## beyond LABEL_FAR. Lettering is a node each, so it is only kept near the car.
const LABEL_NEAR := 60.0
const LABEL_FAR := 90.0
## Where the faces of a blade are, along its own z axis (see tools/assets/signs_common.py).
const BLADE_FRONT := 0.058
const BLADE_BACK := 0.036


func setup(cell_id: Vector2i, result: Dictionary, shared_materials: Dictionary) -> void:
	cell = cell_id
	materials = shared_materials
	graph = result["graph"]
	_tiles = result["tiles"]
	_water = result["water"]
	_streets = result["streets"]
	_terrain = result["terrain"]
	_ground = result["ground"]
	_buildings = result["buildings"]
	_walls = result["walls"]
	building_count = result["building_count"]
	_entrances = result.get("entrances", [])
	for entrance: Dictionary in _entrances:
		_entrance_spots.append((entrance["a"] as Vector2)
			+ (entrance["along"] as Vector2) * (float(entrance["from"]) + float(entrance["to"])) * 0.5)
	_trees = result["trees"]
	_trunks = result["trunks"]
	_tunnels = result["tunnels"]
	_signs = result.get("signs", [])
	_shops = result.get("shops", {})
	_lamps = result.get("lamps", {})
	_fences = result.get("fences", {})
	_street_life = result.get("street", {})
	var growth: Dictionary = result.get("overgrowth", {})
	for key in growth:
		_overgrowth.append([key[0], growth[key]])
	_lights = result.get("signals", {})
	_extras = result.get("extras", {})
	_rails = result.get("rails", {})
	_sign_walls = result.get("sign_walls", PackedVector3Array())
	_result = result


## Adds up to "budget" small pieces to the scene and returns how many were added.
## The ground can be seen at once, even with a budget of 0. Its collision comes
## first among the pieces, then bridges, buildings, trees, water and roads.
func attach(budget: int) -> int:
	if not _ground.is_empty():
		var started := Time.get_ticks_usec()
		var surface: ShaderMaterial = materials["terrain"]
		if not _result["openings"].is_empty():
			surface = _cut_material(surface, _result["openings"])
		_ground_mesh = _add_landscape(_ground["arrays"], surface, _ground["faces"],
			LAYER_GROUND, "ground")
		_ground = {}
		LagNotes.add("ground picture", started, 1.0)
	var added := 0
	while added < budget and _add_next_piece():
		added += 1
	return added


func is_complete() -> bool:
	return _ground.is_empty() and _solid.is_empty() and _result.is_empty() \
		and _buildings.is_empty() and _trees.is_empty() and _water.is_empty() \
		and _signs.is_empty() and _shops.is_empty() and _lamps.is_empty() and _lights.is_empty() \
		and _fences.is_empty() and _street_life.is_empty() and _extras.is_empty() and _rails.is_empty() \
		and _overgrowth.is_empty() and _next >= _tiles.size()


## Builds the rooms of houses whose doorway is within BUILD_RANGE of the player (a position
## in this cell's own coordinates) and removes those of houses beyond DROP_RANGE.
## A few are made per call, so that walking up to a street of houses does not stutter.
func update_interiors(local: Vector2) -> void:
	if _held or _entrances.is_empty():
		return
	var made := 0
	for i in _entrances.size():
		var distance := _entrance_spots[i].distance_to(local)
		if _interiors.has(i):
			if distance > DROP_RANGE:
				var old = _interiors[i]
				_interiors.erase(i)
				if old != null:
					old.queue_free()
		elif distance < BUILD_RANGE and made < 2:
			made += 1
			var room = HouseInterior.new().create(_entrances[i], _terrain.height,
				materials["building"])
			_interiors[i] = room
			if room != null:
				add_child(room)


## The nearest front door within "reach" metres of "local" (a position in this cell's own
## coordinates) that has its rooms built, or -1.
func nearest_door(local: Vector2, reach: float) -> int:
	var best := -1
	var best_distance := reach
	for i in _interiors:
		if _interiors[i] == null:
			continue
		var distance := _entrance_spots[i].distance_to(local)
		if distance < best_distance:
			best_distance = distance
			best = i
	return best


## For the stats screen and for telling the person why no door answered: how many house
## doors this cell has, how many have rooms built, and the distance to the nearest one.
func door_info(local: Vector2) -> Dictionary:
	var built := 0
	for i in _interiors:
		if _interiors[i] != null:
			built += 1
	var nearest := INF
	for spot in _entrance_spots:
		nearest = minf(nearest, spot.distance_to(local))
	return {"doors": _entrances.size(), "built": built, "nearest": nearest}


## True if that door is open or opening.
func door_is_open(index: int) -> bool:
	if not _interiors.has(index) or _interiors[index] == null:
		return false
	return bool((_interiors[index].get_meta("leaf") as Node3D).get_meta("open", false))


## Swings the door open or shut. Returns true if it is now open.
func toggle_door(index: int) -> bool:
	if not _interiors.has(index) or _interiors[index] == null:
		return false
	var leaf: Node3D = _interiors[index].get_meta("leaf")
	var opening := not bool(leaf.get_meta("open", false))
	leaf.set_meta("open", opening)
	var swing := create_tween()
	swing.tween_property(leaf, "rotation:y", -HouseInterior.DOOR_OPEN if opening else 0.0, 0.55) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return opening


## Hides the cell and leaves it without collision until show_now(). Call before
## attach().
func hold_back() -> void:
	_held = true
	visible = false


## Puts a held back cell into use.
func show_now() -> void:
	_held = false
	visible = true
	for child in get_children():
		if child is StaticBody3D and child.has_meta("layer"):
			child.collision_layer = child.get_meta("layer")


## Adds the next piece still waiting. False if there is none.
func _add_next_piece() -> bool:
	var started := Time.get_ticks_usec()
	var part := ""
	if not _solid.is_empty():
		part = "collision piece"
		var piece: Array = _solid.pop_front()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(piece[0])
		shape.backface_collision = true
		_add_body(shape, Vector3.ZERO, piece[1], piece[2])
	elif not _result.is_empty():
		part = "bridges and tunnels"
		_add_structures(_result)
		_result = {}
	elif not _rails.is_empty():
		part = "railway"
		_add_rails()
		_rails = {}
	elif not _buildings.is_empty():
		part = "buildings picture"
		_house_mesh = _add_landscape(_buildings, materials["building"], _walls,
			LAYER_BUILDING, "building")
		_buildings = []
		_walls = PackedVector3Array()
		if not _photo.is_empty():
			set_photo(_photo[0], _photo[1], _photo[2])  # For the new roofs.
	elif not _trees.is_empty():
		part = "trees"
		_add_trees()
		_trees = []
	elif not _signs.is_empty():
		part = "street signs"
		_add_signs()
		_signs = []
	elif not _shops.is_empty():
		part = "shop boards"
		_add_shops()
		_shops = {}
	elif not _lamps.is_empty():
		part = "street lamps"
		_add_lamps()
		_lamps = {}
	elif not _lights.is_empty():
		part = "traffic lights"
		_add_lights()
		_lights = {}
	elif not _fences.is_empty():
		part = "fences"
		_add_fences()
		_fences = {}
	elif not _street_life.is_empty():
		part = "parked cars and street furniture"
		_add_street_life()
		_street_life = {}
	elif not _extras.is_empty():
		part = "medians and road signs"
		_add_extras()
		_extras = {}
	elif not _water.is_empty():
		part = "water"
		_add_water(_water)
		_water = PackedVector3Array()
	elif _next < _tiles.size():
		part = "roads"
		var tile: Dictionary = _tiles[_next]
		triangle_count += _add_tile(tile["road"], tile["marks"], tile.get("path", PackedVector3Array()))
		_tiles[_next] = {}  # The mesh now holds this data.
		_next += 1
	elif not _overgrowth.is_empty():
		part = "grass and leaves"
		_add_overgrowth(_overgrowth.pop_back())
	else:
		return false
	LagNotes.add(part, started, 3.0)
	return true


func _add_body(shape: Shape3D, position_in_world: Vector3, layer: int, surface: String) -> void:
	super(shape, position_in_world, layer, surface)
	if _held:
		var body: StaticBody3D = get_child(get_child_count() - 1)
		body.set_meta("layer", layer)
		body.collision_layer = 0


## Ground height at a position measured from this cell's corner. River beds are
## ignored, so that a car is never placed below a road.
func height_at(local: Vector2) -> float:
	return _terrain.road_height(local)


## True if a position measured from this cell's corner is out in the sea.
func in_sea(local: Vector2) -> bool:
	return _terrain.is_sea(local)


## True if a position in this cell is inside a tunnel.
func in_tunnel(local: Vector3) -> bool:
	return Structures.inside_tunnel(_tunnels, local, 1.0)


## For diagnosis: how many tunnel pieces this cell has, how far the nearest is from a position
## measured from the cell's corner, and the tunnel floor height there.
func tunnel_note(local: Vector3) -> String:
	if _tunnels.is_empty():
		return "no tunnel pieces"
	var best := INF
	var floor_at := 0.0
	for piece in _tunnels:
		var a: Vector3 = piece["a"]
		var d: float = Vector2(a.x - local.x, a.z - local.z).length()
		if d < best:
			best = d
			floor_at = a.y
	return "%d pieces, nearest %.0f m, floor %.0f m, car %.0f m" % [_tunnels.size(), best,
		floor_at, local.y]


func _add_structures(result: Dictionary) -> void:
	if not result["deck"].is_empty():
		triangle_count += _add_tile(result["deck"], result["deck_marks"])
	if not result["concrete"].is_empty():
		_add_landscape(result["concrete"], materials["building"], result["concrete_solid"],
			LAYER_BUILDING, "building")
	if not result["lining"].is_empty():
		# Tunnel walls are in "concrete_solid" too, even with no other concrete.
		var walls := PackedVector3Array()
		if result["concrete"].is_empty():
			walls = result["concrete_solid"]
		_add_landscape(result["lining"], materials["tunnel"], walls, LAYER_BUILDING, "building")


## A copy of the ground material with openings for this cell's tunnels.
func _cut_material(base: ShaderMaterial, openings: Array) -> ShaderMaterial:
	var material: ShaderMaterial = base.duplicate()
	var starts := PackedVector4Array()
	var ends := PackedVector4Array()
	for piece in openings:
		var a: Vector3 = piece["a"]
		var b: Vector3 = piece["b"]
		starts.append(Vector4(a.x, a.y, a.z, piece["half"]))
		ends.append(Vector4(b.x, b.y, b.z, piece["half"]))
	var count := starts.size()
	starts.resize(Structures.MAX_CUTS)
	ends.resize(Structures.MAX_CUTS)
	material.set_shader_parameter("cut_a", starts)
	material.set_shader_parameter("cut_b", ends)
	material.set_shader_parameter("cut_count", count)
	return material


func _add_trees() -> void:
	var near_meshes: Array = materials.get("trees_near", [])
	for shape in _trees.size():
		var transforms: Array = _trees[shape]
		if transforms.is_empty():
			continue
		var groups: Dictionary = {}  # Vector2i -> Array of Transform3D
		for tree in transforms:
			var key := Vector2i(floori(tree.origin.x / TREE_GROUP), floori(tree.origin.z / TREE_GROUP))
			if not groups.has(key):
				groups[key] = []
			groups[key].append(tree)
		for key in groups:
			var detailed := shape < near_meshes.size()
			if detailed:
				_add_tree_group(near_meshes[shape], groups[key], 0.0, TreeMeshes.NEAR_RANGE)
			_add_tree_group(materials["trees"][shape], groups[key],
				TreeMeshes.NEAR_RANGE if detailed else 0.0, 0.0)
	if not _trunks.is_empty():
		var trunks := ConcavePolygonShape3D.new()
		trunks.set_faces(_trunks)
		trunks.backface_collision = true
		_add_body(trunks, Vector3.ZERO, LAYER_BUILDING, "tree")


## One group of trees as a MultiMesh. A range of 0 means no limit on that side.
func _add_tree_group(mesh: Mesh, transforms: Array, show_from: float, show_until: float) -> void:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = transforms.size()
	for i in transforms.size():
		many.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = many
	instance.visibility_range_begin = show_from
	instance.visibility_range_end = show_until
	add_child(instance)


## Street signs: one MultiMesh for each model, and collision for the poles.
func _add_signs() -> void:
	var meshes: Dictionary = materials.get("signs", {})
	if not meshes.is_empty():
		var groups: Dictionary = {}  # model name -> Array of Transform3D
		for item in _signs:
			var kind := str(item["kind"])
			var model := "sign_" + kind
			if not meshes.has(model):
				continue
			var yaw := float(item["yaw"])
			var pos: Vector3 = item["pos"]
			var orientation := Basis(Vector3.UP, yaw)
			if kind == "blade":
				# The model is one metre long; stretch it along its own length only.
				orientation = orientation * Basis.from_scale(Vector3(float(item["length"]), 1.0, 1.0))
				_blades.append({"pos": pos, "yaw": yaw, "text": str(item["text"]), "labels": []})
			if not groups.has(model):
				groups[model] = []
			groups[model].append(Transform3D(orientation, pos))
		for model in groups:
			var transforms: Array = groups[model]
			var many := MultiMesh.new()
			many.transform_format = MultiMesh.TRANSFORM_3D
			many.mesh = meshes[model]
			many.instance_count = transforms.size()
			for i in transforms.size():
				many.set_instance_transform(i, transforms[i])
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = many
			add_child(instance)
	for start in range(0, _sign_walls.size(), PIECE):
		_solid.append([_sign_walls.slice(start, start + PIECE), LAYER_BUILDING, "building"])
	_sign_walls = PackedVector3Array()


## Street lamp poles and heads, and the pools of light under them (visible at night only).
func _add_lamps() -> void:
	var mesh := ArrayMesh.new()
	var lamp_material = materials.get("lamps")
	var model: Mesh = materials.get("lamp_model")
	var spots: Array = _lamps.get("spots", [])
	if model != null and not spots.is_empty():
		# The rounded Blender lamp: one shape, drawn once per spot.
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = model
		many.instance_count = spots.size()
		for i in spots.size():
			many.set_instance_transform(i, spots[i])
		var lamp_instance := MultiMeshInstance3D.new()
		lamp_instance.multimesh = many
		lamp_instance.material_override = lamp_material
		lamp_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lamp_instance)
	else:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _lamps["vertices"]
		arrays[Mesh.ARRAY_NORMAL] = _lamps["normals"]
		arrays[Mesh.ARRAY_COLOR] = _lamps["colors"]
		arrays[Mesh.ARRAY_INDEX] = _lamps["indices"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if lamp_material != null:
			mesh.surface_set_material(0, lamp_material)
	var pool_material = materials.get("lamp_pool")
	if pool_material != null:
		var pool := []
		pool.resize(Mesh.ARRAY_MAX)
		pool[Mesh.ARRAY_VERTEX] = _lamps["pool_vertices"]
		pool[Mesh.ARRAY_TEX_UV] = _lamps["pool_uvs"]
		pool[Mesh.ARRAY_INDEX] = _lamps["pool_indices"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pool)
		mesh.surface_set_material(mesh.get_surface_count() - 1, pool_material)
	if mesh.get_surface_count() > 0:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
	var poles: PackedVector3Array = _lamps["solid"]
	for start in range(0, poles.size(), PIECE):
		_solid.append([poles.slice(start, start + PIECE), LAYER_BUILDING, "building"])


## Parked cars, cafe seating and bus stops: one MultiMesh for each model in each
## 128 m square, and one body holding all their collision boxes.
func _add_street_life() -> void:
	var meshes: Dictionary = materials.get("street", {})
	if meshes.is_empty():
		return
	var body := StaticBody3D.new()
	body.collision_layer = 0 if _held else LAYER_BUILDING
	body.collision_mask = 0
	body.set_meta("surface", "building")
	body.set_meta("layer", LAYER_BUILDING)
	for block in _street_life["blocks"]:
		_add_box_shape(body, block[0], block[1])
	var groups: Dictionary = {}  # [model, is a car, square] -> Array of [Transform3D, Color]
	var cars: Array = _street_life["cars"]
	var items: Array = _street_life["items"]
	for index in cars.size() + items.size():
		var is_car := index < cars.size()
		var item: Array = cars[index] if is_car else items[index - cars.size()]
		var origin: Vector3 = item[1].origin
		var key := [item[0], is_car, floori(origin.x / 128.0), floori(origin.z / 128.0)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(item)
	for key in groups:
		var members: Array = groups[key]
		var is_car: bool = key[1]
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.mesh = meshes[key[0]]
		many.instance_count = members.size()
		for i in members.size():
			var placed: Transform3D = members[i][1]
			many.set_instance_transform(i, placed)
			many.set_instance_color(i, members[i][2])
			if is_car:
				var size: Vector3 = _car_size(many.mesh)
				var shape := _add_box_shape(body,
					placed.translated_local(Vector3(0.0, size.y * 0.5, 0.0)), size)
				_parked.append([many, i, shape, Vector2(placed.origin.x, placed.origin.z)])
			elif key[0] == "car_door":
				# An open door goes when its car does.
				_parked.append([many, i, null, Vector2(placed.origin.x, placed.origin.z)])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = many
		instance.visibility_range_end = 380.0 if is_car else 200.0
		add_child(instance)
	add_child(body)
	for label in _street_life["labels"]:
		label["labels"] = []
		_blades.append(label)
	clear_parked(car_spot)


func _car_size(mesh: Mesh) -> Vector3:
	var box := mesh.get_aabb()
	# Without the mirrors, and with the wheels included.
	return Vector3(box.size.x - 0.3, box.end.y, box.size.z)


func _add_box_shape(body: StaticBody3D, placed: Transform3D, size: Vector3) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.transform = placed
	body.add_child(shape)
	return shape


## Takes away any parked car that would overlap the player's car at "spot".
func clear_parked(spot: Vector2) -> void:
	for record in _parked:
		var where: Vector2 = record[3]
		if where.distance_to(spot) < 6.0:
			var many: MultiMesh = record[0]
			many.set_instance_transform(record[1], Transform3D(Basis.from_scale(Vector3.ZERO),
				Vector3(where.x, -100.0, where.y)))
			var shape: CollisionShape3D = record[2]
			if shape != null:
				shape.disabled = true


## One square's worth of grass tufts or leaf patches, seen only from nearby.
func _add_overgrowth(group: Array) -> void:
	var meshes: Dictionary = materials.get("overgrowth", {})
	if not meshes.has(group[0]):
		return
	var transforms: Array = group[1]
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = meshes[group[0]]
	many.instance_count = transforms.size()
	for i in transforms.size():
		many.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = many
	instance.visibility_range_end = 140.0
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


## Raised medians, crossing beacons and distance signs (see roads/road_extras.gd).
func _add_extras() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _extras["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = _extras["normals"]
	arrays[Mesh.ARRAY_COLOR] = _extras["colors"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.8
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	for label in _extras["labels"]:
		label["labels"] = []
		_blades.append(label)
	var low: PackedVector3Array = _extras["road"]  # Islands, which the wheels ride over.
	for start in range(0, low.size(), PIECE):
		_solid.append([low.slice(start, start + PIECE), LAYER_ROAD, "road"])
	var posts: PackedVector3Array = _extras["solid"]
	for start in range(0, posts.size(), PIECE):
		_solid.append([posts.slice(start, start + PIECE), LAYER_BUILDING, "building"])


## Front fences: one mesh for each group square, hidden when far away.
func _add_fences() -> void:
	var material = materials.get("fences")
	if material != null:
		for key in _fences["groups"]:
			var group: Dictionary = _fences["groups"][key]
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = group["vertices"]
			arrays[Mesh.ARRAY_NORMAL] = group["normals"]
			arrays[Mesh.ARRAY_COLOR] = group["colors"]
			arrays[Mesh.ARRAY_TEX_UV] = group["uvs"]
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, material)
			var instance := MeshInstance3D.new()
			instance.mesh = mesh
			instance.visibility_range_end = 450.0
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(instance)
		var walls: PackedVector3Array = _fences["solid"]
		for start in range(0, walls.size(), PIECE):
			_solid.append([walls.slice(start, start + PIECE), LAYER_BUILDING, "building"])


## Traffic light poles and heads. The lamps change colour in the shader.
func _add_lights() -> void:
	var models: Dictionary = materials.get("signal_models", {})
	var spots: Array = _lights.get("spots", [])
	if not models.is_empty() and not spots.is_empty():
		_add_signal_models(models, spots)
		var posts: PackedVector3Array = _lights["solid"]
		for start in range(0, posts.size(), PIECE):
			_solid.append([posts.slice(start, start + PIECE), LAYER_BUILDING, "building"])
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _lights["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = _lights["normals"]
	arrays[Mesh.ARRAY_COLOR] = _lights["colors"]
	arrays[Mesh.ARRAY_INDEX] = _lights["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var light_material = materials.get("signals")
	if light_material != null:
		mesh.surface_set_material(0, light_material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	var poles: PackedVector3Array = _lights["solid"]
	for start in range(0, poles.size(), PIECE):
		_solid.append([poles.slice(start, start + PIECE), LAYER_BUILDING, "building"])


## The Blender-made traffic lights: a pole with a head on its bracket, at each spot.
func _add_signal_models(models: Dictionary, spots: Array) -> void:
	var head_at := Vector3(0.0, 3.05, 0.23)  # Matches HEAD_AT in tools/assets/signal_parts.py.
	for spot in spots:
		var facing: Vector2 = spot["facing"]
		var turn := Basis(Vector3.UP, atan2(facing.x, facing.y))
		var pole := MeshInstance3D.new()
		pole.mesh = models["signal_pole"]
		pole.transform = Transform3D(turn, spot["pos"])
		add_child(pole)
		var head := MeshInstance3D.new()
		head.mesh = models["signal_head"]
		head.transform = Transform3D(turn, spot["pos"] + turn * head_at)
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_set_lens_materials(head, int(spot["group"]))
		add_child(head)


## Gives each lamp of a head its own glowing material (the red lamp of group 0, and so on).
func _set_lens_materials(instance: MeshInstance3D, group: int) -> void:
	var mesh: Mesh = instance.mesh
	for surface in mesh.get_surface_count():
		var original := mesh.surface_get_material(surface)
		var label := str(original.resource_name) if original != null else ""
		var key := ""
		if label.begins_with("lens_red"):
			key = "lens_red%d" % group
		elif label.begins_with("lens_amber"):
			key = "lens_amber%d" % group
		elif label.begins_with("lens_green"):
			key = "lens_green%d" % group
		elif label.begins_with("lens_lamp"):
			key = "lens_lamp"
		if key != "" and materials.has(key):
			instance.set_surface_override_material(surface, materials[key])


## Boards for named shops, cafes and fuel stations, with lettering made near the car.
func _add_shops() -> void:
	# Only lettering to add (no boards): skip the board mesh.
	var board_count: int = (_shops["vertices"] as PackedVector3Array).size()
	if board_count >= 3:
		_add_board_mesh()
	for label in _shops["labels"]:
		label["labels"] = []
		_blades.append(label)
	var poles: PackedVector3Array = _shops["solid"]
	for start in range(0, poles.size(), PIECE):
		_solid.append([poles.slice(start, start + PIECE), LAYER_BUILDING, "building"])


func _add_board_mesh() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _shops["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = _shops["normals"]
	arrays[Mesh.ARRAY_COLOR] = _shops["colors"]
	arrays[Mesh.ARRAY_INDEX] = _shops["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var board_material = materials.get("shops")
	if board_material != null:
		mesh.surface_set_material(0, board_material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	var lamp_model = materials.get("signal_models", {}).get("shop_lamp")
	if lamp_model != null:
		for lamp in _shops.get("lamp_spots", []):
			var lamp_instance := MeshInstance3D.new()
			lamp_instance.mesh = lamp_model
			lamp_instance.transform = Transform3D(Basis(Vector3.UP, float(lamp["yaw"])), lamp["pos"])
			lamp_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_set_lens_materials(lamp_instance, 0)
			add_child(lamp_instance)


## Makes or removes street name lettering to suit the car's position, measured
## from this cell's corner. A few at a time, so that it never causes a stutter.
func update_labels(local: Vector2) -> void:
	if _blades.is_empty():
		return
	var made := 0
	for blade in _blades:
		var pos: Vector3 = blade["pos"]
		var distance := Vector2(pos.x, pos.z).distance_to(local)
		var labels: Array = blade["labels"]
		var near: float = blade.get("near", LABEL_NEAR)
		if labels.is_empty():
			if distance < near and made < 4:
				blade["labels"] = _make_labels(blade)
				made += 1
		elif distance > near + 30.0:
			for label in labels:
				label.queue_free()
			blade["labels"] = []


## Lettering on both faces of a blade. Returns the two Label3D nodes.
func _make_labels(blade: Dictionary) -> Array:
	var made: Array = []
	var pos: Vector3 = blade["pos"]
	var base := Transform3D(Basis(Vector3.UP, float(blade["yaw"])), pos)
	for side in (2 if bool(blade.get("both", true)) else 1):
		var label := Label3D.new()
		label.text = str(blade["text"])
		label.font_size = 96
		label.pixel_size = float(blade.get("pixel", 0.0015))  # Street names: capitals about 10 cm tall.
		label.modulate = blade.get("color", Color(1.0, 1.0, 1.0))
		label.outline_size = 0
		label.shaded = false
		label.double_sided = false
		label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		var turn := 0.0 if side == 0 else PI
		var depth: float = float(blade.get("front", BLADE_FRONT)) if side == 0 else float(blade.get("front", BLADE_BACK))
		add_child(label)
		label.transform = base * Transform3D(Basis(Vector3.UP, turn), Vector3(0.0, 0.0, depth))
		made.append(label)
	return made


## True if this cell has its own ground surface (it needs elevation data).
func has_ground() -> bool:
	return _ground_mesh != null


## Puts an aerial photo on this cell's ground and roofs; null takes it off.
## "u" and "v" turn a position in the cell into texture coordinates.
func set_photo(texture: Texture2D, u: Vector3, v: Vector3) -> void:
	_photo = [] if texture == null else [texture, u, v]
	for instance: MeshInstance3D in [_ground_mesh, _house_mesh]:
		if instance == null:
			continue
		if texture == null:
			instance.material_override = null
			continue
		var material: ShaderMaterial = instance.mesh.surface_get_material(0).duplicate()
		material.set_shader_parameter("photo", texture)
		material.set_shader_parameter("photo_u", u)
		material.set_shader_parameter("photo_v", v)
		material.set_shader_parameter("photo_amount", 1.0)
		instance.material_override = material


func _add_landscape(arrays: Array, material: Material, faces: PackedVector3Array,
		layer: int, surface: String) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	for start in range(0, faces.size(), PIECE):
		_solid.append([faces.slice(start, start + PIECE), layer, surface])
	return instance


## Street name near a position measured from this cell's corner.
func street_near(local: Vector2) -> String:
	return _streets.name_near(local)


## Applies a move to the collision bodies immediately.
func sync_bodies() -> void:
	for child in get_children():
		if child is StaticBody3D:
			child.force_update_transform()


## The railway of this cell: one mesh with vertex colours, collision for ballast and
## platforms, and a name board for each station.
func _add_rails() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _rails["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = _rails["normals"]
	arrays[Mesh.ARRAY_COLOR] = _rails["colors"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if not materials.has("rails"):
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.roughness = 0.85
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		materials["rails"] = material
	mesh.surface_set_material(0, materials["rails"])
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = 1500.0
	add_child(instance)
	for board: Dictionary in _rails["labels"]:
		if str(board["text"]) == "":
			continue
		var text := Label3D.new()
		text.text = str(board["text"])
		text.font_size = 32
		text.pixel_size = 0.01
		text.outline_size = 4
		text.modulate = Color(1, 1, 1)
		text.position = board["position"]
		text.rotation.y = float(board["yaw"])
		text.visibility_range_end = 250.0
		add_child(text)
	# Flashing lights and barrier arms of level crossings (RailSystem switches them on).
	for data: Dictionary in _rails.get("crossings", []):
		var crossing := RailCrossing.new()
		crossing.setup(data)
		add_child(crossing)
	var faces: PackedVector3Array = _rails["solid"]
	for start in range(0, faces.size(), 6000):
		_solid.append([faces.slice(start, mini(start + 6000, faces.size())), LAYER_GROUND, "ground"])
