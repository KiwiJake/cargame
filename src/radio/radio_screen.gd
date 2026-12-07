extends Node3D
## The car stereo in the dashboard. The coupe has a recess for it in the middle of the
## dashboard (the model's parts named NZX_radio and NZX_radio_*); this puts the stereo's
## faceplate in front of that recess and hides the model's plain placeholder screen and
## knobs. In a car without that recess it hangs on a small stand at the middle of the
## dashboard instead. The same picture can also be shown large in the corner (C).
## Add as a child of the car, then call build().

const Display = preload("res://src/radio/radio_display.gd")

## The faceplate, in metres: the same shape as the picture.
const PLATE_WIDTH := 0.262
const PLATE_HEIGHT := PLATE_WIDTH * 300.0 / 1024.0
## Parts of the model's placeholder radio that the real stereo replaces.
const HIDE_PARTS: Array[String] = ["NZX_radio_screen", "NZX_radio_knob_a", "NZX_radio_knob_b"]
## Without the recess: measured from the driver's eyes, like the GPS (see gps_unit.gd).
const FALLBACK_FROM_EYES := Vector3(-0.68, -0.22, -0.84)
const REFRESH := 0.5

## Kept when the car is reset: whether the large picture is showing.
static var large_on := false

var _view: SubViewport
var _display
var _large: CanvasLayer
var _wait := 0.0


func build(eye: Vector3, radio: Node, car: Node3D = null) -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(Display.SIZE)
	_view.disable_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	_display = Display.new()
	_display.radio = radio
	_view.add_child(_display)
	radio.changed.connect(_refresh)

	var mounted := _mount_in_recess(car)
	if not mounted:
		position = eye + FALLBACK_FROM_EYES
		rotation = Vector3(-0.04, 0.3, 0.0)
	_add_faceplate(not mounted)

	_large = CanvasLayer.new()
	add_child(_large)
	var picture := TextureRect.new()
	picture.texture = _view.get_texture()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.custom_minimum_size = Display.SIZE * 0.6
	picture.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT,
		Control.PRESET_MODE_MINSIZE, 16)
	_large.add_child(picture)
	_large.visible = large_on
	_refresh()


## Puts this node at the front of the model's radio recess, facing the driver. Returns false
## if the car has no such part.
func _mount_in_recess(car: Node3D) -> bool:
	if car == null:
		return false
	var body := car.find_child("NZX_radio", true, false) as MeshInstance3D
	if body == null or body.mesh == null:
		return false
	for part_name in HIDE_PARTS:
		var part := car.find_child(part_name, true, false) as Node3D
		if part != null:
			part.visible = false
	# The part's vertices carry their own positions, so the middle of the radio is the middle
	# of its box, and its front is the side facing the driver (the model's -Z).
	var box: AABB = body.mesh.get_aabb()
	var middle := box.get_center()
	var to_car: Transform3D = car.global_transform.affine_inverse() * body.global_transform
	var front: Vector3 = to_car * Vector3(middle.x, middle.y, box.position.z - 0.004)
	var facing: Vector3 = (to_car.basis * Vector3(0.0, 0.0, -1.0)).normalized()
	transform = Transform3D(Basis.looking_at(-facing, Vector3.UP), front)
	return true


func _add_faceplate(with_stand: bool) -> void:
	var plate := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(PLATE_WIDTH, PLATE_HEIGHT)
	plate.mesh = quad
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = _view.get_texture()
	plate.material_override = glass
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plate)
	if with_stand:
		var plastic := StandardMaterial3D.new()
		plastic.albedo_color = Color(0.03, 0.03, 0.035)
		plastic.roughness = 0.5
		_box(Vector3(PLATE_WIDTH + 0.01, PLATE_HEIGHT + 0.01, 0.03), Vector3(0, 0, -0.016), plastic)
		_box(Vector3(0.03, 0.1, 0.012), Vector3(0, -PLATE_HEIGHT * 0.5 - 0.05, -0.03), plastic)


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
