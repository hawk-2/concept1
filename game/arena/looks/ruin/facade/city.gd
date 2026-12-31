extends Node3D
## Approved warehouse shells and shared materials for the district structures.

const Layout := preload("res://arena/maps/ruin_layout.gd")
const Structures := preload("structures.gd")
const FOLDER := "res://arena/looks/ruin/facade/"
const SHELL := preload("shell.gdshader")
const GLASS := preload("glass.gdshader")
const GROUND := preload("ground.gdshader")
const FACES: Array[String] = ["front", "side", "rear", "west"]
const SIDES: Array[Vector3] = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]
const SHELL_HEIGHTS: Dictionary = {
	"garage": 3.0, "pump": 3.0, "stores": 6.0, "frame": 6.0, "office": 6.0, "works": 9.0, "modern": 9.0, "mill": 12.0, "silo": 12.0,
}
## Brick colours the walls are washed with, all close to each other: plain, plum, brown, smoke, ochre.
const BRICKS: Array[Color] = [Color(1, 1, 1), Color(0.82, 0.77, 0.78), Color(0.90, 0.88, 0.85), Color(0.74, 0.76, 0.79), Color(1.04, 1.0, 0.93)]
## Render and paint: bone, sage, clay, slate.
const COATS: Array[Color] = [Color(1.04, 1.0, 0.92), Color(1.0, 1.02, 0.94), Color(1.02, 0.93, 0.85), Color(0.90, 0.94, 0.98)]
## Later additions: plot, piece, face it hangs on, metres from the left, height, distance from the wall plane.
const ADDITIONS: Array = [
	[Vector2i(1, 1), "hoarding", 2, 1.22, 1.52, 0.0], [Vector2i(4, 3), "tin", 2, 3.98, 0.85, 0.02], [Vector2i(5, 5), "hoarding", 2, 6.52, 1.50, 0.0],
	[Vector2i(2, 3), "hoarding", 0, 1.32, 0.92, 0.02], [Vector2i(1, 5), "hoarding", 3, 2.20, 0.95, 0.02],
	[Vector2i(2, 1), "sign", 0, 4.0, 2.54, 0.06], [Vector2i(5, 2), "hoarding", 1, 4.0, 1.0, 0.02], [Vector2i(2, 5), "tin", 2, 2.1, 0.5, 0.03],
	[Vector2i(3, 1), "sign", 0, 3.55, 5.72, 0.02], [Vector2i(1, 3), "conduit", 2, 0.55, 1.2, 0.0], [Vector2i(4, 4), "hoarding", 3, 5.3, 3.95, 0.02], [Vector2i(4, 4), "flue", 3, 3.8, 1.2, 0.0],
	[Vector2i(4, 1), "sign", 0, 4.0, 2.76, 0.06], [Vector2i(3, 2), "tin", 2, 6.35, 1.0, 0.045], [Vector2i(1, 4), "hoarding", 0, 6.65, 1.12, 0.03], [Vector2i(4, 5), "flue", 1, 2.9, 1.2, 0.02],
	[Vector2i(1, 2), "sign", 1, 4.0, 2.72, 0.0], [Vector2i(3, 4), "hoarding", 1, 6.1, 1.05, 0.04], [Vector2i(5, 4), "conduit", 3, 2.9, 0.9, 0.0],
	[Vector2i(2, 2), "sign", 2, 3.0, 6.1, 0.0], [Vector2i(5, 3), "hoarding", 2, 6.78, 1.18, 0.0], [Vector2i(3, 5), "sign", 1, 4.0, 3.02, 0.0],
	[Vector2i(4, 2), "sign", 0, 4.0, 5.98, 0.02], [Vector2i(2, 4), "hoarding", 3, 4.0, 1.22, 0.02],
]

var _loose: ShaderMaterial
var _loose_glass: ShaderMaterial
var _structure_material: ShaderMaterial
var _shell_materials: Array[ShaderMaterial] = []
var _bond: ImageTexture
var _common := {}


## The silo's bays are drawn far behind its collision box; they are brought forward
## so feet and claws meet what is seen.
const SILO_DEPTH := 0.18

## The solid body of each roof prop as modelled: width, height, depth. Scaling this onto the
## collision box keeps the walls on it; lids, pipes and flues stick out past it.
const PROP_BODIES: Dictionary = {
	"motor": Vector3(2.5, 1.6, 2.5), "rooflight": Vector3(2.9, 1.2, 2.9), "chimney": Vector3(4.02, 1.8, 1.03),
	"duct": Vector3(6.0, 1.1, 0.8), "cistern": Vector3(2.0, 2.0, 2.0),
}


static func _shallow(label: String, faces: PackedVector3Array) -> PackedVector3Array:
	if label != "silo":
		return faces
	for i in faces.size():
		var v := faces[i]
		for axis: int in [0, 2]:
			var out := absf(v[axis])
			if out < 4.0 - SILO_DEPTH and out > 3.35 and absf(v[2 - axis]) < 3.35:
				v[axis] = signf(v[axis]) * (4.0 - SILO_DEPTH)
		faces[i] = v
	return faces


## Places everything. `only` limits it to some plots, for previews.
func build(only: Array[Vector2i] = []) -> void:
	_bond = _brickwork()
	_common = {&"scan_color": preload("facade_color.jpg"), &"scan_normal": preload("facade_normal.jpg"),
		&"scan_arm": preload("facade_arm.jpg"), &"bond": _bond}
	for row in 5:
		for column in 5:
			var cell := Vector2i(column + 1, row + 1)
			if only.is_empty() or cell in only:
				_plot(cell)
				_structure(cell)
	if only.is_empty():
		_props()
		_additions()
		_structure_node("Perches", Structures.new().build_boxes(Layout.perch_parts()), Vector3.ZERO)


static func plot(cell: Vector2i) -> Array:
	return Layout.PLOTS[cell.y - 1][cell.x - 1]


static func height_at(cell: Vector2i) -> float:
	return Layout.height_at(cell)


## Openings of the building on a plot as the climber's arms read them, before their margin is added:
## per side of the arena (+z, +x, -z, -x) the lower left corner relative to the plot's centre at street level,
## the direction to the right, and rectangles in metres.
static func openings(cell: Vector2i) -> Array:
	var entry := plot(cell)
	var out := []
	for normal in SIDES:
		var right := Vector3.UP.cross(normal)
		var rectangles: Array[Rect2] = []
		out.append([normal * 4.0 - right * 4.0, right, rectangles])
	if entry[0] == "":
		return out
	var holes: Array = (load("%s%s_openings.json" % [FOLDER, entry[0]]) as JSON).data
	for hole: Dictionary in holes:
		var side := (FACES.find(hole.face) + int(entry[1])) % 4
		(out[side][2] as Array[Rect2]).append(Rect2(hole.u0, hole.z0, hole.u1 - hole.u0, hole.z1 - hole.z0))
	return out


## The drawn walls of a plot in world space, for the climber's claws.
static func skin(cell: Vector2i) -> TriangleMesh:
	var entry := plot(cell)
	var mesh: ArrayMesh = load("%s%s_skin.res" % [FOLDER, entry[0]])
	var faces: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var skin_mesh := TriangleMesh.new()
	skin_mesh.create_from_faces(Transform3D(Basis(Vector3.UP, int(entry[1]) * PI * 0.5),
		Layout.cell_center(cell)) * _shallow(entry[0], faces))
	return skin_mesh


func _props() -> void:
	for i in Layout.ROOF_PROPS.size():
		var prop: Array = Layout.ROOF_PROPS[i]
		var bounds := Layout.roof_prop_bounds(prop)
		var node := _piece(prop[3], Transform3D.IDENTITY)
		node.name = "RoofProp%d" % i
		# The models stand on their origin, centred.
		node.transform = Transform3D(Basis.from_scale(bounds.size / (PROP_BODIES[prop[3]] as Vector3)),
			bounds.get_center() - Vector3.UP * bounds.size.y * 0.5)


func _additions() -> void:
	for entry: Array in ADDITIONS:
		var cell: Vector2i = entry[0]
		if plot(cell)[0] == "":
			continue
		var out := SIDES[entry[2]].rotated(Vector3.UP, int(plot(cell)[1]) * PI * 0.5).round()
		var right := Vector3.UP.cross(out)
		var at: Vector3 = Layout.cell_center(cell) + Vector3.UP * float(entry[4]) + out * (4.0 + entry[5]) + right * (entry[3] - 4.0)
		_piece(entry[1], Transform3D(Basis(right, Vector3.UP, out), at)).set_meta("trim", true)


func _piece(label: String, pose: Transform3D) -> MeshInstance3D:
	if _loose == null:
		var light: Texture2D = load(FOLDER + "props_light.png")
		_loose = _material(SHELL, _common)
		_loose.set_shader_parameter(&"weather_map", load(FOLDER + "props_weather.png"))
		_loose.set_shader_parameter(&"light_map", light)
		_loose.set_shader_parameter(&"bond_row", 12)
		_loose_glass = _material(GLASS, {&"noise_tex": preload("../noise.png"), &"cloud": preload("../cloud.png"), &"light_map": light})
		_loose_glass.set_shader_parameter(&"across", Vector4.ZERO)
		_loose_glass.set_shader_parameter(&"gap", Vector4.ONE * 4.0)
	var node := MeshInstance3D.new()
	node.mesh = load(FOLDER + label + ".res")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in node.mesh.get_surface_count():
		node.set_surface_override_material(i, _loose if (node.mesh as ArrayMesh).surface_get_name(i) == "shell" else _loose_glass)
	node.transform = pose
	add_child(node)
	return node


func _add_caster(node: MeshInstance3D, label: String) -> void:
	var caster := MeshInstance3D.new()
	caster.name = "Shadow"
	caster.mesh = load(FOLDER + label + "_shadow.res")
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	node.add_child(caster)


## Materials with a "parallax" strength, for ruin_tuning.gd.
func reliefs() -> Array[ShaderMaterial]:
	return _shell_materials.filter(func(material: ShaderMaterial) -> bool: return material.shader == SHELL)


func set_clay(on: bool) -> void:
	for material in _shell_materials:
		material.set_shader_parameter(&"clay", on)


func _plot(cell: Vector2i) -> void:
	var entry := plot(cell)
	var label: String = entry[0]
	if label.is_empty():
		return
	assert(is_equal_approx(SHELL_HEIGHTS[label], height_at(cell)), "wrong shell for this plot")
	if not ResourceLoader.exists(FOLDER + label + ".res"):
		return
	var turn: int = entry[1]
	var number := (cell.y - 1) * 5 + cell.x - 1
	var node := _shell(label, number, BRICKS[entry[2]], COATS[entry[3]])
	node.name = "%s_%s" % [Layout.ROW_NAMES[cell.y - 1] + str(cell.x), label]
	node.position = Layout.cell_center(cell)
	node.rotation.y = turn * PI * 0.5
	add_child(node)
	var across := Vector4.ZERO
	var gap := Vector4.ONE * 4.0
	for i in 4:
		var next := cell + [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)][i] as Vector2i
		if next.x < 1 or next.x > 5 or next.y < 1 or next.y > 5:
			across[i] = 3.0 # the yard wall
			gap[i] = 2.0
		else:
			across[i] = height_at(next)
	var glass := node.get_surface_override_material(1) as ShaderMaterial
	glass.set_shader_parameter(&"across", across)
	glass.set_shader_parameter(&"gap", gap)


func _structure(cell: Vector2i) -> void:
	var mesh := Structures.new().build(cell)
	if mesh != null:
		_structure_node("%s%d_Structures" % [Layout.ROW_NAMES[cell.y - 1], cell.x], mesh, Layout.cell_center(cell))


func _structure_node(label: String, mesh: Mesh, at: Vector3) -> void:
	if _structure_material == null:
		_structure_material = _material(SHELL, _common)
		_structure_material.set_shader_parameter(&"blockwork", true)
		_structure_material.set_shader_parameter(&"block_weather", preload("../noise.png"))
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = _structure_material
	node.position = at
	add_child(node)


func _shell(label: String, number: int, brick: Color, coat: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = load(FOLDER + label + ".res")
	if label == "silo":
		node.mesh = _shallow_mesh(node.mesh)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light: Texture2D = load(FOLDER + label + "_light.png")
	var shell := _material(SHELL, _common)
	shell.set_shader_parameter(&"weather_map", load(FOLDER + label + "_weather.png"))
	shell.set_shader_parameter(&"bond_row", number)
	shell.set_shader_parameter(&"brick_tint", Vector3(brick.r, brick.g, brick.b))
	shell.set_shader_parameter(&"coat_tint", Vector3(coat.r, coat.g, coat.b))
	var glass := _material(GLASS, {&"noise_tex": preload("../noise.png"), &"cloud": preload("../cloud.png")})
	var ground := _material(GROUND, {&"scan_color": _common[&"scan_color"], &"scan_normal": _common[&"scan_normal"], &"weeds": preload("weeds.png")})
	var by_name := {"shell": shell, "glass": glass, "ground": ground}
	for i in node.mesh.get_surface_count():
		var material: ShaderMaterial = by_name[(node.mesh as ArrayMesh).surface_get_name(i)]
		material.set_shader_parameter(&"light_map", light)
		node.set_surface_override_material(i, material)
	_add_caster(node, label)
	return node


func _material(shader: Shader, parameters: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for key: StringName in parameters:
		material.set_shader_parameter(key, parameters[key])
	_shell_materials.append(material)
	return material


# Lays every building's walls from strips of the three brick scans, so no broken brick turns up twice in a row.
# One texel per course: the row of the scan it comes from, counted upwards, and a sideways shift.
static func _brickwork() -> ImageTexture:
	const STRIPS := [[2, 6, 11, 16, 20, 25, 30, 34, 38, 41], [0, 3, 7, 10, 14, 18, 22, 26, 30], [9, 12, 16, 19, 31]]
	const COURSES := 192
	var image := Image.create(COURSES, 75, false, Image.FORMAT_RGF)
	var rng := RandomNumberGenerator.new()
	for building in 25:
		for kind in 3:
			rng.seed = 977 * building + 31 * kind + 7
			var cuts: Array = STRIPS[kind]
			var course := 0
			var last := -1
			while course < COURSES:
				var pick := rng.randi_range(0, cuts.size() - 2)
				if pick == last:
					pick = (pick + 1) % (cuts.size() - 1)
				last = pick
				var shift := rng.randf()
				for source: int in range(cuts[pick], cuts[pick + 1]):
					if course < COURSES:
						image.set_pixel(course, building * 3 + kind, Color(source, shift, 0.0))
					course += 1
	return ImageTexture.create_from_image(image)


static func _shallow_mesh(source: ArrayMesh) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		arrays[Mesh.ARRAY_VERTEX] = _shallow("silo", arrays[Mesh.ARRAY_VERTEX])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			source.surface_get_format(i) & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mesh.surface_set_name(i, source.surface_get_name(i))
	return mesh
