extends "res://src/vehicle/vehicle_spec.gd"
## Vehicle values written by the car importer into car_data.json. Values that are
## not in the file keep the game's defaults.

const NUMBERS: Array[String] = [
	"mass", "wheel_radius", "half_track", "front_axle_z", "rear_axle_z", "mount_height",
	"suspension_rest", "spring", "damper_compress", "damper_extend", "anti_roll",
	"bump_stop", "power", "max_drive_force", "front_drive_share", "reverse_force",
	"brake_force", "front_brake_share", "drag", "steer_grip_accel", "peak_slip", "peak_slip_ratio",
	"grip_front", "grip_rear", "slide_front", "slide_rear", "wheel_inertia", "diff_power",
	"diff_preload", "handbrake_torque", "self_align", "steer_in_rate", "steer_out_rate",
]

## Steering wheel turn for each radian the road wheels turn.
var steering_wheel_ratio := 5.0


func apply(values: Dictionary) -> void:
	for key in NUMBERS:
		if values.has(key):
			set(key, float(values[key]))
	if values.has("steering_wheel_ratio"):
		steering_wheel_ratio = float(values["steering_wheel_ratio"])
	if values.has("max_steer_deg"):
		max_steer = deg_to_rad(float(values["max_steer_deg"]))
	if values.has("steer_allowance_deg"):
		steer_allowance = deg_to_rad(float(values["steer_allowance_deg"]))
	if values.has("inertia"):
		inertia = _vector(values["inertia"])
	if values.has("eye_position"):
		eye_position = _vector(values["eye_position"])


func _vector(list: Array) -> Vector3:
	return Vector3(float(list[0]), float(list[1]), float(list[2]))
