extends RefCounted
## Converts geographic coordinates to Godot world space around a local origin.
## Godot axes: +X = east, +Y = up, -Z = north. One unit = one metre (NZTM grid).

const Projection2193 = preload("res://src/geo/nztm_projection.gd")

var projection = Projection2193.new()
var origin_easting: float
var origin_northing: float


func _init(origin_lat: float, origin_lon: float) -> void:
	var en: PackedFloat64Array = projection.forward(origin_lat, origin_lon)
	origin_easting = en[0]
	origin_northing = en[1]


func to_world(lat: float, lon: float, height: float = 0.0) -> Vector3:
	var en: PackedFloat64Array = projection.forward(lat, lon)
	return Vector3(en[0] - origin_easting, height, -(en[1] - origin_northing))


## Returns [latitude, longitude] for a world position.
func to_geo(world: Vector3) -> PackedFloat64Array:
	return projection.inverse(origin_easting + world.x, origin_northing - world.z)


## Grid coordinates: absolute metres, used to name map cells. X is the NZTM
## easting; Y is minus the northing, so it grows southwards like world Z.
func to_grid(lat: float, lon: float) -> PackedFloat64Array:
	var en: PackedFloat64Array = projection.forward(lat, lon)
	return PackedFloat64Array([en[0], -en[1]])


## Returns [latitude, longitude] for grid coordinates.
func from_grid(grid_x: float, grid_y: float) -> PackedFloat64Array:
	return projection.inverse(grid_x, -grid_y)


## Grid coordinates of the world origin.
func origin_grid() -> PackedFloat64Array:
	return PackedFloat64Array([origin_easting, -origin_northing])
