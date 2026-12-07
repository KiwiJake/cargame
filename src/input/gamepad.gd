extends RefCounted
## The game controller (a PS4 pad or any other standard gamepad). Everything here reads the
## first connected pad and returns zero or false when there is none, so the keyboard and mouse
## carry on exactly as before.
##
## PS4 button names in Godot: Cross = A, Circle = B, Square = X, Triangle = Y, L1 / R1 =
## shoulders, L3 / R3 = pressing the sticks, Options = Start.

const DEADZONE := 0.18
const TRIGGER_DEADZONE := 0.05


static func device() -> int:
	var pads := Input.get_connected_joypads()
	return int(pads[0]) if not pads.is_empty() else -1


static func connected() -> bool:
	return device() >= 0


static func is_down(button: int) -> bool:
	var id := device()
	return id >= 0 and Input.is_joy_button_pressed(id, button)


static func axis(which: int) -> float:
	var id := device()
	return Input.get_joy_axis(id, which) if id >= 0 else 0.0


## A stick as a vector (x right, y down, like the screen), with the dead centre removed and the
## rest stretched so a small push still gives a small result.
static func stick(x_axis: int, y_axis: int) -> Vector2:
	var raw := Vector2(axis(x_axis), axis(y_axis))
	var length := raw.length()
	if length < DEADZONE:
		return Vector2.ZERO
	return raw.normalized() * minf((length - DEADZONE) / (1.0 - DEADZONE), 1.0)


static func left_stick() -> Vector2:
	return stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)


static func right_stick() -> Vector2:
	return stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)


## 0 (released) to 1 (fully pressed).
static func trigger(which: int) -> float:
	var value := clampf(axis(which), 0.0, 1.0)
	return 0.0 if value < TRIGGER_DEADZONE else value


static func accelerate() -> float:
	return trigger(JOY_AXIS_TRIGGER_RIGHT)


static func brake() -> float:
	return trigger(JOY_AXIS_TRIGGER_LEFT)


## Steering, -1 (left) to +1 (right). A gentle curve keeps small movements small.
static func steer() -> float:
	var x := left_stick().x
	return x * (0.4 + 0.6 * absf(x))


static func handbrake() -> bool:
	return is_down(JOY_BUTTON_X)


static func horn() -> bool:
	return is_down(JOY_BUTTON_B)
