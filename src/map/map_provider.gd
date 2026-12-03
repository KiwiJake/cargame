extends Node
## Base class for map providers. To add a source: extend this script, override
## the functions below and register it in provider_registry.gd.
## Providers never download on their own; the UI must call download().

# Emitted by subclasses, so Godot sees no use of it in this base class.
@warning_ignore("unused_signal")
signal map_loaded(data, source_description: String)
signal load_failed(message: String)
## Raw map data for an area requested with download_area().
@warning_ignore("unused_signal")
signal area_received(root: Dictionary, bounds: PackedFloat64Array)

var region: Dictionary = {}
var settings: Dictionary = {}
var budget


func provider_id() -> String:
	return ""


func is_paid() -> bool:
	return true  # Safe default: a provider must explicitly declare itself free.


func has_local_data() -> bool:
	return false


## True while a download is running.
func is_busy() -> bool:
	return false


## Seconds before another request may be sent (0 if one may be sent now).
func seconds_until_allowed() -> int:
	return 0


func load_local() -> void:
	load_failed.emit("This provider cannot load local data.")


func download() -> void:
	load_failed.emit("This provider cannot download data.")


## Downloads one area. Bounds are [south, west, north, east] in degrees.
func download_area(_bounds: PackedFloat64Array) -> void:
	load_failed.emit("This provider cannot download areas.")


## Path of the saved copy of the configured region, or "" if there is none.
func saved_file() -> String:
	return ""


## Returns { "root": Dictionary, "bounds": PackedFloat64Array, "error": String }
## for the saved copy of the configured region.
func read_saved_region() -> Dictionary:
	return {"error": "This provider has no saved region."}


## Text a user can run by hand to get the same data (optional).
func manual_query() -> String:
	return ""
