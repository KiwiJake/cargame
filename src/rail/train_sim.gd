extends RefCounted
## The train timetable and movement, with no scene nodes and no network access, so it can be
## tested on its own. Trains follow a path of track pieces found on the imported railway
## (RailNetwork.route), stop at the stations of their service, keep clear of each other and
## obey the speed of the track they are on.
##
## Geography comes only from the RailNetwork. Which trains run where and when comes only from
## the two config files (config/rail/trains.json and services.json), handed in as dictionaries.

const Network = preload("res://src/rail/rail_network.gd")

## Gap between cars, and metres of clear track kept in front of a train.
const COUPLING := 0.8
const MARGIN := 20.0
const LOOKAHEAD_MIN := 250.0
## A train stuck behind another for this many seconds is taken off the line.
const DEADLOCK_WAIT := 90.0
## A train that cannot enter the line for this long (the track at its start is taken) is skipped.
const SPAWN_WAIT := 300.0
const SPAWN_CLEAR := 80.0
const CRAWL := 0.8  # m/s: the slowest approach speed to a stop.
## Seconds per step when moving a train to where it would be by now (not seen by anyone).
const CATCH_UP_STEP := 2.0
## Metres after the end of a train before level crossing lights go out.
const CROSSING_CLEAR := 12.0


class Train extends RefCounted:
	var id := 0
	var plan: Dictionary
	var type: Dictionary
	var cars: Array = []  # { "car", "length", "offset" (centre, metres behind the front) }
	var length := 0.0
	var s := 0.0  # Distance of the front along the plan's path.
	var v := 0.0
	var next_stop := 1
	var dwell := 0.0
	var blocked := 0.0
	var max_speed := 25.0
	var acceleration := 0.5
	var braking := 0.7
	var done := false
	var withdrawn := false


var network
var car_specs: Dictionary = {}
var train_types: Dictionary = {}
## One per service that could be planned: see plan_services().
var plans: Array = []
var trains: Array = []
var problems: Array[String] = []
var withdrawn_count := 0
var skipped_count := 0
var completed_count := 0
var time := 0.0  # Seconds since the session started.

var _next_id := 1
var _waiting: Array = []
var _occupied: Dictionary = {}  # edge -> [[train id, low, high], ...]
var _last_clock := -1.0
var _crossing_track: Dictionary = {}  # crossing number -> [edge, distance] or [].
var _station_names: Array = []  # [[normalised name, station index], ...]


func setup(rail_network, cars: Dictionary, types: Dictionary) -> void:
	network = rail_network
	car_specs = cars
	train_types = types
	_station_names.clear()
	_crossing_track.clear()
	for i in network.stations.size():
		var label := normalise(str(network.stations[i]["name"]))
		if label != "":
			_station_names.append([label, i])
			# "Kirikiriroa / Hamilton": each part is a name of its own.
			if label.contains("/"):
				for part in label.split("/"):
					var short := part.strip_edges()
					if short != "":
						_station_names.append([short, i])


## Lower case, no macrons, no "station": so "Ōtira Railway Station" matches "Otira".
static func normalise(text: String) -> String:
	var plain := text.to_lower()
	for pair in [["ā", "a"], ["ē", "e"], ["ī", "i"], ["ō", "o"], ["ū", "u"], ["'", ""],
			["’", ""], ["-", " "], ["railway station", ""], ["train station", ""], ["station", ""]]:
		plain = plain.replace(pair[0], pair[1])
	return " ".join(plain.split(" ", false))


# ---------------------------------------------------------------- planning

## Turns service descriptions into plans. Services that cannot be planned (a station that is
## not in the railway data, or no track between two stops) are left out and explained in
## "problems". Returns the number of plans made.
func plan_services(services: Array) -> int:
	plans.clear()
	for service in services:
		if not service is Dictionary or not bool(service.get("enabled", true)):
			continue
		var plan := _plan(service)
		if not plan.is_empty():
			plans.append(plan)
	return plans.size()


func _plan(service: Dictionary) -> Dictionary:
	var label := str(service.get("name", service.get("id", "service")))
	var type_id := str(service.get("train", ""))
	if not train_types.has(type_id):
		problems.append("%s: no train type '%s' in trains.json." % [label, type_id])
		return {}
	var stops_in: Array = service.get("stops", [])
	if stops_in.size() < 2:
		problems.append("%s: a service needs at least two stops." % label)
		return {}
	var stops: Array = []
	for entry in stops_in:
		var names: Array = []
		var dwell := 30.0
		if entry is Dictionary:
			names.append(str(entry.get("station", "")))
			for other in entry.get("names", []):
				names.append(str(other))
			dwell = float(entry.get("dwell", 30.0))
		else:
			names.append(str(entry))
		var found := find_station(names)
		if found.is_empty():
			problems.append("%s: station '%s' is not in the railway data. %s" % [
				label, names[0], explain_missing(names)])
			return {}
		found["name"] = names[0]
		found["dwell"] = dwell
		stops.append(found)
	var pieces: Array = []
	var stop_s: Array = []
	var total := 0.0
	for i in stops.size():
		if i > 0:
			var leg: Array = network.route(stops[i - 1], stops[i])
			if leg.is_empty():
				problems.append("%s: no track joins %s and %s." % [label, stops[i - 1]["name"],
					stops[i]["name"]])
				return {}
			for piece: Dictionary in leg:
				if absf(float(piece["to"]) - float(piece["from"])) < 0.01:
					continue
				pieces.append(piece)
				total += absf(float(piece["to"]) - float(piece["from"]))
		stop_s.append({"name": stops[i]["name"], "s": total, "dwell": stops[i]["dwell"]})
	if pieces.is_empty():
		problems.append("%s: the stops are all at the same place." % label)
		return {}
	var cum := PackedFloat64Array([0.0])
	var speeds := PackedFloat64Array()
	for piece: Dictionary in pieces:
		cum.append(cum[cum.size() - 1] + absf(float(piece["to"]) - float(piece["from"])))
		speeds.append(network.speed_of(int(piece["edge"])))
	var type: Dictionary = train_types[type_id]
	var max_speed := float(type.get("max_speed_kmh", 80.0)) / 3.6
	var dwell_total := 0.0
	for stop: Dictionary in stop_s:
		dwell_total += float(stop["dwell"])
	var game_times := PackedFloat64Array()
	for text in service.get("departures", []):
		var parts := str(text).split(":")
		if parts.size() >= 2:
			game_times.append(float(parts[0].to_int()) * 3600.0 + float(parts[1].to_int()) * 60.0)
	var every := float(service.get("every_minutes", 0.0)) * 60.0
	if every <= 0.0 and game_times.is_empty():
		problems.append("%s: no departures (give 'departures' or 'every_minutes')." % label)
		return {}
	return {"id": str(service.get("id", label)), "name": label, "train": type_id,
		"category": str(type.get("category", "passenger")), "pieces": pieces, "cum": cum,
		"speeds": speeds, "total": total, "stops": stop_s, "game_times": game_times,
		"every": every, "offset": float(service.get("offset_minutes", 0.0)) * 60.0,
		"next_t": 0.0, "duration": total / (max_speed * 0.6) + dwell_total}


## The station best matching any of the names, as { edge, distance, gap }; {} if none lies
## on the track.
## Why a station was not found: the name is unknown (with similar names), or it has no track near it.
func explain_missing(names: Array) -> String:
	var similar: Array = []
	var named := false
	for text in names:
		var wanted := normalise(str(text))
		if wanted == "":
			continue
		var first: String = wanted.split(" ")[0]
		for item: Array in _station_names:
			var label := str(item[0])
			if label.begins_with(wanted):
				named = true
			if label.contains(first) and similar.size() < 5:
				var shown := str(network.stations[int(item[1])]["name"])
				if not similar.has(shown):
					similar.append(shown)
	if named:
		return "A station with that name exists but no track passes within 150 m of it."
	if similar.is_empty():
		return "No station has a similar name."
	return "Similar names in the data: %s." % ", ".join(PackedStringArray(similar))


func find_station(names: Array) -> Dictionary:
	var best := {}
	var best_gap := 150.0
	for text in names:
		var wanted := normalise(str(text))
		if wanted == "":
			continue
		for exact in [true, false]:
			for item: Array in _station_names:
				var label := str(item[0])
				var match_ := label == wanted if exact else label.begins_with(wanted)
				if not match_:
					continue
				var station: Dictionary = network.stations[int(item[1])]
				var near: Dictionary = network.nearest(float(station["x"]), float(station["y"]), best_gap)
				if not near.is_empty() and float(near["gap"]) < best_gap:
					best_gap = float(near["gap"])
					best = near
			if not best.is_empty():
				return best  # An exact name beats a partial one.
	return best


# ---------------------------------------------------------------- the path

func _piece_at(plan: Dictionary, s: float) -> int:
	var cum: PackedFloat64Array = plan["cum"]
	var low := 0
	var high := cum.size() - 1
	while high - low > 1:
		var middle := (low + high) >> 1
		if cum[middle] <= s:
			low = middle
		else:
			high = middle
	return clampi(low, 0, cum.size() - 2)


## Position on a plan's path: [x, y, dx, dy, edge, distance along the edge]. Before the start
## and past the end the track is continued in a straight line.
func path_sample(plan: Dictionary, s: float) -> PackedFloat64Array:
	var total := float(plan["total"])
	var index := _piece_at(plan, clampf(s, 0.0, total))
	var piece: Dictionary = plan["pieces"][index]
	var cum: PackedFloat64Array = plan["cum"]
	var way := 1.0 if float(piece["to"]) >= float(piece["from"]) else -1.0
	var local := clampf(s, 0.0, total) - cum[index]
	var along := float(piece["from"]) + way * local
	var at: PackedFloat64Array = network.sample(int(piece["edge"]), along)
	var dx := at[2] * way
	var dy := at[3] * way
	var x := at[0]
	var y := at[1]
	if s < 0.0:
		x += dx * s
		y += dy * s
	elif s > total:
		x += dx * (s - total)
		y += dy * (s - total)
	return PackedFloat64Array([x, y, dx, dy, piece["edge"], along])


## The track between the tail and the head of a train as [[edge, low, high, direction], ...]
## (direction +1 when the train runs towards the end of the edge, -1 towards its start).
func footprint(train: Train) -> Array:
	return _span(train.plan, train.s - train.length, train.s)


## The track between two distances along a plan, in the form of footprint().
func _span(plan: Dictionary, from_s: float, to_s: float) -> Array:
	var total := float(plan["total"])
	var head := clampf(to_s, 0.0, total)
	var tail := clampf(from_s, 0.0, total)
	var result: Array = []
	var cum: PackedFloat64Array = plan["cum"]
	for index in range(_piece_at(plan, tail), _piece_at(plan, head) + 1):
		var piece: Dictionary = plan["pieces"][index]
		var start := cum[index]
		var from := float(piece["from"])
		var way := 1.0 if float(piece["to"]) >= from else -1.0
		var a := maxf(tail, start) - start
		var b := minf(head, cum[index + 1]) - start
		if b < a:
			continue
		var e0 := from + way * a
		var e1 := from + way * b
		result.append([int(piece["edge"]), minf(e0, e1), maxf(e0, e1), way])
	return result


## Where a level crossing lies on the track: [edge, distance along the edge], or [] when no
## track passes within 8 m of it. Remembered after the first time.
func crossing_track(crossing: int) -> Array:
	if _crossing_track.has(crossing):
		return _crossing_track[crossing]
	var found: Array = []
	if crossing >= 0 and crossing < network.crossings.size():
		var spot: Dictionary = network.crossings[crossing]
		var near: Dictionary = network.nearest(float(spot["x"]), float(spot["y"]), 8.0)
		if not near.is_empty():
			found = [int(near["edge"]), float(near["distance"])]
	_crossing_track[crossing] = found
	return found


## True while a train is near a level crossing: from "warn_seconds" before the front of a
## moving train reaches it until the end of the train has passed (plus a few metres). A train
## standing in a station further away does not count.
func crossing_occupied(crossing: int, warn_seconds: float) -> bool:
	var track := crossing_track(crossing)
	if track.is_empty():
		return false
	var edge := int(track[0])
	var at := float(track[1])
	for train: Train in trains:
		var reach := 0.0
		if train.v > 0.5:
			reach = train.v * warn_seconds + 30.0
		for item: Array in _span(train.plan, train.s - train.length - CROSSING_CLEAR, train.s + reach):
			if int(item[0]) == edge and at >= float(item[1]) and at <= float(item[2]):
				return true
	return false


## Metres of free track ahead of the front of a train (INF if clear for "reach" metres).
func gap_ahead(train: Train, reach: float) -> float:
	var plan := train.plan
	var total := float(plan["total"])
	if train.s >= total:
		return INF
	var end := minf(train.s + reach, total)
	var cum: PackedFloat64Array = plan["cum"]
	var best := INF
	for index in range(_piece_at(plan, maxf(train.s, 0.0)), _piece_at(plan, end) + 1):
		var piece: Dictionary = plan["pieces"][index]
		var start := cum[index]
		var from := float(piece["from"])
		var way := 1.0 if float(piece["to"]) >= from else -1.0
		var a := maxf(train.s, start) - start
		var b := minf(end, cum[index + 1]) - start
		var e0 := from + way * a
		var e1 := from + way * b
		var low := minf(e0, e1)
		var high := maxf(e0, e1)
		for other: Array in _occupied.get(int(piece["edge"]), []):
			if int(other[0]) == train.id:
				continue
			if float(other[2]) + MARGIN > low and float(other[1]) - MARGIN < high:
				# Where, along our own run over this piece, the obstacle begins.
				var l0 := float(other[1]) - from if way > 0.0 else from - float(other[2])
				var first := maxf(l0 - MARGIN, a)
				var room := start + first - train.s
				# A train coming towards us closes the gap from both ends: take half each.
				if float(other[3]) * way < 0.0:
					room *= 0.5
				best = minf(best, room)
	return best


func _rebuild_occupancy() -> void:
	_occupied.clear()
	for train: Train in trains:
		for item: Array in footprint(train):
			var edge := int(item[0])
			if not _occupied.has(edge):
				_occupied[edge] = []
			_occupied[edge].append([train.id, item[1], item[2], item[3]])


# ---------------------------------------------------------------- running

## Starts the session: trains of "every_minutes" services that would already be on their way
## are placed along the route. "clock" is the game clock in seconds of the day.
func start_session(clock: float) -> void:
	time = 0.0
	_last_clock = clock
	trains.clear()
	_waiting.clear()
	_occupied.clear()
	for plan: Dictionary in plans:
		var every := float(plan["every"])
		if every <= 0.0:
			continue
		var offset := float(plan["offset"])
		var n := ceili((-float(plan["duration"]) - offset) / every)
		var departure := offset + n * every
		while departure < 0.0:
			spawn(plan, -departure)
			departure += every
		plan["next_t"] = departure


## Tells the simulation what the game clock says now (the session may have been prepared a
## little earlier, on another thread).
func set_clock(clock: float) -> void:
	_last_clock = clock


## Adds a train at the start of a plan, or at the place it would have reached "elapsed"
## seconds after leaving. Returns null if the track there is not free.
func spawn(plan: Dictionary, elapsed := 0.0) -> Train:
	var train := Train.new()
	train.plan = plan
	train.type = train_types[plan["train"]]
	train.max_speed = float(train.type.get("max_speed_kmh", 80.0)) / 3.6
	train.acceleration = float(train.type.get("acceleration", 0.5))
	train.braking = float(train.type.get("braking", 0.7))
	var offset := 0.0
	for part in train.type.get("consist", []):
		var spec: Dictionary = car_specs.get(str(part.get("car", "")), {})
		var each := float(spec.get("length", 20.0))
		for i in int(part.get("count", 1)):
			train.cars.append({"car": str(part.get("car", "")), "length": each,
				"offset": offset + each * 0.5})
			offset += each + COUPLING
	train.length = maxf(offset - COUPLING, 5.0)
	train.id = _next_id
	_rebuild_occupancy()
	if elapsed > 0.0:
		var t := 0.0
		while t < elapsed and not train.done:
			_drive(train, CATCH_UP_STEP, false)
			t += CATCH_UP_STEP
		if train.done:
			return null
		for item: Array in footprint(train):
			for other: Array in _occupied.get(int(item[0]), []):
				if float(other[2]) + MARGIN > float(item[1]) and float(other[1]) - MARGIN < float(item[2]):
					return null
	elif gap_ahead(train, SPAWN_CLEAR) < SPAWN_CLEAR:
		return null
	_next_id += 1
	trains.append(train)
	_rebuild_occupancy()
	return train


## Advances everything by "dt" seconds. "clock" is the game clock in seconds of the day.
func step(dt: float, clock: float) -> void:
	time += dt
	for plan: Dictionary in plans:
		var every := float(plan["every"])
		if every > 0.0:
			while time >= float(plan["next_t"]):
				_waiting.append({"plan": plan, "waited": 0.0})
				plan["next_t"] = float(plan["next_t"]) + every
		for departure in plan["game_times"]:
			if _crossed(_last_clock, clock, float(departure)):
				_waiting.append({"plan": plan, "waited": 0.0})
	_last_clock = clock
	for i in range(_waiting.size() - 1, -1, -1):
		var entry: Dictionary = _waiting[i]
		if spawn(entry["plan"]) != null:
			_waiting.remove_at(i)
		else:
			entry["waited"] = float(entry["waited"]) + dt
			if float(entry["waited"]) > SPAWN_WAIT:
				_waiting.remove_at(i)
				skipped_count += 1
	_rebuild_occupancy()
	for train: Train in trains:
		_drive(train, dt, true)
	for i in range(trains.size() - 1, -1, -1):
		if trains[i].done:
			trains.remove_at(i)


static func _crossed(before: float, now: float, departure: float) -> bool:
	if before < 0.0:
		return false
	if now >= before:
		return departure > before and departure <= now
	return departure > before or departure <= now  # Midnight passed.


func _drive(train: Train, dt: float, interact: bool) -> void:
	var plan := train.plan
	if train.dwell > 0.0:
		train.dwell -= dt
		train.v = 0.0
		return
	var cum: PackedFloat64Array = plan["cum"]
	var speeds: PackedFloat64Array = plan["speeds"]
	var here := _piece_at(plan, clampf(train.s, 0.0, float(plan["total"])))
	var ahead := _piece_at(plan, clampf(train.s + 150.0, 0.0, float(plan["total"])))
	var limit := minf(train.max_speed, minf(speeds[here], speeds[ahead]))
	var stop: Dictionary = plan["stops"][train.next_stop]
	var distance := float(stop["s"]) - train.s
	var wanted := minf(limit, sqrt(2.0 * train.braking * 0.8 * maxf(distance - 0.5, 0.0)))
	if distance > 0.6:
		wanted = maxf(wanted, minf(CRAWL, limit))
	var held := false
	if interact:
		# Twice the braking distance: a train coming the other way brakes too, and takes half.
		var reach := maxf(LOOKAHEAD_MIN, train.v * train.v / train.braking + MARGIN * 3.0)
		var gap := gap_ahead(train, reach)
		if gap < reach:
			var allowed := sqrt(2.0 * train.braking * 0.9 * maxf(gap, 0.0))
			if allowed < wanted:
				wanted = allowed
				held = true
	if held and train.v < 0.3:
		train.blocked += dt
		if train.blocked > DEADLOCK_WAIT + float(train.id % 7) * 5.0:
			train.done = true
			train.withdrawn = true
			withdrawn_count += 1
			return
	else:
		train.blocked = 0.0
	train.v += clampf(wanted - train.v, -train.braking * dt, train.acceleration * dt)
	train.v = maxf(train.v, 0.0)
	train.s += train.v * dt
	# Arrival.
	if float(stop["s"]) - train.s <= 0.6 and (train.v <= 1.5 or train.s >= float(stop["s"])):
		train.s = minf(train.s, float(stop["s"]))
		train.v = 0.0
		if train.next_stop >= plan["stops"].size() - 1:
			train.done = true
			completed_count += 1
		else:
			train.dwell = maxf(float(stop["dwell"]), 5.0)
			train.next_stop += 1
	if train.cars.is_empty():
		train.done = true
