extends RefCounted
## The railway as plain data: it knows nothing about meshes, cells being drawn or trains.
## Every position is an absolute NZTM2000 grid coordinate in 64-bit numbers
## (x = easting, y = minus the northing, exactly like WorldFrame.to_grid), so it stays
## precise anywhere in the country. Only the builders subtract a corner before making Vector2s.
##
## Raw data (what was imported):
##   ways      { id, kind, name, bridge, tunnel, electrified, speed (km/h, 0 = unknown), xy }
##   stations  { name, kind, x, y }
##   crossings { x, y, barrier, lights }
##   signals   { x, y, dir }
##   switches  { x, y }
##   platforms { name, xy, closed }
## Graph (built from the ways by build_graph(), never saved):
##   edges     { way, a, b, xy, cum, length }  a piece of track between two junctions or ends.

const FORMAT := 1
const CELL := 1000.0  # Same as CellGrid.SIZE.
## Points closer than half a metre are the same junction.
const KEY_SCALE := 2.0
const KEY_SPAN := 30000000
const KEY_OFFSET := 15000000

const KIND_SPEED := {"main": 80.0, "branch": 60.0, "industrial": 25.0, "service": 15.0}

var ways: Array = []
var stations: Array = []
var crossings: Array = []
var signals: Array = []
var switches: Array = []
var platforms: Array = []
## [{ "name", "licence", "credit" }] for every data source that was imported.
var sources: Array = []

var node_xy := PackedFloat64Array()
var node_edges: Array = []  # node -> Array of edge numbers
var edges: Array = []
var _cell_edges: Dictionary = {}  # Vector2i -> Array of edge numbers
var _cell_points: Dictionary = {}  # kind -> { Vector2i -> Array of indices }
var _node_of_key: Dictionary = {}


static func key_of(x: float, y: float) -> int:
	return int(round(x * KEY_SCALE)) * KEY_SPAN + int(round(y * KEY_SCALE)) + KEY_OFFSET


static func cell_of(x: float, y: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(y / CELL))


func is_empty() -> bool:
	return ways.is_empty()


func track_length() -> float:
	var total := 0.0
	for edge: Dictionary in edges:
		total += float(edge["length"])
	return total


## Splits the ways into edges at every shared point and at their ends, and indexes
## everything by 1 km cell. Call after the last way was added.
func build_graph() -> void:
	edges.clear()
	node_edges.clear()
	node_xy = PackedFloat64Array()
	_node_of_key.clear()
	_cell_edges.clear()
	_cell_points.clear()
	# A point used by two ways (or twice by one) joins them.
	var counts: Dictionary = {}
	for way: Dictionary in ways:
		var xy: PackedFloat64Array = way["xy"]
		var seen: Dictionary = {}
		for i in range(0, xy.size() - 1, 2):
			var key := key_of(xy[i], xy[i + 1])
			if not seen.has(key):
				seen[key] = true
				counts[key] = int(counts.get(key, 0)) + 1
	for w in ways.size():
		var xy: PackedFloat64Array = ways[w]["xy"]
		@warning_ignore("integer_division")
		var count := xy.size() / 2
		if count < 2:
			continue
		var run := PackedFloat64Array([xy[0], xy[1]])
		for i in range(1, count):
			var x := xy[i * 2]
			var y := xy[i * 2 + 1]
			var last_x := run[run.size() - 2]
			var last_y := run[run.size() - 1]
			if absf(x - last_x) < 0.01 and absf(y - last_y) < 0.01:
				continue  # The same point twice.
			run.append(x)
			run.append(y)
			var cut: bool = i == count - 1 or int(counts[key_of(x, y)]) >= 2
			if cut:
				_add_edge(w, run)
				run = PackedFloat64Array([x, y])
	_index_edges()
	_index_points("stations", stations)
	_index_points("crossings", crossings)
	_index_points("signals", signals)
	_index_points("switches", switches)
	_index_platforms()


func _node(x: float, y: float) -> int:
	var key := key_of(x, y)
	if _node_of_key.has(key):
		return _node_of_key[key]
	@warning_ignore("integer_division")
	var index := node_xy.size() / 2
	_node_of_key[key] = index
	node_xy.append(x)
	node_xy.append(y)
	node_edges.append([])
	return index


func _add_edge(way: int, run: PackedFloat64Array) -> void:
	if run.size() < 4:
		return
	var cum := PackedFloat64Array([0.0])
	var total := 0.0
	for i in range(2, run.size() - 1, 2):
		total += Vector2(run[i] - run[i - 2], run[i + 1] - run[i - 1]).length()
		cum.append(total)
	if total < 0.5:
		return
	var a := _node(run[0], run[1])
	var b := _node(run[run.size() - 2], run[run.size() - 1])
	var number := edges.size()
	edges.append({"way": way, "a": a, "b": b, "xy": run, "cum": cum, "length": total})
	node_edges[a].append(number)
	if b != a:
		node_edges[b].append(number)


func _index_edges() -> void:
	for number in edges.size():
		var xy: PackedFloat64Array = edges[number]["xy"]
		var cells: Dictionary = {}
		for i in range(0, xy.size() - 3, 2):
			var low_x := minf(xy[i], xy[i + 2]) - 60.0
			var high_x := maxf(xy[i], xy[i + 2]) + 60.0
			var low_y := minf(xy[i + 1], xy[i + 3]) - 60.0
			var high_y := maxf(xy[i + 1], xy[i + 3]) + 60.0
			for cx in range(floori(low_x / CELL), floori(high_x / CELL) + 1):
				for cy in range(floori(low_y / CELL), floori(high_y / CELL) + 1):
					cells[Vector2i(cx, cy)] = true
		for cell in cells:
			if not _cell_edges.has(cell):
				_cell_edges[cell] = []
			_cell_edges[cell].append(number)


func _index_points(kind: String, list: Array) -> void:
	var index: Dictionary = {}
	for i in list.size():
		var cell := cell_of(float(list[i]["x"]), float(list[i]["y"]))
		if not index.has(cell):
			index[cell] = []
		index[cell].append(i)
	_cell_points[kind] = index


## A platform belongs to the cell holding its first point.
func _index_platforms() -> void:
	var index: Dictionary = {}
	for i in platforms.size():
		var xy: PackedFloat64Array = platforms[i]["xy"]
		if xy.size() < 4:
			continue
		var cell := cell_of(xy[0], xy[1])
		if not index.has(cell):
			index[cell] = []
		index[cell].append(i)
	_cell_points["platforms"] = index


## Edges that pass within 60 m of a cell.
func edges_for_cell(cell: Vector2i) -> Array:
	return _cell_edges.get(cell, [])


## Indices into stations, crossings, signals, switches or platforms lying in a cell.
func points_in(kind: String, cell: Vector2i) -> Array:
	var index: Dictionary = _cell_points.get(kind, {})
	return index.get(cell, [])


## Indices of crossings within "reach" metres of a cell (the neighbours too).
func crossings_near(cell: Vector2i, reach: float) -> Array:
	var found: Array = []
	var index: Dictionary = _cell_points.get("crossings", {})
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for i in index.get(Vector2i(cell.x + dx, cell.y + dy), []):
				var spot: Dictionary = crossings[i]
				var x := float(spot["x"]) - cell.x * CELL
				var y := float(spot["y"]) - cell.y * CELL
				if x > -reach and x < CELL + reach and y > -reach and y < CELL + reach:
					found.append(i)
	return found


func way_of(edge: int) -> Dictionary:
	return ways[int(edges[edge]["way"])]


## Top speed of an edge in metres per second.
func speed_of(edge: int) -> float:
	var way := way_of(edge)
	var kmh := float(way.get("speed", 0.0))
	if kmh <= 0.0:
		kmh = float(KIND_SPEED.get(str(way.get("kind", "main")), 60.0))
	return kmh / 3.6


## Position and direction at a distance along an edge: [x, y, dx, dy] (a unit direction
## towards the edge's end).
func sample(edge: int, distance: float) -> PackedFloat64Array:
	var data: Dictionary = edges[edge]
	var cum: PackedFloat64Array = data["cum"]
	var xy: PackedFloat64Array = data["xy"]
	var s := clampf(distance, 0.0, float(data["length"]))
	var low := 0
	var high := cum.size() - 1
	while high - low > 1:
		var middle := (low + high) >> 1
		if cum[middle] <= s:
			low = middle
		else:
			high = middle
	var span := cum[high] - cum[low]
	var t := 0.0 if span <= 0.0 else (s - cum[low]) / span
	var dx := xy[high * 2] - xy[low * 2]
	var dy := xy[high * 2 + 1] - xy[low * 2 + 1]
	var along := maxf(sqrt(dx * dx + dy * dy), 0.000001)
	return PackedFloat64Array([xy[low * 2] + dx * t, xy[low * 2 + 1] + dy * t,
		dx / along, dy / along])


## The track point nearest to a position: { "edge", "distance" (along the edge), "gap"
## (metres from the position to the track) }, or {} if none is within "reach".
func nearest(x: float, y: float, reach: float) -> Dictionary:
	var best := {}
	var best_gap := reach
	var home := cell_of(x, y)
	var seen: Dictionary = {}
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for number: int in _cell_edges.get(Vector2i(home.x + dx, home.y + dy), []):
				if seen.has(number):
					continue
				seen[number] = true
				var xy: PackedFloat64Array = edges[number]["xy"]
				var cum: PackedFloat64Array = edges[number]["cum"]
				for i in range(0, xy.size() - 3, 2):
					var ax := xy[i]
					var ay := xy[i + 1]
					var bx := xy[i + 2]
					var by := xy[i + 3]
					var sx := bx - ax
					var sy := by - ay
					var length_sq := sx * sx + sy * sy
					var t := 0.0
					if length_sq > 0.0:
						t = clampf(((x - ax) * sx + (y - ay) * sy) / length_sq, 0.0, 1.0)
					var px := ax + sx * t - x
					var py := ay + sy * t - y
					var gap := sqrt(px * px + py * py)
					if gap < best_gap:
						best_gap = gap
						@warning_ignore("integer_division")
						best = {"edge": number, "distance": cum[i / 2] + sqrt(length_sq) * t,
							"gap": gap}
	return best


# ---------------------------------------------------------------- routing

## The shortest way along the track from one point to another, each given as
## { "edge", "distance" }. Returns pieces { "edge", "from", "to" } (distances along the edge,
## "from" > "to" when the train runs towards the edge's start) or [] if they are not connected.
func route(start: Dictionary, goal: Dictionary) -> Array:
	var e1 := int(start["edge"])
	var d1 := float(start["distance"])
	var e2 := int(goal["edge"])
	var d2 := float(goal["distance"])
	if e1 == e2:
		return [{"edge": e1, "from": d1, "to": d2}]
	var len1 := float(edges[e1]["length"])
	var len2 := float(edges[e2]["length"])
	var cost: Dictionary = {}
	var came: Dictionary = {}  # node -> [previous node, edge used]
	var heap: Array = []
	_push(heap, d1, int(edges[e1]["a"]))
	cost[int(edges[e1]["a"])] = d1
	var b1 := int(edges[e1]["b"])
	if not cost.has(b1) or len1 - d1 < float(cost[b1]):
		cost[b1] = len1 - d1
		_push(heap, len1 - d1, b1)
	var end_a := int(edges[e2]["a"])
	var end_b := int(edges[e2]["b"])
	var reached_a := false
	var reached_b := false
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var here := int(top[1])
		if float(top[0]) > float(cost.get(here, INF)):
			continue
		# Both ends of the goal edge are final once taken off the heap.
		reached_a = reached_a or here == end_a
		reached_b = reached_b or here == end_b
		if reached_a and reached_b:
			break
		for number: int in node_edges[here]:
			var data: Dictionary = edges[number]
			var there := int(data["b"]) if int(data["a"]) == here else int(data["a"])
			var next_cost: float = float(top[0]) + float(data["length"])
			if next_cost < float(cost.get(there, INF)):
				cost[there] = next_cost
				came[there] = [here, number]
				_push(heap, next_cost, there)
	var via_a: float = float(cost.get(end_a, INF)) + d2
	var via_b: float = float(cost.get(end_b, INF)) + (len2 - d2)
	if is_inf(via_a) and is_inf(via_b):
		return []
	var goal_node := end_a if via_a <= via_b else end_b
	# Walk back from the goal.
	var chain: Array = []  # [edge, from node, to node]
	var node := goal_node
	while came.has(node):
		var step: Array = came[node]
		chain.push_front([int(step[1]), int(step[0]), node])
		node = int(step[0])
	var first_node := node  # One of the two ends of the starting edge.
	var pieces: Array = []
	pieces.append({"edge": e1, "from": d1,
		"to": 0.0 if first_node == int(edges[e1]["a"]) else len1})
	for item: Array in chain:
		var number := int(item[0])
		var data: Dictionary = edges[number]
		var forward: bool = int(data["a"]) == int(item[1])
		var length := float(data["length"])
		pieces.append({"edge": number, "from": 0.0 if forward else length,
			"to": length if forward else 0.0})
	pieces.append({"edge": e2, "from": 0.0 if goal_node == end_a else len2, "to": d2})
	return pieces


static func _push(heap: Array, priority: float, node: int) -> void:
	heap.append([priority, node])
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if float(heap[parent][0]) <= float(heap[i][0]):
			break
		var swap: Array = heap[parent]
		heap[parent] = heap[i]
		heap[i] = swap
		i = parent


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var i := 0
		while true:
			var left := i * 2 + 1
			var right := left + 1
			var smallest := i
			if left < heap.size() and float(heap[left][0]) < float(heap[smallest][0]):
				smallest = left
			if right < heap.size() and float(heap[right][0]) < float(heap[smallest][0]):
				smallest = right
			if smallest == i:
				break
			var swap: Array = heap[smallest]
			heap[smallest] = heap[i]
			heap[i] = swap
			i = smallest
	return top


# ---------------------------------------------------------------- saving

func to_dict() -> Dictionary:
	return {"format": FORMAT, "ways": ways, "stations": stations, "crossings": crossings,
		"signals": signals, "switches": switches, "platforms": platforms, "sources": sources}


func from_dict(data: Dictionary) -> bool:
	if int(data.get("format", 0)) != FORMAT:
		return false
	ways = data.get("ways", [])
	stations = data.get("stations", [])
	crossings = data.get("crossings", [])
	signals = data.get("signals", [])
	switches = data.get("switches", [])
	platforms = data.get("platforms", [])
	sources = data.get("sources", [])
	build_graph()
	return true


## Saved compressed, in a temporary file first so a good copy is never left half written.
func save(path: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var temp := path + ".tmp"
	var file := FileAccess.open_compressed(temp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return false
	file.store_var(to_dict(), false)
	var failed := file.get_error() != OK
	file.close()
	if failed:
		return false
	return DirAccess.rename_absolute(temp, path) == OK


func load_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return false
	var data = file.get_var(false)
	file.close()
	return data is Dictionary and from_dict(data)
