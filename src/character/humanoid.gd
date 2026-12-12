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
## The dark jacket and the yellow of its stripes (the same yellow as the steering wheel badge).
const JACKET := Color(0.075, 0.085, 0.105)
const ACCENT := Color(0.90, 0.68, 0.10)
## True draws the person as a chunky, flat-coloured adventurer built from boxes. False (the
## default now) gives the smooth Blender person dressed as the same adventurer: blue tunic, belt
## and buckle, brown trousers, boots and leather bracers.
const BLOCKY := false
const TUNIC := Color(0.17, 0.38, 0.70)
const BLOCKY_SKIN := Color(0.86, 0.66, 0.50)
const BLOCKY_HAIR := Color(0.32, 0.18, 0.07)
const BLOCKY_TROUSERS := Color(0.36, 0.26, 0.15)
const BLOCKY_BOOTS := Color(0.16, 0.10, 0.06)
const BLOCKY_BELT := Color(0.24, 0.14, 0.07)
const GOLD := Color(0.95, 0.78, 0.20)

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
var _smooth_speed := 0.0  # Walking speed, eased, so the stride starts and stops gently.
var _stride := 0.0  # How much of a full stride the legs and arms are making, 0 to 1.
var _clock := 0.0  # Runs on always: drives the breathing and the glances while standing.
var _drive_ready := false  # False until drive() has seen the car's speed once.
var _last_speed := 0.0
var _push := 0.0  # Eased forward push on the body: braking leans it forward, pulling away back.
var _steer_eased := 0.0
var _sway := 0.0  # Eased sideways lean in corners: positive is a left turn.
var _hand_blocks: Array[Node3D] = []  # The blocky hands, hidden once the wrist is on a wheel.
var _skin: StandardMaterial3D
var _shirt: StandardMaterial3D
var _glove: StandardMaterial3D
var _accent: StandardMaterial3D
var _metal: StandardMaterial3D
var _lens: StandardMaterial3D
var _trousers: StandardMaterial3D
var _shoes: StandardMaterial3D
var _hair: StandardMaterial3D


func _init() -> void:
	_skin = _material(Color(0.78, 0.60, 0.48))
	_shirt = _material(TUNIC)
	_shirt.roughness = 0.8
	_glove = _material(Color(0.045, 0.045, 0.05))
	_glove.roughness = 0.5
	_accent = _material(ACCENT)
	_accent.roughness = 0.5
	_metal = _material(Color(0.55, 0.56, 0.60))
	_metal.metallic = 0.8
	_metal.roughness = 0.35
	_lens = _material(Color(0.02, 0.02, 0.025))
	_lens.metallic = 0.6
	_lens.roughness = 0.12
	_trousers = _material(BLOCKY_TROUSERS)
	_shoes = _material(BLOCKY_BOOTS)
	_hair = _material(BLOCKY_HAIR)
	if BLOCKY:
		_skin = _material(BLOCKY_SKIN)
		_shirt = _material(TUNIC)
		_trousers = _material(BLOCKY_TROUSERS)
		_shoes = _material(BLOCKY_BOOTS)
		_hair = _material(BLOCKY_HAIR)
		_build_blocky()
		return
	_build()
	_dress()
	_accessorize()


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


## The chunky adventurer: everything is a flat-coloured box. Same joints as _build().
func _build_blocky() -> void:
	var belt := _material(BLOCKY_BELT)
	var gold := _material(GOLD)
	var eye := _material(Color(0.05, 0.04, 0.04))
	var mouth := _material(Color(0.55, 0.25, 0.22))
	hips = Node3D.new()
	hips.position = Vector3(0.0, HIP_HEIGHT, 0.0)
	add_child(hips)
	_box(hips, Vector3(0.36, 0.20, 0.22), Vector3.ZERO, _trousers)
	torso = Node3D.new()
	hips.add_child(torso)
	_box(torso, Vector3(0.40, 0.54, 0.24), Vector3(0.0, 0.30, 0.0), _shirt)
	_box(torso, Vector3(0.42, 0.07, 0.26), Vector3(0.0, 0.07, 0.0), belt)
	_box(torso, Vector3(0.075, 0.06, 0.012), Vector3(0.0, 0.07, -0.132), gold)
	_box(torso, Vector3(0.20, 0.03, 0.25), Vector3(0.0, 0.565, 0.0), gold)  # Collar trim.
	var neck := _box(torso, Vector3(0.09, 0.10, 0.09), Vector3(0.0, 0.62, 0.0), _skin)
	_cockpit_hidden.append(neck)
	head = Node3D.new()
	head.position = Vector3(0.0, 0.72, 0.0)
	torso.add_child(head)
	_cockpit_hidden.append(head)
	_box(head, Vector3(0.20, 0.23, 0.21), Vector3.ZERO, _skin)
	_box(head, Vector3(0.215, 0.075, 0.225), Vector3(0.0, 0.12, 0.0), _hair)  # Hair on top.
	_box(head, Vector3(0.215, 0.20, 0.07), Vector3(0.0, 0.03, 0.095), _hair)  # And down the back.
	_box(head, Vector3(0.215, 0.05, 0.03), Vector3(0.0, 0.085, -0.095), _hair)  # And a fringe.
	_box(head, Vector3(0.04, 0.05, 0.04), Vector3(0.0, -0.025, -0.125), _skin)  # Nose.
	_box(head, Vector3(0.035, 0.03, 0.012), Vector3(-0.05, 0.02, -0.108), eye)
	_box(head, Vector3(0.035, 0.03, 0.012), Vector3(0.05, 0.02, -0.108), eye)
	_box(head, Vector3(0.07, 0.014, 0.012), Vector3(0.0, -0.075, -0.108), mouth)
	for side in [-1, 1]:
		var upper := Node3D.new()
		upper.position = Vector3(side * SHOULDER_WIDTH, SHOULDER_HEIGHT, 0.0)
		torso.add_child(upper)
		_box(upper, Vector3(0.12, 0.12, 0.12), Vector3.ZERO, _shirt)  # Shoulder.
		_box(upper, Vector3(0.115, UPPER_ARM, 0.115), Vector3(0.0, -UPPER_ARM * 0.5, 0.0), _shirt)
		var fore := Node3D.new()
		fore.position = Vector3(0.0, -UPPER_ARM, 0.0)
		upper.add_child(fore)
		_box(fore, Vector3(0.095, FOREARM, 0.095), Vector3(0.0, -FOREARM * 0.5, 0.0), _skin)
		_hand_blocks.append(_box(fore, Vector3(0.085, 0.10, 0.055), Vector3(0.0, -FOREARM - 0.03, 0.0), _skin))
		_upper.append(upper)
		_fore.append(fore)
		var thigh := Node3D.new()
		thigh.position = Vector3(side * HIP_WIDTH, -0.04, 0.0)
		hips.add_child(thigh)
		_box(thigh, Vector3(0.15, THIGH, 0.16), Vector3(0.0, -THIGH * 0.5, 0.0), _trousers)
		var shin := Node3D.new()
		shin.position = Vector3(0.0, -THIGH, 0.0)
		thigh.add_child(shin)
		_box(shin, Vector3(0.13, SHIN, 0.14), Vector3(0.0, -SHIN * 0.5, 0.0), _trousers)
		_box(shin, Vector3(0.14, 0.12, 0.15), Vector3(0.0, -SHIN + 0.05, 0.0), _shoes)  # Boot shaft.
		_box(shin, Vector3(0.14, 0.07, 0.27), Vector3(0.0, -SHIN - 0.015, -0.06), _shoes)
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
			var swap: Material = _costume(material)
			if swap != null:
				copy.set_surface_override_material(surface, swap)
			elif material is BaseMaterial3D:
				var one_sided: BaseMaterial3D = material.duplicate()
				one_sided.cull_mode = BaseMaterial3D.CULL_BACK
				copy.set_surface_override_material(surface, one_sided)
		joints[part].add_child(copy)
		if part == "neck":
			_cockpit_hidden.append(copy)
	model.free()


## The costume's material for one of the Blender model's materials, or null to keep it.
func _costume(material: Material) -> Material:
	if material == null:
		return null
	match material.resource_name:
		"shirt":
			return _shirt
		"trousers":
			return _trousers
		"shoes":
			return _shoes
		"hair":
			return _hair
	return null


## Things that make him look the part: a jacket collar and zip, sleeves with yellow stripes down
## to leather driving gloves, and sunglasses. Added after the body, so they show on either person.
func _accessorize() -> void:
	var belt := _material(BLOCKY_BELT)
	var gold := _material(GOLD)
	gold.metallic = 0.7
	gold.roughness = 0.35
	var collar := _cylinder(torso, 0.072, 0.096, 0.07, Vector3(0.0, 0.585, 0.0), _shirt)
	_cockpit_hidden.append(collar)
	_cockpit_hidden.append(_cylinder(torso, 0.074, 0.098, 0.016, Vector3(0.0, 0.612, 0.0), gold))
	# A leather belt round the waist with a gold buckle.
	_box(torso, Vector3(0.415, 0.065, 0.25), Vector3(0.0, 0.075, 0.0), belt)
	_box(torso, Vector3(0.07, 0.055, 0.012), Vector3(0.0, 0.075, -0.128), gold)
	for i in 2:
		# A leather bracer on each forearm, with a gold edge.
		_cylinder(_fore[i], 0.050, 0.046, 0.085, Vector3(0.0, -0.195, 0.0), belt)
		_cylinder(_fore[i], 0.0505, 0.0505, 0.012, Vector3(0.0, -0.1525, 0.0), gold)


func _cylinder(parent: Node3D, top: float, bottom: float, height: float, at: Vector3,
		material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 20
	mesh.rings = 1
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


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


## Walking or running on the spot at "speed" metres per second, 0 for standing. The stride eases
## in and out. Walking swings the arms against the legs, twists the shoulders against the hips,
## rocks the weight from foot to foot and keeps the head level; running leans forward; standing
## breathes, shifts its weight and glances about.
func pose_walk(speed: float, delta: float, airborne := false) -> void:
	_clock += delta
	var ease_in := 1.0 - exp(-delta * 9.0)
	_smooth_speed = lerpf(_smooth_speed, speed, ease_in)
	var target := clampf(speed / 1.6, 0.0, 1.0) * 0.55 + clampf((speed - 1.6) / 3.0, 0.0, 1.0) * 0.45
	if airborne:
		target = 0.35
	_stride = lerpf(_stride, target, ease_in)
	var amount := _stride
	if amount > 0.03:
		_phase += delta * (2.0 + _smooth_speed * 1.35)
	var idle := 1.0 - clampf(amount * 4.0, 0.0, 1.0)
	var run := clampf((_smooth_speed - 2.5) / 3.0, 0.0, 1.0)
	var wave_main := sin(_phase)
	for i in 2:
		var wave := sin(_phase + i * PI)
		_thigh[i].basis = Basis(Vector3.RIGHT, wave * amount * 0.8)
		var bend := maxf(0.0, cos(_phase + i * PI + 0.6)) * amount * 1.1
		_shin[i].basis = Basis(Vector3.RIGHT, -bend)
		var swing := -wave * amount * (0.7 + run * 0.3)
		# The elbow bends more as the arm comes forward, and a lot more when running.
		_fore[i].basis = Basis(Vector3.RIGHT, 0.2 + amount * 0.45 + run * 0.6
			+ maxf(0.0, swing) * 0.55)
		# The arms hang a little out from the body.
		_upper[i].basis = Basis(Vector3.BACK, (-0.05 if i == 0 else 0.05) * (1.0 + amount)) \
			* Basis(Vector3.RIGHT, swing)
	var forward_lean := amount * 0.06 + run * 0.14
	var breathe := sin(_clock * 1.7) * 0.012 * idle
	var twist := wave_main * amount * 0.2
	torso.basis = Basis(Vector3.RIGHT, -forward_lean + breathe) * Basis(Vector3.UP, twist) \
		* Basis(Vector3.BACK, wave_main * amount * 0.03 + sin(_clock * 0.45) * 0.012 * idle)
	# The hips turn the other way to the shoulders, and the weight rocks onto the stepping foot.
	hips.basis = Basis(Vector3.UP, -wave_main * amount * 0.1)
	hips.position.x = wave_main * amount * 0.02 + sin(_clock * 0.45) * 0.012 * idle
	hips.position.y = HIP_HEIGHT - absf(wave_main) * 0.035 * amount
	# The head stays much more level than the body, and looks about a little when still.
	head.basis = Basis(Vector3.UP, -twist * 0.8 + sin(_clock * 0.37) * 0.10 * idle) \
		* Basis(Vector3.RIGHT, forward_lean * 0.6 + absf(wave_main) * 0.02 * amount)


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
	var target: Vector3 = torso.basis.inverse() * (hips.basis.inverse() * (to_local(world_point) - hips.position))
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


## The driver moves with the car: leans into corners, rocks forward when braking and back when
## pulling away, turns the shoulders a little with the wheel and looks into the bend. "steer" is
## the front wheels' angle (positive left, as in car.gd) and "speed" is the car's speed along its
## nose. Call it every frame, just before hold_wheel.
func drive(steer: float, speed: float, delta: float) -> void:
	if delta <= 0.0:
		return
	var push_now := 0.0
	if _drive_ready:
		push_now = clampf((speed - _last_speed) / delta / 6.0, -1.0, 1.0)
	_drive_ready = true
	_last_speed = speed
	_push = lerpf(_push, push_now, 1.0 - exp(-delta * 3.0))
	_steer_eased = lerpf(_steer_eased, steer, 1.0 - exp(-delta * 5.0))
	var corner := clampf(_steer_eased * speed / 6.0, -1.0, 1.0)
	_sway = lerpf(_sway, corner, 1.0 - exp(-delta * 3.0))
	var look := clampf(_steer_eased * 3.0, -1.0, 1.0)
	_clock += delta
	var breathe := sin(_clock * 1.7) * 0.008
	# Leaning towards the outside of the bend, like a real passenger being pushed sideways.
	torso.basis = Basis(Vector3.RIGHT, SEAT_LEAN + _push * 0.07 + breathe) \
		* Basis(Vector3.UP, _steer_eased * 0.18) * Basis(Vector3.BACK, -_sway * 0.08)
	head.basis = Basis(Vector3.UP, look * 0.45) * Basis(Vector3.BACK, _sway * 0.07) \
		* Basis(Vector3.RIGHT, -_push * 0.05 - SEAT_LEAN * 0.6)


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
		var cut_skin: Material = _cut_off_hand(_fore[i])
		var skin: Material = _skin if BLOCKY else cut_skin  # Bare hands in the skin of the arm.
		if BLOCKY and i < _hand_blocks.size():
			_hand_blocks[i].visible = false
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
	var sides := 4 if BLOCKY else 10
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
		for i in sides:
			var angle := TAU * i / sides
			var offset: Vector3 = across * cos(angle) * halves[k].x + over * sin(angle) * halves[k].y
			var normal: Vector3 = (across * cos(angle) / halves[k].x
				+ over * sin(angle) / halves[k].y).normalized()
			ring.append([points[k] + offset, normal])
		rings.append(ring)
	var first_tip := [points[0] + lead * halves[0].y * 0.6, lead]
	var end: int = points.size() - 1
	var last_tip := [points[end] + tail * halves[end].y * 0.6, tail]

	for i in sides:
		var j := (i + 1) % sides
		for k in end:
			_add_face(tool, rings[k][i], rings[k + 1][i], rings[k + 1][j])
			_add_face(tool, rings[k][i], rings[k + 1][j], rings[k][j])
		_add_face(tool, first_tip, rings[0][i], rings[0][j])
		_add_face(tool, last_tip, rings[end][j], rings[end][i])


## One triangle of [position, normal] corners, turned so that its outside is drawn.
func _add_face(tool: SurfaceTool, a: Array, b: Array, c: Array) -> void:
	var outward: Vector3 = a[1] + b[1] + c[1]
	if BLOCKY:
		# Flat-shaded: every corner takes the triangle's own direction.
		var flat: Vector3 = (b[0] - a[0]).cross(c[0] - a[0]).normalized()
		if flat.dot(outward) < 0.0:
			flat = -flat
		a = [a[0], flat]
		b = [b[0], flat]
		c = [c[0], flat]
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
