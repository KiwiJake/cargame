extends RefCounted
## Reads heights from the saved tiles. Use one sampler per thread.

const Tiles = preload("res://src/terrain/elevation_tiles.gd")

var tiles
var _local: Dictionary = {}  # Vector3i -> heights, to avoid locking per point.


func _init(elevation_tiles) -> void:
	tiles = elevation_tiles


## Metres above sea level (negative under the sea), or NAN if there is no data.
## "zooms" are tried in order.
func height(lat: float, lon: float, zooms: Array = Tiles.ZOOMS) -> float:
	for zoom in zooms:
		# Pixel coordinates over the whole world; pixel centres are at .5.
		var x: float = Tiles.tile_x(lon, zoom) * Tiles.TILE - 0.5
		var y: float = Tiles.tile_y(lat, zoom) * Tiles.TILE - 0.5
		var left := floori(x)
		var top := floori(y)
		var home := Vector3i(floori((x + 0.5) / Tiles.TILE), floori((y + 0.5) / Tiles.TILE), zoom)
		var data := _tile(home)
		if data.is_empty():
			continue
		var fx := x - left
		var fy := y - top
		var a := _pixel(left, top, home, data)
		var b := _pixel(left + 1, top, home, data)
		var c := _pixel(left, top + 1, home, data)
		var d := _pixel(left + 1, top + 1, home, data)
		return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)
	return NAN


func _tile(tile: Vector3i) -> PackedFloat32Array:
	if not _local.has(tile):
		_local[tile] = tiles.heights_of(tile)
	return _local[tile]


## One pixel, taken from a neighbouring tile if needed and saved.
func _pixel(x: int, y: int, home: Vector3i, home_data: PackedFloat32Array) -> float:
	var tile := Vector3i(floori(float(x) / Tiles.TILE), floori(float(y) / Tiles.TILE), home.z)
	var data := home_data
	if tile != home:
		data = _tile(tile)
		if data.is_empty():
			tile = home
			data = home_data
	var column := clampi(x - tile.x * Tiles.TILE, 0, Tiles.TILE - 1)
	var row := clampi(y - tile.y * Tiles.TILE, 0, Tiles.TILE - 1)
	return data[row * Tiles.TILE + column]
