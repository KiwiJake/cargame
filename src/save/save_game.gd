extends RefCounted
## Remembers where the car is parked, so the game carries on from there next time.
## The file is saved on the player's PC, in Godot's user folder (it never leaves the PC):
## on Windows %APPDATA%\Godot\app_userdata\<project name>\nzdriving_save.cfg

const FILE := "user://nzdriving_save.cfg"


## Writes the position (latitude and longitude), the way the car faces (x and z of its
## nose direction), the time of day and the weather.
static func write(lat: float, lon: float, heading: Vector2, hour: float, weather: int,
		year_day := -1.0, automatic := true) -> bool:
	var config := ConfigFile.new()
	config.set_value("car", "lat", lat)
	config.set_value("car", "lon", lon)
	config.set_value("car", "heading_x", heading.x)
	config.set_value("car", "heading_z", heading.y)
	config.set_value("sky", "hour", hour)
	config.set_value("sky", "kind", weather)
	config.set_value("sky", "year_day", year_day)
	config.set_value("sky", "automatic", automatic)
	return config.save(FILE) == OK


## The saved game, or an empty dictionary if there is none (or it makes no sense).
static func read() -> Dictionary:
	var config := ConfigFile.new()
	if config.load(FILE) != OK:
		return {}
	var lat := float(config.get_value("car", "lat", 0.0))
	var lon := float(config.get_value("car", "lon", 0.0))
	if absf(lat) < 0.001 or absf(lat) > 90.0 or absf(lon) > 180.0:
		return {}
	var heading := Vector2(float(config.get_value("car", "heading_x", 0.0)),
		float(config.get_value("car", "heading_z", 0.0)))
	if heading.length() < 0.1:
		return {}
	return {"lat": lat, "lon": lon, "heading": heading.normalized(),
		"hour": float(config.get_value("sky", "hour", 14.0)),
		# Older saves have neither: the season then follows the PC's date.
		"weather": int(config.get_value("sky", "kind", 0)),
		"year_day": float(config.get_value("sky", "year_day", -1.0)),
		"automatic": bool(config.get_value("sky", "automatic", true))}
