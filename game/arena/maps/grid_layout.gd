extends RefCounted
## The grid: a second city, 100 m across, taller and tighter than cyber_layout.gd.
## Same tables and functions, written for the north half and turned 180 degrees.
## A dense core with a 22 m tower, 6 m canyons round it, decks stacked at 6, 9
## and 12 m, a 27 m bridge down each side and a yard of landing blocks.

const CELL := 20.0
const FOOTPRINT := 13.0
const BOUND := 50.0
const CEILING := 30.0
const JET_CEILING: float = 14.0
const ROW_NAMES: Array[String] = ["A", "B", "C", "D", "E"]
const COLUMNS := 5
## 76 m apart, with the core on the straight line between them.
const SPAWNS: Array[Vector3] = [Vector3(0, 6, 38), Vector3(0, 6, -38)]
const SPAWN_DIRECTIONS: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK]
const TARGET := Vector3(-10, 6, 40.5)
const TARGET_DIRECTION := Vector3.RIGHT

const Finish := preload("cyber_layout.gd").Finish

## By lot: the main building first, then its other boxes, as name, x0, y0, z0,
## x1, y1, z1, finish. Bridges and overhangs take the second edge colour.
const BOXES := {
	Vector2i(3, 3): [ # core: a crown over a narrower foot, and the tower
		["Core", -7, 5, -7, 7, 12, 7, Finish.CASING],
		["CoreFoot", -5, 0, -5, 5, 5, 5, Finish.TURRET],
		["CoreTower", -5, 12, -5, 5, 22, 5, Finish.TEAL],
	],
	Vector2i(1, 1): [
		["", -46.5, 0, -46.5, -33.5, 12, -33.5, Finish.TURRET],
		["CornerBridge", -33.5, 7.8, -43, -26.5, 9, -38, Finish.BRIDGE],
		["WestSpan", -41, 10.8, -33.5, -37, 12, -6.5, Finish.BRIDGE],
	],
	Vector2i(2, 1): [
		["", -26.5, 0, -46.5, -13.5, 9, -33.5, Finish.TEAL],
		["NorthBridge", -13.5, 4.8, -44, -6.5, 6, -39, Finish.BRIDGE],
	],
	Vector2i(3, 1): [ # spawn
		["", -6.5, 0, -46.5, 6.5, 6, -33.5, Finish.CASING],
		["SpawnLink", 6.5, 4.8, -44, 13.5, 6, -37, Finish.BRIDGE],
	],
	Vector2i(4, 1): [
		["", 13.5, 0, -46.5, 26.5, 12, -35.5, Finish.GLASS],
		["NorthOverhang", 13.5, 5, -35.5, 26.5, 12, -33.5, Finish.CHASSIS],
	],
	Vector2i(5, 1): [
		["", 38, 0, -46.5, 46.5, 12, -33.5, Finish.TURRET],
		["CornerWing", 33.5, 0, -46.5, 38, 6, -33.5, Finish.GLASS],
		["EastSpan", 38, 10.8, -33.5, 42, 12, -6.5, Finish.BRIDGE],
	],
	Vector2i(1, 2): [
		["", -46.5, 0, -26.5, -33.5, 6, -13.5, Finish.GLASS],
		["WestDeck", -33.5, 4.8, -24, -27, 6, -19, Finish.BRIDGE],
	],
	Vector2i(2, 2): [
		["", -27, 0, -27, -13, 12, -13, Finish.CASING],
		["AlleyLow", -13, 4.8, -25, -7, 6, -20, Finish.BRIDGE],
		["AlleyHigh", -13, 10.8, -20, -7, 12, -15, Finish.BRIDGE],
		["StackLow", -22, 4.8, -13, -18, 6, -7, Finish.BRIDGE],
		["StackHigh", -22, 10.8, -13, -18, 12, -7, Finish.BRIDGE],
	],
	Vector2i(3, 2): [ # screens the spawn; its brow hangs over the north street
		["", -7, 0, -27, 7, 12, -13, Finish.TEAL],
		["Brow", -7, 7, -29, 7, 12, -27, Finish.CHASSIS],
		["CoreBridge", -3, 10.8, -13, 3, 12, -7, Finish.BRIDGE],
		["MastBridge", 7, 10.8, -23, 17, 12, -19, Finish.BRIDGE],
	],
	Vector2i(4, 2): [
		["", 13, 0, -27, 27, 6, -13, Finish.TURRET],
		["Mast", 17, 6, -25, 25, 16, -17, Finish.CASING],
	],
	# Lot 5,2 is the yard: only landing blocks, under the east span.
	Vector2i(1, 3): [
		["", -46.5, 0, -6.5, -33.5, 12, 6.5, Finish.CASING],
		["SideLow", -33.5, 4.8, -3, -27, 6, 3, Finish.BRIDGE],
		["SideHigh", -33.5, 10.8, -3, -27, 12, 3, Finish.BRIDGE],
	],
	Vector2i(2, 3): [
		["", -24.5, 0, -7, -13, 12, 7, Finish.TEAL],
		["CoreOverhang", -27, 4, -7, -24.5, 12, 7, Finish.CHASSIS],
		["InnerBridge", -13, 10.8, -3, -7, 12, 3, Finish.BRIDGE],
	],
}

## No ramps here; every height is climbed or flown.
const RAMPS := []

## Nothing here is closed to mantling.
const UNREACHABLE: Array[String] = []

const LANES := [
	[Vector2(-45, -30), Vector2(45, -30)],
	[Vector2(45, 30), Vector2(-45, 30)],
	[Vector2(-30, -47), Vector2(-30, 34)],
	[Vector2(30, 47), Vector2(30, -34)],
	[Vector2(-10, -47), Vector2(-10, 34)],
	[Vector2(10, 47), Vector2(10, -34)],
	[Vector2(-13, -10), Vector2(45, -10)],
	[Vector2(13, 10), Vector2(-45, 10)],
]

## Two opposing vertical faces, each with its outward normal, across a street.
const TRANSFERS := [
	[Vector3(33.5, 3, -40), Vector3.LEFT, Vector3(26.5, 3, -40), Vector3.RIGHT],
	[Vector3(-16, 3, -13), Vector3.BACK, Vector3(-16, 3, -7), Vector3.FORWARD],
	[Vector3(-13, 8, -5), Vector3.RIGHT, Vector3(-7, 8, -5), Vector3.LEFT],
	[Vector3(-33.5, 3, -16), Vector3.RIGHT, Vector3(-27, 3, -16), Vector3.LEFT],
	[Vector3(-33.5, 8, 5), Vector3.RIGHT, Vector3(-27, 8, 5), Vector3.LEFT],
]

const ROOF_PROPS := []

## Solid landing blocks for the jetpack, north half: name, box, finish, extras.
const PERCHES := [
	["YardBlock", AABB(Vector3(35, 0, -24), Vector3(4, 4, 4)), Finish.AMBER, []],
	["YardStep", AABB(Vector3(41.5, 0, -19), Vector3(4, 3, 4)), Finish.CHASSIS, []],
]


## Every box of every perch and of its turned copy: name, world bounds, finish.
static func perch_parts() -> Array:
	var result := []
	for perch: Array in PERCHES:
		var boxes := [["Perch" + perch[0], perch[1], perch[2]]]
		for i: int in (perch[3] as Array).size():
			var extra: Array = perch[3][i]
			boxes.append(["%s%s%d" % [extra[0], perch[0], i], extra[1], extra[2]])
		for part: Array in boxes:
			result.append(part)
			var box: AABB = part[1]
			var turned := AABB(Vector3(-box.end.x, box.position.y, -box.end.z), box.size)
			result.append([part[0] + "South", turned, part[2]])
	return result


static func cell_center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x - 3, 0, cell.y - 3) * CELL


static func height_at(cell: Vector2i) -> float:
	return primary_bounds(cell).end.y


static func _opposite(cell: Vector2i) -> Vector2i:
	return Vector2i(6 - cell.x, 6 - cell.y)


static func _turned(cell: Vector2i) -> bool:
	return not BOXES.has(cell) and BOXES.has(_opposite(cell))


static func _records(cell: Vector2i) -> Array:
	return BOXES.get(_opposite(cell) if _turned(cell) else cell, [])


static func finish_at(cell: Vector2i) -> int:
	var records := _records(cell)
	return records[0][7] if not records.is_empty() else Finish.CASING


## A record's box, local to the lot it lands on.
static func _box(record: Array, cell: Vector2i) -> AABB:
	var box := AABB(Vector3(record[1], record[2], record[3]),
		Vector3(record[4] - record[1], record[5] - record[2], record[6] - record[3]))
	if _turned(cell):
		box.position = Vector3(-box.end.x, box.position.y, -box.end.z)
	box.position -= cell_center(cell)
	return box


static func primary_bounds(cell: Vector2i) -> AABB:
	var records := _records(cell)
	return _box(records[0], cell) if not records.is_empty() else AABB()


static func parts_at(cell: Vector2i) -> Array:
	var result := []
	var records := _records(cell)
	var suffix := "South" if _turned(cell) else ""
	for i in range(1, records.size()):
		result.append([records[i][0] + suffix, _box(records[i], cell), records[i][7]])
	return result
