extends RefCounted
## Turns OpenStreetMap tags into road shapes. Widths and lane lines are
## ESTIMATES: most OSM roads do not record their width.

const DEFAULT_WIDTH := {
	"motorway": 11.0, "trunk": 11.5, "primary": 13.0, "secondary": 12.0,
	"tertiary": 11.0, "unclassified": 9.0, "residential": 9.5,
	"living_street": 7.0, "service": 4.5,
}
const LINK_WIDTH := 6.5
const LANE_WIDTH := 3.5
## Room beside the lanes for cycle lanes, shoulders and the gutter.
const SHOULDERS := 1.0
## No street is narrower than this, whatever the map says. Driveways may be 3.5 m.
const NARROWEST_STREET := 6.0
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
## Mapped values that would leave a street too tight to drive are widened.
static func width_for(kind: String, tags: Dictionary) -> float:
	var narrowest := 3.5 if kind == "service" else NARROWEST_STREET
	var tagged := str(tags.get("width", "")).trim_suffix("m").strip_edges()
	if tagged.is_valid_float() and tagged.to_float() > 0.0:
		return clampf(tagged.to_float(), narrowest, MAX_WIDTH)
	var usual: float = DEFAULT_WIDTH.get(kind, 8.0)
	if kind.ends_with("_link"):
		usual = LINK_WIDTH
	elif kind != "service" and is_one_way(kind, tags):
		usual = maxf(usual * 0.65, NARROWEST_STREET)
	var lanes := str(tags.get("lanes", ""))
	if lanes.is_valid_int() and lanes.to_int() > 0:
		# "lanes" leaves out parking and cycle lanes, so keep close to the usual width.
		return clampf(maxf(lanes.to_int() * LANE_WIDTH + SHOULDERS, usual * 0.85),
			MIN_WIDTH, MAX_WIDTH)
	return usual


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
