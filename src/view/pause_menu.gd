extends CanvasLayer
## Esc pauses the game. This menu keeps working while everything else is paused.

const AerialPhotos = preload("res://src/imagery/aerial_photos.gd")
const SoundSettings = preload("res://src/audio/sound_settings.gd")
const Places = preload("res://src/map/places.gd")

signal reset_pressed
signal map_data_pressed
signal download_area_pressed
signal automatic_changed(enabled: bool)
signal photos_changed(enabled: bool)
signal photo_key_changed(text: String)
signal travel_requested(label: String, lat: float, lon: float)

const CONTROLS := """W   accelerate
S   brake, then reverse
A / D   steer
Space   handbrake
R   reset car
T   time of day: stopped / slow / fast
Y   skip 3 hours
G   weather: clear / overcast / rain
Hold right mouse   look around (driving)
F   get out of / into the car
V   change camera view
N   GPS: dashboard / large / off
H   horn
Q / E   left / right indicator (Z hazards)
K   headlights: automatic / on / off
On foot: W A S D walk, Shift run,
Space jump, mouse looks around
F3   statistics
F11   full screen
Esc   pause"""

const CREDITS := """Credits
© OpenStreetMap contributors (ODbL), openstreetmap.org/copyright
Terrain: LINZ, USGS, NOAA (Terrain Tiles, AWS Open Data)
Aerial photos: LINZ CC BY 4.0 © Imagery Basemap contributors
Engine: Godot (MIT licence)"""

## Set by the main scene so the car buttons only work while driving.
var driving := false
var _reset: Button
var _download_area: Button
var _automatic: CheckButton
var _photos: CheckButton
var _photo_key: LineEdit


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(middle)
	var panel := PanelContainer.new()
	middle.add_child(panel)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(520, 0)
	panel.add_child(outer)
	var title := Label.new()
	title.text = "Paused"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)
	var tabs := TabContainer.new()
	tabs.focus_mode = Control.FOCUS_NONE
	outer.add_child(tabs)
	var box := VBoxContainer.new()
	box.name = "Game"
	tabs.add_child(box)
	_add_sound_tab(tabs)
	_add_travel_tab(tabs)
	var controls_tab := VBoxContainer.new()
	controls_tab.name = "Controls"
	tabs.add_child(controls_tab)
	var controls_text := Label.new()
	controls_text.text = CONTROLS
	controls_tab.add_child(controls_text)
	var credits_tab := VBoxContainer.new()
	credits_tab.name = "Credits"
	tabs.add_child(credits_tab)
	_button(box, "Resume (Esc)", close)
	_reset = _button(box, "Reset car", _on_reset)
	_download_area = _button(box, "Download buildings, roads and hills around me (free)", _on_download_area)
	_automatic = CheckButton.new()
	_automatic.text = "Download map and hills automatically"
	_automatic.focus_mode = Control.FOCUS_NONE
	_automatic.button_pressed = true
	_automatic.toggled.connect(func(on: bool) -> void: automatic_changed.emit(on))
	box.add_child(_automatic)
	_photos = CheckButton.new()
	_photos.text = "Aerial photos on ground and roofs"
	_photos.focus_mode = Control.FOCUS_NONE
	_photos.button_pressed = true
	_photos.toggled.connect(func(on: bool) -> void: photos_changed.emit(on))
	box.add_child(_photos)
	_photo_key = LineEdit.new()
	_photo_key.secret = true
	_photo_key.text_changed.connect(func(text: String) -> void: photo_key_changed.emit(text))
	_photo_key.text_submitted.connect(func(_text: String) -> void: _photo_key.release_focus())
	box.add_child(_photo_key)
	var links := HBoxContainer.new()
	box.add_child(links)
	_button(links, "Get a free LINZ key",
		func() -> void: OS.shell_open(AerialPhotos.KEY_PAGE))
	_button(links, "Photo credits",
		func() -> void: OS.shell_open(AerialPhotos.CREDIT_PAGE))
	_button(box, "Map data and licences", _on_map_data)
	_button(box, "Quit game", func() -> void: get_tree().quit())
	# Credits live here, not on the driving screen.
	var credits := Label.new()
	credits.text = CREDITS
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credits_tab.add_child(credits)


## The Travel tab: jump to a town. The map there downloads the first time.
func _add_travel_tab(tabs: TabContainer) -> void:
	var page := VBoxContainer.new()
	page.name = "Travel"
	tabs.add_child(page)
	var note := Label.new()
	note.text = "Pick a place. The first visit downloads its map (free), so it takes a moment."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(note)
	for place in Places.PLACES:
		var label: String = place[0]
		var lat: float = place[1]
		var lon: float = place[2]
		_button(page, label, func() -> void:
			close()
			travel_requested.emit(label, lat, lon))


## The Sound tab: one slider for each kind of sound, remembered between games.
func _add_sound_tab(tabs: TabContainer) -> void:
	var page := VBoxContainer.new()
	page.name = "Sound"
	tabs.add_child(page)
	for channel in SoundSettings.CHANNELS:
		var row := HBoxContainer.new()
		page.add_child(row)
		var label := Label.new()
		label.text = SoundSettings.CHANNELS[channel]
		label.custom_minimum_size = Vector2(190, 0)
		row.add_child(label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = SoundSettings.MAX_LEVEL
		slider.step = 0.05
		slider.value = SoundSettings.level(channel)
		slider.custom_minimum_size = Vector2(200, 24)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.focus_mode = Control.FOCUS_NONE
		row.add_child(slider)
		var shown := Label.new()
		shown.custom_minimum_size = Vector2(48, 0)
		shown.text = "%d%%" % roundi(slider.value * 100.0)
		row.add_child(shown)
		slider.value_changed.connect(func(value: float) -> void:
			SoundSettings.set_level(channel, value)
			shown.text = "%d%%" % roundi(value * 100.0))
		slider.drag_ended.connect(func(_changed: bool) -> void: SoundSettings.save())
	var note := Label.new()
	note.text = "100% is the normal loudness. Settings are saved on this PC."
	note.modulate = Color(1, 1, 1, 0.7)
	page.add_child(note)


## What the mouse was doing before the menu opened (captured while walking).
var _mouse_before := Input.MOUSE_MODE_VISIBLE


func open() -> void:
	_reset.disabled = not driving
	_download_area.disabled = not driving
	visible = true
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


## Shows the saved choices.
func show_download_settings(automatic: bool) -> void:
	_automatic.set_pressed_no_signal(automatic)


## Shows the saved photo choices. The key itself is never shown.
func show_photo_settings(enabled: bool, has_key: bool) -> void:
	_photos.set_pressed_no_signal(enabled)
	_photo_key.placeholder_text = "Key saved (paste a new one to replace)" if has_key \
		else "Paste your LINZ Basemaps key here"


func close() -> void:
	SoundSettings.save()
	_photo_key.release_focus()
	visible = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_before


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_ESCAPE:
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_F11:
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full
			else DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().set_input_as_handled()


func _on_reset() -> void:
	close()
	reset_pressed.emit()


func _on_download_area() -> void:
	close()
	download_area_pressed.emit()


func _on_map_data() -> void:
	close()
	map_data_pressed.emit()


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
