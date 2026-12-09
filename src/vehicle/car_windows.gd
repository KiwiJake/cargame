extends Node
## The car's side windows, which slide down into the doors and back up.
##
## The car models have one glass mesh for every window, so this cuts the side windows out of it
## when the car is loaded (any triangle facing sideways) and gives each side its own pane to
## slide. If a model has no side glass to cut, the windows still count as down or up (the radio
## can still be heard) but nothing moves.

## How long a window takes to go all the way down or up, in seconds.
const TRAVEL_TIME := 1.1
## A triangle whose face points this much sideways (0 to 1) belongs to a side window.
const SIDEWAYS := 0.5
## How see-through the glass is (1 would be solid black): the side and back windows are tinted
## dark, the windscreen only lightly so the road can still be seen.
const TINT_SIDE := 0.78
const TINT_OTHER := 0.2
const TINT_COLOUR := Color(0.02, 0.04, 0.045)

## True once the windows are asked to be down.
var down := false
## 0 fully up, 1 fully down.
var amount := 0.0
## Side (+1 right, -1 left) to its pane, drop distance and the pane's resting position.
var _panes := {}
var _car: Node3D
## How many side windows were cut out of the glass, and how many glass meshes were looked at.
var pane_count := 0
var glass_found := 0


## Makes the car's windows. A car whose car_data.json has "window_glass" (the glass triangles in
## the car's own space) gets its windows drawn from that. Any other car has its side windows cut
## out of its glass mesh instead. Returns how many side windows were made (0 to 2).
func build(car: Node3D) -> int:
	_car = car
	var data: Variant = car.get("car_data")
	if data is Dictionary and (data as Dictionary).get("window_nodes") is Dictionary:
		_from_nodes((data as Dictionary)["window_nodes"])
	elif data is Dictionary and (data as Dictionary).get("window_glass") is Dictionary:
		_from_data((data as Dictionary)["window_glass"])
	else:
		for node in car.find_children("*", "MeshInstance3D", true, false):
			var instance := node as MeshInstance3D
			var name_text := String(instance.name).to_lower()
			if not name_text.contains("glass") or name_text.contains("mirror") \
					or name_text.contains("inside"):
				continue
			if instance.mesh == null or instance.mesh.get_surface_count() == 0:
				continue
			glass_found += 1
			_split(instance)
	pane_count = _panes.size()
	print("Car windows: %d side windows made (%s)" % [pane_count, "from car_data.json" if glass_found == 0 else "cut from the glass mesh"])
	return pane_count


## A car model that has its own side windows as separate parts ("right" and "left" name them in
## car_data.json) just has those parts slid, sliding each straight down.
func _from_nodes(names: Dictionary) -> void:
	for group: String in names:
		var found := _car.find_child(String(names[group]), true, false)
		var instance := found as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		glass_found += 1
		var slider := _slider(TINT_SIDE, instance.mesh.get_aabb().position.y)
		instance.material_override = slider
		_panes[1.0 if group == "right" else -1.0] = {"node": instance,
			"height": instance.mesh.get_aabb().size.y, "rest": instance.position, "material": slider}


## Draws the windscreen, back window and both side windows from triangles in the car's space. The
## model's own glass is nearly invisible, so it is hidden and these tinted windows replace it.
func _from_data(glass: Dictionary) -> void:
	for node in _car.find_children("*", "MeshInstance3D", true, false):
		var name_text := String((node as MeshInstance3D).name).to_lower()
		if name_text.contains("glass") and not name_text.contains("mirror") \
				and not name_text.contains("inside"):
			(node as MeshInstance3D).visible = false
	var groups := {"front": TINT_OTHER, "rear": TINT_OTHER, "right": TINT_SIDE, "left": TINT_SIDE,
			"right_fixed": TINT_SIDE, "left_fixed": TINT_SIDE}
	for group: String in groups:
		var triangles: Array = glass.get(group, [])
		if triangles.is_empty():
			continue
		var vertices := PackedVector3Array()
		var bottom := INF
		var top := -INF
		for triangle: Array in triangles:
			for corner: Array in triangle:
				var point := Vector3(float(corner[0]), float(corner[1]), float(corner[2]))
				vertices.append(point)
				bottom = minf(bottom, point.y)
				top = maxf(top, point.y)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _tinted(null, groups[group]))
		var pane := MeshInstance3D.new()
		pane.mesh = mesh
		pane.name = "Window" + group.capitalize()
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_car.add_child(pane)
		if group == "right" or group == "left":
			var slider := _slider(groups[group], bottom)
			pane.material_override = slider
			_panes[1.0 if group == "right" else -1.0] = {"node": pane, "height": top - bottom,
				"rest": pane.position, "material": slider}


## Slides the windows down, or back up.
func toggle() -> bool:
	down = not down
	return down


func set_down(value: bool) -> void:
	down = value


## True while a window is open enough to hear through.
func is_open() -> bool:
	return amount > 0.25


func _process(delta: float) -> void:
	var target := 1.0 if down else 0.0
	if is_equal_approx(amount, target):
		return
	amount = move_toward(amount, target, delta / TRAVEL_TIME)
	apply()


## Puts the panes where "amount" says. A window goes down by its top edge sinking to the bottom
## edge (the lower part of a real window is hidden inside the door, so it looks the same).
func apply() -> void:
	var eased := smoothstep(0.0, 1.0, amount)
	for side: float in _panes:
		var pane: Dictionary = _panes[side]
		var node: MeshInstance3D = pane["node"]
		# The whole pane slides straight down into the door (the door body hides it), the way a
		# real window winds down. It keeps its shape instead of squashing.
		var drop := (float(pane["height"]) + 0.05) * eased
		node.position = Vector3(pane["rest"]) + Vector3(0.0, -drop, 0.0)
		# Whatever has sunk below the pane's resting bottom edge is cut away, as if it had gone
		# into the slot in the door. Without this the glass showed through the door's inner trim.
		(pane["material"] as ShaderMaterial).set_shader_parameter("drop", drop)
		node.visible = eased < 0.995


## Moves the sideways-facing triangles of one glass mesh into a pane for each side.
func _split(instance: MeshInstance3D) -> void:
	var to_car: Transform3D = _car.global_transform.affine_inverse() * instance.global_transform
	var rest := ArrayMesh.new()
	var sides := {1.0: ArrayMesh.new(), -1.0: ArrayMesh.new()}
	var low := {1.0: INF, -1.0: INF}
	var high := {1.0: -INF, -1.0: -INF}
	var found := {1.0: false, -1.0: false}
	var local_low := {1.0: INF, -1.0: INF}
	for surface in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			indices = arrays[Mesh.ARRAY_INDEX]
		else:
			for i in vertices.size():
				indices.append(i)
		var normals := PackedVector3Array()
		if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
			normals = arrays[Mesh.ARRAY_NORMAL]
		var uvs := PackedVector2Array()
		if arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
			uvs = arrays[Mesh.ARRAY_TEX_UV]
		var buckets := {1.0: _blank(), -1.0: _blank(), 0.0: _blank()}
		for t in range(0, indices.size() - 2, 3):
			var ia := indices[t]
			var ib := indices[t + 1]
			var ic := indices[t + 2]
			var a: Vector3 = to_car * vertices[ia]
			var b: Vector3 = to_car * vertices[ib]
			var c: Vector3 = to_car * vertices[ic]
			var face := (b - a).cross(c - a)
			var bucket := 0.0
			if face.length() > 0.00001:
				var n := face.normalized()
				var centre := (a + b + c) / 3.0
				if absf(n.x) >= SIDEWAYS and absf(centre.x) > 0.3:
					bucket = 1.0 if centre.x > 0.0 else -1.0
					low[bucket] = minf(low[bucket], minf(a.y, minf(b.y, c.y)))
					high[bucket] = maxf(high[bucket], maxf(a.y, maxf(b.y, c.y)))
					found[bucket] = true
					local_low[bucket] = minf(local_low[bucket], minf(vertices[ia].y, minf(vertices[ib].y, vertices[ic].y)))
			var target: Dictionary = buckets[bucket]
			for corner in [ia, ib, ic]:
				(target["v"] as PackedVector3Array).append(vertices[corner])
				if not normals.is_empty():
					(target["n"] as PackedVector3Array).append(normals[corner])
				if not uvs.is_empty():
					(target["u"] as PackedVector2Array).append(uvs[corner])
		var material: Material = instance.mesh.surface_get_material(surface)
		_add_surface(rest, buckets[0.0], _tinted(material, TINT_OTHER))
		_add_surface(sides[1.0], buckets[1.0], _tinted(material, TINT_SIDE))
		_add_surface(sides[-1.0], buckets[-1.0], _tinted(material, TINT_SIDE))
	if not found[1.0] and not found[-1.0]:
		instance.material_override = _tinted(instance.get_active_material(0), TINT_SIDE * 0.7)
		return
	instance.mesh = rest
	for side: float in [1.0, -1.0]:
		if not found[side] or (sides[side] as ArrayMesh).get_surface_count() == 0:
			continue
		var pane := MeshInstance3D.new()
		pane.mesh = sides[side]
		pane.name = "SideWindow" + ("R" if side > 0.0 else "L")
		var slider := _slider(TINT_SIDE, float(local_low[side]))
		pane.material_override = slider
		pane.cast_shadow = instance.cast_shadow
		instance.get_parent().add_child(pane)
		pane.transform = instance.transform
		_panes[side] = {"node": pane, "height": float(high[side] - low[side]), "rest": pane.position,
			"material": slider}


## A dark, glossy copy of a glass material. "darkness" is how little light gets through.
static func _tinted(material: Material, darkness: float) -> StandardMaterial3D:
	var tinted: StandardMaterial3D
	if material is StandardMaterial3D:
		tinted = (material as StandardMaterial3D).duplicate() as StandardMaterial3D
	else:
		tinted = StandardMaterial3D.new()
	tinted.albedo_texture = null
	tinted.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tinted.albedo_color = Color(TINT_COLOUR.r, TINT_COLOUR.g, TINT_COLOUR.b, darkness)
	tinted.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Plain dark tint with no shine at all. Any shine showed the sun as a bright dot that slid
	# across the glass as the car turned, and a milky haze from the sky.
	tinted.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tinted.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	tinted.disable_receive_shadows = true
	return tinted


const SLIDER_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, shadows_disabled;
uniform vec4 tint : source_color;
uniform float drop = 0.0;
uniform float bottom = 0.0;
varying float lowest;
void vertex() {
	lowest = VERTEX.y - drop;
}
void fragment() {
	if (lowest < bottom - 0.002) {
		discard;
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
"""
static var _slider_shader: Shader


## A window glass material that hides the part of the pane that has sunk below "bottom".
static func _slider(darkness: float, bottom: float) -> ShaderMaterial:
	if _slider_shader == null:
		_slider_shader = Shader.new()
		_slider_shader.code = SLIDER_SHADER
	var material := ShaderMaterial.new()
	material.shader = _slider_shader
	material.set_shader_parameter("tint", Color(TINT_COLOUR.r, TINT_COLOUR.g, TINT_COLOUR.b, darkness))
	material.set_shader_parameter("bottom", bottom)
	material.set_shader_parameter("drop", 0.0)
	return material


static func _blank() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "u": PackedVector2Array()}


static func _add_surface(mesh: ArrayMesh, bucket: Dictionary, material: Material) -> void:
	var vertices: PackedVector3Array = bucket["v"]
	if vertices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if not (bucket["n"] as PackedVector3Array).is_empty():
		arrays[Mesh.ARRAY_NORMAL] = bucket["n"]
	if not (bucket["u"] as PackedVector2Array).is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = bucket["u"]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
