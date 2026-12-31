extends RefCounted
## Ground mist, light shafts and lamp glow, standing in for volumetric fog. Visual only,
## on the default layer so the street mirror never draws it. Turn ENABLED off to drop all.

const ENABLED := true
## The long sun shafts add about 0.25 ms; the mist alone is already near its 1 ms.
const LONG_SHAFTS := false
const Lamps = preload("res://arena/looks/ruin/lamps.gd")

## Where each shaft enters: on the sun's side of an east-west street, placed to cross a
## north-south gap, where it is seen from the side.
const SHAFTS: Array[Vector3] = [
	Vector3(0.0, 6.8, 19.7), Vector3(-12.0, 7.5, 7.7), Vector3(0.0, 6.8, 7.7),
	Vector3(12.0, 6.5, -4.3), Vector3(-12.0, 7.5, -16.3), Vector3(0.0, 7.0, -16.3),
]
const SHAFT_LENGTH := 12.0
const SHAFT_WIDTH := 2.4


## Returns the root node, or null where nothing is drawn.
static func apply(arena: Node3D, parent: Node3D) -> Node3D:
	if not ENABLED or DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return null
	var root := Node3D.new()
	root.name = "Fog"
	parent.add_child(root)
	var to_sun := (arena.get_node("Sun") as DirectionalLight3D).basis.z
	var noise: Texture3D = load("res://arena/looks/ruin/fog_noise.png")

	var mist := ShaderMaterial.new()
	mist.shader = load("res://arena/looks/ruin/fog.gdshader")
	mist.render_priority = -100 # before tracers, flashes and other effects
	mist.set_shader_parameter(&"noise", noise)
	mist.set_shader_parameter(&"sun_direction", to_sun)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var screen := _mesh(root, "Mist", quad, mist)
	screen.extra_cull_margin = 16384.0

	var shaft: Shader = load("res://arena/looks/ruin/shaft.gdshader")
	var beam := _beam(shaft, noise, Color(1.0, 0.68, 0.40), 0.42)
	var blade := QuadMesh.new()
	blade.size = Vector2(SHAFT_LENGTH, SHAFT_WIDTH)
	var along := -to_sun
	var side := along.cross(Vector3.UP).normalized()
	var up := side.cross(along).normalized()
	for i in (SHAFTS.size() if LONG_SHAFTS else 0):
		var center := SHAFTS[i] + along * SHAFT_LENGTH * 0.5
		for basis: Basis in [Basis(along, up, along.cross(up)), Basis(along, side, along.cross(side))]:
			_mesh(root, "Shaft%d" % i, blade, beam).transform = Transform3D(basis, center)

	# A short fall of lit mist under each caged lamp.
	var glow := _beam(shaft, noise, Color(1.0, 0.62, 0.28), 0.20)
	var spill := QuadMesh.new()
	spill.size = Vector2(2.3, 1.5)
	for cage: Array in Lamps.CAGES:
		var at := (cage[0] as Vector3) + (cage[1] as Vector3) * 0.4 + Vector3.DOWN * 1.05
		for side_axis: Vector3 in [cage[1], Vector3.UP.cross(cage[1])]:
			var basis := Basis(Vector3.DOWN, side_axis, Vector3.DOWN.cross(side_axis))
			_mesh(root, "Spill", spill, glow).transform = Transform3D(basis, at)
	return root


static func _beam(shader: Shader, noise: Texture3D, color: Color, strength: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = -99
	material.set_shader_parameter(&"noise", noise)
	material.set_shader_parameter(&"color", color)
	material.set_shader_parameter(&"strength", strength)
	return material


static func _mesh(parent: Node3D, label: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node, true)
	return node
