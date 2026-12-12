extends RefCounted
## Loads the railway sounds (steam chuffing, whistle, level crossing bell) from
## assets/audio/rail. They are plain 16-bit mono WAV files, so they work straight from the
## folder without waiting for Godot to import them. A missing file gives null and the sound is
## simply left out.

const FOLDER := "res://assets/audio/rail/"

static var _cache: Dictionary = {}


## "name" is the file name without ".wav". A looped sound repeats from the start.
static func stream(name: String, looped: bool) -> AudioStreamWAV:
	var key := "%s/%s" % [name, looped]
	if _cache.has(key):
		return _cache[key]
	var result: AudioStreamWAV = null
	var path := FOLDER + name + ".wav"
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		# A plain 44-byte header, 16 bit mono (the files in the project are written that way).
		if bytes.size() > 44 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF":
			result = AudioStreamWAV.new()
			result.format = AudioStreamWAV.FORMAT_16_BITS
			result.stereo = false
			result.mix_rate = int(bytes.decode_u32(24))
			result.data = bytes.slice(44)
	elif ResourceLoader.exists(path):
		# Packed into an exported game: the imported copy.
		var loaded = load(path)
		if loaded is AudioStreamWAV:
			result = loaded.duplicate()
	if result != null and looped:
		result.loop_mode = AudioStreamWAV.LOOP_FORWARD
		result.loop_begin = 0
		@warning_ignore("integer_division")
		result.loop_end = result.data.size() / 2
	_cache[key] = result
	return result


## A 3D sound at the given place that can be started and stopped. Null if the file is missing.
static func player(name: String, looped: bool, volume_db: float, unit_size: float, max_distance: float) -> AudioStreamPlayer3D:
	var sound := stream(name, looped)
	if sound == null:
		return null
	var node := AudioStreamPlayer3D.new()
	node.stream = sound
	node.volume_db = volume_db
	node.unit_size = unit_size
	node.max_distance = max_distance
	node.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	return node
