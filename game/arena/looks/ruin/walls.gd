extends RefCounted
## Boxes, stones and merged surfaces for the yard wall, the rubble and the lamps. Nothing here has collision.

# Surface kinds, matched by surface.gdshader.
const PLASTER := 0
const BRICK := 1
const RED := 2
const PAINT := 3
const CONCRETE := 4
const WOOD := 5
const STEEL := 6
const RUBBLE := 7
const ROOF := 8


## One merged mesh.
class Surf:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()

	func vertex(at: Vector3, normal: Vector3, color: Color, uv2: Vector2) -> void:
		verts.append(at)
		normals.append(normal)
		colors.append(color)
		uv2s.append(uv2)

	## Corners counter-clockwise as seen from the front: a, b, c, d.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color,
			ta: Vector2 = -Vector2.ONE, tb: Vector2 = -Vector2.ONE, tc: Vector2 = -Vector2.ONE,
			td: Vector2 = -Vector2.ONE, inner: float = -1.0) -> void:
		var far := color
		if inner >= 0.0:
			far.a = inner
		vertex(a, normal, color, ta)
		vertex(d, normal, far if inner >= 0.0 else color, td)
		vertex(c, normal, far, tc)
		vertex(a, normal, color, ta)
		vertex(c, normal, far, tc)
		vertex(b, normal, color, tb)

	func mesh() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = colors
		var result := ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return result


## Instances of one primitive.
class Batch:
	var mesh: Mesh
	var poses: Array[Transform3D] = []
	var colors: Array[Color] = []
	var customs: Array[Color] = []

	func _init(source: Mesh) -> void:
		mesh = source

	func add(pose: Transform3D, color: Color, custom: Color = Color.BLACK) -> void:
		poses.append(pose)
		colors.append(color)
		customs.append(custom)

	func attach(parent: Node3D, label: String, material: Material, shadows: bool, custom: bool = false) -> MultiMeshInstance3D:
		if poses.is_empty():
			return null
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = not custom
		multi.use_custom_data = custom
		multi.mesh = mesh
		multi.instance_count = poses.size()
		for i in poses.size():
			multi.set_instance_transform(i, poses[i])
			if custom:
				multi.set_instance_custom_data(i, customs[i])
			else:
				multi.set_instance_color(i, colors[i])
		var node := MultiMeshInstance3D.new()
		node.name = label
		node.multimesh = multi
		node.material_override = material
		node.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		parent.add_child(node)
		return node


var heavy := Batch.new(_unit_box()) # casts shadows
var fine := Batch.new(_unit_box()) # no shadows
var rocks := Batch.new(_rock())
var rng := RandomNumberGenerator.new()


static func paint(kind: int, tint: int = 0, ao: float = 1.0) -> Color:
	return Color(kind / 255.0, tint / 255.0, 0.0, ao)


static func _unit_box() -> BoxMesh:
	return BoxMesh.new()


# A lumpy, faceted stone about 1 m across.
static func _rock() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 7
	sphere.rings = 3
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for i in indices:
		var v := verts[i]
		var jag := 0.65 + 0.7 * fposmod(sin(snappedf(v.x, 0.01) * 91.7 + snappedf(v.y, 0.01) * 47.3
			+ snappedf(v.z, 0.01) * 23.9) * 4375.85, 1.0)
		tool.add_vertex(v * jag)
	tool.generate_normals()
	return tool.commit()


func box(batch: Batch, basis: Basis, center: Vector3, size: Vector3, color: Color) -> void:
	batch.add(Transform3D(basis.scaled_local(size), center), color)


func rock(at: Vector3, size: float, color: Color) -> void:
	var basis := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
	rocks.add(Transform3D(basis.scaled_local(Vector3(size, size * rng.randf_range(0.45, 0.8),
		size * rng.randf_range(0.7, 1.2))), at), color)
