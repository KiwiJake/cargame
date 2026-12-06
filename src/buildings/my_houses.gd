extends RefCounted
## Houses the player has chosen in the game (key M). Kept in the player's own files,
## so it survives updates. Safe to read from a worker thread.

const FILE := "user://my_houses.json"


## [{"model", "lat", "lon", "from_lat", "from_lon"}, ...]
static func read() -> Array:
	if not FileAccess.file_exists(FILE):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if parsed is Dictionary and parsed.get("houses", []) is Array:
		return parsed.get("houses", [])
	return []


## Remembers the house. There is one of each model, so choosing again moves it.
static func choose(model: String, house: PackedFloat64Array, viewer: PackedFloat64Array) -> bool:
	var houses: Array = []
	for entry in read():
		if str(entry.get("model", "")) != model:
			houses.append(entry)
	houses.append({"model": model, "lat": house[0], "lon": house[1],
		"from_lat": viewer[0], "from_lon": viewer[1]})
	var file := FileAccess.open(FILE, FileAccess.WRITE)
	if file == null:
		return false
	# Full precision: rounding a latitude would move it by metres.
	file.store_string(JSON.stringify({"houses": houses}, "\t", true, true))
	return true
