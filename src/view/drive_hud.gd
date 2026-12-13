extends CanvasLayer
## Shown while driving: speedometer, street name, map notices and F3 statistics.

const Speedometer = preload("res://src/view/speedometer.gd")

var _speedometer
var _info: Label


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_info = Label.new()
	panel.add_child(_info)
	# The panel shrinks again when a notice disappears.
	_info.minimum_size_changed.connect(panel.reset_size, CONNECT_DEFERRED)
	_speedometer = Speedometer.new()
	_speedometer.custom_minimum_size = Vector2(250, 250)
	_speedometer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speedometer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT,
		Control.PRESET_MODE_MINSIZE, 16)
	_speedometer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_speedometer)


func show_state(car, road_name: String, notice := "", stats := "", _credit := "") -> void:
	# A car with working dials of its own needs no dial on the screen.
	var own_dash: bool = car.has_method("has_own_dash") and car.has_own_dash()
	_speedometer.visible = not own_dash
	if not own_dash:
		_speedometer.show_values(car.speed_kmh(), "R" if car.gearbox.reverse else "D",
			car.input_handbrake)
	var street := road_name
	if car.surface_name() == "grass":
		street += "  (on grass)"
	var lines := PackedStringArray()
	for line in [street.strip_edges(), notice, stats]:
		if line != "":
			lines.append(line)
	# The slope under the car, so a road that is too steep can be reported in numbers.
	var heading: Vector3 = -car.global_transform.basis.z
	var run := Vector2(heading.x, heading.z).length()
	if run > 0.01 and absf(heading.y) / run > 0.04:
		lines.append("Slope %d%%" % roundi(absf(heading.y) / run * 100.0))
	if own_dash and car.input_handbrake:
		lines.append("HANDBRAKE")
	lines.append("Esc: menu and controls")
	_info.text = "\n".join(lines)
