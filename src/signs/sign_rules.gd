extends RefCounted
## Which street signs a place gets, from OpenStreetMap tags. No scene code, so it
## is safe on a worker thread.

## Speed limits that have a sign model (km/h). The numbers must match SPEEDS in
## tools/assets/signs_common.py.
const SPEEDS: Array[int] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70, 80, 90, 100, 110]
## Crossing kinds that get a "pedestrian crossing" warning sign.
const SIGNED_CROSSINGS := ["zebra", "uncontrolled", "marked"]
## Street name blades are about this long per letter, plus a margin.
const BLADE_PER_LETTER := 0.085
const BLADE_MARGIN := 0.30
const BLADE_MIN := 0.9
const BLADE_MAX := 3.2


## The posted limit of a road in km/h, snapped to a sign that exists. 0 if the road
## has none, or one that cannot be shown (miles per hour, "none", "signals").
static func speed_of(tags: Dictionary) -> int:
	var text := str(tags.get("maxspeed", "")).strip_edges().to_lower()
	if text == "" or text.contains("mph") or text.contains("."):
		return 0
	text = text.trim_suffix("km/h").trim_suffix("kmh").strip_edges()
	if not text.is_valid_int():
		return 0
	var value := text.to_int()
	if value < 3 or value > 120:
		return 0
	var best: int = SPEEDS[0]
	for speed in SPEEDS:
		if absi(speed - value) < absi(best - value):
			best = speed
	return best


## True for a crossing node that has a zebra or other marked crossing.
static func crossing_has_sign(tags: Dictionary) -> bool:
	if str(tags.get("crossing_ref", "")) == "zebra":
		return true
	return str(tags.get("crossing", "")) in SIGNED_CROSSINGS \
		or str(tags.get("crossing:markings", "")) == "zebra"


## "forward", "backward" or "" for a stop or give way node.
static func direction_of(kind: String, tags: Dictionary) -> String:
	for key in ["direction", kind + ":direction"]:
		var value := str(tags.get(key, ""))
		if value in ["forward", "backward"]:
			return value
	return ""


static func blade_length(text: String) -> float:
	return clampf(text.length() * BLADE_PER_LETTER + BLADE_MARGIN, BLADE_MIN, BLADE_MAX)
