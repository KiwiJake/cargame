extends Control
## Analogue and digital speedometer with gear and handbrake indicators.

const MAXIMUM := 220.0

var _speed := 0.0
var _gear := "D"
var _handbrake := false


func show_values(speed_kmh: float, gear: String, handbrake: bool) -> void:
	_speed = speed_kmh
	_gear = gear
	_handbrake = handbrake
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	var radius := minf(size.x, size.y) * 0.5
	var font := ThemeDB.fallback_font
	draw_circle(centre, radius, Color(0.0, 0.0, 0.0, 0.7))
	for mark in range(0, int(MAXIMUM) + 1, 20):
		var direction := Vector2.from_angle(_angle(mark))
		draw_line(centre + direction * radius * 0.86, centre + direction * radius * 0.96,
			Color.WHITE, 2.0)
		var at := centre + direction * radius * 0.72
		draw_string(font, at + Vector2(-20.0, 5.0), str(mark),
			HORIZONTAL_ALIGNMENT_CENTER, 40.0, 13)
	var needle := Vector2.from_angle(_angle(_speed))
	draw_line(centre, centre + needle * radius * 0.82, Color(1.0, 0.35, 0.15), 4.0)
	draw_circle(centre, 7.0, Color(1.0, 0.35, 0.15))
	_centred(font, centre.y + radius * 0.42, str(roundi(_speed)), 34, Color.WHITE)
	_centred(font, centre.y + radius * 0.58, "km/h", 14, Color(0.8, 0.8, 0.8))
	_centred(font, centre.y + radius * 0.78, _gear, 22, Color(0.55, 0.95, 1.0))
	if _handbrake:
		_centred(font, centre.y - radius * 0.22, "HANDBRAKE", 14, Color(1.0, 0.25, 0.2))


func _angle(speed: float) -> float:
	return deg_to_rad(135.0 + 270.0 * clampf(speed / MAXIMUM, 0.0, 1.0))


func _centred(font: Font, y: float, text: String, font_size: int, color: Color) -> void:
	draw_string(font, Vector2(0.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, font_size, color)
