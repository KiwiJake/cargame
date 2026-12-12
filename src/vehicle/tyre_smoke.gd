extends Node3D
## Smoke (on tarmac) or dust (on anything else) from a tyre that is sliding: wheelspin,
## a locked wheel under braking, a drift or the handbrake. One small emitter per wheel, placed
## where the tyre meets the road. The puffs stay in the air where they were made.
##
## Car.gd calls update() each physics step with its wheel list. "usage" in a wheel is how hard
## the tyre is worked: 1 is the limit of grip and more than that is sliding.

const SmokePuff = preload("res://src/effects/smoke_puff.gd")

## Slip at which smoke starts, and at which it is at its thickest.
const START := 1.4
const FULL := 2.4
## Slowest the car goes while still smoking (m/s): a standing burnout still counts.
const MIN_SPEED := 1.0

const SMOKE := Color(0.92, 0.92, 0.94)
const DUST := Color(0.62, 0.52, 0.38)

var _puffs: Array[CPUParticles3D] = []


func _ready() -> void:
	# The emitters are placed in the world, so this node must not follow the car.
	top_level = true
	for i in 4:
		var puff := _make_puff()
		add_child(puff)
		_puffs.append(puff)


func update(wheels: Array[Dictionary], speed: float) -> void:
	var car := get_parent() as Node3D
	var side_axis := car.global_basis.x if car != null else Vector3.RIGHT
	var back_axis := car.global_basis.z if car != null else Vector3.BACK
	for i in mini(wheels.size(), _puffs.size()):
		var wheel: Dictionary = wheels[i]
		var puff := _puffs[i]
		var slide := 0.0
		if bool(wheel["grounded"]):
			slide = smoothstep(START, FULL, float(wheel["usage"]))
		if slide > 0.02 and (absf(speed) > MIN_SPEED or float(wheel["omega"]) != 0.0):
			# Smoke leaves to the side and behind the tyre, away from the car, never up through it.
			var outward := side_axis * (1.0 if (wheel["mount"] as Vector3).x >= 0.0 else -1.0)
			puff.global_position = (wheel["contact"] as Vector3) + outward * 0.5 + Vector3.UP * 0.1
			puff.direction = (outward * 1.0 + back_axis * 0.5 + Vector3.UP * 0.2).normalized()
			puff.color = SMOKE if str(wheel["surface"]) == "road" else DUST
			puff.initial_velocity_min = 1.0
			puff.initial_velocity_max = 2.0 + 2.0 * slide
			puff.scale_amount_max = 1.0 + 0.5 * slide
			puff.emitting = true
		else:
			puff.emitting = false


func _make_puff() -> CPUParticles3D:
	var puff := CPUParticles3D.new()
	# Thick rolling smoke: lots of big overlapping puffs, thrown out and left behind.
	SmokePuff.setup(puff, 56, 3.0, 0.7, 4.2, 0.5, 1.6, 0.6, SMOKE)
	puff.emitting = false
	puff.spread = 28.0
	puff.gravity = Vector3(0.2, 0.15, 0.0)
	puff.damping_min = 1.2
	puff.damping_max = 2.2
	return puff
