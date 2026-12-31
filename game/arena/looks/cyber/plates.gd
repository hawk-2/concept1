extends RefCounted
## Clean boxes that match the colliders exactly. The panel lines and the lip
## stripe are drawn by the shader, so a district is one small mesh.

const Layout := preload("res://arena/maps/cyber_layout.gd")
const Arena := preload("res://arena/arena.gd")
const INKS: Array[Color] = [
	Color(0.33, 0.36, 0.39), Color(0.42, 0.45, 0.49), Color(0.27, 0.31, 0.34), Color(0.52, 0.52, 0.50),
	Color(0.23, 0.38, 0.39), Color(0.48, 0.38, 0.26), Color(0.31, 0.32, 0.36), Color(0.26, 0.34, 0.45),
]
const TEAL := Color(0.08, 0.69, 0.51)
const AMBER := Color(0.95, 0.58, 0.22)
const SIDES: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3.UP, Vector3.DOWN]

## One colour per Layout.Finish; a look may replace them.
var inks: Array = INKS
## The map whose lots build() draws.
var layout: Script = Layout
var _mesh := SurfaceTool.new()


func build(cell: Vector2i) -> ArrayMesh:
	var middle: AABB = layout.primary_bounds(cell)
	var parts: Array = layout.parts_at(cell)
	if not middle.has_volume() and parts.is_empty():
		return null
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	if middle.has_volume():
		_box(middle, layout.finish_at(cell), Basis.IDENTITY)
	for part: Array in parts:
		_box(part[1], part[2], Basis.from_euler(Arena.part_rotation(part)))
	_mesh.index()
	return _mesh.commit()


## Boxes (name, bounds, finish) as one mesh, unrotated.
func build_boxes(parts: Array) -> ArrayMesh:
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		_box(part[1], part[2], Basis.IDENTITY)
	_mesh.index()
	return _mesh.commit()


## UV is metres across a face and metres below its top edge; UV2 is the face's
## size. COLOR's alpha picks the lip stripe: teal or amber.
func _box(box: AABB, skin: int, basis: Basis) -> void:
	var half := box.size * 0.5
	var center := box.get_center()
	var ink: Color = inks[skin]
	ink.a = 0.0 if skin in [Layout.Finish.AMBER, Layout.Finish.BRIDGE, Layout.Finish.CHASSIS] else 1.0
	for normal in SIDES:
		var up := Vector3.FORWARD if normal == Vector3.UP else (Vector3.BACK if normal == Vector3.DOWN else Vector3.UP)
		var right := up.cross(normal)
		var across := half.dot(right.abs())
		var high := half.dot(up.abs())
		var mid := normal * half.dot(normal.abs())
		var size := Vector2(across, high) * 2.0
		var corners: Array[Vector2] = [Vector2(0, 0), Vector2(size.x, 0), size, Vector2(0, size.y)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			var uv := corners[i]
			var at := mid + right * (uv.x - across) + up * (high - uv.y)
			_mesh.set_normal(basis * normal)
			_mesh.set_color(ink)
			_mesh.set_uv(uv)
			_mesh.set_uv2(size)
			_mesh.add_vertex(center + basis * at)
