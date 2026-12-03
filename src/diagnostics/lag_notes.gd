extends RefCounted
## Short timed notes on work done since the last frame, read by the lag log. Only call
## this from the main thread.

const LIMIT := 40

static var _items: Array = []


## "started" is Time.get_ticks_usec() from before the work. Work quicker than
## "at_least" milliseconds is left out.
static func add(what: String, started: int, at_least := 0.0) -> void:
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	if ms >= at_least and _items.size() < LIMIT:
		_items.append("%s %.1f ms" % [what, ms])


## Returns the notes so far and starts afresh.
static func take() -> Array:
	var found := _items
	_items = []
	return found
