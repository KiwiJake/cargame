extends RefCounted
## The numbers that describe one vehicle (a small all-wheel-drive hatchback,
## not a copy of any real model). To add a vehicle, extend this script, change
## the values in _init() and assign it to a car's "spec" before adding the car.
## Units: metres, kilograms, newtons, seconds. +X right, +Y up, -Z forward.

var mass := 1400.0
var inertia := Vector3(2100.0, 2400.0, 650.0)  # pitch, yaw, roll

# Wheels and suspension. The body origin is the centre of mass.
var wheel_radius := 0.32
var half_track := 0.78
var front_axle_z := -1.30
var rear_axle_z := 1.40
var mount_height := 0.02
var suspension_rest := 0.35  # Mount to wheel centre when the wheel hangs free.
var spring := 35000.0
var damper_compress := 3600.0
var damper_extend := 4400.0
var anti_roll := 9000.0
var bump_stop := 120000.0

# Engine, brakes, tyres.
var power := 110000.0
var max_drive_force := 6500.0
var front_drive_share := 0.5
var reverse_force := 3500.0
var reverse_speed := 8.5
var brake_force := 14000.0
var front_brake_share := 0.62
var drag := 0.42
var peak_slip := 0.14  # Slip angle (radians) giving the most sideways grip.

# Steering. Less lock is available at speed so keyboard steering stays usable.
var max_steer := deg_to_rad(35.0)
var steer_grip_accel := 8.0
var steer_allowance := deg_to_rad(1.5)
var steer_in_rate := 1.8
var steer_out_rate := 3.0

# Driver's eyes. New Zealand cars are right-hand drive.
var eye_position := Vector3(0.37, 0.62, 0.15)


## Front left, front right, rear left, rear right.
func wheel_mounts() -> Array[Vector3]:
	var mounts: Array[Vector3] = [
		Vector3(-half_track, mount_height, front_axle_z),
		Vector3(half_track, mount_height, front_axle_z),
		Vector3(-half_track, mount_height, rear_axle_z),
		Vector3(half_track, mount_height, rear_axle_z),
	]
	return mounts


## Height of the body origin above the surface when resting.
func ride_height() -> float:
	var sag := mass * 9.81 / (4.0 * spring)
	return suspension_rest + wheel_radius - sag - mount_height
