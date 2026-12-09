extends RefCounted
## Picks the car the main game drives. vehicles/main_car.txt holds the folder name
## of an imported car. An empty or missing file means the game's own car.

const ImportedCar = preload("res://vehicles/runtime/imported_car.gd")
const CHOICE := "res://vehicles/main_car.txt"
const CARS := "res://vehicles/imported"


## Where the player's in-game choice is remembered (it beats main_car.txt).
const PICKED := "user://car_choice.txt"
## Written to PICKED when the player chooses the game's own car.
const OWN := "-"


## Every imported car that can be driven: [{"folder": name, "name": shown name}], sorted by name.
static func available() -> Array:
	var found := []
	var dir := DirAccess.open(CARS)
	if dir == null:
		return found
	for folder in dir.get_directories():
		var data_path := CARS.path_join(folder).path_join("car_data.json")
		if not FileAccess.file_exists(data_path):
			continue
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		var shown := folder
		if parsed is Dictionary and str((parsed as Dictionary).get("name", "")) != "":
			shown = str((parsed as Dictionary)["name"])
		found.append({"folder": folder, "name": shown})
	found.sort_custom(func(a, b): return str(a["name"]) < str(b["name"]))
	return found


## The folder name of the car in use ("" for the game's own car).
static func current_folder() -> String:
	var text := ""
	if FileAccess.file_exists(PICKED):
		text = FileAccess.get_file_as_string(PICKED).strip_edges()
	if text == "" and FileAccess.file_exists(CHOICE):
		text = FileAccess.get_file_as_string(CHOICE).strip_edges()
	if text == OWN:
		return ""
	return text.get_slice("\n", 0).strip_edges().trim_suffix("/").get_file()


## Remembers the player's pick. An empty folder means the game's own car.
static func select(folder: String) -> void:
	var file := FileAccess.open(PICKED, FileAccess.WRITE)
	if file != null:
		file.store_string(folder if folder != "" else OWN)


## The chosen imported car, or null to use the game's own car.
static func create() -> RigidBody3D:
	var chosen := current_folder()
	if chosen == "":
		return null
	var folder := CARS.path_join(chosen)
	if not FileAccess.file_exists(folder.path_join("car_data.json")):
		push_warning("main_car.txt names '%s', but there is no car in %s. Using the normal car." % [chosen, folder])
		return null
	var car = ImportedCar.new()
	if not car.load_car(folder) or not ResourceLoader.exists(str(car.car_data["model_path"])):
		push_warning("The car '%s' could not be loaded. Using the normal car." % chosen)
		car.free()
		return null
	return car
