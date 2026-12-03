extends RefCounted
## Fits web map photo tiles (Web Mercator, 256 pixels) onto the 1 km map squares:
## which tiles a square needs, where they are saved, and how to join them.

const Grid = preload("res://src/streaming/cell_grid.gd")
const Tiles = preload("res://src/terrain/elevation_tiles.gd")

const TILE_PIXELS := 256
## Extra photo kept around a square, for roofs that reach over its edge.
const MARGIN := 40.0


## What is needed to picture one square at a zoom level:
## "crop"  the part of the world map, in pixels at that zoom,
## "tiles" the Vector3i(x, y, zoom) tiles covering it,
## "u", "v" turn a position (x, z) in the square into texture coordinates:
##          u = x * u.x + z * u.y + u.z, and the same for v.
static func plan(cell: Vector2i, frame, zoom: int) -> Dictionary:
	var low_x := INF
	var low_y := INF
	var high_x := -INF
	var high_y := -INF
	for x in [-MARGIN, Grid.SIZE + MARGIN]:
		for z in [-MARGIN, Grid.SIZE + MARGIN]:
			var corner := pixel_of(cell, frame, zoom, x, z)
			low_x = minf(low_x, corner[0])
			low_y = minf(low_y, corner[1])
			high_x = maxf(high_x, corner[0])
			high_y = maxf(high_y, corner[1])
	var crop := Rect2i(floori(low_x), floori(low_y),
		ceili(high_x) - floori(low_x), ceili(high_y) - floori(low_y))
	# These numbers are millions of pixels: keep them in 64 bits until subtracted.
	var origin := pixel_of(cell, frame, zoom, 0.0, 0.0)
	var east := pixel_of(cell, frame, zoom, Grid.SIZE, 0.0)
	var south := pixel_of(cell, frame, zoom, 0.0, Grid.SIZE)
	var width := float(crop.size.x)
	var height := float(crop.size.y)
	var u := Vector3((east[0] - origin[0]) / Grid.SIZE / width,
		(south[0] - origin[0]) / Grid.SIZE / width, (origin[0] - crop.position.x) / width)
	var v := Vector3((east[1] - origin[1]) / Grid.SIZE / height,
		(south[1] - origin[1]) / Grid.SIZE / height, (origin[1] - crop.position.y) / height)
	var tiles: Array[Vector3i] = []
	for tile_x in range(floori(crop.position.x / float(TILE_PIXELS)),
			floori((crop.end.x - 1) / float(TILE_PIXELS)) + 1):
		for tile_y in range(floori(crop.position.y / float(TILE_PIXELS)),
				floori((crop.end.y - 1) / float(TILE_PIXELS)) + 1):
			tiles.append(Vector3i(tile_x, tile_y, zoom))
	return {"crop": crop, "tiles": tiles, "u": u, "v": v}


## World map pixel of a point "x" metres east and "z" metres south in a square.
static func pixel_of(cell: Vector2i, frame, zoom: int, x: float, z: float) -> PackedFloat64Array:
	var geo: PackedFloat64Array = frame.from_grid(cell.x * Grid.SIZE + x, cell.y * Grid.SIZE + z)
	return PackedFloat64Array([Tiles.tile_x(geo[1], zoom) * TILE_PIXELS,
		Tiles.tile_y(geo[0], zoom) * TILE_PIXELS])


static func path_of(folder: String, tile: Vector3i) -> String:
	return "%s/%d/%d_%d.webp" % [folder, tile.z, tile.x, tile.y]


## Saves a downloaded tile. Empty bytes record that there is no photo there.
static func save(folder: String, tile: Vector3i, bytes: PackedByteArray) -> bool:
	var path := path_of(folder, tile)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	if not bytes.is_empty():
		file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	return error == OK and DirAccess.rename_absolute(temp, path) == OK


static func is_webp(bytes: PackedByteArray) -> bool:
	return bytes.size() > 16 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" \
		and bytes.slice(8, 12).get_string_from_ascii() == "WEBP"


## Joins the saved tiles into one picture no larger than "max_size", with
## mipmaps. Places without a photo are left transparent. Safe on a worker thread.
static func compose(photo_plan: Dictionary, folder: String, max_size: int) -> Image:
	var crop: Rect2i = photo_plan["crop"]
	var image := Image.create_empty(crop.size.x, crop.size.y, false, Image.FORMAT_RGBA8)
	for tile in photo_plan["tiles"]:
		var path := path_of(folder, tile)
		if not FileAccess.file_exists(path):
			continue
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():
			continue
		var part := Image.new()
		if part.load_webp_from_buffer(bytes) != OK:
			DirAccess.remove_absolute(path)  # Damaged: fetch it again another time.
			continue
		part.convert(Image.FORMAT_RGBA8)
		if part.get_width() != TILE_PIXELS or part.get_height() != TILE_PIXELS:
			part.resize(TILE_PIXELS, TILE_PIXELS)
		image.blit_rect(part, Rect2i(0, 0, TILE_PIXELS, TILE_PIXELS),
			Vector2i(tile.x, tile.y) * TILE_PIXELS - crop.position)
	var longest := maxi(crop.size.x, crop.size.y)
	if longest > max_size:
		var scale := float(max_size) / float(longest)
		image.resize(maxi(1, roundi(crop.size.x * scale)), maxi(1, roundi(crop.size.y * scale)),
			Image.INTERPOLATE_BILINEAR)
	image.generate_mipmaps()
	return image
