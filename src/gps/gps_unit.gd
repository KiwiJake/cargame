extends Node3D
## A GPS on top of the dashboard. The same picture can also be shown large in the
## corner of the screen. N cycles: dashboard only, dashboard and large, GPS off.
## Add as a child of the car, then call build().

const GpsMap = preload("res://src/gps/gps_map.gd")

const SCREEN := Vector2(0.23, 0.14375)  # Metres; the same shape as the picture.
## Redrawing the map costs a visible hitch, so it is done 5 times a second, not 10.
const UPDATE_EVERY := 0.2
## Where it sits, measured from the driver's eyes: ahead, lower and towards the middle.
const FROM_EYES := Vector3(-0.375, -0.18, -0.82)

## Kept when the car is reset.
static var mode := 0

var _view: SubViewport
var _map
var _large: CanvasLayer
var _wait := 0.0


func build(eye: Vector3) -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(GpsMap.SIZE)
	_view.disable_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	_map = GpsMap.new()
	_view.add_child(_map)

	position = eye + FROM_EYES
	# Mounted square on the dashboard, so it looks level and rectangular from the seat.
	# The small tilt is the same as the cockpit camera's (see car_camera.gd).
	rotation = Vector3(-0.04, 0.0, 0.0)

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
	_box(Vector3(SCREEN.x + 0.018, SCREEN.y + 0.018, 0.016), Vector3(0, 0, -0.008), plastic)
	# The stand, down to the dashboard.
	_box(Vector3(0.03, 0.05, 0.012), Vector3(0, -SCREEN.y * 0.5 - 0.02, -0.018), plastic)

	_large = CanvasLayer.new()
	add_child(_large)
	var picture := TextureRect.new()
	picture.texture = _view.get_texture()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.custom_minimum_size = GpsMap.SIZE
	picture.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT,
		Control.PRESET_MODE_MINSIZE, 16)
	picture.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	picture.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_large.add_child(picture)
	_apply_mode()


## Moves to the next mode and says what it is.
func cycle() -> String:
	mode = (mode + 1) % 3
	_apply_mode()
	return ["GPS: on the dashboard", "GPS: large map as well", "GPS: off"][mode]


## True when the map should be given a new position.
func due(delta: float) -> bool:
	_wait -= delta
	if _wait > 0.0 or mode == 2:
		return false
	_wait = UPDATE_EVERY
	return true


func show_position(chunks: Array, here: Vector2, forward: Vector2, speed_kmh: float,
		street: String, geo: PackedFloat64Array, north: Vector2) -> void:
	_map.show_position(chunks, here, forward, speed_kmh, street, geo, north)
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _apply_mode() -> void:
	visible = mode != 2
	_large.visible = mode == 1
	_wait = 0.0


func _box(extent: Vector3, at: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = extent
	part.mesh = shape
	part.material_override = material
	part.position = at
	add_child(part)
