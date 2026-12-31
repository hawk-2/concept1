extends RefCounted
## Stretches of the city's walls in face coordinates for the arm tests: u from left to right seen from
## outside, v from the street up, in metres. Each is WIDTH wide, ends at a real corner on the right and
## has clear air in front.

const Layout := preload("res://arena/maps/cyber_layout.gd")

const SIDES: Array[Vector3] = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]
const WIDTH := 8.0
const CLEAR := 3.0 # metres of air in front, and past the corner


static func faces() -> Array[Dictionary]:
	var boxes := _boxes()
	var out: Array[Dictionary] = []
	for r in range(1, Layout.ROW_NAMES.size() + 1):
		for c in range(1, Layout.COLUMNS + 1):
			var cell := Vector2i(c, r)
			var bounds := Layout.primary_bounds(cell)
			if not bounds.has_volume() or bounds.position.y > 0.01:
				continue
			var own := AABB(Layout.cell_center(cell) + bounds.position, bounds.size)
			for side_i in 4:
				var normal := SIDES[side_i]
				var right := Vector3.UP.cross(normal)
				if own.size.dot(right.abs()) < WIDTH:
					continue
				var middle := own.get_center()
				var corner := middle + normal * (own.size.dot(normal.abs()) * 0.5) + right * (own.size.dot(right.abs()) * 0.5)
				corner.y = 0.0
				var origin := corner - right * WIDTH
				var air := AABB(origin + normal * 0.05 + Vector3.UP * 0.05, Vector3.ZERO)
				air = air.expand(corner + right * 1.5 + normal * CLEAR + Vector3.UP * (own.end.y + 1.5))
				if boxes.any(func(box: AABB) -> bool: return box != own and box.intersects(air)):
					continue
				out.append({"cell": cell, "side": side_i, "normal": normal, "right": right,
					"origin": origin, "height": own.end.y, "openings": [], "missing": []})
	return out


static func position_of(face: Dictionary, u: float, v: float, out: float = 0.0) -> Vector3:
	return (face.origin as Vector3) + (face.right as Vector3) * u + Vector3.UP * v + (face.normal as Vector3) * out


## Places to cross a street: an east wall and the west wall straight across it, as faces placed so a body
## leaving the first at u 0.52 lands on the second at u 7.48. One lane per pair of walls.
static func pairs() -> Array:
	var boxes := _boxes()
	var found := []
	for a: AABB in boxes:
		for b: AABB in boxes:
			var gap := b.position.x - a.end.x
			var low := maxf(a.position.z, b.position.z)
			var high := minf(a.end.z, b.end.z)
			if gap < 3.0 or gap > 10.0 or high - low < 2.0 or a.position.y > 0.01 or b.position.y > 0.01 \
					or minf(a.end.y, b.end.y) < 5.0:
				continue
			var z := (low + high) * 0.5
			var lane := AABB(Vector3(a.end.x + 0.05, 0.05, z - 1.0), Vector3(gap - 0.1, 5.0, 2.0))
			if boxes.any(func(box: AABB) -> bool: return box.intersects(lane)):
				continue
			found.append([_window(a, 1, z + 0.52), _window(b, 3, z - 7.48)])
	return found


static func _window(box: AABB, side_i: int, origin_z: float) -> Dictionary:
	var at := box.get_center() / Layout.CELL
	var normal := SIDES[side_i]
	return {"cell": Vector2i(roundi(at.x) + 3, roundi(at.z) + 3), "side": side_i, "normal": normal,
		"right": Vector3.UP.cross(normal), "origin": Vector3(box.end.x if side_i == 1 else box.position.x, 0.0, origin_z),
		"height": box.end.y, "openings": [], "missing": []}


static func _boxes() -> Array[AABB]:
	var out: Array[AABB] = []
	for r in range(1, Layout.ROW_NAMES.size() + 1):
		for c in range(1, Layout.COLUMNS + 1):
			var cell := Vector2i(c, r)
			var center := Layout.cell_center(cell)
			var bounds := Layout.primary_bounds(cell)
			if bounds.has_volume():
				out.append(AABB(center + bounds.position, bounds.size))
			for part: Array in Layout.parts_at(cell):
				var box: AABB = part[1]
				out.append(AABB(center + box.position, box.size))
	for part: Array in Layout.perch_parts():
		out.append(part[1])
	return out
