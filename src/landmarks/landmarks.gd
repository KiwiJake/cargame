extends RefCounted
## Finds the famous buildings in a map cell (config/landmarks.json) so they can be drawn with
## their own models. A building matches by its mapped name first. If no building near the
## landmark's known position carries that name, the building at that position is used instead.
## An "area" entry styles every sizeable building inside a radius (the Arts Centre).
## Safe to call from a worker thread.

const FILE := "res://config/landmarks.json"
const SCRIPTS := {
	"gothic": "res://src/landmarks/gothic.gd",
	"glass_fins": "res://src/landmarks/glass_fins.gd",
	"brutalist": "res://src/landmarks/brutalist.gd",
	"a_frame": "res://src/landmarks/a_frame.gd",
	"weatherboard": "res://src/landmarks/weatherboard.gd",
	"monument": "res://src/landmarks/monument.gd",
}


## The entries of the config file; empty without it.
static func read() -> Array:
	if not FileAccess.file_exists(FILE):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if parsed is Dictionary and parsed.get("landmarks", []) is Array:
		return parsed.get("landmarks", [])
	return []


## Lower case letters and digits only, with macrons and other accents removed ("Tūranga" ->
## "turanga"), so that spelling and punctuation in the map never matter.
static func normal(text: String) -> String:
	var plain := text.to_lower()
	for pair in [["ā", "a"], ["ē", "e"], ["ī", "i"], ["ō", "o"], ["ū", "u"], ["é", "e"]]:
		plain = plain.replace(pair[0], pair[1])
	var out := ""
	for i in plain.length():
		var c := plain.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			out += plain[i]
	return out


## True if any name tag of the building matches any of the entry's names.
static func name_matches(tags: Dictionary, names: Array) -> bool:
	for key in ["name", "name:en", "alt_name", "old_name", "official_name"]:
		if not tags.has(key):
			continue
		var have := normal(str(tags[key]))
		if have == "":
			continue
		for wanted in names:
			var want := normal(str(wanted))
			if want != "" and (have == want or have.contains(want)):
				return true
	return false


static func _gap(point: Vector2, outline: PackedVector2Array) -> float:
	if Geometry2D.is_point_in_polygon(point, outline):
		return 0.0
	var gap := INF
	for i in outline.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, outline[i],
			outline[(i + 1) % outline.size()])
		gap = minf(gap, closest.distance_to(point))
	return gap


static func _area(outline: PackedVector2Array) -> float:
	var total := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		total += a.x * b.y - b.x * a.y
	return absf(total) * 0.5


## Building id -> entry, for the buildings of this cell. "outlines" is [[outline, middle,
## feature], ...] as chunk_builder holds them; "inside" is the cell's rectangle.
static func match_buildings(outlines: Array, local, inside: Rect2, entries: Array) -> Dictionary:
	var found: Dictionary = {}
	for entry: Dictionary in entries:
		if str(entry.get("style", "")) == "monument" or not SCRIPTS.has(str(entry.get("style", ""))):
			continue
		var names: Array = entry.get("names", [])
		var has_spot := entry.has("lat") and entry.has("lon")
		var spot := Vector2.ZERO
		if has_spot:
			var world: Vector3 = local.to_world(float(entry["lat"]), float(entry["lon"]))
			spot = Vector2(world.x, world.z)
		var radius := float(entry.get("radius", 40.0))
		if str(entry.get("mode", "one")) == "area":
			for item in outlines:
				var tags: Dictionary = item[2]["tags"]
				if tags.has("building:part") or not has_spot or not inside.has_point(item[1]):
					continue
				if (item[1] as Vector2).distance_to(spot) <= radius \
						and _area(item[0]) >= float(entry.get("min_area", 120.0)):
					found[item[2]["id"]] = entry
			continue
		var named := false
		for item in outlines:
			var tags: Dictionary = item[2]["tags"]
			if tags.has("building:part") or not name_matches(tags, names):
				continue
			if has_spot and (item[1] as Vector2).distance_to(spot) > maxf(radius * 4.0, 400.0):
				continue  # Same name, another town.
			named = true
			if inside.has_point(item[1]):
				found[item[2]["id"]] = entry
		if named or not has_spot or not inside.has_point(spot):
			continue
		var best := INF
		var best_id = null
		for item in outlines:
			var outline: PackedVector2Array = item[0]
			if item[2]["tags"].has("building:part") or outline.size() < 3 or _area(outline) < 150.0:
				continue
			var gap := _gap(spot, outline)
			if gap < minf(best, radius):
				best = gap
				best_id = item[2]["id"]
		if best_id != null:
			found[best_id] = entry
	return found


## Entries drawn by position and heading alone: [{"spec", "centre": Vector2, "heading"}, ...]
## whose position is inside this cell.
static func monuments(local, inside: Rect2, entries: Array) -> Array:
	var made: Array = []
	for entry: Dictionary in entries:
		if str(entry.get("style", "")) != "monument" or not entry.has("lat"):
			continue
		var world: Vector3 = local.to_world(float(entry["lat"]), float(entry["lon"]))
		var at := Vector2(world.x, world.z)
		if inside.has_point(at):
			made.append({"spec": entry, "centre": at, "heading": float(entry.get("heading", 90.0))})
	return made
