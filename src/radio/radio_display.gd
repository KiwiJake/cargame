extends Control
## The face of the car stereo, drawn as one picture and put on the dashboard: a black
## faceplate with a volume knob, a lit dot-matrix display and the buttons that really work.
## Styled on a Sony single-DIN head unit (black plate, round knob on the left, lavender
## display, cyan button labels). The printed letters are the keys that work the buttons.

const SIZE := Vector2(1024, 300)
const PLATE := Color(0.035, 0.036, 0.042)
const EDGE := Color(0.13, 0.135, 0.15)
const GLASS := Color(0.015, 0.018, 0.04)
const LAVENDER := Color(0.68, 0.52, 1.0)
const LAVENDER_DIM := Color(0.28, 0.21, 0.42)
const CYAN := Color(0.25, 0.85, 0.95)
const KNOB := Color(0.07, 0.072, 0.08)

const SCREEN_AT := Rect2(290, 52, 510, 124)
const KNOB_AT := Vector2(140, 150)
const KNOB_RADIUS := 106.0

var radio: Node


func _init() -> void:
	size = SIZE


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var plate := StyleBoxFlat.new()
	plate.bg_color = PLATE
	plate.set_corner_radius_all(22)
	plate.border_color = EDGE
	plate.set_border_width_all(4)
	draw_style_box(plate, Rect2(Vector2.ZERO, SIZE))
	_draw_knob()
	draw_rect(SCREEN_AT.grow(5), Color(0.0, 0.0, 0.0))
	draw_rect(SCREEN_AT, GLASS)
	_draw_screen(font)
	# Buttons: a lit label each, with the key that works it.
	_button(font, Rect2(290, 196, 160, 66), "U", "prev")
	_button(font, Rect2(466, 196, 160, 66), "I", "next")
	_button(font, Rect2(642, 196, 158, 66), "X", "folder")
	_button(font, Rect2(836, 52, 152, 66), "O", "on/off")
	_button(font, Rect2(836, 134, 152, 66), "/", "source")
	draw_string(font, Vector2(40, 288), "VOLUME   -  /  =", HORIZONTAL_ALIGNMENT_LEFT, 240, 22, CYAN)


## The round volume knob with a notch that turns as the volume goes up.
func _draw_knob() -> void:
	draw_circle(KNOB_AT, KNOB_RADIUS + 10.0, Color(0.02, 0.02, 0.025))
	draw_circle(KNOB_AT, KNOB_RADIUS, KNOB)
	draw_arc(KNOB_AT, KNOB_RADIUS - 3.0, 0.0, TAU, 64, Color(0.16, 0.165, 0.18), 3.0)
	draw_circle(KNOB_AT, KNOB_RADIUS * 0.62, Color(0.045, 0.047, 0.055))
	var volume := float(radio.volume) if radio != null else 0.7
	var angle := deg_to_rad(-225.0 + 270.0 * volume)
	var inner := KNOB_AT + Vector2(cos(angle), sin(angle)) * (KNOB_RADIUS * 0.66)
	var outer := KNOB_AT + Vector2(cos(angle), sin(angle)) * (KNOB_RADIUS - 8.0)
	draw_line(inner, outer, CYAN, 6.0, true)


func _button(font: Font, area: Rect2, key: String, label: String) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.062, 0.072)
	style.set_corner_radius_all(10)
	style.border_color = Color(0.17, 0.175, 0.19)
	style.set_border_width_all(2)
	draw_style_box(style, area)
	var middle := area.get_center()
	var lit := CYAN
	if label == "prev":
		_triangle(middle + Vector2(-52, -2), 14.0, -1.0, lit)
		_triangle(middle + Vector2(-34, -2), 14.0, -1.0, lit)
	elif label == "next":
		_triangle(middle + Vector2(34, -2), 14.0, 1.0, lit)
		_triangle(middle + Vector2(52, -2), 14.0, 1.0, lit)
	else:
		draw_string(font, Vector2(area.position.x, middle.y + 2), label.to_upper(),
			HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 24, lit)
	draw_string(font, Vector2(area.position.x, area.end.y - 8), key,
		HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 20, Color(0.55, 0.62, 0.68))


## A small play-style triangle pointing left (-1) or right (1).
func _triangle(centre: Vector2, half: float, way: float, colour: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		centre + Vector2(half * way, 0.0),
		centre + Vector2(-half * way * 0.6, -half),
		centre + Vector2(-half * way * 0.6, half)]), colour)


func _draw_screen(font: Font) -> void:
	var left := SCREEN_AT.position.x + 18.0
	var width := SCREEN_AT.size.x - 36.0
	if radio == null:
		return
	var on: bool = radio.playing
	if radio.count() == 0:
		if radio.live:
			_text(font, Vector2(left, SCREEN_AT.position.y + 62), "NO STATIONS", width, 46, LAVENDER)
			_text(font, Vector2(left, SCREEN_AT.position.y + 100), String(radio.live_radio.list_message).to_upper(), width, 26, CYAN)
		else:
			_text(font, Vector2(left, SCREEN_AT.position.y + 62), "NO MUSIC FOUND", width, 46, LAVENDER)
			_text(font, Vector2(left, SCREEN_AT.position.y + 100), "PRESS X FOR THE MUSIC FOLDER", width, 26, CYAN)
	elif not on:
		_text(font, Vector2(left, SCREEN_AT.position.y + 70), "RADIO OFF", width, 46, LAVENDER_DIM)
		_text(font, Vector2(left, SCREEN_AT.position.y + 104), "PRESS O TO PLAY", width, 26, LAVENDER_DIM)
	else:
		_text(font, Vector2(left, SCREEN_AT.position.y + 28), String(radio.source_label()), 120, 22, CYAN)
		_text(font, Vector2(left + width - 200, SCREEN_AT.position.y + 28),
			"%d / %d" % [radio.position_number(), radio.count()], 200, 22, CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
		var title: String = String(radio.current_title()).to_upper()
		var size_now := 52
		while size_now > 28 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now).x > width:
			size_now -= 2
		_text(font, Vector2(left, SCREEN_AT.position.y + 82), title, width, size_now, LAVENDER)
		if radio.live:
			_text(font, Vector2(left, SCREEN_AT.position.y + 118), String(radio.live_status()), width, 18, CYAN)
			_draw_grid()
			return
		var length: float = radio.length()
		var done := clampf(radio.elapsed() / length, 0.0, 1.0) if length > 0.0 else 0.0
		draw_rect(Rect2(left, SCREEN_AT.position.y + 100, width, 6), LAVENDER_DIM)
		draw_rect(Rect2(left, SCREEN_AT.position.y + 100, width * done, 6), CYAN)
		if length > 0.0:
			_text(font, Vector2(left, SCREEN_AT.position.y + 118), _clock(radio.elapsed()), 100, 18, CYAN)
			_text(font, Vector2(left + width - 100, SCREEN_AT.position.y + 118), _clock(length), 100, 18,
				CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	_draw_grid()


## Dot-matrix look: a fine dark grid over the lit letters.
func _draw_grid() -> void:
	var grid := Color(GLASS.r, GLASS.g, GLASS.b, 0.72)
	var x := SCREEN_AT.position.x
	while x < SCREEN_AT.end.x:
		draw_rect(Rect2(x, SCREEN_AT.position.y, 1.5, SCREEN_AT.size.y), grid)
		x += 4.0
	var y := SCREEN_AT.position.y
	while y < SCREEN_AT.end.y:
		draw_rect(Rect2(SCREEN_AT.position.x, y, SCREEN_AT.size.x, 1.5), grid)
		y += 4.0


func _text(font: Font, at: Vector2, text: String, width: float, size_now: int, colour: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font, at, text, align, width, size_now, colour)


static func _clock(seconds: float) -> String:
	var whole := int(seconds)
	var minutes := floori(seconds / 60.0)
	return "%d:%02d" % [minutes, whole % 60]
