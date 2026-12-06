extends RefCounted
## The connected road network. Roads join only where they share an
## OpenStreetMap node, so a bridge crossing another road is not a junction.
## Positions are Vector2(world x, world z) in metres.

const Rules = preload("res://src/roads/road_rules.gd")

## node id -> { "pos": Vector2, "arms": Array of { "dir", "half", "length", "arrives" } }.
## "arrives" is false for an arm of a one-way road that only leads away from the node.
var nodes: Dictionary = {}
## Each: { "kind", "name", "tags", "width", "points": PackedVector2Array,
##   "ids": PackedInt64Array }
var ways: Array[Dictionary] = []
var skipped_ways := 0
var _parent: Dictionary = {}


func build(roads: Array, frame) -> void:
	nodes.clear()
	ways.clear()
	_parent.clear()
	skipped_ways = 0
	for feature in roads:
		var tags: Dictionary = feature["tags"]
		var coords: PackedFloat64Array = feature["coords"]
		var node_ids: PackedInt64Array = feature["node_ids"]
		if not Rules.is_surface_road(tags) or node_ids.size() * 2 != coords.size():
			skipped_ways += 1
			continue
		var width: float = Rules.width_for(feature["kind"], tags)
		var points := PackedVector2Array()
		var ids := PackedInt64Array()
		for i in node_ids.size():
			var id: int = node_ids[i]
			if not ids.is_empty() and ids[ids.size() - 1] == id:
				continue
			var world: Vector3 = frame.to_world(coords[i * 2], coords[i * 2 + 1])
			points.append(Vector2(world.x, world.z))
			ids.append(id)
			_add_node(id, Vector2(world.x, world.z))
		if ids.size() < 2:
			skipped_ways += 1
			continue
		# 1 if traffic only runs from the first node to the next, -1 if only back, 0 both ways.
		var flow := 0
		if Rules.is_one_way(feature["kind"], tags):
			flow = -1 if str(tags.get("oneway", "")) == "-1" else 1
		for i in range(1, ids.size()):
			_connect(ids[i - 1], ids[i], width * 0.5, flow)
		ways.append({
			"kind": feature["kind"], "name": feature["name"], "tags": tags,
			"width": width, "points": points, "ids": ids,
		})


## Number of road segments meeting at a node.
func degree(id: int) -> int:
	return nodes[id]["arms"].size()


func max_half_width(id: int) -> float:
	var widest := 0.0
	for arm in nodes[id]["arms"]:
		widest = maxf(widest, arm["half"])
	return widest


## Junctions, dead ends and how well the network is connected. Separate
## networks are expected where roads leave the downloaded area.
func stats() -> Dictionary:
	var junctions := 0
	var dead_ends := 0
	var sizes: Dictionary = {}
	for id in nodes:
		var count := degree(id)
		if count >= 3:
			junctions += 1
		elif count == 1:
			dead_ends += 1
		var root := _find(id)
		sizes[root] = int(sizes.get(root, 0)) + 1
	var largest := 0
	for size in sizes.values():
		largest = maxi(largest, size)
	return {
		"nodes": nodes.size(), "junctions": junctions, "dead_ends": dead_ends,
		"networks": sizes.size(),
		"largest_share": float(largest) / float(maxi(1, nodes.size())),
		"skipped": skipped_ways,
	}


func _add_node(id: int, position: Vector2) -> void:
	if not nodes.has(id):
		nodes[id] = {"pos": position, "arms": []}
		_parent[id] = id


func _connect(a: int, b: int, half: float, flow := 0) -> void:
	var root_a := _find(a)
	var root_b := _find(b)
	if root_a != root_b:
		_parent[root_a] = root_b
	var offset: Vector2 = nodes[b]["pos"] - nodes[a]["pos"]
	var length := offset.length()
	if length < 0.01:
		return
	var direction := offset / length
	nodes[a]["arms"].append({"dir": direction, "half": half, "length": length,
		"arrives": flow != 1})
	nodes[b]["arms"].append({"dir": -direction, "half": half, "length": length,
		"arrives": flow != -1})


func _find(id: int) -> int:
	while _parent[id] != id:
		_parent[id] = _parent[_parent[id]]
		id = _parent[id]
	return id
