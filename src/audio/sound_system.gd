extends Node
## The game's sound: engine, road noise, wind and rain, from the files in assets/audio.
##
## Each sound is a looping file whose volume (and for the engine, pitch) follows what the car
## and the weather are doing. In the cockpit the outside sounds are muffled by a low-pass
## filter on a "Cabin" bus. A missing or not yet imported file is skipped, so the game stays
## quiet instead of failing.

const FILES := {
	"start": "res://assets/audio/car_engine.mp3",
	"road": "res://assets/audio/car_inside.mp3",
	"rain": "res://assets/audio/rain.mp3",
	"wind": "res://assets/audio/wind.mp3",
}
const Settings = preload("res://src/audio/sound_settings.gd")
const CABIN_BUS := "Cabin"
## Overall loudness. Lower this number (towards 0.0) to make the whole game quieter.
const VOLUME := 0.35
const MUFFLED_HZ := 2200.0
const OPEN_HZ := 20500.0

var _players := {}
var _level := {}  # Smoothed linear volume of each sound, 0 to 1.
var _cabin_filter: AudioEffectLowPassFilter
var _muffle := 0.0
# The engine note is made here, from the revs: the supplied engine file is one rev that fades
# away, so looping it made a "whoom" every three seconds.
const MIX_RATE := 22050.0
var _engine_player: AudioStreamPlayer
var _engine_out: AudioStreamGeneratorPlayback
var _phase := 0.0
var _flutter := 0.0
var _noise := 0.0
var _soft := 0.0
var _smooth_revs := 900.0
var _was_driving := false
var _horn_player: AudioStreamPlayer
var _horn_out: AudioStreamGeneratorPlayback
var _horn_phase_a := 0.0
var _horn_phase_b := 0.0
var _horn_level := 0.0
var _click_player: AudioStreamPlayer
var _skid_player: AudioStreamPlayer
var _skid_out: AudioStreamGeneratorPlayback
var _skid_level := 0.0
var _skid_phase := 0.0
var _skid_noise := 0.0
var _foot_player: AudioStreamPlayer
var _footsteps := []
var _door_sound: AudioStreamWAV
var _stride := 0.0
var _click_on: AudioStreamWAV
var _click_off: AudioStreamWAV


func _ready() -> void:
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, CABIN_BUS)
	AudioServer.set_bus_send(bus, "Master")
	_cabin_filter = AudioEffectLowPassFilter.new()
	_cabin_filter.cutoff_hz = OPEN_HZ
	AudioServer.add_bus_effect(bus, _cabin_filter)
	for sound in FILES:
		if not ResourceLoader.exists(FILES[sound]):
			continue
		var stream = load(FILES[sound])
		if stream == null:
			continue
		if sound != "start" and "loop" in stream:
			stream.loop = true
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.bus = CABIN_BUS
		player.volume_db = -80.0
		add_child(player)
		if sound != "start":
			player.play()
		# Start the long files at different points, so rain and wind do not repeat in step.
		if sound in ["rain", "wind", "road"]:
			player.seek(randf() * maxf(stream.get_length() - 1.0, 0.0))
		_players[sound] = player
		_level[sound] = 0.0
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = 0.2
	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = generator
	_engine_player.bus = CABIN_BUS
	_engine_player.volume_db = -80.0
	add_child(_engine_player)
	_engine_player.play()
	_engine_out = _engine_player.get_stream_playback()
	var horn_stream := AudioStreamGenerator.new()
	horn_stream.mix_rate = MIX_RATE
	horn_stream.buffer_length = 0.2
	_horn_player = AudioStreamPlayer.new()
	_horn_player.stream = horn_stream
	_horn_player.bus = CABIN_BUS
	add_child(_horn_player)
	_horn_player.play()
	_horn_out = _horn_player.get_stream_playback()
	_click_on = _make_click(1900.0)
	_click_off = _make_click(1400.0)
	_click_player = AudioStreamPlayer.new()
	_click_player.bus = CABIN_BUS
	add_child(_click_player)
	var skid_stream := AudioStreamGenerator.new()
	skid_stream.mix_rate = MIX_RATE
	skid_stream.buffer_length = 0.2
	_skid_player = AudioStreamPlayer.new()
	_skid_player.stream = skid_stream
	_skid_player.bus = CABIN_BUS
	_skid_player.volume_db = -80.0
	add_child(_skid_player)
	_skid_player.play()
	_skid_out = _skid_player.get_stream_playback()
	_foot_player = AudioStreamPlayer.new()
	_foot_player.bus = "Master"  # Footsteps and doors are not muffled by the cabin.
	add_child(_foot_player)
	for i in 3:
		_footsteps.append(_make_thud(0.09, 0.45 + 0.1 * i, 90.0 + 18.0 * i))
	_door_sound = _make_thud(0.22, 0.9, 70.0)


## Called every frame. "state": driving (in the car), cockpit (view from the driver's seat),
## speed (km/h), rpm, throttle (0 or 1), rain (0 to 1), moving (km/h of the car, when on foot).
func update(delta: float, state: Dictionary) -> void:
	var driving: bool = state.get("driving", false)
	var cockpit: bool = state.get("cockpit", true) and driving
	var speed: float = state.get("speed", 0.0)
	var rain: float = state.get("rain", 0.0)
	var rpm: float = state.get("rpm", 900.0)
	var throttle: float = state.get("throttle", 0.0)
	var fast := clampf(speed / 110.0, 0.0, 1.0)
	# Sounds are heard through the cabin when sitting inside the car.
	_muffle = move_toward(_muffle, 1.0 if cockpit else 0.0, delta * 3.0)
	_cabin_filter.cutoff_hz = lerpf(OPEN_HZ, MUFFLED_HZ, _muffle)

	if driving and not _was_driving and _players.has("start"):
		_players["start"].volume_db = linear_to_db(maxf(Settings.level("master") * Settings.level("engine") * VOLUME * 0.8, 0.0001))
		_players["start"].play()
	_was_driving = driving
	var master: float = Settings.level("master") * VOLUME
	var engine_volume: float = master * Settings.level("engine") * (0.25 + 0.25 * throttle) * (1.0 if driving else 0.0) * (0.8 if cockpit else 0.7)
	_level["engine"] = move_toward(_level.get("engine", 0.0), engine_volume, delta * 1.5)
	_engine_player.volume_db = linear_to_db(maxf(_level["engine"], 0.0001))
	_smooth_revs = lerpf(_smooth_revs, rpm, minf(delta * 8.0, 1.0))
	_make_engine(_smooth_revs, throttle)
	_make_horn(delta, state.get("horn", false) and driving)
	_make_skid(delta, float(state.get("skid", 0.0)) if driving else 0.0)
	_make_footsteps(delta, float(state.get("walk_speed", 0.0)))

	var wanted := {
		"road": master * Settings.level("road") * pow(fast, 0.9) * 0.9 * (1.0 if driving else 0.0) * (1.0 if cockpit else 0.2),
		"wind": master * Settings.level("wind") * pow(fast, 1.6) * 0.8 * (0.35 if cockpit else 1.0),
		"rain": master * Settings.level("rain") * rain * (0.55 if cockpit else 0.85),
	}
	for sound in _players:
		if sound == "start":
			continue
		var player: AudioStreamPlayer = _players[sound]
		_level[sound] = move_toward(_level[sound], wanted[sound], delta * 1.2)
		player.volume_db = linear_to_db(maxf(_level[sound], 0.0001))
	if _players.has("road"):
		_players["road"].pitch_scale = lerpf(0.9, 1.1, fast)


## Fills the engine buffer: a four-cylinder note, two firings per turn, with a few harmonics,
## a little uneven flutter and some intake hiss. Louder harmonics under load.
func _make_engine(rpm: float, throttle: float) -> void:
	if _engine_out == null:
		return
	var firing := rpm / 60.0 * 2.0
	var load_mix := 0.45 + 0.4 * throttle
	var room := _engine_out.get_frames_available()
	for i in room:
		_flutter = lerpf(_flutter, randf() - 0.5, 0.002)
		_phase = fmod(_phase + firing * (1.0 + _flutter * 0.01) / MIX_RATE, 1.0)
		var w := _phase * TAU
		var tone := sin(w) * 0.55 + sin(w * 2.0) * 0.32 * load_mix + sin(w * 3.0) * 0.22 * load_mix \
			+ sin(w * 4.0 + 0.7) * 0.12 + sin(w * 0.5) * 0.18
		_noise = lerpf(_noise, randf() * 2.0 - 1.0, 0.25)
		var raw := (tone + _noise * 0.05 * (0.5 + throttle)) * 0.5
		# Softens the buzz: each sample leans on the one before it.
		_soft = lerpf(_soft, raw, 0.35)
		var sample := _soft
		_engine_out.push_frame(Vector2(sample, sample))


## The indicator's tick (on) and tock (off).
func click(on: bool) -> void:
	if _click_player == null:
		return
	_click_player.stream = _click_on if on else _click_off
	_click_player.volume_db = linear_to_db(maxf(Settings.level("master") * Settings.level("horn") * 0.5, 0.0001))
	_click_player.play()


## A short dry click: a tone that dies away in a few hundredths of a second.
func _make_click(pitch: float) -> AudioStreamWAV:
	var frames := int(MIX_RATE * 0.03)
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	for i in frames:
		var fade := 1.0 - float(i) / frames
		var value := sin(TAU * pitch * i / MIX_RATE) * fade * fade * 0.8
		bytes.encode_s16(i * 2, int(value * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(MIX_RATE)
	wav.data = bytes
	return wav


## Two notes at once, like a car horn, only while the horn is held.
func _make_horn(delta: float, held: bool) -> void:
	_horn_level = move_toward(_horn_level, 1.0 if held else 0.0, delta * 25.0)
	var loudness: float = Settings.level("master") * Settings.level("horn") * 0.6 * _horn_level
	_horn_player.volume_db = linear_to_db(maxf(loudness, 0.0001))
	if _horn_out == null:
		return
	var room := _horn_out.get_frames_available()
	for i in room:
		_horn_phase_a = fmod(_horn_phase_a + 420.0 / MIX_RATE, 1.0)
		_horn_phase_b = fmod(_horn_phase_b + 520.0 / MIX_RATE, 1.0)
		var a := sin(_horn_phase_a * TAU) + sin(_horn_phase_a * TAU * 2.0) * 0.5 \
			+ sin(_horn_phase_a * TAU * 3.0) * 0.3
		var b := sin(_horn_phase_b * TAU) + sin(_horn_phase_b * TAU * 2.0) * 0.5 \
			+ sin(_horn_phase_b * TAU * 3.0) * 0.3
		var sample := (a + b) * 0.25 * (1.0 if held else 0.0)
		_horn_out.push_frame(Vector2(sample, sample))


## Tyre squeal: noisy tone whose loudness follows how hard the tyres slide (0 to 1).
func _make_skid(delta: float, slide: float) -> void:
	_skid_level = move_toward(_skid_level, slide, delta * 6.0)
	var loudness: float = Settings.level("master") * Settings.level("tyre") * 0.45 * _skid_level
	_skid_player.volume_db = linear_to_db(maxf(loudness, 0.0001))
	if _skid_out == null:
		return
	var room := _skid_out.get_frames_available()
	for i in room:
		_skid_phase = fmod(_skid_phase + (780.0 + 220.0 * _skid_level) / MIX_RATE, 1.0)
		_skid_noise = lerpf(_skid_noise, randf() * 2.0 - 1.0, 0.5)
		var sample := (sin(_skid_phase * TAU) * 0.35 + _skid_noise * 0.5) * 0.6
		_skid_out.push_frame(Vector2(sample, sample))


## A step each stride while walking or running.
func _make_footsteps(delta: float, walk_speed: float) -> void:
	if walk_speed < 0.4:
		_stride = 0.0
		return
	_stride += walk_speed * delta
	var stride_length := 0.8 if walk_speed < 3.0 else 1.2
	if _stride >= stride_length:
		_stride = 0.0
		_foot_player.stream = _footsteps[randi() % _footsteps.size()]
		_foot_player.pitch_scale = randf_range(0.9, 1.1)
		_foot_player.volume_db = linear_to_db(maxf(
			Settings.level("master") * Settings.level("foot") * 0.5, 0.0001))
		_foot_player.play()


## The car door: a low thump, then the latch. Call when getting in or out.
func door() -> void:
	if _foot_player == null:
		return
	_foot_player.stream = _door_sound
	_foot_player.pitch_scale = 1.0
	_foot_player.volume_db = linear_to_db(maxf(
		Settings.level("master") * Settings.level("foot") * 0.8, 0.0001))
	_foot_player.play()


## A dull thump made from noise and a low tone that die away: "length" in seconds, "body" is
## how much low tone, "pitch" the tone's frequency.
func _make_thud(length: float, body: float, pitch: float) -> AudioStreamWAV:
	var frames := int(MIX_RATE * length)
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	var noise := 0.0
	for i in frames:
		var fade := 1.0 - float(i) / frames
		noise = lerpf(noise, randf() * 2.0 - 1.0, 0.25)
		var value := (sin(TAU * pitch * i / MIX_RATE) * body + noise * 0.6) * fade * fade
		bytes.encode_s16(i * 2, int(clampf(value, -1.0, 1.0) * 28000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(MIX_RATE)
	wav.data = bytes
	return wav
