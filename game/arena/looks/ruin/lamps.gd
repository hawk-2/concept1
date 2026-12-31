extends Node3D
## A few worn light sources: caged work lamps and a failing hotel sign. Warm and dim: four shadowless lights and additive halos.

const Walls = preload("res://arena/looks/ruin/walls.gd")

const AMBER := Color(1.0, 0.66, 0.30)
const TUNGSTEN := Color(1.0, 0.76, 0.46)
## [position on the wall, wall normal].
const LIT_CAGES := 3
const CAGES: Array = [
	[Vector3(4.0, 2.75, 10.2), Vector3.RIGHT],
	[Vector3(8.0, 2.75, -11.0), Vector3.LEFT],
	[Vector3(-12.7, 2.15, 4.0), Vector3.BACK],
	[Vector3(13.8, 2.15, -4.0), Vector3.FORWARD],
]
## Beside the front door of the rendered office house in the middle of row D.
const SIGN_AT := Vector3(-2.46, 2.86, 16.0)

var _flicker: Array = [] # [light, base energy, material or null, phase, strength]
var _halo_texture: Texture2D
var _time := 0.0


func build(metal: Material) -> void:
	_halo_texture = _radial()
	var parts := Walls.Batch.new(BoxMesh.new())
	for i in CAGES.size():
		_cage(parts, CAGES[i][0], CAGES[i][1], i)
	_sign(parts, SIGN_AT, Vector3.BACK)
	parts.attach(self, "LampMetal", metal, false)


func _process(delta: float) -> void:
	_time += delta
	for item: Array in _flicker:
		var t: float = _time + float(item[3]) * 7.0
		var level: float = 1.0 - item[4] * (0.5 + 0.5 * sin(t * 2.3) * sin(t * 3.7 + 1.0))
		if item[4] > 0.3 and fposmod(t, 6.5) < 0.6:
			level *= 0.45 + 0.4 * absf(sin(t * 23.0))
		if item[0] != null:
			(item[0] as OmniLight3D).light_energy = item[1] * level
		if item[2] != null:
			(item[2] as StandardMaterial3D).emission_energy_multiplier = 1.6 * level


func _cage(parts: Walls.Batch, at: Vector3, normal: Vector3, index: int) -> void:
	var right := Vector3.UP.cross(normal)
	var basis := Basis(right, Vector3.UP, normal)
	var steel := Walls.paint(Walls.STEEL, 0, 0.9)
	var piece := func(offset: Vector3, size: Vector3) -> void:
		parts.add(Transform3D(basis.scaled_local(size), at + basis * offset), steel)
	piece.call(Vector3(0, 0, 0.012), Vector3(0.2, 0.3, 0.024))
	piece.call(Vector3(0, 0.12, 0.07), Vector3(0.17, 0.045, 0.14))
	piece.call(Vector3(0, -0.12, 0.07), Vector3(0.13, 0.025, 0.13))
	for x: float in [-0.065, 0.0, 0.065]:
		piece.call(Vector3(x, 0, 0.138), Vector3(0.011, 0.24, 0.011))
	for y: float in [-0.04, 0.045]:
		piece.call(Vector3(0, y, 0.138), Vector3(0.15, 0.011, 0.011))
	# Conduit feeding the fitting.
	piece.call(Vector3(0, 0.42, 0.02), Vector3(0.028, 0.56, 0.028))

	var bulb := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.05
	mesh.height = 0.17
	mesh.radial_segments = 8
	mesh.rings = 3
	bulb.mesh = mesh
	var material := _glow(TUNGSTEN, 1.6)
	bulb.material_override = material
	bulb.position = at + normal * 0.075
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bulb)
	var light: OmniLight3D = null
	if index < LIT_CAGES:
		light = _light(at + normal * 0.45 - Vector3.UP * 0.1, AMBER, 1.25, 4.0)
	_flicker.append([light, 1.25, material, float(index), 0.45 if index == 2 else 0.07])
	_halo(at + normal * 0.16, 0.75, AMBER, 0.22)


# A shop sign with most of its strokes dead.
func _sign(parts: Walls.Batch, at: Vector3, normal: Vector3) -> void:
	var right := Vector3.UP.cross(normal)
	var basis := Basis(right, Vector3.UP, normal)
	parts.add(Transform3D(basis.scaled_local(Vector3(1.7, 0.48, 0.05)), at + normal * 0.035), Walls.paint(Walls.PAINT, 5, 0.8))
	var lit := _glow(AMBER, 1.6)
	var dead := _glow(Color(0.16, 0.11, 0.07), 0.0)
	# HOTEL in blocky strokes: [x, y, width, height, alive]; the O is dead.
	var strokes: Array = []
	var shapes := {
		"H": [[-0.05, 0.0, 0.032, 0.28], [0.05, 0.0, 0.032, 0.28], [0.0, 0.0, 0.1, 0.032]],
		"O": [[-0.05, 0.0, 0.032, 0.28], [0.05, 0.0, 0.032, 0.28], [0.0, 0.125, 0.1, 0.032], [0.0, -0.125, 0.1, 0.032]],
		"T": [[0.0, -0.015, 0.032, 0.25], [0.0, 0.125, 0.14, 0.032]],
		"E": [[-0.05, 0.0, 0.032, 0.28], [0.01, 0.125, 0.11, 0.032], [0.0, 0.0, 0.09, 0.032], [0.01, -0.125, 0.11, 0.032]],
		"L": [[-0.05, 0.0, 0.032, 0.28], [0.01, -0.125, 0.11, 0.032]],
	}
	var word := "HOTEL"
	for i in word.length():
		for j in shapes[word[i]].size():
			var part: Array = shapes[word[i]][j]
			var alive := 0 if word[i] == "O" else 1
			strokes.append([(i - 2) * 0.27 + part[0], part[1], part[2], part[3], alive])
	for s: Array in strokes:
		var node := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(s[2], s[3], 0.018)
		node.mesh = mesh
		node.material_override = lit if s[4] == 1 else dead
		node.transform = Transform3D(basis, at + basis * Vector3(s[0], s[1], 0.07))
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	for x: float in [-0.75, 0.75]:
		parts.add(Transform3D(basis.scaled_local(Vector3(0.03, 0.2, 0.03)), at + basis * Vector3(x, 0.32, 0.04)),
			Walls.paint(Walls.STEEL))
	_flicker.append([_light(at + normal * 0.5 - Vector3.UP * 0.3, AMBER, 0.8, 3.4), 0.8, lit, 5.0, 0.55])
	_halo(at + normal * 0.14, 1.9, AMBER, 0.09)


func _light(at: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.3
	light.position = at
	light.light_specular = 0.6
	add_child(light)
	return light


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color * 0.3
	material.roughness = 0.4
	material.emission_enabled = energy > 0.0
	material.emission = color
	material.emission_energy_multiplier = energy
	return material


func _radial() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(0, 0, 0, 1))
	gradient.add_point(0.35, Color(0.28, 0.28, 0.28, 1))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	return texture


func _halo(at: Vector3, size: float, color: Color, strength: float) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.albedo_color = Color(color.r * strength, color.g * strength, color.b * strength)
	material.albedo_texture = _halo_texture
	material.proximity_fade_enabled = false
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var node := MeshInstance3D.new()
	node.mesh = quad
	node.material_override = material
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
