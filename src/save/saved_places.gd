extends RefCounted
## The player's own places for fast travel. Saved on the player's PC in Godot's user
## folder (it never leaves the PC), so it survives game updates.

const FILE := "user://nzdriving_places.json"
## Fast travel works inside this box round New Zealand's main islands.
const SOUTH := -47.6
const NORTH := -34.0
const WEST := 166.0
const EAST := 179.0


## [{"name", "lat", "lon", "heading_x", "heading_z"}, ...], oldest first.
static func read(path := FILE) -> Array:
	var places: Array = []
	if not FileAccess.file_exists(path):
		return places
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and parsed.get("places", []) is Array:
		for entry in parsed.get("places", []):
			if entry is Dictionary and entry.has("name") and entry.has("lat") and entry.has("lon"):
				places.append(entry)
	return places


## "heading" is the way the car faced, or zero to arrive on the nearest road.
static func add(label: String, lat: float, lon: float, heading: Vector2, path := FILE) -> bool:
	var places := read(path)
	places.append({"name": label, "lat": lat, "lon": lon,
		"heading_x": heading.x, "heading_z": heading.y})
	return _write(places, path)


static func remove(index: int, path := FILE) -> bool:
	var places := read(path)
	if index < 0 or index >= places.size():
		return false
	places.remove_at(index)
	return _write(places, path)


## "Maple Place", then "Maple Place 2", and so on.
static func free_name(wanted: String, path := FILE) -> String:
	var taken: Array = []
	for entry in read(path):
		taken.append(str(entry["name"]))
	var label := wanted
	var number := 2
	while taken.has(label):
		label = "%s %d" % [wanted, number]
		number += 1
	return label


## [latitude, longitude] from text such as "-43.31136, 172.57934", or [] if it is not
## a place in New Zealand.
static func parse_position(text: String) -> Array:
	var parts := text.replace(",", " ").split(" ", false)
	if parts.size() != 2 or not parts[0].is_valid_float() or not parts[1].is_valid_float():
		return []
	var lat := parts[0].to_float()
	var lon := parts[1].to_float()
	if lat < SOUTH or lat > NORTH or lon < WEST or lon > EAST:
		return []
	return [lat, lon]


static func _write(places: Array, path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	# Full precision: rounding a latitude would move the place by metres.
	file.store_string(JSON.stringify({"places": places}, "\t", true, true))
	return true
