extends CanvasLayer
## Map data setup panel, licences and the required data attribution.

signal download_pressed
signal reload_pressed
signal copy_query_pressed
signal open_folder_pressed
signal close_pressed
## A map file was chosen; "area" is an index into Importer.AREAS.
signal import_requested(path: String, area: int)
signal import_cancel_pressed

const Importer = preload("res://src/import/pbf_importer.gd")
const MAP_FILE_PAGE := "https://download.geofabrik.de/australia-oceania/new-zealand.html"

const LICENCE_TEXT := """DATA AND LICENCES

Map data from OpenStreetMap, © OpenStreetMap contributors.
Available under the Open Database Licence (ODbL).
https://www.openstreetmap.org/copyright

Map files may be downloaded from Geofabrik: https://download.geofabrik.de

Hills: Terrain Tiles (AWS Open Data).
New Zealand terrain data Copyright 2011 Crown copyright (c)
Land Information New Zealand and the New Zealand Government
(All rights reserved).
United States 3DEP and global GMTED2010 and SRTM terrain data
courtesy of the U.S. Geological Survey. Global ETOPO1 terrain
data U.S. National Oceanic and Atmospheric Administration.

Engine: Godot Engine (MIT licence). https://godotengine.org/license

No Google data or services are used."""

var _status: Label
var _download: Button
var _licences: PanelContainer
var _panel: PanelContainer
var _close: Button
var _reload: Button
var _area: OptionButton
var _import: Button
var _cancel: Button
var _dialog: FileDialog


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(430, 0)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "NZDriving - map data"
	box.add_child(title)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	_download = _button(box, "Download map, buildings and hills (free)", download_pressed.emit)
	_reload = _button(box, "Load saved data", reload_pressed.emit)
	_button(box, "Copy query (manual download)", copy_query_pressed.emit)
	_button(box, "Open data folder", open_folder_pressed.emit)
	var heading := Label.new()
	heading.text = "\nLarge areas, from one free map file (.osm.pbf)"
	box.add_child(heading)
	_button(box, "1. Open the map file web page", func() -> void: OS.shell_open(MAP_FILE_PAGE))
	_area = OptionButton.new()
	_area.focus_mode = Control.FOCUS_NONE
	for area in Importer.AREAS:
		_area.add_item("2. Area: %s" % area["name"])
	box.add_child(_area)
	_import = _button(box, "3. Choose the downloaded file and import", _choose_file)
	_cancel = _button(box, "Cancel import", import_cancel_pressed.emit)
	_cancel.visible = false
	_button(box, "Data licences", _toggle_licences)
	_close = _button(box, "Back to driving", close_pressed.emit)
	_close.visible = false

	_licences = PanelContainer.new()
	_licences.visible = false
	_licences.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_licences.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_licences.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_licences)
	var licence_box := VBoxContainer.new()
	_licences.add_child(licence_box)
	var licence_label := Label.new()
	licence_label.text = LICENCE_TEXT
	licence_box.add_child(licence_label)
	_button(licence_box, "Close", _toggle_licences)


func _toggle_licences() -> void:
	_licences.visible = not _licences.visible


func set_status(text: String) -> void:
	_status.text = text


func set_panel_visible(shown: bool, can_close := false) -> void:
	_panel.visible = shown
	_close.visible = can_close
	if not shown:
		_licences.visible = false


func panel_shown() -> bool:
	return _panel.visible


func set_busy(busy: bool) -> void:
	_download.disabled = busy


## While importing, only "Cancel import" changes the map.
func set_importing(importing: bool) -> void:
	_download.disabled = importing
	_reload.disabled = importing
	_area.disabled = importing
	_import.disabled = importing
	_cancel.visible = importing


func _choose_file() -> void:
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.title = "Choose the map file you downloaded"
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.use_native_dialog = true
		_dialog.filters = PackedStringArray(["*.pbf ; OpenStreetMap map file"])
		_dialog.file_selected.connect(_on_file_selected)
		add_child(_dialog)
	_dialog.popup_centered(Vector2i(900, 600))


func _on_file_selected(path: String) -> void:
	import_requested.emit(path, _area.selected)


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	# Keyboard focus off, so driving keys never press the buttons.
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
