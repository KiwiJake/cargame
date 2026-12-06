extends Control
## The picture on the radio's dashboard screen: radio on or off, the song's name, how far
## through it is, the next songs, and the volume.

const SIZE := Vector2(512, 320)
const BACK := Color(0.02, 0.03, 0.05)
const AMBER := Color(1.0, 0.72, 0.18)
const DIM := Color(0.55, 0.42, 0.14)
const WHITE := Color(0.92, 0.94, 0.96)

var radio: Node


func _init() -> void:
	size = SIZE


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), BACK)
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(0, 0, SIZE.x, 46), Color(0.10, 0.07, 0.02))
	draw_string(font, Vector2(14, 33), "RADIO", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, AMBER)
	if radio == null:
		return
	var on: bool = radio.playing
	draw_string(font, Vector2(SIZE.x - 140, 33), "ON" if on else "OFF", HORIZONTAL_ALIGNMENT_RIGHT,
		126, 28, AMBER if on else DIM)
	if radio.tracks.is_empty():
		draw_string(font, Vector2(20, 120), "No music yet", HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 40,
			34, WHITE)
		draw_string(font, Vector2(20, 168), "Put mp3 or ogg files in the", HORIZONTAL_ALIGNMENT_LEFT,
			SIZE.x - 40, 22, DIM)
		draw_string(font, Vector2(20, 196), "music folder. Press X to open it,", HORIZONTAL_ALIGNMENT_LEFT,
			SIZE.x - 40, 22, DIM)
		draw_string(font, Vector2(20, 224), "then O to switch the radio on.", HORIZONTAL_ALIGNMENT_LEFT,
			SIZE.x - 40, 22, DIM)
		return
	var title: String = radio.current_title()
	var size_now := 34
	while size_now > 18 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now).x > SIZE.x - 40:
		size_now -= 2
	draw_string(font, Vector2(20, 98), title, HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 40, size_now,
		WHITE if on else DIM)
	draw_string(font, Vector2(20, 128), "Song %d of %d" % [radio.index + 1, radio.tracks.size()],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 20, DIM)
	# How far through the song.
	var length: float = radio.length()
	var done := clampf(radio.elapsed() / length, 0.0, 1.0) if length > 0.0 else 0.0
	draw_rect(Rect2(20, 144, SIZE.x - 40, 8), Color(0.15, 0.12, 0.06))
	draw_rect(Rect2(20, 144, (SIZE.x - 40) * done, 8), AMBER)
	if length > 0.0:
		draw_string(font, Vector2(20, 176), _clock(radio.elapsed()), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, DIM)
		draw_string(font, Vector2(SIZE.x - 120, 176), _clock(length), HORIZONTAL_ALIGNMENT_RIGHT, 100, 18, DIM)
	# The next songs.
	for k in 2:
		if radio.tracks.size() > k + 1:
			draw_string(font, Vector2(20, 214 + k * 26), "Next: " + radio.title_at(radio.index + 1 + k),
				HORIZONTAL_ALIGNMENT_LEFT, SIZE.x - 40, 19, DIM)
	# Volume: ten bars.
	for bar in 10:
		var lit: bool = float(bar + 1) / 10.0 <= radio.volume + 0.001
		draw_rect(Rect2(20 + bar * 18, SIZE.y - 34 - bar * 2, 12, 10 + bar * 2),
			AMBER if lit else Color(0.15, 0.12, 0.06))
	draw_string(font, Vector2(SIZE.x - 260, SIZE.y - 14), "O on/off  U I song  - = volume",
		HORIZONTAL_ALIGNMENT_RIGHT, 240, 15, DIM)


static func _clock(seconds: float) -> String:
	var whole := int(seconds)
	return "%d:%02d" % [whole / 60, whole % 60]
