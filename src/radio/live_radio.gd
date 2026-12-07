extends Node
## Live internet radio: free New Zealand stations, played inside the car.
##
## Where the stations come from: the free, open Radio Browser directory (radio-browser.info),
## asked once a week for New Zealand stations that broadcast plain MP3. The answer is kept in
## user://nzdriving_radio_stations.json, so the game works offline afterwards. The player can also
## list their own stations in user://radio_stations.txt, one per line: Name | http://stream-address
## Nothing costs money and no account or key is needed.
##
## Why only MP3: Godot can play MP3 and Ogg but not AAC or HLS, and some big stations (RNZ, for
## one) only broadcast those, so they cannot be played here.
##
## How it plays: Godot cannot play an endless stream directly, so the stream is read in pieces,
## cut at MP3 frame boundaries into short clips of about four seconds, and the clips are played
## one after another on two players. A tiny click can sometimes be heard where clips join.

signal changed

const SERVERS: Array[String] = [
	"https://de1.api.radio-browser.info",
	"https://de2.api.radio-browser.info",
	"https://fi1.api.radio-browser.info",
]
const LIST_PATH := "/json/stations/search?countrycode=NZ&codec=MP3&hidebroken=true&order=votes&reverse=true&limit=80"
const CACHE := "user://nzdriving_radio_stations.json"
const CUSTOM := "user://radio_stations.txt"
const CACHE_DAYS := 7
const USER_AGENT := "NZDriving/1.0 (free hobby driving game)"
const SEGMENT_SECONDS := 4.0
const PREBUFFER := 2  # Clips ready before the music starts. Gives a few seconds of safety.
const MAX_QUEUED := 8
const CONNECT_TIMEOUT := 15.0
const SILENCE_TIMEOUT := 12.0
const MAX_REDIRECTS := 4
const MAX_RETRIES := 1
const READ_PER_FRAME := 65536
const HISS_RATE := 22050

## Each station is {"name", "url", "bitrate", "detail"}.
var stations: Array = []
var index := 0
## What the screen shows: "", "TUNING", "LIVE", "BUFFERING", "NO SIGNAL".
var status := ""
var list_message := ""
var tuned := false

var _online: Array = []
var _fresh := false
var _custom: Array = []
var _request: HTTPRequest
var _server_try := 0
var _http := HTTPClient.new()
var _url := {}
var _requested := false
var _got_headers := false
var _redirects := 0
var _retries := 0
var _skips := 0
var _wait := 0.0
var _silent := 0.0
var _buffer := PackedByteArray()
var _synced := false
var _queue: Array = []
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _current: AudioStreamPlayer
var _hiss: AudioStreamPlayer
var _started := false
var _volume_db := 0.0


func _ready() -> void:
	_a = _make_player()
	_b = _make_player()
	_current = _a
	_hiss = _make_player()
	_hiss.stream = _make_hiss()
	_load_custom()
	_fresh = _load_cache()
	_rebuild()


## Asks the directory for stations if the saved list is missing or over a week old. Called when
## the player first switches to live radio, so nothing goes onto the internet before that.
func ensure_list() -> void:
	if not _fresh and _request == null:
		_fetch_list(0)


func _make_player() -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = "Master"
	add_child(player)
	return player


func _process(delta: float) -> void:
	if not tuned:
		return
	if not _url.is_empty():
		_pump(delta)
	_play_queue()


# ---------------------------------------------------------------- the station list

func current_name() -> String:
	return String(stations[index]["name"]) if index >= 0 and index < stations.size() else ""


func name_at(position: int) -> String:
	if stations.is_empty():
		return ""
	return String(stations[posmod(position, stations.size())]["name"])


func set_volume_db(db: float) -> void:
	_volume_db = db
	for player in [_a, _b]:
		if player != null:
			player.volume_db = db
	if _hiss != null:
		_hiss.volume_db = db - 16.0


func _rebuild() -> void:
	var name_now := current_name()
	stations = []
	var seen := {}
	for list in [_custom, _online]:
		for station: Dictionary in list:
			var key := String(station["name"]).to_lower()
			if not seen.has(key):
				seen[key] = true
				stations.append(station)
	index = 0
	for i in stations.size():
		if String(stations[i]["name"]) == name_now:
			index = i
	if stations.is_empty() and list_message == "":
		list_message = "No stations yet"
	changed.emit()


func _load_custom() -> void:
	if not FileAccess.file_exists(CUSTOM):
		var made := FileAccess.open(CUSTOM, FileAccess.WRITE)
		if made != null:
			made.store_string("# Your own radio stations, one per line:  Name | http://address-of-the-mp3-stream\n"
				+ "# Only MP3 streams work. Lines starting with # are ignored.\n")
			made.close()
		return
	_custom = parse_custom(FileAccess.get_file_as_string(CUSTOM))


## Reads the saved list. Returns true when it is recent enough that no new one is needed.
func _load_cache() -> bool:
	if not FileAccess.file_exists(CACHE):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(CACHE))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("stations")) != TYPE_ARRAY:
		return false
	_online = []
	for entry in data["stations"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("name") and entry.has("url"):
			_online.append(entry)
	var age := Time.get_unix_time_from_system() - float(data.get("time", 0.0))
	return not _online.is_empty() and age < CACHE_DAYS * 86400.0


func _fetch_list(server_number: int) -> void:
	if server_number >= SERVERS.size():
		list_message = "Could not get the station list"
		changed.emit()
		return
	if _request == null:
		_request = HTTPRequest.new()
		_request.timeout = 15.0
		add_child(_request)
		_request.request_completed.connect(_on_list_done)
	_server_try = server_number
	list_message = "Getting stations"
	if _request.request(SERVERS[server_number] + LIST_PATH, ["User-Agent: " + USER_AGENT]) != OK:
		_fetch_list(server_number + 1)


func _on_list_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var found := parse_stations(body.get_string_from_utf8())
		if not found.is_empty():
			_online = found
			list_message = ""
			var file := FileAccess.open(CACHE, FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify({"time": Time.get_unix_time_from_system(), "stations": found}))
				file.close()
			_rebuild()
			return
	_fetch_list(_server_try + 1)


## Turns the directory's answer into stations that can be played: plain MP3 streams that the
## directory last saw working, one per name.
static func parse_stations(text: String) -> Array:
	var data = JSON.parse_string(text)
	var found: Array = []
	if typeof(data) != TYPE_ARRAY:
		return found
	var seen := {}
	for entry in data:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var address := String(entry.get("url_resolved", "")).strip_edges()
		var title := String(entry.get("name", "")).strip_edges()
		var lower := address.to_lower()
		if title == "" or not (lower.begins_with("http://") or lower.begins_with("https://")):
			continue
		if lower.ends_with(".m3u8") or lower.ends_with(".m3u") or lower.ends_with(".pls"):
			continue
		if String(entry.get("codec", "MP3")).to_upper() != "MP3":
			continue
		if int(entry.get("lastcheckok", 1)) != 1:
			continue
		if seen.has(title.to_lower()):
			continue
		seen[title.to_lower()] = true
		found.append({
			"name": title,
			"url": address,
			"bitrate": int(entry.get("bitrate", 0)),
			"detail": String(entry.get("state", "")).strip_edges(),
		})
	return found


## The player's own list: "Name | address" lines.
static func parse_custom(text: String) -> Array:
	var found: Array = []
	for line in text.split("\n"):
		var clean := line.strip_edges()
		if clean == "" or clean.begins_with("#") or not clean.contains("|"):
			continue
		var parts := clean.split("|", true, 1)
		var title := parts[0].strip_edges()
		var address := parts[1].strip_edges()
		if title != "" and (address.to_lower().begins_with("http://") or address.to_lower().begins_with("https://")):
			found.append({"name": title, "url": address, "bitrate": 0, "detail": "Yours"})
	return found


# ---------------------------------------------------------------- tuning

func tune(number: int) -> void:
	if stations.is_empty():
		return
	index = posmod(number, stations.size())
	_skips = 0
	_retries = 0
	_begin()


func stop() -> void:
	tuned = false
	status = ""
	_close()
	_clear_sound()
	changed.emit()


func _begin() -> void:
	tuned = true
	_close()
	_clear_sound()
	_set_status("TUNING")
	_hiss.play()
	_open(String(stations[index]["url"]), 0)


func _open(address: String, redirects: int) -> void:
	_url = parse_url(address)
	_redirects = redirects
	_requested = false
	_got_headers = false
	_wait = 0.0
	_silent = 0.0
	_buffer = PackedByteArray()
	_synced = false
	if _url.is_empty():
		_give_up("bad address")
		return
	_http.close()
	var options: TLSOptions = TLSOptions.client() if _url["tls"] else null
	if _http.connect_to_host(String(_url["host"]), int(_url["port"]), options) != OK:
		_retry("cannot connect")


func _close() -> void:
	_http.close()
	_url = {}
	_buffer = PackedByteArray()


func _clear_sound() -> void:
	_queue.clear()
	_started = false
	for player in [_a, _b]:
		player.stop()
		player.stream = null
	_hiss.stop()


func _set_status(text: String) -> void:
	if text != status:
		status = text
		changed.emit()


## Splits "http://host:port/path" into its parts, or returns {} if it is not an http address.
static func parse_url(address: String) -> Dictionary:
	var rest := address.strip_edges()
	var tls := false
	var port := 80
	if rest.to_lower().begins_with("https://"):
		tls = true
		port = 443
		rest = rest.substr(8)
	elif rest.to_lower().begins_with("http://"):
		rest = rest.substr(7)
	else:
		return {}
	var slash := rest.find("/")
	var host_part := rest.substr(0, slash) if slash >= 0 else rest
	var path := rest.substr(slash) if slash >= 0 else "/"
	if host_part.contains(":"):
		var pieces := host_part.split(":")
		host_part = pieces[0]
		port = int(pieces[1])
	if host_part == "" or port <= 0:
		return {}
	return {"tls": tls, "host": host_part, "port": port, "path": path}


## Where a redirect points. Handles full addresses and ones that begin with "/".
static func redirect_target(base: Dictionary, location: String) -> String:
	var wanted := location.strip_edges()
	if wanted.to_lower().begins_with("http://") or wanted.to_lower().begins_with("https://"):
		return wanted
	if wanted.begins_with("/") and not base.is_empty():
		return "%s://%s:%d%s" % ["https" if base["tls"] else "http", base["host"], base["port"], wanted]
	return ""


# ---------------------------------------------------------------- reading the stream

func _pump(delta: float) -> void:
	_http.poll()
	match _http.get_status():
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			_wait += delta
			if _wait > CONNECT_TIMEOUT:
				_retry("no answer")
		HTTPClient.STATUS_CONNECTED:
			if not _requested:
				_requested = true
				var headers := ["User-Agent: " + USER_AGENT, "Accept: audio/mpeg, */*",
					"Icy-MetaData: 0", "Connection: close"]
				if _http.request(HTTPClient.METHOD_GET, String(_url["path"]), headers) != OK:
					_retry("request failed")
			elif _http.has_response() and _is_redirect(_http.get_response_code()):
				_follow_redirect()
			else:
				_retry("stream ended")
		HTTPClient.STATUS_BODY:
			if not _got_headers:
				_got_headers = true
				var code := _http.get_response_code()
				if _is_redirect(code):
					_follow_redirect()
					return
				if code != 200:
					_retry("server said %d" % code)
					return
			_read_body(delta)
		_:
			_retry("lost the signal")


func _read_body(delta: float) -> void:
	var got := 0
	while got < READ_PER_FRAME:
		var chunk := _http.read_response_body_chunk()
		if chunk.is_empty():
			break
		got += chunk.size()
		_buffer.append_array(chunk)
	if got > 0:
		_silent = 0.0
		_cut_clips()
	else:
		_silent += delta
		if _silent > SILENCE_TIMEOUT:
			_retry("no sound coming")


static func _is_redirect(code: int) -> bool:
	return code == 301 or code == 302 or code == 303 or code == 307 or code == 308


func _follow_redirect() -> void:
	var location := ""
	var headers := _http.get_response_headers_as_dictionary()
	for key in headers:
		if String(key).to_lower() == "location":
			location = String(headers[key])
	var target := redirect_target(_url, location)
	if target == "" or _redirects >= MAX_REDIRECTS:
		_retry("bad redirect")
		return
	_open(target, _redirects + 1)


func _bytes_per_second() -> float:
	var kbps := int(stations[index].get("bitrate", 0)) if index < stations.size() else 0
	if kbps < 32 or kbps > 320:
		kbps = 128
	return float(kbps) * 125.0


## The position of the next MP3 frame header at or after "from", or -1.
static func next_frame_start(bytes: PackedByteArray, from: int) -> int:
	var i := maxi(from, 0)
	var last := bytes.size() - 4
	while i < last:
		if bytes[i] == 0xFF:
			var second := bytes[i + 1]
			# 11 sync bits, a real MPEG version, a real layer.
			if (second & 0xE0) == 0xE0 and (second & 0x18) != 0x08 and (second & 0x06) != 0x00:
				var third := bytes[i + 2]
				# A real bitrate and sample rate.
				if (third & 0xF0) != 0xF0 and (third & 0x0C) != 0x0C:
					return i
		i += 1
	return -1


## Cuts the waiting bytes into clips of a few seconds, each starting on a frame.
func _cut_clips() -> void:
	var want := int(_bytes_per_second() * SEGMENT_SECONDS)
	if not _synced:
		var first := next_frame_start(_buffer, 0)
		if first < 0:
			if _buffer.size() > 65536:
				_buffer = PackedByteArray()
			return
		_buffer = _buffer.slice(first)
		_synced = true
	while _buffer.size() > want + 4096:
		var cut := next_frame_start(_buffer, want)
		if cut < 0:
			break
		var piece := _buffer.slice(0, cut)
		_buffer = _buffer.slice(cut)
		var clip := AudioStreamMP3.new()
		clip.data = piece
		if clip.get_length() > 0.0:
			_queue.append(clip)
			while _queue.size() > MAX_QUEUED:
				_queue.pop_front()


## Plays clips back to back. Starts only once a few are ready, so a slow moment does not cut out.
func _play_queue() -> void:
	if _queue.is_empty():
		if _started and not _a.playing and not _b.playing:
			_started = false
			_set_status("BUFFERING")
			_hiss.play()
		return
	if not _started:
		if _queue.size() < PREBUFFER:
			return
		_start_next()
		_started = true
		_hiss.stop()
		_skips = 0
		_retries = 0
		_set_status("LIVE")
		return
	if not _current.playing:
		_start_next()
	elif _current.stream != null and _current.stream.get_length() - _current.get_playback_position() < 0.03:
		_start_next()


func _start_next() -> void:
	var other := _b if _current == _a else _a
	other.stream = _queue.pop_front()
	other.volume_db = _volume_db
	other.play()
	_current = other


func _retry(reason: String) -> void:
	if _retries < MAX_RETRIES:
		_retries += 1
		_open(String(stations[index]["url"]), 0)
		return
	_give_up(reason)


## This station will not play: say so and move to the next one (until all have been tried).
func _give_up(reason: String) -> void:
	push_warning("Radio: %s failed (%s)." % [current_name(), reason])
	_skips += 1
	if _skips >= stations.size():
		tuned = false
		_close()
		_clear_sound()
		_set_status("NO SIGNAL")
		return
	index = posmod(index + 1, stations.size())
	_retries = 0
	_set_status("TUNING")
	_close()
	_clear_sound()
	_hiss.play()
	_open(String(stations[index]["url"]), 0)


## A second of looping static, heard while tuning.
static func _make_hiss() -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(HISS_RATE * 2)
	var seed_value := 1
	for i in HISS_RATE:
		seed_value = (seed_value * 1103515245 + 12345) & 0x7FFFFFFF
		var sample := int((float(seed_value % 2000) / 1000.0 - 1.0) * 5000.0)
		bytes.encode_s16(i * 2, sample)
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = HISS_RATE
	wave.stereo = false
	wave.data = bytes
	wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wave.loop_begin = 0
	wave.loop_end = HISS_RATE
	return wave
