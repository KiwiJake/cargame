extends RefCounted
## Drive/reverse selection. W drives forward and S brakes. Holding S once
## stopped selects reverse, where S drives backward and W brakes.

const SHIFT_SPEED := 0.5
const SHIFT_DELAY := 0.25
const HOLD_SPEED := 0.4

var reverse := false
var _held := 0.0


## Returns { "throttle": 0..1, "brake": 0..1 }. "speed" is forward speed in m/s.
## "forward_amount" and "back_amount" are how far each pedal is pressed (0 to 1) when something
## other than a key is used, such as controller triggers. Below zero means "use the key".
func update(forward_key: bool, back_key: bool, speed: float, delta: float,
		forward_amount := -1.0, back_amount := -1.0) -> Dictionary:
	var forward_pedal := forward_amount if forward_amount >= 0.0 else (1.0 if forward_key else 0.0)
	var back_pedal := back_amount if back_amount >= 0.0 else (1.0 if back_key else 0.0)
	var change_key: bool = forward_key if reverse else back_key
	var other_key: bool = back_key if reverse else forward_key
	if change_key and not other_key and absf(speed) < SHIFT_SPEED:
		_held += delta
		if _held >= SHIFT_DELAY:
			reverse = not reverse
			_held = 0.0
	else:
		_held = 0.0
	var go: bool = back_key if reverse else forward_key
	var stop: bool = forward_key if reverse else back_key
	var brake: float = (forward_pedal if reverse else back_pedal) if stop else 0.0
	var throttle: float = (back_pedal if reverse else forward_pedal) if go and not stop else 0.0
	# A light brake holds a stopped car when no pedal is pressed.
	if throttle == 0.0 and brake == 0.0 and absf(speed) < HOLD_SPEED:
		brake = 0.15
	return {"throttle": throttle, "brake": brake}
