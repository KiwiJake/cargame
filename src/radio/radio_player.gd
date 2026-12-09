extends Node
## The car radio's music player. It plays the player's own mp3 and ogg files from a music
## folder on their PC (user://music, which is %APPDATA%\Godot\app_userdata\NZDriving\music on
## Windows). Nothing is downloaded and no account is needed. It lives in the main scene, not in
## the car, so the music carries on when the car is reset.
##
## Why not Spotify or YouTube: Spotify's Web API now needs a Premium account and can only remote
## control the Spotify app, and YouTube's terms do not allow taking audio from its videos.

signal changed

const FOLDER := "user://music"
const SETTINGS := "user://nzdriving_radio.cfg"
const EXTENSIONS: Array[String] = ["mp3", "ogg"]
const MAX_DEPTH := 2
const Settings = preload("res://src/audio/sound_settings.gd")
const LiveRadio = preload("res://src/radio/live_radio.gd")
## If the sound stops by itself this often within a short time, the radio gives up.
const MAX_STALLS := 3
const STALL_WINDOW := 10.0
const VOLUME_STEP := 0.1

## Full paths of the music files, in name order.
var tracks: Array[String] = []
var index := 0
var playing := false
var volume := 0.7
var folder := FOLDER

var _player: AudioStreamPlayer
var _length := 0.0
var _last_position := 0.0
var _stall_times := []
var _volume_wait := 0.0
## True when the radio is on live stations instead of the music folder.
var live := false
var live_radio: Node
## False while the player is out of the car: the song carries on silently.
var audible := true
## How loud the radio is heard, 0 to 1 (1 inside the car; less from outside with a window down).
var _gain := 1.0


func _ready() -> void:
	_load_settings()
	_player = AudioStreamPlayer.new()
	_player.bus = "Master"
	_player.finished.connect(_on_finished)
	add_child(_player)
	live_radio = LiveRadio.new()
	add_child(live_radio)
	live_radio.changed.connect(func() -> void: changed.emit())
	_apply_volume()
	rescan()


func _process(delta: float) -> void:
	if live:
		# Live stations keep the volume current here; the music watchdog below is not needed.
		_volume_wait -= delta
		if _volume_wait <= 0.0:
			_volume_wait = 0.5
			_apply_volume()
		return
	if _player == null or not playing:
		return
	# The game's master volume slider also governs the radio.
	_volume_wait -= delta
	if _volume_wait <= 0.0:
		_volume_wait = 0.5
		_apply_volume()
	if _player.playing:
		_last_position = _player.get_playback_position()
		return
	# The song has not ended (the "finished" signal says so) yet the sound has stopped: keep
	# the music going, and say why in the Godot output if it keeps happening.
	var now := Time.get_ticks_msec() / 1000.0
	_stall_times.append(now)
	_stall_times = _stall_times.filter(func(moment: float) -> bool: return now - moment < STALL_WINDOW)
	if _stall_times.size() > MAX_STALLS:
		push_warning("Radio: the sound keeps stopping by itself, so the radio is switched off.")
		playing = false
		changed.emit()
		return
	if _length > 0.0 and _last_position > _length - 1.5:
		_play(index + 1)
		return
	push_warning("Radio: the sound stopped by itself at %.1f of %.1f s (%s). Restarting it." % [
		_last_position, _length, current_title()])
	_player.play(_last_position)


## Looks in the music folder again, keeping the same song if it is still there.
func rescan() -> void:
	var current := current_path()
	DirAccess.make_dir_recursive_absolute(folder)
	tracks = []
	_scan(folder, 0)
	tracks.sort()
	index = maxi(tracks.find(current), 0) if not tracks.is_empty() else 0
	changed.emit()


func _scan(path: String, depth: int) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for file in directory.get_files():
		if file.get_extension().to_lower() in EXTENSIONS:
			tracks.append(path.path_join(file))
	if depth < MAX_DEPTH:
		for sub in directory.get_directories():
			_scan(path.path_join(sub), depth + 1)


func current_path() -> String:
	return tracks[index] if index >= 0 and index < tracks.size() else ""


## The song's name for the screen: the file name without its ending.
func current_title() -> String:
	if live:
		return live_radio.current_name()
	return title_of(current_path())


## How many songs or stations there are, and the number of the current one (from 1).
func count() -> int:
	return live_radio.stations.size() if live else tracks.size()


func position_number() -> int:
	return live_radio.index + 1 if live else index + 1


## "MUSIC" or "LIVE", and for live radio what it is doing (TUNING, LIVE, BUFFERING, NO SIGNAL).
func source_label() -> String:
	return "LIVE" if live else "MUSIC"


func live_status() -> String:
	return live_radio.status if live else ""


static func title_of(path: String) -> String:
	return path.get_file().get_basename().replace("_", " ")


func title_at(position: int) -> String:
	if tracks.is_empty():
		return ""
	return title_of(tracks[posmod(position, tracks.size())])


## Seconds into the song, and how long it is (0 when nothing is playing).
func elapsed() -> float:
	return _player.get_playback_position() if playing and _player != null else 0.0


func length() -> float:
	return _length


## Switches the radio on or off. Returns what to tell the player.
func toggle() -> String:
	if live:
		return _toggle_live()
	if playing:
		playing = false
		_player.stop()
		changed.emit()
		return "Radio off"
	rescan()
	if tracks.is_empty():
		changed.emit()
		return "Radio: no music found. Press X to open the music folder"
	return "Radio: " + _play(index)


func next() -> String:
	return _live_step(1) if live else _step(1)


func previous() -> String:
	return _live_step(-1) if live else _step(-1)


## Switches between the music folder and live stations. Keeps playing if the radio was on.
func switch_source() -> String:
	var was_playing := playing
	if playing:
		playing = false
		_player.stop()
		live_radio.stop()
	live = not live
	if live:
		live_radio.ensure_list()
		var message := "Radio: live stations"
		if live_radio.stations.is_empty():
			message += " (" + String(live_radio.list_message) + ")"
		elif was_playing:
			message += ", " + _toggle_live()
		changed.emit()
		return message
	changed.emit()
	return "Radio: music files" if not was_playing else toggle()


func _toggle_live() -> String:
	if playing:
		playing = false
		live_radio.stop()
		changed.emit()
		return "Radio off"
	if live_radio.stations.is_empty():
		changed.emit()
		return "Radio: no live stations (%s). Press X to add your own." % live_radio.list_message
	playing = true
	live_radio.tune(live_radio.index)
	changed.emit()
	return "Radio: " + live_radio.current_name()


func _live_step(direction: int) -> String:
	if live_radio.stations.is_empty():
		return "Radio: no live stations (%s)" % live_radio.list_message
	if not playing:
		live_radio.index = posmod(live_radio.index + direction, live_radio.stations.size())
		changed.emit()
		return "Radio is off. Next up: " + live_radio.current_name()
	live_radio.tune(live_radio.index + direction)
	return "Radio: " + live_radio.current_name()


func change_volume(direction: int) -> String:
	volume = clampf(snappedf(volume + VOLUME_STEP * float(direction), 0.01), 0.0, 1.0)
	_apply_volume()
	_save_settings()
	changed.emit()
	return "Radio volume %d%%" % roundi(volume * 100.0)


## Opens the music folder in Windows Explorer, making it first if it is not there.
func open_folder() -> void:
	# On live radio the folder holds the player's own station list (radio_stations.txt).
	var target := "user://" if live else folder
	DirAccess.make_dir_recursive_absolute(target)
	OS.shell_open(ProjectSettings.globalize_path(target))


func _step(direction: int) -> String:
	if tracks.is_empty():
		return "Radio: no music found. Press X to open the music folder"
	index = posmod(index + direction, tracks.size())
	if not playing:
		changed.emit()
		return "Radio is off. Next up: " + current_title()
	return "Radio: " + _play(index)


## Plays song number "number". If its file cannot be read it is skipped (up to one full lap).
func _play(number: int) -> String:
	for attempt in tracks.size():
		index = posmod(number + attempt, tracks.size())
		var stream := load_stream(tracks[index])
		if stream != null:
			_player.stream = stream
			_length = stream.get_length()
			_last_position = 0.0
			_player.play()
			playing = true
			_save_settings()
			changed.emit()
			return current_title()
		push_warning("Radio: could not read %s, skipping it." % tracks[index])
	playing = false
	_player.stop()
	changed.emit()
	return "no song could be read"


## An audio stream made from a music file, or null if it cannot be read.
static func load_stream(path: String) -> AudioStream:
	var ending := path.get_extension().to_lower()
	if ending == "mp3":
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():
			return null
		var mp3 := AudioStreamMP3.new()
		mp3.data = bytes
		return mp3 if mp3.get_length() > 0.0 else null
	if ending == "ogg":
		return AudioStreamOggVorbis.load_from_file(path)
	return null


func _on_finished() -> void:
	# If the radio already moved on or restarted itself, this signal is old news.
	if playing and not tracks.is_empty() and not _player.playing:
		_play(index + 1)


## Called by the game: the radio is only heard from inside the car.
func set_audible(value: bool) -> void:
	set_loudness(1.0 if value else 0.0)


## How loudly the radio is heard, from 0 (silent) to 1 (as in the car).
func set_loudness(gain: float) -> void:
	gain = clampf(gain, 0.0, 1.0)
	if absf(gain - _gain) < 0.004 and (gain > 0.002) == audible:
		return
	_gain = gain
	audible = gain > 0.002
	_apply_volume()


func _apply_volume() -> void:
	if live_radio != null:
		live_radio.set_volume_db(-80.0 if not audible else linear_to_db(
			maxf(volume * volume * Settings.level("master") * _gain, 0.0001)))
	if _player != null and not audible:
		_player.volume_db = -80.0
	elif _player != null:
		# Quiet by default: a quarter of the way down the slider is already a clear sound.
		_player.volume_db = linear_to_db(maxf(volume * volume * Settings.level("master") * _gain, 0.0001))


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		volume = clampf(float(config.get_value("radio", "volume", volume)), 0.0, 1.0)


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("radio", "volume", volume)
	config.save(SETTINGS)
