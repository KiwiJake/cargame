extends RefCounted
## Four New Zealand style trees made in code, so no model licences are needed:
## 0 broadleaf, 1 radiata pine, 2 pohutukawa (wide and low), 3 cabbage tree.
## Foliage is lumpy and smooth-shaded, darker underneath and paler on top.
## The shape numbers match tree_planter.gd.

const SHADER = preload("res://src/vegetation/tree.gdshader")
const SIDES := 12
const BARK := Color(0.30, 0.22, 0.15)
const BARK_PALE := Color(0.46, 0.38, 0.30)


static func make(sun_direction: Vector3) -> Array:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("sun_direction", sun_direction)
	# Each ring is [height, radius]. "lump" is how uneven the foliage is.
	var broadleaf := _mesh([
		{"rings": [[0.0, 0.30], [1.2, 0.22], [2.6, 0.18]], "color": BARK, "lump": 0.0},
		{"rings": [[1.8, 0.0], [2.4, 1.5], [3.4, 2.5], [4.6, 2.7], [5.7, 2.2], [6.6, 1.2],
			[7.1, 0.0]], "color": Color(0.17, 0.36, 0.11), "lump": 0.30, "variant": 1.0}],
		material)
	var pine := _mesh([
		{"rings": [[0.0, 0.28], [3.0, 0.2], [5.0, 0.15]], "color": BARK, "lump": 0.0},
		{"rings": [[1.8, 0.0], [2.0, 1.9], [4.0, 0.7], [3.9, 1.7], [6.2, 0.6], [6.1, 1.4],
			[8.4, 0.5], [8.3, 1.0], [11.0, 0.0]], "color": Color(0.08, 0.22, 0.11),
			"lump": 0.15, "variant": 2.0}], material)
	var pohutukawa := _mesh([
		{"rings": [[0.0, 0.45], [1.0, 0.38], [2.0, 0.30]], "color": BARK_PALE, "lump": 0.0},
		{"rings": [[1.6, 0.0], [2.0, 2.4], [3.0, 3.9], [4.2, 4.1], [5.2, 3.2], [5.9, 1.6],
			[6.2, 0.0]], "color": Color(0.14, 0.33, 0.14), "lump": 0.36, "variant": 3.0}],
		material)
	var cabbage := _mesh([
		{"rings": [[0.0, 0.2], [2.5, 0.14], [3.6, 0.1]], "color": BARK_PALE, "lump": 0.0},
		{"rings": [[3.4, 0.0], [3.9, 1.5], [4.5, 1.7], [4.9, 0.9], [5.6, 0.0]],
			"color": Color(0.30, 0.45, 0.16), "lump": 0.45, "variant": 4.0}], material)
	return [broadleaf, pine, pohutukawa, cabbage]


## Spins each outline of rings around the trunk.
static func _mesh(parts: Array, material: Material) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in parts:
		var rings: Array = part["rings"]
		var top: float = rings[rings.size() - 1][0]
		var low: float = rings[0][0]
		for r in range(1, rings.size()):
			for side in SIDES:
				var a := _point(rings[r - 1], side, part)
				var b := _point(rings[r - 1], side + 1, part)
				var c := _point(rings[r], side + 1, part)
				var d := _point(rings[r], side, part)
				for vertex in [a, b, c, a, c, d]:
					tool.set_color(_shade(part["color"], vertex.y, low, top, part["lump"] > 0.0))
					tool.add_vertex(vertex)
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, material)
	return mesh


## Darker low down, paler at the top, for foliage only.
static func _shade(base: Color, y: float, low: float, top: float, leaves: bool) -> Color:
	if not leaves:
		return base
	var t := clampf((y - low) / maxf(top - low, 0.01), 0.0, 1.0)
	return base.darkened(0.30 * (1.0 - t)).lightened(0.18 * t)


static func _point(ring: Array, side: int, part: Dictionary) -> Vector3:
	var angle := TAU * (side % SIDES) / SIDES
	var radius: float = ring[1]
	var lump: float = part["lump"]
	if lump > 0.0 and radius > 0.0:
		# Fixed bumps, the same every run.
		radius *= 1.0 + lump * sin(angle * 3.0 + ring[0] * 1.9 + float(part["variant"]) * 2.3) \
			* cos(angle * 5.0 - ring[0] * 1.1)
	return Vector3(cos(angle) * radius, ring[0], sin(angle) * radius)


# ------------------------------------------------------------------ close-up trees
## Detailed versions of the same four trees, shown within NEAR_RANGE metres of the
## camera. Crowns are made of many leaf clumps instead of one smooth shape. Beyond that
## range the simple trees above are drawn, so forests stay cheap.
const NEAR_RANGE := 110.0


static func make_near(sun_direction: Vector3) -> Array:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("sun_direction", sun_direction)
	return [_near_broadleaf(material), _near_pine(material), _near_pohutukawa(material),
		_near_cabbage(material)]


static func _near_broadleaf(material: Material) -> ArrayMesh:
	var tool := _begin()
	_trunk(tool, 0.30, 0.17, 0.0, 3.4, BARK)
	# Three limbs reaching into the crown.
	for k in 3:
		_limb(tool, Vector3(0, 2.4, 0), _around(k, 3, 0.35, 0.8, 4.4), 0.11, 0.05)
	_clump(tool, Vector3(0, 4.7, 0), 2.1, 1.0, Color(0.17, 0.37, 0.11), 1.0)
	_clump(tool, Vector3(0, 6.5, 0), 1.35, 0.9, Color(0.24, 0.45, 0.14), 2.0)
	for k in 6:
		_clump(tool, _around(k, 6, 1.0, 1.7, 3.6 + 0.9 * (k % 2) + 0.4), 1.45 + 0.15 * (k % 3),
			0.9, Color(0.16, 0.34, 0.10).lightened(0.05 * (k % 3)), 3.0 + k)
	for k in 4:
		_clump(tool, _around(k, 4, 1.4, 1.2, 5.5), 1.15, 0.9, Color(0.21, 0.41, 0.13), 10.0 + k)
	return _finish(tool, material)


static func _near_pohutukawa(material: Material) -> ArrayMesh:
	var tool := _begin()
	_trunk(tool, 0.50, 0.30, 0.0, 1.6, BARK_PALE)
	for k in 4:
		_limb(tool, Vector3(0, 1.4, 0), _around(k, 4, 0.5, 1.8, 3.4), 0.2, 0.08)
	_clump(tool, Vector3(0, 4.4, 0), 2.4, 0.75, Color(0.13, 0.31, 0.13), 20.0)
	for k in 7:
		_clump(tool, _around(k, 7, 0.3, 2.6, 3.7 + 0.5 * (k % 2)), 1.7 + 0.2 * (k % 3), 0.8,
			Color(0.12, 0.30, 0.12).lightened(0.05 * (k % 3)), 21.0 + k)
	for k in 4:
		_clump(tool, _around(k, 4, 0.9, 1.3, 5.3), 1.4, 0.75, Color(0.17, 0.36, 0.15), 30.0 + k)
	return _finish(tool, material)


static func _near_pine(material: Material) -> ArrayMesh:
	var tool := _begin()
	_trunk(tool, 0.28, 0.03, 0.0, 10.4, BARK)
	# Tiers of drooping branches, each wider than the one above, with ragged edges.
	var tiers := [[1.9, 2.4], [3.1, 2.1], [4.4, 1.85], [5.6, 1.55], [6.8, 1.25], [7.9, 0.95],
		[8.9, 0.6], [9.7, 0.45]]
	for t in tiers.size():
		var y: float = tiers[t][0]
		var radius: float = tiers[t][1]
		_tier(tool, y, radius, Color(0.08, 0.22, 0.11).lightened(0.03 * (t % 3)), float(t))
	_tier(tool, 10.1, 0.3, Color(0.10, 0.26, 0.13), 9.0)
	return _finish(tool, material)


static func _near_cabbage(material: Material) -> ArrayMesh:
	var tool := _begin()
	_trunk(tool, 0.22, 0.13, 0.0, 3.4, BARK_PALE)
	_limb(tool, Vector3(0, 2.6, 0), Vector3(-0.8, 3.9, 0.3), 0.08, 0.05)
	_limb(tool, Vector3(0, 2.8, 0), Vector3(0.7, 3.8, -0.4), 0.08, 0.05)
	for head in [Vector3(0, 3.5, 0), Vector3(-0.8, 3.95, 0.3), Vector3(0.7, 3.85, -0.4)]:
		_tuft(tool, head, 1.5 if head.x == 0.0 else 1.1)
	return _finish(tool, material)


static func _begin() -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	return tool


static func _finish(tool: SurfaceTool, material: Material) -> ArrayMesh:
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, material)
	return mesh


## A point on a circle around the trunk: "index" of "count", "radius" out, "height" up.
static func _around(index: int, count: int, spread: float, radius: float, height: float) -> Vector3:
	var angle := TAU * (float(index) + 0.37 * spread) / count + spread
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)


static func _vertex(tool: SurfaceTool, at: Vector3, color: Color) -> void:
	tool.set_color(color)
	tool.add_vertex(at)


## A lumpy ball of leaves. "flat" squashes it vertically.
static func _clump(tool: SurfaceTool, centre: Vector3, radius: float, flat: float,
		color: Color, variant: float) -> void:
	var lons := 10
	var lats := 6
	for j in lats:
		for i in lons:
			var corners := []
			for step in [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]:
				corners.append(_ball_point(centre, radius, flat, step[0], step[1], lons, lats,
					variant))
			for k in [0, 1, 2, 0, 2, 3]:
				var p: Vector3 = corners[k]
				var t := clampf((p.y - (centre.y - radius)) / (2.0 * radius), 0.0, 1.0)
				_vertex(tool, p, color.darkened(0.28 * (1.0 - t)).lightened(0.14 * t))


static func _ball_point(centre: Vector3, radius: float, flat: float, i: int, j: int, lons: int,
		lats: int, variant: float) -> Vector3:
	var lat := PI * float(j) / lats
	var lon := TAU * float(i % lons) / lons
	var bump := 1.0 + 0.22 * sin(lon * 3.0 + lat * 4.0 + variant * 2.1) \
		+ 0.12 * cos(lon * 5.0 - lat * 2.0 + variant)
	var r := radius * bump
	return centre + Vector3(sin(lat) * cos(lon) * r, cos(lat) * r * flat, sin(lat) * sin(lon) * r)


## A tapering trunk with a few sides.
static func _trunk(tool: SurfaceTool, base: float, top: float, low: float, high: float,
		color: Color) -> void:
	_limb(tool, Vector3(0, low - 0.1, 0), Vector3(0, high, 0), base, top, color)


static func _limb(tool: SurfaceTool, from_point: Vector3, to_point: Vector3, base: float,
		top: float, color: Color = BARK) -> void:
	var axis := (to_point - from_point).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized()
	var other := axis.cross(side).normalized()
	var sides := 7
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var b0 := from_point + (side * cos(a0) + other * sin(a0)) * base
		var b1 := from_point + (side * cos(a1) + other * sin(a1)) * base
		var t0 := to_point + (side * cos(a0) + other * sin(a0)) * top
		var t1 := to_point + (side * cos(a1) + other * sin(a1)) * top
		for p in [b0, b1, t1, b0, t1, t0]:
			_vertex(tool, p, color)


## One layer of a pine: a ragged, drooping skirt of branches.
static func _tier(tool: SurfaceTool, y: float, radius: float, color: Color, variant: float) -> void:
	var points := 14
	for s in points:
		var a0 := TAU * s / points
		var a1 := TAU * (s + 1) / points
		var r0 := radius * (0.78 + 0.28 * sin(variant * 3.1 + s * 2.3))
		var r1 := radius * (0.78 + 0.28 * sin(variant * 3.1 + (s + 1) * 2.3))
		var tip0 := Vector3(cos(a0) * r0, y - radius * 0.45, sin(a0) * r0)
		var tip1 := Vector3(cos(a1) * r1, y - radius * 0.45, sin(a1) * r1)
		var middle := Vector3(0, y + radius * 0.28, 0)
		var inner0 := Vector3(cos(a0) * r0 * 0.5, y - radius * 0.05, sin(a0) * r0 * 0.5)
		var inner1 := Vector3(cos(a1) * r1 * 0.5, y - radius * 0.05, sin(a1) * r1 * 0.5)
		for tri in [[middle, inner0, inner1], [inner0, tip0, tip1], [inner0, tip1, inner1]]:
			for p in tri:
				var t := clampf((p.y - (y - radius * 0.45)) / (radius * 0.73), 0.0, 1.0)
				_vertex(tool, p, color.darkened(0.25 * (1.0 - t)).lightened(0.1 * t))


## A cabbage tree's head: spiky leaves fanning out and drooping.
static func _tuft(tool: SurfaceTool, head: Vector3, length: float) -> void:
	var leaves := 14
	for k in leaves:
		var angle := TAU * k / leaves + 0.3 * sin(k * 2.0)
		var lift := 0.35 + 0.5 * (float(k % 3) / 2.0)
		var dir := Vector3(cos(angle), 0, sin(angle))
		var tip := head + dir * length * (0.8 + 0.3 * sin(k * 1.7)) + Vector3(0, lift - 0.5, 0)
		var out := dir.cross(Vector3.UP) * 0.09
		var color := Color(0.30, 0.46, 0.17).lightened(0.06 * (k % 3))
		for p in [head - out, head + out, tip]:
			_vertex(tool, p, color.darkened(0.2) if p == tip else color)
