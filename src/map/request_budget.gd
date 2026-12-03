extends RefCounted
## Enforces per-provider daily limits and blocks unapproved paid providers.
## Counts are saved in user:// so restarting the game does not reset them.
## If the saved file is damaged, requests are refused (fail closed).

var _usage_path: String
var _approvals_path: String


func _init(usage_path := "user://usage.json",
		approvals_path := "user://paid_approvals.cfg") -> void:
	_usage_path = usage_path
	_approvals_path = approvals_path


## Returns "" if a request is allowed, otherwise the reason it is refused.
func refusal_reason(provider_id: String, limits: Dictionary, is_paid: bool) -> String:
	if is_paid and not _is_approved(provider_id):
		return "'%s' is a paid provider and you have not approved it." % provider_id
	var usage = _load()
	if usage == null:
		return "Usage file is damaged: %s. Delete it to reset." % ProjectSettings.globalize_path(_usage_path)
	var entry: Dictionary = _today(usage, provider_id)
	if int(entry["requests"]) >= int(limits.get("max_requests_per_day", 0)):
		return "Daily request limit reached for %s." % provider_id
	if remaining_bytes(provider_id, limits) <= 0:
		return "Daily download limit reached for %s." % provider_id
	var wait := seconds_until_allowed(provider_id, limits)
	if wait > 0:
		return "Please wait %d seconds before the next request." % wait
	return ""


## Seconds still to wait because of the spacing between requests (0 if none).
func seconds_until_allowed(provider_id: String, limits: Dictionary) -> int:
	var usage = _load()
	if usage == null:
		return 0  # refusal_reason() reports the damaged file.
	var last := float(_today(usage, provider_id)["last_request"])
	var wait := last + float(limits.get("min_seconds_between_requests", 0)) \
		- Time.get_unix_time_from_system()
	return maxi(0, ceili(wait))


func remaining_bytes(provider_id: String, limits: Dictionary) -> int:
	var usage = _load()
	if usage == null:
		return 0
	var allowed := int(float(limits.get("max_megabytes_per_day", 0)) * 1048576.0)
	return maxi(0, allowed - int(_today(usage, provider_id)["bytes"]))


## Call before sending. Returns false if the count could not be saved.
func record_request(provider_id: String) -> bool:
	return _add(provider_id, 1, 0)


## Call after a response arrives.
func record_bytes(provider_id: String, bytes: int) -> bool:
	return _add(provider_id, 0, bytes)


func _add(provider_id: String, requests: int, bytes: int) -> bool:
	var usage = _load()
	if usage == null:
		return false
	var entry: Dictionary = _today(usage, provider_id)
	entry["requests"] = int(entry["requests"]) + requests
	entry["bytes"] = int(entry["bytes"]) + bytes
	if requests > 0:
		entry["last_request"] = Time.get_unix_time_from_system()
	usage[provider_id] = entry
	var file := FileAccess.open(_usage_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(usage, "  "))
	return true


func _today(usage: Dictionary, provider_id: String) -> Dictionary:
	var date := Time.get_date_string_from_system(true)
	var entry = usage.get(provider_id)
	if entry is Dictionary and str(entry.get("date", "")) == date:
		return entry
	var last := 0.0
	if entry is Dictionary:
		last = float(entry.get("last_request", 0.0))
	return {"date": date, "requests": 0, "bytes": 0, "last_request": last}


## Returns the saved Dictionary, {} if none yet, or null if damaged.
func _load():
	if not FileAccess.file_exists(_usage_path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(_usage_path)) != OK:
		return null
	if not json.data is Dictionary:
		return null
	for entry in json.data.values():
		if not entry is Dictionary or not entry.has_all(["date", "requests", "bytes", "last_request"]):
			return null
	return json.data


func _is_approved(provider_id: String) -> bool:
	var file := ConfigFile.new()
	if file.load(_approvals_path) != OK:
		return false
	var value = file.get_value(provider_id, "approved", false)
	return value is bool and value
