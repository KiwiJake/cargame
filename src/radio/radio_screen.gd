extends Node3D
## The radio's screen on the dashboard, left of the GPS. The same picture can also be shown
## large in the corner of the screen (C). Add as a child of the car, then call build().

const Display = preload("res://src/radio/radio_display.gd")

const SCREEN := Vector2(0.16, 0.1)  # Metres; the same shape as the picture.
## Measured from the driver's eyes, like the GPS (see gps_unit.gd): ahead, lower, and to the
## middle of the dashboard, turned a little towards the driver.
const FROM_EYES := Vector3(-0.68, -0.22, -0.84)
const REFRESH := 0.5

## Kept when the car is reset: whether the large picture is showing.
static var large_on := false

var _view: SubViewport
var _display
var _large: CanvasLayer
var _wait := 0.0


func build(eye: Vector3, radio: Node) -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(Display.SIZE)
	_view.disable_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	_display = Display.new()
	_display.radio = radio
	_view.add_child(_display)
	radio.changed.connect(_refresh)

	position = eye + FROM_EYES
	rotation = Vector3(-0.04, 0.3, 0.0)

	var screen := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SCREEN
	screen.mesh = quad
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = _view.get_texture()
	screen.material_override = glass
	screen.position.z = 0.001
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)

	var plastic := StandardMaterial3D.new()
	plastic.albedo_color = Color(0.03, 0.03, 0.035)
	plastic.roughness = 0.5
	_box(Vector3(SCREEN.x + 0.016, SCREEN.y + 0.016, 0.016), Vector3(0, 0, -0.008), plastic)
	# The stand, down to the dashboard.
	_box(Vector3(0.025, 0.10, 0.012), Vector3(0, -SCREEN.y * 0.5 - 0.05, -0.018), plastic)

	_large = CanvasLayer.new()
	add_child(_large)
	var picture := TextureRect.new()
	picture.texture = _view.get_texture()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.custom_minimum_size = Display.SIZE
	picture.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT,
		Control.PRESET_MODE_MINSIZE, 16)
	_large.add_child(picture)
	_large.visible = large_on
	_refresh()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = REFRESH
		_refresh()


## Shows or hides the large picture and says what it did.
func toggle_large() -> String:
	large_on = not large_on
	_large.visible = large_on
	return "Radio: large screen on" if large_on else "Radio: large screen off"


func _refresh() -> void:
	if _display != null:
		_display.queue_redraw()
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _box(extent: Vector3, at: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = extent
	part.mesh = shape
	part.material_override = material
	part.position = at
	add_child(part)
