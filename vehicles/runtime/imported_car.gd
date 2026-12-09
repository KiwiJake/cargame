extends "res://src/vehicle/car.gd"
## The game's car wearing an imported model. The driving physics are the game's
## own; only the values and the appearance come from the importer.

const ImportedSpec = preload("res://vehicles/runtime/imported_spec.gd")
const ImportedVisuals = preload("res://vehicles/runtime/imported_visuals.gd")

## Folder with car_data.json and car.glb.
@export_dir var car_dir := ""
var car_data: Dictionary = {}


## Reads car_data.json. When creating the car from code, call this before place().
func load_car(folder: String) -> bool:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("car_data.json")))
	if not parsed is Dictionary:
		push_error("No readable car_data.json in " + folder)
		return false
	car_data = parsed
	car_data["model_path"] = folder.path_join(str(car_data["model"]))
	car_dir = folder
	var values := ImportedSpec.new()
	values.apply(car_data["godot_spec"])
	var dash = car_data.get("dash")
	if dash is Dictionary and (dash as Dictionary).get("engine") is Dictionary:
		values.engine = (dash as Dictionary)["engine"]
	spec = values
	return true


## True if the car has working dials, so the game need not draw one on screen.
func has_own_dash() -> bool:
	return _visuals != null and _visuals.has_method("has_dash") and _visuals.has_dash()


func _ready() -> void:
	if car_data.is_empty() and car_dir != "":
		load_car(car_dir)
	super._ready()
	if car_data.is_empty():
		return
	# Swap the game's simple shapes for the imported model.
	remove_child(_visuals)
	_visuals.queue_free()
	var imported := ImportedVisuals.new()
	imported.data = car_data
	add_child(imported)
	imported.build(spec)
	_visuals = imported
