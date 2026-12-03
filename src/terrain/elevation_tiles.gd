extends RefCounted
## Elevation tiles saved on disk, in the free "terrarium" PNG format (AWS Open
## Data "Terrain Tiles"). Safe to share between worker threads.
## See ATTRIBUTION.md for the sources of the data.

const DEFAULT_DIR := "user://elevation"
const LagNotes = preload("res://src/diagnostics/lag_notes.gd")
const TILE := 256
## Finest first: near the car, hills within about 25 km, and the distance.
const ZOOMS := [14, 11, 8]
const CACHE_LIMIT := 200

var dir: String
var _cache: Dictionary = {}  # Vector3i(x, y, zoom) -> PackedFloat32Array
var _mutex := Mutex.new()


func _init(folder := DEFAULT_DIR) -> void:
	dir = folder


## Position of a place in tile units at a zoom level (Web Mercator).
static func tile_x(lon: float, zoom: int) -> float:
	return (lon + 180.0) / 360.0 * float(1 << zoom)


static func tile_y(lat: float, zoom: int) -> float:
	var t := tan(deg_to_rad(lat))
	return (1.0 - log(t + sqrt(t * t + 1.0)) / PI) * 0.5 * float(1 << zoom)


## A tile is Vector3i(x, y, zoom).
func path_of(tile: Vector3i) -> String:
	return "%s/%d/%d_%d.png" % [dir, tile.z, tile.x, tile.y]


func has_tile(tile: Vector3i) -> bool:
	return FileAccess.file_exists(path_of(tile))


## True once any elevation data has been saved.
func any() -> bool:
	for zoom in ZOOMS:
		var folder := "%s/%d" % [dir, zoom]
		if DirAccess.dir_exists_absolute(folder) and not DirAccess.get_files_at(folder).is_empty():
			return true
	return false


## True if some zoom level has data for this place.
func covers(lat: float, lon: float) -> bool:
	for zoom in ZOOMS:
		if has_tile(Vector3i(floori(tile_x(lon, zoom)), floori(tile_y(lat, zoom)), zoom)):
			return true
	return false


## Heights in metres, row by row, or empty if the tile is missing or damaged.
func heights_of(tile: Vector3i) -> PackedFloat32Array:
	_mutex.lock()
	if not _cache.has(tile):
		if _cache.size() >= CACHE_LIMIT:
			_cache.clear()
		var heights := PackedFloat32Array()
		if has_tile(tile):
			heights = decode(FileAccess.get_file_as_bytes(path_of(tile)))
		_cache[tile] = heights
	var found: PackedFloat32Array = _cache[tile]
	_mutex.unlock()
	return found


## Saves a downloaded tile. Returns false if it is not a valid tile.
func save(tile: Vector3i, bytes: PackedByteArray) -> bool:
	var started := Time.get_ticks_usec()
	if decode(bytes).is_empty():
		return false
	LagNotes.add("hill tile checked", started, 1.0)
	var path := path_of(tile)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temp, path) != OK:
		return false
	forget()
	return true


func forget() -> void:
	_mutex.lock()
	_cache.clear()
	_mutex.unlock()


## Height = red * 256 + green + blue / 256 - 32768.
static func decode(bytes: PackedByteArray) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	if bytes.size() < 8 or bytes[0] != 0x89 or bytes[1] != 0x50:
		return heights  # Not a PNG file.
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK \
			or image.get_width() != TILE or image.get_height() != TILE:
		return heights
	image.convert(Image.FORMAT_RGB8)
	var data := image.get_data()
	heights.resize(TILE * TILE)
	for i in TILE * TILE:
		heights[i] = data[i * 3] * 256.0 + data[i * 3 + 1] + data[i * 3 + 2] / 256.0 - 32768.0
	return heights
