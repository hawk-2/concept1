extends RefCounted
## Dusk city, 100 m across. Plain boxes on a 20 m street grid with 7 m streets.
## Written in world metres for the north half and turned 180 degrees for the
## south, so both spawns see the same city.
## Climbing rule: a climbable part is at least 1.5 m each way and 1 m thick.
## Roof rule: an upper box is flush with the lip below it or 1.2 m or more back.

const CELL := 20.0
const FOOTPRINT := 13.0
const BOUND := 50.0
const CEILING := 30.0
## The jetpack's height limit: the tallest roof it can land on (12 m) plus 2.
const JET_CEILING: float = 14.0
const ROW_NAMES: Array[String] = ["A", "B", "C", "D", "E"]
const COLUMNS := 5
## 76 m apart, with the spire on the straight line between them.
const SPAWNS: Array[Vector3] = [Vector3(0, 6, 38), Vector3(0, 6, -38)]
const SPAWN_DIRECTIONS: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK]
const TARGET := Vector3(-10, 6, 40.5)
const TARGET_DIRECTION := Vector3.RIGHT

enum Finish { CASING, TURRET, EXHAUST, BRIDGE, TEAL, AMBER, CHASSIS, GLASS }

## By lot: the main building first, then its other boxes, as name, x0, y0, z0,
## x1, y1, z1, finish. Every lot but the spire is repeated on the opposite one.
const BOXES := {
	Vector2i(3, 3): [ # spire: its top is above the jet ceiling
		["Spire", -6.5, 0, -6.5, 6.5, 12, 6.5, Finish.CASING],
		["SpireTower", -5, 12, -5, 5, 18, 5, Finish.TURRET],
	],
	Vector2i(1, 1): [
		["", -46.5, 0, -46.5, -38, 9, -33.5, Finish.AMBER],
		["CornerWing", -38, 0, -46.5, -33.5, 4, -33.5, Finish.CHASSIS],
		["CornerBridge", -43, 7.8, -33.5, -38, 9, -26.5, Finish.BRIDGE],
		["NorthBridge", -38, 7.8, -45, -26.5, 9, -40, Finish.BRIDGE],
	],
	Vector2i(2, 1): [
		["", -26.5, 0, -46.5, -13.5, 9, -38, Finish.TEAL],
		["TerraceWing", -26.5, 0, -38, -13.5, 4, -33.5, Finish.CHASSIS],
	],
	Vector2i(3, 1): [ # spawn
		["", -6.5, 0, -46.5, 6.5, 6, -33.5, Finish.CHASSIS],
		["SpawnLink", 6.5, 0, -44, 13.5, 6, -37, Finish.CASING],
		["SpawnBridge", -3, 4.8, -33.5, 3, 6, -26.5, Finish.BRIDGE],
	],
	Vector2i(4, 1): [
		["", 13.5, 0, -46.5, 26.5, 9, -35.5, Finish.GLASS],
		["ArcadeHall", 13.5, 4, -35.5, 26.5, 9, -33.5, Finish.GLASS],
		["HallLink", 26.5, 0, -44, 33.5, 6, -37, Finish.CASING],
	],
	Vector2i(5, 1): [
		["", 38, 0, -46.5, 46.5, 6, -33.5, Finish.EXHAUST],
		["ExhaustWing", 33.5, 0, -46.5, 38, 4, -33.5, Finish.CHASSIS],
	],
	Vector2i(1, 2): [ # with C1 behind it, a 33 m wall
		["", -46.5, 0, -26.5, -33.5, 12, -6.5, Finish.TURRET],
		["BankBridge", -33.5, 7.8, -23, -26.5, 9, -18, Finish.BRIDGE],
	],
	Vector2i(2, 2): [
		["", -26.5, 0, -26.5, -15.5, 12, -13.5, Finish.CASING],
		["ArcadeExchange", -15.5, 4, -26.5, -13.5, 12, -13.5, Finish.CASING],
		["ExchangeLink", -23, 0, -13.5, -17, 9, -6.5, Finish.CHASSIS],
		["CoveredAlley", -13.5, 5, -24, -6.5, 9, -16, Finish.BRIDGE],
	],
	Vector2i(3, 2): [ # screens the spawn
		["", -6.5, 0, -26.5, 6.5, 12, -13.5, Finish.TEAL],
		["SpireBridge", -3, 7.8, -13.5, 3, 9, -6.5, Finish.BRIDGE],
	],
	Vector2i(5, 2): [
		["", 35.5, 0, -26.5, 46.5, 9, -13.5, Finish.AMBER],
		["ArcadeDepot", 33.5, 4, -26.5, 35.5, 9, -13.5, Finish.AMBER],
		["Canopy", 26.5, 4.8, -20, 33.5, 6, -14, Finish.BRIDGE],
		["DepotBridge", 37, 4.8, -13.5, 42, 6, -6.5, Finish.BRIDGE],
	],
	Vector2i(1, 3): [
		["", -46.5, 0, -6.5, -33.5, 6, 6.5, Finish.GLASS],
		["WestBridge", -33.5, 4.8, -3, -26.5, 6, 3, Finish.BRIDGE],
	],
	Vector2i(2, 3): [
		["", -24.5, 0, -6.5, -13.5, 9, 6.5, Finish.EXHAUST],
		["ArcadeTerminal", -26.5, 4, -6.5, -24.5, 9, 6.5, Finish.EXHAUST],
		["InnerBridge", -13.5, 7.8, -4, -6.5, 9, 2, Finish.BRIDGE],
	],
}

## Walkable ramps, north half: lot, name, low end at the floor, run along x, rise, width.
const RAMPS := [
	[Vector2i(4, 2), "PlazaRamp", Vector3(12, 0, -22), 10.0, 4.0, 3.0],
]
const RAMP_THICK := 1.2
const RAMP_SLICES := 4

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
	[Vector3(-6.5, 2.5, -40), Vector3.LEFT, Vector3(-13.5, 2.5, -40), Vector3.RIGHT],
	[Vector3(0, 4, -13.5), Vector3.BACK, Vector3(0, 4, -6.5), Vector3.FORWARD],
	[Vector3(-13.5, 6, -1), Vector3.RIGHT, Vector3(-6.5, 6, -1), Vector3.LEFT],
	[Vector3(-33.5, 6, -10), Vector3.RIGHT, Vector3(-26.5, 9, -14), Vector3.LEFT],
	[Vector3(-18, 3, -33.5), Vector3.BACK, Vector3(-18, 5, -26.5), Vector3.FORWARD],
]

const ROOF_PROPS := []

## Solid landing blocks for the jetpack, north half: name, box, finish, extras.
const PERCHES := [
	["RampBlock", AABB(Vector3(22, 0, -24), Vector3(4.5, 4, 4)), Finish.AMBER, []],
	["PlazaBlock", AABB(Vector3(15, 0, -18), Vector3(4, 3, 3.5)), Finish.CHASSIS, []],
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
	for ramp: Array in RAMPS:
		if ramp[0] == cell or ramp[0] == _opposite(cell):
			result.append_array(_ramp(ramp, cell, ramp[0] != cell))
	return result


## A thick pitched plate on a few solid blocks. Each block stops at the plate's
## surface above its low side, so nothing shows through the walk.
static func _ramp(ramp: Array, cell: Vector2i, turned: bool) -> Array:
	var foot: Vector3 = ramp[2]
	var run: float = ramp[3]
	var rise: float = ramp[4]
	var width: float = ramp[5]
	var pitch := atan2(rise, run)
	var label: String = ramp[1] + ("South" if turned else "")
	var way := -1.0 if turned else 1.0
	if turned:
		foot = Vector3(-foot.x, foot.y, -foot.z)
	foot -= cell_center(cell)
	var result := []
	var tread := run / RAMP_SLICES
	for i in range(1, RAMP_SLICES):
		var size := Vector3(tread, rise * i / RAMP_SLICES, width)
		var at := foot + Vector3(way * (i + 0.5) * tread, size.y * 0.5, 0)
		result.append(["%sCore%d" % [label, i], AABB(at - size * 0.5, size), Finish.CHASSIS])
	var plate := Vector3(Vector2(run, rise).length(), RAMP_THICK, width)
	var center := foot + Vector3(way * (run + sin(pitch) * RAMP_THICK), rise - cos(pitch) * RAMP_THICK, 0) * 0.5
	result.append([label + "Plate", AABB(center - plate * 0.5, plate), Finish.AMBER,
		Vector3(0, PI if turned else 0.0, pitch)])
	return result
