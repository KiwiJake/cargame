extends RefCounted
## Loads and validates config/map_config.json.


## Returns { "config": Dictionary, "error": String }.
static func load_config(path := "res://config/map_config.json") -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"config": {}, "error": "Missing %s" % path}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {"config": {}, "error": "%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()]}
	var config = json.data
	if not config is Dictionary or not config.get("region") is Dictionary:
		return {"config": {}, "error": "%s has no 'region' section." % path}
	var region: Dictionary = config["region"]
	for key in ["south", "west", "north", "east", "origin_lat", "origin_lon"]:
		if not (region.get(key) is float):
			return {"config": {}, "error": "region.%s must be a number." % key}
	if region["south"] >= region["north"] or region["west"] >= region["east"]:
		return {"config": {}, "error": "Region bounds are the wrong way round."}
	return {"config": config, "error": ""}
