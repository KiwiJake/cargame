extends RefCounted
## The volume sliders of the options menu, kept in a small file on the player's PC
## (user://nzdriving_settings.cfg) so they are remembered. 1.0 is the normal loudness.

const FILE := "user://nzdriving_settings.cfg"
## Channel name -> label shown in the menu. "master" is the whole game.
const CHANNELS := {
	"master": "Master volume",
	"engine": "Engine volume",
	"road": "Road noise volume",
	"wind": "Wind volume",
	"rain": "Rain volume",
	"horn": "Horn and indicator volume",
	"tyre": "Tyre squeal volume",
	"foot": "Footsteps and doors volume",
}
const MAX_LEVEL := 1.5

static var _levels := {}
static var _loaded := false


static func level(channel: String) -> float:
	_load()
	return float(_levels.get(channel, 1.0))


static func set_level(channel: String, value: float) -> void:
	_load()
	_levels[channel] = clampf(value, 0.0, MAX_LEVEL)


## Writes the levels to disk. Called when the menu closes or a slider is let go.
static func save() -> void:
	_load()
	var config := ConfigFile.new()
	for channel in _levels:
		config.set_value("sound", channel, _levels[channel])
	config.save(FILE)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	for channel in CHANNELS:
		_levels[channel] = 1.0
	var config := ConfigFile.new()
	if config.load(FILE) != OK:
		return
	for channel in CHANNELS:
		_levels[channel] = clampf(float(config.get_value("sound", channel, 1.0)), 0.0, MAX_LEVEL)
