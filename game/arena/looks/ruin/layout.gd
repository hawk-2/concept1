extends RefCounted
## The outer walls of the city in face coordinates: u from left to right seen from outside, v from the street up,
## in metres. Openings are those of the drawn shells.

const Layout := preload("res://arena/maps/ruin_layout.gd")
const City = preload("res://arena/looks/ruin/facade/city.gd")

const SIDES: Array[Vector3] = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]


static func faces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r in range(1, 6):
		for c in range(1, 6):
			var cell := Vector2i(c, r)
			if City.plot(cell)[0] == "":
				continue
			var center := Layout.cell_center(cell)
			var sides := City.openings(cell)
			for side_i in 4:
				var openings: Array[Dictionary] = []
				for hole: Rect2 in sides[side_i][2]:
					openings.append({"rect": hole})
				out.append({"cell": cell, "side": side_i, "normal": SIDES[side_i], "right": sides[side_i][1],
					"origin": center + (sides[side_i][0] as Vector3), "height": City.height_at(cell), "openings": openings, "missing": []})
	return out


static func position_of(face: Dictionary, u: float, v: float, out: float = 0.0) -> Vector3:
	return (face.origin as Vector3) + (face.right as Vector3) * u + Vector3.UP * v + (face.normal as Vector3) * out
