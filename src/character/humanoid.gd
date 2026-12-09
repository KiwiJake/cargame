extends Node3D
## A simple mannequin-style person made of capsules, boxes and spheres (no model files).
## Origin at the feet, facing -Z, the same way round as the car. Left is -X, right is +X.
##
## It can walk (pose_walk) or sit at the wheel (sit). Seated, the hands and feet are placed
## with a two-bone solver, so they reach the steering wheel and pedals wherever the car's
## seat is.

## Smooth body parts made in Blender (run_blender_assets.bat person). Without this file the
## person is drawn from the plain shapes below.
const PERSON_MODEL := "res://assets/person/person.glb"

const HIP_HEIGHT := 0.92
const THIGH := 0.44
const SHIN := 0.44
const UPPER_ARM := 0.28
const FOREARM := 0.27
const SHOULDER_HEIGHT := 0.50  # Above the hips, in the torso's frame.
const SHOULDER_WIDTH := 0.21
const HIP_WIDTH := 0.10
## How far the body leans (radians) towards a door handle it is reaching for.
const REACH_LEAN := 0.35
const SEAT_LEAN := 0.2  # Radians the back leans, when sitting.
## Height of the eyes above the hips when sitting upright.
const SEATED_EYE_ABOVE_HIPS := 0.69
## The steering wheel the driver holds: radius to the middle of the rim, and half the rim's
## thickness. The hands are shaped round these.
const RIM_RADIUS := 0.162
const RIM_TUBE := 0.018
## The wrist of a gripping hand, from the point it holds: outwards, towards the thumb, and
## towards the driver.
const WRIST := Vector3(0.036, -0.030, 0.060)

var hips: Node3D
var torso: Node3D
var head: Node3D
var _upper: Array[Node3D] = []  # Upper arms, left then right.
var _fore: Array[Node3D] = []
var _thigh: Array[Node3D] = []
var _shin: Array[Node3D] = []
var _phase := 0.0
var _reach_arm := 1
var _reach_amount := 0.0
var _seat_root := Vector3.ZERO
var _grip_hands: Array[MeshInstance3D] = []  # Curled hands, made when first holding a wheel.
var _cockpit_hidden: Array[Node3D] = []  # Hidden when seen from the driver's own eyes.
var _skin: StandardMaterial3D
var _shirt: StandardMaterial3D
var _trousers: StandardMaterial3D
var _shoes: StandardMaterial3D
var _hair: StandardMaterial3D


func _init() -> void:
	_skin = _material(Color(0.78, 0.60, 0.48))
	_shirt = _material(Color(0.16, 0.30, 0.46))
	_trousers = _material(Color(0.14, 0.14, 0.18))
	_shoes = _material(Color(0.07, 0.07, 0.08))
	_hair = _material(Color(0.10, 0.07, 0.05))
	_build()
	_dress()


static func _material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.85
	return material


func _build() -> void:
	hips = Node3D.new()
	hips.position = Vector3(0.0, HIP_HEIGHT, 0.0)
	add_child(hips)
	_box(hips, Vector3(0.34, 0.2, 0.2), Vector3.ZERO, _trousers)
	torso = Node3D.new()
	hips.add_child(torso)
	_box(torso, Vector3(0.40, 0.52, 0.22), Vector3(0.0, 0.30, 0.0), _shirt)
	var neck := MeshInstance3D.new()
	var neck_mesh := CylinderMesh.new()
	neck_mesh.top_radius = 0.05
	neck_mesh.bottom_radius = 0.055
	neck_mesh.height = 0.12
	neck.mesh = neck_mesh
	neck.material_override = _skin
	neck.position = Vector3(0.0, 0.60, 0.0)
	torso.add_child(neck)
	_cockpit_hidden.append(neck)
	head = Node3D.new()
	head.position = Vector3(0.0, 0.72, 0.0)
	torso.add_child(head)
	_cockpit_hidden.append(head)
	_sphere(head, 0.115, Vector3.ZERO, _skin, Vector3.ONE)
	_sphere(head, 0.12, Vector3(0.0, 0.035, 0.02), _hair, Vector3(1.0, 0.7, 1.05))
	_box(head, Vector3(0.03, 0.045, 0.04), Vector3(0.0, -0.015, -0.12), _skin)
	for side in [-1, 1]:
		var upper := Node3D.new()
		upper.position = Vector3(side * SHOULDER_WIDTH, SHOULDER_HEIGHT, 0.0)
		torso.add_child(upper)
		_sphere(upper, 0.062, Vector3.ZERO, _shirt, Vector3.ONE)
		_limb(upper, 0.05, UPPER_ARM, _shirt)
		var fore := Node3D.new()
		fore.position = Vector3(0.0, -UPPER_ARM, 0.0)
		upper.add_child(fore)
		_limb(fore, 0.042, FOREARM, _skin)
		_sphere(fore, 0.05, Vector3(0.0, -FOREARM, 0.0), _skin, Vector3.ONE)
		_upper.append(upper)
		_fore.append(fore)
		var thigh := Node3D.new()
		thigh.position = Vector3(side * HIP_WIDTH, -0.04, 0.0)
		hips.add_child(thigh)
		_limb(thigh, 0.075, THIGH, _trousers)
		var shin := Node3D.new()
		shin.position = Vector3(0.0, -THIGH, 0.0)
		thigh.add_child(shin)
		_limb(shin, 0.06, SHIN, _trousers)
		_box(shin, Vector3(0.11, 0.07, 0.27), Vector3(0.0, -SHIN - 0.015, -0.07), _shoes)
		_thigh.append(thigh)
		_shin.append(shin)


## Swaps the plain shapes for the Blender body parts, when that file exists and has every part.
## Each part is built round its own joint, so it simply hangs on the matching joint.
func _dress() -> void:
	if not ResourceLoader.exists(PERSON_MODEL):
		return
	var scene = load(PERSON_MODEL)
	if not scene is PackedScene:
		return
	var model: Node = scene.instantiate()
	var joints := {
		"pelvis": hips, "chest": torso, "neck": torso, "head": head,
		"upper_arm_L": _upper[0], "upper_arm_R": _upper[1],
		"forearm_L": _fore[0], "forearm_R": _fore[1],
		"thigh_L": _thigh[0], "thigh_R": _thigh[1],
		"shin_L": _shin[0], "shin_R": _shin[1]}
	var meshes := {}
	for part in joints:
		var found := model.find_child("P_" + part, true, false)
		if not found is MeshInstance3D:
			model.free()
			return  # A part is missing: keep the plain person rather than half of each.
		meshes[part] = found
	for plain in find_children("*", "MeshInstance3D", true, false):
		plain.visible = false
	for part in joints:
		var copy := MeshInstance3D.new()
		copy.mesh = meshes[part].mesh
		# Blender writes its materials as two-sided; draw only the outside, so that a camera
		# inside the head sees through it instead of the inside of the skin.
		for surface in copy.mesh.get_surface_count():
			var material := copy.mesh.surface_get_material(surface)
			if material is BaseMaterial3D:
				var one_sided: BaseMaterial3D = material.duplicate()
				one_sided.cull_mode = BaseMaterial3D.CULL_BACK
				copy.set_surface_override_material(surface, one_sided)
		joints[part].add_child(copy)
		if part == "neck":
			_cockpit_hidden.append(copy)
	model.free()


## A capsule hanging from the node's origin, "length" long.
func _limb(parent: Node3D, radius: float, length: float, material: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = length + radius
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = Vector3(0.0, -length * 0.5, 0.0)
	parent.add_child(instance)


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


func _sphere(parent: Node3D, radius: float, at: Vector3, material: Material,
		stretch: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.scale = stretch
	parent.add_child(instance)


## Walking or running on the spot at "speed" metres per second, 0 for standing.
func pose_walk(speed: float, delta: float, airborne := false) -> void:
	var amount := clampf(speed / 1.6, 0.0, 1.0) * 0.55 + clampf((speed - 1.6) / 3.0, 0.0, 1.0) * 0.45
	if speed > 0.1:
		_phase += delta * (2.0 + speed * 1.35)
	if airborne:
		amount = 0.35
	for i in 2:
		var wave := sin(_phase + i * PI)
		_thigh[i].basis = Basis(Vector3.RIGHT, wave * amount * 0.8)
		var bend := maxf(0.0, cos(_phase + i * PI + 0.6)) * amount * 1.1
		_shin[i].basis = Basis(Vector3.RIGHT, -bend)
		_upper[i].basis = Basis(Vector3.RIGHT, -wave * amount * 0.7)
		_fore[i].basis = Basis(Vector3.RIGHT, 0.25 + amount * 0.6)
	torso.basis = Basis(Vector3.RIGHT, -amount * 0.12)
	hips.position.y = HIP_HEIGHT - absf(sin(_phase)) * 0.03 * amount


## Reaches one arm out for a point in the world (a door handle), leaning towards it. "amount" is
## how far the reach has got: 0 leaves the walking pose alone, 1 puts the hand on the point. Call
## it after pose_walk. The arm that reaches is the one nearer the point when the reach begins.
func reach_for(world_point: Vector3, amount: float) -> void:
	if amount <= 0.001:
		_reach_amount = 0.0
		return
	if _reach_amount <= 0.001:
		_reach_arm = 1 if to_local(world_point).x >= 0.0 else 0
	_reach_amount = amount
	var arm := _reach_arm
	var side := -1.0 if arm == 0 else 1.0
	torso.basis = Basis(Vector3.RIGHT, -REACH_LEAN * amount) * torso.basis
	var walk_upper := Quaternion(_upper[arm].basis.orthonormalized())
	var walk_fore := Quaternion(_fore[arm].basis.orthonormalized())
	var target: Vector3 = torso.basis.inverse() * (to_local(world_point) - hips.position)
	var shoulder := Vector3(side * SHOULDER_WIDTH, SHOULDER_HEIGHT, 0.0)
	_solve(_upper[arm], _fore[arm], shoulder, target, UPPER_ARM, FOREARM,
		Vector3(side * 0.6, -1.0, 0.2))
	var reached_upper := Quaternion(_upper[arm].basis.orthonormalized())
	var reached_fore := Quaternion(_fore[arm].basis.orthonormalized())
	_upper[arm].basis = Basis(walk_upper.slerp(reached_upper, amount))
	_fore[arm].basis = Basis(walk_fore.slerp(reached_fore, amount))


## Sits upright-ish with hands and feet on the given points. "root" is where this node sits
## in the car; the targets are in the car's space too.
func sit(root: Vector3, hands: Array[Vector3], feet: Array[Vector3]) -> void:
	position = root
	_seat_root = root
	hips.position.y = HIP_HEIGHT
	torso.basis = Basis(Vector3.RIGHT, SEAT_LEAN)
	hold(hands)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var foot: Vector3 = feet[i] - root - hips.position
		_solve(_thigh[i], _shin[i], _thigh[i].position, foot, THIGH, SHIN,
			Vector3(side * 0.15, 0.6, -1.0))


## Puts the hands on the given points (in the car's space). Called again as the wheel turns.
func hold(hands: Array[Vector3]) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var hand: Vector3 = hands[i] - _seat_root - hips.position
		var shoulder := Vector3(side * SHOULDER_WIDTH, SHOULDER_HEIGHT, 0.0)
		_solve(_upper[i], _fore[i], shoulder, torso.basis.inverse() * hand,
			UPPER_ARM, FOREARM, Vector3(side * 0.6, -1.0, 0.2))


## Wraps both hands round the rim. Each grip is in the car's space, with its origin in the
## middle of the rim where that hand holds it, x pointing out from the wheel's centre and z
## along the wheel's axis towards the driver. Left hand first.
func hold_wheel(grips: Array[Transform3D]) -> void:
	if _grip_hands.is_empty():
		_make_grip_hands()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var grip: Transform3D = grips[i]
		_grip_hands[i].transform = Transform3D(grip.basis, grip.origin - _seat_root)
		var wrist: Vector3 = grip * _on_rim(WRIST.x, WRIST.y, WRIST.z, side)
		var target: Vector3 = torso.basis.inverse() * (wrist - _seat_root - hips.position)
		var shoulder := Vector3(side * SHOULDER_WIDTH, SHOULDER_HEIGHT, 0.0)
		# A wrist out of reach brings the shoulder forward, so the arm never parts from the hand.
		var short := (target - shoulder).length() - (UPPER_ARM + FOREARM) * 0.995
		if short > 0.0:
			shoulder += (target - shoulder).normalized() * short
		_upper[i].position = shoulder
		_solve(_upper[i], _fore[i], shoulder, target, UPPER_ARM, FOREARM,
			Vector3(side * 0.6, -1.0, 0.2))


## A point beside the rim, in a grip's own space: "out" from the middle of the rim, "up"
## along it towards the thumb, "near" towards the driver. Follows the curve of the wheel.
func _on_rim(out: float, up: float, near: float, side: float) -> Vector3:
	var angle := up / RIM_RADIUS
	var radius := RIM_RADIUS + out
	return Vector3(radius * cos(angle) - RIM_RADIUS, side * radius * sin(angle), near)


## Swaps the open hands for two hands curled round the rim.
func _make_grip_hands() -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var skin: Material = _cut_off_hand(_fore[i])
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var wide := Vector3(0.0, 1.0, 0.0)
		# Palm: from the wrist to the knuckles, on the outside of the rim.
		_add_digit(tool, [_on_rim(WRIST.x, WRIST.y, WRIST.z, side), _on_rim(0.038, -0.016, 0.045, side),
			_on_rim(0.035, -0.004, 0.027, side), _on_rim(0.027, 0.000, 0.010, side)],
			[Vector2(0.027, 0.023), Vector2(0.033, 0.017), Vector2(0.037, 0.013),
			Vector2(0.035, 0.010)], wide)
		# Four fingers: over the outside, round behind the rim and back on the inside.
		var ends := [-185.0, -200.0, -192.0, -170.0]  # Pinky ... index order is bottom up.
		var thick := [0.0072, 0.0085, 0.0090, 0.0088]
		for finger in 4:
			var up := -0.027 + finger * 0.018
			var path := []
			var sizes := []
			for step in 10:
				var share := step / 9.0
				var angle := deg_to_rad(lerpf(30.0, ends[3 - finger], share))
				var reach: float = RIM_TUBE + thick[finger] - 0.001
				path.append(_on_rim(reach * cos(angle), up, reach * sin(angle), side))
				var size: float = thick[finger] * lerpf(1.08, 0.82, share)
				sizes.append(Vector2(size, size))
			_add_digit(tool, path, sizes, wide)
		# Thumb: up the face of the rim that the driver sees.
		_add_digit(tool, [_on_rim(0.026, -0.034, 0.034, side), _on_rim(0.008, -0.012, 0.032, side),
			_on_rim(-0.006, 0.012, 0.029, side), _on_rim(-0.010, 0.036, 0.024, side)],
			[Vector2(0.016, 0.014), Vector2(0.012, 0.012), Vector2(0.010, 0.010),
			Vector2(0.008, 0.008)], Vector3(1.0, 0.0, 0.0))
		var hand := MeshInstance3D.new()
		hand.mesh = tool.commit()
		hand.material_override = skin
		add_child(hand)
		_grip_hands.append(hand)


## Takes the open hand off one forearm and returns the skin it was drawn with.
func _cut_off_hand(fore: Node3D) -> Material:
	var skin: Material = _skin
	for child in fore.get_children():
		var part := child as MeshInstance3D
		if part == null or not part.visible or not part.mesh is ArrayMesh:
			continue  # The plain person has no separate fingers to remove.
		var trimmed := ArrayMesh.new()
		for surface in part.mesh.get_surface_count():
			var material := part.get_active_material(surface)
			var arrays: Array = part.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var kept := PackedInt32Array()
			for t in range(0, indices.size(), 3):
				var lowest := minf(points[indices[t]].y,
					minf(points[indices[t + 1]].y, points[indices[t + 2]].y))
				if lowest > -FOREARM + 0.0045:  # The wrist is 0.265 below the elbow.
					kept.append_array([indices[t], indices[t + 1], indices[t + 2]])
			if kept.is_empty():
				continue
			arrays[Mesh.ARRAY_INDEX] = kept
			trimmed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			trimmed.surface_set_material(trimmed.get_surface_count() - 1, material)
			skin = material
		for surface in part.get_surface_override_material_count():
			part.set_surface_override_material(surface, null)
		part.mesh = trimmed
	return skin


## A rounded tube along "path", for a palm, finger or thumb. "sizes" are its half width (along
## "wide") and half thickness at each point.
func _add_digit(tool: SurfaceTool, path: Array, sizes: Array, wide: Vector3) -> void:
	const SIDES := 10
	# A smaller ring and a point beyond each end round it off.
	var points := path.duplicate()
	var halves := sizes.duplicate()
	var last := points.size() - 1
	var lead: Vector3 = (points[0] - points[1]).normalized()
	var tail: Vector3 = (points[last] - points[last - 1]).normalized()
	points.push_front(points[0] + lead * halves[0].y * 0.7)
	halves.push_front(halves[0] * 0.55)
	points.append(path[last] + tail * sizes[last].y * 0.7)
	halves.append(sizes[last] * 0.55)

	var rings := []
	for k in points.size():
		var axis: Vector3 = (points[mini(k + 1, points.size() - 1)] - points[maxi(k - 1, 0)]).normalized()
		var across := (wide - axis * wide.dot(axis)).normalized()
		var over := axis.cross(across)
		var ring := []
		for i in SIDES:
			var angle := TAU * i / SIDES
			var offset: Vector3 = across * cos(angle) * halves[k].x + over * sin(angle) * halves[k].y
			var normal: Vector3 = (across * cos(angle) / halves[k].x
				+ over * sin(angle) / halves[k].y).normalized()
			ring.append([points[k] + offset, normal])
		rings.append(ring)
	var first_tip := [points[0] + lead * halves[0].y * 0.6, lead]
	var end: int = points.size() - 1
	var last_tip := [points[end] + tail * halves[end].y * 0.6, tail]

	for i in SIDES:
		var j := (i + 1) % SIDES
		for k in end:
			_add_face(tool, rings[k][i], rings[k + 1][i], rings[k + 1][j])
			_add_face(tool, rings[k][i], rings[k + 1][j], rings[k][j])
		_add_face(tool, first_tip, rings[0][i], rings[0][j])
		_add_face(tool, last_tip, rings[end][j], rings[end][i])


## One triangle of [position, normal] corners, turned so that its outside is drawn.
func _add_face(tool: SurfaceTool, a: Array, b: Array, c: Array) -> void:
	var outward: Vector3 = a[1] + b[1] + c[1]
	# Godot draws the side from which the corners run clockwise.
	if (b[0] - a[0]).cross(c[0] - a[0]).dot(outward) > 0.0:
		var swap := b
		b = c
		c = swap
	for corner in [a, b, c]:
		tool.set_normal(corner[1])
		tool.add_vertex(corner[0])


## From the driver's own eyes the head and neck are not drawn (the camera is inside the head).
## The rest of him is, so looking down or round you see his chest, arms and legs.
func set_cockpit_view(inside: bool) -> void:
	for part in _cockpit_hidden:
		part.visible = not inside


## Two-bone solver: bends "upper" and "fore" so the end of the second bone reaches "target"
## (in the parent's frame), with the joint bending towards "pole".
func _solve(upper: Node3D, fore: Node3D, origin: Vector3, target: Vector3, length_1: float,
		length_2: float, pole: Vector3) -> void:
	var to_target := target - origin
	var reach := clampf(to_target.length(), 0.05, (length_1 + length_2) * 0.999)
	var direction := to_target.normalized()
	var cos_a := clampf((length_1 * length_1 + reach * reach - length_2 * length_2)
		/ (2.0 * length_1 * reach), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var bend := pole - direction * pole.dot(direction)
	if bend.length() < 0.001:
		bend = Vector3.UP - direction * Vector3.UP.dot(direction)
	bend = bend.normalized()
	var joint := origin + (direction * cos_a + bend * sin_a) * length_1
	var end := origin + direction * reach
	upper.basis = _aim(joint - origin)
	fore.basis = _aim(upper.basis.inverse() * (end - joint))


## A basis whose local -Y axis (the way limbs hang) points along "direction".
static func _aim(direction: Vector3) -> Basis:
	var y := -direction.normalized()
	var x := Vector3.RIGHT - y * Vector3.RIGHT.dot(y)
	if x.length() < 0.01:
		x = Vector3.FORWARD - y * Vector3.FORWARD.dot(y)
	x = x.normalized()
	return Basis(x, y, x.cross(y))
