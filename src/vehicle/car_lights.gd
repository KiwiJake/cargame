extends Node3D
## Indicators, hazard lights and brake lights on the outside of the car, as small glowing
## boxes at its corners. The car points along -Z, so the front is negative Z.
##
## The positions are a first guess for the Kowhai coupe: if a light floats or sinks into the
## body, change FRONT_* and REAR_* below (metres from the middle of the car).

const FRONT_X := 0.72
const FRONT_Y := 0.12
const FRONT_Z := -2.1
const REAR_X := 0.68
const REAR_Y := 0.28
const REAR_Z := 2.1
## A full blink (on, then off) takes this many seconds: about 80 flashes a minute.
const BLINK := 0.75
## Steering this far (radians) towards the indicated side counts as turning.
const TURN_START := 0.12
const TURN_END := 0.03

var left := false
var right := false
var hazard := false
var sound  # Optional: has click(on: bool).

var _front := []  # [left box, right box]
var _rear := []
var _brake := []
var _amber: StandardMaterial3D
var _red: StandardMaterial3D
var _clock := 0.0
var _was_on := false
var _turned := false


func _ready() -> void:
	_amber = _material(Color(1.0, 0.55, 0.05))
	_red = _material(Color(0.9, 0.04, 0.03))
	for side in [-1.0, 1.0]:
		_front.append(_box(Vector3(FRONT_X * side, FRONT_Y, FRONT_Z), Vector3(0.22, 0.1, 0.06), _amber))
		_rear.append(_box(Vector3(REAR_X * side, REAR_Y, REAR_Z), Vector3(0.22, 0.1, 0.06), _amber))
		_brake.append(_box(Vector3(REAR_X * side * 0.72, REAR_Y, REAR_Z), Vector3(0.22, 0.1, 0.06), _red))
	_show()


## Q: left indicator. E: right indicator. Pressing again switches it off.
func toggle_left() -> void:
	left = not left
	right = false
	hazard = false
	_restart()


func toggle_right() -> void:
	right = not right
	left = false
	hazard = false
	_restart()


func toggle_hazard() -> void:
	hazard = not hazard
	left = false
	right = false
	_restart()


## "steer" is the car's steering angle (positive turns left); "braking" lights the brake lamps.
func update(delta: float, steer: float, braking: bool) -> void:
	# An indicator switches itself off after the turn is made, like a real one.
	if left or right:
		var towards := steer if left else -steer
		if towards > TURN_START:
			_turned = true
		elif _turned and absf(steer) < TURN_END:
			left = false
			right = false
			_turned = false
	var active := left or right or hazard
	if active:
		_clock += delta
	var on := active and fmod(_clock, BLINK) < BLINK * 0.5
	if on != _was_on:
		_was_on = on
		if sound != null:
			sound.click(on)
	_show(on, braking)


func _restart() -> void:
	_clock = 0.0
	_turned = false


func _show(on := false, braking := false) -> void:
	if _front.size() < 2:
		return
	var sides := [left or hazard, right or hazard]
	for i in 2:
		_light(_front[i], on and sides[i], _amber, 6.0)
		_light(_rear[i], on and sides[i], _amber, 6.0)
		_light(_brake[i], braking, _red, 4.0)


func _light(box: MeshInstance3D, lit: bool, base: StandardMaterial3D, energy: float) -> void:
	var material := box.material_override as StandardMaterial3D
	material.emission_energy_multiplier = energy if lit else 0.0
	material.albedo_color = base.albedo_color if lit else base.albedo_color.darkened(0.7)


func _material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour.darkened(0.7)
	material.emission_enabled = true
	material.emission = colour
	material.emission_energy_multiplier = 0.0
	return material


func _box(at: Vector3, size: Vector3, base: StandardMaterial3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Each box has its own copy, so left and right can light separately.
	instance.material_override = base.duplicate()
	add_child(instance)
	return instance
