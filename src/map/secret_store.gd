extends RefCounted
## Reads API keys from outside the project so they can't be committed to Git.
## Order: environment variable, then user://secrets.cfg under [keys].
## No current provider needs a key. Never print the returned value.


static func get_secret(key_name: String, path := "user://secrets.cfg") -> String:
	var from_env := OS.get_environment(key_name)
	if not from_env.is_empty():
		return from_env
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return ""
	return str(file.get_value("keys", key_name, ""))
