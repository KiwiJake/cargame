extends RefCounted
## Saved map data, one file per cell, in the Overpass JSON format.
## A "full" cell has everything inside it. A "part" cell was only partly covered
## by a download, so it can be driven on but may be downloaded again.
## Cells inside an area imported from a map file are complete even when they have
## no file, because there is nothing in them (open sea or farmland).

const Grid = preload("res://src/streaming/cell_grid.gd")
const DEFAULT_DIR := "user://map_cache/cells_1km"
## Allows for rounding when testing whether a download covered a whole cell.
const SLACK := 0.0000001
const AREAS_FILE := "imported_areas.cfg"
## Lists the cells saved with buildings, trees and landmarks.
const DETAIL_FILE := "detail2.cfg"
## Lists the cells saved with the stop, give way and crossing points of street signs.
const SIGN_FILE := "detail3.cfg"
## Lists the cells saved with named shops, cafes and fuel stations.
const SHOP_FILE := "detail4.cfg"
## Lists the cells saved with traffic signal points.
const SIGNAL_FILE := "detail5.cfg"
## Lists the cells saved with bus stops and car parks.
const STOP_FILE := "detail6.cfg"
## Lists the cells whose bridges and tunnels were fetched whole. The main download cuts every
## way off at the edge of the area asked for, so a long tunnel arrives in pieces.
const STRUCTURE_FILE := "detail7.cfg"

var dir: String
## The WorldFrame, needed to test cells against imported areas.
var world_frame
var _files: Dictionary = {}  # Vector2i -> which file exists: "full", "part" or "none"
var _imported: Dictionary = {}  # Vector2i -> true if inside an imported area
var _areas = null  # Array of [south, west, north, east], read when first needed.
var _detail: ConfigFile  # Read when first needed.
var _sign_list: ConfigFile  # Read when first needed.
var _shop_list: ConfigFile  # Read when first needed.
var _signal_list: ConfigFile
var _stop_list: ConfigFile
var _structure_list: ConfigFile


func _init(folder := DEFAULT_DIR) -> void:
	dir = folder


func path_of(cell: Vector2i, level: String) -> String:
	return "%s/x%d_y%d_%s.json" % [dir, cell.x, cell.y, level]


## "full" if nothing is missing, "part" if some of it is, otherwise "none".
func coverage(cell: Vector2i) -> String:
	var level := _file_level(cell)
	if level != "full" and _in_imported_area(cell):
		return "full"
	return level


## True if there is a saved file to load.
func has_data(cell: Vector2i) -> bool:
	return _file_level(cell) != "none"


## False for cells saved before these details were downloaded, or imported from
## a map file (the importer reads roads and water only).
func has_detail(cell: Vector2i) -> bool:
	return _detail_list().has_section_key("cells", "%d_%d" % [cell.x, cell.y])


func _detail_list() -> ConfigFile:
	if _detail == null:
		_detail = ConfigFile.new()
		_detail.load(dir + "/" + DETAIL_FILE)  # Absent on first use.
	return _detail


## False for cells saved before street signs were added: they have no stop, give way
## or crossing points, so they are downloaded once more.
func has_signs(cell: Vector2i) -> bool:
	return _sign_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y])


func _sign_cells() -> ConfigFile:
	if _sign_list == null:
		_sign_list = ConfigFile.new()
		_sign_list.load(dir + "/" + SIGN_FILE)  # Absent on first use.
	return _sign_list


## False for cells saved before shop signs were added: they are downloaded once more.
func has_shops(cell: Vector2i) -> bool:
	# Traffic signals were added to downloads after shop names, so a square with signals has
	# shops too. This covers squares saved while the shop mark was not being written.
	return _shop_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y]) \
		or has_signals(cell)


func _shop_cells() -> ConfigFile:
	if _shop_list == null:
		_shop_list = ConfigFile.new()
		_shop_list.load(dir + "/" + SHOP_FILE)  # Absent on first use.
	return _shop_list


## False for cells saved before traffic lights were added: they are downloaded once more.
func has_signals(cell: Vector2i) -> bool:
	return _signal_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y])


func _signal_cells() -> ConfigFile:
	if _signal_list == null:
		_signal_list = ConfigFile.new()
		_signal_list.load(dir + "/" + SIGNAL_FILE)  # Absent on first use.
	return _signal_list


## False for cells saved before bus stops and car parks: they are downloaded once more.
func has_stops(cell: Vector2i) -> bool:
	return _stop_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y])


func _stop_cells() -> ConfigFile:
	if _stop_list == null:
		_stop_list = ConfigFile.new()
		_stop_list.load(dir + "/" + STOP_FILE)  # Absent on first use.
	return _stop_list


## False until the bridges and tunnels touching this cell have been fetched whole.
func has_whole_structures(cell: Vector2i) -> bool:
	return _structure_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y])


func _structure_cells() -> ConfigFile:
	if _structure_list == null:
		_structure_list = ConfigFile.new()
		_structure_list.load(dir + "/" + STRUCTURE_FILE)  # Absent on first use.
	return _structure_list


func file_of(cell: Vector2i) -> String:
	return path_of(cell, _file_level(cell))


func is_empty() -> bool:
	if not DirAccess.dir_exists_absolute(dir):
		return true
	if not _imported_areas().is_empty():
		return false
	for file_name in DirAccess.get_files_at(dir):
		if file_name.ends_with(".json"):
			return false
	return true


## Call after another CellStore has saved these cells in the same folder.
func forget(cells: Array) -> void:
	for cell in cells:
		_files.erase(cell)
	_detail = null
	_sign_list = null
	_shop_list = null
	_signal_list = null
	_stop_list = null
	_structure_list = null


## Saves a complete cell, replacing any incomplete copy.
func write_full(cell: Vector2i, data: PackedByteArray) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var path := path_of(cell, "full")
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(data)
	var error := file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temp, path) != OK:
		return false
	if FileAccess.file_exists(path_of(cell, "part")):
		DirAccess.remove_absolute(path_of(cell, "part"))
	_files[cell] = "full"
	return true


## Records that every cell in [south, west, north, east] has been imported.
func add_area(bounds: PackedFloat64Array) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var areas: Array = _imported_areas().duplicate()
	if not areas.has(bounds):
		areas.append(bounds)
	var file := ConfigFile.new()
	file.set_value("imported", "areas", areas)
	if file.save(dir + "/" + AREAS_FILE) != OK:
		return false
	_areas = areas
	_imported.clear()
	return true


func _file_level(cell: Vector2i) -> String:
	if not _files.has(cell):
		var level := "none"
		if FileAccess.file_exists(path_of(cell, "full")):
			level = "full"
		elif FileAccess.file_exists(path_of(cell, "part")):
			level = "part"
		_files[cell] = level
	return _files[cell]


func _imported_areas() -> Array:
	if _areas == null:
		_areas = []
		var file := ConfigFile.new()
		if file.load(dir + "/" + AREAS_FILE) == OK:
			var saved = file.get_value("imported", "areas", [])
			if saved is Array:
				_areas = saved
	return _areas


func _in_imported_area(cell: Vector2i) -> bool:
	if world_frame == null or _imported_areas().is_empty():
		return false
	if not _imported.has(cell):
		var found := false
		for bounds in _imported_areas():
			found = found or Grid.center_inside(cell, bounds, world_frame)
		_imported[cell] = found
	return _imported[cell]


## True if the file exists and has changed since it was last imported.
func needs_import(source: String) -> bool:
	if source == "" or not FileAccess.file_exists(source):
		return false
	var marker := dir + "/imported.txt"
	if is_empty() or not FileAccess.file_exists(marker):
		return true
	return FileAccess.get_file_as_string(marker) != str(FileAccess.get_modified_time(source))


func mark_imported(source: String) -> void:
	_write(dir + "/imported.txt", str(FileAccess.get_modified_time(source)))


## Splits an Overpass response for [south, west, north, east] into cell files.
## Returns { "cells": Array of Vector2i written, "error": String }.
func save_area(root: Dictionary, bounds: PackedFloat64Array, frame) -> Dictionary:
	var written: Array[Vector2i] = []
	var elements = root.get("elements")
	if not elements is Array:
		return {"cells": written, "error": "The map data has no 'elements' list."}
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return {"cells": written, "error": "Could not create the map folder."}

	var boxes: Array = []  # [element, south, west, north, east]
	for element in elements:
		var box := _box_of(element)
		if not box.is_empty():
			boxes.append([element, box[0], box[1], box[2], box[3]])

	var detailed := int(root.get("nz_detail", 0)) >= 2
	var with_signs := int(root.get("nz_detail", 0)) >= 3
	var with_shops := int(root.get("nz_detail", 0)) >= 4
	var with_signals := int(root.get("nz_detail", 0)) >= 5
	var with_stops := int(root.get("nz_detail", 0)) >= 6
	var cleared := false

	# The range of cells touching the area.
	var low := Vector2i.ZERO
	var high := Vector2i.ZERO
	var first := true
	for lat in [bounds[0], bounds[2]]:
		for lon in [bounds[1], bounds[3]]:
			var grid: PackedFloat64Array = frame.to_grid(lat, lon)
			var corner := Grid.cell_of(grid[0], grid[1])
			low = corner if first else low.min(corner)
			high = corner if first else high.max(corner)
			first = false

	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var cell := Vector2i(x, y)
			var need := Grid.geo_bounds(cell, frame)
			var full: bool = need[0] >= bounds[0] - SLACK and need[1] >= bounds[1] - SLACK \
				and need[2] <= bounds[2] + SLACK and need[3] <= bounds[3] + SLACK
			# Never replace a complete cell with an incomplete one.
			if not full and coverage(cell) == "full":
				continue
			# Nor swap saved details for older data without them.
			if not detailed and has_detail(cell):
				continue
			if not with_signs and has_signs(cell):
				continue
			if not with_shops and has_shops(cell):
				continue
			if not with_signals and has_signals(cell):
				continue
			if not with_stops and has_stops(cell):
				continue
			var inside: Array = []
			for item in boxes:
				if item[3] >= need[0] and item[1] <= need[2] \
						and item[4] >= need[1] and item[2] <= need[3]:
					inside.append(item[0])
			if not full:
				if inside.is_empty():
					continue
				if coverage(cell) == "part":
					inside = _merged(path_of(cell, "part"), inside)
			var level := "full" if full else "part"
			var text := JSON.stringify({"osm3s": root.get("osm3s", {}), "elements": inside})
			if not _write(path_of(cell, level), text):
				return {"cells": written, "error": "Could not save the map to disk."}
			if full and FileAccess.file_exists(path_of(cell, "part")):
				DirAccess.remove_absolute(path_of(cell, "part"))
			_files[cell] = level
			written.append(cell)
			# The new file holds ways cut off at the edge of this download.
			if _structure_cells().has_section_key("cells", "%d_%d" % [cell.x, cell.y]):
				_structure_cells().erase_section_key("cells", "%d_%d" % [cell.x, cell.y])
				cleared = true
			if full and detailed:
				_detail_list().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
			if full and with_signs:
				_sign_cells().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
			if full and with_shops:
				_shop_cells().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
			if full and with_signals:
				_signal_cells().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
			if full and with_stops:
				_stop_cells().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
	if detailed and _detail_list().save(dir + "/" + DETAIL_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	if with_signs and _sign_cells().save(dir + "/" + SIGN_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	if with_shops and _shop_cells().save(dir + "/" + SHOP_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	if with_signals and _signal_cells().save(dir + "/" + SIGNAL_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	if with_stops and _stop_cells().save(dir + "/" + STOP_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	if cleared and _structure_cells().save(dir + "/" + STRUCTURE_FILE) != OK:
		return {"cells": written, "error": "Could not save the map to disk."}
	return {"cells": written, "error": ""}


## Puts bridges and tunnels fetched whole (an Overpass response with their full geometry) into
## the cells they cross, in place of the copies cut off at the edge of an earlier download.
## "asked" are the cells the request covered: those with a saved file are marked as done.
## Returns {"cells": the cells whose file changed, "error": ""}.
func repair_structures(root: Dictionary, asked: Array, frame) -> Dictionary:
	var changed: Array[Vector2i] = []
	var elements = root.get("elements")
	if not elements is Array:
		return {"cells": changed, "error": "The map data has no 'elements' list."}
	var wanted: Dictionary = {}  # Vector2i -> Array of elements
	for element in elements:
		var box := _box_of(element)
		if box.is_empty():
			continue
		var low := Vector2i.ZERO
		var high := Vector2i.ZERO
		var first := true
		for lat in [box[0], box[2]]:
			for lon in [box[1], box[3]]:
				var grid: PackedFloat64Array = frame.to_grid(lat, lon)
				var corner := Grid.cell_of(grid[0], grid[1])
				low = corner if first else low.min(corner)
				high = corner if first else high.max(corner)
				first = false
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				var cell := Vector2i(x, y)
				var need := Grid.geo_bounds(cell, frame)
				if box[2] >= need[0] and box[0] <= need[2] and box[3] >= need[1] \
						and box[1] <= need[3] and _file_level(cell) != "none":
					if not wanted.has(cell):
						wanted[cell] = []
					wanted[cell].append(element)
	for cell in wanted:
		var path := file_of(cell)
		var old = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not old is Dictionary or not old.get("elements") is Array:
			continue
		var by_key: Dictionary = {}
		for element in old["elements"]:
			by_key[_key_of(element)] = element
		var differs := false
		for element in wanted[cell]:
			var key := _key_of(element)
			if not by_key.has(key) or JSON.stringify(by_key[key].get("geometry")) \
					!= JSON.stringify(element.get("geometry")):
				differs = true
			by_key[key] = element
		if differs:
			var text := JSON.stringify({"osm3s": old.get("osm3s", {}), "elements": by_key.values()})
			if not _write(path, text):
				return {"cells": changed, "error": "Could not save the map to disk."}
			changed.append(cell)
	for cell in asked:
		if _file_level(cell) != "none":
			_structure_cells().set_value("cells", "%d_%d" % [cell.x, cell.y], true)
	if _structure_cells().save(dir + "/" + STRUCTURE_FILE) != OK:
		return {"cells": changed, "error": "Could not save the map to disk."}
	return {"cells": changed, "error": ""}


## Cells lacking roads or details in the square block around the car, or else in the first
## such block ahead of it. "forward" is the car's direction on the grid.
func cells_to_download(center: Vector2i, forward: Vector2, block: int) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var half := floori(block / 2.0)
	for step in [0, 2, 4]:
		var middle := center + Vector2i((forward * float(step)).round())
		for x in range(middle.x - half, middle.x + half + 1):
			for y in range(middle.y - half, middle.y + half + 1):
				if coverage(Vector2i(x, y)) != "full" or not has_detail(Vector2i(x, y)) \
						or not has_signs(Vector2i(x, y)) or not has_signals(Vector2i(x, y)):
					found.append(Vector2i(x, y))
		if not found.is_empty():
			break
	return found


## [south, west, north, east] of an element's points, or empty if it has none.
## Elements are ways (with "geometry"), single points and multi-part relations.
func _box_of(element) -> PackedFloat64Array:
	if not element is Dictionary:
		return PackedFloat64Array()
	var points: Array = [element]
	if element.get("geometry") is Array:
		points = element["geometry"]
	elif element.get("members") is Array:
		points = []
		for member in element["members"]:
			if member is Dictionary and member.get("geometry") is Array:
				points.append_array(member["geometry"])
	var box := PackedFloat64Array([INF, INF, -INF, -INF])
	for point in points:
		if point is Dictionary and point.has("lat") and point.has("lon"):
			box[0] = minf(box[0], float(point["lat"]))
			box[1] = minf(box[1], float(point["lon"]))
			box[2] = maxf(box[2], float(point["lat"]))
			box[3] = maxf(box[3], float(point["lon"]))
	if box[0] > box[2]:
		return PackedFloat64Array()
	return box


## Nodes, ways and relations are numbered separately.
func _key_of(element: Dictionary) -> String:
	return "%s %d" % [element.get("type", "way"), int(element.get("id", 0))]


## Combines an existing file's elements with newer ones (newer wins by id).
func _merged(path: String, newer: Array) -> Array:
	var by_id: Dictionary = {}
	var old = JSON.parse_string(FileAccess.get_file_as_string(path))
	if old is Dictionary and old.get("elements") is Array:
		for element in old["elements"]:
			by_id[_key_of(element)] = element
	for element in newer:
		by_id[_key_of(element)] = element
	return by_id.values()


## Writes through a temporary file so a good file is never left half-written.
func _write(path: String, text: String) -> bool:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	var error := file.get_error()
	file.close()
	if error != OK:
		return false
	return DirAccess.rename_absolute(temp, path) == OK
