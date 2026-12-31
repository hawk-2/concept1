extends RefCounted
## The new masonry, mill floors and plated machinery. The solid faces are cut
## from the same bounds used by the arena's collision bodies.

const Layout := preload("res://arena/maps/ruin_layout.gd")
const Finish := Layout.Finish
const TILE: Array[float] = [3.0, 2.31, 3.0, 3.2, 1.8, 1.57, 3.0, 3.0, 3.0, 2.0, 2.2, 2.2, 2.71]
const BRICK := 0
const CONCRETE := 2
const SHEET := 4
const STEEL := 6
const BLACK := 8
const RUST := 10
const TAR := 11
const MOULDING := 12

var _mesh := SurfaceTool.new()
var _pose := Transform3D.IDENTITY


func build(cell: Vector2i) -> ArrayMesh:
	var primary: Array = Layout.PRIMARY.get(cell, [])
	var parts: Array = Layout.parts_at(cell)
	if primary.is_empty() and parts.is_empty():
		return null
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not primary.is_empty():
		_part(primary[0], primary[1])
	for part: Array in parts:
		var box: AABB = part[1]
		if part.size() > 3:
			var basis := Basis(Vector3.BACK, part[3])
			var pivot := box.get_center()
			_pose = Transform3D(basis, pivot - basis * pivot)
		_part(box, part[2])
		_pose = Transform3D.IDENTITY
	_mesh.index()
	return _mesh.commit()


## Unrotated boxes (name, bounds, finish) as one mesh.
func build_boxes(parts: Array) -> ArrayMesh:
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		_part(part[1], part[2])
	_mesh.index()
	return _mesh.commit()


func _part(box: AABB, finish: int) -> void:
	match finish:
		Finish.BRICK, Finish.BLOCK, Finish.SHAFT:
			_masonry(box, finish)
		Finish.SLAB, Finish.PIER:
			_box(box, CONCRETE, 0.74 if finish == Finish.SLAB else 0.60, TAR if finish == Finish.SLAB else -1)
			if finish == Finish.SLAB:
				_spalling(box)
		Finish.TANK:
			_box(box, SHEET, 0.91, SHEET)
			_roof_lines(box, true)
			_tank_panels(box)
		Finish.DECK, Finish.RAIL:
			_box(box, STEEL if finish == Finish.DECK else RUST, 0.78)
			if finish == Finish.DECK:
				_roof_lines(box, true)
			_girders(box, finish)
		Finish.CAP:
			_box(box, MOULDING, 0.54, TAR)
		Finish.STEEL:
			_box(box, STEEL, 0.82)
			if box.size.y > 4.0:
				var foot := AABB(box.position - Vector3(0.07, 0, 0.07), Vector3(box.size.x + 0.14, 0.14, box.size.z + 0.14))
				_box(foot, MOULDING, 0.67)
		Finish.MONITOR:
			_box(box, STEEL, 0.72, TAR)
			var window := _wall(box, 1)
			var wide: float = window[1]
			for bay in 4:
				var panel := Rect2(bay * wide * 0.25 + 0.05, 0.18, wide * 0.25 - 0.1, box.size.y - 0.28)
				_panel(window, panel, 0.014, BLACK, 0.56)
		Finish.SHED:
			_box(box, SHEET, 0.81, SHEET)
			_roof_lines(box, true)
			_tank_panels(box)


func _masonry(box: AABB, finish: int) -> void:
	var material := BRICK if finish != Finish.BLOCK else CONCRETE
	var tint := 0.81 if finish == Finish.SHAFT else 0.95
	_box(box, material, tint, TAR)
	if finish == Finish.SHAFT:
		for y: float in [box.position.y + 0.12, box.end.y - 0.22]:
			_band(box, y, 0.10, 0.045, STEEL, 0.72)
		return
	_band(box, box.end.y - 0.205, 0.20, 0.09, MOULDING, 0.85)
	_roof_lines(box, false)
	for y: float in range(1, int(ceilf(box.size.y / 3.0))):
		_band(box, box.position.y + y * 3.0 - 0.22, 0.17, 0.045, CONCRETE, 0.60)
	for side: int in 4:
		var face := _wall(box, side)
		var wide: float = face[1]
		if wide < 2.1:
			continue
		var bays := maxi(1, floori(wide / 2.2))
		var floors := maxi(1, floori(box.size.y / 2.8))
		for floor_index in floors:
			for bay in bays:
				var u := wide / bays * (bay + 0.5)
				var v := 0.63 + floor_index * 3.0
				var height := minf(box.size.y - v - 0.27, 1.48)
				if height < 0.4:
					continue
				_panel(face, Rect2(u - 0.59, v - 0.07, 1.18, height + 0.22), 0.015, MOULDING, 0.56)
				_panel(face, Rect2(u - 0.49, v, 0.98, height), 0.021, BLACK, 0.27)
				_panel(face, Rect2(u - 0.45, v + height * 0.41, 0.9, 0.19), 0.030, SHEET, 0.65)
				_panel(face, Rect2(u - 0.62, v - 0.085, 1.24, 0.08), 0.054, CONCRETE, 0.78)


func _roof_lines(box: AABB, metal: bool) -> void:
	if minf(box.size.x, box.size.z) < 1.7 or box.size.y < 0.40:
		return
	var a := box.position
	var b := box.end
	var edge := 0.11
	var layer := RUST if metal else MOULDING
	_roof_strip(Rect2(a.x + 0.04, a.z + 0.04, box.size.x - 0.08, edge), b.y + 0.045, layer, 0.96)
	_roof_strip(Rect2(a.x + 0.04, b.z - edge - 0.04, box.size.x - 0.08, edge), b.y + 0.045, layer, 0.96)
	_roof_strip(Rect2(a.x + 0.04, a.z + edge + 0.04, edge, box.size.z - edge * 2 - 0.08), b.y + 0.045, layer, 0.96)
	_roof_strip(Rect2(b.x - edge - 0.04, a.z + edge + 0.04, edge, box.size.z - edge * 2 - 0.08), b.y + 0.045, layer, 0.96)

	var panels := maxi(1, roundi(box.size.z / (0.83 if metal else 1.48)))
	for i in range(1, panels):
		var z := a.z + box.size.z * i / panels
		_roof_strip(Rect2(a.x + 0.16, z, box.size.x - 0.32, 0.047), b.y + 0.014, layer, 0.77)
	if box.size.x > 3.25 and box.size.z > 3.7 and not metal:
		var hatch := Vector3(a.x + 0.54, b.y, a.z + 0.58)
		_box(AABB(hatch, Vector3(0.81, 0.086, 1.22)), MOULDING, 0.86, STEEL)
		_roof_strip(Rect2(hatch.x + 0.08, hatch.z + 0.08, 0.65, 1.06), b.y + 0.089, SHEET, 1.0)


func _roof_strip(rect: Rect2, y: float, layer: int, tint: float) -> void:
	var a := Vector3(rect.position.x, y, rect.position.y)
	var b := a + Vector3.RIGHT * rect.size.x
	var back := Vector3.BACK * rect.size.y
	_quad(a, a + back, b + back, b, Vector3.UP, Vector3.RIGHT, layer, tint)


func _spalling(box: AABB) -> void:
	for side in 4:
		var face := _wall(box, side)
		var wide: float = face[1]
		var count := maxi(1, floori(wide / 0.48))
		for i in count:
			var offset := wide / count * (i + 0.38)
			var drop := 0.047 + 0.018 * ((i + side) % 4)
			_panel(face, Rect2(offset, 0.13 + 0.038 * (i % 3), 0.12 + 0.043 * (i % 4), drop),
				0.009, MOULDING, 0.48)
			_panel(face, Rect2(offset + 0.04, 0.04, 0.032, 0.13), 0.025, RUST, 0.75)


func _tank_panels(box: AABB) -> void:
	for side in 4:
		var face := _wall(box, side)
		var wide: float = face[1]
		var bays := maxi(1, roundi(wide / 1.28))
		for i in range(1, bays):
			var u := wide / bays * i
			_panel(face, Rect2(u, 0.03, 0.052, box.size.y - 0.06), 0.014, RUST, 0.84)
		_panel(face, Rect2(0.0, box.size.y * 0.48, wide, 0.075), 0.024, STEEL, 0.72)
		_panel(face, Rect2(0.0, 0.05, wide, 0.12), 0.033, RUST, 0.86)
		if box.size.y > 3.0:
			for i in range(1, roundi(wide / 0.28)):
				var u := i * 0.28
				_panel(face, Rect2(u, 0.19, 0.037, 0.038), 0.028, RUST, 0.76)
				_panel(face, Rect2(u, box.size.y * 0.52, 0.037, 0.038), 0.028, STEEL, 0.88)


func _girders(box: AABB, finish: int) -> void:
	for side in 4:
		var face := _wall(box, side)
		var wide: float = face[1]
		if wide < 0.3:
			continue
		for v: float in [0.02, box.size.y - 0.10]:
			_panel(face, Rect2(0.0, v, wide, 0.08), 0.052, STEEL, 0.98)
		var bays := maxi(1, floori(wide / 1.0))
		for i in bays:
			var u := wide * i / bays
			_panel(face, Rect2(u, 0.08, 0.08, box.size.y - 0.16), 0.025, RUST, 0.9)
			if finish == Finish.RAIL:
				var next := wide * (i + 1) / bays
				_diagonal(face, u + 0.11, next - 0.07, 0.16, box.size.y - 0.14, i % 2 != 0)


func _diagonal(face: Array, u0: float, u1: float, v0: float, v1: float, reverse: bool) -> void:
	var right: Vector3 = face[2]
	var normal: Vector3 = face[3]
	var start: Vector3 = face[0] + normal * 0.046 + right * u0 + Vector3.UP * (v1 if reverse else v0)
	var end: Vector3 = face[0] + normal * 0.046 + right * u1 + Vector3.UP * (v0 if reverse else v1)
	var edge := (end - start).cross(normal).normalized() * 0.055
	_quad(start - edge, end - edge, end + edge, start + edge, normal, right, STEEL, 0.94)


func _band(box: AABB, y: float, height: float, over: float, layer: int, tint: float) -> void:
	_box(AABB(Vector3(box.position.x - over, y, box.position.z - over),
		Vector3(box.size.x + over * 2.0, height, box.size.z + over * 2.0)), layer, tint)


func _box(box: AABB, layer: int, tint: float, roof: int = -1) -> void:
	for side in 4:
		var face := _wall(box, side)
		_panel(face, Rect2(0, 0, face[1], box.size.y), 0.0, layer, tint)
	var a := box.position
	var b := box.end
	_quad(Vector3(a.x, b.y, b.z), Vector3(b.x, b.y, b.z), Vector3(b.x, b.y, a.z),
		Vector3(a.x, b.y, a.z), Vector3.UP, Vector3.RIGHT, roof if roof >= 0 else layer, tint)
	_quad(a, Vector3(b.x, a.y, a.z), Vector3(b.x, a.y, b.z), Vector3(a.x, a.y, b.z),
		Vector3.DOWN, Vector3.RIGHT, layer, tint * 0.7)


func _wall(box: AABB, side: int) -> Array:
	var normal: Vector3 = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT][side]
	var right := Vector3.UP.cross(normal)
	var wide := box.size.dot(right.abs())
	var bottom := box.get_center() - Vector3.UP * box.size.y * 0.5
	var origin := bottom + normal * box.size.dot(normal.abs()) * 0.5 - right * wide * 0.5
	return [origin, wide, right, normal]


func _panel(face: Array, rect: Rect2, offset: float, layer: int, tint: float) -> void:
	var right: Vector3 = face[2]
	var normal: Vector3 = face[3]
	var a: Vector3 = face[0] + right * rect.position.x + Vector3.UP * rect.position.y + normal * offset
	var b := a + right * rect.size.x
	var up := Vector3.UP * rect.size.y
	_quad(a, b, b + up, a + up, normal, right, layer, tint)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, right: Vector3,
		layer: int, tint: float) -> void:
	var up := normal.cross(right)
	if (b - a).cross(c - a).dot(normal) > 0.0:
		for point: Vector3 in [a, d, c, a, c, b]:
			_vertex(point, normal, right, up, layer, tint)
	else:
		for point: Vector3 in [a, b, c, a, c, d]:
			_vertex(point, normal, right, up, layer, tint)


func _vertex(point: Vector3, normal: Vector3, right: Vector3, up: Vector3, layer: int, tint: float) -> void:
	_mesh.set_normal(_pose.basis * normal)
	_mesh.set_tangent(Plane(_pose.basis * right, -1.0))
	_mesh.set_uv(Vector2(point.dot(right), -point.dot(up)) / TILE[layer])
	_mesh.set_uv2(Vector2(0.5, 0.5))
	_mesh.set_color(Color((layer + 0.25) / 16.0, tint * 0.5, 0.0, 0.0))
	_mesh.add_vertex(_pose * point)
