extends "res://src/lamps/lamp_planner.gd"
## Decides where the traffic lights of one map cell stand. Runs on a worker thread, so nothing
## here may touch the scene tree. Positions are metres from the cell's corner, like the roads.
##
## A light stands on the left kerb of every road that reaches a mapped signal (a node tagged
## highway=traffic_signals, or a crossing tagged crossing=traffic_signals), facing the traffic.
## Roads that cross each other take turns: the shader (signal.gdshader) runs one shared
## 40-second cycle of green, amber and red. Nothing is guessed about which signals exist.

const POLE_TOP := 3.6
const HEAD_SIZE := Vector3(0.34, 1.0, 0.3)
const LENS := 0.22
## Colour alpha tells the shader what a part is: 0 housing, then the lens colour.
const LENS_RED := 0.25
const LENS_AMBER := 0.6
const LENS_GREEN := 1.0
## Alpha must be 0: the shader reads any other alpha as a lit lens.
const HOUSING := Color(0.118, 0.122, 0.13, 0.0)

## Where each light stands, for the Blender models: [{ pos: Vector3 (the foot of the pole),
## facing: Vector2 (towards the traffic), group: 0 or 1 }].
var spots: Array = []


## "data" is MapData, "graph" the cell's road graph, "terrain" a HeightGrid, "inside" the
## cell's own square: lights outside it belong to the neighbouring cell.
func plan_signals(data, graph, terrain, inside: Rect2) -> void:
	vertices = PackedVector3Array()
	normals = PackedVector3Array()
	colors = PackedColorArray()
	indices = PackedInt32Array()
	solid = PackedVector3Array()
	spots = []
	count = 0
	var done := {}
	for node in data.signs:
		var kind := str(node["kind"])
		var tags: Dictionary = node["tags"]
		var signalled := kind == "traffic_signals" \
			or (kind == "crossing" and str(tags.get("crossing", "")) == "traffic_signals")
		var id: int = node["id"]
		if not signalled or done.has(id) or not graph.nodes.has(id):
			continue
		done[id] = true
		_add_junction(id, graph, terrain, inside)


func _add_junction(id: int, graph, terrain, inside: Rect2) -> void:
	var middle: Vector2 = graph.nodes[id]["pos"]
	var arms: Array = graph.nodes[id]["arms"]
	if arms.is_empty():
		return
	var junction := arms.size() >= 3
	var reach := (float(graph.max_half_width(id)) + 1.5) if junction else 3.0
	var first: Vector2 = arms[0]["dir"]
	for arm in arms:
		var direction: Vector2 = arm["dir"]
		if float(arm["length"]) < reach + 3.0:
			continue
		# A one-way road that only leads away from the junction has no traffic to stop. A light
		# there would stand on the wrong side of the road, in the middle of a divided road.
		if not bool(arm.get("arrives", true)):
			continue
		var left := Vector2(-direction.y, direction.x)
		var spot := middle + direction * reach + left * (float(arm["half"]) + 0.8)
		if not inside.has_point(spot):
			continue
		var group := 0.0 if absf(direction.dot(first)) > 0.7 else 1.0
		_add_light(spot, direction, group, terrain)


## "facing" points from the pole toward the oncoming traffic.
func _add_light(spot: Vector2, facing: Vector2, group: float, terrain) -> void:
	var ground: float = terrain.height(spot)
	spots.append({"pos": Vector3(spot.x, ground, spot.y), "facing": facing, "group": int(group)})
	var turn := Basis(Vector3.UP, atan2(facing.x, facing.y))  # Local +z faces the traffic.
	_add_box(Vector3(spot.x, ground + POLE_TOP * 0.5, spot.y), turn,
		Vector3(0.12, POLE_TOP, 0.12), Color(0.3, 0.31, 0.33, 0.0), true)
	var head := Vector3(spot.x, ground + POLE_TOP - 0.45, spot.y) \
		+ Vector3(facing.x, 0.0, facing.y) * 0.22
	_add_box(head, turn, HEAD_SIZE, HOUSING, false)
	var face := Vector3(facing.x, 0.0, facing.y) * (HEAD_SIZE.z * 0.5 + 0.015)
	var heights := [0.32, 0.0, -0.32]
	var kinds := [LENS_RED, LENS_AMBER, LENS_GREEN]
	for i in 3:
		# Red channel carries the group (0 or 1), alpha which lens this is.
		_add_box(head + face + Vector3(0.0, heights[i], 0.0), turn,
			Vector3(LENS, LENS, 0.03), Color(group, 0.0, 0.0, kinds[i]), false)
	count += 1
