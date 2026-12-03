extends RefCounted
## Picks the car the main game drives. vehicles/main_car.txt holds the folder name
## of an imported car. An empty or missing file means the game's own car.

const ImportedCar = preload("res://vehicles/runtime/imported_car.gd")
const CHOICE := "res://vehicles/main_car.txt"
const CARS := "res://vehicles/imported"


## The chosen imported car, or null to use the game's own car.
static func create() -> RigidBody3D:
	if not FileAccess.file_exists(CHOICE):
		return null
	var text := FileAccess.get_file_as_string(CHOICE).strip_edges()
	if text == "":
		return null
	# Only the first line counts. A pasted folder path works too.
	var chosen := text.get_slice("\n", 0).strip_edges().trim_suffix("/").get_file()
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
