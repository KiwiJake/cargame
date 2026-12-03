extends RefCounted
## Turns OpenStreetMap tags into road shapes. Widths and lane lines are
## ESTIMATES: most OSM roads do not record their width.

const DEFAULT_WIDTH := {
	"motorway": 11.0, "trunk": 11.0, "primary": 12.0, "secondary": 11.0,
	"tertiary": 10.0, "unclassified": 8.0, "residential": 8.0,
	"living_street": 6.0, "service": 4.0,
}
const LINK_WIDTH := 5.0
const LANE_WIDTH := 3.2
const MIN_WIDTH := 2.5
const MAX_WIDTH := 30.0


## Phase 2 world is flat. Underground ways and upper car park levels would
## appear as false surface roads, so they are left out until elevation exists.
static func is_surface_road(tags: Dictionary) -> bool:
	if str(tags.get("bridge", "no")) != "no":
		return true
	var tunnel := str(tags.get("tunnel", "no"))
	if tunnel == "building_passage":
		return true
	var layer := str(tags.get("layer", "0")).to_int()
	if tunnel != "no" and layer < 0:
		return false
	if str(tags.get("highway", "")) == "service" and layer != 0:
		return false
	return true


static func is_one_way(kind: String, tags: Dictionary) -> bool:
	var value := str(tags.get("oneway", ""))
	if value in ["yes", "true", "1", "-1"]:
		return true
	if value == "no":
		return false
	return kind == "motorway" or str(tags.get("junction", "")) in ["roundabout", "circular"]


## Carriageway width in metres: "width" tag, else "lanes" tag, else a default.
static func width_for(kind: String, tags: Dictionary) -> float:
	var tagged := str(tags.get("width", "")).trim_suffix("m").strip_edges()
	if tagged.is_valid_float() and tagged.to_float() > 0.0:
		return clampf(tagged.to_float(), MIN_WIDTH, MAX_WIDTH)
	var lanes := str(tags.get("lanes", ""))
	if lanes.is_valid_int() and lanes.to_int() > 0:
		return clampf(lanes.to_int() * LANE_WIDTH, MIN_WIDTH, MAX_WIDTH)
	if kind.ends_with("_link"):
		return LINK_WIDTH
	var width: float = DEFAULT_WIDTH.get(kind, 7.0)
	if kind != "service" and is_one_way(kind, tags):
		width = maxf(width * 0.6, 4.5)
	return width


## Sideways positions (metres from the middle) of dashed lane lines.
static func marking_offsets(kind: String, tags: Dictionary, width: float) -> Array:
	var offsets: Array = []
	if kind in ["service", "living_street"] or width < 5.5:
		return offsets
	var lanes := 2
	var tagged := str(tags.get("lanes", ""))
	if tagged.is_valid_int() and tagged.to_int() > 0:
		lanes = tagged.to_int()
	elif is_one_way(kind, tags):
		lanes = maxi(1, roundi(width / 3.4))
	for i in range(1, lanes):
		offsets.append(-width * 0.5 + width * float(i) / float(lanes))
	return offsets


## Sideways position (metres from the middle) of the solid white line along
## each edge of a main road. 0 means no edge lines: side streets have none.
static func edge_line_offset(kind: String, _tags: Dictionary, width: float) -> float:
	if width < 6.0 or not kind in ["motorway", "trunk", "primary", "secondary", "tertiary"]:
		return 0.0
	return width * 0.5 - 0.4
