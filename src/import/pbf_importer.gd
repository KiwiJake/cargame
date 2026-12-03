extends RefCounted
## Builds map squares from an OpenStreetMap .osm.pbf file, without internet.
## run() is called on a worker thread. The main thread reads progress() and may
## set "cancel". Roads and water are chosen exactly as for downloads.
## Pass 1 collects the wanted ways, pass 2 finds their points, then each way is
## written into every 1 km square it comes near.

const Pbf = preload("res://src/import/pbf_reader.gd")
const Parser = preload("res://src/map/osm_json_parser.gd")
const Grid = preload("res://src/streaming/cell_grid.gd")

## [south, west, north, east]. The Chatham Islands lie outside the map grid's
## useful range and are left out.
const AREAS := [
	{"name": "Greater Christchurch (quick trial)", "bounds": [-43.65, 172.35, -43.38, 172.85]},
	{"name": "Canterbury", "bounds": [-45.0, 170.0, -42.2, 173.9]},
	{"name": "All of New Zealand", "bounds": [-47.5, 166.0, -34.0, 178.9]},
]
const KEPT_TAGS := ["highway", "waterway", "natural", "name", "area", "bridge",
	"tunnel", "layer", "width", "lanes", "oneway", "junction"]
const KNOWN_FEATURES := ["OsmSchema-V0.6", "DenseNodes"]
const MISSING := 2147483647
## Degrees around the area within which ways are still considered.
const PAD := 0.03

## Set to stop the import.
var cancel := false
## Filled by run(): "error", "cancelled", "squares", "roads", "water",
## "seconds" and "megabytes".
var result: Dictionary = {}

var _path: String
var _bounds: PackedFloat64Array
var _store
var _frame

var _mutex := Mutex.new()
var _stage := "Starting"
var _fraction := 0.0

var _sorted := false
var _timestamp := ""
var _way_ids := PackedInt64Array()
var _way_start := PackedInt64Array()
var _way_tags: Array = []
var _refs := PackedInt64Array()
## Ids of the points used by wanted ways, in order, with their positions in
## ten-millionths of a degree.
var _needed := PackedInt64Array()
var _lat := PackedInt32Array()
var _lon := PackedInt32Array()
var _next := 0
var _last_id := 0
var _squares := 0
var _roads := 0
var _water := 0
var _bytes := 0


## "store" should be a CellStore used by nothing else while the import runs.
func setup(path: String, bounds: PackedFloat64Array, store, frame) -> void:
	_path = path
	_bounds = bounds
	_store = store
	_frame = frame


## { "stage": String, "fraction": 0 to 1 }, safe to call from the main thread.
func progress() -> Dictionary:
	_mutex.lock()
	var now := {"stage": _stage, "fraction": _fraction}
	_mutex.unlock()
	return now


func run() -> void:
	var started := Time.get_ticks_msec()
	var error := _import()
	result = {"error": error, "cancelled": cancel and error == "",
		"squares": _squares, "roads": _roads, "water": _water,
		"seconds": (Time.get_ticks_msec() - started) / 1000.0,
		"megabytes": _bytes / 1048576.0}


## Returns "" on success or when cancelled, otherwise what went wrong.
func _import() -> String:
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		return "Could not open the file (%s)." % error_string(FileAccess.get_open_error())
	var error := _read_ways(file)
	if error != "" or cancel:
		return error
	if _way_ids.is_empty():
		return "The file contains no roads."
	_collect_needed()
	error = _read_nodes(file)
	if error != "" or cancel:
		return error
	return _write_squares()


func _report(stage: String, fraction: float) -> void:
	_mutex.lock()
	_stage = stage
	_fraction = fraction
	_mutex.unlock()


# ---- Pass 1: ways ----

func _read_ways(file: FileAccess) -> String:
	file.seek(0)
	var has_header := false
	var finished := false
	while not finished and not cancel:
		var block: Dictionary = Pbf.next_block(file)
		if block.is_empty():
			break
		if block["error"] != "":
			return block["error"]
		if block["type"] == "OSMHeader":
			var problem := _read_header(block["data"])
			if problem != "":
				return problem
			has_header = true
			continue
		if not has_header:
			return "This is not an OpenStreetMap .osm.pbf file."
		if block["type"] != "OSMData":
			continue
		var parts := _split_block(block["data"])
		if parts.is_empty():
			return "A block in the file is damaged."
		var strings := PackedStringArray()
		for group in parts["groups"]:
			if group.is_empty():
				continue
			var first: int = group[0]
			if first == 26:  # Ways.
				if strings.is_empty():
					strings = _strings_of(parts["strings"])
				if not _read_way_group(group, strings):
					return "A road in the file is damaged."
			elif first == 34 and _sorted:  # Relations come after all ways.
				finished = true
		_report("Step 1 of 3: finding roads and water",
			0.35 * float(file.get_position()) / float(file.get_length()))
	if not has_header and not cancel:
		return "This is not an OpenStreetMap .osm.pbf file."
	return ""


func _read_header(data: PackedByteArray) -> String:
	var cursor = Pbf.Cursor.new(data)
	while cursor.more():
		var key: int = cursor.varint()
		if key == 34:  # A feature the reader must understand.
			var feature: String = cursor.chunk().get_string_from_utf8()
			if not KNOWN_FEATURES.has(feature):
				return "The file needs a feature this game cannot read: %s" % feature
		elif key == 42:  # An optional feature.
			if cursor.chunk().get_string_from_utf8() == "Sort.Type_then_ID":
				_sorted = true
		elif key == 256:  # When the map data was taken, in Unix time.
			_timestamp = Time.get_datetime_string_from_unix_time(cursor.varint()) + "Z"
		else:
			cursor.skip(key & 7)
	return "" if cursor.ok else "The file header is damaged."


## The parts of a PrimitiveBlock, or an empty Dictionary if damaged.
func _split_block(data: PackedByteArray) -> Dictionary:
	var parts := {"strings": PackedByteArray(), "groups": [], "granularity": 100,
		"lat_offset": 0, "lon_offset": 0}
	var cursor = Pbf.Cursor.new(data)
	while cursor.more():
		var key: int = cursor.varint()
		if key == 10:
			parts["strings"] = cursor.chunk()
		elif key == 18:
			parts["groups"].append(cursor.chunk())
		elif key == 136:
			parts["granularity"] = cursor.varint()
		elif key == 152:
			parts["lat_offset"] = cursor.varint()
		elif key == 160:
			parts["lon_offset"] = cursor.varint()
		else:
			cursor.skip(key & 7)
	if not cursor.ok:
		return {}
	return parts


func _strings_of(table: PackedByteArray) -> PackedStringArray:
	var strings := PackedStringArray()
	var cursor = Pbf.Cursor.new(table)
	while cursor.more():
		var key: int = cursor.varint()
		if key == 10:
			strings.append(cursor.chunk().get_string_from_utf8())
		else:
			cursor.skip(key & 7)
	return strings


func _read_way_group(group: PackedByteArray, strings: PackedStringArray) -> bool:
	var highway := strings.find("highway")
	var waterway := strings.find("waterway")
	var natural := strings.find("natural")
	if highway < 0 and waterway < 0 and natural < 0:
		return true
	var cursor = Pbf.Cursor.new(group)
	while cursor.more():
		var key: int = cursor.varint()
		if key != 26:
			cursor.skip(key & 7)
			continue
		var way = Pbf.Cursor.new(cursor.chunk())
		var id := 0
		var keys := PackedByteArray()
		var values := PackedByteArray()
		var refs := PackedByteArray()
		while way.more():
			var field: int = way.varint()
			if field == 8:
				id = way.varint()
			elif field == 18:
				keys = way.chunk()
			elif field == 26:
				values = way.chunk()
			elif field == 66:
				refs = way.chunk()
			else:
				way.skip(field & 7)
		if not way.ok:
			return false
		var key_list: PackedInt64Array = Pbf.unsigned_list(keys)
		if not (key_list.has(highway) or key_list.has(waterway) or key_list.has(natural)):
			continue
		var value_list: PackedInt64Array = Pbf.unsigned_list(values)
		if value_list.size() != key_list.size():
			return false
		var tags: Dictionary = {}
		for i in key_list.size():
			if key_list[i] >= strings.size() or value_list[i] >= strings.size():
				return false
			var tag: String = strings[key_list[i]]
			if KEPT_TAGS.has(tag):
				tags[tag] = strings[value_list[i]]
		if not (_is_road(tags) or _is_water(tags)):
			continue
		var ids: PackedInt64Array = Pbf.delta_list(refs)
		if ids.size() < 2:
			continue
		_way_ids.append(id)
		_way_start.append(_refs.size())
		_way_tags.append(tags)
		_refs.append_array(ids)
	return cursor.ok


func _is_road(tags: Dictionary) -> bool:
	return Parser.DRIVABLE.has(str(tags.get("highway", ""))) \
		and str(tags.get("area", "")) != "yes"


func _is_water(tags: Dictionary) -> bool:
	return Parser.WATERWAYS.has(str(tags.get("waterway", ""))) \
		or str(tags.get("natural", "")) in ["water", "coastline"]


## The point ids to look for: sorted, each listed once.
func _collect_needed() -> void:
	var ids := _refs.duplicate()
	ids.sort()
	var count := 0
	for i in ids.size():
		if count == 0 or ids[i] != ids[count - 1]:
			ids[count] = ids[i]
			count += 1
	ids.resize(count)
	_needed = ids
	_lat.resize(count)
	_lat.fill(MISSING)
	_lon.resize(count)
	_lon.fill(MISSING)


# ---- Pass 2: points ----

func _read_nodes(file: FileAccess) -> String:
	file.seek(0)
	_next = 0
	_last_id = 0
	var finished := false
	while not finished and not cancel:
		var block: Dictionary = Pbf.next_block(file)
		if block.is_empty():
			break
		if block["error"] != "":
			return block["error"]
		if block["type"] != "OSMData":
			continue
		var parts := _split_block(block["data"])
		if parts.is_empty():
			return "A block in the file is damaged."
		for group in parts["groups"]:
			if group.is_empty():
				continue
			var first: int = group[0]
			var good := true
			if first == 18:  # Packed points, the usual form.
				good = _read_dense(group, parts)
			elif first == 10:  # Single points.
				good = _read_plain(group, parts)
			elif _sorted:  # Ways: there are no more points.
				finished = true
			if not good:
				return "A point in the file is damaged."
		_report("Step 2 of 3: finding road positions",
			0.35 + 0.35 * float(file.get_position()) / float(file.get_length()))
	return ""


func _read_dense(group: PackedByteArray, parts: Dictionary) -> bool:
	var cursor = Pbf.Cursor.new(group)
	while cursor.more():
		var key: int = cursor.varint()
		if key != 18:
			cursor.skip(key & 7)
			continue
		var dense = Pbf.Cursor.new(cursor.chunk())
		var id_bytes := PackedByteArray()
		var lat_bytes := PackedByteArray()
		var lon_bytes := PackedByteArray()
		while dense.more():
			var field: int = dense.varint()
			if field == 10:
				id_bytes = dense.chunk()
			elif field == 66:
				lat_bytes = dense.chunk()
			elif field == 74:
				lon_bytes = dense.chunk()
			else:
				dense.skip(field & 7)
		var ids: PackedInt64Array = Pbf.delta_list(id_bytes)
		var lats: PackedInt64Array = Pbf.delta_list(lat_bytes)
		var lons: PackedInt64Array = Pbf.delta_list(lon_bytes)
		if not dense.ok or lats.size() != ids.size() or lons.size() != ids.size():
			return false
		for i in ids.size():
			_keep_point(ids[i], lats[i], lons[i], parts)
	return cursor.ok


func _read_plain(group: PackedByteArray, parts: Dictionary) -> bool:
	var cursor = Pbf.Cursor.new(group)
	while cursor.more():
		var key: int = cursor.varint()
		if key != 10:
			cursor.skip(key & 7)
			continue
		var node = Pbf.Cursor.new(cursor.chunk())
		var id := 0
		var lat := 0
		var lon := 0
		while node.more():
			var field: int = node.varint()
			if field == 8:
				id = Pbf.zigzag(node.varint())
			elif field == 64:
				lat = Pbf.zigzag(node.varint())
			elif field == 72:
				lon = Pbf.zigzag(node.varint())
			else:
				node.skip(field & 7)
		if not node.ok:
			return false
		_keep_point(id, lat, lon, parts)
	return cursor.ok


## Stores a point's position if a wanted way uses it. Both lists are in id
## order, so they are walked together.
func _keep_point(id: int, lat: int, lon: int, parts: Dictionary) -> void:
	if id < _last_id:
		_next = _needed.bsearch(id)  # The file is not in order here.
	_last_id = id
	var count := _needed.size()
	while _next < count and _needed[_next] < id:
		_next += 1
	if _next < count and _needed[_next] == id:
		# The file counts in billionths of a degree after scaling.
		var granularity: int = parts["granularity"]
		var lat_offset: int = parts["lat_offset"]
		var lon_offset: int = parts["lon_offset"]
		_lat[_next] = roundi((lat_offset + granularity * lat) / 100.0)
		_lon[_next] = roundi((lon_offset + granularity * lon) / 100.0)


# ---- Pass 3: squares ----

func _write_squares() -> String:
	var squares: Dictionary = {}  # Vector2i -> Array of PackedByteArray
	var inside: Dictionary = {}  # Vector2i -> bool
	var total := _way_ids.size()
	for i in total:
		if i % 200 == 0:
			if cancel:
				return ""
			_report("Step 3 of 3: building map squares", 0.7 + 0.15 * float(i) / float(total))
		_place_way(i, squares, inside)
	if _roads == 0:
		return "The file has no roads in the chosen area. Is it the New Zealand file?"

	var head := ("{\"osm3s\":%s,\"elements\":[" % JSON.stringify(
		{"timestamp_osm_base": _timestamp})).to_utf8_buffer()
	var tail := "]}".to_utf8_buffer()
	var count := squares.size()
	for square in squares:
		if cancel:
			return ""
		var text := head.duplicate()
		var elements: Array = squares[square]
		for i in elements.size():
			if i > 0:
				text.append(44)  # A comma.
			text.append_array(elements[i])
		text.append_array(tail)
		if not _store.write_full(square, text):
			return "Could not save the map. Check that the disk is not full."
		_bytes += text.size()
		_squares += 1
		squares[square] = []  # Free the memory.
		if _squares % 50 == 0:
			_report("Step 3 of 3: saving map squares",
				0.85 + 0.15 * float(_squares) / float(count))
	if not _store.add_area(_bounds):
		return "Could not record the imported area."
	return ""


## Adds one way to every square in the chosen area that it comes near.
func _place_way(index: int, squares: Dictionary, inside: Dictionary) -> void:
	var start: int = _way_start[index]
	var stop: int = _refs.size()
	if index + 1 < _way_start.size():
		stop = _way_start[index + 1]
	var ids := PackedInt64Array()
	var lats := PackedFloat64Array()
	var lons := PackedFloat64Array()
	var south := INF
	var west := INF
	var north := -INF
	var east := -INF
	for k in range(start, stop):
		var ref: int = _refs[k]
		var at := _needed.bsearch(ref)
		if at >= _needed.size() or _needed[at] != ref or _lat[at] == MISSING:
			continue  # The file does not include this point.
		var lat: float = _lat[at] * 0.0000001
		var lon: float = _lon[at] * 0.0000001
		ids.append(ref)
		lats.append(lat)
		lons.append(lon)
		south = minf(south, lat)
		north = maxf(north, lat)
		west = minf(west, lon)
		east = maxf(east, lon)
	if ids.size() < 2 or north < _bounds[0] - PAD or south > _bounds[2] + PAD \
			or east < _bounds[1] - PAD or west > _bounds[3] + PAD:
		return

	var xs := PackedFloat64Array()
	var ys := PackedFloat64Array()
	for k in ids.size():
		var grid: PackedFloat64Array = _frame.to_grid(lats[k], lons[k])
		xs.append(grid[0])
		ys.append(grid[1])
	# Square -> Vector2i(first, last) point of the stretch that comes near it.
	var near: Dictionary = {}
	for k in range(1, ids.size()):
		var low := Grid.cell_of(minf(xs[k - 1], xs[k]) - Grid.MARGIN,
			minf(ys[k - 1], ys[k]) - Grid.MARGIN)
		var high := Grid.cell_of(maxf(xs[k - 1], xs[k]) + Grid.MARGIN,
			maxf(ys[k - 1], ys[k]) + Grid.MARGIN)
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				var square := Vector2i(x, y)
				if near.has(square):
					near[square] = Vector2i(near[square].x, k)
				else:
					near[square] = Vector2i(k - 1, k)

	var tags: Dictionary = _way_tags[index]
	var tags_text := JSON.stringify(tags)
	var is_road := _is_road(tags)
	var whole := PackedByteArray()
	var used := false
	for square in near:
		if not inside.has(square):
			inside[square] = Grid.center_inside(square, _bounds, _frame)
		if not inside[square]:
			continue
		var element: PackedByteArray
		if is_road:
			# Roads are kept whole so that junctions stay correct.
			if whole.is_empty():
				whole = _element(_way_ids[index], tags_text, ids, lats, lons, 0, ids.size() - 1)
			element = whole
		else:
			# Rivers and coasts can be very long: keep only the nearby stretch.
			var stretch: Vector2i = near[square]
			element = _element(_way_ids[index], tags_text, ids, lats, lons, stretch.x, stretch.y)
		if not squares.has(square):
			squares[square] = []
		squares[square].append(element)
		used = true
	if used:
		if is_road:
			_roads += 1
		else:
			_water += 1


## One way in the saved-map format, using points "first" to "last".
func _element(id: int, tags_text: String, ids: PackedInt64Array, lats: PackedFloat64Array,
		lons: PackedFloat64Array, first: int, last: int) -> PackedByteArray:
	var refs := PackedStringArray()
	var points := PackedStringArray()
	for k in range(first, last + 1):
		refs.append(str(ids[k]))
		points.append("{\"lat\":%.7f,\"lon\":%.7f}" % [lats[k], lons[k]])
	return ("{\"type\":\"way\",\"id\":%d,\"tags\":%s,\"nodes\":[%s],\"geometry\":[%s]}" % [
		id, tags_text, ",".join(refs), ",".join(points)]).to_utf8_buffer()
