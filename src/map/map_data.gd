extends RefCounted
## Provider-neutral map data. Every provider must return this structure.
## Each feature: { "id": int, "kind": String, "name": String,
##   "coords": PackedFloat64Array [lat, lon, lat, lon, ...],
##   "node_ids": PackedInt64Array, "tags": Dictionary }
## node_ids and tags are kept for Phase 2 (intersections, bridges, one-way).

var roads: Array[Dictionary] = []
var water: Array[Dictionary] = []
## Includes building parts and towers. Large multi-part buildings are joined up.
var buildings: Array[Dictionary] = []
## Mapped single trees: [lat, lon, lat, lon, ...].
var trees: Array[float] = []
## Woods, parks and tree rows: { "id", "kind", "coords", "tags" }.
var greens: Array[Dictionary] = []
## Mapped points where a sign stands or belongs: { "id": node id, "kind": "stop",
## "give_way" or "crossing", "lat", "lon", "tags" }. The id is the OpenStreetMap
## node, so it can be matched with the "node_ids" of roads.
var signs: Array[Dictionary] = []
## Named shops, cafes, fuel stations and similar places: { "id", "kind" (food, fuel, shop,
## service or lodging), "text" (the name), "lat", "lon" }. Ways are reduced to a middle point.
var shops: Array[Dictionary] = []
## Mapped bus stops: { "id", "lat", "lon", "tags" }.
var stops: Array[Dictionary] = []
## Outlines of open-air car parks: { "id", "coords", "tags" }.
var parking: Array[Dictionary] = []
var attribution := ""
var source_timestamp := ""
