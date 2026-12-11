extends CanvasLayer
## Esc pauses the game. This menu keeps working while everything else is paused.

const AerialPhotos = preload("res://src/imagery/aerial_photos.gd")
const SoundSettings = preload("res://src/audio/sound_settings.gd")
const Places = preload("res://src/map/places.gd")
const SavedPlaces = preload("res://src/save/saved_places.gd")
const MenuTheme = preload("res://src/view/menu_theme.gd")
const CarChoice = preload("res://vehicles/runtime/car_choice.gd")
const ForceFeedback = preload("res://src/input/force_feedback.gd")

signal reset_pressed
signal car_chosen(folder: String)
signal map_data_pressed
signal download_area_pressed
signal automatic_changed(enabled: bool)
signal photos_changed(enabled: bool)
signal photo_key_changed(text: String)
signal travel_requested(label: String, lat: float, lon: float, heading: Vector2)
signal save_place_requested(label: String)

## Every control, in groups. Each row: [keys shown as key caps, what it does].
const CONTROL_GROUPS := [
	["Driving", [
		[["W", "Up"], "Accelerate"],
		[["S", "Down"], "Brake, then reverse"],
		[["A", "D"], "Steer left / right (the arrow keys work too)"],
		[["Space"], "Handbrake (locks the rear wheels: use it to start a drift)"],
		[["Shift"], "Clutch kick: hold, rev the engine, let go to spin the rear tyres"],
		[["H"], "Horn"],
		[["Q", "E"], "Left / right indicator (on foot, E opens and shuts a house door)"],
		[["Z"], "Hazard lights"],
		[["C"], "Windows down / up (with the window down you hear the radio outside, fading as you walk away)"],
		[["K"], "Headlights: automatic / on / off"],
		[["R"], "Reset the car"],
		[["V"], "Change camera view"],
		[["Right mouse"], "Hold and move to look around"],
	]],
	["Controller (PS4)", [
		[["R2"], "Accelerate (press harder for more power)"],
		[["L2"], "Brake, then reverse"],
		[["Left stick"], "Steer, and walk on foot"],
		[["Right stick"], "Look around"],
		[["Square"], "Handbrake"],
		[["L3 (press left stick)"], "Clutch kick"],
		[["Circle"], "Horn"],
		[["Triangle"], "Get into / out of the car"],
		[["Cross"], "Jump (on foot)"],
		[["L3"], "Run (on foot): press the left stick"],
		[["L1", "R1"], "Left / right indicator (on foot, L1 opens and shuts a house door)"],
		[["Share"], "Windows down / up"],
		[["D-pad up"], "Headlights: automatic / on / off"],
		[["D-pad down"], "Radio on / off"],
		[["D-pad left", "right"], "Previous / next song"],
		[["R3", "Touchpad"], "Change camera view"],
		[["Options"], "Pause and this menu"],
	]],
	["Radio", [
		[["O"], "Radio on / off"],
		[["U", "I"], "Previous / next song"],
		[["-", "="], "Volume down / up"],
		[["/"], "Switch between music files and live NZ stations"],
		[["X"], "Open the music folder (your own live stations on live radio)"],
	]],
	["On foot", [
		[["F"], "Get into / out of the car. Use the right-hand door to drive"],
		[["W", "A", "S", "D"], "Walk"],
		[["Shift"], "Run"],
		[["Space"], "Jump"],
		[["Mouse"], "Look around"],
	]],
	["World and time", [
		[["T"], "Time of day: stopped / slow / fast"],
		[["Y"], "Skip 3 hours"],
		[["G"], "Weather: automatic / hold one kind"],
		[["J"], "Skip to the next season"],
		[["N"], "GPS: dashboard / large / off"],
		[["B"], "Save this spot for fast travel"],
		[["P"], "Fast travel (saved places and towns)"],
		[["M"], "Turn the building ahead into the Maple Place house"],
		[["Shift", "M"], "Turn the building ahead into the Slattery pub"],
	]],
	["Game", [
		[["Esc"], "Pause and this menu"],
		[["F3"], "Statistics"],
		[["F9"], "Download the railways (free; Shift+F9 fetches everything again)"],
		[["F10"], "Rebuild the railways from saved files (no internet)"],
		[["F11"], "Full screen"],
		[["L"], "Mark a lag spike in the lag log"],
	]],
]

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
var _tabs: TabContainer
var _travel_page: Control
var _saved_list: VBoxContainer
var _place_name: LineEdit
var _position_box: LineEdit
var _travel_note: Label
var _save_button: Button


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
	panel.theme = MenuTheme.make()
	middle.add_child(panel)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(700, 0)
	panel.add_child(outer)
	var title := Label.new()
	title.text = "NZ DRIVING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", MenuTheme.GOLD)
	outer.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Paused"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", MenuTheme.DIM)
	outer.add_child(subtitle)
	var tabs := TabContainer.new()
	tabs.focus_mode = Control.FOCUS_NONE
	outer.add_child(tabs)
	var box := VBoxContainer.new()
	box.name = "Game"
	tabs.add_child(box)
	_add_cars_tab(tabs)
	_add_sound_tab(tabs)
	_add_travel_tab(tabs)
	_add_controls_tab(tabs)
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


## The Travel tab: save this spot, go back to saved places, type a position, or jump to
## a town. The map there downloads the first time.
func _add_travel_tab(tabs: TabContainer) -> void:
	_tabs = tabs
	var scroll := ScrollContainer.new()
	scroll.name = "Travel"
	scroll.custom_minimum_size = Vector2(0, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	_travel_page = scroll
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)

	_heading(page, "Save where you are")
	var save_row := HBoxContainer.new()
	page.add_child(save_row)
	_place_name = LineEdit.new()
	_place_name.placeholder_text = "Name (or leave empty to use the street name)"
	_place_name.max_length = 40
	_place_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_place_name.text_submitted.connect(func(_text: String) -> void: _on_save_place())
	save_row.add_child(_place_name)
	_save_button = _button(save_row, "Save", _on_save_place)

	_heading(page, "My places")
	_saved_list = VBoxContainer.new()
	page.add_child(_saved_list)

	_heading(page, "Go to a GPS position")
	var go_row := HBoxContainer.new()
	page.add_child(go_row)
	_position_box = LineEdit.new()
	_position_box.placeholder_text = "-43.31136, 172.57934"
	_position_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_position_box.text_submitted.connect(func(_text: String) -> void: _on_go_to_position())
	go_row.add_child(_position_box)
	_button(go_row, "Go", _on_go_to_position)
	_travel_note = Label.new()
	_travel_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_travel_note)

	_heading(page, "Towns")
	var note := Label.new()
	note.text = "The first visit downloads the map (free), so it takes a moment."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.modulate = Color(1, 1, 1, 0.7)
	page.add_child(note)
	for place in Places.PLACES:
		var label: String = place[0]
		var lat: float = place[1]
		var lon: float = place[2]
		_button(page, label, func() -> void: _go(label, lat, lon, Vector2.ZERO))
	show_saved_places()


func _heading(page: Node, text: String) -> void:
	page.add_child(HSeparator.new())
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", MenuTheme.GOLD)
	label.add_theme_font_size_override("font_size", 19)
	page.add_child(label)


## The Controls tab: every key, in groups, each drawn as key caps beside what it does.
func _add_controls_tab(tabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Controls"
	scroll.custom_minimum_size = Vector2(0, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	for group: Array in CONTROL_GROUPS:
		var title := Label.new()
		title.text = str(group[0]).to_upper()
		title.add_theme_color_override("font_color", MenuTheme.GOLD)
		title.add_theme_font_size_override("font_size", 16)
		page.add_child(title)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", MenuTheme.box(MenuTheme.CARD, 12, Color(0, 0, 0, 0), 0, Vector2(14, 10)))
		page.add_child(card)
		var rows := GridContainer.new()
		rows.columns = 2
		rows.add_theme_constant_override("h_separation", 18)
		rows.add_theme_constant_override("v_separation", 8)
		card.add_child(rows)
		for entry: Array in group[1]:
			var caps := HBoxContainer.new()
			caps.custom_minimum_size = Vector2(230, 0)
			caps.add_theme_constant_override("separation", 6)
			rows.add_child(caps)
			for key_name: String in entry[0]:
				caps.add_child(_key_cap(key_name))
			var what := Label.new()
			what.text = str(entry[1])
			what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			what.custom_minimum_size = Vector2(330, 0)
			rows.add_child(what)


## One key on a keyboard: a small rounded square with a lighter top edge.
func _key_cap(text: String) -> Control:
	var cap := PanelContainer.new()
	var style := MenuTheme.box(Color(0.2, 0.215, 0.26), 6, Color(0.36, 0.38, 0.45), 1, Vector2(10, 3))
	style.border_width_bottom = 3
	cap.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color.WHITE)
	cap.add_child(label)
	return cap


## Rebuilds the list of the player's places, and says "note" under the position box.
func show_saved_places(note := "") -> void:
	for row in _saved_list.get_children():
		_saved_list.remove_child(row)
		row.queue_free()
	_travel_note.text = note
	var places: Array = SavedPlaces.read()
	if places.is_empty():
		var empty := Label.new()
		empty.text = "None yet. Press B while driving to save a spot."
		empty.modulate = Color(1, 1, 1, 0.7)
		_saved_list.add_child(empty)
	for i in places.size():
		var entry: Dictionary = places[i]
		var row := HBoxContainer.new()
		_saved_list.add_child(row)
		var label := str(entry["name"])
		var lat := float(entry["lat"])
		var lon := float(entry["lon"])
		var heading := Vector2(float(entry.get("heading_x", 0.0)),
			float(entry.get("heading_z", 0.0)))
		var go := _button(row, label, func() -> void: _go(label, lat, lon, heading))
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.disabled = not driving
		var delete := _button(row, "Delete", func() -> void: pass)
		# Two presses, so that one slip does not lose a place.
		var index: int = i
		delete.pressed.connect(func() -> void:
			if delete.text == "Delete":
				delete.text = "Sure?"
			else:
				SavedPlaces.remove(index)
				show_saved_places.call_deferred("Deleted %s." % label))


## Opens the menu straight at the Travel tab.
func open_travel() -> void:
	open()
	_tabs.current_tab = _tabs.get_tab_idx_from_control(_travel_page)


func _go(label: String, lat: float, lon: float, heading: Vector2) -> void:
	if not driving:
		_travel_note.text = "Start driving first."
		return
	close()
	travel_requested.emit(label, lat, lon, heading)


func _on_save_place() -> void:
	if not driving:
		_travel_note.text = "Start driving first."
		return
	save_place_requested.emit(_place_name.text.strip_edges())
	_place_name.text = ""
	_place_name.release_focus()


func _on_go_to_position() -> void:
	var found: Array = SavedPlaces.parse_position(_position_box.text)
	if found.is_empty():
		_travel_note.text = "Type latitude then longitude in New Zealand, like -43.31136, 172.57934."
		return
	_position_box.release_focus()
	_go("%.5f, %.5f" % [found[0], found[1]], found[0], found[1], Vector2.ZERO)


## The Sound tab: one slider for each kind of sound, remembered between games.
## One button for each car in vehicles/imported, plus the game's own car. Picking one puts you in
## that car at your current spot, and the game remembers the choice.
func _add_cars_tab(tabs: TabContainer) -> void:
	var page := VBoxContainer.new()
	page.name = "Cars"
	tabs.add_child(page)
	_heading(page, "Choose your car")
	var current := CarChoice.current_folder()
	var options := [{"folder": "", "name": "Standard car"}]
	options.append_array(CarChoice.available())
	for option: Dictionary in options:
		var folder := str(option["folder"])
		var label := str(option["name"])
		if folder == current:
			label += "   (driving now)"
		_button(page, label, _on_car_picked.bind(folder))

	_heading(page, "Controller vibration (road feel)")
	ForceFeedback.load_settings()
	for row_info in ForceFeedback.SLIDERS:
		_add_vibration_slider(page, row_info)
	var note := Label.new()
	note.text = "Works like the force feedback settings of a racing sim, but through the pad's\ntwo motors (Godot cannot drive a steering wheel motor). Saved on this PC."
	note.modulate = Color(1, 1, 1, 0.7)
	page.add_child(note)


func _add_vibration_slider(page: Control, info: Dictionary) -> void:
	var key: String = info["key"]
	var top: float = info["max"]
	var unit: String = info["unit"]
	var row := HBoxContainer.new()
	page.add_child(row)
	var label := Label.new()
	label.text = info["label"]
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = top
	slider.step = info["step"]
	slider.value = ForceFeedback.settings[key]
	slider.custom_minimum_size = Vector2(200, 24)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	row.add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size = Vector2(70, 0)
	shown.text = _vibration_text(slider.value, unit)
	row.add_child(shown)
	slider.value_changed.connect(func(value: float) -> void:
		ForceFeedback.set_value(key, value)
		shown.text = _vibration_text(value, unit))
	slider.drag_ended.connect(func(_changed: bool) -> void: ForceFeedback.save())


func _vibration_text(value: float, unit: String) -> String:
	if unit == "km/h":
		return "%d km/h" % roundi(value)
	return "%d%%" % roundi(value * 100.0)


func _on_car_picked(folder: String) -> void:
	close()
	car_chosen.emit(folder)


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
	_save_button.disabled = not driving
	show_saved_places()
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
	_place_name.release_focus()
	_position_box.release_focus()
	visible = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_before


func _unhandled_input(event: InputEvent) -> void:
	# The controller's Options button pauses, just like Esc.
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_ESCAPE:
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_P and driving:
		if visible:
			close()
		else:
			open_travel()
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
