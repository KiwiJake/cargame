extends RefCounted
## Finds the street name nearest to a point, using a coarse grid for speed.

const RANGE := 15.0
const BUCKET := 64.0

var _buckets: Dictionary = {}


func add(start: Vector2, end: Vector2, street: String) -> void:
	var reach := Vector2.ONE * RANGE
	var low := _bucket(start.min(end) - reach)
	var high := _bucket(start.max(end) + reach)
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var key := Vector2i(x, y)
			if not _buckets.has(key):
				_buckets[key] = []
			_buckets[key].append([start, end, street])


## "" if no road is close.
func name_near(point: Vector2) -> String:
	var best := RANGE
	var found := ""
	for segment in _buckets.get(_bucket(point), []):
		var closest := Geometry2D.get_closest_point_to_segment(point, segment[0], segment[1])
		var distance := point.distance_to(closest)
		if distance < best:
			best = distance
			found = segment[2] if segment[2] != "" else "(unnamed road)"
	return found


func _bucket(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / BUCKET), floori(point.y / BUCKET))
