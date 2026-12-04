extends RefCounted
## Parses Overpass API JSON (produced with "out body geom") into MapData.

const MapData = preload("res://src/map/map_data.gd")
const ShopRules = preload("res://src/shops/shop_rules.gd")

const DRIVABLE := [
	"motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
	"secondary", "secondary_link", "tertiary", "tertiary_link",
	"unclassified", "residential", "living_street", "service",
]
const WATERWAYS := ["river", "stream", "canal"]
const TOWERS := ["tower", "chimney", "mast", "water_tower", "lighthouse"]
## Mapped points that become street signs (see src/signs).
const SIGN_NODES := ["stop", "give_way", "crossing", "traffic_signals"]


## Returns { "data": MapData or null, "error": String }, plus "root" (the raw
## JSON) on success. A single map cell may have no roads, for example at sea.
static func parse(text: String, require_roads := true) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _fail("File is not valid JSON: %s" % json.get_error_message())
	var root = json.data
	if not root is Dictionary or not root.get("elements") is Array:
		return _fail("Not an Overpass JSON response (no 'elements' list).")
	# Overpass reports timeouts and memory errors in "remark" with HTTP 200.
	var remark := str(root.get("remark", ""))
	if remark.contains("error"):
		return _fail("Overpass reported: %s" % remark)

	var data := MapData.new()
	data.attribution = "Map data from OpenStreetMap, © OpenStreetMap contributors (ODbL)"
	var osm_info = root.get("osm3s")
	if osm_info is Dictionary:
		data.source_timestamp = str(osm_info.get("timestamp_osm_base", ""))

	for element in root["elements"]:
		if element is Dictionary and element.get("tags", {}) is Dictionary:
			match str(element.get("type", "")):
				"node":
					_add_node(data, element)
				"way":
					_add_way(data, element)
				"relation":
					_add_relation(data, element)

	if require_roads and data.roads.is_empty():
		return _fail("The data contains no drivable roads. Was it exported with 'out body geom'?")
	return {"data": data, "error": "", "root": root}


static func _add_node(data, element: Dictionary) -> void:
	var tags: Dictionary = element.get("tags", {})
	if not element.has("lat") or not element.has("lon"):
		return
	var lat := float(element["lat"])
	var lon := float(element["lon"])
	var place := ShopRules.category_of(tags)
	if place != "":
		data.shops.append({"id": int(element.get("id", 0)), "kind": place,
			"text": ShopRules.text_of(tags), "lat": lat, "lon": lon,
			"amenity": str(tags.get("amenity", "")), "shop": str(tags.get("shop", "")),
			"seating": str(tags.get("outdoor_seating", ""))})
	if str(tags.get("highway", "")) == "bus_stop":
		data.stops.append({"id": int(element.get("id", 0)), "lat": lat, "lon": lon, "tags": tags})
	if str(tags.get("natural", "")) == "tree":
		data.trees.append(lat)
		data.trees.append(lon)
	elif str(tags.get("man_made", "")) in TOWERS:
		# A tower mapped as one point gets a small round footprint.
		var radius := 0.4 if str(tags["man_made"]) == "mast" else 1.5
		var coords := PackedFloat64Array()
		for i in 8:
			var angle := TAU * i / 8.0
			coords.append(lat + sin(angle) * radius / 111320.0)
			coords.append(lon + cos(angle) * radius / (111320.0 * cos(deg_to_rad(lat))))
		data.buildings.append({"id": int(element.get("id", 0)), "kind": "tower", "name": "",
			"coords": coords, "node_ids": PackedInt64Array(), "tags": tags})
	var highway := str(tags.get("highway", ""))
	if highway in SIGN_NODES:
		data.signs.append({"id": int(element.get("id", 0)), "kind": highway,
			"lat": lat, "lon": lon, "tags": tags})


static func _add_way(data, element: Dictionary) -> void:
	var tags: Dictionary = element.get("tags", {})
	var geometry = element.get("geometry")
	if not geometry is Array:
		return
	var place := ShopRules.category_of(tags)
	if place != "" and geometry.size() >= 3:
		# A shop drawn as an outline: its sign goes at the middle.
		var south := INF
		var north := -INF
		var west := INF
		var east := -INF
		for point in geometry:
			if point is Dictionary and point.has("lat") and point.has("lon"):
				south = minf(south, float(point["lat"]))
				north = maxf(north, float(point["lat"]))
				west = minf(west, float(point["lon"]))
				east = maxf(east, float(point["lon"]))
		if south <= north:
			data.shops.append({"id": int(element.get("id", 0)), "kind": place,
				"text": ShopRules.text_of(tags), "lat": (south + north) * 0.5,
				"lon": (west + east) * 0.5, "amenity": str(tags.get("amenity", "")),
				"shop": str(tags.get("shop", "")), "seating": str(tags.get("outdoor_seating", ""))})
	if str(tags.get("amenity", "")) == "parking" and not _is_building(tags) \
			and not str(tags.get("parking", "")) in ["underground", "multi-storey", "rooftop"]:
		var corners := PackedFloat64Array()
		for point in geometry:
			if point is Dictionary and point.has("lat") and point.has("lon"):
				corners.append(float(point["lat"]))
				corners.append(float(point["lon"]))
		if corners.size() >= 8:
			data.parking.append({"id": int(element.get("id", 0)), "coords": corners, "tags": tags})
	var highway := str(tags.get("highway", ""))
	var natural := str(tags.get("natural", ""))
	var list := ""
	var kind := ""
	if DRIVABLE.has(highway) and str(tags.get("area", "")) != "yes":
		kind = highway
		list = "roads"
	elif WATERWAYS.has(str(tags.get("waterway", ""))):
		kind = str(tags["waterway"])
		list = "water"
	elif natural in ["water", "coastline"]:
		kind = natural
		list = "water"
	elif _is_building(tags):
		kind = str(tags.get("building", tags.get("building:part", "tower")))
		list = "buildings"
	elif natural in ["wood", "scrub", "tree_row"]:
		kind = natural
		list = "greens"
	elif str(tags.get("landuse", "")) == "forest":
		kind = "forest"
		list = "greens"
	elif str(tags.get("leisure", "")) in ["park", "garden"]:
		kind = "park"
		list = "greens"
	else:
		return

	var refs = element.get("nodes", [])
	var coords := PackedFloat64Array()
	var node_ids := PackedInt64Array()
	for i in geometry.size():
		var point = geometry[i]
		if not point is Dictionary or not point.has("lat") or not point.has("lon"):
			continue
		coords.append(float(point["lat"]))
		coords.append(float(point["lon"]))
		if refs is Array and i < refs.size():
			node_ids.append(int(refs[i]))
	if coords.size() < 4:
		return
	data.get(list).append({"id": int(element.get("id", 0)), "kind": kind,
		"name": str(tags.get("name", "")), "coords": coords,
		"node_ids": node_ids, "tags": tags})


static func _is_building(tags: Dictionary) -> bool:
	return str(tags.get("building", "no")) != "no" \
		or str(tags.get("building:part", "no")) != "no" \
		or str(tags.get("man_made", "")) in TOWERS


## A building drawn as several ways: join the outer ones end to end into rings.
## Courtyards (inner ways) are not cut out.
static func _add_relation(data, element: Dictionary) -> void:
	var tags: Dictionary = element.get("tags", {})
	var members = element.get("members")
	if not _is_building(tags) or not members is Array:
		return
	var pieces: Array = []
	for member in members:
		if member is Dictionary and str(member.get("role", "")) in ["outer", "outline", ""] \
				and member.get("geometry") is Array:
			var piece: Array = []
			for point in member["geometry"]:
				if point is Dictionary and point.has("lat") and point.has("lon"):
					piece.append(Vector2i(roundi(float(point["lat"]) * 1e7),
						roundi(float(point["lon"]) * 1e7)))
			if piece.size() >= 2:
				pieces.append(piece)
	while not pieces.is_empty():
		var ring: Array = pieces.pop_back()
		var joined := true
		while ring[0] != ring[-1] and joined:
			joined = false
			for i in pieces.size():
				var other: Array = pieces[i].duplicate()
				if other[-1] == ring[-1]:
					other.reverse()
				if other[0] == ring[-1]:
					ring.append_array(other.slice(1))
					pieces.remove_at(i)
					joined = true
					break
		if ring.size() < 4 or ring[0] != ring[-1]:
			continue
		var coords := PackedFloat64Array()
		for point in ring:
			coords.append(point.x * 1e-7)
			coords.append(point.y * 1e-7)
		data.buildings.append({"id": int(element.get("id", 0)),
			"kind": str(tags.get("building", tags.get("building:part", "yes"))),
			"name": str(tags.get("name", "")), "coords": coords,
			"node_ids": PackedInt64Array(), "tags": tags})


static func _fail(message: String) -> Dictionary:
	return {"data": null, "error": message}
